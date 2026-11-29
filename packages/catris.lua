-- Catris 1.0.1 - falling-block puzzle for CC:Tweaked / CraftDesk.
-- SPDX-License-Identifier: GPL-3.0-only
local S=term.current()
local C=colors
local W,H=10,20
local scorePath="/catris-score.dat"
local palette={I=C.cyan,O=C.yellow,T=C.purple,S=C.lime,Z=C.red,J=C.blue,L=C.orange}
local ids={"I","O","T","S","Z","J","L"}
local shapes={
 I={{0,1},{1,1},{2,1},{3,1}},
 O={{1,0},{2,0},{1,1},{2,1}},
 T={{1,0},{0,1},{1,1},{2,1}},
 S={{1,0},{2,0},{0,1},{1,1}},
 Z={{0,0},{1,0},{1,1},{2,1}},
 J={{0,0},{0,1},{1,1},{2,1}},
 L={{2,0},{0,1},{1,1},{2,1}}
}
local rotations={}
for _,id in ipairs(ids) do
 rotations[id]={shapes[id]}
 local n=id=="I" and 4 or 3
 for r=2,4 do
  local a={}
  for _,p in ipairs(rotations[id][r-1]) do
   a[#a+1]=id=="O" and {p[1],p[2]} or {n-1-p[2],p[1]}
  end
  rotations[id][r]=a
 end
end
local function readBest()
 local ok,n=pcall(function()
  if not fs.exists(scorePath) or fs.isDir(scorePath) then return 0 end
  local f=fs.open(scorePath,"r"); if not f then return 0 end
  local v=tonumber(f.readAll()); f.close(); return v or 0
 end)
 return ok and math.max(0,math.floor(n)) or 0
end
local best=readBest()
local function saveBest()
 pcall(function()
  local f=fs.open(scorePath,"w"); if f then f.write(tostring(best)); f.close() end
 end)
end
local board,bag,active,nextId,held,usedHold,score,lines,level,paused,dead
local timer
local function addScore(n)
 score=score+n
 if score>best then best=score; saveBest() end
end
local function take()
 if #bag==0 then
  for _,id in ipairs(ids) do bag[#bag+1]=id end
  for i=#bag,2,-1 do local j=math.random(i); bag[i],bag[j]=bag[j],bag[i] end
 end
 return table.remove(bag)
end
local function fits(id,r,x,y)
 for _,p in ipairs(rotations[id][r]) do
  local a,b=x+p[1],y+p[2]
  if a<1 or a>W or b>H or (b>=1 and board[b][a]) then return false end
 end
 return true
end
local function spawn(id)
 active={id=id,r=1,x=4,y=0}
 if not fits(id,1,active.x,active.y) then dead=true end
end
local function newPiece()
 spawn(nextId); nextId=take(); usedHold=false
end
local function reset()
 board={}; for y=1,H do board[y]={} end
 bag={}; score=0; lines=0; level=1; paused=false; dead=false
 held=nil; nextId=take(); newPiece()
end
local function shift(dx,dy)
 local p=active
 if fits(p.id,p.r,p.x+dx,p.y+dy) then p.x=p.x+dx; p.y=p.y+dy; return true end
 return false
end
local function rotate(dir)
 local p=active; local r=(p.r-1+dir)%4+1
 -- Simple wall/floor kicks, not official SRS.
 for _,k in ipairs({{0,0},{-1,0},{1,0},{-2,0},{2,0},{0,-1},{-1,-1},{1,-1},{0,-2}}) do
  if fits(p.id,r,p.x+k[1],p.y+k[2]) then
   p.r=r; p.x=p.x+k[1]; p.y=p.y+k[2]; return
  end
 end
end
local function lock()
 local p=active
 for _,b in ipairs(rotations[p.id][p.r]) do
  if p.y+b[2]<1 then dead=true; return end
 end
 for _,b in ipairs(rotations[p.id][p.r]) do board[p.y+b[2]][p.x+b[1]]=p.id end
 local count=0; local y=H
 while y>=1 do
  local full=true
  for x=1,W do if not board[y][x] then full=false; break end end
  if full then table.remove(board,y); table.insert(board,1,{}); count=count+1
  else y=y-1 end
 end
 if count>0 then
  addScore(({100,300,500,800})[count]*level)
  lines=lines+count; level=math.floor(lines/10)+1
 end
 newPiece()
end
local function down(manual)
 if shift(0,1) then if manual then addScore(1) end else lock() end
end
local function drop()
 local n=0
 while shift(0,1) do n=n+1 end
 addScore(n*2); lock()
end
local function hold()
 if usedHold then return end
 local old=held; held=active.id
 if old then spawn(old) else newPiece() end
 usedHold=true
end
local function arm()
 if timer then os.cancelTimer(timer); timer=nil end
 if not paused and not dead then timer=os.startTimer(math.max(0.08,0.85*0.82^(level-1))) end
end
-- Build complete frames in memory and blit only changed rows.
local frame,previous={},{}
local fw,fh
local hex={}
for i=0,15 do hex[2^i]=string.format("%x",i) end
local function beginFrame()
 local w,h=S.getSize()
 if w~=fw or h~=fh then previous={}; fw,fh=w,h end
 frame={}
 for y=1,h do frame[y]={string.rep(" ",w),string.rep("0",w),string.rep("f",w)} end
end
local function put(x,y,s,fg,bg)
 if x<1 or x>fw or y<1 or y>fh then return end
 s=tostring(s):sub(1,fw-x+1)
 local row=frame[y]; local n=#s
 local function splice(old,new) return old:sub(1,x-1)..new..old:sub(x+n) end
 row[1]=splice(row[1],s)
 row[2]=splice(row[2],string.rep(hex[fg or C.white],n))
 row[3]=splice(row[3],string.rep(hex[bg or C.black],n))
end
local function present()
 for y,row in ipairs(frame) do
  local old=previous[y]
  if not old or old[1]~=row[1] or old[2]~=row[2] or old[3]~=row[3] then
   S.setCursorPos(1,y); S.blit(row[1],row[2],row[3])
  end
 end
 previous=frame
end
-- Each CC character is 6x9 pixels, divided into 2x3 equal subpixels.
-- Square blocks are 2x2 subpixels (or 4x4 on larger displays).
-- Horizontal boundaries align to character columns, so each glyph
-- contains at most two colors. The bottom-right sextant is background.
local function sextant(x,y,a,b,c)
 if a==b and b==c then put(x,y," ",C.white,a); return end
 local mask=0; local fg
 if a~=c then fg=a; mask=mask+3 end
 if b~=c then fg=b; mask=mask+12 end
 put(x,y,string.char(128+mask),fg,c)
end
local function drawBlocks(grid,width,height,x,y,scale)
 local columns=width*scale/2
 local rows=math.ceil(height*scale/3)
 local function sample(col,sub)
  local r=math.floor(sub/scale)+1
  local v=grid[r]; return v and v[math.floor(col*2/scale)+1] or C.black
 end
 for r=0,rows-1 do
  for col=0,columns-1 do
   sextant(x+col,y+r,sample(col,r*3),sample(col,r*3+1),sample(col,r*3+2))
  end
 end
end
local function preview(id,x,y)
 if not id then put(x,y,"--",C.gray); return end
 local grid={{},{}}
 for _,b in ipairs(shapes[id]) do grid[b[2]+1][b[1]+1]=palette[id] end
 drawBlocks(grid,4,2,x,y,2)
end
local function draw()
 beginFrame()
 local w,h=fw,fh
 if w<30 or h<16 then
  put(1,1,"CATRIS",C.cyan); put(1,3,"Need 30x16 screen.",C.yellow); put(1,4,"Resize or Q to exit.")
  present(); return
 end
 local scale=(w>=40 and h>=30) and 4 or 2
 local columns=W*scale/2
 local rows=math.ceil(H*scale/3)
 local bx=math.max(2,math.floor((w-(columns+23))/2)+2)
 local by=2
 local side=bx+columns+3
 local grid={}
 for y=1,H do
  grid[y]={}; for x=1,W do grid[y][x]=palette[board[y][x]] or C.black end
 end
 if not dead then
  local p=active; local gy=p.y
  while fits(p.id,p.r,p.x,gy+1) do gy=gy+1 end
  for _,b in ipairs(rotations[p.id][p.r]) do
   local x,y=p.x+b[1],gy+b[2]
   if y>=1 and y<=H and grid[y][x]==C.black then grid[y][x]=C.gray end
  end
  for _,b in ipairs(rotations[p.id][p.r]) do
   local x,y=p.x+b[1],p.y+b[2]
   if y>=1 and y<=H then grid[y][x]=palette[p.id] end
  end
 end
 put(bx-1,1,"CATRIS 1.0.1",C.cyan)
 drawBlocks(grid,W,H,bx,by,scale)
 for r=0,rows-1 do
  put(bx-1,by+r,"|",C.lightGray); put(bx+columns,by+r,"|",C.lightGray)
 end
 put(bx-1,by+rows,"+"..string.rep("-",columns).."+",C.lightGray)
 put(side,2,"Score "..score,C.white); put(side,3,"Best  "..best,C.yellow)
 put(side,4,"Lines "..lines,C.lightGray); put(side,5,"Level "..level,C.lightGray)
 put(side,6,"NEXT",C.cyan); preview(nextId,side,7)
 put(side,9,"HOLD",C.cyan); preview(held,side,10)
 put(side,12,"Arrows: move",C.lightGray); put(side,13,"Up/Z: rotate",C.lightGray)
 put(side,14,"Space: drop",C.lightGray); put(side,15,"C: hold",C.lightGray)
 put(side,16,"P: pause Q: exit",C.lightGray)
 if h>=18 then put(side,18,"R: new game",C.lightGray) end
 if dead or paused then
  local text=dead and "GAME OVER" or "PAUSED"
  local x=bx+math.floor((columns-#text)/2)
  put(x,by+math.floor(rows/2),text,C.white,C.gray)
  put(side,12,dead and "Enter: restart" or "P: resume",C.yellow)
 end
 present()
end
local function main()
 S.setCursorBlink(false); reset(); arm()
 while true do
  draw()
  local e,a,b=os.pullEventRaw()
  if e=="terminate" then break end
  if e=="timer" and a==timer then
   timer=nil
   if not paused and not dead then
    local w,h=S.getSize(); if w>=30 and h>=16 then down(false) end
   end
   arm()
  elseif e=="key" then
   if a==keys.q or a==keys.escape then break
   elseif (a==keys.r or (dead and a==keys.enter)) and not b then reset(); arm()
   elseif a==keys.p and not b and not dead then paused=not paused; arm()
   elseif not paused and not dead then
    local w,h=S.getSize()
    if w>=30 and h>=16 then
     if a==keys.left then shift(-1,0)
     elseif a==keys.right then shift(1,0)
     elseif a==keys.down then down(true); arm()
     elseif a==keys.up and not b then rotate(1)
     elseif a==keys.z and not b then rotate(-1)
     elseif a==keys.space and not b then drop(); arm()
     elseif a==keys.c and not b then hold(); arm() end
    end
   end
  end
 end
end
local ok,err=pcall(main)
if timer then os.cancelTimer(timer) end
S.setBackgroundColor(C.black); S.setTextColor(C.white); S.clear(); S.setCursorPos(1,1); S.setCursorBlink(false)
if not ok then printError(err) end
