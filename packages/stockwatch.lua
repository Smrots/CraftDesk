-- CraftDesk package: StockWatch v1.1
-- Read-only dashboard. Q/Esc returns to CraftDesk.
local parent=term.current()
local t=parent
local canvas
local C=colors
local rows,offset,devices,errors={},1,0,0
local combined=true
local filter=''
local interval=5
local configPath="/craftdesk-data/stockwatch.txt"
local config={labels={},limits={}}
local function loadConfig()
 local path=fs.exists(configPath) and configPath or configPath..".bak"
 if not fs.exists(path) then return end
 local f=fs.open(path,"r"); if not f then return end
 local raw=f.readAll(); f.close()
 local ok,v=pcall(textutils.unserialize,raw)
 if ok and type(v)=="table" then
  if type(v.labels)=="table" then config.labels=v.labels end
  if type(v.limits)=="table" then config.limits=v.limits end
  if type(v.interval)=="number" and v.interval>=2 and v.interval<=60 then interval=v.interval end
 end
end
local function saveConfig()
 return pcall(function()
  if not fs.exists("/craftdesk-data") then fs.makeDir("/craftdesk-data") end
  config.interval=interval
  local tmp,bak=configPath..".tmp",configPath..".bak"
  local f=assert(fs.open(tmp,"w")); local ok,why=pcall(f.write,textutils.serialize(config)); f.close(); if not ok then error(why,0) end
  if fs.exists(configPath) then
   if fs.exists(bak) then fs.delete(bak) end
   fs.move(configPath,bak)
  end
  local ok2,why2=pcall(fs.move,tmp,configPath)
  if not ok2 then
   if fs.exists(bak) and not fs.exists(configPath) then pcall(fs.copy,bak,configPath) end
   error(why2,0)
  end
 end)
end
loadConfig()

local function has(methods,key)
  for _,v in ipairs(methods) do if v==key then return true end end
  return false
