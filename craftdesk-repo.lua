-- CraftDesk online package manager 1.0.1, CC:Tweaked
-- Only downloads from the configured public repository. No tokens needed.
local BASE = 'https://raw.githubusercontent.com/Smrots/CraftDesk/main/'
local C=colors
local S=term.current()
local maxBytes=180000
local entries,idx,top={},1,1
local message='R: refresh catalogue'
local confirm=nil
local function check(s) -- Adler-32: corruption check, not cryptographic authentication
  local a,b=1,0
  for i=1,#s do a=(a+s:byte(i))%65521; b=(b+a)%65521 end
  return string.format('%08x',b*65536+a)
end
local function read(path)
  if not fs.exists(path) or fs.isDir(path) then return nil end
  local f=assert(fs.open(path,'r')); local s=f.readAll(); f.close(); return s
end
local function write(path,s)
  local f=assert(fs.open(path,'w')); local ok,e=pcall(f.write,s); f.close(); if not ok then error(e,0) end
end
local function get(path,limit)
  if not http then error('HTTP disabled',0) end
  local r,e,bad=http.get(BASE..path, {['Cache-Control']='no-cache'},true)
  if not r then if bad then bad.close() end; error(e or 'Download failed',0) end
  local ok,body=pcall(function()
    if r.getResponseCode()~=200 then error('HTTP '..r.getResponseCode(),0) end
    local chunks,n={},0
    while true do
      local part=r.read(4096); if not part or #part==0 then break end
      n=n+#part; if n>limit then error('Download too large',0) end
      chunks[#chunks+1]=part
    end
    return table.concat(chunks)
  end)
  r.close(); if not ok then error(body,0) end; return body
end
local function target(id)
  if id=='craftdesk' then return '/craftdesk.lua','core/craftdesk.lua' end
  if id=='catclock' then return '/catclock.lua','packages/catclock.lua' end
  if id=='craftdesk-repo' then return '/craftdesk-repo.lua','craftdesk-repo.lua' end
  return '/craftdesk-apps/'..id..'.lua','packages/'..id..'.lua'
end
local states={}
local function refresh()
  local raw=get('repository.json',24000)
  local data=textutils.unserializeJSON(raw)
  if type(data)~='table' or data.schema~=1 or type(data.packages)~='table' then error('Invalid catalogue',0) end
  local new,seen={},{}
  for _,p in ipairs(data.packages) do
    if type(p)~='table' or type(p.id)~='string' or not p.id:match('^[a-z][a-z0-9%-_]*$') or #p.id>40 or seen[p.id]
       or type(p.version)~='string' or #p.version>20 or not p.version:match('^%d+%.%d+%.%d+$')
       or type(p.name)~='string' or type(p.description)~='string' or type(p.bytes)~='number' or p.bytes%1~=0 or p.bytes<1 or p.bytes>maxBytes
       or type(p.adler32)~='string' or not p.adler32:match('^%x%x%x%x%x%x%x%x$') then error('Invalid package metadata',0) end
    local dest,url=target(p.id); p.dest=dest; p.url=url; seen[p.id]=true; new[#new+1]=p
  end
  if #new==0 or #new>100 then error('Invalid package count',0) end
  states={}; entries=new; idx=math.min(idx,#entries); top=1; message='Catalogue refreshed'
end
local function current(p)
  if states[p.id] then return states[p.id] end
  local s=read(p.dest)
  local state=not s and (fs.exists(p.dest..'.cd-bak') and 'Recover' or 'New') or ((#s==p.bytes and check(s)==p.adler32) and 'Current' or 'Different')
  states[p.id]=state; return state
end
local function validate(s,p)
  if #s~=p.bytes or check(s)~=p.adler32 then error('Size/checksum mismatch',0) end
  local f,e=load(s,'@'..p.dest,'t'); if not f then error('Lua syntax: '..tostring(e),0) end
end
-- Stage first, preserve previous copy, restore on replacement failure.
local function replace(p,s)
  local dest=p.dest; local stage=dest..'.cd-new'; local backup=dest..'.cd-bak'
  if fs.exists(dest) and fs.isDir(dest) then error('Target is a directory',0) end
  if not fs.exists(dest) and fs.exists(backup) then error('Missing target; restore backup first',0) end
  local parent=fs.getDir(dest); if not fs.exists(parent) then fs.makeDir(parent) end
  if fs.exists(stage) then fs.delete(stage) end
  local old=read(dest)
  if fs.getFreeSpace(parent)<#s+(old and #old or 0)+1024 then error('Not enough free space',0) end
  write(stage,s)
  if read(stage)~=s then error('Staging verification failed',0) end
  if old then
    local nextbak=backup..'.tmp'; if fs.exists(nextbak) then fs.delete(nextbak) end
    write(nextbak,old); if read(nextbak)~=old then error('Backup verification failed',0) end
    if fs.exists(backup) then fs.delete(backup) end; fs.move(nextbak,backup)
  end
  local ok,e=pcall(function() if old then fs.delete(dest) end; fs.move(stage,dest) end)
  if not ok then
    if old and not fs.exists(dest) then pcall(fs.copy,backup,dest) end
    error('Replace failed: '..tostring(e),0)
  end
end
local function install(p)
  if current(p)=='Current' then return false end
  local s=get(p.url,p.bytes); validate(s,p); replace(p,s); states[p.id]=nil; return true
end
local function rollback(p)
  local bak=p.dest..'.cd-bak'; local s=read(bak)
  if not s then error('No previous copy',0) end
  local f,e=load(s,'@rollback','t'); if not f then error(e,0) end
  if not fs.exists(p.dest) then fs.copy(bak,p.dest) else replace(p,s) end
  states[p.id]=nil; message='Restored '..p.name..'; restart if running'
end
local function safe(fn)
  local ok,e=pcall(fn); if not ok then message=tostring(e) end
end
local function put(x,y,s,fg,bg)
  local w,h=S.getSize(); if y<1 or y>h or x>w then return end
  S.setCursorPos(x,y); S.setTextColor(fg or C.white); S.setBackgroundColor(bg or C.black); S.write(tostring(s):sub(1,w-x+1))
end
local function draw()
  local w,h=S.getSize(); S.setBackgroundColor(C.black); S.clear(); S.setCursorBlink(false)
  put(1,1,string.rep(' ',w),C.white,C.gray); put(1,1,'CraftDesk / Online',C.cyan,C.gray)
  local rows=math.max(1,h-7); if idx<top then top=idx end; if idx>=top+rows then top=idx-rows+1 end
  for i=top,math.min(#entries,top+rows-1) do
    local p=entries[i]; local y=i-top+3; local bg=i==idx and C.gray or C.black
    put(1,y,string.rep(' ',w),C.white,bg)
    local state=current(p); put(1,y,p.name..' '..p.version,C.white,bg)
    if w>=30 then put(w-9,y,state,state=='Current' and C.lime or C.yellow,bg) end
  end
  local p=entries[idx]; if p then put(1,h-4,p.description,C.lightGray); put(1,h-3,current(p)..' | '..p.bytes..' bytes | '..(fs.exists(p.dest..'.cd-bak') and 'Backup' or 'No backup'),C.lightGray) end
  put(1,h-2,'[R]efresh [I]nstall [U]pdate all',C.cyan)
  put(1,h-1,'[B] Rollback [Q] Exit',C.cyan)
  put(1,h,message,C.yellow)
end
local function action(a)
  if a=='q' then return false end
  if a=='r' then confirm=nil; safe(refresh); return true end
  local p=entries[idx]
  if not p then message='Refresh catalogue first'; return true end
  if a=='i' or a=='u' or a=='b' then
    local key=a..':'..(a=='u' and 'all' or p.id)
    if confirm~=key then confirm=key; message='Press '..a:upper()..' again to confirm'; return true end
    confirm=nil
    safe(function()
      if a=='i' then message=install(p) and 'Installed '..p.name..'; restart if running' or 'Already current'
      elseif a=='b' then rollback(p)
      else
        local done=0; local errors=0; local last=''
        for _,pkg in ipairs(entries) do
          if fs.exists(pkg.dest) then
            local ok,changed=pcall(install,pkg)
            if ok and changed then done=done+1 elseif not ok then errors=errors+1; last=tostring(changed) end
          end
        end
        message='Updated '..done..'; errors '..errors..(errors>0 and ': '..last or '; restart if running')
      end
    end)
  end
  return true
end
local function main()
  message='Connecting to repository...'; draw(); safe(refresh)
  while true do
    draw(); local e,a,b,c=os.pullEventRaw()
    if e=='terminate' or (e=='key' and a==keys.escape) then break end
    if e=='char' then if not action(a:lower()) then break end
    elseif e=='key' then
      if a==keys.up then idx=math.max(1,idx-1); confirm=nil
      elseif a==keys.down then idx=math.min(math.max(1,#entries),idx+1); confirm=nil
      elseif a==keys.enter then action('i') end
    elseif e=='mouse_scroll' then idx=math.max(1,math.min(math.max(1,#entries),idx+a)); confirm=nil
    elseif e=='mouse_click' and a==1 then
      local w,h=S.getSize()
      if c>=3 and c<=h-5 then idx=math.max(1,math.min(math.max(1,#entries),top+c-3)); confirm=nil
      elseif c==h-2 then if b<=10 then action('r') elseif b<=21 then action('i') else action('u') end
      elseif c==h-1 then if b<=13 then action('b') else break end end
    end
  end
end
local ok,e=pcall(main); S.setBackgroundColor(C.black); S.setTextColor(C.white); S.clear(); S.setCursorPos(1,1)
if not ok then printError(e) end
