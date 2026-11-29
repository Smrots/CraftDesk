-- CraftDesk package: StockWatch v1.0
-- Read-only dashboard. Q/Esc returns to CraftDesk.
local t=term.current()
local C=colors
local rows,offset,devices,errors={},1,0,0
local function has(methods,key)
  for _,v in ipairs(methods) do if v==key then return true end end
  return false
end
local function number(n) return (string.format('%.0f',n)) end
local function scan()
  rows,devices,errors={},0,0
  local names=peripheral.getNames(); table.sort(names)
  for _,name in ipairs(names) do
    local ok,methods=pcall(peripheral.getMethods,name)
    if ok and type(methods)=='table' and has(methods,'list') and has(methods,'size') then
      devices=devices+1
      local good,items=pcall(peripheral.call,name,'list')
      local sized,size=pcall(peripheral.call,name,'size')
      rows[#rows+1]={name,C.cyan}
      if good and type(items)=='table' then
        local counts,used={},0
        for _,item in pairs(items) do
          if type(item)=='table' and type(item.name)=='string' and type(item.count)=='number' then
            used=used+1; counts[item.name]=(counts[item.name] or 0)+item.count
          end
        end
        rows[#rows+1]={used..'/'..(sized and tostring(size) or '?')..' slots used',C.lightGray}
        local ids={}; for id in pairs(counts) do ids[#ids+1]=id end
        table.sort(ids,function(a,b) if counts[a]==counts[b] then return a<b end return counts[a]>counts[b] end)
        for _,id in ipairs(ids) do
          local short=id:gsub('^minecraft:',''); rows[#rows+1]={number(counts[id])..' x '..short,C.white}
        end
        if #ids==0 then rows[#rows+1]={'(empty)',C.lightGray} end
      else errors=errors+1; rows[#rows+1]={'Inventory unavailable',C.orange} end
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
  local w,h=t.getSize(); t.setBackgroundColor(C.black); t.clear(); t.setCursorBlink(false)
  put(1,1,string.rep(' ',w),C.white,C.gray); put(1,1,'StockWatch v1.0',C.cyan,C.gray)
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
