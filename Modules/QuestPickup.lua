local _, ns = ...

-- Quests worth taking before a dungeon, in walking order: what to do next for each of them, where, and the arrow there.
local Pickup = {}
ns.QuestPickup = Pickup

local L, text = ns.L, ns.GetLocalizedText
local FAR = 1000000        -- another continent
local UNKNOWN_LEG = 50000  -- a spot the game cannot place in the world
local RESORT_AFTER = 10
local guide                -- { d = dungeon, key = stop, map, x, y }
local cache = {}

local function number(fn, ...) return ns.CoerceSafeNumber(ns.UnwrapSafeValue(fn, ...)) end

local function player()
    local faction = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitFactionGroup, "player"))
    local _, _, class = ns.UnwrapSafeValue(UnitClass, "player")
    local _, _, race = ns.UnwrapSafeValue(UnitRace, "player")
    return {
        side = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil,
        class = ns.CoerceSafeNumber(class), race = ns.CoerceSafeNumber(race),
        level = number(UnitLevel, "player") or 0,
    }
end

local function hasBit(mask, index) return math.floor(mask / 2 ^ (index - 1)) % 2 == 1 end

local function allowed(id, me)
    local info = ns.QuestPickups[id]
    if not info then return true end
    if info.f and me.side and info.f ~= me.side then return false end
    if info.c and me.class and not hasBit(info.c, me.class) then return false end
    if info.r and me.race and me.race <= 8 and not hasBit(info.r, me.race) then return false end
    return true
end

local function questReady(id)
    return ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.IsComplete, id))
        or ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.ReadyForTurnIn, id))
end

local function holds(list, key)
    for part in list:gmatch("[^,]+") do if part == key then return true end end
    return false
end

