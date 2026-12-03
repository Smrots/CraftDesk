-- Waypoints 1.1.0: persistent, dimension-aware coordinates.
local path="/craftdesk-data/waypoints.txt"
local points={}
local function safeWrite(path, value)
  return pcall(function()
    local dir=fs.getDir(path)
    if dir~="" and not fs.exists(dir) then fs.makeDir(dir) end
    local tmp,bak=path..".tmp",path..".bak"
    local f=assert(fs.open(tmp,"w"))
    local ok,err=pcall(f.write,value); f.close(); if not ok then error(err,0) end
    if fs.exists(path) then
      if fs.exists(bak) then fs.delete(bak) end
      fs.move(path,bak)
    end
    local moved,why=pcall(fs.move,tmp,path)
    if not moved then
      if fs.exists(bak) and not fs.exists(path) then pcall(fs.copy,bak,path) end
      error(why,0)
    end
  end)
end
local function valid(p)
 return type(p)=="table" and type(p.name)=="string" and type(p.dim)=="string"
 and type(p.x)=="number" and type(p.y)=="number" and type(p.z)=="number"
 and math.abs(p.x)<math.huge and math.abs(p.y)<math.huge and math.abs(p.z)<math.huge
end
local function load()
 local file=fs.exists(path) and path or path..".bak"
 if not fs.exists(file) then return true end
 local f=fs.open(file,"r"); if not f then return false end
 local raw=f.readAll(); f.close()
 local ok,t=pcall(textutils.unserialize,raw)
 if not ok or type(t)~="table" then return false end
 for k,v in pairs(t) do if type(k)~="number" or k%1~=0 or k<1 or k>#t or not valid(v) then return false end end
 points=t; return true
end
local function page(title)
 term.setBackgroundColor(colors.black); term.setTextColor(colors.cyan)
 term.clear(); term.setCursorPos(1,1); print(title); term.setTextColor(colors.white)
end
local function ask(s) write(s); return read() end
local function pause(s) if s then print(s) end; ask("Enter to continue: ") end
local function commit(undo)
 local ok,why=safeWrite(path,textutils.serialize(points))
 if not ok then undo(); pause("Save failed: "..tostring(why)) else pause("Saved.") end
end
local function list(query)
 local n=0; local _,h=term.getSize()
 for i,p in ipairs(points) do
  if not query or (p.name.." "..p.dim):lower():find(query,1,true) then
   if n>0 and n%math.max(1,math.floor((h-4)/2))==0 then
    if ask("Enter: more, Q: back "):lower()=="q" then return end; page("WAYPOINTS")
   end
   print(i..". "..p.name.." ["..p.dim.."]"); print("   "..p.x..", "..p.y..", "..p.z); n=n+1
  end
 end
 if n==0 then print("No matching locations.") end
end
local function field(label,old)
 local s=ask(label..(old~=nil and " ["..old.."]" or "")..": ")
 if s=="" then return old end; return s
end
local function form(old)
 local name=field("Name",old and old.name)
 local dim=field("Dimension (O/N/E or name)",old and old.dim or "Overworld")
 dim=({o="Overworld",n="Nether",e="End"})[dim:lower()] or dim
 local x,y,z
 if ask("Try GPS? y/N "):lower()=="y" then
  local ok,a,b,c=pcall(gps.locate,2)
  if ok and a then x,y,z=a,b,c; print("GPS: "..x..", "..y..", "..z) else print("No GPS fix; enter manually.") end
 end
 if not x then
  x=tonumber(field("X",old and old.x)); y=tonumber(field("Y",old and old.y)); z=tonumber(field("Z",old and old.z))
 end
 local p={name=name,dim=dim,x=x,y=y,z=z}
 if not valid(p) or name=="" then pause("Invalid waypoint."); return end
 return p
end
if not load() then page("WAYPOINTS"); pause("Cannot read saved data. File untouched."); return end
while true do
 page("WAYPOINTS / 1.1.0")
 print(#points.." saved locations")
 print("L List | S Search | A Add")
 print("E Edit | D Delete | Q Exit")
 local c=ask("> "):lower()
 if c=="q" or c=="4" then return
 elseif c=="l" or c=="1" then page("WAYPOINTS"); list(); pause()
 elseif c=="s" then local q=ask("Search: "):lower(); page("SEARCH"); list(q); pause()
 elseif c=="a" or c=="2" then
  page("ADD WAYPOINT"); local p=form()
  if p then points[#points+1]=p; commit(function() table.remove(points) end) end
 elseif c=="e" or c=="d" or c=="3" then
  page("SELECT WAYPOINT"); list()
  local i=tonumber(ask("Number (blank cancels): "))
  if i and points[i] then
   local old=points[i]
   if c=="e" then page("EDIT WAYPOINT"); local p=form(old); if p then points[i]=p; commit(function() points[i]=old end) end
   elseif ask("Delete "..old.name.."? y/N "):lower()=="y" then table.remove(points,i); commit(function() table.insert(points,i,old) end) end
  end
 end
end
