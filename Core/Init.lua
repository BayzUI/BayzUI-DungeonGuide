local _, ns = ...
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall

local CoreUtilities = ns.CoreUtilities or {}
ns.CoreUtilities = CoreUtilities

function CoreUtilities.pass(ok, ...)
    if ok then return ... end
end

function ns.UnwrapSafeValue(fn, ...)
    if type(fn) ~= "function" then return end
    return CoreUtilities.pass(pcall(fn, ...))
end

function ns.IsReadableValue(v)
    if v == nil then return false end
    if issecretvalue then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return false end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, v)
        if not ok or not can then return false end
    end
    return true
end

function ns.CoerceSafeString(v)
    if ns.IsReadableValue(v) and type(v) == "string" then return v end
end

function ns.CoerceSafeNumber(v)
    if ns.IsReadableValue(v) and type(v) == "number" and v == v then return v end
end

function ns.IsTruthySafeValue(v)
    return ns.IsReadableValue(v) and v == true
end

function ns.NpcIDFromGUID(guid)
    guid = ns.CoerceSafeString(guid)
    if not guid then return end
    local kind, entityID = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(entityID) end
end

function ns.InstanceUIDFromGUID(guid)
    guid = ns.CoerceSafeString(guid)
    if not guid then return end
    local kind, zone = guid:match("^(%a+)%-%d+%-%d+%-%d+%-(%d+)%-%d+")
    if kind == "Creature" or kind == "Vehicle" then return zone end
end

function ns.UnitNpcID(unit)
    return ns.NpcIDFromGUID(ns.UnwrapSafeValue(UnitGUID, unit))
end

function ns.Normalize(s)
    s = ns.CoerceSafeString(s)
    if not s then return end
    return (s:lower():gsub("[%s%p]", ""))
end

local heldLines, MAX_HELD = {}, 20

local function writeLine(text)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cffea837e[BayzUI - Dungeon Guide]|r " .. text)
    end
end

function ns.Print(msg)
    local text = ns.IsReadableValue(msg) and tostring(msg) or "?"
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(InCombatLockdown)) then
        if #heldLines < MAX_HELD then heldLines[#heldLines + 1] = text end
        return
    end
    writeLine(text)
end

local printFlush = CreateFrame("Frame")
pcall(printFlush.RegisterEvent, printFlush, "PLAYER_REGEN_ENABLED")
printFlush:SetScript("OnEvent", function()
    if #heldLines == 0 then return end
    local lines = heldLines
    heldLines = {}
    for _, text in ipairs(lines) do writeLine(text) end
end)

function ns.FormatEnabledStateLabel(v)
    return v and ("|cff55ff55" .. ns.L.ON .. "|r") or ("|cffff5555" .. ns.L.OFF .. "|r")
end

function ns.InCombat()
    return ns.IsTruthySafeValue(ns.UnwrapSafeValue(InCombatLockdown))
end

ns.itemMissing, ns.itemAsked, ns.itemFallback = {}, {}, {}
local ITEM_WAIT = 12

local SHARED_FORMAT = 2

local DUNGEON_OPTIONAL = { "quests", "trash", "trashGroups", "subzones", "resetNames" }
local STEP_FIELDS = { "id", "n", "kind", "npc", "model", "name", "loot", "lootFactions", "quest", "quests", "optional",
    "unconfirmed", "outside", "aliases", "group", "faction" }

local function sharedAPI()
    local D = _G.BayzUI_Data
    if type(D) == "table" and D.formatVersion == SHARED_FORMAT and type(D.Load) == "function"
        and type(D.Peek) == "function" then
        return D
    end
    return nil
end

local sharedStepNames = setmetatable({}, { __mode = "k" })

function ns.OwnStepName(step)
    local t = step and step.name
    if type(t) ~= "table" or not sharedStepNames[t] then return end
    local o = {}
    for lang, text in pairs(t) do o[lang] = text end
    step.name = o
end

