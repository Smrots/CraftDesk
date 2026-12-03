-- CatLink 1.0.0 - direct Rednet text messages, no relay.
local C=colors
local S=term.current()
local function put(x,y,s,fg,bg)
 local w,h=S.getSize()
 if x<1 or x>w or y<1 or y>h then return end
 S.setCursorPos(x,y); S.setTextColor(fg or C.white); S.setBackgroundColor(bg or C.black)
 S.write(tostring(s):gsub("[%c]"," "):sub(1,w-x+1))
end
local function clear(title)
 local w=S.getSize(); S.setBackgroundColor(C.black); S.clear(); S.setCursorBlink(false)
 put(1,1,string.rep(" ",w),C.white,C.gray); put(1,1,title,C.cyan,C.gray)
end
local function ask(prompt)
 local _,h=S.getSize(); S.setCursorPos(1,h); S.setBackgroundColor(C.black); S.setTextColor(C.white); S.clearLine()
 write(prompt); return read()
end
local protocol="craftdesk.catlink.v1"
local modem
for _,name in ipairs(peripheral.getNames()) do
 if peripheral.hasType(name,"modem") then modem=name; break end
end
if not modem then error("Attach a wired or wireless modem.",0) end
local wasOpen=rednet.isOpen(modem); if not wasOpen then rednet.open(modem) end
local peers,log={},{}
local target=nil
local status="Broadcast discovery; messages are not encrypted."
local input=""
local editing=false
local function record(s)
 log[#log+1]=s; if #log>50 then table.remove(log,1) end
end
local function announce()
 rednet.broadcast({kind="hello",label=os.getComputerLabel() or ("Computer "..os.getComputerID())},protocol)
end
local function draw()
 clear("CATLINK / Rednet")
 local w,h=S.getSize()
 put(1,2,"ID "..os.getComputerID().." | To: "..(target and tostring(target) or "broadcast"),C.lightGray)
 local rows=math.max(1,h-6)
 for i=1,rows do local s=log[math.max(1,#log-rows+1)+i-1]; if s then put(1,i+2,s) end end
 put(1,h-3,status,C.yellow)
 put(1,h-2,editing and ("> "..input:sub(-math.max(1,w-2))) or "M message | T target ID | R find",C.cyan)
 put(1,h-1,"L peers | Q exit",C.cyan)
 put(1,h,"Unencrypted; do not send secrets.",C.lightGray)
end
local mode,ignoreChar
local function main()
 announce(); draw()
 while true do
  local e,a,b,c=os.pullEventRaw()
  if e=="terminate" then break end
  if e=="rednet_message" and c==protocol and type(b)=="table" then
   if (b.kind=="hello" or b.kind=="reply") and type(b.label)=="string" then
    if not peers[a] then record("Found "..a.." "..b.label:sub(1,30)) end
    peers[a]=b.label:sub(1,30)
    if b.kind=="hello" then rednet.send(a,{kind="reply",label=os.getComputerLabel() or ("Computer "..os.getComputerID())},protocol) end
   elseif b.kind=="message" and type(b.text)=="string" then
    record(tostring(a)..": "..b.text:sub(1,240))
   end
  elseif editing then
   if e=="char" then if a~=ignoreChar then input=(input..a):sub(1,240) end; ignoreChar=nil
   elseif e=="paste" then input=(input..a:gsub("[%c]"," ")):sub(1,240)
   elseif e=="key" then
    if a==keys.backspace then input=input:sub(1,-2)
    elseif a==keys.escape then editing=false
    elseif a==keys.enter then
     if mode=="target" then
      local id=tonumber(input)
      if input=="" then target=nil; status="Broadcast mode"
      elseif id and id>=0 and id%1==0 and id<65533 then target=id; status="Direct target set" else status="Invalid computer ID" end
     elseif input~="" then
      local packet={kind="message",text=input}
      if target then rednet.send(target,packet,protocol) else rednet.broadcast(packet,protocol) end
      record("Me: "..input); status="Sent (delivery unconfirmed)"
     end
     editing=false
    end
   end
  elseif e=="key" and not b then
   if a==keys.q or a==keys.escape then break
   elseif a==keys.m or a==keys.t then mode=a==keys.t and "target" or "message"; editing=true; input=""; ignoreChar=a==keys.t and "t" or "m"
   elseif a==keys.r then announce(); status="Discovery sent"
   elseif a==keys.l then for id,name in pairs(peers) do record(id.." "..name) end; status="Known devices listed" end
  end
  draw()
 end
end
-- The event loop is wrapped to close only a modem opened by CatLink.
local ok,why=pcall(main)
if not wasOpen then pcall(rednet.close,modem) end
if not ok then printError(why) end
