-- Cat Clock v1.1 | CC: Tweaked Advanced Computer or Monitor
-- Run: catclock   or   catclock right
local side = ...
local screen = term.current()
local monitorName
if side then
    if peripheral.getType(side) ~= "monitor" then
        print("No monitor at " .. side)
        return
    end
    screen = peripheral.wrap(side)
    monitorName = peripheral.getName(screen)
end
if not screen.isColor() then
    print("Cat Clock needs an advanced colour display.")
    return
end

local digits = {
    ["0"] = {"###", "# #", "# #", "# #", "###"},
    ["1"] = {" # ", "## ", " # ", " # ", "###"},
    ["2"] = {"###", "  #", "###", "#  ", "###"},
    ["3"] = {"###", "  #", "###", "  #", "###"},
    ["4"] = {"# #", "# #", "###", "  #", "  #"},
    ["5"] = {"###", "#  ", "###", "  #", "###"},
    ["6"] = {"###", "#  ", "###", "# #", "###"},
    ["7"] = {"###", "  #", "  #", "  #", "  #"},
    ["8"] = {"###", "# #", "###", "# #", "###"},
    ["9"] = {"###", "# #", "###", "  #", "###"},
    [":"] = {" ", "#", " ", "#", " "},
}
local w, h = screen.getSize()
local canvas = window.create(screen, 1, 1, w, h, false)
local tick, happyUntil, blinkUntil = 0, 0, 0
local nextBlink = math.random(15, 40)
local catTop, catBottom, catLeft, catRight
local timer

