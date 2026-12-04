-- CraftDesk Storage 1.0.0 package launcher. Generated payloads retain the tested sources.
local bundled = {
-- @PAYLOADS@
}
local root = "/craftdesk-data/storage/1.0.0"
local function readFile(path)
    if fs.isDir(path) then error("Expected file: " .. path, 0) end
    if not fs.exists(path) then return nil end
    local f = assert(fs.open(path, "r")); local s = f.readAll(); f.close(); return s
end
local function ensure(name, editable)
    local path = fs.combine(root, name)
    local old = readFile(path)
    if old then
        if not editable and old ~= bundled[name] then error("Runtime file differs: " .. path .. ". Stop Storage and remove only that source file to reinstall it.", 0) end
        return path
    end
    fs.makeDir(root)
    local stage = path .. ".new"
    if fs.exists(stage) then fs.delete(stage) end
    local f = assert(fs.open(stage, "w")); f.write(bundled[name]); f.close()
    if readFile(stage) ~= bundled[name] then error("Runtime verification failed: " .. name, 0) end
    fs.move(stage, path)
    return path
end
local function launch(role, ...)
    ensure("storage_security.lua")
    if role == "server" then ensure("storage_recipes.lua", true) end
    local path = ensure("storage_" .. role .. ".lua")
    return shell.run(path, ...)
end
local function validId(value)
    local n = tonumber(value)
    return n and n >= 0 and n <= 2147483647 and n % 1 == 0 and n ~= os.getComputerID()
end
local function peerId(role, supplied, selectExisting)
    if supplied ~= nil then
        if validId(supplied) then return tostring(tonumber(supplied)) end
        print("Invalid computer ID."); return nil
    end
    local ids = {}
    local dir = "/.craftdesk_storage_" .. role
    if selectExisting and fs.exists(dir) and fs.isDir(dir) then
        for _, name in ipairs(fs.list(dir)) do
            local id = name:match("^peer_(%d+)%.txt$")
            if id and validId(id) then ids[#ids + 1] = tonumber(id) end
        end
        table.sort(ids)
        if #ids == 1 then return tostring(ids[1]) end
        if #ids > 1 then print("Paired IDs: " .. table.concat(ids, ", ")) end
    end
    write(role == "client" and "Server ID (blank cancels): " or "Client ID (blank cancels): ")
    local value = read()
    if value == "" then return nil end
    if not validId(value) then print("Invalid computer ID."); return nil end
    return tostring(tonumber(value))
end
local function run(command, id, ...)
    if command == "server" then
        if id then return launch("server", "run", id) end
        return launch("server")
    elseif command == "client" then
        local peer = peerId("client", id, true)
        if peer then return launch("client", peer, ...) end
    elseif command == "selftest" then
        return launch("client", "selftest")
    else
        local action, role = command:match("^(%a+)%-(%a+)$")
        if (action == "pair" or action == "revoke") and (role == "server" or role == "client") then
            local peer = peerId(role, id, action == "revoke")
            if peer then return launch(role, action, peer) end
        else
            print("Usage: storage [client [ID [timeout [refresh]]] | server [cache] | pair-client ID | pair-server ID | revoke-client ID | revoke-server ID | selftest]")
        end
    end
end
local args = {...}
if #args > 0 then return run(table.unpack(args)) end
term.setBackgroundColor(colors.black); term.setTextColor(colors.white); term.clear(); term.setCursorPos(1, 1)
term.setTextColor(colors.cyan); print("CraftDesk Storage 1.0.0"); term.setTextColor(colors.white)
print("Computer ID: " .. os.getComputerID()); print("")
print("1  Open inventory client")
print("2  Start storage server")
print("3  Pair with server (client)")
print("4  Register client (server)")
print("5  Revoke server (client)")
print("6  Revoke client (server)")
print("7  Run crypto self-test")
print("Q  Exit")
write("Select [1]: ")
local choice = read():lower()
local commands = { ["1"] = "client", ["2"] = "server", ["3"] = "pair-client", ["4"] = "pair-server", ["5"] = "revoke-client", ["6"] = "revoke-server", ["7"] = "selftest", [""] = "client" }
if choice == "q" then return end
if commands[choice] then
    local ok, err = pcall(run, commands[choice])
    if not ok then if tostring(err) == "Terminated" then error(err, 0) end; print(tostring(err)) end
else print("Unknown selection.") end
if choice ~= "1" and choice ~= "" and choice ~= "2" then print("Press Enter to return."); read() end
