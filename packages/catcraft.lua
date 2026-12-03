-- CatCraft 1.0.1 - material requirements and inventory comparison.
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
local path="/craftdesk-data/catcraft.txt"
local data=loadData(path,{})
local available={}
local selected,top=1,1
local status="R scans connected inventories."
local function scan()
 available={}
 local n,err=0,0
 for _,name in ipairs(peripheral.getNames()) do
  if peripheral.hasType(name,"inventory") then
   local ok,list=pcall(peripheral.call,name,"list")
   if ok and type(list)=="table" then
    n=n+1
    for _,v in pairs(list) do
     if type(v.name)=="string" and type(v.count)=="number" then available[v.name]=(available[v.name] or 0)+v.count end
    end
   else err=err+1 end
  end
 end
 status=n.." inventories; "..err.." errors"
end
for _,v in ipairs(data) do if type(v)~="table" or type(v.id)~="string" or type(v.count)~="number" or v.count<1 or v.count>1000000000 or v.count%1~=0 then error("Invalid saved materials",0) end end
local function commit(undo)
 local ok,why=save(path,data)
 if not ok then undo(); status="Save failed: "..tostring(why) else status="Saved" end
end
local function draw()
 clear("CATCRAFT / Material planner")
 local w,h=S.getSize(); local rows=math.max(1,math.floor((h-6)/2))
 selected=math.max(1,math.min(selected,#data))
 top=math.max(1,math.min(top,math.max(1,#data-rows+1)))
 if selected<top then top=selected elseif selected>=top+rows then top=selected-rows+1 end
 for j=1,rows do
  local i=top+j-1; local v=data[i]; if not v then break end
  local have=available[v.id] or 0; local missing=math.max(0,v.count-have)
  local y=2*j; local bg=i==selected and C.gray or C.black
  put(1,y,string.rep(" ",w),C.white,bg); put(1,y,v.id,C.white,bg)
  put(1,y+1,have.."/"..v.count.." need "..missing.." ("..math.floor(missing/64).."s+"..(missing % 64)..")",missing==0 and C.lime or C.yellow,bg)
 end
 if #data==0 then put(1,3,"No materials. Press A to add.",C.lightGray) end
 put(1,h-3,status,C.lightGray)
 put(1,h-2,"A add E edit D delete R scan",C.cyan)
 put(1,h-1,"Up/Down select Q exit",C.cyan)
 put(1,h,"Stack estimates assume 64/item.",C.lightGray)
end
local function form(old)
 local id=ask("Item ID (mod:item): "):lower():match("^%s*(.-)%s*$")
 if id=="" and old then id=old.id end
 if id~="" and not id:find(":",1,true) then id="minecraft:"..id end
 if not id:match("^[%w_.-]+:[%w_./-]+$") then status="Invalid item ID"; return end
 local raw=ask("Required count: ")
 local n=raw=="" and old and old.count or tonumber(raw)
 if not n or n%1~=0 or n<1 or n>1000000000 then status="Invalid count"; return end
 for i,v in ipairs(data) do if v~=old and v.id==id then status="Item already listed; edit it"; return end end
 return {id=id,count=n}
end
scan()
while true do
 draw()
 local e,a,b,c=os.pullEventRaw()
  if e=="key" and (a==keys.a or a==keys.e or a==keys.d) then e="ignored"
  elseif e=="char" and (a:lower()=="a" or a:lower()=="e" or a:lower()=="d") then e="key"; a=keys[a:lower()]; b=false end
 if e=="terminate" or (e=="key" and (a==keys.q or a==keys.escape)) then return end
 if e=="key" then
  if a==keys.up then selected=selected-1 elseif a==keys.down then selected=selected+1
  elseif a==keys.r then scan()
  elseif a==keys.a then local v=form(); if v then data[#data+1]=v; selected=#data; commit(function() table.remove(data) end) end
  elseif a==keys.e and data[selected] then local old=data[selected]; local v=form(old); if v then data[selected]=v; commit(function() data[selected]=old end) end
  elseif a==keys.d and data[selected] and ask("Delete? y/N "):lower()=="y" then local old=table.remove(data,selected); commit(function() table.insert(data,selected,old) end) end
 elseif e=="mouse_scroll" then selected=selected+a
 elseif e=="peripheral" or e=="peripheral_detach" then scan() end
end