end
local function number(n) return (string.format('%.0f',n)) end
local function scan()
  rows,devices,errors={},0,0
  local totals={}
  local names=peripheral.getNames(); table.sort(names)
  for _,name in ipairs(names) do
    local ok,methods=pcall(peripheral.getMethods,name)
    if ok and type(methods)=='table' and has(methods,'list') and has(methods,'size') then
      devices=devices+1
      local good,items=pcall(peripheral.call,name,'list')
      local sized,size=pcall(peripheral.call,name,'size')
      if not combined then rows[#rows+1]={type(config.labels[name])=='string' and config.labels[name]..' ['..name..']' or name,C.cyan} end
      if good and type(items)=='table' then
        local counts,used={},0
        for _,item in pairs(items) do
          if type(item)=='table' and type(item.name)=='string' and type(item.count)=='number' then
            used=used+1; counts[item.name]=(counts[item.name] or 0)+item.count
          end
        end
        if not sized then errors=errors+1 end
        if not combined then rows[#rows+1]={used..'/'..(sized and tostring(size) or '?')..' slots used',C.lightGray} end
        local ids={}; for id in pairs(counts) do ids[#ids+1]=id end
        table.sort(ids,function(a,b) if counts[a]==counts[b] then return a<b end return counts[a]>counts[b] end)
        for _,id in ipairs(ids) do
          totals[id]=(totals[id] or 0)+counts[id]
          if not combined and id:lower():find(filter,1,true) then rows[#rows+1]={number(counts[id])..' x '..id,C.white} end
        end
        if not combined and #ids==0 then rows[#rows+1]={'(empty)',C.lightGray} end
      else errors=errors+1; rows[#rows+1]={'Inventory unavailable',C.orange} end
    elseif not ok then errors=errors+1 end
  end
  if combined then
    local ids={}; for id in pairs(totals) do if id:lower():find(filter,1,true) then ids[#ids+1]=id end end
    table.sort(ids,function(a,b) if totals[a]==totals[b] then return a<b end return totals[a]>totals[b] end)
    for id,minimum in pairs(config.limits) do
      if type(id)=="string" and type(minimum)=="number" and minimum>0 and not totals[id] and id:lower():find(filter,1,true) then ids[#ids+1]=id; totals[id]=0 end
    end
    for _,id in ipairs(ids) do
      local minimum=config.limits[id]
      local low=type(minimum)=="number" and totals[id]<minimum
      rows[#rows+1]={(low and "! " or "")..number(totals[id]).." x "..id,low and C.orange or C.white}
    end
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
  put(1,1,string.rep(' ',w),C.white,C.gray); put(1,1,'StockWatch v1.1',C.cyan,C.gray)
  put(1,2,(combined and 'Total' or 'By device')..' | '..devices..' devices | '..errors..' errors',C.lightGray)
  local page=math.max(1,h-4)
  offset=math.max(1,math.min(offset,math.max(1,#rows-page+1)))
  if #rows==0 then put(1,3,devices==0 and 'No compatible peripherals' or 'No readable data',C.orange) end
  for i=1,page do
    local r=rows[offset+i-1]; if not r then break end
    put(1,i+2,r[1],r[2])
  end
  put(1,h-1,#rows>0 and ('Rows '..offset..'-'..math.min(#rows,offset+page-1)..'/'..#rows) or 'Connect a compatible device',C.lightGray)
  put(1,h,'Q R T F L Label M Min +/- Rate',C.cyan,C.gray)
  canvas.setVisible(true); canvas.setVisible(false); t=parent
end
scan(); draw()
local timer=os.startTimer(interval)
while true do
  local ev,a=os.pullEvent()
  local redraw=false
  if ev=='key' then
    if a==keys.q or a==keys.escape then os.cancelTimer(timer); return
    elseif a==keys.r then scan(); redraw=true
    elseif a==keys.t then combined=not combined; offset=1; scan(); redraw=true
    elseif a==keys.equals or a==keys.minus then interval=math.max(2,math.min(60,interval+(a==keys.equals and 1 or -1))); os.cancelTimer(timer); timer=os.startTimer(interval); saveConfig(); redraw=true
    elseif a==keys.up then offset=offset-1; redraw=true
    elseif a==keys.down then offset=offset+1; redraw=true
    elseif a==keys.pageUp then local _,h=t.getSize(); offset=offset-math.max(1,h-4); redraw=true
    elseif a==keys.pageDown then local _,h=t.getSize(); offset=offset+math.max(1,h-4); redraw=true end
  elseif ev=='char' and (a:lower()=='f' or a:lower()=='l' or a:lower()=='m') then
    os.cancelTimer(timer)
    t.setBackgroundColor(C.black); t.setTextColor(C.white); t.clear(); t.setCursorPos(1,1)
    if a:lower()=='f' then write('Filter: '); filter=read():lower()
    elseif a:lower()=='l' then
      write('Peripheral name: '); local name=read()
      write('Label (blank clears): '); local label=read()
      if name~='' then config.labels[name]=label~='' and label or nil end
    else
      write('Item ID: '); local id=read():lower()
      if id~='' and not id:find(':',1,true) then id='minecraft:'..id end
      write('Minimum (0 clears): '); local n=tonumber(read())
      if id~='' and n and n>=0 and n<math.huge and n%1==0 then config.limits[id]=n>0 and n or nil end
    end
    local ok,why=saveConfig(); if not ok then printError(why); sleep(1) end
    offset=1; scan(); timer=os.startTimer(interval); redraw=true
  elseif ev=='mouse_scroll' then offset=offset+a; redraw=true
  elseif ev=='timer' and a==timer then scan(); timer=os.startTimer(interval); redraw=true
  elseif ev=='peripheral' or ev=='peripheral_detach' then scan(); redraw=true
  elseif ev=='term_resize' then redraw=true end
  if redraw then draw() end
end
