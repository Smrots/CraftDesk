-- CraftDesk optional app: persistent, dimension-aware waypoint notebook.
local path="/craftdesk-data/waypoints.txt"
local points={}
local function load()
  if not fs.exists(path) then return end
  local f=fs.open(path,"r"); if not f then return end
  local s=f.readAll(); f.close()
  local ok,t=pcall(textutils.unserialize,s)
  if ok and type(t)=="table" then points=t end
end
local function save()
  if not fs.exists("/craftdesk-data") then fs.makeDir("/craftdesk-data") end
  local f,err=fs.open(path,"w"); if not f then return false,err end
  f.write(textutils.serialize(points)); f.close(); return true
end
local function prompt(label) write(label); return read() end
local function pause() print("Press Enter to continue."); read() end
local function page(title)
  term.setBackgroundColor(colors.black); term.setTextColor(colors.cyan)
  term.clear(); term.setCursorPos(1,1); print(title); term.setTextColor(colors.white)
end
local function show()
  if #points==0 then print("No waypoints saved."); return end
  for i,p in ipairs(points) do
    if i>1 and (i-1)%4==0 then if prompt("Enter: more, Q: back "):lower()=="q" then return end; page("WAYPOINTS") end
    print(i..". "..p.name.." ["..p.dim.."]")
    print("   "..p.x..", "..p.y..", "..p.z)
  end
end
load()
while true do
  page("WAYPOINTS / CraftDesk")
  print(#points.." saved locations\n")
  print("1. List waypoints\n2. Add waypoint\n3. Remove waypoint\n4. Exit")
  local c=prompt("> ")
  if c=="4" or c:lower()=="q" then return end
  if c=="1" then page("WAYPOINTS"); show(); pause()
  elseif c=="2" then
    page("ADD WAYPOINT")
    local name=prompt("Name: "); local dim=prompt("Dimension: ")
    local x=tonumber(prompt("X: ")); local y=tonumber(prompt("Y: ")); local z=tonumber(prompt("Z: "))
    if name=="" or not x or not y or not z or x~=x or y~=y or z~=z or math.abs(x)==math.huge or math.abs(y)==math.huge or math.abs(z)==math.huge then print("Invalid name or coordinates.")
    else
      points[#points+1]={name=name,dim=dim~="" and dim or "Overworld",x=x,y=y,z=z}
      local ok,err=save(); if ok then print("Saved.") else table.remove(points); print("Save failed: "..tostring(err)) end
    end
    pause()
  elseif c=="3" then
    page("REMOVE WAYPOINT"); show()
    local n=tonumber(prompt("Number (blank cancels): "))
    if n and points[n] and prompt("Delete "..points[n].name.."? y/N "):lower()=="y" then
      local old=table.remove(points,n); local ok,err=save(); if ok then print("Removed.") else table.insert(points,n,old); print("Save failed: "..tostring(err)) end
    end
    pause()
  end
end
