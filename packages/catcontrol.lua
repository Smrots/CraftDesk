-- CatControl 1.0.0 - local redstone control centre.
local function save(path,value)
 local ok,why=pcall(function()
  if not fs.exists("/craftdesk-data") then fs.makeDir("/craftdesk-data") end
  local tmp,bak=path..".tmp",path..".bak"
  local f=assert(fs.open(tmp,"w")); local good,err=pcall(f.write,textutils.serialize(value)); f.close()
  if not good then error(err,0) end
  if fs.exists(path) then
   if fs.exists(bak) then fs.delete(bak) end
   fs.move(path,bak)
  end
  local moved,err=pcall(fs.move,tmp,path)
  if not moved then
   if fs.exists(bak) and not fs.exists(path) then pcall(fs.copy,bak,path) end
   error(err,0)
  end
 end)
 return ok,why
end
local function loadData(path,default)
 local file=fs.exists(path) and path or path..".bak"
 if not fs.exists(file) then return default end
 local f=assert(fs.open(file,"r")); local raw=f.readAll(); f.close()
 local ok,data=pcall(textutils.unserialize,raw)
 if not ok or type(data)~="table" then error("Invalid saved data; file untouched",0) end
 return data
end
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
local path="/craftdesk-data/catcontrol.txt"
local names=loadData(path,{})
local sides={"top","bottom","left","right","front","back"}
local selected=1
local pulses={}
local status="Select an output. No automatic changes."
local function draw()
 clear("CATCONTROL / Redstone")
 local w,h=S.getSize()
 if h<12 then put(1,3,"Need at least 12 rows",C.yellow); return end
 put(1,2,"SIDE / LABEL       IN  OUT",C.lightGray)
 for i,side in ipairs(sides) do
  local y=i+2; local bg=i==selected and C.gray or C.black
  put(1,y,string.rep(" ",w),C.white,bg)
  put(1,y,side.." "..(type(names[side])=="string" and names[side] or ""),C.white,bg)
  put(math.max(1,w-10),y,string.format("%2d  %2d",redstone.getAnalogInput(side),redstone.getAnalogOutput(side)),C.lime,bg)
 end
 put(1,h-3,status,C.yellow)
 put(1,h-2,"Enter toggle | A analog | N name",C.cyan)
 put(1,h-1,"P 1s pulse | Q exit | Up/Down",C.cyan)
 put(1,h,"Outputs stay set after exit.",C.lightGray)
end
local function cancel(side)
 if pulses[side] then
  os.cancelTimer(pulses[side].timer)
  redstone.setAnalogOutput(side,pulses[side].old)
  pulses[side]=nil
 end
end
local function main()
 draw()
 while true do
  local e,a,b,c=os.pullEventRaw()
  if e=="key" and (a==keys.a or a==keys.n) then e="ignored"
  elseif e=="char" and (a:lower()=="a" or a:lower()=="n") then e="key"; a=keys[a:lower()]; b=false end
  local side=sides[selected]
  if e=="terminate" or (e=="key" and (a==keys.q or a==keys.escape)) then break end
  if e=="timer" then
   for s,p in pairs(pulses) do if p.timer==a then redstone.setAnalogOutput(s,p.old); pulses[s]=nil; status="Pulse complete"; break end end
  elseif e=="key" and not b then
   if a==keys.up then selected=math.max(1,selected-1)
   elseif a==keys.down then selected=math.min(#sides,selected+1)
   elseif a==keys.enter then cancel(side); redstone.setOutput(side,not redstone.getOutput(side)); status="Output changed"
   elseif a==keys.p then
    cancel(side); local old=redstone.getAnalogOutput(side)
    redstone.setAnalogOutput(side,15); pulses[side]={old=old,timer=os.startTimer(1)}; status="Pulse active"
   elseif a==keys.a or a==keys.n then
    -- Blocking text input must not swallow pulse timers.
    if next(pulses) then status="Finish pulse before editing"
    elseif a==keys.a then
     local n=tonumber(ask("Level 0-15: "))
     if n and n%1==0 and n>=0 and n<=15 then redstone.setAnalogOutput(side,n); status="Analog output changed" else status="Invalid level" end
    else
     local old=names[side]; names[side]=ask("Label: "):sub(1,40)
     local ok,why=save(path,names); if not ok then names[side]=old; status=tostring(why) else status="Label saved" end
    end
   end
  elseif e=="mouse_click" and a==1 and c>=3 and c<=8 then selected=c-2 end
  draw()
 end
end
local ok,why=pcall(main)
for side in pairs(pulses) do pcall(cancel,side) end
if not ok then printError(why) end
