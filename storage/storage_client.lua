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
