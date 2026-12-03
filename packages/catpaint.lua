-- CatPaint 1.0.0 - local 16-colour pixel art editor; .nfp format.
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
local hex="0123456789abcdef"
local artW,artH=16,12
local art={}
local undo={}
local ink="1"
local cx,cy=1,1
local dirty=false
local path="/craftdesk-data/art.nfp"
local status="Click or arrows + Space to draw."
local function blank()
 art={}; for y=1,artH do art[y]=string.rep(" ",artW) end
end
blank()
local function checkpoint()
 local old={}; for i,v in ipairs(art) do old[i]=v end
 undo[#undo+1]=old; if #undo>20 then table.remove(undo,1) end
end
local function pixel(x,y,colour)
 if x<1 or x>artW or y<1 or y>artH or art[y]:sub(x,x)==colour then return end
 checkpoint(); art[y]=art[y]:sub(1,x-1)..colour..art[y]:sub(x+1); dirty=true
end
local function fill(x,y)
 local target=art[y]:sub(x,x)
 if target==ink then return end
 checkpoint()
 local stack={{x,y}}
 while #stack>0 do
  local p=table.remove(stack); local a,b=p[1],p[2]
  if a>=1 and a<=artW and b>=1 and b<=artH and art[b]:sub(a,a)==target then
   art[b]=art[b]:sub(1,a-1)..ink..art[b]:sub(a+1)
   stack[#stack+1]={a+1,b}; stack[#stack+1]={a-1,b}; stack[#stack+1]={a,b+1}; stack[#stack+1]={a,b-1}
  end
 end
 dirty=true
end
local function draw()
 clear("CATPAINT / "..(dirty and "Unsaved" or "Ready"))
 local w,h=S.getSize()
 if w<22 or h<18 then put(1,3,"Need 22x18 or larger",C.yellow); put(1,h,"Q exit"); return end
 for y=1,artH do
  for x=1,artW do
   local ch=art[y]:sub(x,x)
   local bg=ch==" " and ((x+y)%2==0 and C.gray or C.lightGray) or 2^tonumber(ch,16)
   put(x+1,y+1,x==cx and y==cy and "+" or " ",bg==C.white and C.black or C.white,bg)
  end
 end
 for i=0,15 do
  local x=20+i%2; local y=2+math.floor(i/2)
  local ch=hex:sub(i+1,i+1)
  put(x,y,ch==ink and "*" or " ",i==0 and C.black or C.white,2^i)
 end
 put(20,10,ink==" " and "E" or ink,C.cyan)
 put(1,h-4,status,C.lightGray)
 put(1,h-3,"Space paint F fill X erase",C.cyan)
 put(1,h-2,"C color U undo N new",C.cyan)
 put(1,h-1,"S save O open Q exit",C.cyan)
 put(1,h,path,C.lightGray)
end
local function choosePath()
 local p=ask("Filename (blank=current): ")
 if p=="" then return path end
 if not p:match("^[%w_-]+%.nfp$") then status="Use simple name.nfp"; return end
 return "/craftdesk-data/"..p
end
local function saveArt()
 local p=choosePath(); if not p then return end
 if fs.exists(p) and p~=path and ask("Replace file? y/N "):lower()~="y" then return end
 local ok,why=pcall(function()
  if not fs.exists("/craftdesk-data") then fs.makeDir("/craftdesk-data") end
  local tmp,bak=p..".tmp",p..".bak"
  local f=assert(fs.open(tmp,"w")); local good,err=pcall(f.write,table.concat(art,"\n").."\n"); f.close(); if not good then error(err,0) end
  if fs.exists(p) then if fs.exists(bak) then fs.delete(bak) end; fs.move(p,bak) end
  local moved,err=pcall(fs.move,tmp,p)
  if not moved then if fs.exists(bak) and not fs.exists(p) then pcall(fs.copy,bak,p) end; error(err,0) end
 end)
 if ok then path=p; dirty=false; status="Saved NFP image" else status=tostring(why) end
end
local function discard() return not dirty or ask("Discard unsaved changes? y/N "):lower()=="y" end
local function openArt()
 if not discard() then return end
 local p=choosePath(); if not p then return end
 local file=fs.exists(p) and p or p..".bak"
 local f=fs.open(file,"r"); if not f then status="File not found"; return end
 local a={}; local valid=true
 while true do
  local line=f.readLine(); if line==nil then break end
  if #line>artW or line:find("[^0-9a-f ]") or #a>=artH then valid=false; break end
  a[#a+1]=line..string.rep(" ",artW-#line)
 end
 f.close()
 if not valid then status="Image must fit 16x12"; return end
 while #a<artH do a[#a+1]=string.rep(" ",artW) end
 art=a; undo={}; path=p; dirty=false; status="Opened"
end
while true do
 draw()
 local e,a,b,c=os.pullEventRaw()
  if e=="key" and (a==keys.c or a==keys.n or a==keys.s or a==keys.o or a==keys.q) then e="ignored"
  elseif e=="char" and (a:lower()=="c" or a:lower()=="n" or a:lower()=="s" or a:lower()=="o" or a:lower()=="q") then e="key"; a=keys[a:lower()]; b=false end
 if e=="terminate" or (e=="key" and (a==keys.q or a==keys.escape)) then if discard() then return end
 elseif e=="key" then
  if a==keys.left then cx=math.max(1,cx-1) elseif a==keys.right then cx=math.min(artW,cx+1)
  elseif a==keys.up then cy=math.max(1,cy-1) elseif a==keys.down then cy=math.min(artH,cy+1)
  elseif a==keys.space then pixel(cx,cy,ink)
  elseif a==keys.x then ink=" "
  elseif a==keys.c then local v=ask("Color 0-f: "):lower(); if #v==1 and hex:find(v,1,true) then ink=v end
  elseif a==keys.f then fill(cx,cy)
  elseif a==keys.u and #undo>0 then art=table.remove(undo); dirty=true
  elseif a==keys.n and discard() then blank(); undo={}; dirty=false; path="/craftdesk-data/art.nfp"
  elseif a==keys.s then saveArt()
  elseif a==keys.o then openArt() end
 elseif e=="mouse_click" or e=="mouse_drag" then
  local w,h=S.getSize()
  if w>=22 and h>=18 then
   if b>=2 and b<=17 and c>=2 and c<=13 then cx,cy=b-1,c-1; pixel(cx,cy,a==2 and " " or ink)
   elseif e=="mouse_click" and b>=20 and b<=21 and c>=2 and c<=9 then local i=(c-2)*2+b-20; ink=hex:sub(i+1,i+1) end
  end
 end
end
