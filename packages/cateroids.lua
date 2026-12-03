-- Cateroids 1.1.1 - vector-style arcade game for CC:Tweaked.
-- SPDX-License-Identifier: GPL-3.0-only
local S=term.current()
local C=colors
local pi=math.pi
local tau=2*pi
local path="/cateroids-score.dat"
local best=0
pcall(function()
 local f=fs.open(path,"r")
 if f then best=math.max(0,math.floor(tonumber(f.readAll()) or 0)); f.close() end
end)
local function save()
 pcall(function()
  local f=fs.open(path,"w")
  if f then f.write(tostring(best)); f.close() end
 end)
end

-- Fixed-step simulation. A subpixel is square on the CC terminal.
local W,H,tw,th,layoutW,layoutH
local ship,rocks,shots,particles,score,lives,wave,shield,cool,paused,dead
local held={}
local function wrap(v,n) return v%n end
local function distance(ax,ay,bx,by)
 local dx=math.abs(ax-bx)%W; local dy=math.abs(ay-by)%H
 dx=math.min(dx,W-dx); dy=math.min(dy,H-dy)
 return dx*dx+dy*dy
end
local function award(n)
 score=score+n
 if score>best then best=score end
end
local function burst(x,y,n)
 for i=1,n do
  if #particles>=100 then break end
  local a=math.random()*tau; local v=0.2+math.random()*0.9
  particles[#particles+1]={x=x,y=y,vx=math.cos(a)*v,vy=math.sin(a)*v,ttl=5+math.random(12)}
 end
end
local radii={3,5,8}
local function rock(size,x,y)
 local a=math.random()*tau
 local v=0.20+math.random()*0.16+(3-size)*0.12+math.min(wave,15)*0.018
 local r=radii[size]
 local outline={}
 for i=1,8 do
  local theta=(i-1)*tau/8
  local d=r*(0.76+math.random()*0.24)
  outline[i]={math.cos(theta)*d,math.sin(theta)*d}
 end
 rocks[#rocks+1]={size=size,r=r,x=x,y=y,vx=math.cos(a)*v,vy=math.sin(a)*v,
  a=math.random()*tau,spin=(math.random()-0.5)*0.065,outline=outline}
end
local function respawn()
 ship={x=W/2,y=H/2,vx=0,vy=0,a=-pi/2}
 shield=45
end
local function startWave()
 for i=1,math.min(3+wave,12) do
  local x,y
  for j=1,100 do
   x=math.random()*W; y=math.random()*H
   if distance(x,y,ship.x,ship.y)>math.min(18,H/3)^2 then break end
  end
  rock(3,x,y)
 end
 shield=math.max(shield,35)
end
local function reset()
 rocks={}; shots={}; particles={}; held={}
 score=0; lives=3; wave=1; cool=0; paused=false; dead=false
 respawn(); startWave()
end
local function fire()
 if cool>0 or #shots>=12 then return end
 local dx,dy=math.cos(ship.a),math.sin(ship.a)
 shots[#shots+1]={x=wrap(ship.x+dx*4,W),y=wrap(ship.y+dy*4,H),
  vx=ship.vx+dx*2.6,vy=ship.vy+dy*2.6,ttl=25}
 cool=5
end
local function advance(p)
 p.x=wrap(p.x+p.vx,W); p.y=wrap(p.y+p.vy,H)
end
local function tick()
 if paused or dead then return end
 if shield>0 then shield=shield-1 end
 if cool>0 then cool=cool-1 end
 if held[keys.left] or held[keys.a] then ship.a=ship.a-0.14 end
 if held[keys.right] or held[keys.d] then ship.a=ship.a+0.14 end
 if held[keys.up] or held[keys.w] then
  ship.vx=ship.vx+math.cos(ship.a)*0.10
  ship.vy=ship.vy+math.sin(ship.a)*0.10
 end
 local speed=math.sqrt(ship.vx^2+ship.vy^2)
 if speed>1.8 then ship.vx=ship.vx*1.8/speed; ship.vy=ship.vy*1.8/speed end
 advance(ship); ship.vx=ship.vx*0.994; ship.vy=ship.vy*0.994
 if held[keys.space] then fire() end
 for _,r in ipairs(rocks) do advance(r); r.a=r.a+r.spin end
 for i=#particles,1,-1 do
  local p=particles[i]; advance(p); p.ttl=p.ttl-1
  if p.ttl<=0 then table.remove(particles,i) end
 end
 for i=#shots,1,-1 do
  local b=shots[i]; advance(b); b.ttl=b.ttl-1
  local hit=false
  for j=#rocks,1,-1 do
   local r=rocks[j]
   if distance(b.x,b.y,r.x,r.y)<=r.r^2 then
    table.remove(rocks,j); burst(r.x,r.y,8)
    award(({100,50,20})[r.size])
    if r.size>1 then rock(r.size-1,r.x,r.y); rock(r.size-1,r.x,r.y) end
    hit=true; break
   end
  end
  if hit or b.ttl<=0 then table.remove(shots,i) end
 end
 if shield==0 then
  for _,r in ipairs(rocks) do
   if distance(ship.x,ship.y,r.x,r.y)<=(r.r+2)^2 then
    burst(ship.x,ship.y,18); lives=lives-1; save()
    if lives<=0 then dead=true else respawn() end
    break
   end
  end
 end
 if #rocks==0 and not dead then wave=wave+1; startWave(); save() end
end

-- Monochrome pixel framebuffer. Each CC glyph encodes six subpixels.
-- The sixth bit is encoded by inverting foreground/background.
local pixels={}
local previous={}
local function pixel(x,y)
 x=math.floor(x+0.5)%W; y=math.floor(y+0.5)%H
 pixels[y*W+x]=true
end
local function line(x0,y0,x1,y1)
 x0=math.floor(x0+0.5); y0=math.floor(y0+0.5)
 x1=math.floor(x1+0.5); y1=math.floor(y1+0.5)
 local dx=math.abs(x1-x0); local dy=-math.abs(y1-y0)
 local sx=x0<x1 and 1 or -1; local sy=y0<y1 and 1 or -1
 local err=dx+dy
 while true do
  pixel(x0,y0)
  if x0==x1 and y0==y1 then break end
  local e=2*err
  if e>=dy then err=err+dy; x0=x0+sx end
  if e<=dx then err=err+dx; y0=y0+sy end
 end
end
local function polygon(x,y,a,vertices)
 local ca,sa=math.cos(a),math.sin(a)
 local points={}
 for i,p in ipairs(vertices) do points[i]={x+p[1]*ca-p[2]*sa,y+p[1]*sa+p[2]*ca} end
 for i,p in ipairs(points) do
  local q=points[i%#points+1]; line(p[1],p[2],q[1],q[2])
 end
end
local shipShape={{4,0},{-3,-2.5},{-1.5,0},{-3,2.5}}
local function drawShip()
 polygon(ship.x,ship.y,ship.a,shipShape)
 if shield>0 then
  for i=0,7 do
   local a=i*tau/8; pixel(ship.x+6*math.cos(a),ship.y+6*math.sin(a))
  end
 end
 if held[keys.up] or held[keys.w] then
  local a=ship.a
  line(ship.x-3*math.cos(a),ship.y-3*math.sin(a),ship.x-6*math.cos(a),ship.y-6*math.sin(a))
 end
end
local function row(y,s,fg,bg)
 s=s:sub(1,tw); s=s..string.rep(" ",tw-#s)
 fg=fg or string.rep("0",tw); bg=bg or string.rep("f",tw)
 local old=previous[y]
 if not old or old[1]~=s or old[2]~=fg or old[3]~=bg then
  S.setCursorPos(1,y); S.blit(s,fg,bg); previous[y]={s,fg,bg}
 end
end
local function draw()
 local w,h=S.getSize()
 if w<30 or h<12 then
  tw,th=w,h; previous={}
  for y=1,h do row(y,y==1 and "Need 30x12; resize or Q" or "") end
  return
 end
 pixels={}
 for _,r in ipairs(rocks) do polygon(r.x,r.y,r.a,r.outline) end
 for _,b in ipairs(shots) do pixel(b.x,b.y) end
 for _,p in ipairs(particles) do pixel(p.x,p.y) end
 if not dead then drawShip() end
 row(1,"CATEROIDS   "..score.."   HI "..best.."   L:"..lives.." W:"..wave)
 for cy=0,H/3-1 do
  local chars,fg,bg={},{},{}
  for cx=0,W/2-1 do
   local mask=0
   for sy=0,2 do for sx=0,1 do
    if pixels[(cy*3+sy)*W+cx*2+sx] then mask=mask+2^(sy*2+sx) end
   end end
   local n=cx+1
   if mask==0 then chars[n]=" "; fg[n]="0"; bg[n]="f"
   elseif mask==63 then chars[n]=" "; fg[n]="f"; bg[n]="0"
   elseif mask>=32 then chars[n]=string.char(128+63-mask); fg[n]="f"; bg[n]="0"
   else chars[n]=string.char(128+mask); fg[n]="0"; bg[n]="f" end
  end
  row(cy+2,table.concat(chars),table.concat(fg),table.concat(bg))
 end
 local status=dead and "GAME OVER - R to restart" or paused and "PAUSED - P to resume" or "Arrows: steer/thrust  Space: fire"
 row(th-1,status)
 row(th,"P: pause   R: restart   Q: exit")
end
local function layout()
 local w,h=S.getSize()
 if w<30 or h<12 then return false end
 if w~=layoutW or h~=layoutH or not ship then
  local oldW,oldH=W,H
  tw,th=w,h; layoutW,layoutH=w,h; W=w*2; H=(h-3)*3; previous={}
  if not ship then reset()
  elseif oldW and oldH then
   local function resize(p) p.x=wrap(p.x*W/oldW,W); p.y=wrap(p.y*H/oldH,H) end
   resize(ship)
   for _,list in ipairs({rocks,shots,particles}) do for _,p in ipairs(list) do resize(p) end end
  end
 else
  tw,th=w,h
 end
 return true
end
local timer
local function arm() timer=os.startTimer(0.05) end
local function main()
 S.setCursorBlink(false)
 layout()
 if ship then draw() else local w,h=S.getSize(); tw,th=w,h; row(1,"Need 30x12; resize or Q") end
 arm()
 while true do
  local e,a,b=os.pullEventRaw()
  if e=="terminate" or (e=="key" and (a==keys.q or a==keys.escape)) then break end
  if e=="timer" and a==timer then
   timer=nil
   if layout() then tick() end; draw()
   arm()
  elseif e=="key" then
   if a==keys.p and not b and ship and not dead then paused=not paused; held={}; if layout() then draw() end
   elseif a==keys.r and not b and layout() then save(); reset(); draw()
   elseif not paused and not dead then held[a]=true end
  elseif e=="key_up" then held[a]=nil
  elseif e=="term_resize" then previous={}; layout(); draw() end
 end
end
local ok,err=pcall(main)
if timer then os.cancelTimer(timer) end
save()
S.setBackgroundColor(C.black); S.setTextColor(C.white); S.clear(); S.setCursorPos(1,1)
if not ok then printError(err) end