-- outdoor spots of a quest for this side, or why there is none: "inside" (this dungeon), "elsewhere" (another one)
local function spotsOf(d, id, field, me)
    local info, spots, state = ns.QuestPickups[id], {}, "unknown"
    for _, index in ipairs(info and info[field] or {}) do
        local place = ns.QuestPlaces[index]
        if place and (not place.f or not me.side or place.f == me.side) then
            if place.m then spots[#spots + 1] = place
            elseif place.inside then
                if holds(place.inside, d.key) then state = "inside" elseif state ~= "inside" then state = "elsewhere" end
            end
            spots.any = spots.any or place
        end
    end
    return spots, #spots > 0 and "spot" or state
end

local function pendingPrereq(q, me)
    local done, total, first = 0, 0, nil
    for _, p in ipairs(q.prereqs or {}) do
        local mine = not p.faction or not me.side or p.faction:sub(1, 1) == me.side
        local pick, state = nil, nil
        if mine then
            for _, id in ipairs(p.ids or { p.id }) do
                if allowed(id, me) then
                    local s = ns.QuestStatus(id)
                    if s == "done" then pick, state = id, s; break end
                    if not pick or (s == "active" and state ~= "active") then pick, state = id, s end
                end
            end
        end
        if pick then
            total = total + 1
            if state == "done" then done = done + 1
            elseif not first then first = { id = pick, name = p.name, status = state } end
        end
    end
    return first, done, total
end

-- the next thing to do for one dungeon quest; nil when it is done, taken, or not for this character
function Pickup.Next(d, q, me)
    if q.faction and me.side and q.faction:sub(1, 1) ~= me.side then return end
    if not allowed(q.id, me) or ns.QuestStatus(q.id) ~= "missing" then return end
    local info = ns.QuestPickups[q.id] or {}
    local out = { quest = q, target = q, field = "s", unsure = info.u }
    local first, done, total = pendingPrereq(q, me)
    out.done, out.total = done, total
    if first then
        out.target = first
        if first.status == "active" then
            if not questReady(first.id) then out.group = "active"; return out end
            out.field = "e"
        end
    end
    if info.x or info.k then out.group, out.limit = "unknown", true; return out end
    if q.minLevel and me.level > 0 and me.level < q.minLevel then out.group = "level"; return out end
    out.spots, out.group = spotsOf(d, out.target.id, out.field, me)
    return out
end

local function worldOf(place)
    if place.world == nil then
        local cont, pos = ns.WorldFromMap(place.m, place.x / 100, place.y / 100)
        local x, y
        if pos then x, y = ns.UnwrapSafeValue(pos.GetXY, pos) end
        x, y = ns.CoerceSafeNumber(x), ns.CoerceSafeNumber(y)
        if not (cont and x and y) then return nil end
        place.world = { cont, x, y }
    end
    return place.world
end

local function playerWorld()
    local map, x, y = ns.PlayerMapSpot()
    return map and worldOf({ m = map, x = x * 100, y = y * 100 }) or nil
end

local function leg(a, b)
    if not a or not b then return UNKNOWN_LEG end
    if a[1] ~= b[1] then return FAR end
    return math.sqrt((a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

-- shortest walk from `from` over every stop to `goal` (nearest first, then turn stretches around while that helps)
function Pickup.Order(stops, from, goal)
    local rest, route, at = {}, {}, from
    for i, stop in ipairs(stops) do rest[i] = stop end
    while #rest > 0 do
        local best, bestLeg = 1, nil
        for i, stop in ipairs(rest) do
            local far = leg(at, stop.world)
            if not bestLeg or far < bestLeg then best, bestLeg = i, far end
        end
        at = rest[best].world
        route[#route + 1] = table.remove(rest, best)
    end
    local n = #route
    local function pos(i)
        if i < 1 then return from, from ~= nil end
        if i > n then return goal, goal ~= nil end
        return route[i].world, true
    end
    local function gap(i, j)
        local a, okA = pos(i)
        local b, okB = pos(j)
        return okA and okB and leg(a, b) or 0
    end
    local better, rounds = true, 0
    while better and rounds < 20 do
        better, rounds = false, rounds + 1
        for i = 1, n - 1 do
            for j = i + 1, n do
                if gap(i - 1, j) + gap(i, j + 1) < gap(i - 1, i) + gap(j, j + 1) - 0.5 then
                    local a, b = i, j
                    while a < b do route[a], route[b] = route[b], route[a]; a, b = a + 1, b - 1 end
                    better = true
                end
            end
        end
    end
    return route
end

local function build(d)
    local me, plan = player(), { stops = {}, inside = {}, elsewhere = {}, active = {}, level = {}, unknown = {} }
    local from, byKey, parts = playerWorld(), {}, { d.key, tostring(me.level), tostring(me.side) }
    for _, q in ipairs(d.quests or {}) do
        local entry = Pickup.Next(d, q, me)
        if entry then
            parts[#parts + 1] = q.id .. entry.field .. entry.target.id .. entry.group
            if entry.group == "spot" then
                local place, bestLeg
                for _, spot in ipairs(entry.spots) do
                    local far = leg(from, worldOf(spot))
                    if not bestLeg or far < bestLeg then place, bestLeg = spot, far end
                end
                local key = place.k .. place.id .. ":" .. place.m
                local stop = byKey[key]
                if not stop then
                    stop = { key = key, place = place, world = worldOf(place), entries = {} }
                    byKey[key] = stop
                    plan.stops[#plan.stops + 1] = stop
                end
                stop.entries[#stop.entries + 1] = entry
            else
                local list = plan[entry.group]
                list[#list + 1] = entry
            end
        end
    end
    plan.signature, plan.from = table.concat(parts, "|"), from
    return plan
end

function Pickup.Plan(d, fresh)
    if not (d and ns.QuestPickups and ns.QuestPlaces) then return nil end
    local now = number(GetTime) or 0
    local plan = build(d)
    local old = cache.d == d and cache.plan or nil
    local keep = old and not fresh and old.signature == plan.signature
        and ((guide and guide.d == d) or now - cache.at < RESORT_AFTER)
    if keep then return old end
    local entrance = ns.GetDungeonEntrances(d)
    local goal = entrance and worldOf({ m = entrance.map, x = entrance.x, y = entrance.y }) or nil
    plan.stops = Pickup.Order(plan.stops, plan.from, goal)
    cache.d, cache.plan, cache.at = d, plan, now
    return plan
end

function Pickup.PlaceName(place) return text({ ko = place.ko, en = place.en }) end

function Pickup.ZoneText(place)
    return ("%s %.1f, %.1f"):format(ns.ZoneName(place.m), place.x, place.y)
end

function Pickup.TargetTitle(entry) return ns.QuestTitle(entry.target) end

-- one line per thing to do at a stop; the same earlier quest for several dungeon quests is one line
function Pickup.StopLines(stop)
    local lines, seen = {}, {}
    for _, entry in ipairs(stop.entries) do
        local key = entry.field .. entry.target.id
        if not seen[key] then
            seen[key] = true
            local line = (entry.field == "e" and L.QP_HAND_IN or L.QP_TAKE):format(Pickup.TargetTitle(entry))
            if entry.target ~= entry.quest then
                line = line .. " " .. L.QP_BEFORE:format(math.min(entry.done + 1, entry.total), entry.total, ns.QuestTitle(entry.quest))
            end
            lines[#lines + 1] = line
        end
    end
    return lines
end

local function waypointNow()
    if not (C_Map and C_Map.HasUserWaypoint and C_Map.GetUserWaypoint) then return end
    if not ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_Map.HasUserWaypoint)) then return end
    local point = ns.UnwrapSafeValue(C_Map.GetUserWaypoint)
    local pos = type(point) == "table" and point.position or nil
    if type(pos) ~= "table" then return end
    return ns.CoerceSafeNumber(point.uiMapID), ns.CoerceSafeNumber(pos.x), ns.CoerceSafeNumber(pos.y)
end

-- false when the player has set another waypoint since: theirs stays
local function stillOurs()
    local map, x, y = waypointNow()
    if not (map and x and y and guide.map) then return true end
    return map == guide.map and math.abs(x - guide.x) < 0.002 and math.abs(y - guide.y) < 0.002
end

local function save()
    if ns.char then ns.char.questPickup = guide and { d = guide.d.key, stop = guide.key, map = guide.map, x = guide.x, y = guide.y } or nil end
end

local function refresh() if ns.RefreshMap then ns.RefreshMap() end end

local function point(stop)
    local place = stop.place
    local label = Pickup.PlaceName(place) .. "\n" .. (Pickup.StopLines(stop)[1] or "")
    guide.key, guide.map, guide.x, guide.y = stop.key, place.m, place.x / 100, place.y / 100
    local shown = false
    local finder = rawget(_G, "BayzUIMapFinderAPI")
    if type(finder) == "table" and type(finder.PlanSmartRoute) == "function" then
        local ok, res = pcall(finder.PlanSmartRoute, place.m, place.x, place.y, label, { source = "BayzUI - Dungeon Guide" })
        shown = ok and res == true
    end
    if not shown then ns.PointSharedArrow({ map = place.m, x = place.x, y = place.y }, label) end
    if not waypointNow() or not stillOurs() then guide.map = nil end
    save()
    ns.Print(L.QP_NEXT:format(Pickup.PlaceName(place), Pickup.ZoneText(place)))
    if place.ref then ns.Print(L.QP_REF) end
end

function Pickup.Active(d) return guide ~= nil and (d == nil or guide.d == d) end
function Pickup.ActiveKey() return guide and guide.key or nil end

-- the player asked for another arrow: let go without touching it
function Pickup.Release()
    if not guide then return end
    guide = nil
    save()
end

function Pickup.Stop(quiet)
    if not guide then return end
    local ours = stillOurs()
    guide = nil
    save()
    if ours then ns.ClearSharedArrow() end
    if not quiet then ns.Print(L.QP_STOPPED) end
    refresh()
end

function Pickup.Start(d, key)
    local plan = Pickup.Plan(d, not key)
    if not plan then return false end
    local target = plan.stops[1]
    for _, stop in ipairs(plan.stops) do if stop.key == key then target = stop end end
    if not target then ns.Print(L.QP_EMPTY); return false end
    if ns.EntranceActive and ns.EntranceActive() then ns.StopEntrance(true) end
    guide = { d = d }
    point(target)
    refresh()
    return true
end

function Pickup.Advance()
    if not guide then return end
    local _, kind = ns.InstanceInfo()
    if kind and kind ~= "none" then Pickup.Stop(true); return end
    if not stillOurs() then Pickup.Release(); refresh(); return end
    local d = guide.d
    local plan = Pickup.Plan(d)
    for _, stop in ipairs(plan.stops) do
        if stop.key == guide.key then
            -- after logging back in the game may have dropped the waypoint
            if guide.resumed and not waypointNow() then point(stop) end
            guide.resumed = nil
            return
        end
    end
    if plan.stops[1] then point(plan.stops[1])
    else
        Pickup.Release()
        ns.Print(L.QP_ALL_TAKEN)
        ns.StartEntrance(d)
    end
    refresh()
end

function Pickup.Resume()
    local saved = ns.char and ns.char.questPickup
    if guide or type(saved) ~= "table" then return end
    for _, d in ipairs(ns.Dungeons or {}) do
        if d.key == saved.d then guide = { d = d, key = saved.stop, map = saved.map, x = saved.x, y = saved.y, resumed = true } end
    end
    if not guide then save() end
end

local queued = false
local function later(delay)
    if queued or not guide then return end
    if not (C_Timer and C_Timer.After) then Pickup.Advance(); return end
    queued = true
    C_Timer.After(delay, function() queued = false; Pickup.Advance() end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "UNIT_QUEST_LOG_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then Pickup.Resume() end
    later(event == "PLAYER_ENTERING_WORLD" and 3 or 0.5)
end)
