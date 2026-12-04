-- CraftDesk Storage 0.3.0: experimental encrypted read-only server.
-- Usage: storage_server [run [cache seconds] | pair ID | revoke ID | selftest]
local args = {...}
local function loadSecurity()
    local p = fs.combine(fs.getDir(shell.getRunningProgram()), "storage_security.lua")
    local chunk, err = loadfile(p)
    if not chunk then error(err, 0) end
    local security = chunk()
    security.selftest()
    return security
end
local ok, S = pcall(loadSecurity)
if not ok then print("Security module failed: " .. tostring(S)) return end
if args[1] == "selftest" then print("Cryptographic known-answer tests passed.") return end
if args[1] == "pair" or args[1] == "revoke" then
    local id = tonumber(args[2]); if not S.validId(id) then print("Supply a valid peer ID") return end
    local success, err = pcall(S[args[1]], "server", id)
    if not success then print("Pairing error: " .. tostring(err)) end
    return
end
if args[1] and args[1] ~= "run" then print("Usage: storage_server [run [cache seconds] | pair ID | revoke ID | selftest]") return end
local cacheSeconds = tonumber(args[2] or "2")
if not cacheSeconds or cacheSeconds < 0 or cacheSeconds > 3600 then print("Invalid cache interval") return end
local peers = S.peers("server")
if not next(peers) then print("No paired clients. Run storage_server pair ID") return end
local recipePath = fs.combine(fs.getDir(shell.getRunningProgram()), "storage_recipes.lua")
local recipeChunk, recipeError = loadfile(recipePath)
if not recipeChunk then
    print("Cannot load storage_recipes.lua: " .. tostring(recipeError))
    return
end
local loaded, recipes = pcall(recipeChunk)
if not loaded or type(recipes) ~= "table" then
    print("Invalid storage_recipes.lua: " .. tostring(recipes))
    return
end
local function positiveInteger(n)
    return type(n) == "number" and n > 0 and n < math.huge and n % 1 == 0
end
local inputs, outputs = {}, {}
for index, r in ipairs(recipes) do
    if type(r) ~= "table" or type(r.input) ~= "string" or r.input == ""
        or type(r.output) ~= "string" or r.output == "" or r.output == r.input
        or type(r.label) ~= "string" or r.label == ""
        or not positiveInteger(r.cost) or not positiveInteger(r.yield)
        or inputs[r.input] or outputs[r.output] then
        print("Invalid or duplicate recipe #" .. index)
        return
    end
    inputs[r.input], outputs[r.output] = true, true
end
for input in pairs(inputs) do
    if outputs[input] then print("Chained recipes are not supported: " .. input) return end
end
local function calculateResources(items)
    local resources = {}
    for _, r in ipairs(recipes) do
        local essence = items[r.input] or 0
        local batches = math.floor(essence / r.cost)
        if batches > 0 then
            local stored = items[r.output] or 0
            local craftable = batches * r.yield
            resources[#resources + 1] = {
                label = r.label, output = r.output, input = r.input,
                essence = essence, cost = r.cost, yield = r.yield,
                stored = stored, craftable = craftable,
                potential = stored + craftable,
                remainder = essence - batches * r.cost,
            }
        end
    end
    return resources
end

local modem
for _, side in ipairs(rs.getSides()) do
    if peripheral.hasType(side, "modem") and peripheral.call(side, "isWireless") then
        modem = side
        break
    end
end
if not modem then print("No wireless modem found.") return end
rednet.open(modem)

local function scan()
    local result = {items = {}, scanned = 0, failed = {}, total = 0}
    for _, name in ipairs(peripheral.getNames()) do
        if peripheral.hasType(name, "inventory") then
            local ok, slots = pcall(peripheral.call, name, "list")
            if ok and type(slots) == "table" then
                result.scanned = result.scanned + 1
                for _, item in pairs(slots) do
                    result.items[item.name] = (result.items[item.name] or 0) + item.count
                    result.total = result.total + item.count
                end
            else
                result.failed[#result.failed + 1] = name
                print("Scan failed: " .. name)
            end
        end
    end
    result.resources = calculateResources(result.items)
    return result
end

local cached, cachedAt
local dropped, nextLog = 0, 0
local window, attempts = -1, 0
local function reject()
    dropped = dropped + 1
    local now = os.clock()
    if now >= nextLog then print("Rejected packets: " .. dropped); dropped = 0; nextLog = now + 5 end
end
local function inventory()
    local age = cachedAt and (os.clock() - cachedAt) or math.huge
    if not cached or age >= cacheSeconds then
        local success, result = pcall(scan)
        if success then
            cached, cachedAt = result, os.clock(); age = 0
            print("Scanned " .. result.scanned .. " inventories; " .. result.total .. " items")
        else
            cached, cachedAt = nil, nil; print("Scan error: " .. tostring(result))
        end
    end
    if cached then return {data = cached, age = age} end
    return {error = "Inventory scan failed"}
end
local function handle(sender, msg)
    if type(msg) ~= "table" or msg.app ~= S.APP then return end
    local peer = peers[sender]
    if not peer or peer.broken or type(msg.n) ~= "number" or msg.n <= peer.last then reject(); return end
    -- Bound the number of expensive authentication attempts, including spoofed IDs.
    local second = math.floor(os.clock())
    if second ~= window then window, attempts = second, 0 end
    if attempts >= 12 then reject(); return end
    attempts = attempts + 1
    local plain = S.open(peer.keys.request, msg, 32)
    if plain ~= "inventory" then reject(); return end
    -- Persist the high-water mark BEFORE responding: never reuse a response nonce.
    if not S.advance(peer, msg.n) then print("Security state write failed; peer disabled: " .. sender); return end
    local now = os.clock()
    local response
    if peer.lastRequest and now - peer.lastRequest < 0.5 then
        response = {error = "Rate limit: wait a moment and refresh"}
    else
        peer.lastRequest = now; response = inventory()
    end
    local payload = textutils.serializeJSON(response)
    if #payload > S.MAX then payload = textutils.serializeJSON({error = "Inventory exceeds secure packet size; pagination required"}) end
    local packet = S.seal(peer.keys.response, msg.n, payload)
    print("Authenticated reply to " .. sender .. ": " .. tostring(rednet.send(sender, packet)))
end
print("CraftDesk Storage 0.3.0 / SERVER")
print("Encrypted read-only; experimental")
print("Server ID: " .. os.getComputerID() .. " | Wireless: " .. modem)
print("Cache: " .. cacheSeconds .. "s | Recipes: " .. #recipes)
for id in pairs(peers) do print("Paired client: " .. id) end
print("Listening (Ctrl+T to stop)...")
while true do
    local sender, msg = rednet.receive()
    local success, err = pcall(handle, sender, msg)
    if not success then if tostring(err) == "Terminated" then error(err, 0) end; print("Request failed: " .. tostring(err)) end
end