-- Wrap on words, even on displays narrower than a single word.
local function wrap(s, width)
    local lines, line = {}, ""
    for word in s:gmatch("%S+") do
        if #line > 0 and #line + 1 + #word > width then
            lines[#lines + 1], line = line, ""
        end
        while #word > width do
            lines[#lines + 1] = word:sub(1, width)
            word = word:sub(width + 1)
        end
        if #word > 0 then
            line = line == "" and word or line .. " " .. word
        end
    end
    if #line > 0 then lines[#lines + 1] = line end
    return lines
end
local function choose(...)
    for _, s in ipairs({...}) do
        if #s <= w then return s end
    end
    return ""
end
local function center(y, s, fg)
    if y < 1 or y > h or #s > w then return end
    canvas.setCursorPos(math.floor((w - #s) / 2) + 1, y)
    canvas.setTextColor(fg)
    canvas.write(s)
end
local function blockRows(value)
    local result = {}
    for r = 1, 5 do
        local parts = {}
        for i = 1, #value do
            local digit = digits[value:sub(i, i)]
            if not digit then return nil end
            parts[i] = digit[r]
        end
        result[r] = table.concat(parts, " ")
    end
    return result
end
local function bigClock(y, rows, fg, bg, scale)
    for r, row in ipairs(rows) do
        local pixels = row:gsub(".", function(c) return c:rep(scale) end)
        local ink = pixels:gsub("#", colors.toBlit(fg)):gsub(" ", colors.toBlit(bg))
        canvas.setCursorPos(math.floor((w - #pixels) / 2) + 1, y + r - 1)
        canvas.blit(string.rep(" ", #pixels), ink, ink)
    end
end

local function draw()
    local nw, nh = screen.getSize()
    if nw ~= w or nh ~= h then
        w, h = nw, nh
        canvas.setVisible(false)
        canvas = window.create(screen, 1, 1, w, h, false)
    end
    canvas.setVisible(false)
    local time = os.time("ingame")
    local night = time >= 19 or time < 6
    local bg = colors.black
    local fg = night and colors.lightBlue or colors.lime
    local dim = colors.lightGray
    local catColor = night and colors.yellow or colors.orange
    canvas.setBackgroundColor(bg)
    canvas.setTextColor(fg)
    canvas.setCursorBlink(false)
    canvas.clear()

    local formatted = textutils.formatTime(time, false)
    local clock, ampm = formatted:match("^(%d+:%d+)%s*(%a+)$")
    local day = tostring(os.day("ingame"))
    local face, tail, mood, shortMood
    if tick < happyUntil then
        face, tail, mood, shortMood = "( ^.^ )", "~", "Prrrrr...", "Purr!"
    elseif night then
        face, tail, mood, shortMood = "( -.- )", "~", "Zzz... sweet dreams.", "Zzz..."
    else
        face = tick < blinkUntil and "( -.- )" or "( o.o )"
        tail = ({"~", "~", "~", "/", "~", "\\"})[math.floor(tick / 3) % 6 + 1]
        mood, shortMood = "A good day for mining.", "Happy mining!"
    end
    -- Fixed-width sprite: all frames share the same centre and silhouette.
    local z = night and tick >= happyUntil and ({" ", "z", "Z"})[math.floor(tick / 5) % 3 + 1] or " "
    local cat = {" /\\_/\\  ", face .. " " .. z, " > ^ <   ", " /   \\" .. tail .. " "}
    local spriteWidth = 9
    for i, line in ipairs(cat) do cat[i] = line .. string.rep(" ", spriteWidth - #line) end
    catTop, catBottom, catLeft, catRight = nil, nil, nil, nil

    -- Reserve the footer before fitting other content.
    local footer = choose("Click to pet | Q to exit", "Pet / Q to exit", "Q to exit", "Q")
    local last = h
    if h >= 3 and footer ~= "" then
        center(h, footer, dim)
        last = h - 1
    end
    local y = 1
    if h >= 5 then
        local title = choose("CAT CLOCK / v1.1", "CAT CLOCK", "CAT")
        if title ~= "" then center(y, title, fg); y = y + 1 end
    end

    -- Big digits are used only when the full composition fits.
    local big = clock and blockRows(clock)
    local dayLine = choose("Day " .. day, "D " .. day, day)
    local combined = choose(formatted .. " | Day " .. day)
    local timeLines = {}
    if combined ~= "" then
        timeLines[1] = combined
    else
        timeLines = wrap(formatted, w)
        if dayLine ~= "" and last - y + 1 > #timeLines then
            timeLines[#timeLines + 1] = dayLine
        end
    end
    local moodWidth = math.max(1, w - (w >= 12 and 2 or 0))
    local moodLines = wrap(mood, moodWidth)
    local moodReserve = math.max(#wrap("A good day for mining.", moodWidth),
        #wrap("Zzz... sweet dreams.", moodWidth), #wrap("Prrrrr...", moodWidth))
    local available = last - y + 1
    local large = big and #big[1] <= w and w >= spriteWidth
        and available >= 5 + 1 + 1 + 4 + moodReserve
    if large then
        local scale = w >= #big[1] * 2 and 2 or 1
        local meta = choose(ampm .. " | Day " .. day, ampm)
        local spare = available - (5 + 1 + 4 + moodReserve)
        y = y + math.floor(spare / 2)
        bigClock(y, big, fg, bg, scale)
        y = y + 5
        center(y, meta, dim); y = y + 1
    else
        for _, line in ipairs(timeLines) do
            if y > last then break end
            center(y, line, fg); y = y + 1
        end
    end

    available = last - y + 1
    if available >= 4 and w >= spriteWidth then
        -- Prefer full cat and full message; use spare rows for breathing room.
        if not large and available >= 4 + moodReserve + 2 then y = y + 1 end
        catTop, catBottom = y, y + 3
        catLeft = math.floor((w - spriteWidth) / 2) + 1
        catRight = catLeft + spriteWidth - 1
        for _, line in ipairs(cat) do center(y, line, catColor); y = y + 1 end
    elseif available >= 1 and w >= #face then
        catTop, catBottom = y, y
        catLeft = math.floor((w - #face) / 2) + 1
        catRight = catLeft + #face - 1
        center(y, face, catColor); y = y + 1
    end
    available = last - y + 1
    if available < #moodLines then moodLines = wrap(shortMood, moodWidth) end
    if #moodLines <= available then
        if available > moodReserve + 1 then y = y + 1 end
        for _, line in ipairs(moodLines) do center(y, line, fg); y = y + 1 end
    end
    canvas.setVisible(true)
end

local function pet(x, y)
    if catTop and x >= catLeft and x <= catRight and y >= catTop and y <= catBottom then
        happyUntil = tick + 12
        draw()
    end
end
local function run()
    draw()
    timer = os.startTimer(0.2)
    while true do
        local event, a, b, c = os.pullEventRaw()
        if event == "terminate" or (event == "char" and a:lower() == "q") then
            return
        elseif event == "timer" and a == timer then
            tick = tick + 1
            if tick >= nextBlink then
                blinkUntil = tick + 2
                nextBlink = tick + math.random(15, 40)
            end
            draw()
            timer = os.startTimer(0.2)
        elseif event == "mouse_click" and not side then
            pet(b, c)
        elseif event == "monitor_touch" and a == monitorName then
            pet(b, c)
        elseif (event == "term_resize" and not side)
            or (event == "monitor_resize" and a == monitorName) then
            draw()
        elseif event == "peripheral_detach" and side and a == monitorName then
            return
        end
    end
end
local ok, err = pcall(run)
if timer then pcall(os.cancelTimer, timer) end
pcall(function()
    screen.setBackgroundColor(colors.black)
    screen.setTextColor(colors.white)
    screen.setCursorBlink(false)
    screen.clear()
    screen.setCursorPos(1, 1)
end)
if not ok then printError(err) end
