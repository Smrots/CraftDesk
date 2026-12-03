-- CatLink 1.0.1 - direct Rednet text messages, no relay.
local C=colors
local S=term.current()
local protocol="craftdesk.catlink.v1"
local modem,owned
local peers,log={},{}
local target,mode
local input=""
local status="Ready"
local function put(x,y,s,fg,bg)
 local w,h=S.getSize()
 if x<1 or x>w or y<1 or y>h then return end
 S.setCursorPos(x,y); S.setTextColor(fg or C.white); S.setBackgroundColor(bg or C.black)
 S.write(tostring(s):gsub("[%c]"," "):sub(1,w-x+1))
end
local function record(s)
 log[#log+1]=s; if #log>50 then table.remove(log,1) end
end
local function disconnect()
 if modem and owned then pcall(rednet.close,modem) end
 modem,owned=nil,nil
end
local function connect()
 if modem then
  local ok,opened=pcall(rednet.isOpen,modem)
  if ok and opened and peripheral.isPresent(modem) then return true end
  disconnect()
 end
 local names=peripheral.getNames(); table.sort(names)
 local failure
 for _,name in ipairs(names) do
  local ok,isModem=pcall(function()
   if peripheral.hasType then return peripheral.hasType(name,"modem") end
   return peripheral.getType(name)=="modem"
  end)
  if ok and isModem then
   local good,opened=pcall(rednet.isOpen,name)
   if good then
    local success,why=true,nil
    if not opened then success,why=pcall(rednet.open,name) end
    if success then modem,owned=name,not opened; status="Connected: "..name; return true end
    failure=tostring(why)
   else failure=tostring(opened) end
  end
 end
 status=failure and ("Modem error: "..failure) or "No modem. Attach one; R retries."
 return false
end
local function send(id,packet)
 if not connect() then return false end
 local ok,result
 if id then ok,result=pcall(rednet.send,id,packet,protocol)
 else ok,result=pcall(rednet.broadcast,packet,protocol) end
 if not ok then status="Network error: "..tostring(result); return false end
 if id and result==false then status="Not sent: no open modem"; return false end
 return true
end
local function identity(kind)
 return {kind=kind,label=os.getComputerLabel() or ("Computer "..os.getComputerID())}
end
local function announce()
 if send(nil,identity("hello")) then status="Discovery sent" end
end
local function draw()
 local w,h=S.getSize()
 S.setBackgroundColor(C.black); S.clear(); S.setCursorBlink(false)
 put(1,1,string.rep(" ",w),C.white,C.gray); put(1,1,"CATLINK / 1.0.1",C.cyan,C.gray)
 if h<8 or w<20 then put(1,2,"Need 20x8; Q exits",C.yellow); return end
 put(1,2,"ID "..os.getComputerID().." | "..(modem or "OFFLINE").." | To: "..(target and tostring(target) or "all"),C.lightGray)
 local rows=h-6
 for i=1,rows do local s=log[math.max(1,#log-rows+1)+i-1]; if s then put(1,i+2,s) end end
 put(1,h-3,status,C.yellow)
 if mode then
  local prefix=mode=="target" and "ID: " or "Msg: "
  put(1,h-2,prefix..input:sub(-math.max(1,w-#prefix)),C.cyan)
  put(1,h-1,"Enter confirm | Esc cancel",C.cyan)
 else
  put(1,h-2,"M message | T target | R find",C.cyan)
  put(1,h-1,"L peers | Q exit",C.cyan)
 end
 put(1,h,"Unencrypted; no delivery receipt.",C.lightGray)
end
local function main()
 announce(); draw()
 while true do
  local e,a,b,c=os.pullEventRaw()
  if e=="terminate" then break
  elseif e=="peripheral_detach" and a==modem then
   disconnect(); if connect() then announce() end
  elseif e=="peripheral" and not modem then
   if connect() then announce() end
  elseif e=="rednet_message" and c==protocol and type(a)=="number" and type(b)=="table" then
   if (b.kind=="hello" or b.kind=="reply") and type(b.label)=="string" then
    if not peers[a] then record("Found "..a.." "..b.label:sub(1,30)) end
    peers[a]=b.label:sub(1,30)
    if b.kind=="hello" then send(a,identity("reply")) end
   elseif b.kind=="message" and type(b.text)=="string" then record(tostring(a)..": "..b.text:sub(1,240)) end
  elseif mode then
   if e=="char" then input=(input..a):sub(1,240)
   elseif e=="paste" then input=(input..a:gsub("[%c]"," ")):sub(1,240)
   elseif e=="key" then
    if a==keys.backspace then input=input:sub(1,-2)
    elseif a==keys.escape then mode=nil; input=""
    elseif a==keys.enter then
     if mode=="target" then
      local id=tonumber(input)
      if input=="" then target=nil; status="Broadcast mode"
      elseif id and id>=0 and id%1==0 and id<math.huge then target=id; status="Direct target set"
      else status="Invalid computer ID" end
      mode=nil; input=""
     elseif input=="" then mode=nil
     elseif send(target,{kind="message",text=input}) then
      record("Me: "..input); status="Sent (delivery unconfirmed)"; mode=nil; input=""
     end
    end
   end
  elseif e=="key" and a==keys.escape then break
  elseif e=="char" then
   a=a:lower()
   if a=="q" then break
   elseif a=="m" or a=="t" then mode=a=="t" and "target" or "message"; input=""
   elseif a=="r" then announce()
   elseif a=="l" then
    local ids={}; for id in pairs(peers) do ids[#ids+1]=id end; table.sort(ids)
    for _,id in ipairs(ids) do record(id.." "..peers[id]) end
    status=#ids.." known devices"
   end
  end
  draw()
 end
end
local ok,why=pcall(main)
disconnect()
if not ok then
 S.setBackgroundColor(C.black); S.setTextColor(C.white); S.clear(); S.setCursorPos(1,1)
 printError("CatLink: "..tostring(why)); print("Press Enter to return."); read()
end
