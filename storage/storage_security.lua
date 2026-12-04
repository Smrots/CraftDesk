-- CraftDesk Storage 0.3.0 experimental security module, CC:Tweaked bit32.
-- Standard primitives (SHA-256, HMAC-SHA256, RFC 8439 ChaCha20).
-- Custom encrypt-then-MAC framing, NOT independently audited or a standard AEAD.
local M = {APP = "craftdesk.storage.secure.v1", MAX = 65536}
local b = assert(bit32, "CC:Tweaked bit32 required")
local band,bxor,bnot,ror,rol,rshift = b.band,b.bxor,b.bnot,b.rrotate,b.lrotate,b.rshift
local MOD = 4294967296
local function add(...) local s=0; for i=1,select('#',...) do s=s+select(i,...) end; return s%MOD end
local function le(n) return string.char(n%256, math.floor(n/256)%256, math.floor(n/65536)%256, math.floor(n/16777216)%256) end
local function be(n) return le(n):reverse() end
local function word(s,i) local a,c,d,e=s:byte(i,i+3); return a+c*256+d*65536+e*16777216 end
local function bew(s,i) return word(s:sub(i,i+3):reverse(),1) end
local function hex(s) return (s:gsub('.',function(c) return string.format('%02x',c:byte()) end)) end
local function unhex(s) return (s:gsub('..',function(c) return string.char(tonumber(c,16)) end)) end
local function ishex(s,n) return type(s)=='string' and #s==n and not s:find('[^0-9a-f]') end
local K={
0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2}
local function sha(s)
    local n=#s; s=s..'\128'..string.rep('\0',(55-n)%64)..be(math.floor(n*8/MOD))..be(n*8%MOD)
    local H={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
    local w={}
    for pos=1,#s,64 do
        for j=1,16 do w[j]=bew(s,pos+(j-1)*4) end
        for j=17,64 do
            local x,y=w[j-15],w[j-2]
            w[j]=add(w[j-16],bxor(ror(x,7),ror(x,18),rshift(x,3)),w[j-7],bxor(ror(y,17),ror(y,19),rshift(y,10)))
        end
        local a,c,d,e,f,g,h,i=table.unpack(H)
        for j=1,64 do
            local t1=add(i,bxor(ror(f,6),ror(f,11),ror(f,25)),bxor(band(f,g),band(bnot(f),h)),K[j],w[j])
            local t2=add(bxor(ror(a,2),ror(a,13),ror(a,22)),bxor(band(a,c),band(a,d),band(c,d)))
            a,c,d,e,f,g,h,i=add(t1,t2),a,c,d,add(e,t1),f,g,h
        end
        local v={a,c,d,e,f,g,h,i}; for j=1,8 do H[j]=add(H[j],v[j]) end
    end
    for j=1,8 do H[j]=be(H[j]) end; return table.concat(H)
end
local function hmac(key,s)
    if #key>64 then key=sha(key) end
    key=key..string.rep('\0',64-#key)
    local inner,outer={},{}; for i=1,64 do local x=key:byte(i); inner[i]=string.char(bxor(x,0x36)); outer[i]=string.char(bxor(x,0x5c)) end
    return sha(table.concat(outer)..sha(table.concat(inner)..s))
end
local function quarter(x,a,c,d,e)
    x[a]=add(x[a],x[c]); x[e]=rol(bxor(x[e],x[a]),16)
    x[d]=add(x[d],x[e]); x[c]=rol(bxor(x[c],x[d]),12)
    x[a]=add(x[a],x[c]); x[e]=rol(bxor(x[e],x[a]),8)
    x[d]=add(x[d],x[e]); x[c]=rol(bxor(x[c],x[d]),7)
end
local function block(key,counter,nonce)
    local init={0x61707865,0x3320646e,0x79622d32,0x6b206574}
    for i=1,8 do init[i+4]=word(key,4*i-3) end
    init[13]=counter; for i=1,3 do init[i+13]=word(nonce,4*i-3) end
    local x={table.unpack(init)}
    for i=1,10 do
        quarter(x,1,5,9,13); quarter(x,2,6,10,14); quarter(x,3,7,11,15); quarter(x,4,8,12,16)
        quarter(x,1,6,11,16); quarter(x,2,7,12,13); quarter(x,3,8,9,14); quarter(x,4,5,10,15)
    end
    for i=1,16 do x[i]=le(add(x[i],init[i])) end; return table.concat(x)
end
local function crypt(key,nonce,s)
    local out={}; for pos=1,#s,64 do
        local stream=block(key,math.floor((pos-1)/64)+1,nonce); local chunk={}
        for j=1,math.min(64,#s-pos+1) do chunk[j]=string.char(bxor(s:byte(pos+j-1),stream:byte(j))) end
        out[#out+1]=table.concat(chunk)
    end; return table.concat(out)
end
local function equal(a,c)
    if #a~=#c then return false end
    local diff=0; for i=1,#a do diff=b.bor(diff,bxor(a:byte(i),c:byte(i))) end; return diff==0
end
local function integer(n,min,max) return type(n)=='number' and n>=min and n<=max and n%1==0 end
function M.validId(n) return integer(n,0,2147483647) end
local function number(n) return string.format('%.0f',n) end
local function context(client,server,dir) return M.APP..'|'..number(client)..'|'..number(server)..'|'..dir end
function M.keys(secret,client,server)
    local result={}; for _,dir in ipairs({'request','response'}) do
        local ctx=context(client,server,dir)
        result[dir]={enc=hmac(secret,ctx..'|enc'),mac=hmac(secret,ctx..'|mac'),ctx=ctx}
    end; return result
end
local function nonce(n) return string.rep('\0',8)..le(n) end
local function header(k,n) return k.ctx..'|'..number(n)..'|' end
function M.seal(k,n,plain)
    assert(integer(n,1,MOD-1) and type(plain)=='string' and #plain<=M.MAX,'Packet limit')
    local cipher=crypt(k.enc,nonce(n),plain)
    return {app=M.APP,n=n,body=hex(cipher),tag=hex(hmac(k.mac,header(k,n)..cipher))}
end
function M.open(k,msg,limit)
    if type(msg)~='table' or msg.app~=M.APP or not integer(msg.n,1,MOD-1)
        or type(msg.body)~='string' or #msg.body>2*(limit or M.MAX) or #msg.body%2~=0
        or not ishex(msg.body,#msg.body) or not ishex(msg.tag,64) then return nil end
    local cipher=unhex(msg.body)
    if not equal(hmac(k.mac,header(k,msg.n)..cipher),unhex(msg.tag)) then return nil end
    return crypt(k.enc,nonce(msg.n),cipher)
end
-- Counter journal: append and close before using a nonce or accepting a request.
-- Never restore/clone these files with the same keys; rotate after rollback/loss.
local function dir(role) return '/.craftdesk_storage_'..role end
local function path(role,id) return fs.combine(dir(role),'peer_'..number(id)..'.txt') end
local function write(pathname,mode,value)
    local h,err=fs.open(pathname,mode); if not h then error(err or 'Cannot write security state',0) end
    local ok,e=pcall(function() h.write(value); h.close() end)
    if not ok then pcall(h.close); error(e,0) end
end
function M.pair(role,id)
    assert(M.validId(id) and id~=os.getComputerID(),'Invalid peer ID')
    local p=path(role,id); if fs.exists(p) then print('Already paired. Revoke on both sides and use a NEW key to rotate.'); return end
    print('Enter the same fresh 64-digit hex key on both computers:')
    local key=read('*'):lower(); if not ishex(key,64) then print('Invalid key; expected 64 hex digits.'); return end
    fs.makeDir(dir(role)); write(p,'w',key..'\n0\n'); print('Paired peer '..id..'. Keep the key private.')
end
function M.revoke(role,id)
    assert(M.validId(id),'Invalid peer ID'); local p=path(role,id)
    if fs.exists(p) then fs.delete(p); print('Revoked peer '..id..'. Use a NEW key if re-pairing.') else print('Peer not paired.') end
end
function M.load(role,id)
    if not M.validId(id) then return nil,'Invalid peer ID' end
    local p=path(role,id); local h=fs.open(p,'r'); if not h then return nil,'Peer not paired' end
    local s=h.readAll(); h.close()
    local key,rest=s:match('^([0-9a-f]+)\n(.*)$'); if not ishex(key,64) or not rest or rest:sub(-1)~='\n' then return nil,'Corrupt security state; rotate key' end
    local last,first=nil,true
    for line in rest:gmatch('([^\n]*)\n') do
        local n=tonumber(line)
        if not integer(n,0,MOD-1) or line~=number(n) or (first and n~=0) or (not first and n<=last) then return nil,'Corrupt counter; rotate key' end
        first=false; last=n
    end
    if first then return nil,'Missing counter; rotate key' end
    local client,server=id,os.getComputerID(); if role=='client' then client,server=server,client end
    return {path=p,last=last,keys=M.keys(unhex(key),client,server)}
end
function M.peers(role)
    local out={}; if not fs.exists(dir(role)) then return out end
    for _,name in ipairs(fs.list(dir(role))) do
        local id=tonumber(name:match('^peer_(%d+)%.txt$'))
        if M.validId(id) then local peer,err=M.load(role,id); if peer then out[id]=peer else print('Peer '..id..': '..err) end end
    end; return out
end
function M.advance(peer,n)
    if not integer(n,1,MOD-1) or n<=peer.last or peer.broken then return false end
    local ok=pcall(write,peer.path,'a',number(n)..'\n')
    if not ok then peer.broken=true; return false end
    peer.last=n; return true
end
function M.selftest()
    assert(hex(sha('abc'))=='ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad','SHA-256 test')
    assert(hex(hmac(string.rep('\11',20),'Hi There'))=='b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7','HMAC test')
    local key=unhex('000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f')
    assert(hex(block(key,1,unhex('000000090000004a00000000')))=='10f1e7e4d13b5915500fdd1fa32071c4c7d1f4c733c068030422aa9ac3d46c4ed2826446079faa0914c2d705d98b02a2b5129cd1de164eb9cbd083e8a2503c4e','ChaCha20 test')
    return true
end
return M
