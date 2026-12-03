-- CraftDesk 0.4.0 | CC: Tweaked Advanced Computer
-- Import into the computer, then run: craftdesk
-- Cat Clock is optional; keep /catclock.lua alongside this program.
local VERSION = "0.4.0"
local screen = term.current()
if not screen.isColor() then print("CraftDesk needs an Advanced Computer."); return end
local C = colors
local themes = {
  {name="Slate", bg=C.black, panel=C.gray, accent=C.cyan, text=C.white, muted=C.lightGray},
  {name="Forest", bg=C.black, panel=C.gray, accent=C.green, text=C.white, muted=C.lightGray},
  {name="Amber", bg=C.black, panel=C.gray, accent=C.orange, text=C.white, muted=C.lightGray},
  {name="Violet", bg=C.black, panel=C.gray, accent=C.purple, text=C.white, muted=C.lightGray},
}
local dataDir = "/craftdesk-data"
local notePath, themePath = dataDir.."/notes.txt", dataDir.."/theme.txt"
local function loadText(path, limit)
  if not fs.exists(path) and fs.exists(path..".bak") then path=path..".bak" end
  if not fs.exists(path) or fs.isDir(path) then return nil end
  local f = fs.open(path,"r"); if not f then return nil end
  local ok, value = pcall(function() return limit and f.read(limit) or f.readAll() end)
  f.close(); if ok then return value end
