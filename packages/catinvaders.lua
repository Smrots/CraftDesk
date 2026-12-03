-- CatInvaders 1.0.0 - standalone retro arcade game.
local S=term.current()
local C=colors
local W,H
local player,invaders,shots,bombs,shields,score,lives,wave,dir,step,cool,paused,dead
local best=0
local path="/catinvaders-score.dat"
pcall(function() local f=fs.open(path,"r"); if f then best=math.max(0,tonumber(f.readAll()) or 0); f.close() end end)
local function saveBest()
 pcall(function() local f=assert(fs.open(path,"w")); f.write(tostring(best)); f.close() end)
end
local function startWave()
 invaders={}; shots={}; bombs={}; dir=1; step=0; cool=0
 local cols=math.min(8,math.floor((W-4)/4))
 for row=1,3 do for col=1,cols do invaders[#invaders+1]={x=2+(col-1)*4,y=1+row*2,kind=row} end end
 shields={}
 for k=1,3 do
  local x=math.floor(k*W/4)
  for dy=0,1 do for dx=-2,2 do if dy==0 or math.abs(dx)>0 then shields[(H-5+dy)*W+x+dx-1]=true end end end
 end
end
local function reset()
 player=math.floor(W/2); score=0; lives=3; wave=1; paused=false; dead=false; startWave()
end
local function hitShield(x,y)
 local id=y*W+x-1
 if shields[id] then shields[id]=nil; return true end
end
local function fire()
 if cool==0 then shots[#shots+1]={x=player,y=H-2}; cool=5 end
end
local function tick()
 if paused or dead then return end
 if cool>0 then cool=cool-1 end
 step=step+1
 for i=#shots,1,-1 do
  local b=shots[i]; b.y=b.y-1; local hit=hitShield(b.x,b.y)
  if not hit then
   for j=#invaders,1,-1 do
    local v=invaders[j]
    if b.y==v.y and math.abs(b.x-v.x)<=1 then
     score=score+(4-v.kind)*10; if score>best then best=score end
     table.remove(invaders,j); hit=true; break
    end
   end
  end
  if hit or b.y<1 then table.remove(shots,i) end
 end
 for i=#bombs,1,-1 do
  local b=bombs[i]; b.y=b.y+1; local hit=hitShield(b.x,b.y)
  if not hit and not dead and b.y==H-1 and math.abs(b.x-player)<=1 then
   lives=lives-1; hit=true; if lives<=0 then lives=0; dead=true; saveBest() end
  end
  if hit or b.y>=H then table.remove(bombs,i) end
 end
 if #invaders==0 and not dead then wave=wave+1; saveBest(); startWave(); return end
 local speed=math.max(2,12-wave-math.floor((24-#invaders)/4))
 if step%speed==0 then
  local edge=false
  for _,v in ipairs(invaders) do if v.x+dir<2 or v.x+dir>W-3 then edge=true; break end end
  if edge then dir=-dir end
  for _,v in ipairs(invaders) do
   if edge then v.y=v.y+1 else v.x=v.x+dir end
   if v.y>=H-2 then dead=true; saveBest() end
  end
  if #invaders>0 and math.random(1,3)==1 then
   local v=invaders[math.random(#invaders)]; bombs[#bombs+1]={x=v.x,y=v.y}
  end
 end
end
local previous={}
local function draw()
 local w,h=S.getSize()
 local frame={}
 for y=1,h do frame[y]={string.rep(" ",w),string.rep("0",w),string.rep("f",w)} end
 local function put(x,y,s,fg)
  if x<1 or x>w or y<1 or y>h then return end
  s=s:sub(1,w-x+1); local r=frame[y]; local n=#s
  r[1]=r[1]:sub(1,x-1)..s..r[1]:sub(x+n)
  r[2]=r[2]:sub(1,x-1)..string.rep(colors.toBlit(fg or C.white),n)..r[2]:sub(x+n)
 end
 if not W or w~=W or h~=H+2 then put(1,1,"CATINVADERS",C.cyan); put(1,3,"Need 30x18; resize or Q",C.yellow)
 else
  put(1,1,"S "..score.." HI "..best.." L"..lives.." W"..wave,C.cyan)
  for _,v in ipairs(invaders) do put(v.x-1,v.y+1,step%2==0 and "[o]" or "<o>",({C.magenta,C.cyan,C.lime})[v.kind]) end
  for id in pairs(shields) do put(id%W+1,math.floor(id/W)+1,"#",C.green) end
  for _,b in ipairs(shots) do put(b.x,b.y+1,"|",C.white) end
  for _,b in ipairs(bombs) do put(b.x,b.y+1,"!",C.red) end
  if not dead then put(player-1,H,"/^\\",C.white) end
  if paused or dead then put(math.max(1,math.floor(w/2)-7),math.floor(h/2),dead and "GAME OVER - R" or "PAUSED - P",C.yellow) end
  put(1,h-1,"Arrows move | Space fire",C.lightGray); put(1,h,"P pause R restart Q exit",C.cyan)
 end
 for y,r in ipairs(frame) do
  local old=previous[y]
  if not old or r[1]~=old[1] or r[2]~=old[2] or r[3]~=old[3] then S.setCursorPos(1,y); S.blit(r[1],r[2],r[3]) end
 end
 previous=frame
end
local function layout()
 local w,h=S.getSize()
 if w<30 or h<18 then return false end
 if W~=w or H~=h-2 then W,H=w,h-2; previous={}; reset() end
 return true
end
local timer
local function main()
 S.setCursorBlink(false); layout(); draw(); timer=os.startTimer(0.1)
 local held={}
 while true do
  local e,a,b=os.pullEventRaw()
  if e=="terminate" or (e=="key" and (a==keys.q or a==keys.escape)) then break end
  if e=="timer" and a==timer then
   if layout() and not paused and not dead then
    if held[keys.left] then player=math.max(2,player-1) end
    if held[keys.right] then player=math.min(W-1,player+1) end
    if held[keys.space] then fire() end
    tick()
   end
   timer=os.startTimer(0.1)
  elseif e=="key" and layout() then
   if a==keys.r and not b then saveBest(); reset()
   elseif a==keys.p and not b and not dead then paused=not paused; held={}
   else held[a]=true end
  elseif e=="key_up" then held[a]=nil
  elseif e=="term_resize" then previous={}; layout() end
  draw()
 end
end
local ok,why=pcall(main)
if timer then pcall(os.cancelTimer,timer) end
saveBest()
S.setBackgroundColor(C.black); S.setTextColor(C.white); S.clear(); S.setCursorPos(1,1)
if not ok then printError(why) end
