--===========================================================================
-- BayzUI - Dungeon Guide
-- UI/TacticDraw.lua : drawing on the Raid Tactical Board, alone or live with the group.
--   A sheet belongs to one boss and one kind of picture (moving tactic or drawn phases).
--   Strokes belong to a step of it, raid marks to the whole sheet. Own sheets are saved.
--   Live: the leader or an assistant shows step, time and drawing to everyone in the
--   group who has this addon. No image files: lines, circles, text and the game's marks.
--===========================================================================
local _, ns = ...
local L = ns.L

local Draw = {}
ns.TacticDraw = Draw

local PREFIX = "BayzUIDGDraw"
local MAX_ITEMS, MAX_ITEM_BYTES, MAX_TEXT_BYTES, MAX_MESSAGE = 100, 190, 66, 250
local HEARTBEAT, SILENCE = 5, 25
local BURST, RATE = 8, 0.9
local GRID = 4095
local COLORS = {
    { 1.00, 0.86, 0.26 }, { 0.98, 0.30, 0.24 }, { 0.30, 0.66, 1.00 }, { 0.28, 0.88, 0.48 }, { 1.00, 1.00, 1.00 },
}
Draw.COLORS = COLORS

local floor, min, max, abs, sqrt = math.floor, math.min, math.max, math.abs, math.sqrt

local function now() return (GetTime and GetTime()) or 0 end
local function safe(fn, ...) return ns.IsTruthySafeValue(ns.UnwrapSafeValue(fn, ...)) end

-- Text codes ---------------------------------------------------------------------------

local DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
local VALUE = {}
for i = 1, 64 do VALUE[DIGITS:byte(i)] = i - 1 end

local function encode(n, length)
    local out = ""
    for _ = 1, length do
        local digit = n % 64
        out = DIGITS:sub(digit + 1, digit + 1) .. out
        n = (n - digit) / 64
    end
    return out
end

local function decode(text, from, length)
    local n = 0
    for i = from, from + length - 1 do
        local v = VALUE[text:byte(i) or 0]
        if not v then return nil end
        n = n * 64 + v
    end
    return n
end

local function encodePlace(x, y)
    local function part(v) return encode(floor(max(0, min(1, v)) * GRID + 0.5), 2) end
    return part(x) .. part(y)
end

local function decodePlace(text, from)
    local x, y = decode(text, from, 2), decode(text, from + 2, 2)
    if not (x and y) then return nil end
    return x / GRID, y / GRID
end