end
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
local saveText = safeWrite
local themeIndex = tonumber(loadText(themePath,16)) or 1
if not themes[themeIndex] then themeIndex=1 end
local T = themes[themeIndex]
local w,h = screen.getSize()
local canvas = window.create(screen,1,1,w,h,false)
local view, running, buttons = "desktop", true, {}
local status = "Ready"
local selectedApp, desktopPage = 1, 1
local dir, entries, fileIndex, fileTop = "", {}, 1, 1
local previewPath, previewLines, previewTop = nil, {}, 1
local function split(s)
  local out={}; for line in (s.."\n"):gmatch("(.-)\n") do out[#out+1]=line:gsub("\r$","") end
  return out
end
local notes = split(loadText(notePath) or "")
local nr,nc,ntop,nleft,dirty = 1,1,1,1,false
local calc = {"16","16","5"}; local calcField=1
local settingsTop=1
local appDir="/craftdesk-apps"
local packageFiles, packageIndex, packageTop = {},1,1
local packageInput=""; local packageTyping=false; local removePending=nil
local importFiles, importIndex, importTop = {},1,1
local devices,deviceIndex,deviceTop={},1,1
local deviceName,detailLines,detailTop=nil,{},1
local detailMode="methods"
local timer
local function clamp(v,lo,hi) return math.max(lo,math.min(v,math.max(lo,hi))) end
local function shorten(s,n)
  s=tostring(s or ""); if n<=0 then return "" end
  if #s<=n then return s end
  return n>1 and s:sub(1,n-1).."~" or s:sub(1,1)
end
local function put(x,y,s,fg,bg)
  if y<1 or y>h or x>w then return end
  s=tostring(s or "")
  if x<1 then s=s:sub(2-x); x=1 end
  s=s:sub(1,w-x+1); if #s==0 then return end
  canvas.setCursorPos(x,y); canvas.setTextColor(fg or T.text); canvas.setBackgroundColor(bg or T.bg); canvas.write(s)
end
local function fill(x,y,width,height,bg)
  if width<1 or height<1 then return end
  for row=math.max(1,y),math.min(h,y+height-1) do put(x,row,string.rep(" ",width),T.text,bg) end
end
local function center(y,s,fg,bg,x,width)
  x=x or 1; width=width or w; s=shorten(s,width)
  put(x+math.floor((width-#s)/2),y,s,fg,bg)
end
local function hit(x,y,width,height,action)
  if width>0 and height>0 then buttons[#buttons+1]={x=x,y=y,w=width,h=height,action=action} end
end
local function button(x,y,width,label,action,active)
  width=math.min(width,w-x+1); if width<1 or y<1 or y>h then return end
  local bg=active and T.accent or T.panel
  fill(x,y,width,1,bg); center(y,label,active and C.black or T.text,bg,x,width)
  hit(x,y,width,1,action)
end
local function switch(name) view=name; status="Ready" end
local function external(program,...)
  if timer then os.cancelTimer(timer); timer=nil end
  canvas.setVisible(false); screen.setBackgroundColor(C.black); screen.setTextColor(C.white)
  screen.clear(); screen.setCursorPos(1,1); screen.setCursorBlink(false)
  local args={...}
  local ok, result=pcall(function()
    if shell.execute then return shell.execute(program,table.unpack(args)) end
    return shell.run(program,table.unpack(args))
  end)
  term.redirect(screen); screen.setCursorBlink(false)
  timer=os.startTimer(0.5)
  status=ok and (result==false and "Program ended with an error" or "Returned to desktop") or shorten(result,w)
end
local function launchCat()
  local path=fs.exists("/catclock.lua") and "/catclock.lua" or shell.resolveProgram("catclock")
  if not path then status="Import catclock.lua first"; return end
  external(path)
end
local function refreshFiles()
  local ok,list=pcall(fs.list,dir)
  if not ok then status="Cannot list folder"; entries={}; return end
  table.sort(list,function(a,b)
    local ad,bd=fs.isDir(fs.combine(dir,a)),fs.isDir(fs.combine(dir,b))
    if ad~=bd then return ad end; return a:lower()<b:lower()
  end)
  entries=list; fileIndex=clamp(fileIndex,1,#entries)
end
local function filesOpen()
  local name=entries[fileIndex]; if not name then return end
  local path=fs.combine(dir,name)
  if fs.isDir(path) then dir=path; fileIndex,fileTop=1,1; refreshFiles(); return end
  local size=fs.getSize(path)
  local data=loadText(path,8192) or (size==0 and "" or nil)
  if data==nil then status="Cannot read file"; return end
  previewPath=path; previewLines=split((data:gsub("[^\32-\126\n\r\t]","?")):gsub("\t","    "))
  if size>8192 then previewLines[#previewLines+1]="[Preview limited to 8 KB]" end
  previewTop=1; switch("preview")
end
local function parentDir()
  if dir~="" then dir=fs.getDir(dir); fileIndex,fileTop=1,1; refreshFiles() end
end
local function saveNotes()
  local ok,err=saveText(notePath,table.concat(notes,"\n"))
  if ok then dirty=false; status="Notes saved" else status="Save failed: "..tostring(err) end
  return ok
end
local function noteInsert(s)
  s=s:gsub("\r\n","\n"):gsub("\r","\n"):gsub("[^\32-\126\n\t]","?"):gsub("\t","    ")
  local pieces=split(s); local old=notes[nr]; local tail=old:sub(nc)
  if #pieces==1 then notes[nr]=old:sub(1,nc-1)..s..tail; nc=nc+#s
  else
    notes[nr]=old:sub(1,nc-1)..pieces[1]
    for i=2,#pieces do table.insert(notes,nr+i-1,pieces[i]) end
    nr=nr+#pieces-1; nc=#pieces[#pieces]+1; notes[nr]=notes[nr]..tail
  end
  dirty=true
end
local function noteKey(k)
  local line=notes[nr]
  if k==keys.left then if nc>1 then nc=nc-1 elseif nr>1 then nr=nr-1; nc=#notes[nr]+1 end
  elseif k==keys.right then if nc<=#line then nc=nc+1 elseif nr<#notes then nr=nr+1; nc=1 end
  elseif k==keys.up then nr=math.max(1,nr-1); nc=math.min(nc,#notes[nr]+1)
  elseif k==keys.down then nr=math.min(#notes,nr+1); nc=math.min(nc,#notes[nr]+1)
  elseif k==keys.home then nc=1
  elseif k==keys["end"] then nc=#line+1
  elseif k==keys.enter then noteInsert("\n")
  elseif k==keys.backspace then
    if nc>1 then notes[nr]=line:sub(1,nc-2)..line:sub(nc); nc=nc-1; dirty=true
    elseif nr>1 then local old=table.remove(notes,nr); nr=nr-1; nc=#notes[nr]+1; notes[nr]=notes[nr]..old; dirty=true end
  elseif k==keys.delete then
    if nc<=#line then notes[nr]=line:sub(1,nc-1)..line:sub(nc+1); dirty=true
    elseif nr<#notes then notes[nr]=line..table.remove(notes,nr+1); dirty=true end
  elseif k==keys.f2 then saveNotes() end
end
local function requestExit()
  if dirty and not saveNotes() then switch("notes"); status="Cannot save notes; exit cancelled"; return end
  running=false
end
local apps={
  {name="Files",icon={" ____ ","|_/_ |","|____|"},color=C.yellow,action=function() refreshFiles(); switch("files") end},
  {name="Terminal",icon={"+----+","|>_  |","+----+"},color=C.lime,action=function() external("shell") end},
  {name="Cat Clock",icon={" /\\_/\\ ","( o.o )"," > ^ < "},color=C.orange,action=launchCat},
  {name="Notes",icon={"+---+","|===|","+---+"},color=C.white,action=function() switch("notes") end},
  {name="Builder",icon={"+--+","|##|","+--+"},color=C.lightBlue,action=function() switch("builder") end},
  {name="Settings",icon={"  *  "," *O* ","  *  "},color=C.lightGray,action=function() switch("settings") end},
  {name="System",icon={"+----+","| [] |","+----+"},color=C.cyan,action=function() switch("system") end},
}
local builtinCount=#apps
-- Built-in metadata is optional; unknown apps retain generic icons.
local metadata={
 waypoints={"Waypoints",C.yellow,{"  /\\  "," (  ) ","  \\/  "}},
 stockwatch={"StockWatch",C.lime,{" ____ ","|[][]|","|____|"}},
 powerwatch={"PowerWatch",C.orange,{"  /|  "," /_|  ","  /   "}},
 projects={"Projects",C.lightBlue,{"+---+","|x =|","+---+"}},
 catris={"Catris",C.purple,{" ##  ","  ## "," ### "}},
 cateroids={"Cateroids",C.white,{"  /\\  "," /__\\ ","  ^^  "}},
 catdairy={"CatDairy",C.yellow,{" /--\\ ","|MOO |","\\____/"}},
 catmusic={"CatMusic",C.magenta,{"  _/| "," /  | "," O  O "}},
 catcontrol={"CatControl",C.red,{"+---+","|o I|","+---+"}},
 catcraft={"CatCraft",C.brown,{" ____ ","|_||_|","|____|"}},
 catpaint={"CatPaint",C.pink,{" .::. "," :##: ","  :   "}},
 catlink={"CatLink",C.cyan,{"o---o","  |  ","  o  "}},
 catinvaders={"CatInvaders",C.lime,{" / \\ ","[o o]","/|_|\\ "}},
}
local function refreshPackages()
  local list={}
  if fs.exists(appDir) and fs.isDir(appDir) then
    for _,name in ipairs(fs.list(appDir)) do
      if name:match("^[%w][%w_%-]*%.lua$") and not fs.isDir(fs.combine(appDir,name)) then list[#list+1]=name end
    end
  end
  table.sort(list); packageFiles=list
  while #apps>builtinCount do table.remove(apps) end
  for _,name in ipairs(list) do
    local path=fs.combine(appDir,name)
    local label=name:sub(1,-5):gsub("[_%-]"," ")
    local m=metadata[name:sub(1,-5):lower()]
    apps[#apps+1]={name=m and m[1] or label,icon=m and m[3] or {"+----+","|APP |","+----+"},color=m and m[2] or C.magenta,action=function() external("/"..path:gsub("^/+","")) end}
  end
  packageIndex=clamp(packageIndex,1,#list); selectedApp=clamp(selectedApp,1,#apps)
end
local function onlinePackages()
  if not fs.exists("/craftdesk-repo.lua") then
    status="Install craftdesk-repo.lua first"; return
  end
  external("/craftdesk-repo.lua")
  refreshPackages()
end
local function installPackage()
  local source=packageInput:match("^%s*(.-)%s*$")
  if source=="" then status="Enter a Lua file path"; return end
  local ok,err=pcall(function()
    local raw=source
    source=shell.resolve(raw)
    if not fs.exists(source) and fs.exists("/"..raw) then source=fs.combine("/",raw) end
    if not fs.exists(source) and not raw:match("%.lua$") then
      source=shell.resolve(raw..".lua")
      if not fs.exists(source) and fs.exists("/"..raw..".lua") then source=fs.combine("/",raw..".lua") end
    end
    if not fs.exists(source) or fs.isDir(source) then error("File not found; import it first",0) end
    local name=fs.getName(source)
    if not name:match("^[%w][%w_%-]*%.lua$") then error("Use a simple .lua filename",0) end
    if not fs.exists(appDir) then fs.makeDir(appDir) end
    local target=fs.combine(appDir,name)
    if fs.exists(target) then error("Already installed; remove first",0) end
    fs.copy(source,target)
  end)
  if ok then packageInput=""; packageTyping=false; removePending=nil; refreshPackages(); status="Installed; see desktop"
  else status=tostring(err) end
end
local function refreshImports()
  local list,seen={},{}
  local function scan(dir)
    local ok,entries=pcall(fs.list,dir)
    if not ok then return end
    for _,name in ipairs(entries) do
      local path="/"..fs.combine(dir,name):gsub("^/+","")
      local reserved=name:lower():match("^craftdesk") or name:lower():match("^catclock") or name:lower()=="startup.lua" or name:lower():match("^fritzclock")
      if name:match("^[%w][%w_%-]*%.lua$") and not reserved and not seen[path] and not fs.isDir(path) and not fs.exists(fs.combine(appDir,name)) then
        seen[path]=true; list[#list+1]=path
      end
    end
  end
  scan("/"); scan(shell.dir())
  table.sort(list); importFiles=list
  importIndex=clamp(importIndex,1,#list); importTop=clamp(importTop,1,#list)
end
local function openImports()
  importIndex,importTop=1,1; refreshImports(); switch("imports")
end
local function installSelectedImport()
  local path=importFiles[importIndex]
  if not path then status="No imported Lua files found"; return end
  packageInput=path; installPackage(); refreshImports()
end
local function removePackage()
  local name=packageFiles[packageIndex]; if not name then status="No package selected"; return end
  if removePending~=name then removePending=name; status="Press Remove again to confirm"; return end
  local ok,err=pcall(fs.delete,fs.combine(appDir,name))
  removePending=nil; refreshPackages(); status=ok and "Removed installed copy" or tostring(err)
end
local function refreshDevices()
  devices=peripheral.getNames(); table.sort(devices); deviceIndex=clamp(deviceIndex,1,#devices)
end
local function refreshDetail()
  detailLines={}; detailTop=1
  if not deviceName then return end
  local ok,err=pcall(function()
    local types={peripheral.getType(deviceName)}
    if not types[1] then error("Device disconnected",0) end
    detailLines[#detailLines+1]="Type: "..table.concat(types,", ")
    if detailMode=="inventory" then
      local items=peripheral.call(deviceName,"list")
      local totals={}; for _,item in pairs(items) do totals[item.name]=(totals[item.name] or 0)+item.count end
      local sorted={}; for name in pairs(totals) do sorted[#sorted+1]=name end; table.sort(sorted)
      detailLines[#detailLines+1]="Distinct items: "..#sorted
      if #sorted==0 then detailLines[#detailLines+1]="Empty inventory" end
      for _,name in ipairs(sorted) do detailLines[#detailLines+1]=totals[name].." x "..name end
    else
      local methods=peripheral.getMethods(deviceName) or {}; table.sort(methods)
      detailLines[#detailLines+1]="Methods: "..#methods
      for _,name in ipairs(methods) do detailLines[#detailLines+1]=name.."()" end
    end
  end)
  if not ok then detailLines={tostring(err)} end
end
local function openDevice()
  deviceName=devices[deviceIndex]; if not deviceName then return end
  detailMode="methods"; refreshDetail(); switch("device")
end
apps[#apps+1]={name="Packages",icon={"+----+","| PK |","+----+"},color=C.magenta,action=function() refreshPackages(); packageTyping=false; removePending=nil; switch("packages") end}
apps[#apps+1]={name="Peripherals",icon={"o---o","  |  ","  o  "},color=C.cyan,action=function() refreshDevices(); switch("peripherals") end}
builtinCount=#apps; refreshPackages()
local names={imports="Install apps",packages="Packages",peripherals="Peripherals",device="Device",desktop="Desktop",files="Files",preview="File viewer",notes="Notes",builder="Builder",settings="Settings",system="System"}
local function gridInfo()
  local cols=math.max(1,math.min(4,math.floor(w/12)))
  local rows=math.max(1,math.floor((h-5)/5))
  local compact=h<9
  if compact then rows=math.max(1,h-5) end
  return cols,rows,compact
end
local function desktop()
  local cols,rows,compact=gridInfo(); local per=cols*rows
  local pages=math.max(1,math.ceil(#apps/per)); desktopPage=clamp(desktopPage,1,pages)
  local cell=math.floor(w/cols); local first=(desktopPage-1)*per+1
  for i=first,math.min(#apps,first+per-1) do
    local a=apps[i]; local n=i-first; local x=(n%cols)*cell+1; local y=3+math.floor(n/cols)*(compact and 1 or 5)
    local bg=i==selectedApp and T.panel or T.bg
    if compact then
      fill(x,y,cell,1,bg); center(y,a.name,T.text,bg,x,cell); hit(x,y,cell,1,function() selectedApp=i; a.action() end)
    else
      fill(x,y,cell,4,bg)
      for j,line in ipairs(a.icon) do center(y+j-1,line,a.color,bg,x,cell) end
      center(y+3,a.name,T.text,bg,x,cell); hit(x,y,cell,4,function() selectedApp=i; a.action() end)
    end
  end
  if pages>1 then
    button(1,h-2,5,"<",function() desktopPage=clamp(desktopPage-1,1,pages); selectedApp=(desktopPage-1)*per+1 end)
    center(h-2,desktopPage.."/"..pages,T.muted)
    button(w-4,h-2,5,">",function() desktopPage=clamp(desktopPage+1,1,pages); selectedApp=(desktopPage-1)*per+1 end)
  end
end
local function fileView()
  put(2,2,shorten("/"..dir,w-2),T.muted)
  local height=math.max(1,h-6)
  if fileIndex<fileTop then fileTop=fileIndex end
  if fileIndex>=fileTop+height then fileTop=fileIndex-height+1 end
  fileTop=clamp(fileTop,1,#entries)
  if #entries==0 then center(4,"Empty folder",T.muted) end
  for r=1,height do
    local index=fileTop+r-1; local n=entries[index]; if not n then break end
    local y=r+2; local path=fs.combine(dir,n); local folder=fs.isDir(path)
    local bg=index==fileIndex and T.panel or T.bg
    fill(1,y,w,1,bg); put(2,y,shorten((folder and "+ " or "  ")..n,w-2),folder and C.yellow or T.text,bg)
    hit(1,y,w,1,function() if fileIndex==index then filesOpen() else fileIndex=index end end)
  end
  button(1,h-3,6,"Up",parentDir)
  button(8,h-3,7,"Open",filesOpen)
  button(16,h-3,8,"Refresh",refreshFiles)
end
local function preview()
  put(2,2,shorten("/"..(previewPath or ""),w-2),T.muted)
  local height=math.max(1,h-6); previewTop=clamp(previewTop,1,#previewLines-height+1)
  for r=1,height do put(2,r+2,shorten(previewLines[previewTop+r-1] or "",w-2)) end
  button(1,h-3,7,"Back",function() switch("files") end)
  button(9,h-3,7,"Up",function() previewTop=previewTop-height end)
  button(17,h-3,7,"Down",function() previewTop=previewTop+height end)
end
local function noteView()
  local height=math.max(1,h-6); local width=math.max(1,w-4)
  if nr<ntop then ntop=nr end; if nr>=ntop+height then ntop=nr-height+1 end
  if nc<nleft then nleft=nc end; if nc>=nleft+width then nleft=nc-width+1 end
  put(2,2,dirty and "Notes * unsaved" or "Notes saved",T.muted)
  for r=1,height do
    local index=ntop+r-1; local line=notes[index]; if not line then break end
    local y=r+2; put(1,y,index==nr and ">" or " ",T.accent)
    put(3,y,line:sub(nleft,nleft+width-1))
    hit(1,y,w,1,function(x) nr=index; nc=clamp(nleft+x-3,1,#notes[nr]+1) end)
  end
  local cx,cy=3+nc-nleft,3+nr-ntop
  if cx<=w and cy<=h-4 then
    local ch=notes[nr]:sub(nc,nc); put(cx,cy,ch=="" and " " or ch,C.black,T.accent)
  end
  button(1,h-3,8,"Save F2",saveNotes)
  put(10,h-3,shorten("Ln "..nr.." Col "..nc,w-9),T.muted)
end
local function builder()
  if h<12 then center(3,"Builder needs 12 rows",C.orange); return end
  local labels={"Length","Width","Height"}
  for i=1,3 do
    local y=i+2; put(2,y,labels[i],T.muted)
    button(math.min(12,math.floor(w/2)+1),y,math.min(12,math.floor(w/2)-1),calc[i]..(calcField==i and "_" or ""),function() calcField=i end,calcField==i)
  end
  local l,b,z=tonumber(calc[1]),tonumber(calc[2]),tonumber(calc[3])
  if not l or not b or not z or l<1 or b<1 or z<1 then put(2,7,"Enter positive sizes",C.orange); return end
  local floor=l*b; local walls=(l*b-math.max(l-2,0)*math.max(b-2,0))*z
  local function result(y,label,n)
    put(2,y,shorten(label..": "..n.." ("..math.floor(n/64).."s+"..(n%64)..")",w-2))
  end
  result(7,"Floor",floor); result(8,"Walls",walls); result(9,"Floor + walls",floor+walls)
  if h>=14 then put(2,11,"64 items/stack; no openings",T.muted) end
end
local function settingsView()
  put(2,2,"Choose a colour theme",T.muted)
  local count=math.max(1,h-5); settingsTop=clamp(settingsTop,1,math.max(1,#themes-count+1))
  for r=1,count do
    local i=settingsTop+r-1; local th=themes[i]; if not th then break end
    button(2,r+2,math.min(18,w-2),th.name..(themeIndex==i and " *" or ""),function()
      themeIndex=i; T=th; local ok=saveText(themePath,tostring(i)); status=ok and "Theme saved" or "Theme not saved"
    end,i==themeIndex)
  end
end
local function systemView()
  local free=fs.getFreeSpace(""); local cap=fs.getCapacity and fs.getCapacity("")
  local info={"CraftDesk "..VERSION,os.version(),"Computer ID: "..os.getComputerID(),"Label: "..(os.getComputerLabel() or "(none)"),"Display: "..w.." x "..h,"Free: "..tostring(free).." bytes","Capacity: "..tostring(cap or "unknown"),"Peripherals: "..#peripheral.getNames()}
  for i,line in ipairs(info) do if i+2<=h-3 then put(2,i+2,line,T.text) end end
end
local function packagesView()
  if h<11 then center(3,"Packages needs 11 rows",C.orange); return end
  put(2,2,"Browse or enter a Lua file path",T.muted)
  local fieldWidth=w-2
  local shown=packageInput..(packageTyping and "_" or "")
  fill(2,3,fieldWidth,1,T.panel); put(2,3,shown:sub(math.max(1,#shown-fieldWidth+1)),T.text,T.panel)
  hit(2,3,fieldWidth,1,function() packageTyping=true; removePending=nil end)
  if w>=23 then
    button(2,4,10,"Install",installPackage)
    button(14,4,9,"Browse",openImports,true)
  else
    button(2,4,math.floor((w-2)/2),"Install",installPackage)
    button(2+math.floor((w-2)/2),4,math.ceil((w-2)/2),"Browse",openImports,true)
  end
  if w>=33 then button(24,4,10,"Online",onlinePackages) end
  put(2,5,"Installed packages:",T.accent)
  local height=math.max(1,h-(w<33 and 10 or 9))
  if packageIndex<packageTop then packageTop=packageIndex end
  if packageIndex>=packageTop+height then packageTop=packageIndex-height+1 end
  packageTop=clamp(packageTop,1,#packageFiles)
  for row=1,height do
    local i=packageTop+row-1; local name=packageFiles[i]; if not name then break end
    local y=row+5; local bg=i==packageIndex and T.panel or T.bg
    fill(1,y,w,1,bg); put(2,y,name,T.text,bg)
    hit(1,y,w,1,function() packageIndex=i; packageTyping=false; removePending=nil end)
  end
  if #packageFiles==0 then put(2,6,"No installed packages",T.muted) end
  button(1,h-3,7,"Launch",function() local n=packageFiles[packageIndex]; if n then external(appDir.."/"..n) end end)
  button(9,h-3,7,"Remove",removePackage)
  if w>=25 then button(17,h-3,8,"Refresh",function() refreshPackages(); removePending=nil end) end
  if w<33 then button(1,h-4,math.min(w,12),"Online",onlinePackages) end
end
local function importsView()
  put(2,2,"Select a trusted imported Lua file",T.muted)
  local height=math.max(1,h-6)
  if importIndex<importTop then importTop=importIndex end
  if importIndex>=importTop+height then importTop=importIndex-height+1 end
  importTop=clamp(importTop,1,#importFiles)
  for row=1,height do
    local i=importTop+row-1; local path=importFiles[i]; if not path then break end
    local bg=i==importIndex and T.panel or T.bg
    fill(1,row+2,w,1,bg); put(2,row+2,shorten(path,w-2),T.text,bg)
    hit(1,row+2,w,1,function() importIndex=i end)
  end
  if #importFiles==0 then
    put(2,3,"No uninstalled Lua files",T.muted)
    if h>=10 then put(2,4,"Import files in CraftOS first",T.muted) end
  end
  button(1,h-3,7,"Back",function() refreshPackages(); switch("packages") end)
  button(9,h-3,7,"Install",installSelectedImport,true)
  if w>=25 then button(17,h-3,8,"Refresh",refreshImports) end
end
local function peripheralsView()
  put(2,2,"Connected devices: "..#devices,T.muted)
  local height=math.max(1,h-6)
  if deviceIndex<deviceTop then deviceTop=deviceIndex end
  if deviceIndex>=deviceTop+height then deviceTop=deviceIndex-height+1 end
  deviceTop=clamp(deviceTop,1,#devices)
  for row=1,height do
    local i=deviceTop+row-1; local name=devices[i]; if not name then break end
    local y=row+2; local bg=i==deviceIndex and T.panel or T.bg
    local kind=peripheral.getType(name) or "offline"
    fill(1,y,w,1,bg); put(2,y,name.." ["..kind.."]",T.text,bg)
    hit(1,y,w,1,function() if deviceIndex==i then openDevice() else deviceIndex=i end end)
  end
  if #devices==0 then put(2,4,"No peripherals detected",T.muted) end
  button(1,h-3,7,"Open",openDevice)
  button(9,h-3,8,"Refresh",refreshDevices)
end
local function deviceView()
  put(2,2,(deviceName or "?").." / "..detailMode,T.accent)
  local height=math.max(1,h-6)
  -- Wrap method names and item IDs rather than silently truncating them.
  local lines={}; local width=math.max(1,w-2)
  for _,line in ipairs(detailLines) do
    for start=1,math.max(1,#line),width do lines[#lines+1]=line:sub(start,start+width-1) end
  end
  detailTop=clamp(detailTop,1,#lines-height+1)
  for row=1,height do put(2,row+2,lines[detailTop+row-1] or "") end
  button(1,h-3,6,"Back",function() refreshDevices(); switch("peripherals") end)
  button(8,h-3,8,"Refresh",refreshDetail)
  if w>=26 and peripheral.hasType and peripheral.hasType(deviceName,"inventory") then
    button(17,h-3,10,detailMode=="methods" and "Inventory" or "Methods",function() detailMode=detailMode=="methods" and "inventory" or "methods"; refreshDetail() end)
  end
end
local function render()
  local nw,nh=screen.getSize(); if nw~=w or nh~=h then w,h=nw,nh; canvas.reposition(1,1,w,h) end
  canvas.setVisible(false); canvas.setBackgroundColor(T.bg); canvas.clear(); canvas.setCursorBlink(false); buttons={}
  fill(1,1,w,1,T.panel)
  local clock=textutils.formatTime(os.time(),false)
  put(1,1,shorten(view=="desktop" and "CraftDesk "..VERSION or "CraftDesk / "..(names[view] or view),math.max(1,w-#clock-1)),T.accent,T.panel)
  put(w-#clock+1,1,clock,T.text,T.panel)
  if h<7 or w<16 then center(math.max(2,math.floor(h/2)),"Display too small",C.orange)
  elseif view=="desktop" then desktop()
  elseif view=="files" then fileView()
  elseif view=="preview" then preview()
  elseif view=="notes" then noteView()
  elseif view=="builder" then builder()
  elseif view=="settings" then settingsView()
  elseif view=="system" then systemView()
  elseif view=="packages" then packagesView()
  elseif view=="imports" then importsView()
  elseif view=="peripherals" then peripheralsView()
  elseif view=="device" then deviceView() end
  if h>=3 then put(1,h-1,shorten(status,w),T.muted) end
  fill(1,h,w,1,T.panel)
  if w>=16 then
    button(1,h,7,"[Desk]",function() switch("desktop") end,view=="desktop")
    local exitWidth=6; button(w-exitWidth+1,h,exitWidth,"[Exit]",requestExit)
    if w>=30 then button(9,h,7,"Files",function() refreshFiles(); switch("files") end,view=="files")
      button(17,h,7,"Notes",function() switch("notes") end,view=="notes") end
    if w>=46 then put(25,h,shorten("Day "..os.day(),w-31),T.text,T.panel) end
  end
  canvas.setVisible(true)
end
local function dispatch(event,a,b,c)
  if event=="terminate" then requestExit()
  elseif event=="peripheral" or event=="peripheral_detach" then
    if view=="peripherals" then refreshDevices() elseif view=="device" then refreshDetail() end
  elseif event=="mouse_click" and a==1 then
    for i=#buttons,1,-1 do local q=buttons[i]; if b>=q.x and b<q.x+q.w and c>=q.y and c<q.y+q.h then q.action(b,c); break end end
  elseif event=="mouse_scroll" then
    if view=="files" then fileIndex=clamp(fileIndex+a,1,#entries)
    elseif view=="preview" then previewTop=previewTop+a
    elseif view=="notes" then nr=clamp(nr+a,1,#notes); nc=math.min(nc,#notes[nr]+1)
    elseif view=="settings" then settingsTop=settingsTop+a
    elseif view=="packages" then packageIndex=clamp(packageIndex+a,1,#packageFiles); removePending=nil
    elseif view=="imports" then importIndex=clamp(importIndex+a,1,#importFiles)
    elseif view=="peripherals" then deviceIndex=clamp(deviceIndex+a,1,#devices)
    elseif view=="device" then detailTop=detailTop+a end
  elseif event=="key" then
    if a==keys.escape then if view=="desktop" then requestExit() elseif view=="preview" then switch("files") elseif view=="device" then switch("peripherals") elseif view=="imports" then switch("packages") else switch("desktop") end
    elseif view=="desktop" then
      local cols,rows=gridInfo(); local per=cols*rows
      if a==keys.left then selectedApp=selectedApp-1 elseif a==keys.right then selectedApp=selectedApp+1
      elseif a==keys.up then selectedApp=selectedApp-cols elseif a==keys.down then selectedApp=selectedApp+cols
      elseif a==keys.enter then apps[selectedApp].action() end
      selectedApp=clamp(selectedApp,1,#apps); desktopPage=math.floor((selectedApp-1)/per)+1
    elseif view=="files" then
      if a==keys.up then fileIndex=clamp(fileIndex-1,1,#entries) elseif a==keys.down then fileIndex=clamp(fileIndex+1,1,#entries)
      elseif a==keys.enter then filesOpen() elseif a==keys.backspace then parentDir() elseif a==keys.f5 then refreshFiles() end
    elseif view=="preview" then if a==keys.up then previewTop=previewTop-1 elseif a==keys.down then previewTop=previewTop+1 elseif a==keys.pageUp then previewTop=previewTop-math.max(1,h-6) elseif a==keys.pageDown then previewTop=previewTop+math.max(1,h-6) end
    elseif view=="notes" then noteKey(a)
    elseif view=="imports" then
      if a==keys.up then importIndex=clamp(importIndex-1,1,#importFiles)
      elseif a==keys.down then importIndex=clamp(importIndex+1,1,#importFiles)
      elseif a==keys.enter then installSelectedImport()
      elseif a==keys.r then refreshImports() end
    elseif view=="packages" then
      if a==keys.f3 then onlinePackages()
      elseif a==keys.tab then packageTyping=not packageTyping; removePending=nil
      elseif packageTyping then
        if a==keys.backspace then packageInput=packageInput:sub(1,-2)
        elseif a==keys.enter then installPackage() end
      else
        if a==keys.up then packageIndex=clamp(packageIndex-1,1,#packageFiles); removePending=nil
        elseif a==keys.down then packageIndex=clamp(packageIndex+1,1,#packageFiles); removePending=nil
        elseif a==keys.enter then local n=packageFiles[packageIndex]; if n then external(appDir.."/"..n) end end
      end
    elseif view=="peripherals" then
      if a==keys.up then deviceIndex=clamp(deviceIndex-1,1,#devices)
      elseif a==keys.down then deviceIndex=clamp(deviceIndex+1,1,#devices)
      elseif a==keys.enter then openDevice() end
    elseif view=="device" then
      if a==keys.up then detailTop=detailTop-1 elseif a==keys.down then detailTop=detailTop+1 end
    elseif view=="builder" then
      if a==keys.tab or a==keys.down or a==keys.enter then calcField=calcField%3+1
      elseif a==keys.up then calcField=(calcField+1)%3+1
      elseif a==keys.backspace then calc[calcField]=calc[calcField]:sub(1,-2)
      elseif a==keys.delete then calc[calcField]="" end
    end
  elseif event=="char" or event=="paste" then
    if view=="packages" and packageTyping then packageInput=(packageInput..a:gsub("[%c]","")):sub(1,255); removePending=nil
    elseif view=="notes" then noteInsert(a)
    elseif view=="builder" and a:match("^%d+$") then calc[calcField]=(calc[calcField]..a):sub(1,4) end
  end
end
local function main()
  render(); timer=os.startTimer(0.5)
  while running do
    local event,a,b,c=os.pullEventRaw()
    if event=="timer" then
      if a==timer then timer=os.startTimer(0.5); render() end
    else
      dispatch(event,a,b,c)
      if running then render() end
    end
  end
end
local ok,err=pcall(main)
if timer then pcall(os.cancelTimer,timer) end
canvas.setVisible(false); term.redirect(screen); screen.setBackgroundColor(C.black); screen.setTextColor(C.white)
screen.clear(); screen.setCursorPos(1,1); screen.setCursorBlink(false)
if not ok then printError("CraftDesk: "..tostring(err)) end