local function mergeDungeon(d, sd)
    local fields = {}
    for k, v in pairs(sd) do
        if k ~= "steps" and k ~= "notes" and k ~= "key" then fields[k] = v end
    end
    local own = {}
    for _, s in ipairs(d.steps or {}) do
        if s.id then own[s.id] = s end
    end
    local steps = {}
    for i, ss in ipairs(sd.steps) do
        if type(ss) ~= "table" or ss.id == nil then return false end
        local row = {}
        for k, v in pairs(ss) do
            if k ~= "tip" and k ~= "from" then row[k] = v end
        end
        steps[i] = { own[ss.id] or {}, row }
    end
    if #steps == 0 then return false end

    for k, v in pairs(fields) do d[k] = v end
    for _, k in ipairs(DUNGEON_OPTIONAL) do
        if fields[k] == nil then d[k] = nil end
    end
    d.steps = d.steps or {}
    for i = #d.steps, 1, -1 do d.steps[i] = nil end
    for i, pair in ipairs(steps) do
        local s, row = pair[1], pair[2]
        for _, k in ipairs(STEP_FIELDS) do s[k] = nil end
        for k, v in pairs(row) do s[k] = v end
        if type(s.name) == "table" then sharedStepNames[s.name] = true end

        if d.bliz and s.kind ~= "fork" and not s.outside then
            local p = d.bliz.steps and d.bliz.steps[s.id]
            s.unconfirmed = (not (p and p.pos) or p.approx) and true or nil
        end
        d.steps[i] = s
    end
    d.stepIndexById = nil
    d._npcStepIndex, d._nameStepIndex, d.flowGeo = nil, nil, nil
    if ns.ApplyDungeonMemberRules then ns.ApplyDungeonMemberRules(d) end
    return true
end

