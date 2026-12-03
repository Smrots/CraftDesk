-- CatDairy 1.1 | CC:Tweaked / Pantry for Blockheads
-- First run: face the Artisan Press. Cow is left of press, barrel opposite.
local CHEESE = "pantryforblockheads:cheese"
local BUCKET = "minecraft:bucket"
local MILK = "minecraft:milk_bucket"
local CONFIG = ".catdairy-press"
local direction, total = 0, 0
local waitLimit=tonumber((...)) or 120
if waitLimit<10 or waitLimit>3600 or waitLimit~=waitLimit then error('Timeout must be 10-3600 seconds',0) end
local lastProgress=os.clock()
local started = os.clock()
local pressID, barrelID

local function status(msg, tint)
    term.setBackgroundColor(colors.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColor(colors.yellow)
    print("CATDAIRY v1.1")
    term.setTextColor(colors.gray)
    print("Autonomous cheese production")
    print("")
    term.setTextColor(tint or colors.lime)
    print(msg)
    term.setTextColor(colors.white)
    print("")
    print("Cheese stored: " .. total)
    print("Runtime: " .. math.floor((os.clock()-started)/60) .. " min")
    term.setTextColor(colors.gray)
    print("")
    print("Ctrl+T to stop")
    term.setTextColor(colors.white)
end

local function blockName()
    local ok, data = turtle.inspect()
    return ok and data.name or nil
end

local function turnRight()
    if not turtle.turnRight() then error("Unable to turn", 0) end
    direction = (direction + 1) % 4
end

-- Relative to press: 0=press, 2=barrel, 3=cow.
local function face(target)
    local delta = (target - direction) % 4
    if delta == 3 then
        if not turtle.turnLeft() then error("Unable to turn", 0) end
        direction = (direction + 3) % 4
    else
        for _ = 1, delta do turnRight() end
    end
end

local function inventory()
    local ok, items = pcall(peripheral.call, "front", "list")
    if not ok or type(items) ~= "table" then
        error("Inventory unavailable: " .. tostring(items), 0)
    end
    return items
end

local function findItem(name)
    for i = 1, 16 do
        local d = turtle.getItemDetail(i)
        if d and d.name == name then return i, d.count end
    end
end

local function emptySlot()
    for i = 1, 16 do
        if turtle.getItemCount(i) == 0 then return i end
    end
    error("Turtle inventory full; clear a slot", 0)
end

local function configure()
    if fs.exists(CONFIG) then
        local f = assert(fs.open(CONFIG, "r"))
        pressID, barrelID = f.readLine(), f.readLine()
        f.close()
        local found = false
        for _ = 1, 4 do
            if blockName() == pressID then found = true; break end
            turnRight()
        end
        if not found then error("Cannot locate saved Artisan Press", 0) end
        direction = 0
        inventory()
        face(2)
        if blockName() ~= barrelID then error("Saved barrel missing", 0) end
        inventory()
        face(0)
    else
        pressID = blockName()
        if not pressID or not pressID:find("press", 1, true) then
            error("First run: turn turtle to face Artisan Press", 0)
        end
        inventory()
        face(2)
        barrelID = blockName()
        if not barrelID or not barrelID:find("barrel", 1, true) then
            face(0)
            error("Expected barrel opposite the press", 0)
        end
        inventory()
        face(0)
        local f = assert(fs.open(CONFIG, "w"))
        f.writeLine(pressID)
        f.writeLine(barrelID)
        f.close()
    end
end

local function storeCheese()
    local slot, count = findItem(CHEESE)
    if not slot then return end
    face(2)
    if blockName() ~= barrelID then error("Cheese barrel missing", 0) end
    inventory()
    turtle.select(slot)
    while turtle.getItemCount(slot) > 0 do
        status("Storing cheese...")
        local before = turtle.getItemCount(slot)
        turtle.drop(before)
        local moved = before - turtle.getItemCount(slot)
        total = total + moved
        if moved>0 then lastProgress=os.clock() end
        if moved == 0 then
            status("Barrel full or blocked. Waiting...", colors.orange)
            sleep(5)
            if blockName() ~= barrelID then error("Cheese barrel missing", 0) end
        end
    end
    face(0)
end

local function main()
    configure()
    while true do
        storeCheese()
        face(0)
        if blockName() ~= pressID then error("Artisan Press missing", 0) end
        local items = inventory()
        local hasMilk, hasOutput, hasOther = false, false, false
        for _, item in pairs(items) do
            if item.name == MILK then hasMilk = true
            elseif item.name == CHEESE or item.name == BUCKET then hasOutput = true
            else hasOther = true end
        end
        if hasOther then error("Unexpected item in Artisan Press", 0) end
        if hasOutput and not hasMilk then
            status("Collecting press output...")
            local slot = emptySlot()
            turtle.select(slot)
            if turtle.suck(1) then
                local d = turtle.getItemDetail(slot)
                if not d or (d.name ~= CHEESE and d.name ~= BUCKET) then
                    error("Unexpected extraction; inspect turtle inventory", 0)
                end
            else
                sleep(2)
            end
        elseif hasMilk or (not next(items) and not findItem(BUCKET) and not findItem(MILK)) then
            status("Waiting for cheese...", colors.cyan)
            if os.clock()-lastProgress>waitLimit then status("No output: inspect press or bucket",colors.orange) end
            sleep(2)
        elseif not next(items) then
            local slot = findItem(MILK)
            if not slot then
                face(3)
                status("Milking cow...")
                local bucketSlot = assert(findItem(BUCKET))
                turtle.select(bucketSlot)
                turtle.place()
                slot = findItem(MILK)
                if not slot then
                    status("Cow not in reach. Retrying...", colors.orange)
                    sleep(3)
                end
                face(0)
            end
            if slot then
                if blockName() ~= pressID then error("Artisan Press missing", 0) end
                status("Supplying milk...")
                turtle.select(slot)
                if not turtle.drop(1) then
                    status("Press refused milk. Retrying...", colors.orange)
                    sleep(3)
                else
                    -- Some presses hide their input during processing.
                    -- Wait for visible output before submitting more milk.
                    local submitted=os.clock()
                    while true do
                        local contents = inventory()
                        local ready, busy = false, false
                        for _, item in pairs(contents) do
                            if item.name == MILK then busy = true end
                            if item.name == CHEESE then ready = true end
                        end
                        if ready and not busy then break end
                        if os.clock()-submitted>waitLimit then
                            status("Press timeout: inspect; still waiting", colors.orange)
                        else status("Waiting for cheese...", colors.cyan) end
                        sleep(2)
                    end
                end
            end
        else
            status("Waiting for press...", colors.cyan)
            sleep(2)
        end
    end
end

local ok, err = pcall(main)
if not ok then
    status("Stopped", colors.red)
    print(tostring(err))
end
