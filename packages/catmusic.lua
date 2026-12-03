-- CatMusic 0.2.0 - CC:Tweaked music player
-- Adapted from ComputerCraft Streaming Music by Terren Gurule.
-- https://github.com/terreng/computercraft-streaming-music
-- Original MIT license:
-- Copyright (c) 2024 Terren Gurule
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
-- The above copyright notice and this permission notice shall be included in all
-- copies or substantial portions of the Software.
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
-- SOFTWARE.

local argv = {...}
local API = "https://ipod-2to6magyna-uc.a.run.app/?v=2.1&"
local SAVE = "/catmusic-favourites.json"
local SESSION="/catmusic-session.json"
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

local makeDecoder = require("cc.audio.dfpwm").make_decoder
local speakers = {peripheral.find("speaker")}
if #speakers == 0 then error("Attach a ComputerCraft speaker first.", 0) end
local C = colors
local W,H = term.getSize()
if W < 25 or H < 13 then error("CatMusic requires a 25x13 or larger terminal.",0) end
local page, queue, results, saved = 1, {}, {}, {}
local selected, offset = {1,1,1,1}, {0,0,0,0}
local current, stream, decoder, pcm, sent, firstChunk
local active, loading, running = false,false,true
local volume, repeatMode = 1, 0
local status, searchStatus = "Ready", "Paste a YouTube URL or search."
local query, editing, searchURL, audioURL = "",false,nil,nil
local ignoreSearchChar=false
local pending, hit = {},{}
local samples = 0
local function close(h) if h then pcall(h.close) end end
local function readSaved()
  local path=fs.exists(SAVE) and SAVE or SAVE..".bak"
  if not fs.exists(path) then return end
  local f=fs.open(path,"r"); if not f then return end
  local raw=f.readAll(); f.close()
  local ok,t=pcall(textutils.unserializeJSON,raw)
  if ok and type(t)=="table" then for _,v in ipairs(t) do if type(v)=="table" and (type(v.id)=="string" or type(v.id)=="number") then saved[#saved+1]=v end end end
end
local function saveSaved()
  return safeWrite(SAVE,textutils.serializeJSON(saved))
end
readSaved()
local function valid(t)
  return type(t)=="table" and (type(t.id)=="string" or type(t.id)=="number")
end
local function restoreSession()
  local path=fs.exists(SESSION) and SESSION or SESSION..".bak"
  if not fs.exists(path) then return end
  local f=fs.open(path,"r"); if not f then return end
  local raw=f.readAll(); f.close()
  local ok,data=pcall(textutils.unserializeJSON,raw)
  if not ok or type(data)~="table" then return end
  if type(data.queue)=="table" then for _,v in ipairs(data.queue) do if valid(v) then queue[#queue+1]=v end end end
  if valid(data.current) then current=data.current; status="Restored; Play to restart" end
  if type(data.volume)=="number" and data.volume>=0 and data.volume<=3 then volume=data.volume end
  if data.repeatMode==0 or data.repeatMode==1 or data.repeatMode==2 then repeatMode=data.repeatMode end
end
restoreSession()
local lastSession
local sessionError=false
local function persist()
  local ok,raw=pcall(textutils.serializeJSON,{queue=queue,current=current,volume=volume,repeatMode=repeatMode})
  if ok and raw~=lastSession then
    if safeWrite(SESSION,raw) then lastSession=raw; sessionError=false else sessionError=true end
  end
end
local function title(t) return tostring(t and t.name or "Untitled") end
local function artist(t) return tostring(t and t.artist or "") end
local function tracks(t)
  local out={}
  if type(t)=="table" and t.type=="playlist" and type(t.playlist_items)=="table" then
    for _,v in ipairs(t.playlist_items) do if valid(v) then out[#out+1]=v end end
  elseif valid(t) then out[1]=t end
  return out
end
local function label(x,y,s,fg,bg)
  if y<1 or y>H or x>W then return end
  s=tostring(s):gsub("[%c]"," ")
  if x<1 then s=s:sub(2-x); x=1 end
  term.setCursorPos(x,y); term.setTextColor(fg or C.white); term.setBackgroundColor(bg or C.black)
  term.write(s:sub(1,W-x+1))
end
local function line(y,bg)
  term.setBackgroundColor(bg); term.setCursorPos(1,y); term.clearLine()
end
local function button(x,y,s,fn,selectedButton)
  local str=" "..s.." "
  label(x,y,str,selectedButton and C.black or C.white,selectedButton and C.lime or C.gray)
  hit[#hit+1]={x=x,y=y,w=#str,fn=fn}
end
local function stopStream(stopSound)
  close(stream); stream,pcm,sent,decoder,firstChunk=nil,nil,nil,nil,nil
  audioURL=nil; loading=false
  if stopSound then for _,sp in ipairs(speakers) do pcall(sp.stop) end end
end
local function request(url)
  if pending[url] then return true end
  local ok,a,b=pcall(http.request,{url=url,binary=true})
  if not ok or not a then return false,tostring(ok and b or a) end
  pending[url]=true; return true
end
local function start(t, stopSound)
  stopStream(stopSound~=false)
  current=t; samples=0; active=valid(t)
  if not active then status="Queue empty"; return end
  audioURL=API.."id="..textutils.urlEncode(tostring(t.id))
  loading=true; status="Connecting..."
  local ok,why=request(audioURL)
  if not ok then active=false; loading=false; audioURL=nil; status="Network: "..why end
end
local function advance(natural)
  local prev=current
  if natural and prev and (repeatMode==2 or (repeatMode==1 and #queue==0)) then start(prev,false); return end
  if repeatMode==1 and prev and #queue>0 then queue[#queue+1]=prev end
  if #queue>0 then start(table.remove(queue,1),not natural)
  else stopStream(not natural); active=false; current=nil; status="Queue finished" end
end
local function toggle()
  if active then stopStream(true); active=false; status="Stopped (Play restarts)"
  elseif current then start(current)
  elseif #queue>0 then advance(false) end
end
local function search()
  editing=false
  if query:match("^%s*$") then return end
  searchURL=API.."search="..textutils.urlEncode(query)
  results={}; selected[2],offset[2]=1,0; searchStatus="Searching..."
  local ok,why=request(searchURL)
  if not ok then searchURL=nil; searchStatus="Network: "..why end
end
local function listFor()
  if page==2 then return results elseif page==3 then return queue elseif page==4 then return saved end
  return queue
end
local function chosen() return listFor()[selected[page]] end
local function playChoice()
  local t=chosen(); if not t then return end
  if page==3 then start(table.remove(queue,selected[page])); selected[page]=math.max(1,math.min(selected[page],#queue))
  else
    local a=tracks(t); if #a==0 then status="No playable tracks"; return end
    if t.type=="playlist" then queue={} end
    for i=#a,2,-1 do table.insert(queue,1,a[i]) end
    start(a[1])
  end
  page=1
end
local function enqueue(first)
  local a=tracks(chosen()); if #a==0 then return end
  if first then for i=#a,1,-1 do table.insert(queue,1,a[i]) end
  else for _,t in ipairs(a) do queue[#queue+1]=t end end
  searchStatus="Added "..#a.." track(s)"; status="Queued "..#a.." track(s)"
end
local function favourite()
  local previousCount=#saved
  local t=page==1 and current or chosen(); if not t then return end
  for _,v in ipairs(tracks(t)) do
    local exists=false
    for _,old in ipairs(saved) do if tostring(old.id)==tostring(v.id) then exists=true; break end end
    if not exists then saved[#saved+1]={id=v.id,name=title(v),artist=artist(v)} end
  end
  if saveSaved() then status="Saved favourite(s)"; searchStatus="Saved favourite(s)" else while #saved>previousCount do table.remove(saved) end; status="Could not save favourites" end
end
local naming=false
local ignoreNameChar=false
local playlistName=""
local function saveQueue(name)
  local a={}
  if current then a[#a+1]=current end
  for _,v in ipairs(queue) do a[#a+1]=v end
  if #a==0 then status="Queue empty"; return end
  local id="local:"..tostring(os.epoch("utc"))
  saved[#saved+1]={id=id,name=name~="" and name or ("Queue "..os.day().." "..textutils.formatTime(os.time(),true)),type="playlist",playlist_items=a}
  if saveSaved() then status="Playlist saved"; page=4; selected[4]=#saved else table.remove(saved); status="Save failed" end
end
local function beginQueueName() naming=true; playlistName=''; ignoreNameChar=false end
local function reorder(delta)
  if page~=3 then return end
  local i=selected[3]; local j=i+delta
  if queue[i] and queue[j] then queue[i],queue[j]=queue[j],queue[i]; selected[3]=j end
end
local function removeChoice()
  if page~=3 and page~=4 then return end
  local a=listFor(); if not a[selected[page]] then return end
  local i=selected[page]; local old=table.remove(a,i)
  if page==4 and not saveSaved() then table.insert(a,i,old); status='Could not save removal'; return end
  selected[page]=math.max(1,math.min(i,#a))
end
local function changePage(p) page=p; editing=false end
local function startEdit() page=2; editing=true; query="" end
local function vol(d) volume=math.max(0,math.min(3,volume+d)) end
local function rows() return math.max(1,math.floor((H-8)/2)) end
local function clampSelection()
  local n=#listFor(); local p=page
  selected[p]=math.max(1,math.min(math.max(1,n),selected[p]))
  offset[p]=math.max(0,math.min(offset[p],math.max(0,n-rows())))
  if selected[p]<=offset[p] then offset[p]=selected[p]-1 end
  if selected[p]>offset[p]+rows() then offset[p]=selected[p]-rows() end
end
local function move(d) selected[page]=selected[page]+d; clampSelection() end
local parent=term.current()
local canvas=window.create(parent,1,1,W,H,false)
local function draw()
  W,H=parent.getSize(); canvas.reposition(1,1,W,H); term.redirect(canvas); hit={}; term.setCursorBlink(false)
  term.setBackgroundColor(C.black); term.clear()
  line(1,C.gray)
  local tabs={"Play","Find","Queue","Saved"}
  local x=1
  for i,name in ipairs(tabs) do local p=i; button(x,1,name,function() changePage(p) end,page==p); x=x+#name+2 end
  label(2,2,"CATMUSIC / 0.2.0",C.lime)
  if page==1 then
    label(2,4,current and title(current) or "Nothing playing",C.white)
    label(2,5,artist(current),C.lightGray)
    label(2,7,status,loading and C.yellow or C.cyan)
    label(2,8,string.format("Queued audio %02d:%02d",math.floor(samples/48000/60),math.floor(samples/48000)%60),C.lightGray)
    button(2,10,active and "Stop" or "Play",toggle,true)
    button(9,10,"Skip",function() advance(false) end)
    button(16,10,"Find",startEdit)
    if H>=15 then
      button(2,12,"-",function() vol(-0.15) end)
      label(6,12,string.format("Vol %3d%%",math.floor(volume/3*100+0.5)),C.white)
      button(16,12,"+",function() vol(0.15) end)
      button(2,14,({"Repeat off","Repeat all","Repeat one"})[repeatMode+1],function() repeatMode=(repeatMode+1)%3 end)
      button(16,14,"Save",favourite)
    end
    if H>=18 then label(2,16,"Next: "..(queue[1] and title(queue[1]) or "--"),C.lightGray) end
    label(2,H-1,"Space play/stop | S find",C.gray)
  else
    clampSelection()
    if page==2 then
      line(3,C.gray); label(2,3,query=="" and "Search or paste URL" or query:sub(-math.max(1,W-3)),C.white,C.gray)
      hit[#hit+1]={x=1,y=3,w=W,fn=startEdit}
      label(2,4,editing and "Enter to search / Esc cancel" or searchStatus,C.cyan)
      if editing then term.setCursorPos(math.min(W,2+#query:sub(-math.max(1,W-3))),3); term.setCursorBlink(true) end
    else label(2,3,(page==3 and "UP NEXT" or "FAVOURITES").." / "..#listFor(),C.cyan) end
    local list=listFor()
    for row=1,rows() do
      local i=offset[page]+row; local t=list[i]; if not t then break end
      local y=5+(row-1)*2; local bg=i==selected[page] and C.gray or C.black
      line(y,bg); line(y+1,bg)
      label(2,y,(t.type=="playlist" and "+ " or "  ")..title(t),C.white,bg)
      label(4,y+1,artist(t),C.lightGray,bg)
      local index=i
      hit[#hit+1]={x=1,y=y,w=W,fn=function() selected[page]=index end}
      hit[#hit+1]={x=1,y=y+1,w=W,fn=function() selected[page]=index end}
    end
    if #list==0 then label(2,6,page==2 and "No results yet" or "Nothing here yet",C.lightGray) end
    label(2,H-3,#list>0 and string.format("%d/%d  Up/Down",selected[page],#list) or "",C.gray)
    button(1,H-2,"Play",playChoice,true)
    if page==3 then button(7,H-2,"Remove",removeChoice); button(16,H-2,"Save",beginQueueName)
    else button(7,H-2,"Add",function() enqueue(false) end); button(12,H-2,"Next",function() enqueue(true) end); button(18,H-2,page==4 and "Del" or "Save",page==4 and removeChoice or favourite) end
    label(2,H-1,page==2 and "S search | Enter play" or page==3 and "L save | [ ] reorder" or "Enter play | D remove",C.gray)
  end
  line(H,C.gray); label(2,H,sessionError and "Session save failed" or "1-4 tabs  Q quit",sessionError and C.orange or C.white,C.gray)
  if naming then line(H-1,C.gray); label(1,H-1,"Name: "..playlistName:sub(-math.max(1,W-6)),C.white,C.gray); term.setCursorPos(math.min(W,7+#playlistName),H-1); term.setCursorBlink(true) end
  if editing then term.setBackgroundColor(C.gray); term.setTextColor(C.white); term.setCursorPos(math.min(W,2+#query:sub(-math.max(1,W-3))),3); term.setCursorBlink(true) end
  term.redirect(parent); canvas.setVisible(true); canvas.setVisible(false)
end
-- Feed DFPWM in <=16 KiB chunks (131072 decoded samples). Each speaker
-- must accept the same chunk before reading the next one.
local function pump()
  while active and stream do
    if not pcm then
      local ok,chunk
      if firstChunk then ok,chunk=true,firstChunk; firstChunk=nil
      else ok,chunk=pcall(stream.read,16384) end
      if not ok then stopStream(true); active=false; status="Audio read failed"; return end
      if not chunk or #chunk==0 then advance(true); return end
      local decoded,buf=pcall(decoder,chunk)
      if not decoded then stopStream(true); active=false; status="Invalid audio data"; return end
      pcm=buf; sent={}
    end
    local all=true
    for i,sp in ipairs(speakers) do
      if not sent[i] then
        local ok,accepted=pcall(sp.playAudio,pcm,volume)
        if not ok then stopStream(true); active=false; status="Speaker unavailable"; return end
        if accepted then sent[i]=true else all=false end
      end
    end
    if not all then return end
    samples=samples+#pcm; pcm=nil; sent=nil
  end
end
local function onResponse(url,handle)
  if not pending[url] then return end
  pending[url]=nil
  if url==searchURL then
    searchURL=nil
    local ok,data=pcall(function() return textutils.unserializeJSON(handle.readAll()) end); close(handle)
    if ok and type(data)=="table" then
      results={}; for _,t in ipairs(data) do if valid(t) or (type(t)=="table" and t.type=="playlist") then results[#results+1]=t end end
      searchStatus=#results.." result(s)"; selected[2],offset[2]=1,0
    else searchStatus="Invalid search response" end
  elseif url==audioURL and active then
    -- The upstream player accepts binary DFPWM regardless of MIME type.
    -- Inspect a first chunk, retaining every audio byte for the decoder.
    local ok,chunk=pcall(handle.read,16384)
    local function fail(reason)
      close(handle); active=false; loading=false; audioURL=nil; status=reason
    end
    if not ok then fail("Audio read failed"); return end
    if type(chunk)~="string" or #chunk==0 then fail("Empty audio response"); return end
    local head=chunk:match("^%s*(.*)") or chunk
    local lower=head:sub(1,120):lower()
    if lower:match("^<!doctype%s+html") or lower:match("^<html[%s>]") then
      fail("Server returned HTML"); return
    end
    if head:sub(1,1)=="{" or head:sub(1,1)=="[" then
      local parsed,data=pcall(textutils.unserializeJSON,chunk)
      if parsed and type(data)=="table" then
        local msg=data.error or data.message or data.detail
        if type(msg)=="table" then msg=msg.message or msg.error end
        fail("Server: "..(type(msg)=="string" and msg or "JSON response")); return
      end
    end
    -- Some services return a short plain-text error, rather than audio.
    if #chunk<1024 and not chunk:find("[^%g%s]") and
       (lower:match("^error[%s:]") or lower:match("^failed[%s:]") or
        lower:match("^forbidden%s*$") or lower:match("^unauthorized%s*$") or
        lower:match("^internal server error")) then
      fail("Server: "..head:sub(1,100)); return
    end
    stream=handle; firstChunk=chunk; decoder=makeDecoder(); loading=false; status="Playing"; pump()
  else close(handle) end
end
local function main()
  if argv[1] then query=table.concat(argv," "); page=2; search() end
  draw()
  while running do
    local e,a,b,c=os.pullEventRaw()
    if e=="terminate" then running=false
    elseif e=="http_success" then onResponse(a,b)
    elseif e=="http_failure" then
      if pending[a] then close(c) end
      pending[a]=nil
      if a==searchURL then searchURL=nil; searchStatus="Search failed: "..tostring(b) end
      if a==audioURL then stopStream(true); active=false; status="Audio failed: "..tostring(b) end
    elseif e=="speaker_audio_empty" then pump()
    elseif naming then
      if e=="char" then if not (ignoreNameChar and a:lower()=="l") then playlistName=(playlistName..a):sub(1,60) end; ignoreNameChar=false
      elseif e=="paste" then playlistName=(playlistName..a:gsub("[%c]"," ")):sub(1,60)
      elseif e=="key" then
        if a==keys.enter then naming=false; saveQueue(playlistName)
        elseif a==keys.escape then naming=false
        elseif a==keys.backspace then playlistName=playlistName:sub(1,-2) end
      end
    elseif editing then
      if e=="char" then
        if not (ignoreSearchChar and a:lower()=="s") then query=(query..a):sub(1,4096) end
        ignoreSearchChar=false
      elseif e=="paste" then ignoreSearchChar=false; query=(query..a:gsub("[%c]"," ")):sub(1,4096)
      elseif e=="key" then
        if a==keys.enter then search() elseif a==keys.backspace then query=query:sub(1,-2)
        elseif a==keys.escape then editing=false end
      end
    elseif e=="mouse_click" and a==1 then
      for _,r in ipairs(hit) do if c==r.y and b>=r.x and b<r.x+r.w then r.fn(); break end end
    elseif e=="mouse_scroll" and page~=1 then move(a)
    elseif e=="key" then
      if a==keys.q then running=false
      elseif a==keys.one then changePage(1) elseif a==keys.two then changePage(2)
      elseif a==keys.three then changePage(3) elseif a==keys.four then changePage(4)
      elseif a==keys.s then startEdit(); ignoreSearchChar=true
      elseif a==keys.space then toggle()
      elseif a==keys.up and page~=1 then move(-1)
      elseif a==keys.down and page~=1 then move(1)
      elseif a==keys.enter and page~=1 then playChoice()
      elseif a==keys.a and (page==2 or page==4) then enqueue(false)
      elseif a==keys.n and (page==2 or page==4) then enqueue(true)
      elseif a==keys.f then favourite()
      elseif a==keys.d then removeChoice()
      elseif a==keys.l and page==3 then beginQueueName(); ignoreNameChar=true
      elseif a==keys.leftBracket then reorder(-1)
      elseif a==keys.rightBracket then reorder(1)
      elseif a==keys.minus then vol(-0.15) elseif a==keys.equals then vol(0.15) end
    end
    if e=="key" or e=="mouse_click" or e=="http_success" or e=="http_failure" or e=="speaker_audio_empty" then persist() end
    if running then draw() end
  end
end
local ok,err=pcall(main)
persist()
stopStream(true)
term.redirect(parent)
term.setCursorBlink(false); term.setBackgroundColor(C.black); term.setTextColor(C.white); term.clear(); term.setCursorPos(1,1)
if not ok then print("CatMusic: "..tostring(err)) end