local function useSharedDungeons(D)
    local m = D.Peek("Dungeons")
    if type(m) ~= "table" or m.formatVersion ~= SHARED_FORMAT then return end
    local list, loot = m.list, m.loot
    if type(list) ~= "table" or not ns.Dungeons then return end

    if type(loot) == "table" and next(loot) ~= nil and (type(ns.LootNames) ~= "table" or next(ns.LootNames) == nil) then
        ns.LootNames = loot
    end
    local byKey = {}
    for _, sd in ipairs(list) do
        if type(sd) == "table" and sd.key and type(sd.steps) == "table" then byKey[sd.key] = sd end
    end

    local changed = false
    for _, d in ipairs(ns.Dungeons) do
        local sd = byKey[d.key]
        if sd and not (type(d.steps) == "table" and #d.steps > 0) then
            local ok, merged = pcall(mergeDungeon, d, sd)
            changed = changed or (ok and merged)
        end
    end
    if not changed then return end
    ns.usingSharedDungeons = true

    local tracker = ns.DungeonProgressTracker
    if ns.db and tracker and tracker.commitLearnedNames then pcall(tracker.commitLearnedNames) end
    if ns.ready and ns.RefreshAll then pcall(ns.RefreshAll) end
end

ns.AllFloors = {
    scholo = { page = "f1", offsets = { f2 = { 70.83, 83.59 }, f3 = { 349.18, 99.57 }, f4 = { 3.31, 67.86 } }, marks = {
        s1 = { 220.2, 13.8 }, s2 = { 262.1, 106.2 }, s3 = { 36.2, 467.0 }, s4 = { 176.9, 341.9 }, s5 = { 126.8, 692.8 },
        s6 = { 125.5, 650.2 }, s7 = { 413.3, 469.3 }, s8 = { 600.2, 278.1 }, s9 = { 406.7, 92.8 }, s10 = { 412.8, 436.0 },
        s11 = { 407.6, 110.7 }, s12 = { 591.4, 285.2 }, s13 = { 420.2, 281.1 } } },
}
local ALL_NAME = { ko = "전체", en = "All floors", de = "Alle Ebenen", fr = "Tous les étages", es = "Todas las plantas",
    ru = "Все этажи", zhCN = "全部楼层", zhTW = "全部樓層" }
local BASE_MAP_NAME = { ko = "기본 지도", en = "Base map", de = "Grundkarte", fr = "Carte de base",
    es = "Mapa base", ru = "Основная карта", zhCN = "基础地图", zhTW = "基礎地圖" }

local function addGeneratedOverview(b, spec, legs)
    local view = spec.view
    local offsets = { all = { 0, 0, 1 } }
    for _, p in ipairs(b.pages) do
        local t = spec.offsets[p.key]
        if t then
            local x, y, scale = t[1], t[2], t[3]
            offsets[p.key] = t
            p.view = { (view[1] - x) / scale, (view[2] - y) / scale, view[3] / scale, view[4] / scale }
            if p.name and p.name.ko == ALL_NAME.ko then p.name = BASE_MAP_NAME end
        end
    end
    local function project(page, pos)
        local t = offsets[page]
        if t and pos then
            return { pos[1] * t[3] + t[1], pos[2] * t[3] + t[2] }
        end
    end
    local path = "Interface\\AddOns\\BayzUI-DungeonGuide\\Views3D\\" .. spec.file
    local tile = { path, view[1], view[2], view[3], view[4] }
    table.insert(b.pages, 1, { key = "all", name = ALL_NAME, view = view, grid = { px = true, tiles = { tile } } })
    local marks = {}
    for id, step in pairs(b.steps or {}) do marks[id] = project(step.page, step.pos) end
    local start = b.start and project(b.start.page, b.start.pos)
    b.all = { key = "all", marks = marks, offsets = offsets, start = start, composed = true }
    for i = 1, #legs do
        local leg = legs[i]
        local t = offsets[leg.page]
        if t then
            local points = {}
            for j = 1, #leg.pts, 2 do
                points[j] = leg.pts[j] * t[3] + t[1]
                points[j + 1] = leg.pts[j + 1] * t[3] + t[2]
            end
            legs[#legs + 1] = { to = leg.to, page = "all", pts = points, out = leg.out }
        end
    end
end

function ns.AddAllFloorPages()
    local added = 0
    for key, spec in pairs(ns.AllFloors or {}) do
        local d = ns.DungeonByKey and ns.DungeonByKey[key]
        local b = d and d.bliz
        local legs = ns.RoutePaths and ns.RoutePaths[key]
        if type(b) == "table" and not b.all and type(b.pages) == "table" and type(legs) == "table" then
            local from
            for _, p in ipairs(b.pages) do
                if p.key == spec.page then from = p end
            end
            if from then
                local all = {}
                for k, v in pairs(from) do all[k] = v end

                all.key, all.name, all.areas, all.areaSet = "all", ALL_NAME, nil, nil
                table.insert(b.pages, 1, all)
                local copies = {}
                for _, leg in ipairs(legs) do
                    if leg.page == spec.page then
                        local copy = {}
                        for k, v in pairs(leg) do copy[k] = v end
                        copy.page = "all"
                        copies[#copies + 1] = copy
                    end
                end
                for _, copy in ipairs(copies) do legs[#legs + 1] = copy end

                local offsets = { all = { 0, 0 } }
                for _, p in ipairs(b.pages) do
                    if p ~= all then
                        local off = (spec.offsets and spec.offsets[p.key]) or { 0, 0 }
                        offsets[p.key] = off
                        if type(from.view) == "table" then
                            p.view = { from.view[1] - off[1], from.view[2] - off[2], from.view[3], from.view[4] }
                        end
                    end
                end
                if type(from.view) == "table" then all.view = { from.view[1], from.view[2], from.view[3], from.view[4] } end

                b.all = { key = "all", from = spec.page, marks = spec.marks, offsets = offsets }
                added = added + 1
            end
        end
    end
    for key, spec in pairs(ns.OverviewMaps or {}) do
        local d = ns.DungeonByKey and ns.DungeonByKey[key]
        local b = d and d.bliz
        local legs = ns.RoutePaths and ns.RoutePaths[key]
        if b and b.pages and #b.pages > 1 and not b.all and legs then
            addGeneratedOverview(b, spec, legs)
            added = added + 1
        end
    end
    return added
end

function ns.LoadSharedData()
    pcall(ns.AddAllFloorPages)

    if type(ns.Dungeons) == "table" then _G.BayzUIDungeonGuideDungeons = ns.Dungeons end

    local complete = type(ns.LootNames) == "table" and next(ns.LootNames) ~= nil and type(ns.Dungeons) == "table"
    if complete then
        for _, d in ipairs(ns.Dungeons) do
            if not (type(d.steps) == "table" and #d.steps > 0) then complete = false break end
        end
    end
    if complete then return end
    local D = sharedAPI()
    if not D then return end
    pcall(D.Load, "Dungeons", function(_, ok) if ok then useSharedDungeons(D) end end)
end

local QUESTION_ICON = 134400

local function sanitizeIcon(ic)
    if not ns.IsReadableValue(ic) then return nil end
    if type(ic) == "number" then
        return (ic > 0 and ic ~= QUESTION_ICON) and ic or nil
    end
    if type(ic) == "string" and ic ~= "" and not ic:lower():find("questionmark", 1, true) then
        return ic
    end
    return nil
end

function ns.IsItemInGame(entityID)
    if not entityID then return false end
    if ns.itemMissing[entityID] then return false end
    local exists = ns.UnwrapSafeValue(C_Item and C_Item.DoesItemExistByID, entityID)
    if ns.IsReadableValue(exists) and exists == false then
        ns.itemMissing[entityID] = true
        return false
    end
    return true
end

function ns.GetLootFallback(entityID)
    if entityID == nil then return nil end
    local row = ns.LootNames and ns.LootNames[entityID]
    if row then return row end
    local cat = _G.BayzUICatalogV1
    if cat then
        local r = cat.item(entityID)
        if r and r.name then
            return { r.ko or r.name, r.en or r.name, r.quality or 1, sanitizeIcon(r.icon) }
        end
    end
    return nil
end

local ITEM_RETRY, ITEM_GIVE_UP = 5, 60
ns.itemSeen, ns.itemRequested = {}, {}

local function itemWaited(entityID)
    local asked = ns.itemAsked[entityID]
    if not asked then return 0 end
    local currentTime = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime)) or 0
    return currentTime - asked
end

function ns.ItemState(entityID)
    if not ns.IsItemInGame(entityID) then return "missing" end
    local displayName = ns.ItemInfo(entityID)
    if displayName then ns.itemMissing[entityID] = nil; return "ok" end
    if not ns.itemAsked[entityID] then
        ns.itemAsked[entityID] = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime)) or 0
    end
    return "loading"
end

function ns.ItemProgress(ids)
    local settled, missing = 0, 0
    for _, entityID in ipairs(ids or {}) do
        local stateEntry = ns.ItemState(entityID)
        if stateEntry ~= "loading" or itemWaited(entityID) > ITEM_GIVE_UP then settled = settled + 1 end
        if stateEntry == "missing" then missing = missing + 1 end
    end
    return settled, #(ids or {}), missing
end

function ns.RequestItem(entityID)
    if not entityID or not ns.IsItemInGame(entityID) then return end
    local currentTime = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime)) or 0
    local last = ns.itemRequested[entityID]
    if last and currentTime - last < ITEM_RETRY and currentTime >= last then return end
    ns.itemRequested[entityID] = currentTime
    ns.UnwrapSafeValue(C_Item and C_Item.RequestLoadItemDataByID, entityID)
