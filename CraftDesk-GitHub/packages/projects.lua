-- CraftDesk Projects v1.0: persistent task tracker.
local path='/craftdesk-data/projects.txt'
local tasks={}
local C=colors
local function load()
  if not fs.exists(path) then return true end
  local f=fs.open(path,'r'); if not f then return false end
  local raw=f.readAll(); f.close()
  local ok,data=pcall(textutils.unserialize,raw)
  if not ok or type(data)~='table' then return false end
  for _,v in ipairs(data) do
    if type(v)~='table' or type(v.name)~='string' or type(v.done)~='boolean' then return false end
  end
  tasks=data; return true
end
local function save()
  local ok,err=pcall(function()
    if not fs.exists('/craftdesk-data') then fs.makeDir('/craftdesk-data') end
    local tmp=path..'.tmp'; local bak=path..'.bak'
    local f,why=fs.open(tmp,'w'); if not f then error(why or 'Cannot write') end
    local wrote,msg=pcall(f.write,textutils.serialize(tasks)); f.close(); if not wrote then error(msg) end
    if fs.exists(bak) then fs.delete(bak) end
    if fs.exists(path) then fs.move(path,bak) end
    local moved,msg2=pcall(fs.move,tmp,path)
    if not moved then if fs.exists(bak) and not fs.exists(path) then fs.move(bak,path) end; error(msg2) end
  end)
  return ok,err
end
local function page()
  term.setBackgroundColor(C.black); term.setTextColor(C.cyan); term.clear(); term.setCursorPos(1,1)
  print('PROJECTS / CraftDesk v1.0'); term.setTextColor(C.white)
end
local function ask(s) write(s); return read() end
local function pause(s) if s then print(s) end; ask('Enter to continue: ') end
if not fs.exists(path) and fs.exists(path..'.bak') then
  local ok=pcall(fs.copy,path..'.bak',path); if not ok then page(); pause('Backup recovery failed.'); return end
end
if not load() then page(); pause('Cannot read saved tasks. Data untouched.'); return end
local offset=1
local message='Ready'
local function commit(undo)
  local ok,err=save()
  if not ok then undo(); message='Save failed: '..tostring(err) else message='Saved' end
end
while true do
  page()
  local w,h=term.getSize(); local limit=math.max(1,h-8)
  offset=math.max(1,math.min(offset,math.max(1,#tasks-limit+1)))
  local done=0; for _,v in ipairs(tasks) do if v.done then done=done+1 end end
  print(done..'/'..#tasks..' complete | '..message:sub(1,math.max(1,w-20)))
  if #tasks==0 then print('No tasks. Add one with A.') end
  for i=offset,math.min(#tasks,offset+limit-1) do
    local v=tasks[i]; term.setTextColor(v.done and C.lime or C.white)
    print((i..(v.done and ' [x] ' or ' [ ] ')..v.name):sub(1,math.max(1,w-1)))
  end
  term.setTextColor(C.lightGray)
  print('A Add | T Toggle | D Delete')
  print('N Next | P Previous | Q Exit')
  local action=ask('> '):lower(); message='Ready'
  if action=='q' then return
  elseif action=='n' then offset=offset+limit
  elseif action=='p' then offset=offset-limit
  elseif action=='a' then
    page(); local name=ask('New task: '):match('^%s*(.-)%s*$')
    if name~='' then tasks[#tasks+1]={name=name:sub(1,200),done=false}; commit(function() table.remove(tasks) end); offset=math.max(1,#tasks-limit+1) end
  elseif action=='t' or action=='d' then
    local n=tonumber((ask('Task number: ')))
    if n and tasks[n] then
      if action=='t' then local old=tasks[n].done; tasks[n].done=not old; commit(function() tasks[n].done=old end)
      elseif ask('Delete? y/N: '):lower()=='y' then local old=table.remove(tasks,n); commit(function() table.insert(tasks,n,old) end) end
    else message='Invalid task' end
  end
end
