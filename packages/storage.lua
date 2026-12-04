-- CraftDesk Storage 1.0.0 package launcher. Generated payloads retain the tested sources.
local bundled = {
    ["storage_server.lua"] = [====[
-- CraftDesk Storage 0.3.0: experimental encrypted read-only server.
-- Usage: storage_server [run [cache seconds] | pair ID | revoke ID | selftest]
local args = {...}
local function loadSecurity()
    local p = fs.combine(fs.getDir(shell.getRunningProgram()), "storage_security.lua")
    local chunk, err = loadfile(p)
    if not chunk then error(err, 0) end
    local security = chunk()
    security.selftest()
    return security
end
local ok, S = pcall(loadSecurity)
if not ok then print("Security module failed: " .. tostring(S)) return end
if args[1] == "selftest" then print("Cryptographic known-answer tests passed.") return end
if args[1] == "pair" or args[1] == "revoke" then
    local id = tonumber(args[2]); if not S.validId(id) then print("Supply a valid peer ID") return end
    local success, err = pcall(S[args[1]], "server", id)
    if not success then print("Pairing error: " .. tostring(err)) end
    return
end
if args[1] and args[1] ~= "run" then print("Usage: storage_server [run [cache seconds] | pair ID | revoke ID | selftest]") return end
local cacheSeconds = tonumber(args[2] or "2")
if not cacheSeconds or cacheSeconds < 0 or cacheSeconds > 3600 then print("Invalid cache interval") return end
local peers = S.peers("server")
if not next(peers) then print("No paired clients. Run storage_server pair ID") return end
local recipePath = fs.combine(fs.getDir(shell.getRunningProgram()), "storage_recipes.lua")
local recipeChunk, recipeError = loadfile(recipePath)
if not recipeChunk then
    print("Cannot load storage_recipes.lua: " .. tostring(recipeError))
    return
end
local loaded, recipes = pcall(recipeChunk)
if not loaded or type(recipes) ~= "table" then
    print("Invalid storage_recipes.lua: " .. tostring(recipes))
    return
end
local function positiveInteger(n)
    return type(n) == "number" and n > 0 and n < math.huge and n % 1 == 0
end
local inputs, outputs = {}, {}
for index, r in ipairs(recipes) do
    if type(r) ~= "table" or type(r.input) ~= "string" or r.input == ""
        or type(r.output) ~= "string" or r.output == "" or r.output == r.input
        or type(r.label) ~= "string" or r.label == ""
        or not positiveInteger(r.cost) or not positiveInteger(r.yield)
        or inputs[r.input] or outputs[r.output] then
        print("Invalid or duplicate recipe #" .. index)
        return
    end
    inputs[r.input], outputs[r.output] = true, true
end
for input in pairs(inputs) do
    if outputs[input] then print("Chained recipes are not supported: " .. input) return end
end
local function calculateResources(items)
    local resources = {}
    for _, r in ipairs(recipes) do
        local essence = items[r.input] or 0
        local batches = math.floor(essence / r.cost)
        if batches > 0 then
            local stored = items[r.output] or 0
            local craftable = batches * r.yield
            resources[#resources + 1] = {
                label = r.label, output = r.output, input = r.input,
                essence = essence, cost = r.cost, yield = r.yield,
                stored = stored, craftable = craftable,
                potential = stored + craftable,
                remainder = essence - batches * r.cost,
            }
        end
    end
    return resources
end

local modem
for _, side in ipairs(rs.getSides()) do
    if peripheral.hasType(side, "modem") and peripheral.call(side, "isWireless") then
        modem = side
        break
    end
end
if not modem then print("No wireless modem found.") return end
rednet.open(modem)

local function scan()
    local result = {items = {}, scanned = 0, failed = {}, total = 0}
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, "inventory") then
            local ok, slots = pcall(peripheral.call, name, "list")
            if ok and type(slots) == "table" then
                result.scanned = result.scanned + 1
                for _, item in pairs(slots) do
                    result.items[item.name] = (result.items[item.name] or 0) + item.count
                    result.total = result.total + item.count
                end
            else
                result.failed[#result.failed + 1] = name
                print("Scan failed: " .. name)
            end
        end
    end
    result.resources = calculateResources(result.items)
    return result
end

local cached, cachedAt
local dropped, nextLog = 0, 0
local window, attempts = -1, 0
local function reject()
    dropped = dropped + 1
    local now = os.clock()
    if now >= nextLog then print("Rejected packets: " .. dropped); dropped = 0; nextLog = now + 5 end
end
local function inventory()
    local age = cachedAt and (os.clock() - cachedAt) or math.huge
    if not cached or age >= cacheSeconds then
        local success, result = pcall(scan)
        if success then
            cached, cachedAt = result, os.clock(); age = 0
            print("Scanned " .. result.scanned .. " inventories; " .. result.total .. " items")
        else
            cached, cachedAt = nil, nil; print("Scan error: " .. tostring(result))
        end
    end
    if cached then return {data = cached, age = age} end
    return {error = "Inventory scan failed"}
end
local function handle(sender, msg)
    if type(msg) ~= "table" or msg.app ~= S.APP then return end
    local peer = peers[sender]
    if not peer or peer.broken or type(msg.n) ~= "number" or msg.n <= peer.last then reject(); return end
    -- Bound the number of expensive authentication attempts, including spoofed IDs.
    local second = math.floor(os.clock())
    if second ~= window then window, attempts = second, 0 end
    if attempts >= 12 then reject(); return end
    attempts = attempts + 1
    local plain = S.open(peer.keys.request, msg, 32)
    if plain ~= "inventory" then reject(); return end
    -- Persist the high-water mark BEFORE responding: never reuse a response nonce.
    if not S.advance(peer, msg.n) then print("Security state write failed; peer disabled: " .. sender); return end
    local now = os.clock()
    local response
    if peer.lastRequest and now - peer.lastRequest < 0.5 then
        response = {error = "Rate limit: wait a moment and refresh"}
    else
        peer.lastRequest = now; response = inventory()
    end
    local payload = textutils.serializeJSON(response)
    if #payload > S.MAX then payload = textutils.serializeJSON({error = "Inventory exceeds secure packet size; pagination required"}) end
    local packet = S.seal(peer.keys.response, msg.n, payload)
    print("Authenticated reply to " .. sender .. ": " .. tostring(rednet.send(sender, packet)))
end
print("CraftDesk Storage 0.3.0 / SERVER")
print("Encrypted read-only; experimental")
print("Server ID: " .. os.getComputerID() .. " | Wireless: " .. modem)
print("Cache: " .. cacheSeconds .. "s | Recipes: " .. #recipes)
for id in pairs(peers) do print("Paired client: " .. id) end
print("Listening (Ctrl+T to stop)...")
while true do
    local sender, msg = rednet.receive()
    local success, err = pcall(handle, sender, msg)
    if not success then if tostring(err) == "Terminated" then error(err, 0) end; print("Request failed: " .. tostring(err)) end
end
]====],
    ["storage_client.lua"] = [====[
-- CraftDesk Storage 0.4.0: graphical encrypted read-only client.
-- Usage: storage_client [server ID] [timeout seconds] [refresh seconds] | pair ID | revoke ID | selftest
local args = {...}
local function loadSecurity()
    local p = fs.combine(fs.getDir(shell.getRunningProgram()), "storage_security.lua")
    local chunk, err = loadfile(p)
    if not chunk then error(err, 0) end
    local security = chunk()
    security.selftest()
    return security
end
local ok, S = pcall(loadSecurity)
if not ok then print("Security module failed: " .. tostring(S)) return end
if args[1] == "selftest" then print("Cryptographic known-answer tests passed.") return end
if args[1] == "pair" or args[1] == "revoke" then
    local id = tonumber(args[2]); if not S.validId(id) then print("Supply a valid peer ID") return end
    local success, err = pcall(S[args[1]], "client", id)
    if not success then print("Pairing error: " .. tostring(err)) end
    return
end
local serverId = tonumber(args[1] or "0")
local timeout = tonumber(args[2] or "20")
local interval = tonumber(args[3] or "30")
if not interval or interval < 0 or (interval > 0 and interval < 2) or interval > 3600 then print("Refresh interval: 0 (off) or 2-3600 seconds") return end
if not S.validId(serverId) or not timeout or timeout <= 0 or timeout > 300 then print("Invalid server ID or timeout") return end
local peer, loadError = S.load("client", serverId)
if not peer then print(loadError .. ". Run storage_client pair " .. serverId .. " if unpaired.") return end
local modem
for _, side in ipairs(rs.getSides()) do
    if peripheral.hasType(side, "modem") and peripheral.call(side, "isWireless") then
        modem = side
        break
    end
end
if not modem then print("No wireless modem found.") return end
local wasOpen = rednet.isOpen(modem)
rednet.open(modem)


-- All traffic uses the unchanged v0.3 secure wire format. UI never shares keys.
local data, receivedAt, snapshotAge, pending, deadlineTimer, refreshTimer, heartbeat
local status, failure = "connecting", nil
local auto = interval > 0
local refreshInterval = auto and interval or 30
local lastSend = -math.huge
local view, query, focused, sortMode, offset = "items", "", false, 1, 0
local sortLabels = {"Name A-Z", "Name Z-A", "Qty high", "Qty low"}
local oldRows, hit, listInfo = {}, {}, {}
local running, fatal = true, false
local w, h
local C = {white="0", black="f", gray="7", light="8", cyan="9", blue="b", lime="5", yellow="4", red="e"}
local function number(n) return string.format("%.0f", n) end
local function validCount(n) return type(n)=="number" and n>=0 and n<math.huge and n%1==0 end
local function clean(s) return (tostring(s):gsub("[%z\1-\31\127]", "?")) end
local function fit(s,n)
    s=clean(s); if n<=0 then return "" end
    if #s>n then return n>1 and s:sub(1,n-1).."~" or s:sub(1,1) end
    return s
end
local function itemName(id)
    local s=id:match(":(.+)$") or id
    return (s:gsub("_", " "):gsub("(%a)([%w]*)", function(a,b) return a:upper()..b end))
end
local function validate(d, age)
    if type(d)~="table" or type(d.items)~="table" or type(d.failed)~="table" or not validCount(d.scanned)
        or not validCount(d.total) or type(age)~="number" or age<0 or age>=math.huge or age~=age then return false end
    for name,count in pairs(d.items) do if type(name)~="string" or not validCount(count) then return false end end
    if d.resources~=nil then
        if type(d.resources)~="table" then return false end
        for _,r in ipairs(d.resources) do
            if type(r)~="table" or type(r.label)~="string" or type(r.output)~="string" or type(r.input)~="string"
                or not validCount(r.stored) or not validCount(r.craftable) or not validCount(r.potential) then return false end
        end
    end
    return true
end
local function cancelTimer(id) if id then os.cancelTimer(id) end end
local function schedule()
    cancelTimer(refreshTimer); refreshTimer=nil
    if auto and not fatal then refreshTimer=os.startTimer(refreshInterval) end
end
local function failed(msg, permanent)
    cancelTimer(deadlineTimer); deadlineTimer=nil; pending=nil
    failure=clean(msg); status="offline"; fatal=permanent or false; schedule()
end
local function startRequest()
    if pending or fatal or os.clock()-lastSend<0.75 then return end
    cancelTimer(refreshTimer); refreshTimer=nil
    local n=peer.last+1
    if not S.advance(peer,n) then failed("Counter write failed; rotate key",true); return end
    local packet=S.seal(peer.keys.request,n,"inventory")
    lastSend=os.clock(); pending=n; status="connecting"; failure=nil
    if not rednet.send(serverId,packet) then failed("Could not send request"); return end
    deadlineTimer=os.startTimer(timeout)
end
local function receive(sender,msg)
    if not pending or sender~=serverId or type(msg)~="table" or msg.app~=S.APP or msg.n~=pending then return false end
    local plain=S.open(peer.keys.response,msg)
    if not plain then return false end
    local ok,result=pcall(textutils.unserializeJSON,plain)
    if not ok or type(result)~="table" then failed("Invalid authenticated response"); return true end
    if result.error then failed(tostring(result.error)); return true end
    if not validate(result.data,result.age) then failed("Invalid inventory data"); return true end
    cancelTimer(deadlineTimer); deadlineTimer=nil; pending=nil
    data=result.data; receivedAt=os.clock(); snapshotAge=result.age
    status="online"; failure=nil; schedule(); return true
end
local function rowsForView()
    local out, duplicates={},{}
    if not data then return out end
    if view=="items" then
        for id in pairs(data.items) do local label=itemName(id); duplicates[label]=(duplicates[label] or 0)+1 end
        for id,count in pairs(data.items) do
            local label=itemName(id)
            if duplicates[label]>1 then label=label.." ("..(id:match("^([^:]+):") or id)..")" end
            out[#out+1]={name=label,id=id,count=count}
        end
    else
        for _,r in ipairs(data.resources or {}) do
            if r.craftable>0 then out[#out+1]={name=r.label,id=r.output,searchId=r.input,count=r.craftable,stored=r.stored,craftable=r.craftable,potential=r.potential} end
        end
    end
    local q=query:lower()
    local filtered={}
    for _,r in ipairs(out) do
        if q=="" or r.name:lower():find(q,1,true) or r.id:lower():find(q,1,true) or (r.searchId and r.searchId:lower():find(q,1,true)) then filtered[#filtered+1]=r end
    end
    table.sort(filtered,function(a,b)
        if sortMode==3 and a.count~=b.count then return a.count>b.count end
        if sortMode==4 and a.count~=b.count then return a.count<b.count end
        local an,bn=a.name:lower(),b.name:lower()
        if an~=bn then if sortMode==2 then return an>bn else return an<bn end end
        return a.id<b.id
    end)
    return filtered
end
local frame
local function line(y,bg,fg)
    if y<1 or y>h then return end
    frame[y]={string.rep(" ",w),string.rep(fg or C.white,w),string.rep(bg or C.black,w)}
end
local function put(x,y,s,fg,bg,max)
    if y<1 or y>h or x>w or x<1 then return end
    s=fit(s,math.min(w-x+1,max or w)); local n=#s; if n==0 then return end
    local r=frame[y]
    r[1]=r[1]:sub(1,x-1)..s..r[1]:sub(x+n)
    if fg then r[2]=r[2]:sub(1,x-1)..string.rep(fg,n)..r[2]:sub(x+n) end
    if bg then r[3]=r[3]:sub(1,x-1)..string.rep(bg,n)..r[3]:sub(x+n) end
end
local function button(x,y,label,action,active)
    if x+#label-1>w then return x end
    put(x,y,label,active and C.black or C.white,active and C.cyan or C.gray)
    hit[#hit+1]={x=x,y=y,last=x+#label-1,action=action}
    return x+#label+1
end
local function right(y,value,width,x,fg)
    local s=number(value); put(x+width-#s,y,s,fg,nil,#s)
end
local function render()
    local nw,nh=term.getSize()
    if nw~=w or nh~=h then w,h=nw,nh; oldRows={} end
    frame={}; hit={}; for y=1,h do line(y,C.black,C.white) end
    term.setCursorBlink(false)
    if w<25 or h<14 then
        put(1,1,"Terminal too small",C.yellow); put(1,2,"Resize or Q to quit")
        listInfo={page=1,max=0,first=1,last=0}
    else
        line(1,C.blue); put(2,1,w>=37 and "CraftDesk | Storage 0.4" or "CraftDesk Storage",C.white,nil,w-5)
        button(w-2,1," X ","quit",false)
        local age=data and math.max(0,math.floor(snapshotAge+os.clock()-receivedAt))
        local st,sc
        if status=="online" then st="SECURE | "..age.."s old"; sc=C.lime
        elseif status=="connecting" then st=data and ("REFRESHING | "..age.."s old") or "CONNECTING..."; sc=C.yellow
        else st=data and ("OFFLINE | STALE "..age.."s") or "OFFLINE"; sc=C.red end
        if data and #data.failed>0 then st=st.." | PARTIAL"; sc=C.yellow end
        put(1,2,st,sc)
        local sid="ID "..serverId; if #st+#sid+2<=w then put(w-#sid+1,2,sid,C.light) end
        if failure then put(1,3,failure,C.yellow)
        elseif data then
            local summary="Inv: "..number(data.scanned).."  Items: "..number(data.total)
            if #data.failed>0 then summary="PARTIAL: "..#data.failed.." failed" end
            put(1,3,summary,C.light)
        else put(1,3,"Waiting for inventory",C.light) end
        local x=button(1,4," Inventory ","items",view=="items")
        button(x,4," Craftable ","resources",view=="resources")
        line(5,focused and C.blue or C.gray)
        local prefix="Search: "; put(1,5,prefix,C.white)
        local room=w-#prefix-4; local text=query
        if #text>room then text=text:sub(-room) end
        put(#prefix+1,5,text=="" and (focused and "_" or (room>=16 and "type / to search" or "/ to search")) or text,C.white,nil,room)
        button(w-2,5," X ","clear",false)
        hit[#hit+1]={x=1,y=5,last=w-3,action="search"}
        local entries=rowsForView()
        local qtyWidth=5
        local widths={6,9,9}
        for _,r in ipairs(entries) do
            qtyWidth=math.max(qtyWidth,#number(r.count))
            if view=="resources" then
                for j,v in ipairs({r.stored,r.craftable,r.potential}) do widths[j]=math.max(widths[j],#number(v)) end
            end
        end
        local compact=view=="resources" and w-(widths[1]+widths[2]+widths[3]+4)<10
        local stride=compact and 4 or 1
        local first,last=8,h-3
        local page=math.max(1,math.floor((last-first+1)/stride))
        
        local maxOffset=math.max(0,#entries-page)
        offset=math.max(0,math.min(offset,maxOffset))
        listInfo={page=page,max=maxOffset,first=first,last=last}
        local sortText="Sort: "..sortLabels[sortMode]
        button(1,6,sortText,"sort",false)
        local matches=tostring(#entries).." rows"; put(math.max(#sortText+2,w-#matches+1),6,matches,C.light)
        line(7,C.gray)
        local nameWidth, cols
        if view=="items" then
            nameWidth=math.max(1,w-qtyWidth-2); put(1,7,"Item",C.white); put(w-qtyWidth+1,7,"Qty",C.white)
        elseif compact then put(1,7,"Resource / quantities",C.white)
        else
            nameWidth=math.max(1,w-widths[1]-widths[2]-widths[3]-3)
            cols={nameWidth+2,nameWidth+3+widths[1],nameWidth+4+widths[1]+widths[2]}
            put(1,7,"Resource",C.white,nil,nameWidth); put(cols[1],7,"Stored"); put(cols[2],7,"Craftable"); put(cols[3],7,"Potential")
        end
        for j=1,page do
            local r=entries[offset+j]; local y=first+(j-1)*stride
            if r and y<=last then
                local bg=j%2==0 and C.gray or C.black
                for k=0,stride-1 do line(y+k,bg) end
                if view=="items" then
                    put(1,y,r.name,C.white,nil,nameWidth); right(y,r.count,qtyWidth,w-qtyWidth+1,C.cyan)
                elseif compact then
                    put(1,y,r.name,C.white)
                    put(2,y+1,"Stored: "..number(r.stored),C.light)
                    local makeLabel=(#number(r.craftable)+11>w-1) and "Make: " or "Craftable: "
                    local totalLabel=(#number(r.potential)+11>w-1) and "Total: " or "Potential: "
                    put(2,y+2,makeLabel..number(r.craftable),C.lime)
                    put(2,y+3,totalLabel..number(r.potential),C.cyan)
                else
                    put(1,y,r.name,C.white,nil,nameWidth)
                    right(y,r.stored,widths[1],cols[1],C.light); right(y,r.craftable,widths[2],cols[2],C.lime); right(y,r.potential,widths[3],cols[3],C.cyan)
                end
            end
        end
        if #entries==0 then
            local message=not data and "No snapshot received" or query~="" and "No matching resources" or view=="items" and "Inventory is empty" or (data.resources==nil and "Recipe data unavailable" or "No complete essence recipes")
            put(1,first,message,C.light)
        end
        line(h-2,C.gray)
        local pageText=#entries>0 and (offset+1).."-"..math.min(offset+page,#entries).." / "..#entries or "0 / 0"
        put(1,h-2,pageText,C.white,nil,w-9)
        button(w-7,h-2," < ","up",false); button(w-3,h-2," > ","down",false)
        local a=button(1,h-1," Refresh ","refresh",false)
        local autoLabel=auto and " Auto:ON " or " Auto:OFF "
        a=button(a,h-1,autoLabel,"auto",auto)
        if w>=32 then button(a,h-1," Sort ","sort",false) end
        put(1,h,focused and "Enter: done | Esc: cancel" or (w>=48 and "R refresh | / search | Tab view | S sort | Q quit" or "/ Find Tab View Q Quit"),C.light)
    end
    for y=1,h do
        local r=frame[y]; local old=oldRows[y]
        if not old or r[1]~=old[1] or r[2]~=old[2] or r[3]~=old[3] then term.setCursorPos(1,y); term.blit(r[1],r[2],r[3]) end
    end
    oldRows=frame
end
local function action(a)
    if a=="quit" then running=false
    elseif a=="items" or a=="resources" then view=a; offset=0; focused=false
    elseif a=="switch" then view=view=="items" and "resources" or "items"; offset=0; focused=false
    elseif a=="search" then focused=true
    elseif a=="clear" then query=""; offset=0; focused=false
    elseif a=="sort" then sortMode=sortMode%#sortLabels+1; offset=0
    elseif a=="auto" then auto=not auto; schedule()
    elseif a=="refresh" then startRequest()
    elseif a=="up" then offset=offset-listInfo.page
    elseif a=="down" then offset=offset+listInfo.page end
end
local function loop()
    startRequest(); heartbeat=os.startTimer(1); render()
    while running do
        local e,a,b,c=os.pullEventRaw()
        local changed=true
        if e=="terminate" then running=false
        elseif e=="rednet_message" then changed=receive(a,b)
        elseif e=="timer" then
            if a==deadlineTimer then failed("No authenticated response")
            elseif a==refreshTimer then refreshTimer=nil; startRequest(); if not pending then schedule() end
            elseif a==heartbeat then heartbeat=os.startTimer(1) end
        elseif e=="mouse_click" and a==1 then
            for _,r in ipairs(hit) do if c==r.y and b>=r.x and b<=r.last then action(r.action); break end end
        elseif e=="mouse_scroll" then offset=offset+a
        elseif e=="char" then
            if focused then if #query<100 then query=query..a; offset=0 end
            else local k=a:lower(); local map={q="quit",r="refresh",s="sort",a="auto",i="items",c="resources",["/"]="search"}; if map[k] then action(map[k]) end end
        elseif e=="paste" and focused then query=(query..clean(a)):sub(1,100); offset=0
        elseif e=="key" then
            if focused then
                if a==keys.backspace then query=query:sub(1,-2); offset=0
                elseif a==keys.enter then focused=false
                elseif a==keys.escape then query=""; offset=0; focused=false end
            else
                if a==keys.enter then action("refresh") elseif a==keys.tab then action("switch")
                elseif a==keys.up then offset=offset-1 elseif a==keys.down then offset=offset+1
                elseif a==keys.pageUp then action("up") elseif a==keys.pageDown then action("down")
                elseif a==keys.home then offset=0 elseif a==keys["end"] then offset=listInfo.max end
            end
        end
        if running and changed and (e=="timer" or e=="rednet_message" or e=="mouse_click" or e=="mouse_scroll" or e=="key" or e=="char" or e=="paste" or e=="term_resize") then render() end
    end
end
local success,err=pcall(loop)
cancelTimer(deadlineTimer); cancelTimer(refreshTimer); cancelTimer(heartbeat)
if not wasOpen then rednet.close(modem) end
term.setCursorBlink(false); term.setBackgroundColor(colors.black); term.setTextColor(colors.white); term.clear(); term.setCursorPos(1,1)
if not success then print("Storage client stopped: "..tostring(err)) end
]====],
    ["storage_security.lua"] = [====[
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
    local key,rest=s:match('^([0-9a-f]+)\n(.*)
}
local root = "/craftdesk-data/storage/1.0.0"
local function readFile(path)
    if fs.isDir(path) then error("Expected file: " .. path, 0) end
    if not fs.exists(path) then return nil end
    local f = assert(fs.open(path, "r")); local s = f.readAll(); f.close(); return s
end
local function ensure(name, editable)
    local path = fs.combine(root, name)
    local old = readFile(path)
    if old then
        if not editable and old ~= bundled[name] then error("Runtime file differs: " .. path .. ". Stop Storage and remove only that source file to reinstall it.", 0) end
        return path
    end
    fs.makeDir(root)
    local stage = path .. ".new"
    if fs.exists(stage) then fs.delete(stage) end
    local f = assert(fs.open(stage, "w")); f.write(bundled[name]); f.close()
    if readFile(stage) ~= bundled[name] then error("Runtime verification failed: " .. name, 0) end
    fs.move(stage, path)
    return path
end
local function launch(role, ...)
    ensure("storage_security.lua")
    if role == "server" then ensure("storage_recipes.lua", true) end
    local path = ensure("storage_" .. role .. ".lua")
    return shell.run(path, ...)
end
local function validId(value)
    local n = tonumber(value)
    return n and n >= 0 and n <= 2147483647 and n % 1 == 0 and n ~= os.getComputerID()
end
local function peerId(role, supplied, selectExisting)
    if supplied ~= nil then
        if validId(supplied) then return tostring(tonumber(supplied)) end
        print("Invalid computer ID."); return nil
    end
    local ids = {}
    local dir = "/.craftdesk_storage_" .. role
    if selectExisting and fs.exists(dir) and fs.isDir(dir) then
        for _, name in ipairs(fs.list(dir)) do
            local id = name:match("^peer_(%d+)%.txt$")
            if id and validId(id) then ids[#ids + 1] = tonumber(id) end
        end
        table.sort(ids)
        if #ids == 1 then return tostring(ids[1]) end
        if #ids > 1 then print("Paired IDs: " .. table.concat(ids, ", ")) end
    end
    write(role == "client" and "Server ID (blank cancels): " or "Client ID (blank cancels): ")
    local value = read()
    if value == "" then return nil end
    if not validId(value) then print("Invalid computer ID."); return nil end
    return tostring(tonumber(value))
end
local function run(command, id, ...)
    if command == "server" then
        if id then return launch("server", "run", id) end
        return launch("server")
    elseif command == "client" then
        local peer = peerId("client", id, true)
        if peer then return launch("client", peer, ...) end
    elseif command == "selftest" then
        return launch("client", "selftest")
    else
        local action, role = command:match("^(%a+)%-(%a+)$")
        if (action == "pair" or action == "revoke") and (role == "server" or role == "client") then
            local peer = peerId(role, id, action == "revoke")
            if peer then return launch(role, action, peer) end
        else
            print("Usage: storage [client [ID [timeout [refresh]]] | server [cache] | pair-client ID | pair-server ID | revoke-client ID | revoke-server ID | selftest]")
        end
    end
end
local args = {...}
if #args > 0 then return run(table.unpack(args)) end
term.setBackgroundColor(colors.black); term.setTextColor(colors.white); term.clear(); term.setCursorPos(1, 1)
term.setTextColor(colors.cyan); print("CraftDesk Storage 1.0.0"); term.setTextColor(colors.white)
print("Computer ID: " .. os.getComputerID()); print("")
print("1  Open inventory client")
print("2  Start storage server")
print("3  Pair with server (client)")
print("4  Register client (server)")
print("5  Revoke server (client)")
print("6  Revoke client (server)")
print("7  Run crypto self-test")
print("Q  Exit")
write("Select [1]: ")
local choice = read():lower()
local commands = { ["1"] = "client", ["2"] = "server", ["3"] = "pair-client", ["4"] = "pair-server", ["5"] = "revoke-client", ["6"] = "revoke-server", ["7"] = "selftest", [""] = "client" }
if choice == "q" then return end
if commands[choice] then
    local ok, err = pcall(run, commands[choice])
    if not ok then if tostring(err) == "Terminated" then error(err, 0) end; print(tostring(err)) end
else print("Unknown selection.") end
if choice ~= "1" and choice ~= "" and choice ~= "2" then print("Press Enter to return."); read() end
); if not ishex(key,64) or not rest or rest:sub(-1)~='\n' then return nil,'Corrupt security state; rotate key' end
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
        local id=tonumber(name:match('^peer_(%d+)%.txt
}
local root = "/craftdesk-data/storage/1.0.0"
local function readFile(path)
    if fs.isDir(path) then error("Expected file: " .. path, 0) end
    if not fs.exists(path) then return nil end
    local f = assert(fs.open(path, "r")); local s = f.readAll(); f.close(); return s
end
local function ensure(name, editable)
    local path = fs.combine(root, name)
    local old = readFile(path)
    if old then
        if not editable and old ~= bundled[name] then error("Runtime file differs: " .. path .. ". Stop Storage and remove only that source file to reinstall it.", 0) end
        return path
    end
    fs.makeDir(root)
    local stage = path .. ".new"
    if fs.exists(stage) then fs.delete(stage) end
    local f = assert(fs.open(stage, "w")); f.write(bundled[name]); f.close()
    if readFile(stage) ~= bundled[name] then error("Runtime verification failed: " .. name, 0) end
    fs.move(stage, path)
    return path
end
local function launch(role, ...)
    ensure("storage_security.lua")
    if role == "server" then ensure("storage_recipes.lua", true) end
    local path = ensure("storage_" .. role .. ".lua")
    return shell.run(path, ...)
end
local function validId(value)
    local n = tonumber(value)
    return n and n >= 0 and n <= 2147483647 and n % 1 == 0 and n ~= os.getComputerID()
end
local function peerId(role, supplied, selectExisting)
    if supplied ~= nil then
        if validId(supplied) then return tostring(tonumber(supplied)) end
        print("Invalid computer ID."); return nil
    end
    local ids = {}
    local dir = "/.craftdesk_storage_" .. role
    if selectExisting and fs.exists(dir) and fs.isDir(dir) then
        for _, name in ipairs(fs.list(dir)) do
            local id = name:match("^peer_(%d+)%.txt$")
            if id and validId(id) then ids[#ids + 1] = tonumber(id) end
        end
        table.sort(ids)
        if #ids == 1 then return tostring(ids[1]) end
        if #ids > 1 then print("Paired IDs: " .. table.concat(ids, ", ")) end
    end
    write(role == "client" and "Server ID (blank cancels): " or "Client ID (blank cancels): ")
    local value = read()
    if value == "" then return nil end
    if not validId(value) then print("Invalid computer ID."); return nil end
    return tostring(tonumber(value))
end
local function run(command, id, ...)
    if command == "server" then
        if id then return launch("server", "run", id) end
        return launch("server")
    elseif command == "client" then
        local peer = peerId("client", id, true)
        if peer then return launch("client", peer, ...) end
    elseif command == "selftest" then
        return launch("client", "selftest")
    else
        local action, role = command:match("^(%a+)%-(%a+)$")
        if (action == "pair" or action == "revoke") and (role == "server" or role == "client") then
            local peer = peerId(role, id, action == "revoke")
            if peer then return launch(role, action, peer) end
        else
            print("Usage: storage [client [ID [timeout [refresh]]] | server [cache] | pair-client ID | pair-server ID | revoke-client ID | revoke-server ID | selftest]")
        end
    end
end
local args = {...}
if #args > 0 then return run(table.unpack(args)) end
term.setBackgroundColor(colors.black); term.setTextColor(colors.white); term.clear(); term.setCursorPos(1, 1)
term.setTextColor(colors.cyan); print("CraftDesk Storage 1.0.0"); term.setTextColor(colors.white)
print("Computer ID: " .. os.getComputerID()); print("")
print("1  Open inventory client")
print("2  Start storage server")
print("3  Pair with server (client)")
print("4  Register client (server)")
print("5  Revoke server (client)")
print("6  Revoke client (server)")
print("7  Run crypto self-test")
print("Q  Exit")
write("Select [1]: ")
local choice = read():lower()
local commands = { ["1"] = "client", ["2"] = "server", ["3"] = "pair-client", ["4"] = "pair-server", ["5"] = "revoke-client", ["6"] = "revoke-server", ["7"] = "selftest", [""] = "client" }
if choice == "q" then return end
if commands[choice] then
    local ok, err = pcall(run, commands[choice])
    if not ok then if tostring(err) == "Terminated" then error(err, 0) end; print(tostring(err)) end
else print("Unknown selection.") end
if choice ~= "1" and choice ~= "" and choice ~= "2" then print("Press Enter to return."); read() end
))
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
]====],
    ["storage_recipes.lua"] = [====[
-- CraftDesk Storage 0.2.0: configurable single-ingredient recipes.
-- Each input and output must be unique; counts must be positive integers.
-- Defaults: Mystical Agriculture recipes in FTB Evolution 2.
-- Check JEI before using with a different pack/version.
return {
    {input = "mysticalagriculture:iron_essence", cost = 8,
     output = "minecraft:iron_ingot", yield = 6, label = "Iron Ingot"},
    {input = "mysticalagriculture:gold_essence", cost = 8,
     output = "minecraft:gold_ingot", yield = 4, label = "Gold Ingot"},
    {input = "mysticalagriculture:diamond_essence", cost = 9,
     output = "minecraft:diamond", yield = 1, label = "Diamond"},
    {input = "mysticalagriculture:netherite_essence", cost = 8,
     output = "minecraft:netherite_ingot", yield = 1, label = "Netherite Ingot"},
}
]====],
}
local root = "/craftdesk-data/storage/1.0.0"
local function readFile(path)
    if fs.isDir(path) then error("Expected file: " .. path, 0) end
    if not fs.exists(path) then return nil end
    local f = assert(fs.open(path, "r")); local s = f.readAll(); f.close(); return s
end
local function ensure(name, editable)
    local path = fs.combine(root, name)
    local old = readFile(path)
    if old then
        if not editable and old ~= bundled[name] then error("Runtime file differs: " .. path .. ". Stop Storage and remove only that source file to reinstall it.", 0) end
        return path
    end
    fs.makeDir(root)
    local stage = path .. ".new"
    if fs.exists(stage) then fs.delete(stage) end
    local f = assert(fs.open(stage, "w")); f.write(bundled[name]); f.close()
    if readFile(stage) ~= bundled[name] then error("Runtime verification failed: " .. name, 0) end
    fs.move(stage, path)
    return path
end
local function launch(role, ...)
    ensure("storage_security.lua")
    if role == "server" then ensure("storage_recipes.lua", true) end
    local path = ensure("storage_" .. role .. ".lua")
    return shell.run(path, ...)
end
local function validId(value)
    local n = tonumber(value)
    return n and n >= 0 and n <= 2147483647 and n % 1 == 0 and n ~= os.getComputerID()
end
local function peerId(role, supplied, selectExisting)
    if supplied ~= nil then
        if validId(supplied) then return tostring(tonumber(supplied)) end
        print("Invalid computer ID."); return nil
    end
    local ids = {}
    local dir = "/.craftdesk_storage_" .. role
    if selectExisting and fs.exists(dir) and fs.isDir(dir) then
        for _, name in ipairs(fs.list(dir)) do
            local id = name:match("^peer_(%d+)%.txt$")
            if id and validId(id) then ids[#ids + 1] = tonumber(id) end
        end
        table.sort(ids)
        if #ids == 1 then return tostring(ids[1]) end
        if #ids > 1 then print("Paired IDs: " .. table.concat(ids, ", ")) end
    end
    write(role == "client" and "Server ID (blank cancels): " or "Client ID (blank cancels): ")
    local value = read()
    if value == "" then return nil end
    if not validId(value) then print("Invalid computer ID."); return nil end
    return tostring(tonumber(value))
end
local function run(command, id, ...)
    if command == "server" then
        if id then return launch("server", "run", id) end
        return launch("server")
    elseif command == "client" then
        local peer = peerId("client", id, true)
        if peer then return launch("client", peer, ...) end
    elseif command == "selftest" then
        return launch("client", "selftest")
    else
        local action, role = command:match("^(%a+)%-(%a+)$")
        if (action == "pair" or action == "revoke") and (role == "server" or role == "client") then
            local peer = peerId(role, id, action == "revoke")
            if peer then return launch(role, action, peer) end
        else
            print("Usage: storage [client [ID [timeout [refresh]]] | server [cache] | pair-client ID | pair-server ID | revoke-client ID | revoke-server ID | selftest]")
        end
    end
end
local args = {...}
if #args > 0 then return run(table.unpack(args)) end
term.setBackgroundColor(colors.black); term.setTextColor(colors.white); term.clear(); term.setCursorPos(1, 1)
term.setTextColor(colors.cyan); print("CraftDesk Storage 1.0.0"); term.setTextColor(colors.white)
print("Computer ID: " .. os.getComputerID()); print("")
print("1  Open inventory client")
print("2  Start storage server")
print("3  Pair with server (client)")
print("4  Register client (server)")
print("5  Revoke server (client)")
print("6  Revoke client (server)")
print("7  Run crypto self-test")
print("Q  Exit")
write("Select [1]: ")
local choice = read():lower()
local commands = { ["1"] = "client", ["2"] = "server", ["3"] = "pair-client", ["4"] = "pair-server", ["5"] = "revoke-client", ["6"] = "revoke-server", ["7"] = "selftest", [""] = "client" }
if choice == "q" then return end
if commands[choice] then
    local ok, err = pcall(run, commands[choice])
    if not ok then if tostring(err) == "Terminated" then error(err, 0) end; print(tostring(err)) end
else print("Unknown selection.") end
if choice ~= "1" and choice ~= "" and choice ~= "2" then print("Press Enter to return."); read() end