end

function ns.ItemInfo(entityID)
    if not ns.IsItemInGame(entityID) then return nil end
    local resolveInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local displayName, link, quality, _, _, _, _, _, _, iconTex = ns.UnwrapSafeValue(resolveInfo, entityID)
    iconTex = sanitizeIcon(iconTex)
    if not iconTex then
        iconTex = sanitizeIcon(ns.UnwrapSafeValue((C_Item and C_Item.GetItemIconByID) or GetItemIcon, entityID))
    end
    if not ns.CoerceSafeString(displayName) then
        ns.RequestItem(entityID)
        displayName = ns.UnwrapSafeValue(C_Item and C_Item.GetItemNameByID, entityID)
        quality = quality or ns.UnwrapSafeValue(C_Item and C_Item.GetItemQualityByID, entityID)
    end
    displayName = ns.CoerceSafeString(displayName)
    local seen = ns.itemSeen[entityID]
    if displayName then
        if not seen then
            seen = {}
            ns.itemSeen[entityID] = seen
        end
        seen[1] = displayName
        seen[2] = ns.CoerceSafeString(link) or seen[2]
        seen[3] = ns.CoerceSafeNumber(quality) or seen[3]
        seen[4] = iconTex or seen[4]
        ns.itemAsked[entityID], ns.itemRequested[entityID] = nil, nil
        ns.itemMissing[entityID], ns.itemFallback[entityID] = nil, nil
    elseif seen then
        return seen[1], seen[2], seen[3], iconTex or seen[4]
    end
    local f = ns.GetLootFallback(entityID)
    if not displayName and f then
        local loc = (ns.locale == "ko" or (GetLocale and GetLocale() == "koKR")) and "koKR" or "enUS"
        local fallbackName = (loc == "koKR" and f[1] and f[1] ~= "" and f[1]) or f[2] or f[1]
        return fallbackName, nil, ns.CoerceSafeNumber(quality) or f[3], iconTex or sanitizeIcon(f[4])
    end
    return displayName, ns.CoerceSafeString(link), ns.CoerceSafeNumber(quality), iconTex or (f and sanitizeIcon(f[4]))
end

function ns.QualityHex(q)
    local themeColor = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if themeColor and themeColor.hex then return themeColor.hex end
    return "|cffffffff"
end

function ns.FirstSentence(s)
    if type(s) ~= "string" then return "" end
    local first = s:match("^(.-[%.!?])%s") or s
    return first
end

function ns.QuestTitle(q)
    if ns.locale == "ko" then
        local titleStr = ns.CoerceSafeString(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.GetTitleForQuestID, q.id))
        if titleStr and titleStr:find("[\234-\237][\128-\191][\128-\191]") then return titleStr end
    end
    return ns.GetLocalizedText(q.name)
end

CoreUtilities.CoerceSafeNumber = ns.CoerceSafeNumber
CoreUtilities.FormatEnabledStateLabel = ns.FormatEnabledStateLabel
CoreUtilities.IsReadableValue = ns.IsReadableValue
CoreUtilities.UnwrapSafeValue = ns.UnwrapSafeValue
CoreUtilities.CoerceSafeString = ns.CoerceSafeString
CoreUtilities.IsTruthySafeValue = ns.IsTruthySafeValue