-- Words of a player: no control characters, no codes of the game, cut between letters.
local function cleanText(text)
    text = tostring(text or ""):gsub("[\1-\31\127|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #text > MAX_TEXT_BYTES then
        local cut = MAX_TEXT_BYTES
        while cut > 0 do
            local following = text:byte(cut + 1)
            if following < 128 or following >= 192 then break end
            cut = cut - 1
        end
        text = text:sub(1, cut)
    end
    return text
end

-- An item as text: number (4), colour (1), kind (1), step (1), then places or words.
local cache, cached = {}, 0

local function parse(item)
    local known = cache[item]
    if known ~= nil then return known or nil end
    if cached > 600 then cache, cached = {}, 0 end
    cached = cached + 1
    cache[item] = false
    if #item > MAX_ITEM_BYTES or not decode(item, 1, 4) then return nil end
    local color, kind, step = decode(item, 5, 1), item:sub(6, 6), decode(item, 7, 1)
    if not (color and COLORS[color] and step) then return nil end
    local out = { id = item:sub(1, 4), color = color, kind = kind, step = step, x = {}, y = {} }
    if kind == "t" then
        out.x[1], out.y[1] = decodePlace(item, 8)
        out.text = cleanText(item:sub(12))
        if not out.x[1] or out.text == "" then return nil end
    elseif kind == "p" or kind == "a" or kind == "c" then
        local n = (#item - 7) / 4
        if n < 2 or n ~= floor(n) or (kind ~= "p" and n ~= 2) then return nil end
        for i = 1, n do
            local x, y = decodePlace(item, 8 + (i - 1) * 4)
            if not x then return nil end
            out.x[i], out.y[i] = x, y
        end
    else
        return nil
    end
    cache[item] = out
    return out
end
Draw.Parse = parse

local function hash(text)
    local h = 7
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 16777213 end
    return h
end

-- Sheets -------------------------------------------------------------------------------

local editing, live, theirs, foreign = false, nil, nil, nil
local undo = {}
local ui
local repaint, repaintTools

local function newSheet() return { items = {}, marks = {} } end
local function isEmpty(sheet) return not sheet or (#sheet.items == 0 and next(sheet.marks) == nil) end

local function ownSheet(id, create)
    if not ns.db then return newSheet() end
    if type(ns.db.tacticDrawings) ~= "table" then ns.db.tacticDrawings = {} end
    local sheet = ns.db.tacticDrawings[id]
    if type(sheet) ~= "table" or type(sheet.items) ~= "table" or type(sheet.marks) ~= "table" then
        sheet = newSheet()
        if create then ns.db.tacticDrawings[id] = sheet end
    end
    return sheet
end

local function cleanUp(id)
    local all = ns.db and ns.db.tacticDrawings
    if type(all) == "table" and all[id] and isEmpty(all[id]) then all[id] = nil end
end

local function view()
    return ns.RaidTacticsView and ns.RaidTacticsView.CurrentView and ns.RaidTacticsView.CurrentView() or nil
end

local function sheetId(v) return v.key .. "#" .. v.stepId .. "#" .. (v.film and "f" or "p") end

-- The sheet on the board: the one being followed, else what somebody showed before, else the own one.
local function shownSheet(id, create)
    if theirs and theirs.joined then
        if not theirs.sheets[id] and create then theirs.sheets[id] = newSheet() end
        return theirs.sheets[id] or newSheet(), "theirs"
    end
    if foreign and not isEmpty(foreign.sheets[id]) then return foreign.sheets[id], "foreign" end
    return ownSheet(id, create), "own"
end

function Draw.Shown()
    local v = view()
    if not v then return nil end
    return shownSheet(sheetId(v))
end

local function sumOf(sheet)
    local total = 0
    for _, item in ipairs(sheet.items) do total = (total + hash(item)) % 16777213 end
    for n = 1, 8 do
        local place = sheet.marks[n]
        if place then total = (total + hash(n .. place)) % 16777213 end
    end
    return total
end

local function indexOf(sheet, id)
    for i, item in ipairs(sheet.items) do if item:sub(1, 4) == id then return i end end
end

-- Group --------------------------------------------------------------------------------

local tag = encode(math.random(0, 64 ^ 4 - 1), 4) -- tells this client from the others

local function channel()
    if LE_PARTY_CATEGORY_INSTANCE and safe(IsInGroup, LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if safe(IsInRaid) then return "RAID" end
    if safe(IsInGroup) then return "PARTY" end
end

function Draw.MayLead()
    if not channel() then return false end
    if safe(UnitIsGroupLeader, "player") then return true end
    return safe(IsInRaid) and safe(UnitIsGroupAssistant, "player") or false
end

-- While a boss fight runs the game keeps addon messages back.
function Draw.IsHeldBack()
    if C_ChatInfo and safe(C_ChatInfo.InChatMessagingLockdown) then return true end
    return safe(IsEncounterInProgress)
end

local function plainName(name)
    name = ns.CoerceSafeString(name)
    return name and (name:gsub("%-.*$", ""):gsub("%s", "")) or nil
end

local function displayName(sender) return (sender:gsub("%-.*$", "")) end

-- true or false: whether this member may show; nil when the game does not tell the name.
local function mayShow(sender)
    local want = plainName(sender)
    local raid = safe(IsInRaid)
    for i = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. i
        local first, second = ns.UnwrapSafeValue(UnitFullName or UnitName, unit)
        first, second = plainName(first), plainName(second)
        if first and (first == want or (second and first .. second == want)) then
            return safe(UnitIsGroupLeader, unit) or (raid and safe(UnitIsGroupAssistant, unit)) or false
        end
    end
    return nil
end

-- Sending: a few messages at once, then about one each second --------------------------

local queue, tokens, tokensAt, registered = {}, BURST, 0, false
local ticker

local function register()
    if registered or not (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) then return end
    registered = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
end

local function wake() if ticker then ticker:Show() end end

local function push(kind, talk, ...)
    if not channel() then return end
    local text = table.concat({ kind, tag, talk, ... }, "\t")
    -- only the last word counts for the state and for looking on
    if kind == "S" or kind == "V" or kind == "Q" then
        for i = #queue, 1, -1 do if queue[i].kind == kind then table.remove(queue, i) end end
    end
    queue[#queue + 1] = { kind = kind, text = text, talk = talk }
    wake()
end

local function pushList(kind, talk, id, list)
    local head = kind .. "\t" .. tag .. "\t" .. talk .. "\t" .. id
    local last = queue[#queue]
    for _, part in ipairs(list) do
        if last and last.head == head and #last.text + 1 + #part <= MAX_MESSAGE then
            last.text = last.text .. "\t" .. part
        else
            last = { kind = kind, talk = talk, head = head, text = head .. "\t" .. part }
            queue[#queue + 1] = last
        end
    end
    wake()
end

local function flush()
    local t = now()
    tokens = min(BURST, tokens + max(0, t - tokensAt) * RATE)
    tokensAt = t
    local where = channel()
    if not where then queue = {} return end
    while queue[1] and tokens >= 1 and not Draw.IsHeldBack() do
        register()
        local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, queue[1].text, where)
        tokens = tokens - 1
        if ok and (result == nil or result == true or result == 0) then
            table.remove(queue, 1)
        else
            queue[1].tries = (queue[1].tries or 0) + 1
            if queue[1].tries > 20 then table.remove(queue, 1) end
            tokens = 0
            return
        end
    end
end

local function activeTalk()
    if live then return live.talk end
    if theirs and theirs.joined then return theirs.talk end
end

local function waiting()
    for _, message in ipairs(queue) do if message.kind ~= "S" and message.kind ~= "V" then return true end end
    return false
end

local function sendState()
    local v = live and view()
    if not v then return end
    live.stateAt = now()
    local id = sheetId(v)
    push("S", live.talk, id, tostring(v.index), tostring(floor(v.time * 10 + 0.5)), v.playing and "1" or "0",
        waiting() and "-" or tostring(sumOf(ownSheet(id))))
end

local function sendSheet(id)
    local sheet = ownSheet(id)
    local ids = {}
    for _, item in ipairs(sheet.items) do ids[#ids + 1] = item:sub(1, 4) end
    local parts = max(1, math.ceil(#ids / 40))
    for part = 1, parts do
        push("K", live.talk, id, tostring(part), tostring(parts), table.concat(ids, "", (part - 1) * 40 + 1, min(#ids, part * 40)))
    end
    pushList("A", live.talk, id, sheet.items)
    local marks = {}
    for n = 1, 8 do marks[n] = n .. (sheet.marks[n] or "-") end
    pushList("M", live.talk, id, marks)
    sendState()
end

-- Changes ------------------------------------------------------------------------------

local function changed()
    if repaint then repaint() end
    if repaintTools then repaintTools() end
end

local function putItem(sheet, item)
    if not parse(item) or indexOf(sheet, item:sub(1, 4)) or #sheet.items >= MAX_ITEMS then return false end
    sheet.items[#sheet.items + 1] = item
    return true
end

local function tell(kind, id, list)
    local talk = activeTalk()
    if talk and #list > 0 then
        pushList(kind, talk, id, list)
        if live then sendState() end
    end
end

local function remember(back)
    undo[#undo + 1] = back
    if #undo > 40 then table.remove(undo, 1) end
end

local function addItems(id, items)
    local sheet, done = shownSheet(id, true), {}
    for _, item in ipairs(items) do if putItem(sheet, item) then done[#done + 1] = item end end
    tell("A", id, done)
    return done
end

local function removeItems(id, ids)
    local sheet, gone = shownSheet(id, true), {}
    for _, number in ipairs(ids) do
        local i = indexOf(sheet, number)
        if i then gone[#gone + 1] = table.remove(sheet.items, i) end
    end
    local numbers = {}
    for i, item in ipairs(gone) do numbers[i] = item:sub(1, 4) end
    tell("X", id, numbers)
    return gone
end

local function setMarks(id, changes)
    local sheet, before, list = shownSheet(id, true), {}, {}
    for n = 1, 8 do
        local place = changes[n]
        if place ~= nil then
            before[n] = sheet.marks[n] or false
            sheet.marks[n] = place or nil
            list[#list + 1] = n .. (place or "-")
        end
    end
    tell("M", id, list)
    return before
end

local counter = 0
local function newId(sheet)
    repeat
        counter = (counter + 1) % 4096
        local id = tag:sub(3, 4) .. encode(counter, 2)
        if not indexOf(sheet, id) then return id end
    until false
end

-- As few places as the stroke needs, and never more than fit in one message.
local function thin(xs, ys, most)
    local tolerance = 0.003
    while true do
        local keep = { [1] = true, [#xs] = true }
        local stack = { { 1, #xs } }
        while #stack > 0 do
            local span = table.remove(stack)
            local a, b = span[1], span[2]
            local dx, dy = xs[b] - xs[a], ys[b] - ys[a]
            local length = sqrt(dx * dx + dy * dy)
            local far, at = 0, nil
            for i = a + 1, b - 1 do
                local d = length < 0.0001 and sqrt((xs[i] - xs[a]) ^ 2 + (ys[i] - ys[a]) ^ 2)
                    or abs((xs[i] - xs[a]) * dy - (ys[i] - ys[a]) * dx) / length
                if d > far then far, at = d, i end
            end
            if at and far > tolerance then
                keep[at] = true
                stack[#stack + 1] = { a, at }
                stack[#stack + 1] = { at, b }
            end
        end
        local outX, outY = {}, {}
        for i = 1, #xs do
            if keep[i] then
                outX[#outX + 1] = xs[i]
                outY[#outY + 1] = ys[i]
            end
        end
        if #outX <= most then return outX, outY end
        tolerance = tolerance * 1.5
    end
end

-- kind p, a, c (places 0 to 1 across the board) or t with words. step: where it was begun.
function Draw.Add(kind, color, xs, ys, text, step)
    local v = view()
    if not v then return false end
    local id = sheetId(v)
    local sheet = shownSheet(id, true)
    if #sheet.items >= MAX_ITEMS then
        ns.Print(L.DRAW_FULL)
        return false
    end
    if kind == "p" then xs, ys = thin(xs, ys, floor((MAX_ITEM_BYTES - 7) / 4)) end
    local data = {}
    for i = 1, #xs do data[i] = encodePlace(xs[i], ys[i]) end
    local number = newId(sheet)
    local item = number .. encode(color, 1) .. kind .. encode(step or v.index, 1) .. table.concat(data) .. (kind == "t" and cleanText(text) or "")
    if not parse(item) then return false end
    addItems(id, { item })
    remember({ id = id, run = function() removeItems(id, { number }) end })
    changed()
    return true
end

function Draw.Remove(number)
    local v = view()
    if not v then return end
    local id = sheetId(v)
    local gone = removeItems(id, { number })
    if #gone > 0 then remember({ id = id, run = function() addItems(id, gone) end }) end
    cleanUp(id)
    changed()
end

function Draw.SetMark(n, x, y)
    local v = view()
    if not v then return end
    local id = sheetId(v)
    local place = x and encodePlace(x, y) or false
    if (shownSheet(id).marks[n] or false) == place then return end
    local before = setMarks(id, { [n] = place })
    remember({ id = id, run = function() setMarks(id, before) end })
    cleanUp(id)
    changed()
end

-- Everything of the step on the board, or with all: the whole sheet with its marks.
function Draw.Clear(all)
    local v = view()
    if not v then return end
    local id = sheetId(v)
    local numbers = {}
    for _, item in ipairs(shownSheet(id).items) do
        local p = parse(item)
        if all or (p and p.step == v.index) then numbers[#numbers + 1] = item:sub(1, 4) end
    end
    local gone, before = removeItems(id, numbers), nil
    if all then
        local none = {}
        for n = 1, 8 do if shownSheet(id).marks[n] then none[n] = false end end
        before = setMarks(id, none)
    end
    if #gone > 0 or (before and next(before)) then
        remember({ id = id, run = function()
            addItems(id, gone)
            if before then setMarks(id, before) end
        end })
    end
    cleanUp(id)
    changed()
end

function Draw.CanUndo()
    local v = view()
    return #undo > 0 and v ~= nil and undo[#undo].id == sheetId(v)
end

function Draw.Undo()
    if not Draw.CanUndo() then return end
    local last = table.remove(undo)
    last.run()
    cleanUp(last.id)
    changed()
end

local rings = {}
local function ring(x, y, color)
    rings[#rings + 1] = { x = x, y = y, color = color, at = now() }
    wake()
end

function Draw.Point(x, y, color)
    local v = view()
    if not v then return end
    ring(x, y, color)
    if activeTalk() then push("P", activeTalk(), sheetId(v), encodePlace(x, y) .. encode(color, 1)) end
end

-- Live ---------------------------------------------------------------------------------

local ended = {}
local hideToast, showToast

local function newer(a, b)
    local at, bt = tonumber(a:match("^%d+")) or 0, tonumber(b:match("^%d+")) or 0
    if at ~= bt then return at > bt end
    return a > b
end

-- Draws on what somebody else left: kept as the own drawing where that is still empty.
local function adopt()
    if not foreign then return end
    for id, sheet in pairs(foreign.sheets) do
        if not isEmpty(sheet) and isEmpty(ownSheet(id)) then ns.db.tacticDrawings[id] = sheet end
    end
    foreign = nil
end

function Draw.GoLive()
    if live or not Draw.MayLead() then return false end
    local began = (GetServerTime and ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetServerTime))) or (time and time()) or 0
    if theirs then
        began = max(began, (tonumber(theirs.talk:match("^%d+")) or 0) + 1)
        if theirs.joined then foreign = { name = theirs.name, sheets = theirs.sheets } end
        theirs = nil
    end
    adopt()
    undo = {}
    live = { talk = began .. "." .. tag, watchers = {}, stateAt = 0, sheetAt = {} }
    local v = view()
    if v then sendSheet(sheetId(v)) end
    -- who else has to have what, said each time somebody begins to share
    ns.Print(L.DRAW_NEED)
    hideToast()
    changed()
    return true
end

function Draw.StopLive()
    if not live then return end
    for i = #queue, 1, -1 do if queue[i].talk == live.talk then table.remove(queue, i) end end
    push("E", live.talk)
    ended[live.talk] = true
    live = nil
    changed()
end

local function applyView()
    if not (theirs and theirs.joined and theirs.view) then return end
    local v = theirs.view
    local current = view()
    if current and current.open and sheetId(current) == v.id and current.index == v.index and current.playing == v.playing
        and abs(current.time - v.time) < 0.8 then return end
    Draw.applying = true
    pcall(ns.RaidTacticsView.ShowView, v.key, v.stepId, v.film, v.index, v.time, v.playing)
    Draw.applying = false
end

function Draw.Follow()
    if not theirs or theirs.joined then return end
    if live then Draw.StopLive() end
    foreign, undo = nil, {}
    theirs.joined = true
    push("V", theirs.talk, "1")
    push("Q", theirs.talk)
    hideToast()
    applyView()
    changed()
end

function Draw.Unfollow()
    if not (theirs and theirs.joined) then return end
    push("V", theirs.talk, "0")
    theirs.joined = false
    undo = {}
    if editing then Draw.Finish() end
    changed()
end

function Draw.PutAway()
    foreign, undo = nil, {}
    changed()
end

local function endTheirs()
    if not theirs then return end
    local joined = theirs.joined
    if joined then
        local any = false
        for _, sheet in pairs(theirs.sheets) do any = any or not isEmpty(sheet) end
        foreign = any and { name = theirs.name, sheets = theirs.sheets } or nil
    end
    theirs = nil
    undo = {}
    if joined and editing then Draw.Finish() end
    hideToast()
    changed()
end

function Draw.Watchers()
    local names = {}
    for _, name in pairs(live and live.watchers or {}) do names[#names + 1] = name end
    table.sort(names)
    return names
end

-- live, joined, alone, talk, author or nil, with the name it is about.
function Draw.State()
    if live then return "live" end
    if theirs and theirs.joined then return "joined", theirs.name end
    if editing and channel() then return "alone" end
    if theirs then return "talk", theirs.name end
    local v = view()
    if v and foreign and not isEmpty(foreign.sheets[sheetId(v)]) then return "author", foreign.name end
end

function Draw.IsEditing() return editing end

local function readView(id, index, tenths, playing)
    local key, stepId, kind = (id or ""):match("^([%w%-]+)#([%w%-]+)#([fp])$")
    index, tenths = tonumber(index), tonumber(tenths)
    if not (key and index and tenths and ns.GetRaidTactic and ns.GetRaidTactic(key, stepId)) then return nil end
    return { id = id, key = key, stepId = stepId, film = kind == "f", index = index, time = tenths / 10, playing = playing == "1" }
end

local receive = {}

function receive.S(sender, from, talk, id, index, tenths, playing, sum)
    if talk:sub(-4) ~= from or ended[talk] or mayShow(sender) == false then return end
    if live then
        if not newer(talk, live.talk) then return end
        local mine = live.talk
        live = nil
        for i = #queue, 1, -1 do if queue[i].talk == mine then table.remove(queue, i) end end
        ns.Print(L.DRAW_TAKEN:format(displayName(sender)))
        if editing then Draw.Finish() end
    end
    if theirs and theirs.talk ~= talk then
        if not newer(talk, theirs.talk) then return end
        endTheirs()
    end
    local fresh = not theirs
    if fresh then theirs = { talk = talk, name = displayName(sender), sheets = {}, joined = false } end
    theirs.at = now()
    theirs.view = readView(id, index, tenths, playing)
    wake()
    if theirs.joined and theirs.view then
        applyView()
        local sheet = theirs.sheets[id] or newSheet()
        if tonumber(sum) and tonumber(sum) ~= sumOf(sheet) and not waiting() and now() - (theirs.askedAt or -10) > 4 then
            theirs.askedAt = now()
            push("Q", talk)
        end
    end
    if fresh then
        showToast()
        changed()
    end
end

function receive.E(_, from, talk)
    if talk:sub(-4) ~= from then return end
    ended[talk] = true
    if theirs and theirs.talk == talk then endTheirs() end
end

function receive.V(sender, from, talk, on)
    if live and live.talk == talk then
        live.watchers[from] = on == "1" and displayName(sender) or nil
        changed()
    end
end

function receive.Q(_, _, talk)
    local v = live and live.talk == talk and view()
    if v then
        live.wanted = true
        wake()
    end
end

-- The sheet a change is about, if it is part of the talk on this board.
local function sheetFor(sender, talk, id)
    if activeTalk() ~= talk or mayShow(sender) == false or not (id or ""):match("^[%w%-]+#[%w%-]+#[fp]$") then return nil end
    if live then return ownSheet(id, true) end
    if not theirs.sheets[id] then theirs.sheets[id] = newSheet() end
    return theirs.sheets[id]
end

function receive.A(sender, _, talk, id, ...)
    local sheet = sheetFor(sender, talk, id)
    if not sheet then return end
    for i = 1, select("#", ...) do putItem(sheet, (select(i, ...))) end
    changed()
end

function receive.X(sender, _, talk, id, ...)
    local sheet = sheetFor(sender, talk, id)
    if not sheet then return end
    for i = 1, select("#", ...) do
        local at = indexOf(sheet, (select(i, ...)))
        if at then table.remove(sheet.items, at) end
    end
    changed()
end

function receive.M(sender, _, talk, id, ...)
    local sheet = sheetFor(sender, talk, id)
    if not sheet then return end
    for i = 1, select("#", ...) do
        local n, place = (select(i, ...)):match("^([1-8])(.+)$")
        if n and place == "-" then sheet.marks[tonumber(n)] = nil
        elseif n and #place == 4 and decodePlace(place, 1) then sheet.marks[tonumber(n)] = place end
    end
    changed()
end

function receive.K(sender, from, talk, id, part, parts, ids)
    if live or talk:sub(-4) ~= from then return end
    local sheet = sheetFor(sender, talk, id)
    part, parts = tonumber(part), tonumber(parts)
    if not (sheet and part and parts) then return end
    if part == 1 then theirs.keep = {} end
    if not theirs.keep then return end
    for i = 1, #(ids or ""), 4 do theirs.keep[ids:sub(i, i + 3)] = true end
    if part == parts then
        for i = #sheet.items, 1, -1 do
            if not theirs.keep[sheet.items[i]:sub(1, 4)] then table.remove(sheet.items, i) end
        end
        theirs.keep = nil
        changed()
    end
end

function receive.P(sender, _, talk, id, text)
    local v = view()
    if activeTalk() ~= talk or mayShow(sender) == false or not (v and v.open and sheetId(v) == id) then return end
    local x, y = decodePlace(text or "", 1)
    local color = decode(text or "", 5, 1)
    if x and color and COLORS[color] then ring(x, y, color) end
end

function Draw.OnMessage(prefix, text, _, sender)
    if ns.CoerceSafeString(prefix) ~= PREFIX then return end
    text, sender = ns.CoerceSafeString(text), ns.CoerceSafeString(sender)
    if not text or not sender then return end
    local fields = {}
    for field in (text .. "\t"):gmatch("([^\t]*)\t") do fields[#fields + 1] = field end
    local kind, from, talk = fields[1], fields[2], fields[3]
    if from == tag or not receive[kind] or not talk or #from ~= 4 or not talk:match("^%d+%.....$") then return end
    receive[kind](sender, from, talk, unpack(fields, 4))
end

-- The board shows something else now: another boss, phase or time (RaidTacticsView).
function Draw.ViewChanged(reason)
    if Draw.applying then
        changed()
        return
    end
    -- another boss or step is opened to draw on it, so it stands still like the one before
    if reason == "view" and editing and not (theirs and theirs.joined) then
        local v = view()
        if v and v.playing then ns.RaidTacticsView.SetAnimPlaying(false) end
    end
    if reason == "view" and theirs and theirs.joined then
        Draw.Unfollow() -- looks around alone; the chip brings back
    elseif live then
        local v = view()
        local id = v and sheetId(v)
        if id and live.lastId ~= id and not isEmpty(ownSheet(id)) then sendSheet(id) else sendState() end
        live.lastId = id
    end
    changed()
end

-- Picture ------------------------------------------------------------------------------

local function pool(parent) return { parent = parent, lines = {}, texts = {}, dots = {}, icons = {}, n = {} } end

local function take(set, kind, make)
    local i = (set.n[kind] or 0) + 1
    set.n[kind] = i
    local thing = set[kind][i]
    if not thing then
        thing = make(set.parent)
        set[kind][i] = thing
    end
    thing:Show()
    return thing
end

local function finishPool(set)
    for _, kind in ipairs({ "lines", "texts", "dots", "icons" }) do
        for i = (set.n[kind] or 0) + 1, #set[kind] do set[kind][i]:Hide() end
        set.n[kind] = 0
    end
end

local function makeLine(parent) return parent:CreateLine(nil, "ARTWORK") end

local function segment(set, x0, y0, x1, y1, width, c, alpha, sub)
    if (x1 - x0) ^ 2 + (y1 - y0) ^ 2 < 0.05 then return end
    local line = take(set, "lines", makeLine)
    line:SetDrawLayer("ARTWORK", sub)
    line:SetThickness(width)
    line:SetColorTexture(c[1], c[2], c[3], alpha)
    line:SetStartPoint("TOPLEFT", set.parent, x0, -y0)
    line:SetEndPoint("TOPLEFT", set.parent, x1, -y1)
end

local DARK = { 0, 0, 0 }
-- Lines through points in pixels, with a dark edge below all of them.
local function path(set, points, c, alpha)
    for pass = 1, 2 do
        for i = 3, #points, 2 do
            segment(set, points[i - 2], points[i - 1], points[i], points[i + 1], pass == 1 and 5 or 2.6,
                pass == 1 and DARK or c, pass == 1 and 0.55 * alpha or alpha, pass)
        end
    end
end

local function arrowPoints(x0, y0, x1, y1)
    local dx, dy = x1 - x0, y1 - y0
    local length = max(0.01, sqrt(dx * dx + dy * dy))
    local head = min(11, length * 0.5)
    local ux, uy = dx / length * head, dy / length * head
    return { x0, y0, x1, y1, x1 - ux - uy * 0.6, y1 - uy + ux * 0.6, x1, y1, x1 - ux + uy * 0.6, y1 - uy - ux * 0.6 }
end

local function circlePoints(x, y, radius)
    local out = {}
    for i = 0, 28 do
        local a = i / 28 * math.pi * 2
        local n = #out
        out[n + 1], out[n + 2] = x + math.cos(a) * radius, y + math.sin(a) * radius
    end
    return out
end

local function pixels(p, w, h)
    if p.kind == "a" then
        local n = #p.x
        return arrowPoints(p.x[1] * w, p.y[1] * h, p.x[n] * w, p.y[n] * h)
    elseif p.kind == "c" then
        local n = #p.x
        return circlePoints(p.x[1] * w, p.y[1] * h, sqrt(((p.x[n] - p.x[1]) * w) ^ 2 + ((p.y[n] - p.y[1]) * h) ^ 2))
    end
    local out = {}
    for i = 1, #p.x do out[i * 2 - 1], out[i * 2] = p.x[i] * w, p.y[i] * h end
    return out
end

local function drawShape(set, p, w, h)
    local c = COLORS[p.color]
    if p.kind == "t" then
        local text = take(set, "texts", function(parent)
            local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetShadowOffset(1, -1)
            return fs
        end)
        text:ClearAllPoints()
        text:SetPoint("LEFT", set.parent, "TOPLEFT", p.x[1] * w, -p.y[1] * h)
        text:SetText(p.text)
        text:SetTextColor(c[1], c[2], c[3])
        p.wide = ns.CoerceSafeNumber(text:GetStringWidth()) or 60
    else
        path(set, pixels(p, w, h), c, 1)
    end
end

local function drawIcon(set, n, x, y, w, h, alpha)
    local icon = take(set, "icons", function(parent) return parent:CreateTexture(nil, "OVERLAY") end)
    icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. n)
    icon:SetSize(22, 22)
    icon:SetAlpha(alpha)
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", set.parent, "TOPLEFT", x * w, -y * h)
end

-- Tools --------------------------------------------------------------------------------

local tool, color = "p", 1
local known, draft, held, grabbed, wiping = {}, nil, nil, nil, false

local TOOLS = {
    { "point", "DRAW_POINT", { { 0.5, 0.2, 0.5, 0.36 }, { 0.5, 0.64, 0.5, 0.8 }, { 0.2, 0.5, 0.36, 0.5 }, { 0.64, 0.5, 0.8, 0.5 },
        { 0.44, 0.44, 0.56, 0.44 }, { 0.56, 0.44, 0.56, 0.56 }, { 0.56, 0.56, 0.44, 0.56 }, { 0.44, 0.56, 0.44, 0.44 } } },
    { "p", "DRAW_PEN", { { 0.22, 0.78, 0.30, 0.56 }, { 0.30, 0.56, 0.68, 0.18 }, { 0.68, 0.18, 0.82, 0.32 }, { 0.82, 0.32, 0.44, 0.70 }, { 0.44, 0.70, 0.22, 0.78 } } },
    { "a", "DRAW_ARROW", { { 0.2, 0.8, 0.8, 0.2 }, { 0.8, 0.2, 0.5, 0.24 }, { 0.8, 0.2, 0.76, 0.5 } } },
    { "c", "DRAW_CIRCLE", { { 0.36, 0.2, 0.64, 0.2 }, { 0.64, 0.2, 0.8, 0.36 }, { 0.8, 0.36, 0.8, 0.64 }, { 0.8, 0.64, 0.64, 0.8 },
        { 0.64, 0.8, 0.36, 0.8 }, { 0.36, 0.8, 0.2, 0.64 }, { 0.2, 0.64, 0.2, 0.36 }, { 0.2, 0.36, 0.36, 0.2 } } },
    { "t", "DRAW_TEXT", { { 0.24, 0.22, 0.76, 0.22 }, { 0.5, 0.22, 0.5, 0.8 } } },
    { "eraser", "DRAW_ERASER", { { 0.2, 0.6, 0.56, 0.2 }, { 0.56, 0.2, 0.8, 0.42 }, { 0.8, 0.42, 0.44, 0.8 }, { 0.44, 0.8, 0.2, 0.6 }, { 0.36, 0.42, 0.62, 0.62 } } },
}
local UNDO = { { 0.2, 0.42, 0.42, 0.2 }, { 0.2, 0.42, 0.42, 0.62 }, { 0.2, 0.42, 0.62, 0.42 }, { 0.62, 0.42, 0.8, 0.58 }, { 0.8, 0.58, 0.66, 0.8 } }
local TRASH = { { 0.2, 0.28, 0.8, 0.28 }, { 0.4, 0.28, 0.4, 0.18 }, { 0.4, 0.18, 0.6, 0.18 }, { 0.6, 0.18, 0.6, 0.28 },
    { 0.28, 0.28, 0.34, 0.82 }, { 0.34, 0.82, 0.66, 0.82 }, { 0.66, 0.82, 0.72, 0.28 } }
local CHAT = { { 0.18, 0.24, 0.82, 0.24 }, { 0.82, 0.24, 0.82, 0.64 }, { 0.82, 0.64, 0.46, 0.64 }, { 0.46, 0.64, 0.3, 0.82 },
    { 0.3, 0.82, 0.3, 0.64 }, { 0.3, 0.64, 0.18, 0.64 }, { 0.18, 0.64, 0.18, 0.24 } }

local function showTip(owner, title, text, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 0.92, 0.55, 1, true)
    if text and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
end

local function smallButton(parent, wide, high, art, tip, anchor)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(wide, high)
    b.back = b:CreateTexture(nil, "BACKGROUND")
    b.back:SetAllPoints()
    b.back:SetColorTexture(1, 1, 1, 0)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    for _, s in ipairs(art or {}) do
        local line = b:CreateLine(nil, "ARTWORK")
        line:SetThickness(1.6)
        line:SetColorTexture(0.93, 0.95, 0.97, 1)
        line:SetStartPoint("TOPLEFT", b, s[1] * wide, -s[2] * high)
        line:SetEndPoint("TOPLEFT", b, s[3] * wide, -s[4] * high)
    end
    function b:Paint()
        b.back:SetColorTexture(1, 0.80, 0.30, b.chosen and 0.42 or (b.over and 0.2 or 0))
    end
    b:SetScript("OnEnter", function(self)
        self.over = true
        self:Paint()
        local title, text = tip()
        showTip(self, title, text, anchor)
    end)
    b:SetScript("OnLeave", function(self)
        self.over = false
        self:Paint()
        GameTooltip:Hide()
    end)
    return b
end

local function panel(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:EnableMouse(true)
    f.back = f:CreateTexture(nil, "BACKGROUND")
    f.back:SetAllPoints()
    f.back:SetColorTexture(0.05, 0.07, 0.09, 0.94)
    return f
end

-- The mouse on the board, 0 to 1 across it.
local function cursor()
    local pad = ui.pad
    local x, y = GetCursorPosition()
    local scale = pad:GetEffectiveScale()
    return (x / scale - pad:GetLeft()) / pad:GetWidth(), (pad:GetTop() - y / scale) / pad:GetHeight()
end

local function inside(x, y) return x >= 0 and x <= 1 and y >= 0 and y <= 1 end

local function markAt(x, y)
    local sheet = Draw.Shown()
    for n = 8, 1, -1 do
        local place = sheet and sheet.marks[n]
        if place then
            local mx, my = decodePlace(place, 1)
            if abs(mx - x) * ui.pad:GetWidth() < 12 and abs(my - y) * ui.pad:GetHeight() < 12 then return n end
        end
    end
end

local function itemAt(x, y)
    local sheet = Draw.Shown()
    local v = view()
    local w, h = ui.pad:GetWidth(), ui.pad:GetHeight()
    local px, py = x * w, y * h
    for i = sheet and #sheet.items or 0, 1, -1 do
        local p = parse(sheet.items[i])
        if p and p.step == v.index then
            if p.kind == "t" then
                local left, top = p.x[1] * w, p.y[1] * h
                if px > left - 4 and px < left + (p.wide or 60) + 4 and abs(py - top) < 10 then return p.id end
            else
                local points = pixels(p, w, h)
                for j = 3, #points, 2 do
                    local ax, ay, bx, by = points[j - 2], points[j - 1], points[j], points[j + 1]
                    local dx, dy = bx - ax, by - ay
                    local along = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / max(0.001, dx * dx + dy * dy)))
                    if (ax + dx * along - px) ^ 2 + (ay + dy * along - py) ^ 2 < 49 then return p.id end
                end
            end
        end
    end
end

local function wipe(x, y)
    local n = markAt(x, y)
    if n then Draw.SetMark(n) return end
    local id = itemAt(x, y)
    if id then Draw.Remove(id) end
end

local function endWriting(keep)
    local box = ui and ui.box
    if not (box and box:IsShown()) then return end
    local text, at = box:GetText(), box.at
    box:Hide()
    if keep and cleanText(text) ~= "" and at then Draw.Add("t", color, { at.x }, { at.y }, text, at.step) end
end

local function beginWriting(x, y)
    local box = ui.box
    box.at = { x = x, y = y, step = view().index }
    box:ClearAllPoints()
    box:SetPoint("LEFT", ui.pad, "TOPLEFT", min(x * ui.pad:GetWidth(), ui.pad:GetWidth() - 130), -y * ui.pad:GetHeight())
    box:SetText("")
    box:SetTextColor(unpack(COLORS[color]))
    box:Show()
    box:SetFocus()
end

function Draw.MouseDown(x, y, button)
    if not editing or button ~= "LeftButton" then return end
    if ui.box:IsShown() then
        endWriting(true)
        return
    end
    if held then return end
    if tool == "eraser" then
        wiping, known.eraser = true, true
        wipe(x, y)
        return
    end
    local n = markAt(x, y)
    if n then
        grabbed = { n = n, x = x, y = y }
    elseif tool == "point" then
        known.point = true
        Draw.Point(x, y, color)
    elseif tool == "t" then
        ui.writeAt = { x, y }
        return
    else
        if not (theirs and theirs.joined) and view().playing then ns.RaidTacticsView.SetAnimPlaying(false) end
        draft = { kind = tool, color = color, x = { x }, y = { y }, step = view().index }
    end
    wake()
    changed()
end

function Draw.MouseMove(x, y)
    if wiping then
        wipe(x, y)
    elseif grabbed then
        grabbed.x, grabbed.y, grabbed.moved = x, y, true
        repaint()
    elseif draft then
        x, y = max(0, min(1, x)), max(0, min(1, y))
        local n = #draft.x
        if abs(x - draft.x[n]) + abs(y - draft.y[n]) < 0.004 then return end
        if draft.kind == "p" then n = n + 1 else n = 2 end
        draft.x[n], draft.y[n] = x, y
        repaint()
    end
end

function Draw.MouseUp(x, y, button)
    if not editing then return end
    if button == "RightButton" then
        if held then held = nil else wipe(x, y) end
        changed()
        return
    end
    if button ~= "LeftButton" then return end
    wiping = false
    if held then
        if inside(x, y) then Draw.SetMark(held, x, y) end
        held = nil
    elseif grabbed then
        local was = grabbed
        grabbed = nil
        if not inside(x, y) then Draw.SetMark(was.n) elseif was.moved then Draw.SetMark(was.n, x, y) end
    elseif draft then
        local done = draft
        draft = nil
        local n = #done.x
        local long = n > 1 and (done.kind == "p" or abs(done.x[n] - done.x[1]) + abs(done.y[n] - done.y[1]) > 0.02)
        if long then
            known[done.kind] = true
            Draw.Add(done.kind, done.color, done.x, done.y, nil, done.step)
        end
    elseif ui.writeAt then
        beginWriting(ui.writeAt[1], ui.writeAt[2])
        known.t = true
    end
    ui.writeAt = nil
    changed()
end

function Draw.Pick(newTool, newColor)
    endWriting(true)
    held = nil
    tool, color = newTool or tool, newColor or color
    changed()
end

function repaint()
    if not ui then return end
    local v = view()
    local sheet = Draw.Shown()
    local w, h = ui.pad:GetWidth(), ui.pad:GetHeight()
    if v and sheet then
        for _, item in ipairs(sheet.items) do
            local p = parse(item)
            if p and p.step == v.index then drawShape(ui.fixed, p, w, h) end
        end
        for n = 1, 8 do
            local place = sheet.marks[n]
            if place and not (grabbed and grabbed.n == n) then
                local x, y = decodePlace(place, 1)
                drawIcon(ui.fixed, n, x, y, w, h, 1)
            end
        end
    end
    if draft and #draft.x > 1 then drawShape(ui.fixed, draft, w, h) end
    if grabbed then drawIcon(ui.fixed, grabbed.n, grabbed.x, grabbed.y, w, h, 0.75) end
    finishPool(ui.fixed)
end

local function drawRings()
    if not ui then return false end
    local t = now()
    local w, h = ui.pad:GetWidth(), ui.pad:GetHeight()
    for i = #rings, 1, -1 do
        local r = rings[i]
        local part = (t - r.at) / 2.4
        if part >= 1 then
            table.remove(rings, i)
        else
            local beat = (part * 3) % 1
            path(ui.moving, circlePoints(r.x * w, r.y * h, 8 + 18 * beat), COLORS[r.color], 1 - beat * 0.7)
        end
    end
    finishPool(ui.moving)
    return #rings > 0
end

local function needText()
    return "|cffffd24a" .. L.DRAW_NEED .. "|r"
end

local function chipTip()
    local state, name = Draw.State()
    if state == "live" then
        local names = Draw.Watchers()
        local who = Draw.IsHeldBack() and L.DRAW_HELD or #names == 0 and L.DRAW_NOBODY or L.DRAW_WATCHING:format(#names, table.concat(names, ", "))
        return L.DRAW_LIVE, who .. "\n\n" .. needText() .. "\n\n" .. L.DRAW_CLICK_ALONE
    elseif state == "alone" then
        return L.DRAW_ALONE, Draw.MayLead() and (L.DRAW_CLICK_LIVE .. "\n\n" .. needText()) or L.DRAW_NO_RANK
    elseif state == "joined" then
        return name, L.DRAW_FOLLOWING:format(name)
    elseif state == "talk" then
        return L.DRAW_TALK:format(name), L.DRAW_CLICK_WATCH
    elseif state == "author" then
        return name, L.DRAW_AUTHOR:format(name)
    end
end

-- Somebody else explains a boss: join in, stay alone or take over is the player's choice.
local function askHow(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then Draw.Follow() return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.DRAW_TALK:format(theirs and theirs.name or ""))
        root:CreateButton(Draw.MayLead() and L.DRAW_JOIN_DRAW or L.DRAW_WATCH, function()
            Draw.Follow()
            if Draw.MayLead() then Draw.Begin() end
        end)
        if not editing then root:CreateButton(L.DRAW_ONLY_ME, function() Draw.Begin(true) end) end
        if Draw.MayLead() then
            root:CreateButton(L.DRAW_TAKE_OVER, function()
                if editing then Draw.GoLive() else Draw.Begin() end
            end)
        end
    end)
end

local function clickChip(self)
    local state = Draw.State()
    if state == "live" then Draw.StopLive()
    elseif state == "alone" then
        if theirs then askHow(self) elseif not Draw.GoLive() then ns.Print(L.DRAW_NO_RANK) end
    elseif state == "joined" then Draw.Unfollow()
    elseif state == "talk" then Draw.Follow()
    elseif state == "author" then Draw.PutAway() end
    GameTooltip:Hide()
end

local function clickDraw(self)
    if editing then Draw.Finish()
    elseif theirs and not theirs.joined then askHow(self)
    else Draw.Begin() end
end

-- Opens the tools. A leader in a group goes live with it, unless alone is given or the
-- drawing goes on the board of somebody who is being followed.
function Draw.Begin(alone)
    local v = view()
    if editing or not (v and v.open) then return end
    if theirs and theirs.joined and not Draw.MayLead() then
        ns.Print(L.DRAW_NO_RANK)
        return
    end
    editing = true
    held, draft, grabbed, wiping = nil, nil, nil, false
    if not (theirs and theirs.joined) then
        if v.playing then ns.RaidTacticsView.SetAnimPlaying(false) end
        if alone or not Draw.GoLive() then adopt() end
    end
    changed()
end

function Draw.Finish()
    if not editing then return end
    endWriting(true)
    editing = false
    held, draft, grabbed, wiping = nil, nil, nil, false
    Draw.StopLive()
    changed()
end

function repaintTools()
    if not ui then return end
    local state, name = Draw.State()
    ui.pad:EnableMouse(editing)
    ui.bar:SetShown(editing)
    ui.strip:SetShown(editing)
    ui.draw:SetText(editing and L.DRAW_DONE or L.DRAW_BTN)
    if ns.Skin and ns.Skin.Select then ns.Skin.Select(ui.draw, editing) end
    ui.chip:SetShown(state ~= nil)
    if state then
        local text = state == "live" and (L.DRAW_LIVE .. " · " .. #Draw.Watchers()) or state == "alone" and L.DRAW_ALONE or name
        local lit = (state == "live" and not Draw.IsHeldBack()) or state == "joined"
        ui.chip:SetText((lit and "|cff5cdb6b●|r " or state == "talk" and "|cffffd24a●|r " or "|cff8fa4b4●|r ") .. text)
    end
    local notice = state == "live" and needText() or nil
    local hint = held and L.DRAW_MARK_PLACE or nil
    for _, entry in ipairs(TOOLS) do
        if not hint and editing and entry[1] == tool and not known[tool] then hint = L[entry[2] .. "_TIP"] end
    end
    local words = notice and hint and (notice .. "\n" .. hint) or notice or hint or ""
    ui.notice:SetText(words)
    ui.board.legend:SetShown(words == "") -- both do not fit there
    if not editing then return end
    for _, b in ipairs(ui.tools) do
        b.chosen = b.tool == tool and not held
        b:Paint()
    end
    for i, b in ipairs(ui.colors) do
        b.chosen = i == color
        b:Paint()
    end
    ui.undo:SetAlpha(Draw.CanUndo() and 1 or 0.35)
    local sheet = Draw.Shown()
    for n, b in ipairs(ui.marks) do
        b.chosen = held == n
        b.icon:SetAlpha(sheet and sheet.marks[n] and held ~= n and 0.35 or 1)
        b:Paint()
    end
end

local function buildTools(f)
    local bar = panel(f.canvas)
    bar:SetFrameLevel(ui.pad:GetFrameLevel() + 4)
    bar:SetPoint("TOPLEFT", 3, -3)
    ui.bar, ui.tools, ui.colors, ui.marks = bar, {}, {}, {}
    local x = 3
    local function place(b, wide)
        b:SetPoint("LEFT", x, 0)
        x = x + wide
    end
    for _, entry in ipairs(TOOLS) do
        local b = smallButton(bar, 21, 21, entry[3], function() return L[entry[2]], L[entry[2] .. "_TIP"] end)
        b.tool = entry[1]
        b:SetScript("OnClick", function() Draw.Pick(entry[1]) end)
        ui.tools[#ui.tools + 1] = b
        place(b, 21)
    end
    x = x + 6
    for i, c in ipairs(COLORS) do
        local b = smallButton(bar, 16, 21, nil, function() return L.DRAW_COLOR end)
        b.dot = b:CreateTexture(nil, "ARTWORK")
        b.dot:SetSize(10, 10)
        b.dot:SetPoint("CENTER")
        b.dot:SetColorTexture(c[1], c[2], c[3], 1)
        b:SetScript("OnClick", function() Draw.Pick(tool == "eraser" and "p" or nil, i) end)
        ui.colors[i] = b
        place(b, 16)
    end
    x = x + 6
    ui.undo = smallButton(bar, 21, 21, UNDO, function() return L.DRAW_UNDO end)
    ui.undo:SetScript("OnClick", function() Draw.Undo() end)
    place(ui.undo, 21)
    ui.clear = smallButton(bar, 21, 21, TRASH, function() return L.DRAW_CLEAR, L.DRAW_CLEAR_TIP end)
    ui.clear:SetScript("OnClick", function(self)
        endWriting(false)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then Draw.Clear() return end
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateButton(L.DRAW_CLEAR_STEP, function() Draw.Clear() end)
            root:CreateButton(L.DRAW_CLEAR_ALL, function() Draw.Clear(true) end)
        end)
    end)
    place(ui.clear, 21)
    x = x + 6
    ui.chat = smallButton(bar, 21, 21, CHAT, function() return L.DRAW_CHAT, L.TACTIC_SHARE_TIP end)
    ui.chat:SetScript("OnClick", function() f.shareBtn:GetScript("OnClick")(f.shareBtn) end)
    place(ui.chat, 21)
    bar:SetSize(x + 3, 25)

    local strip = panel(f.canvas)
    strip:SetFrameLevel(ui.pad:GetFrameLevel() + 4)
    strip:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
    strip:SetSize(25, 8 * 21 + 6)
    ui.strip = strip
    for n = 1, 8 do
        local b = smallButton(strip, 21, 21, nil, function() return _G["RAID_TARGET_" .. n] or tostring(n), L.DRAW_MARK_TIP end, "ANCHOR_LEFT")
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(16, 16)
        b.icon:SetPoint("CENTER")
        b.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. n)
        b:SetPoint("TOP", 0, -3 - (n - 1) * 21)
        -- pressed: the mark hangs at the mouse. Let go over the board it stands there, let go here the next click sets it.
        b:SetScript("OnMouseDown", function(_, button)
            endWriting(true)
            held = button == "LeftButton" and held ~= n and n or nil
            repaintTools()
        end)
        b:SetScript("OnMouseUp", function(_, button)
            if button == "RightButton" then
                held = nil
                Draw.SetMark(n)
            elseif held and not strip:IsMouseOver() and not bar:IsMouseOver() then
                local px, py = cursor()
                if inside(px, py) then Draw.SetMark(held, px, py) end
                held = nil
            end
            changed()
        end)
        ui.marks[n] = b
    end
end

-- Called once, when the board is made (RaidTacticsView).
function Draw.Attach(f, makeButton)
    ui = { board = f }
    local pad = CreateFrame("Frame", nil, f.canvas)
    pad:SetAllPoints(f.canvas)
    pad:SetFrameLevel((f.canvas:GetFrameLevel() or 1) + 12)
    if pad.SetClipsChildren then pad:SetClipsChildren(true) end
    pad:EnableMouse(false)
    ui.pad = pad
    local over = CreateFrame("Frame", nil, pad)
    over:SetAllPoints(pad)
    ui.fixed, ui.moving = pool(pad), pool(over)
    pad:SetScript("OnMouseDown", function(_, button)
        local x, y = cursor()
        Draw.MouseDown(x, y, button)
    end)
    pad:SetScript("OnMouseUp", function(_, button)
        local x, y = cursor()
        Draw.MouseUp(x, y, button)
    end)

    local box = CreateFrame("EditBox", nil, pad)
    box:SetSize(126, 20)
    box:SetFrameLevel(pad:GetFrameLevel() + 6)
    box:SetFontObject("GameFontNormal")
    box:SetAutoFocus(false)
    box:SetMaxBytes(MAX_TEXT_BYTES + 1)
    box.back = box:CreateTexture(nil, "BACKGROUND")
    box.back:SetAllPoints()
    box.back:SetColorTexture(0, 0, 0, 0.7)
    box:SetScript("OnEnterPressed", function() endWriting(true) end)
    box:SetScript("OnEscapePressed", function() endWriting(false) end)
    box:Hide()
    ui.box = box

    ui.draw = makeButton(f, L.DRAW_BTN, 84, nil, clickDraw)
    ui.draw:SetHeight(22)
    ui.draw:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 12)
    ui.draw:SetScript("OnEnter", function(self)
        if editing then showTip(self, L.DRAW_DONE, L.DRAW_DONE_TIP)
        else showTip(self, L.DRAW_BTN, Draw.MayLead() and (L.DRAW_GROUP_TIP .. "\n\n" .. needText()) or L.DRAW_SOLO_TIP) end
    end)
    ui.draw:SetScript("OnLeave", GameTooltip_Hide)
    ui.chip = makeButton(f, "", 178, nil, clickChip)
    ui.chip:SetHeight(22)
    ui.chip:SetPoint("RIGHT", ui.draw, "LEFT", -8, 0)
    ui.chip:SetScript("OnEnter", function(self)
        local title, text = chipTip()
        if title then showTip(self, title, text) end
    end)
    ui.chip:SetScript("OnLeave", GameTooltip_Hide)
    ui.notice = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    ui.notice:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 38)
    ui.notice:SetWidth(296)
    ui.notice:SetJustifyH("LEFT")

    buildTools(f)
    Draw.ui = ui
    f:HookScript("OnHide", function(self)
        if self:IsShown() then return end -- only the whole interface went away
        if editing then Draw.Finish() end
        Draw.StopLive()
        Draw.Unfollow()
    end)
    f:HookScript("OnShow", changed)
    changed()
end

-- The small window: somebody explains a boss -------------------------------------------

local toast

function hideToast()
    if toast then toast:Hide() end
end

local function buildToast()
    local f = CreateFrame("Frame", "BayzUI_DungeonGuideDrawToast", UIParent)
    f:Hide()
    f:SetFrameStrata("DIALOG")
    f:SetSize(340, 58)
    f:SetPoint("TOP", 0, -150)
    f:EnableMouse(true)
    local W = ns.DungeonRouteWindow
    f.back = f:CreateTexture(nil, "BACKGROUND")
    f.back:SetAllPoints()
    f.back:SetColorTexture(0.05, 0.07, 0.09, 0.95)
    f.edge = f:CreateTexture(nil, "BORDER")
    f.edge:SetPoint("TOPLEFT")
    f.edge:SetPoint("BOTTOMLEFT")
    f.edge:SetWidth(3)
    f.edge:SetColorTexture(1, 0.80, 0.30, 1)
    f.close = W.createStyledButton(f, "X", 20, nil, hideToast)
    f.close:SetPoint("TOPRIGHT", -5, -5)
    f.join = W.createStyledButton(f, L.DRAW_WATCH, 70, nil, function() Draw.Follow() end)
    f.join:SetPoint("RIGHT", -32, 0)
    f.who = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    f.boss = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    for i, fs in ipairs({ f.who, f.boss }) do
        fs:SetPoint("TOPLEFT", 14, i == 1 and -12 or -30)
        fs:SetWidth(214)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
    end
    f:SetScript("OnUpdate", function(self, elapsed)
        self.age = self.age + elapsed
        if self:IsMouseOver() then self.age = min(self.age, 24) end
        self:SetAlpha(max(0, min(1, self.age / 0.25, (26 - self.age) / 1.2)))
        if self.age >= 26 then self:Hide() end
    end)
    toast = f
end

-- Once for every talk; in a fight it waits until the fight is over.
function showToast()
    if not theirs or theirs.joined or theirs.told or not theirs.view or (ns.db and ns.db.tacticTalks == false) then return end
    if safe(InCombatLockdown) or Draw.IsHeldBack() then return end
    theirs.told = true
    if not toast then buildToast() end
    local d = ns.DungeonByKey and ns.DungeonByKey[theirs.view.key]
    local title = theirs.view.stepId
    for _, step in ipairs(d and d.steps or {}) do
        if step.id == theirs.view.stepId then title = ns.GetLocalizedText(step.name) end
    end
    toast.join:SetText(L.DRAW_WATCH)
    toast.who:SetText(L.DRAW_TALK:format(theirs.name))
    toast.boss:SetText(title)
    toast.age = 0
    toast:SetAlpha(0)
    toast:Show()
end

-- Time and events ----------------------------------------------------------------------

function Draw.Tick()
    if #queue > 0 then flush() end
    local t = now()
    if live then
        local v = view()
        if live.wanted and v and t - (live.sheetAt[sheetId(v)] or -10) > 3 then
            live.wanted = nil
            live.sheetAt[sheetId(v)] = t
            sendSheet(sheetId(v))
        elseif t - live.stateAt > HEARTBEAT then
            sendState()
        end
    end
    if theirs then
        if Draw.IsHeldBack() then theirs.at = t end
        if t - theirs.at > SILENCE then endTheirs() end
    end
end

ticker = CreateFrame("Frame")
ticker:Hide()
ticker.wait = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
    if ui and (draft or grabbed or wiping) then
        local x, y = cursor()
        Draw.MouseMove(x, y)
    end
    local ringing = drawRings()
    self.wait = self.wait + elapsed
    if self.wait >= 0.2 then
        self.wait = 0
        Draw.Tick()
        if not (ringing or live or theirs or draft or grabbed or wiping or #queue > 0) then self:Hide() end
    end
end)

ns.UIKit:BindEvents(ticker, {
    PLAYER_LOGIN = register,
    CHAT_MSG_ADDON = function(_, ...) Draw.OnMessage(...) end,
    PLAYER_REGEN_ENABLED = function()
        if theirs then showToast() end
        if live or theirs then changed() end
    end,
    GROUP_ROSTER_UPDATE = function()
        if theirs and not channel() then endTheirs() end
        if live and not Draw.MayLead() then
            if editing then Draw.Finish() else Draw.StopLive() end
        end
        if ui then repaintTools() end
    end,
})
