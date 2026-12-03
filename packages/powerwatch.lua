-- CraftDesk package: PowerWatch v1.1
-- Read-only dashboard. Q/Esc returns to CraftDesk.
local parent=term.current()
local t=parent
local canvas
local C=colors
local rows,offset,devices,errors={},1,0,0
local history={}
local function has(methods,key)
  for _,v in ipairs(methods) do if v==key then return true end end
  return false
end
local function number(n) return (string.format('%.0f',n)) end
local function scan()
  rows,devices,errors={},0,0
  local now=os.epoch('utc')/1000
  local previous=history; history={}
  local names=peripheral.getNames(); table.sort(names)
  for _,name in ipairs(names) do
    local ok,methods=pcall(peripheral.getMethods,name)
    if ok and type(methods)=='table' and has(methods,'getEnergy') and has(methods,'getEnergyCapacity') then
      devices=devices+1
      local a,e=pcall(peripheral.call,name,'getEnergy')
      local b,cap=pcall(peripheral.call,name,'getEnergyCapacity')
      rows[#rows+1]={name,C.cyan}
      if a and b and type(e)=='number' and type(cap)=='number' and cap>0 and cap<math.huge and e==e and math.abs(e)<math.huge then
        local ratio=math.max(0,math.min(1,e/cap)); local n=math.floor(ratio*20+0.5)
        local color=ratio<0.2 and C.red or (ratio<0.5 and C.yellow or C.lime)
        rows[#rows+1]={string.format('%.1f%% charged',ratio*100),color}
        rows[#rows+1]={'['..string.rep('#',n)..string.rep('-',20-n)..']',color}
        rows[#rows+1]={number(e)..' FE stored',C.white}
        rows[#rows+1]={number(cap)..' FE capacity',C.lightGray}
        local old=previous[name]
        history[name]={e=e,cap=cap,time=now}
        if old and old.cap==cap and now>old.time then
          local rate=(e-old.e)/(now-old.time)
          rows[#rows+1]={string.format('%+.1f FE/s net',rate),rate<0 and C.yellow or C.lightGray}
          if rate~=0 then
            local seconds=math.max(0,(rate>0 and cap-e or e)/math.abs(rate))
            rows[#rows+1]={string.format('~%.1f min to %s',seconds/60,rate>0 and 'full' or 'empty'),C.lightGray}
          end
        end
        if ratio<0.2 then rows[#rows+1]={'LOW ENERGY',C.red} end
      else errors=errors+1; rows[#rows+1]={'Energy reading unavailable',C.orange} end
    elseif not ok then errors=errors+1 end
  end
end
local function put(x,y,s,fg,bg)
  local w,h=t.getSize()
  if y<1 or y>h or x>w then return end
  t.setCursorPos(x,y); t.setTextColor(fg or C.white); t.setBackgroundColor(bg or C.black)
  t.write(tostring(s):sub(1,w-x+1))
end
local function draw()
  local w,h=parent.getSize()
  if not canvas then canvas=window.create(parent,1,1,w,h,false)
  else
    canvas.setVisible(false)
    local cw,ch=canvas.getSize(); if cw~=w or ch~=h then canvas.reposition(1,1,w,h) end
  end
  t=canvas; t.setBackgroundColor(C.black); t.clear(); t.setCursorBlink(false)
  put(1,1,string.rep(' ',w),C.white,C.gray); put(1,1,'PowerWatch v1.1',C.cyan,C.gray)
  put(1,2,devices..' devices | '..errors..' errors',C.lightGray)
  local page=math.max(1,h-4)
  offset=math.max(1,math.min(offset,math.max(1,#rows-page+1)))
  if #rows==0 then put(1,3,devices==0 and 'No compatible peripherals' or 'No readable data',C.orange) end
  for i=1,page do
    local r=rows[offset+i-1]; if not r then break end
    put(1,i+2,r[1],r[2])
  end
  put(1,h-1,#rows>0 and ('Rows '..offset..'-'..math.min(#rows,offset+page-1)..'/'..#rows) or 'Connect a compatible device',C.lightGray)
  put(1,h,'Q:Exit R:Scan Up/Dn:Scroll',C.cyan,C.gray)
  canvas.setVisible(true); canvas.setVisible(false); t=parent
end
scan(); draw()
local timer=os.startTimer(3)
while true do
  local ev,a=os.pullEvent()
  local redraw=false
  if ev=='key' then
    if a==keys.q or a==keys.escape then os.cancelTimer(timer); return
    elseif a==keys.r then scan(); redraw=true
    elseif a==keys.up then offset=offset-1; redraw=true
    elseif a==keys.down then offset=offset+1; redraw=true
    elseif a==keys.pageUp then local _,h=t.getSize(); offset=offset-math.max(1,h-4); redraw=true
    elseif a==keys.pageDown then local _,h=t.getSize(); offset=offset+math.max(1,h-4); redraw=true end
  elseif ev=='mouse_scroll' then offset=offset+a; redraw=true
  elseif ev=='timer' and a==timer then scan(); timer=os.startTimer(3); redraw=true
  elseif ev=='peripheral' or ev=='peripheral_detach' then scan(); redraw=true
  elseif ev=='term_resize' then redraw=true end
  if redraw then draw() end
end
