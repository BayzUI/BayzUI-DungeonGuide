local ADDON, ns = ...

local DungeonProgressTracker = ns.DungeonProgressTracker or {}
ns.DungeonProgressTracker = DungeonProgressTracker
local L, translationHelper = ns.L, ns.GetLocalizedText

ns.state = {
    current = nil,
    viewed = nil,
    selected = nil,
    targetStep = nil,
    rareSeen = {},
    edit = false,
    inCombat = false,
    area = nil,
    areaRaw = nil,
}
local unitState = ns.state
local lastSeenTicker, knownLearnNpcs

ns.DONATE_URL = "https://buymeacoffee.com/qqhrqqhr2"

local DEFAULTS = {
    alpha = 0.9, combatFade = true, combatAlpha = 0.35,
    mapSize = 380, scale = 1, showList = true, listTab = "route", showPath = true, routeMode = "all", hiddenMarks = {},
    locked = false, autoOpen = true, hud = true, rareAlert = true, showIcon = true, lang = "auto",
    autoFloor = false,
    worldMapPins = true,
    worldMapLabels = false, worldMapLevels = true, worldMapAutoAlign = true, mapKeyInDungeon = true,
    mapStyle = "blizzard",
    viewOfficial = false,
    dungeonSettlement = true, settlementAuction = false, settlementDuration = 10,
    tacticTalks = true,
    instanceCapBadge = true, instanceEntries = {},
    showPlayerLoc = true, indoorGps = true, sharePlayerLoc = true, playerArrowStyle = "cyan",
    fieldMap = false, fieldSize = 240, fieldOpacity = 0.65, fieldZoom = 1, fieldStyle = "default", fieldMapKey = "",
    rpgMode = false, rpgUnlocked = {}, lootWishlist = {}, smDoorHints = {}, floorPrefs = {}, npcDisplayCache = {},
    routes = {}, entrances = {}, frames = {}, names = {}, floorAreas = {},
}

ns.ALPHA_MIN, ns.ALPHA_MAX = 0.3, 1.0
ns.COMBAT_ALPHA_MIN, ns.COMBAT_ALPHA_MAX = 0.1, 0.9
ns.MAP_SIZE_MIN, ns.MAP_SIZE_MAX = 260, 620
ns.FIELD_SIZE_MIN, ns.FIELD_SIZE_MAX = 140, 460
ns.FIELD_OPACITY_MIN, ns.FIELD_OPACITY_MAX = 0.2, 1.0
ns.FIELD_ZOOM_MIN, ns.FIELD_ZOOM_MAX = 1.0, 4.0
ns.SETTLEMENT_DURATION_MIN, ns.SETTLEMENT_DURATION_MAX = 0, 60

function ns.ClampAlpha(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.alpha end
    return math.max(ns.ALPHA_MIN, math.min(ns.ALPHA_MAX, v))
end

function ns.ClampCombatAlpha(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.combatAlpha end
    return math.max(ns.COMBAT_ALPHA_MIN, math.min(ns.COMBAT_ALPHA_MAX, v))
end

local VALID_ROUTE_MODES = { all = true, boss = true, off = true }
function ns.NormalizeRouteMode(v)
    if type(v) == "string" and VALID_ROUTE_MODES[v] then return v end
    return DEFAULTS.routeMode
end

function ns.GetRouteMode()
    if ns.db and ns.db.showPath == false then return "off" end
    return ns.NormalizeRouteMode(ns.db and ns.db.routeMode)
end

function ns.SetRouteMode(mode)
    if not ns.db then return end
    local m = ns.NormalizeRouteMode(mode)
    ns.db.routeMode = m
    ns.db.showPath = (m ~= "off")
end

function ns.IsPlayerLocEnabled()
    return not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false))
end

function ns.SetPlayerLocEnabled(on)
    if not ns.db then return false end
    local want = on and true or false
    ns.db.showPlayerLoc = want
    ns.db.indoorGps = want
    if not want then
        ns.db.followPlayer = false
    end
    if not want and ns.PlayerLocation and ns.PlayerLocation.ResetSmoothing then
        ns.PlayerLocation.ResetSmoothing()
    end
    if ns.IndoorGPS then
        if not want and ns.IndoorGPS.StopWingProbe then
            ns.IndoorGPS.StopWingProbe()
        end
        if want and ns.IndoorGPS.Resume then
            ns.IndoorGPS.Resume()
        elseif ns.IndoorGPS.SyncActive then
            ns.IndoorGPS.SyncActive()
        end
    end
    if want and unitState.detectionPending and ns.UpdateLocation then
        ns.UpdateLocation()
    end
    if ns.RefreshMap then ns.RefreshMap(true) end
    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
    if ns.RefreshHUD then ns.RefreshHUD() end
    return want
end

function ns.ClampMapSize(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.mapSize end
    return math.floor(math.max(ns.MAP_SIZE_MIN, math.min(ns.MAP_SIZE_MAX, v)) + 0.5)
end

function ns.ClampFieldSize(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.fieldSize end
    return math.floor(math.max(ns.FIELD_SIZE_MIN, math.min(ns.FIELD_SIZE_MAX, v)) + 0.5)
end

function ns.ClampFieldOpacity(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.fieldOpacity end
    return math.max(ns.FIELD_OPACITY_MIN, math.min(ns.FIELD_OPACITY_MAX, v))
end

function ns.ClampFieldZoom(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.fieldZoom end
    return math.max(ns.FIELD_ZOOM_MIN, math.min(ns.FIELD_ZOOM_MAX, v))
end

function ns.ClampSettlementDuration(v)
    v = tonumber(v)
    if not v or v ~= v then v = DEFAULTS.settlementDuration end
    v = math.floor(v + 0.5)
    return math.max(ns.SETTLEMENT_DURATION_MIN, math.min(ns.SETTLEMENT_DURATION_MAX, v))
end

local VALID_FIELD_STYLES = { default = true, outline = true, dark = true, blueprint = true }
function ns.NormalizeFieldStyle(v)
    if type(v) == "string" and VALID_FIELD_STYLES[v] then return v end
    return DEFAULTS.fieldStyle
end

local PLAYER_ARROW_STYLES = {
    cyan = {
        outer = { 0.08, 0.98, 0.90, 0.52 },
        inner = { 0.04, 0.42, 0.45, 0.20 },
        arrow = { 0.92, 1.00, 1.00, 1.00 },
        outerDim = { 0.18, 0.80, 0.88, 0.30 },
        innerDim = { 0.08, 0.35, 0.42, 0.12 },
        arrowDim = { 0.76, 0.94, 0.98, 0.95 },
        pulse = { 0.12, 1.00, 0.92 },
        tex = "Interface\\Minimap\\MinimapArrow",
    },
    orange = {
        outer = { 1.00, 0.56, 0.10, 0.62 },
        inner = { 0.60, 0.28, 0.04, 0.24 },
        arrow = { 1.00, 0.66, 0.16, 1.00 },
        outerDim = { 0.94, 0.52, 0.14, 0.38 },
        innerDim = { 0.50, 0.24, 0.05, 0.14 },
        arrowDim = { 1.00, 0.72, 0.34, 0.95 },
        pulse = { 1.00, 0.62, 0.14 },
        tex = "Interface\\Minimap\\MinimapArrow",
    },
    red = {
        outer = { 1.00, 0.24, 0.20, 0.62 },
        inner = { 0.58, 0.10, 0.08, 0.24 },
        arrow = { 1.00, 0.32, 0.26, 1.00 },
        outerDim = { 0.92, 0.28, 0.24, 0.38 },
        innerDim = { 0.48, 0.10, 0.08, 0.14 },
        arrowDim = { 1.00, 0.48, 0.42, 0.95 },
        pulse = { 1.00, 0.30, 0.26 },
        tex = "Interface\\Minimap\\MinimapArrow",
    },
    green = {
        outer = { 0.20, 0.96, 0.42, 0.60 },
        inner = { 0.06, 0.48, 0.18, 0.24 },
        arrow = { 0.34, 1.00, 0.52, 1.00 },
        outerDim = { 0.24, 0.84, 0.42, 0.36 },
        innerDim = { 0.08, 0.40, 0.16, 0.14 },
        arrowDim = { 0.52, 0.96, 0.64, 0.95 },
        pulse = { 0.28, 1.00, 0.48 },
        tex = "Interface\\Minimap\\MinimapArrow",
    },
    gold = {
        outer = { 1.00, 0.84, 0.18, 0.62 },
        inner = { 0.58, 0.44, 0.06, 0.24 },
        arrow = { 1.00, 0.90, 0.32, 1.00 },
        outerDim = { 0.92, 0.78, 0.22, 0.38 },
        innerDim = { 0.48, 0.38, 0.08, 0.14 },
        arrowDim = { 1.00, 0.92, 0.52, 0.95 },
        pulse = { 1.00, 0.86, 0.24 },
        tex = "Interface\\Minimap\\MinimapArrow",
    },
    blizzard = {
        outer = { 0.92, 0.96, 1.00, 0.44 },
        inner = { 0.40, 0.48, 0.56, 0.16 },
        arrow = { 1.00, 1.00, 1.00, 1.00 },
        outerDim = { 0.82, 0.86, 0.92, 0.28 },
        innerDim = { 0.36, 0.42, 0.48, 0.10 },
        arrowDim = { 0.94, 0.94, 0.94, 0.95 },
        pulse = { 1.00, 0.98, 0.82 },
        tex = "Interface\\Minimap\\MinimapArrow",
    },
}
function ns.NormalizePlayerArrowStyle(v)
    if type(v) == "string" and PLAYER_ARROW_STYLES[v] then return v end
    return DEFAULTS.playerArrowStyle
end
function ns.GetPlayerArrowPalette(v)
    local key = ns.NormalizePlayerArrowStyle(v or (ns.db and ns.db.playerArrowStyle))
    return PLAYER_ARROW_STYLES[key] or PLAYER_ARROW_STYLES.cyan, key
end

function ns.NormalizeFieldMapKey(key)
    if type(key) ~= "string" then return "" end
    key = key:gsub("^%s+", ""):gsub("%s+$", ""):upper()
    if key == "" or key == "NONE" or key == "OFF" or key == "CLEAR" then return "" end
    return key
end

function DungeonProgressTracker.commitDefaults(db, defaults)
    for entryKey, entryValue in pairs(defaults) do
        if db[entryKey] == nil then
            if type(entryValue) == "table" then db[entryKey] = {}; DungeonProgressTracker.commitDefaults(db[entryKey], entryValue) else db[entryKey] = entryValue end
        elseif type(entryValue) == "table" and type(db[entryKey]) == "table" then
            DungeonProgressTracker.commitDefaults(db[entryKey], entryValue)
        end
    end
end

function DungeonProgressTracker.resolveClientLang()
    local leftPos = ns.CoerceSafeString(ns.UnwrapSafeValue(GetLocale))
    if leftPos == "koKR" then return "ko" end
    if leftPos and leftPos:find("^en") then return "en" end
    if leftPos == "deDE" then return "de" end
    if leftPos == "frFR" then return "fr" end
    if leftPos == "esES" or leftPos == "esMX" then return "es" end
    if leftPos == "ruRU" then return "ru" end
    if leftPos == "zhCN" then return "zhCN" end
    if leftPos == "zhTW" then return "zhTW" end
end

function DungeonProgressTracker.commitName(npc, lang, name)
    for _, dataEntry in ipairs(ns.Dungeons) do
        for _, stateFlag in ipairs(dataEntry.steps) do
            if stateFlag.npc and stateFlag.npc[1] == npc and not stateFlag.group and not stateFlag.requireAll and stateFlag.name[lang] ~= name then
                if ns.OwnStepName then ns.OwnStepName(stateFlag) end
                stateFlag.name[lang] = name
                dataEntry._nameStepIndex = nil
            end
        end
    end
end

local function ensureKnownLearnNpcs()
    if knownLearnNpcs then return knownLearnNpcs end
    knownLearnNpcs = {}
    for _, dataEntry in ipairs(ns.Dungeons or {}) do
        for _, stateFlag in ipairs(dataEntry.steps or {}) do
            if stateFlag.npc and stateFlag.npc[1] and not stateFlag.group and not stateFlag.requireAll then
                knownLearnNpcs[stateFlag.npc[1]] = true
            end
        end
    end
    return knownLearnNpcs
end

function ns.LearnName(unit)
    local npc = ns.UnitNpcID(unit)
    if not npc or not ensureKnownLearnNpcs()[npc] then return end
    local name = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, unit))
    local lang = DungeonProgressTracker.resolveClientLang()
    if not name or name == "" or not lang then return end
    local lookupKey = lang .. ":" .. npc
    if ns.db.names[lookupKey] == name then return end
    ns.db.names[lookupKey] = name
    DungeonProgressTracker.commitName(npc, lang, name)
end

function DungeonProgressTracker.commitLearnedNames()
    for lookupKey, name in pairs(ns.db.names) do
        if type(lookupKey) == "string" then
            local lang, npc = lookupKey:match("^(%a+):(%d+)$")
            if lang and type(name) == "string" then DungeonProgressTracker.commitName(tonumber(npc), lang, name) end
        end
    end
end

-- First install only: accounts that already have saved settings keep theirs (db.firstLayout marks the new ones).
local FIRST_FRAMES = {
    map = { "TOPLEFT", "TOPLEFT", 29, -4 }, hud = { "TOPLEFT", "TOPLEFT", 0, 0 },
    fieldMap = { "TOPLEFT", "TOPLEFT", 450, -51 }, instanceCap = { "TOPLEFT", "TOPLEFT", 456, -2 },
    arrow = { "TOP", "TOP", 179, -85 }, tacticBoard = { "TOP", "TOP", -386, -130 },
}
function ns.FirstLayout(db, only)
    db.frames = type(db.frames) == "table" and db.frames or {}
    for key, p in pairs(FIRST_FRAMES) do
        if not only or only == key then db.frames[key] = { p[1], p[2], p[3], p[4] } end
    end
    if not only then db.scale = 1.3 end
    if not only or only == "fieldMap" then db.fieldSize, db.fieldZoom = 244, 1.18 end
end

function ns.PlaceFirst(frame, key)
    local p = ns.db and ns.db.frames and ns.db.frames[key]
    if not frame or not p then return end
    frame:ClearAllPoints()
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

function ns.InitDB()
    if type(BayzUI_DungeonGuideDB) ~= "table" then
        BayzUI_DungeonGuideDB = { firstLayout = 1, combatFade = false, fieldMap = true }
        ns.FirstLayout(BayzUI_DungeonGuideDB)
    end
    DungeonProgressTracker.commitDefaults(BayzUI_DungeonGuideDB, DEFAULTS)

    if not BayzUI_DungeonGuideDB.worldMapLabelsOffV1 then
        BayzUI_DungeonGuideDB.worldMapLabels = false
        BayzUI_DungeonGuideDB.worldMapLabelsOffV1 = true
    end
    BayzUI_DungeonGuideDB.alpha = ns.ClampAlpha(BayzUI_DungeonGuideDB.alpha)
    BayzUI_DungeonGuideDB.combatAlpha = ns.ClampCombatAlpha(BayzUI_DungeonGuideDB.combatAlpha)
    BayzUI_DungeonGuideDB.mapSize = ns.ClampMapSize(BayzUI_DungeonGuideDB.mapSize)
    BayzUI_DungeonGuideDB.routeMode = ns.NormalizeRouteMode(BayzUI_DungeonGuideDB.routeMode)
    if BayzUI_DungeonGuideDB.showPath == false then
        BayzUI_DungeonGuideDB.routeMode = "off"
    elseif BayzUI_DungeonGuideDB.routeMode == "off" then
        BayzUI_DungeonGuideDB.showPath = false
    end
    BayzUI_DungeonGuideDB.fieldSize = ns.ClampFieldSize(BayzUI_DungeonGuideDB.fieldSize)
    BayzUI_DungeonGuideDB.fieldOpacity = ns.ClampFieldOpacity(BayzUI_DungeonGuideDB.fieldOpacity)
    BayzUI_DungeonGuideDB.fieldZoom = ns.ClampFieldZoom(BayzUI_DungeonGuideDB.fieldZoom)
    BayzUI_DungeonGuideDB.fieldStyle = ns.NormalizeFieldStyle(BayzUI_DungeonGuideDB.fieldStyle)
    BayzUI_DungeonGuideDB.fieldMapKey = ns.NormalizeFieldMapKey(BayzUI_DungeonGuideDB.fieldMapKey)
    BayzUI_DungeonGuideDB.playerArrowStyle = ns.NormalizePlayerArrowStyle(BayzUI_DungeonGuideDB.playerArrowStyle)
    BayzUI_DungeonGuideDB.settlementDuration = ns.ClampSettlementDuration(BayzUI_DungeonGuideDB.settlementDuration)
    if type(BayzUI_DungeonGuideDB.floorPrefs) ~= "table" then BayzUI_DungeonGuideDB.floorPrefs = {} end
    if type(BayzUI_DungeonGuideDB.npcDisplayCache) ~= "table" then BayzUI_DungeonGuideDB.npcDisplayCache = {} end

    if type(BayzUI_DungeonGuideCharDB) ~= "table" then
        BayzUI_DungeonGuideCharDB = {}
    end
    BayzUI_DungeonGuideCharDB.progress = BayzUI_DungeonGuideCharDB.progress or { done = {}, lastSeen = 0 }
    ns.db = BayzUI_DungeonGuideDB
    ns.db.playerEstimate = nil
    ns.db.worldMapHidden = nil
    ns.db.mapStyle = "blizzard"
    ns.char = BayzUI_DungeonGuideCharDB
    ns.SetLanguage(ns.db.lang)
    DungeonProgressTracker.commitLearnedNames()
end

function DungeonProgressTracker.getActiveRouteEdits(dataEntry, step, create)
    local routeKey = dataEntry.key .. (dataEntry.editSpace or "")
    local rowEntry = ns.db.routes[routeKey]
    if not rowEntry and create then rowEntry = {}; ns.db.routes[routeKey] = rowEntry end
    if not rowEntry then return end
    local recordEntry = rowEntry[step.id]
    if not recordEntry and create then recordEntry = {}; rowEntry[step.id] = recordEntry end
    return recordEntry
end
ns.GetDungeonManualRouteEdits = DungeonProgressTracker.getActiveRouteEdits

function ns.ResolveRouteStepCoordinates(dataEntry, i)
    local step = dataEntry.steps[i]
    local recordEntry = DungeonProgressTracker.getActiveRouteEdits(dataEntry, step)
    return (recordEntry and recordEntry.pos) or step.pos
end

function ns.IsPrimaryRouteStep(step)
    return not step.optional and step.kind ~= "fork" and ns.IsRouteStepVisibleOnFloor(step)
end

function ns.IsBossEncounterStep(step)
    return step.kind == "boss" and not step.optional and ns.IsRouteStepVisibleOnFloor(step)
end

function ns.IsRouteStepVisibleOnFloor(step)
    if not step.faction then return true end
    local fn = UnitFactionGroup
    local fac = ns._playerFaction
    if fac == nil or ns._playerFactionFn ~= fn then
        ns._playerFactionFn = fn
        fac = ns.CoerceSafeString(ns.UnwrapSafeValue(fn, "player"))
        if fac and fac ~= "" then
            ns._playerFaction = fac
        else
            ns._playerFaction = nil
        end
    end
    return not fac or fac == step.faction
end
ns._defaultIsRouteStepVisibleOnFloor = ns.IsRouteStepVisibleOnFloor

function ns.ResolveRouteStepFloorSegment(dataEntry, i)
    local step = dataEntry.steps[i]
    if not ns.IsPrimaryRouteStep(step) or not step.pos then return nil end
    local origin = step.from
    if not origin then
        for subIndex = i - 1, 1, -1 do
            local stateFlag = dataEntry.steps[subIndex]
            if ns.IsPrimaryRouteStep(stateFlag) and stateFlag.pos then
                if stateFlag.page == step.page then origin = ns.ResolveRouteStepCoordinates(dataEntry, subIndex) end
                break
            end
        end
    end
    if not origin and dataEntry.start and dataEntry.start.page == step.page then
        local first = true
        for subIndex = 1, i - 1 do
            local stateFlag = dataEntry.steps[subIndex]
            if ns.IsPrimaryRouteStep(stateFlag) and stateFlag.pos then first = false; break end
        end
        if first then origin = dataEntry.start.pos end
    end
    if not origin then return nil end
    local recordEntry = DungeonProgressTracker.getActiveRouteEdits(dataEntry, step)
    local path = (recordEntry and recordEntry.path) or step.path or {}
    local pts = { origin }
    for _, anchorTarget in ipairs(path) do pts[#pts + 1] = anchorTarget end
    pts[#pts + 1] = ns.ResolveRouteStepCoordinates(dataEntry, i)
    return pts
end

local RUN_STALE_SEC = 30 * 60

function DungeonProgressTracker.stashWingProgress(anchorTarget)
    if type(anchorTarget) ~= "table" or not anchorTarget.key then return end
    local lastSeen = tonumber(anchorTarget.lastSeen) or 0
    if lastSeen <= 0 or (time() - lastSeen) > RUN_STALE_SEC then return end
    local hasAny = false
    if type(anchorTarget.done) == "table" then
        for _ in pairs(anchorTarget.done) do hasAny = true; break end
    end
    if not hasAny and not anchorTarget.zone then return end
    ns.char.wingProgress = type(ns.char.wingProgress) == "table" and ns.char.wingProgress or {}
    ns.char.wingProgress[anchorTarget.key] = {
        members = anchorTarget.members,
        done = anchorTarget.done or {},
        history = anchorTarget.history or {},
        zone = anchorTarget.zone,
        lastLoc = anchorTarget.lastLoc,
        lastSeen = lastSeen,
    }
end

function DungeonProgressTracker.restoreWingProgress(anchorTarget, dataEntry)
    local cache = type(ns.char.wingProgress) == "table" and ns.char.wingProgress[dataEntry.key] or nil
    if type(cache) ~= "table" then return false end
    local lastSeen = tonumber(cache.lastSeen) or 0
    if (time() - lastSeen) > RUN_STALE_SEC then
        ns.char.wingProgress[dataEntry.key] = nil
        return false
    end
    anchorTarget.key = dataEntry.key
    anchorTarget.members = cache.members
    anchorTarget.done = type(cache.done) == "table" and cache.done or {}
    anchorTarget.history = type(cache.history) == "table" and cache.history or {}
    anchorTarget.zone = cache.zone
    anchorTarget.lastLoc = cache.lastLoc
    anchorTarget.lastSeen = lastSeen
    ns.char.wingProgress[dataEntry.key] = nil
    local done, grandTotal = ns.ComputeDungeonProgressCounts(dataEntry)
    if grandTotal > 0 and done >= grandTotal then return false end
    return true
end

-- Raid lockouts: the game's own raid info decides which bosses count as killed.
local RECENT_KILL_SEC = 60
local recentKills = {}

function DungeonProgressTracker.raidLockFor(dataEntry)
    if not (dataEntry and dataEntry.raidSize and ns.char and type(ns.char.raidLocks) == "table") then return nil end
    local lock = ns.char.raidLocks[dataEntry.key]
    if type(lock) == "table" and type(lock.killed) == "table" and (tonumber(lock.resetAt) or 0) > time() then return lock end
    return nil
end

function ns.StepDoneTable(dataEntry)
    local anchorTarget = ns.char.progress
    if anchorTarget.key == dataEntry.key then return anchorTarget.done end
    local lock = dataEntry.raidSize and DungeonProgressTracker.raidLockFor(dataEntry)
    return lock and lock.killed or nil
end

-- The raid info answers a little late after a kill; until then the kill the player saw counts.
function DungeonProgressTracker.isRecentKill(dataEntry, step)
    return time() - (recentKills[dataEntry.key .. ":" .. step.id] or 0) <= RECENT_KILL_SEC
end

function DungeonProgressTracker.applyRaidLock(dataEntry)
    local anchorTarget = ns.char.progress
    local lock = DungeonProgressTracker.raidLockFor(dataEntry)
    if not lock or anchorTarget.key ~= dataEntry.key then return false end
    local changed = false
    if anchorTarget.lockID ~= nil and anchorTarget.lockID ~= lock.id then
        anchorTarget.members, anchorTarget.done, anchorTarget.history = nil, {}, {}
        anchorTarget.zone, anchorTarget.lastLoc = nil, nil
        changed = true
    end
    anchorTarget.lockID = lock.id
    anchorTarget.done = anchorTarget.done or {}
    anchorTarget.history = anchorTarget.history or {}
    local done, history = anchorTarget.done, anchorTarget.history
    for i, step in ipairs(dataEntry.steps) do
        local killed = lock.killed[step.id]
        if killed == true and not done[step.id] then
            done[step.id] = true
            history[#history + 1] = step.id
            if anchorTarget.members then anchorTarget.members[step.id] = nil end
            for before = i - 1, 1, -1 do
                local prior = dataEntry.steps[before]
                if prior.kind == "boss" then break end
                if prior.kind ~= "rare" and not prior.optional then done[prior.id] = true end
            end
            changed = true
        elseif killed == false and done[step.id] and not DungeonProgressTracker.isRecentKill(dataEntry, step) then
            done[step.id] = nil
            for hi = #history, 1, -1 do
                if history[hi] == step.id then table.remove(history, hi) end
            end
            changed = true
        end
    end
    return changed
end

function DungeonProgressTracker.readRaidLock(dataEntry, count)
    for index = 1, count do
        local name, id, reset, difficulty, locked, extended, _, _, _, _, encounters, _, _, map =
            ns.UnwrapSafeValue(GetSavedInstanceInfo, index)
        name, reset, map = ns.CoerceSafeString(name), ns.CoerceSafeNumber(reset), ns.CoerceSafeNumber(map)
        local ours
        if map then ours = DungeonProgressTracker.listHas(dataEntry.instanceIDs, map)
        else ours = DungeonProgressTracker.nameMatches(dataEntry, name) end
        if ours and reset and reset > 0 and (ns.IsTruthySafeValue(locked) or ns.IsTruthySafeValue(extended)) then
            local killed, any = {}, false
            local isComplete = type(C_RaidLocks) == "table" and C_RaidLocks.IsEncounterComplete
            for _, step in ipairs(dataEntry.steps) do
                if step.encounterID and type(isComplete) == "function" then
                    local complete = ns.UnwrapSafeValue(isComplete, map or dataEntry.instanceIDs[1], step.encounterID,
                        ns.CoerceSafeNumber(difficulty))
                    if ns.IsReadableValue(complete) then killed[step.id], any = complete == true, true end
                end
            end
            for e = 1, math.min(ns.CoerceSafeNumber(encounters) or 0, 50) do
                local bossName, _, dead = ns.UnwrapSafeValue(GetSavedInstanceEncounterInfo, index, e)
                local _, step = DungeonProgressTracker.stepByName(dataEntry, ns.CoerceSafeString(bossName))
                if step and step.kind == "boss" and ns.IsReadableValue(dead) then
                    killed[step.id], any = killed[step.id] == true or dead == true, true
                end
            end
            for _, step in ipairs(dataEntry.steps) do
                if killed[step.id] == false and DungeonProgressTracker.isRecentKill(dataEntry, step) then killed[step.id] = true end
            end
            return { id = ns.CoerceSafeNumber(id) or 0, resetAt = time() + reset, killed = killed }, any
        end
    end
end

function DungeonProgressTracker.syncRaidLocks()
    if not (ns.char and ns.char.progress and ns.Dungeons) then return end
    local count = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetNumSavedInstances))
    if not count then return end
    if type(ns.char.raidLocks) ~= "table" then ns.char.raidLocks = {} end
    local locks, changed = ns.char.raidLocks, false
    for _, dataEntry in ipairs(ns.Dungeons) do
        if dataEntry.raidSize then
            local old = locks[dataEntry.key]
            local lock, any = DungeonProgressTracker.readRaidLock(dataEntry, math.min(count, 200))
            if lock and not any and type(old) == "table" and old.id == lock.id then lock.killed = old.killed or {} end
            if (lock == nil) ~= (old == nil) then changed = true end
            if lock and type(old) == "table" and type(old.killed) == "table" then
                for _, step in ipairs(dataEntry.steps) do
                    if lock.killed[step.id] ~= old.killed[step.id] then changed = true; break end
                end
            end
            locks[dataEntry.key] = lock
            if DungeonProgressTracker.applyRaidLock(dataEntry) then changed = true end
        end
    end
    if changed and ns.RefreshAll then ns.RefreshAll() end
end

function DungeonProgressTracker.requestRaidLocks(delay)
    if type(RequestRaidInfo) ~= "function" then return end
    if delay and C_Timer and C_Timer.After then
        C_Timer.After(delay, function() pcall(RequestRaidInfo) end)
    else
        pcall(RequestRaidInfo)
    end
end

function DungeonProgressTracker.resolveProgress(dataEntry)
    local anchorTarget = ns.char.progress
    if anchorTarget.key ~= dataEntry.key then
        DungeonProgressTracker.stashWingProgress(anchorTarget)
        if not DungeonProgressTracker.restoreWingProgress(anchorTarget, dataEntry) then
            anchorTarget.key = dataEntry.key; anchorTarget.members = nil; anchorTarget.done = {}; anchorTarget.history = {}; anchorTarget.lastSeen = time()
        end
        anchorTarget.lockID = nil
        DungeonProgressTracker.applyRaidLock(dataEntry)
    end
    return anchorTarget
end

function ns.IsRouteStepCompleted(dataEntry, i)
    local doneTbl = ns.StepDoneTable(dataEntry)
    return doneTbl ~= nil and doneTbl[dataEntry.steps[i].id] == true
end
ns._defaultIsRouteStepCompleted = ns.IsRouteStepCompleted

function ns.ComputeDungeonProgressCounts(dataEntry)
    local steps = dataEntry.steps
    local doneTbl = ns.StepDoneTable(dataEntry)
    local visFn = ns.IsRouteStepVisibleOnFloor
    local fastVis = (visFn ~= nil and visFn == ns._defaultIsRouteStepVisibleOnFloor)
    local doneFn = ns.IsRouteStepCompleted
    local fastDone = (doneFn ~= nil and doneFn == ns._defaultIsRouteStepCompleted)
    local grandTotal, done = 0, 0
    for i = 1, #steps do
        local step = steps[i]
        if step.kind == "boss" and not step.optional then
            local vis = (fastVis and not step.faction) or visFn(step)
            if vis then
                grandTotal = grandTotal + 1
                if (fastDone and (doneTbl ~= nil and doneTbl[step.id] == true)) or (not fastDone and doneFn(dataEntry, i)) then
                    done = done + 1
                end
            end
        end
    end
    return done, grandTotal
end

local KIND_ICON = {
    npc    = "Interface\\GossipFrame\\GossipGossipIcon",
    rare   = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1",
    object = "Interface\\GossipFrame\\AvailableQuestIcon",
    task   = "Interface\\GossipFrame\\AvailableQuestIcon",
}
function ns.ResolveStepCategoryIcon(step) return KIND_ICON[step.kind] end

function ns.ResolveBossEncounterOrderIndex(dataEntry, i)
    if dataEntry.steps[i].kind ~= "boss" then return nil end
    local nodeEntry = 0
    for subIndex = 1, i do
        local stateFlag = dataEntry.steps[subIndex]
        if stateFlag.kind == "boss" and ns.IsRouteStepVisibleOnFloor(stateFlag) then nodeEntry = nodeEntry + 1 end
    end
    return nodeEntry
end

function ns.FormatRouteStepBadgeTag(dataEntry, i, size)
    local buttonWidget = ns.ResolveBossEncounterOrderIndex(dataEntry, i)
    if buttonWidget then return tostring(buttonWidget) end
    size = size or 14

    if dataEntry.steps[i].kind == "rare" and ns.SKULL_TEXTURE then
        local c = ns.SKULL_COLOR["skull-silver"]
        return ("|T%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t"):format(ns.SKULL_TEXTURE, size, size, c[1] * 255, c[2] * 255, c[3] * 255)
    end
    local atlas = ({ npc = "QuestRepeatableTurnin", object = "VignetteLoot", task = "QuestNormal" })[dataEntry.steps[i].kind]
    if atlas and C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
        if ok and info then return "|A:" .. atlas .. ":" .. size .. ":" .. size .. "|a" end
    end
    local icVal = KIND_ICON[dataEntry.steps[i].kind]
    return icVal and ("|T" .. icVal .. ":" .. size .. ":" .. size .. "|t") or "-"
end

function ns.BossMembers(d, i)
    local step = d.steps[i]
    if not step.requireAll then return end
    local p = ns.char.progress
    local complete = ns.IsRouteStepCompleted(d, i)
    local seen = p.key == d.key and p.members and p.members[step.id]
    local count, remaining = 0, {}
    for _, id in ipairs(step.npc) do
        if complete or (seen and seen[id]) then count = count + 1
        else remaining[#remaining + 1] = ns.GetLocalizedText(ns.DungeonMemberNames[id]) or tostring(id) end
    end
    return count .. "/" .. #step.npc, remaining
end

function ns.ResolveRouteStepDisplayTitle(dataEntry, i)
    local buttonWidget = ns.ResolveBossEncounterOrderIndex(dataEntry, i)
    local name = ns.GetLocalizedText(dataEntry.steps[i].name)
    if not name or name == "" then name = UNKNOWN or "?" end
    local progress = ns.BossMembers(dataEntry, i)
    if progress then name = name .. "  " .. progress end
    if buttonWidget then return buttonWidget .. ". " .. name end
    return ns.FormatRouteStepBadgeTag(dataEntry, i) .. " " .. name
end

local math_sqrt, math_abs, next = math.sqrt, math.abs, next
local NEXT_POW2 = {}
for _nb = 0, 25 do NEXT_POW2[_nb + 1] = 2 ^ _nb end
local nextStepCache = {}

function DungeonProgressTracker.resolveLastDoneMain(dataEntry)
    local steps = dataEntry.steps
    local doneTbl = ns.StepDoneTable(dataEntry)
    local doneFn = ns.IsRouteStepCompleted
    local fastDone = (doneFn ~= nil and doneFn == ns._defaultIsRouteStepCompleted)
    if fastDone and not doneTbl then return 0 end
    local visFn = ns.IsRouteStepVisibleOnFloor
    local fastVis = (visFn ~= nil and visFn == ns._defaultIsRouteStepVisibleOnFloor)
    for i = #steps, 1, -1 do
        local step = steps[i]
        if not step.optional and step.kind ~= "fork" then
            local vis = (fastVis and not step.faction) or visFn(step)
            if vis then
                local isDone
                if fastDone then
                    isDone = doneTbl[step.id] == true
                else
                    isDone = doneFn(dataEntry, i)
                end
                if isDone then return i end
            end
        end
    end
    return 0
end

function ns.IsRouteStepSkipped(dataEntry, i)
    local step = dataEntry.steps[i]
    return ns.IsPrimaryRouteStep(step) and not ns.IsRouteStepCompleted(dataEntry, i) and i < DungeonProgressTracker.resolveLastDoneMain(dataEntry)
end

function DungeonProgressTracker.resolveSpotOf(dataEntry, i)
    local step = dataEntry.steps[i]
    local bliz = dataEntry.bliz
    local greenVal = bliz and bliz.steps and bliz.steps[step.id]
    if greenVal then return greenVal.page, greenVal.pos end
    if step.pos then return step.page, step.pos end
end

function DungeonProgressTracker.resolveHereIndex(dataEntry)
    local anchorTarget = ns.char.progress
    if anchorTarget.key == dataEntry.key and anchorTarget.history then
        local hist = anchorTarget.history
        local histLen = #hist
        if histLen > 0 then
            local doneTbl = anchorTarget.done
            local steps = dataEntry.steps
            local byId = dataEntry.stepIndexById
            if not byId then
                byId = {}
                for i = 1, #steps do byId[steps[i].id] = i end
                dataEntry.stepIndexById = byId
            end
            local blizSteps = dataEntry.bliz and dataEntry.bliz.steps
            for entryKey = histLen, 1, -1 do
                local entityID = hist[entryKey]
                if doneTbl[entityID] then
                    local idx = byId[entityID]
                    if idx then
                        local st = steps[idx]
                        local bs = blizSteps and blizSteps[entityID]
                        local pg
                        if bs then pg = bs.page
                        elseif st.pos then pg = st.page end
                        if pg then return idx end
                    end
                end
            end
        end
    end
    local last = DungeonProgressTracker.resolveLastDoneMain(dataEntry)
    return last > 0 and last or nil
end

local SKIPPED_WEIGHT = 2.5
local OTHER_AREA = 1e6

function ns.ResolveNextIncompleteStep(dataEntry)
    if not dataEntry then return end
    local steps = dataEntry.steps
    local nSteps = #steps
    if nSteps == 0 then return end
    local anchorTarget = ns.char.progress
    local sameKey = anchorTarget.key == dataEntry.key
    local doneTbl = ns.StepDoneTable(dataEntry)
    local visFn = ns.IsRouteStepVisibleOnFloor
    local fastVis = (visFn ~= nil and visFn == ns._defaultIsRouteStepVisibleOnFloor)
    local doneFn = ns.IsRouteStepCompleted
    local fastDone = (doneFn ~= nil and doneFn == ns._defaultIsRouteStepCompleted)

    if fastDone and (not doneTbl or next(doneTbl) == nil) then
        for i = 1, nSteps do
            local step = steps[i]
            if not step.optional and step.kind ~= "fork" then
                if (fastVis and not step.faction) or visFn(step) then
                    return i
                end
            end
        end
        return
    end

    local blizSteps = dataEntry.bliz and dataEntry.bliz.steps
    local histHere, histPg, histPos
    local hist = sameKey and anchorTarget.history
    if hist and doneTbl then
        local histLen = #hist
        if histLen > 0 then
            local byId = dataEntry.stepIndexById
            if not byId then
                byId = {}
                for i = 1, nSteps do byId[steps[i].id] = i end
                dataEntry.stepIndexById = byId
            end
            for hi = histLen, 1, -1 do
                local entityID = hist[hi]
                if doneTbl[entityID] then
                    local idx = byId[entityID]
                    if idx then
                        local st = steps[idx]
                        local bs = blizSteps and blizSteps[entityID]
                        local pg, pos
                        if bs then pg, pos = bs.page, bs.pos
                        elseif st.pos then pg, pos = st.page, st.pos end
                        if pg then
                            histHere, histPg, histPos = idx, pg, pos
                            break
                        end
                    end
                end
            end
        end
    end

    -- Exact zero-allocation bitmask memoization for <=52 steps (catches direct done/history mutations)
    local canCache = fastVis and fastDone and nSteps <= 52 and doneTbl ~= nil
    local doneLo, doneHi = 0, 0
    if canCache then
        local lim1 = nSteps < 26 and nSteps or 26
        for i = 1, lim1 do
            if doneTbl[steps[i].id] == true then doneLo = doneLo + NEXT_POW2[i] end
        end
        if nSteps > 26 then
            for i = 27, nSteps do
                if doneTbl[steps[i].id] == true then doneHi = doneHi + NEXT_POW2[i - 26] end
            end
        end
        if nextStepCache.d == dataEntry and nextStepCache.nSteps == nSteps
            and nextStepCache.lo == doneLo and nextStepCache.hi == doneHi
            and nextStepCache.histHere == histHere and nextStepCache.histPg == histPg and nextStepCache.histPos == histPos
            and nextStepCache.blizSteps == blizSteps
            and (not nextStepCache.hasFaction or (ns._playerFaction ~= nil and nextStepCache.fac == ns._playerFaction and nextStepCache.facFn == UnitFactionGroup)) then
            return nextStepCache.result
        end
    end

    local grandTotal, doneCount, furthest, firstIncomplete = 0, 0, 0, nil
    local hasFaction = false
    for i = 1, nSteps do
        local step = steps[i]
        if not step.optional then
            if step.faction then hasFaction = true end
            local vis = (fastVis and not step.faction) or visFn(step)
            if vis then
                local isDone
                if fastDone then
                    isDone = doneTbl ~= nil and doneTbl[step.id] == true
                else
                    isDone = doneFn(dataEntry, i)
                end
                if step.kind == "boss" then
                    grandTotal = grandTotal + 1
                    if isDone then doneCount = doneCount + 1 end
                end
                if step.kind ~= "fork" then
                    if isDone then
                        furthest = i
                    elseif not firstIncomplete then
                        firstIncomplete = i
                    end
                end
            end
        end
    end

    local best
    if not (grandTotal > 0 and doneCount >= grandTotal) and firstIncomplete then
        local here, hpVal, hpos = histHere, histPg, histPos
        if not here and furthest > 0 then
            here = furthest
            local st = steps[here]
            local bs = blizSteps and blizSteps[st.id]
            if bs then hpVal, hpos = bs.page, bs.pos
            elseif st.pos then hpVal, hpos = st.page, st.pos end
        end
        if not hpos then
            best = firstIncomplete
        else
            local hx, hy = hpos[1], hpos[2]
            local bestScore
            for i = firstIncomplete, nSteps do
                local step = steps[i]
                if not step.optional and step.kind ~= "fork" then
                    local vis = (fastVis and not step.faction) or visFn(step)
                    if vis then
                        local isDone
                        if fastDone then
                            isDone = doneTbl ~= nil and doneTbl[step.id] == true
                        else
                            isDone = doneFn(dataEntry, i)
                        end
                        if not isDone then
                            local bs = blizSteps and blizSteps[step.id]
                            local pgVal, coordPos
                            if bs then pgVal, coordPos = bs.page, bs.pos
                            elseif step.pos then pgVal, coordPos = step.page, step.pos end
                            local score
                            if coordPos and pgVal == hpVal then
                                local dxVal, dyVal = coordPos[1] - hx, coordPos[2] - hy
                                score = math_sqrt(dxVal * dxVal + dyVal * dyVal)
                            else
                                score = OTHER_AREA + math_abs(i - here)
                            end
                            if i < furthest then score = score * SKIPPED_WEIGHT end
                            if not bestScore or score < bestScore then best, bestScore = i, score end
                        end
                    end
                end
            end
        end
    end

    if canCache and (not hasFaction or ns._playerFaction ~= nil) then
        nextStepCache.d = dataEntry
        nextStepCache.nSteps = nSteps
        nextStepCache.lo = doneLo
        nextStepCache.hi = doneHi
        nextStepCache.histHere = histHere
        nextStepCache.histPg = histPg
        nextStepCache.histPos = histPos
        nextStepCache.blizSteps = blizSteps
        nextStepCache.hasFaction = hasFaction
        nextStepCache.fac = ns._playerFaction
        nextStepCache.facFn = UnitFactionGroup
        nextStepCache.result = best
    end
    return best
end

function DungeonProgressTracker.isRunHeldByOther(dataEntry)
    local p = ns.char.progress
    if p.key == nil or p.key == dataEntry.key then return false end
    if unitState.current then return unitState.current ~= dataEntry end
    if not next(p.done or {}) and not next(p.members or {}) then return false end

    local held = ns.DungeonByKey and ns.DungeonByKey[p.key]
    if not held then return false end
    local done, grandTotal = ns.ComputeDungeonProgressCounts(held)
    if grandTotal > 0 and done >= grandTotal then return false end
    return (time() - (p.lastSeen or 0)) <= 30 * 60
end

function ns.SetRouteStepCompleted(dataEntry, i, value, auto)
    if not auto and DungeonProgressTracker.isRunHeldByOther(dataEntry) then ns.Print(L.BROWSE_ONLY); return end
    local anchorTarget = DungeonProgressTracker.resolveProgress(dataEntry)
    local step = dataEntry.steps[i]
    if (anchorTarget.done[step.id] == true) == (value and true or false) then return end
    local prevDone, requiredTotal = ns.ComputeDungeonProgressCounts(dataEntry)
    if anchorTarget.members then anchorTarget.members[step.id] = nil end
    anchorTarget.done[step.id] = value and true or nil
    anchorTarget.lastSeen = time()
    if value then
        anchorTarget.history = anchorTarget.history or {}
        anchorTarget.history[#anchorTarget.history + 1] = step.id
    elseif anchorTarget.history then
        for hi = #anchorTarget.history, 1, -1 do
            if anchorTarget.history[hi] == step.id then
                table.remove(anchorTarget.history, hi)
            end
        end
    end
    if value then
        if auto then
            recentKills[dataEntry.key .. ":" .. step.id] = time()
            if ns.NoteRunKill then ns.NoteRunKill(dataEntry, step) end
            if dataEntry.raidSize then
                local lock = DungeonProgressTracker.raidLockFor(dataEntry)
                if lock then lock.killed[step.id] = true end
                DungeonProgressTracker.requestRaidLocks(3)
            end
        end

        if step.kind == "boss" then
            for subIndex = i - 1, 1, -1 do
                local stateFlag = dataEntry.steps[subIndex]
                if stateFlag.kind == "boss" then break end
                if stateFlag.kind ~= "rare" and not stateFlag.optional then anchorTarget.done[stateFlag.id] = true end
            end
        end

        local picked = unitState.selected and dataEntry == unitState.viewed and dataEntry.steps[unitState.selected]
        if picked and anchorTarget.done[picked.id] then unitState.selected = nil end
        if auto then
            if dataEntry == unitState.current and ns.LearnFloor then ns.LearnFloor(dataEntry, i) end
            local newDone, grandTotal = ns.ComputeDungeonProgressCounts(dataEntry)
            requiredTotal = grandTotal or requiredTotal
            ns.Print(L.KILLED:format(translationHelper(step.name), newDone, requiredTotal))
            if requiredTotal > 0 and prevDone < requiredTotal and newDone >= requiredTotal then
                ns.Print("|cff55ff55" .. L.DONE_ALL .. "|r")
            end
            if ns.ForeverCompanion and ns.ForeverCompanion.CheckFinalBossUnlock then
                pcall(ns.ForeverCompanion.CheckFinalBossUnlock, dataEntry, i)
            end
        end
        if dataEntry == unitState.current and ns.PlayerLocation and ns.PlayerLocation.onStepCompleted then
            ns.PlayerLocation.onStepCompleted(dataEntry, i)
        end
    end
    ns.RefreshAll()
end

function ns.ResetProgress(dataEntry)
    dataEntry = dataEntry or unitState.current or unitState.viewed
    if not dataEntry then return end
    local anchorTarget = ns.char.progress
    if type(ns.char.wingProgress) == "table" then
        ns.char.wingProgress[dataEntry.key] = nil
    end

    if anchorTarget.key == dataEntry.key then
        anchorTarget.members = nil; anchorTarget.done = {}; anchorTarget.history = {}; anchorTarget.zone = nil; anchorTarget.lastLoc = nil; anchorTarget.lastSeen = time()
        unitState.rareSeen = {}
        DungeonProgressTracker.applyRaidLock(dataEntry)
        if dataEntry == unitState.current and ns.PlayerLocation and ns.PlayerLocation.reset then
            ns.PlayerLocation.reset(dataEntry)
        end
        ns.Print(L.RESET_DONE)
    end
    ns.RefreshAll()
end

function ns.CompleteNextRouteStep()
    local dataEntry = unitState.current or unitState.viewed
    local i = ns.ResolveNextIncompleteStep(dataEntry)
    if i then ns.SetRouteStepCompleted(dataEntry, i, true) end
end

function ns.UndoLastCompletedStep()
    local dataEntry = unitState.current or unitState.viewed
    if not dataEntry then return end
    local anchorTarget = ns.char.progress
    if anchorTarget.key == dataEntry.key and anchorTarget.history then
        while #anchorTarget.history > 0 do
            local entityID = table.remove(anchorTarget.history)
            for i, step in ipairs(dataEntry.steps) do
                if step.id == entityID and ns.IsRouteStepCompleted(dataEntry, i) then ns.SetRouteStepCompleted(dataEntry, i, false); return end
            end
        end
    end
    for i = #dataEntry.steps, 1, -1 do
        if ns.IsRouteStepCompleted(dataEntry, i) then ns.SetRouteStepCompleted(dataEntry, i, false); return end
    end
end

function DungeonProgressTracker.listHas(list, value)
    if not list or not value then return false end
    for _, entryValue in ipairs(list) do if entryValue == value then return true end end
    return false
end

function DungeonProgressTracker.nameMatches(dataEntry, name)
    if not name or not dataEntry.nameMatch then return false end
    for _, frag in ipairs(dataEntry.nameMatch) do
        if name:find(frag, 1, true) then return true end
    end
    return false
end

function ns.MapScan()
    ns.Print(L.FLOW_ONLY)
end

function ns.InstanceInfo()
    local name, itype, _, _, _, _, _, itemIDVal = ns.UnwrapSafeValue(GetInstanceInfo)
    return ns.CoerceSafeString(name), ns.CoerceSafeString(itype), ns.CoerceSafeNumber(itemIDVal)
end

function ns.DungeonCandidates()
    local name, itype, itemIDVal = ns.InstanceInfo()
    if not itype or itype == "none" then return {}, name, nil end
    local byID, byName = {}, {}
    for _, dataEntry in ipairs(ns.Dungeons) do
        if DungeonProgressTracker.listHas(dataEntry.instanceIDs, itemIDVal) then byID[#byID + 1] = dataEntry end
        if DungeonProgressTracker.nameMatches(dataEntry, name) then byName[#byName + 1] = dataEntry end
    end
    return #byID > 0 and byID or byName, name, itemIDVal or name
end

function DungeonProgressTracker.resolveWingFromZone(list, zone)
    zone = ns.Normalize(zone)
    if not zone or zone == "" then return end
    local floorAreas = ns.FloorAreas
    local match
    for _, dataEntry in ipairs(list) do
        local found = false
        for _, text in ipairs(ns.AllLocalizedTexts(dataEntry.name)) do
            if ns.Normalize(text) == zone then found = true; break end
        end
        if not found then
            for _, alias in ipairs(dataEntry.subzones or {}) do
                if ns.Normalize(alias) == zone then found = true; break end
            end
        end
        if not found and type(floorAreas) == "table" and type(floorAreas[dataEntry.key]) == "table" then
            for _, aliases in pairs(floorAreas[dataEntry.key]) do
                if type(aliases) == "table" then
                    for _, alias in ipairs(aliases) do
                        if ns.Normalize(alias) == zone then found = true; break end
                    end
                end
                if found then break end
            end
        end
        if found then
            if match then return end
            match = dataEntry
        end
    end
    return match
end

function ns.DetectDungeon()
    local list, name, scope = ns.DungeonCandidates()
    if unitState.detectInstanceScope ~= scope then
        unitState.detectInstanceScope = scope
        unitState.detectedWing, unitState.wingOverride = nil, nil
    end
    unitState.detectionPending = nil
    if #list <= 1 then return list[1] end
    if unitState.wingOverride and DungeonProgressTracker.listHas(list, unitState.wingOverride) then return unitState.wingOverride end

    for _, api in ipairs({ "GetSubZoneText", "GetMinimapZoneText", "GetZoneText" }) do
        local dataEntry = DungeonProgressTracker.resolveWingFromZone(list, ns.CoerceSafeString(ns.UnwrapSafeValue(_G[api])))
        if dataEntry then unitState.detectedWing = dataEntry; return dataEntry end
    end
    local named
    for _, dataEntry in ipairs(list) do
        if DungeonProgressTracker.nameMatches(dataEntry, name) then
            if named then named = nil; break end
            named = dataEntry
        end
    end
    if named then unitState.detectedWing = named; return named end

    if unitState.detectedWing and DungeonProgressTracker.listHas(list, unitState.detectedWing) then return unitState.detectedWing end
    if ns.char and type(ns.char.progress) == "table" and ns.char.progress.key
        and (time() - (tonumber(ns.char.progress.lastSeen) or 0)) <= RUN_STALE_SEC then
        for _, dataEntry in ipairs(list) do
            if dataEntry.key == ns.char.progress.key then
                unitState.detectedWing = dataEntry
                return dataEntry
            end
        end
    end
    if ns.ForeverCompanion and ns.ForeverCompanion.DetectScarletWing then
        local smWing = ns.ForeverCompanion.DetectScarletWing(list)
        if smWing then unitState.detectedWing = smWing; return smWing end
    end
    unitState.detectionPending = list
    return nil
end

function ns.SelectDungeon(dataEntry)
    local list, _, scope = ns.DungeonCandidates()
    unitState.page, unitState.pageManual = nil, false
    if #list > 1 and DungeonProgressTracker.listHas(list, dataEntry) then
        if ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then ns.IndoorGPS.StopWingProbe() end
        unitState.detectInstanceScope = scope
        unitState.wingOverride = dataEntry
        ns.UpdateLocation()
        unitState.viewed, unitState.selected, unitState.cardTrash = dataEntry, nil, nil
        if ns.ShowMap then ns.ShowMap(dataEntry) end
        ns.Print(L.WING_MANUAL:format(translationHelper(dataEntry.name)))
    else
        unitState.viewed, unitState.selected, unitState.cardTrash = dataEntry, nil, nil
        if ns.ShowMap then ns.ShowMap(dataEntry) end
    end
end

local Location = ns.PlayerLocation or {}
ns.PlayerLocation = Location
do
    local function noopLoc() end
    Location.enabled = Location.enabled or function() return false end
    Location.reset = Location.reset or noopLoc
    Location.boss = Location.boss or noopLoc
    Location.nameplate = Location.nameplate or noopLoc
    Location.targetChanged = Location.targetChanged or noopLoc
    Location.looted = Location.looted or noopLoc
    Location.moving = Location.moving or noopLoc
    Location.stopped = Location.stopped or noopLoc
    Location.lifeChanged = Location.lifeChanged or noopLoc
end

local function syncLastSeenTicker(active)
    if active then
        if not lastSeenTicker and C_Timer and C_Timer.NewTicker then
            lastSeenTicker = C_Timer.NewTicker(30, function()
                if unitState.current and ns.char and ns.char.progress then
                    ns.char.progress.lastSeen = time()
                end
            end)
        end
    elseif lastSeenTicker then
        if lastSeenTicker.Cancel then pcall(lastSeenTicker.Cancel, lastSeenTicker) end
        lastSeenTicker = nil
    end
end

function DungeonProgressTracker.enterDungeon(dataEntry)
    local anchorTarget = ns.char.progress
    local restored = false
    if anchorTarget.key ~= dataEntry.key then
        DungeonProgressTracker.stashWingProgress(anchorTarget)
        restored = DungeonProgressTracker.restoreWingProgress(anchorTarget, dataEntry)
        anchorTarget.lockID = nil
    end
    -- A raid keeps its kills until the lock runs out, however long the player was away.
    local held = DungeonProgressTracker.raidLockFor(dataEntry)
    local expired = anchorTarget.lockID ~= nil and not held
    local stale = (time() - (anchorTarget.lastSeen or 0)) > RUN_STALE_SEC
    local finished = false
    if anchorTarget.key == dataEntry.key then
        local done, grandTotal = ns.ComputeDungeonProgressCounts(dataEntry)
        finished = grandTotal > 0 and done >= grandTotal
    end
    if not restored and (anchorTarget.key ~= dataEntry.key or expired or ((stale or finished) and not held)) then
        anchorTarget.key = dataEntry.key; anchorTarget.members = nil; anchorTarget.done = {}; anchorTarget.history = {}; anchorTarget.zone = nil; anchorTarget.lastLoc = nil
        anchorTarget.lockID = nil
        unitState.rareSeen = {}
        if not held then ns.Print(L.NEW_RUN:format(translationHelper(dataEntry.name))) end
    end
    DungeonProgressTracker.applyRaidLock(dataEntry)
    if dataEntry.raidSize then DungeonProgressTracker.requestRaidLocks() end
    anchorTarget.lastSeen = time()
    unitState.current = dataEntry
    unitState.viewed = dataEntry
    unitState.selected = nil
    unitState.targetStep = nil
    unitState.page, unitState.pageManual = nil, false
    unitState.area = nil
    unitState.areaRaw = nil
    unitState.areaChanged = true
    DungeonProgressTracker.seedDamageMeterSessions()
    if Location.enter then Location.enter(dataEntry) else Location.reset() end
    syncLastSeenTicker(true)
    if ns.StopEntranceIfInside then ns.StopEntranceIfInside() end
    if ns.db.autoOpen and ns.ShowMap then ns.ShowMap(dataEntry, true) end
end

function DungeonProgressTracker.leaveDungeon()
    syncLastSeenTicker(false)
    ns.char.progress.lastSeen = time()
    if ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then ns.IndoorGPS.StopWingProbe() end
    if Location.leave then Location.leave() else Location.reset() end
    unitState.current = nil
    unitState.targetStep = nil
    unitState.area = nil
    unitState.areaRaw = nil
    if ns.HideMapIfAuto then ns.HideMapIfAuto() end
end

function DungeonProgressTracker.hasMainDungeonZone(dataEntry, z)
    if not z or z == "" then return true end
    if z == ns.Normalize(ns.CoerceSafeString(ns.UnwrapSafeValue(GetRealZoneText))) then return true end
    if z == ns.Normalize(ns.CoerceSafeString(ns.UnwrapSafeValue(GetZoneText))) then return true end
    local instName = ns.InstanceInfo()
    if z == ns.Normalize(instName) then return true end
    if dataEntry then
        for _, text in ipairs(ns.AllLocalizedTexts(dataEntry.name)) do
            if z == ns.Normalize(text) then return true end
        end
        for _, nmVal in ipairs(dataEntry.nameMatch or {}) do
            if z == ns.Normalize(nmVal) then return true end
        end
    end
    return false
end
ns.IsMainDungeonZone = DungeonProgressTracker.hasMainDungeonZone

function DungeonProgressTracker.refreshArea()
    local rawSub = ns.CoerceSafeString(ns.UnwrapSafeValue(GetSubZoneText))
    local z = ns.Normalize(rawSub)
    if not z or z == "" then
        rawSub = ns.CoerceSafeString(ns.UnwrapSafeValue(GetMinimapZoneText))
        z = ns.Normalize(rawSub)
    end
    if DungeonProgressTracker.hasMainDungeonZone(unitState.current, z) then
        z = nil
        rawSub = nil
    end
    local cleanRaw = (type(rawSub) == "string" and rawSub ~= "") and rawSub or nil
    if z ~= unitState.area or cleanRaw ~= unitState.areaRaw then
        local areaChanged = (z ~= unitState.area)
        unitState.area = z
        unitState.areaRaw = cleanRaw
        if areaChanged then
            if z then unitState.areaChanged = true end
            if Location.onSubZoneChanged then
                Location.onSubZoneChanged(unitState.current, z)
            else
                Location.reset()
            end
        end
    end
end

function ns.UpdateLocation()
    local previousPending = unitState.detectionPending
    local dataEntry = ns.DetectDungeon()
    if dataEntry ~= unitState.current then
        if unitState.current and not dataEntry then DungeonProgressTracker.leaveDungeon()
        elseif dataEntry then DungeonProgressTracker.enterDungeon(dataEntry) end
        if ns.UpdateFieldMapKey then pcall(ns.UpdateFieldMapKey) end
    end
    if unitState.detectionPending then
        unitState.warnedUnknown = nil
        if not previousPending then
            ns.Print(L.WING_PENDING)
            if ns.db.autoOpen and ns.ShowWingPicker then ns.ShowWingPicker(unitState.detectionPending) end
        end
        if ns.IsPlayerLocEnabled() and ns.IndoorGPS and ns.IndoorGPS.StartWingProbe then
            local pendingScope = unitState.detectInstanceScope
            local candidates = unitState.detectionPending
            ns.IndoorGPS.StartWingProbe(candidates, function(matchedKey)
                if not unitState.detectionPending or unitState.detectInstanceScope ~= pendingScope then
                    return
                end
                local matchedEntry
                for _, cand in ipairs(unitState.detectionPending) do
                    if cand and cand.key == matchedKey then
                        matchedEntry = cand
                        break
                    end
                end
                if not matchedEntry and ns.DungeonByKey then
                    matchedEntry = ns.DungeonByKey[matchedKey]
                end
                if not matchedEntry then return end
                unitState.detectedWing = matchedEntry
                unitState.detectionPending = nil
                if ns.HideWingPicker then ns.HideWingPicker() end
                ns.UpdateLocation()
                local label = translationHelper(matchedEntry.name)
                if not label or label == "" then label = matchedKey end
                ns.Print((L.WING_AUTO_DETECTED or "Detected wing automatically: %s"):format(label))
            end)
        elseif ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then
            ns.IndoorGPS.StopWingProbe()
        end
    elseif not dataEntry then
        if ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then ns.IndoorGPS.StopWingProbe() end
        if ns.HideWingPicker then ns.HideWingPicker() end
        local _, itype = ns.InstanceInfo()
        if itype == "party" and not unitState.warnedUnknown then
            unitState.warnedUnknown = true
            ns.Print(L.NOT_SUPPORTED)
        end
    else
        if ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then ns.IndoorGPS.StopWingProbe() end
        if ns.HideWingPicker then ns.HideWingPicker() end
        unitState.warnedUnknown = nil
        DungeonProgressTracker.refreshArea()
    end
    ns.RefreshAll()
end

local resetPattern
function DungeonProgressTracker.resetPatternEntry()
    if resetPattern ~= nil then return resetPattern end
    resetPattern = false
    local greenVal = ns.CoerceSafeString(INSTANCE_RESET_SUCCESS)
    if greenVal then
        greenVal = greenVal:gsub("|1[^;]*;[^;]*;", "\1")
        greenVal = greenVal:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
        greenVal = greenVal:gsub("%%%%s", "(.+)"):gsub("\1", ".-")
        resetPattern = "^" .. greenVal .. "$"
    end
    return resetPattern
end

function DungeonProgressTracker.resolveDungeonsInText(text)
    local found = {}
    for _, dataEntry in ipairs(ns.Dungeons) do
        local names = ns.AllLocalizedTexts(dataEntry.name)
        for _, nodeEntry in ipairs(dataEntry.resetNames or {}) do names[#names + 1] = nodeEntry end
        for _, nodeEntry in ipairs(names) do
            if nodeEntry and text:find(nodeEntry, 1, true) then found[#found + 1] = dataEntry; break end
        end
    end
    return found
end

function DungeonProgressTracker.onSystemMessage(msg)
    msg = ns.CoerceSafeString(msg)
    if not msg then return end
    local list
    local pat = DungeonProgressTracker.resetPatternEntry()
    if pat then
        local name = msg:match(pat)
        if name then list = DungeonProgressTracker.resolveDungeonsInText(name) end
    elseif msg:find("초기화되었습니다", 1, true) or msg:find("has been reset", 1, true) then
        list = DungeonProgressTracker.resolveDungeonsInText(msg)
    end
    if not list or #list == 0 then return end
    local anchorTarget = ns.char.progress
    for _, dataEntry in ipairs(list) do
        if type(ns.char.wingProgress) == "table" then
            ns.char.wingProgress[dataEntry.key] = nil
        end
        if anchorTarget.key == dataEntry.key and not DungeonProgressTracker.raidLockFor(dataEntry) then
            anchorTarget.members = nil
            anchorTarget.done = {}
            anchorTarget.history = {}
            anchorTarget.zone = nil
            anchorTarget.lastLoc = nil
            anchorTarget.lastSeen = 0
            unitState.rareSeen = {}
            if Location.reset then Location.reset(unitState.current) end
        end
    end
    DungeonProgressTracker.seedDamageMeterSessions()
    if ns.InstanceCap and ns.InstanceCap.MarkReset then ns.InstanceCap.MarkReset() end
    ns.Print(L.RESET_SEEN:format(translationHelper(list[1].name)))
    ns.RefreshAll()
end

function DungeonProgressTracker.stepByNpc(dataEntry, npc)
    if not dataEntry or not npc then return end
    local npcMap = dataEntry._npcStepIndex
    if not npcMap then
        npcMap = {}
        for i, step in ipairs(dataEntry.steps) do
            if step.npc then
                for _, entityID in ipairs(step.npc) do
                    if npcMap[entityID] == nil then npcMap[entityID] = i end
                end
            end
        end
        dataEntry._npcStepIndex = npcMap
    end
    local idx = npcMap[npc]
    if idx then return idx, dataEntry.steps[idx] end
end
ns.StepByNpc = DungeonProgressTracker.stepByNpc

function DungeonProgressTracker.stepByName(dataEntry, name)
    local nodeEntry = ns.Normalize(name)
    if not dataEntry or not nodeEntry then return end
    local nameMap = dataEntry._nameStepIndex
    if not nameMap then
        nameMap = {}
        for i, step in ipairs(dataEntry.steps) do
            for _, alias in ipairs(step.aliases or {}) do
                local na = ns.Normalize(alias)
                if na and nameMap[na] == nil then nameMap[na] = i end
            end
            for _, entryValue in pairs(step.name) do
                local nv = ns.Normalize(entryValue)
                if nv and nameMap[nv] == nil then nameMap[nv] = i end
            end
        end
        dataEntry._nameStepIndex = nameMap
    end
    local idx = nameMap[nodeEntry]
    if idx then return idx, dataEntry.steps[idx] end
end

function DungeonProgressTracker.recordBossKillStep(npc, name)
    local dataEntry = unitState.current
    local i, step = DungeonProgressTracker.stepByNpc(dataEntry, npc)
    if not i and name then i, step = DungeonProgressTracker.stepByName(dataEntry, name) end
    if not i or (step.kind ~= "boss" and step.kind ~= "rare") or ns.IsRouteStepCompleted(dataEntry, i) then return end
    if not ns.IsFinishingActor(step, npc, name) then return end
    if step.requireAll then
        if not DungeonProgressTracker.listHas(step.npc, npc) then return end
        local p = DungeonProgressTracker.resolveProgress(dataEntry)
        p.members = p.members or {}
        local seen = p.members[step.id] or {}
        if seen[npc] then return end
        p.members[step.id], seen[npc] = seen, true
        for _, id in ipairs(step.npc) do
            if not seen[id] then ns.RefreshAll(); return end
        end
    end
    ns.SetRouteStepCompleted(dataEntry, i, true, true)
end

function DungeonProgressTracker.verifyUnitDeath(unit)
    if not unitState.current then return end
    if not ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDead, unit)) then return end
    DungeonProgressTracker.recordBossKillStep(ns.UnitNpcID(unit), ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, unit)))
end

function DungeonProgressTracker.noteInstance(unit)
    local dataEntry = unitState.current
    if not dataEntry then return end

    if not ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitCanAttack, "player", unit)) then return end
    local guid = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitGUID, unit))
    local map = guid and tonumber(guid:match("^%a+%-%d+%-%d+%-(%d+)%-%d+%-"))
    local _, _, itemIDVal = ns.InstanceInfo()
    if not map or not itemIDVal or map ~= itemIDVal then return end
    local zone = ns.InstanceUIDFromGUID(guid)
    if not zone then return end
    local anchorTarget = ns.char.progress
    if anchorTarget.key ~= dataEntry.key then return end
    if anchorTarget.zone and anchorTarget.zone ~= zone and not DungeonProgressTracker.raidLockFor(dataEntry) then
        local any = false
        for _ in pairs(anchorTarget.done) do any = true; break end
        anchorTarget.members = nil
        anchorTarget.done = {}
        anchorTarget.history = {}
        anchorTarget.lastLoc = nil
        unitState.rareSeen = {}
        if Location.reset then Location.reset(unitState.current) end
        DungeonProgressTracker.seedDamageMeterSessions()
        if any then ns.Print(L.NEW_INSTANCE) end
        anchorTarget.zone = zone
        ns.RefreshAll()
    else
        anchorTarget.zone = zone
    end
end
ns.NoteInstance = DungeonProgressTracker.noteInstance

local WATCH_UNITS = { target = true, focus = true, mouseover = true }
function DungeonProgressTracker.isNpcTrackedInDungeon(unit)
    unit = ns.CoerceSafeString(unit)
    if not unit then return false end
    return WATCH_UNITS[unit] or unit:find("^nameplate%d") or unit:find("^boss%d")
end

local SWEEP_UNITS = { "target", "focus", "mouseover" }
for i = 1, 4 do SWEEP_UNITS[#SWEEP_UNITS + 1] = "party" .. i .. "target" end
for i = 1, 5 do SWEEP_UNITS[#SWEEP_UNITS + 1] = "boss" .. i end
for i = 1, 40 do SWEEP_UNITS[#SWEEP_UNITS + 1] = "nameplate" .. i end

function DungeonProgressTracker.sweepDeaths()
    if not unitState.current then return end
    for i = 1, #SWEEP_UNITS do
        DungeonProgressTracker.verifyUnitDeath(SWEEP_UNITS[i])
    end
end
ns.SweepDeaths = DungeonProgressTracker.sweepDeaths

function DungeonProgressTracker.verifyLoot()
    if not unitState.current then return end
    local nodeEntry = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetNumLootItems))
    if not nodeEntry or nodeEntry < 1 or nodeEntry > 100 then return end
    local lootNpcs, seenNpc = {}, {}
    local lootItems, seenItem = {}, {}
    local nearby, conflict
    for slot = 1, nodeEntry do
        local sources = { ns.UnwrapSafeValue(GetLootSourceInfo, slot) }
        for entryKey = 1, #sources, 2 do
            local npc = ns.NpcIDFromGUID(sources[entryKey])
            if npc then
                DungeonProgressTracker.recordBossKillStep(npc)
                if not seenNpc[npc] then
                    seenNpc[npc] = true
                    lootNpcs[#lootNpcs + 1] = npc
                end
                local i = Location.boss(npc)
                if i and nearby and i ~= nearby then conflict = true end
                nearby = i or nearby
            end
        end
        local link = ns.CoerceSafeString(ns.UnwrapSafeValue(GetLootSlotLink, slot))
        local itemId = link and tonumber(link:match("item:(%d+)"))
        if itemId and not seenItem[itemId] then
            seenItem[itemId] = true
            lootItems[#lootItems + 1] = itemId
        end
    end
    if (#lootNpcs > 0 or #lootItems > 0) and Location.onSubZoneChanged then
        Location.looted(#lootNpcs > 0 and lootNpcs or nil, #lootItems > 0 and lootItems or nil)
    elseif nearby and not conflict then
        Location.looted(nearby)
    end
end

function DungeonProgressTracker.onEncounter(name, success, encounterID)
    local dungeon = unitState.current
    local confirmed = ns.CoerceSafeNumber(success) == 1
    if not dungeon or (success ~= nil and not confirmed) then return end
    encounterID = ns.CoerceSafeNumber(encounterID)
    if encounterID then
        for index, step in ipairs(dungeon.steps) do
            if step.encounterID == encounterID and (confirmed or (not step.requireAll and ns.IsFinishingActor(step, nil, name))) then
                if not ns.IsRouteStepCompleted(dungeon, index) then ns.SetRouteStepCompleted(dungeon, index, true, true) end
                return
            end
        end
    end

    local reported = ns.Normalize(name)
    if reported and reported ~= "" then
        for _, group in ipairs(dungeon.steps) do
            if group.requireAll then
                for _, npc in ipairs(group.npc) do
                    for _, member in pairs(ns.DungeonMemberNames[npc] or {}) do
                        if ns.Normalize(member) == reported then
                            DungeonProgressTracker.recordBossKillStep(npc)
                            return
                        end
                    end
                end
            end
        end
    end
    local index, step = DungeonProgressTracker.stepByName(dungeon, name)
    if index and not step.requireAll and ns.IsFinishingActor(step, nil, name) and (step.kind == "boss" or step.kind == "rare") and not ns.IsRouteStepCompleted(dungeon, index) then
        ns.SetRouteStepCompleted(dungeon, index, true, true)
    end
end

local seenDamageMeterSessions = {}
local seenDamageMeterStarts = {}
function DungeonProgressTracker.resetDamageMeterSeen()
    for k in pairs(seenDamageMeterSessions) do seenDamageMeterSessions[k] = nil end
    for k in pairs(seenDamageMeterStarts) do seenDamageMeterStarts[k] = nil end
end

function DungeonProgressTracker.seedDamageMeterSessions()
    if type(C_DamageMeter) ~= "table" or type(C_DamageMeter.GetAvailableCombatSessions) ~= "function" then return end
    if type(C_DamageMeter.IsDamageMeterAvailable) == "function" then
        local avail = ns.UnwrapSafeValue(C_DamageMeter.IsDamageMeterAvailable)
        if ns.IsReadableValue(avail) and avail == false then return end
    end
    local sessions = ns.UnwrapSafeValue(C_DamageMeter.GetAvailableCombatSessions)
    if type(sessions) ~= "table" then return end
    for _, sess in ipairs(sessions) do
        if type(sess) == "table" then
            local sid = ns.CoerceSafeNumber(sess.sessionID or sess.id)
            local isActive = (ns.IsReadableValue(sess.isActive) and sess.isActive == true)
                or (ns.IsReadableValue(sess.inProgress) and sess.inProgress == true)
            if sid and not isActive then
                seenDamageMeterSessions[sid] = true
            end
        end
    end
end

function DungeonProgressTracker.checkDamageMeterSessions()
    local dungeon = unitState.current
    if not dungeon or type(C_DamageMeter) ~= "table" then return 0 end
    if type(C_DamageMeter.IsDamageMeterAvailable) == "function" then
        local avail = ns.UnwrapSafeValue(C_DamageMeter.IsDamageMeterAvailable)
        if ns.IsReadableValue(avail) and avail == false then return 0 end
    end
    if type(C_DamageMeter.GetAvailableCombatSessions) ~= "function" then return 0 end
    local sessions = ns.UnwrapSafeValue(C_DamageMeter.GetAvailableCombatSessions)
    if type(sessions) ~= "table" then return 0 end

    local playerDead = type(UnitIsDeadOrGhost) == "function"
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDeadOrGhost, "player"))
    local dmgMetric = (Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone) or 0
    local matched = 0

    local function resolveSessionEncounter(sess, sid)
        local encID = ns.CoerceSafeNumber(sess.encounterID)
        local encName = ns.CoerceSafeString(sess.encounterName)
            or ns.CoerceSafeString(sess.name)
            or ns.CoerceSafeString(sess.title)
        if not encID and (not encName or encName == "")
            and type(C_DamageMeter.GetCombatSessionFromID) == "function" then
            local detail = ns.UnwrapSafeValue(C_DamageMeter.GetCombatSessionFromID, sid, dmgMetric)
            if type(detail) == "table" then
                encID = ns.CoerceSafeNumber(detail.encounterID)
                encName = ns.CoerceSafeString(detail.encounterName)
                    or ns.CoerceSafeString(detail.name)
                    or ns.CoerceSafeString(detail.title)
            end
        end

        local hitIdx, matchedByEncounterID = nil, false
        if encID then
            for idx, st in ipairs(dungeon.steps or {}) do
                if st.encounterID == encID then hitIdx = idx; matchedByEncounterID = true; break end
            end
        end
        if not hitIdx and encName and encName ~= "" then
            local idx, st = DungeonProgressTracker.stepByName(dungeon, encName)
            if idx and st and (st.kind == "boss" or st.kind == "rare") then
                hitIdx = idx
            else
                local reported = ns.Normalize(encName)
                if reported and reported ~= "" then
                    for idx2, st2 in ipairs(dungeon.steps or {}) do
                        if st2.requireAll and type(st2.npc) == "table" then
                            for _, npc in ipairs(st2.npc) do
                                for _, member in pairs((ns.DungeonMemberNames and ns.DungeonMemberNames[npc]) or {}) do
                                    if ns.Normalize(member) == reported then
                                        hitIdx = idx2
                                        break
                                    end
                                end
                                if hitIdx then break end
                            end
                        end
                        if hitIdx then break end
                    end
                end
            end
        end
        return hitIdx, encID, encName, matchedByEncounterID
    end

    for _, sess in ipairs(sessions) do
        if type(sess) == "table" then
            local sid = ns.CoerceSafeNumber(sess.sessionID or sess.id)
            local isActive = (ns.IsReadableValue(sess.isActive) and sess.isActive == true)
                or (ns.IsReadableValue(sess.inProgress) and sess.inProgress == true)
            local isWipe = (ns.IsReadableValue(sess.success) and sess.success == false)
                or (ns.IsReadableValue(sess.failed) and sess.failed == true)
                or (ns.IsReadableValue(sess.isWipe) and sess.isWipe == true)
            local explicitSuccess = (ns.IsReadableValue(sess.success) and sess.success == true)
                or (ns.IsReadableValue(sess.completed) and sess.completed == true)

            if sid and not seenDamageMeterSessions[sid] then
                if isActive then
                    local startKey = tostring(dungeon.key or "") .. ":" .. tostring(sid)
                    if not seenDamageMeterStarts[startKey] and not playerDead then
                        local hitIdx, encID, encName = resolveSessionEncounter(sess, sid)
                        if hitIdx then
                            local st = dungeon.steps and dungeon.steps[hitIdx]
                            if st and st.kind == "boss" and not ns.IsRouteStepCompleted(dungeon, hitIdx) then
                                seenDamageMeterStarts[startKey] = true
                                local loc = ns.PlayerLocation or Location
                                if loc and loc.onEncounterStart then
                                    loc.onEncounterStart(encID, encName)
                                end
                            end
                        end
                    end
                elseif isWipe then
                    seenDamageMeterSessions[sid] = true
                elseif explicitSuccess then
                    local hitIdx, encID, encName, matchedByEncounterID = resolveSessionEncounter(sess, sid)
                    if hitIdx then
                        seenDamageMeterSessions[sid] = true
                        local st = dungeon.steps and dungeon.steps[hitIdx]
                        if st and not ns.IsRouteStepCompleted(dungeon, hitIdx) then
                            if not st.requireAll or matchedByEncounterID then
                                DungeonProgressTracker.onEncounter(encName, 1, encID)
                            else
                                DungeonProgressTracker.onEncounter(encName, 1, nil)
                            end
                            if ns.IsRouteStepCompleted(dungeon, hitIdx) then
                                matched = matched + 1
                            end
                        end
                    end
                end
            end
        end
    end
    return matched
end
ns.CheckDamageMeterBossKills = DungeonProgressTracker.checkDamageMeterSessions

function DungeonProgressTracker.resolveRareAlert(unit)
    if not ns.db.rareAlert or not unitState.current then return end
    local npc = ns.UnitNpcID(unit)
    if not npc or unitState.rareSeen[npc] or ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDead, unit)) then return end
    local _, step = DungeonProgressTracker.stepByNpc(unitState.current, npc)
    local hasRare = step and step.kind == "rare"
    if not hasRare then
        local themeColor = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitClassification, unit))
        hasRare = (themeColor == "rare" or themeColor == "rareelite") and not ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDead, unit))
    end
    if not hasRare then return end
    unitState.rareSeen[npc] = true
    local name = step and translationHelper(step.name) or ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, unit)) or "?"
    local msg = L.RARE_ALERT:format(name)
    ns.Print("|cffff80ff" .. msg .. "|r")
    DungeonProgressTracker.showRareBanner(msg)
    ns.UnwrapSafeValue(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master")
end

local rareBanner
local RARE_BANNER_HOLD, RARE_BANNER_FADE = 4, 1.5
function DungeonProgressTracker.showRareBanner(msg)
    if not rareBanner then
        rareBanner = CreateFrame("Frame", nil, UIParent)
        rareBanner:SetSize(800, 40)
        rareBanner:SetPoint("TOP", UIParent, "TOP", 0, -250)
        rareBanner:SetFrameStrata("HIGH")
        rareBanner:EnableMouse(false)
        rareBanner.text = rareBanner:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        rareBanner.text:SetAllPoints()
        rareBanner.text:SetTextColor(1, 0.5, 1)
        rareBanner:SetScript("OnUpdate", function(self, elapsed)
            self.age = (self.age or 0) + elapsed
            if self.age >= RARE_BANNER_HOLD + RARE_BANNER_FADE then
                self:Hide()
            elseif self.age > RARE_BANNER_HOLD then
                self:SetAlpha(1 - (self.age - RARE_BANNER_HOLD) / RARE_BANNER_FADE)
            end
        end)
        rareBanner:Hide()
    end
    rareBanner.text:SetText(msg)
    rareBanner.age = 0
    rareBanner:SetAlpha(1)
    rareBanner:Show()
end

function DungeonProgressTracker.refreshTarget()
    DungeonProgressTracker.noteInstance("target")
    ns.LearnName("target")
    local i = unitState.current and DungeonProgressTracker.stepByNpc(unitState.current, ns.UnitNpcID("target"))
    if not i and unitState.current then i = DungeonProgressTracker.stepByName(unitState.current, ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, "target"))) end
    local changed = unitState.targetStep ~= i
    unitState.targetStep = i
    DungeonProgressTracker.verifyUnitDeath("target")
    if ns.RefreshHUD then ns.RefreshHUD() end
    if changed and i and ns.RefreshMap then ns.RefreshMap() end
end

function ns.TruncateUTF8Bytes(str, maxBytes)
    if type(str) ~= "string" then return "" end
    if type(maxBytes) ~= "number" or maxBytes <= 0 then return "" end
    if #str <= maxBytes then return str end
    local len = #str
    local pos, lastValid = 1, 0
    while pos <= len do
        local b = str:byte(pos)
        local charLen
        if b <= 0x7F then
            charLen = 1
        elseif b >= 0xC2 and b <= 0xDF then
            charLen = 2
        elseif b >= 0xE0 and b <= 0xEF then
            charLen = 3
        elseif b >= 0xF0 and b <= 0xF4 then
            charLen = 4
        else
            charLen = 1
        end
        if pos + charLen - 1 > maxBytes then break end
        lastValid = pos + charLen - 1
        pos = pos + charLen
    end
    return lastValid > 0 and str:sub(1, lastValid) or ""
end

function ns.BroadcastCurrentStepToChat()
    local dataEntry = unitState.current or unitState.viewed
    if not dataEntry then return end
    local i
    if unitState.selected and (unitState.viewed == nil or unitState.viewed == dataEntry)
        and dataEntry.steps and dataEntry.steps[unitState.selected] then
        i = unitState.selected
    elseif unitState.targetStep and unitState.current == dataEntry
        and not ns.IsRouteStepCompleted(dataEntry, unitState.targetStep) then
        i = unitState.targetStep
    else
        i = ns.ResolveNextIncompleteStep(dataEntry)
    end
    if not i then return end
    local step = dataEntry.steps[i]
    local buttonWidget = ns.ResolveBossEncounterOrderIndex(dataEntry, i)
    local msg = ("[%s] %s%s: %s"):format(L.TITLE, buttonWidget and (buttonWidget .. " ") or "", translationHelper(step.name), ns.FirstSentence(translationHelper(step.tip)))
    if #msg > 250 then msg = ns.TruncateUTF8Bytes(msg, 247) .. "..." end
    local inInstanceGroup = LE_PARTY_CATEGORY_INSTANCE and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup, LE_PARTY_CATEGORY_INSTANCE))
    local inRaid = ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInRaid))
    local inGroup = ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup))
    local channel = inInstanceGroup and "INSTANCE_CHAT"
        or (inRaid and "RAID")
        or (inGroup and "PARTY")
        or nil
    if not channel then ns.Print(msg); return end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(send) ~= "function" then ns.Print(msg); return end
    local isCallOk = pcall(send, msg, channel)
    if not isCallOk then ns.Print(msg) end
end

function ns.ChangeLanguage(want)
    if not want then
        local order = {
            auto = "ko", ko = "en", en = "de", de = "fr",
            fr = "es", es = "ru", ru = "zhCN", zhCN = "zhTW", zhTW = "auto",
        }
        want = order[ns.db.lang or "auto"] or "auto"
    end
    ns.db.lang = want
    ns.SetLanguage(want)
    ns.Print(L.OPT_LANG:format(L["LANG_" .. want]))
end

function ns.RefreshAll()
    if ns.RefreshMap then ns.RefreshMap() end
    if ns.RefreshHUD then ns.RefreshHUD() end
    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
    if ns.RefreshWorldMap then ns.RefreshWorldMap() end
end

local eventFrame = CreateFrame("Frame")
local EVENTS = {
    "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD",
    "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
    "NAME_PLATE_UNIT_REMOVED", "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING",
    "PLAYER_LEAVING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
    "PLAYER_TARGET_CHANGED", "UNIT_HEALTH", "NAME_PLATE_UNIT_ADDED",
    "LOOT_OPENED", "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_GREETING",
    "ENCOUNTER_START", "ENCOUNTER_END", "BOSS_KILL", "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_RESET",
    "UPDATE_MOUSEOVER_UNIT", "UNIT_TARGET", "CHAT_MSG_SYSTEM", "CHAT_MSG_ADDON", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "UPDATE_FACTION",
    "UPDATE_INSTANCE_INFO",
}
for _, recordEntry in ipairs(EVENTS) do pcall(eventFrame.RegisterEvent, eventFrame, recordEntry) end

local EVENT_DISPATCH_TABLE = {}
EVENT_DISPATCH_TABLE.ADDON_LOADED = function(name)
    if name == ADDON then
        if ns.LoadSharedData then ns.LoadSharedData() end
        ns.InitDB()
    end
    if name == "Blizzard_WorldMap" and ns.InitWorldMap then ns.InitWorldMap() end
end
EVENT_DISPATCH_TABLE.PLAYER_LOGIN = function()
    ns._playerFaction = nil
    nextStepCache.d = nil
    if not ns.db then ns.InitDB() end
    ns.ready = true

    if ns.CreateIcon then pcall(ns.CreateIcon) end
    if ns.InitWorldMap then pcall(ns.InitWorldMap) end
    if ns.RegisterOptionsPanel then pcall(ns.RegisterOptionsPanel) end
end
EVENT_DISPATCH_TABLE.PLAYER_LOGOUT = function()
    if unitState.current and ns.char then
        ns.char.progress.lastSeen = time()
        if Location.saveState then Location.saveState() end
    end
end
EVENT_DISPATCH_TABLE.UPDATE_INSTANCE_INFO = function() DungeonProgressTracker.syncRaidLocks() end
EVENT_DISPATCH_TABLE.PLAYER_ENTERING_WORLD = function(isInitialLogin, isReloadingUi)
    DungeonProgressTracker.requestRaidLocks()
    ns._playerFaction = nil
    nextStepCache.d = nil
    if Location.setReloading then
        Location.setReloading(ns.IsTruthySafeValue(isInitialLogin) or ns.IsTruthySafeValue(isReloadingUi))
    end
    if ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then ns.IndoorGPS.StopWingProbe() end
    Location.reset()
    DungeonProgressTracker.seedDamageMeterSessions()
    unitState.detectedWing, unitState.wingOverride, unitState.detectInstanceScope = nil, nil, nil
    ns.UpdateLocation()

    if C_Timer and C_Timer.After then
        for _, delay in ipairs({ 0.25, 1, 2 }) do C_Timer.After(delay, ns.UpdateLocation) end
    end
end
EVENT_DISPATCH_TABLE.ZONE_CHANGED_NEW_AREA = function() ns.UpdateLocation() end
EVENT_DISPATCH_TABLE.ZONE_CHANGED = function() ns.UpdateLocation() end
EVENT_DISPATCH_TABLE.ZONE_CHANGED_INDOORS = EVENT_DISPATCH_TABLE.ZONE_CHANGED
EVENT_DISPATCH_TABLE.PLAYER_TARGET_CHANGED = function()
    DungeonProgressTracker.refreshTarget()
    Location.targetChanged()
end
EVENT_DISPATCH_TABLE.PLAYER_STARTED_MOVING = function() if Location.moving then Location.moving() end end
EVENT_DISPATCH_TABLE.PLAYER_STOPPED_MOVING = function() if Location.stopped then Location.stopped() end end
EVENT_DISPATCH_TABLE.PLAYER_DEAD = function() if Location.lifeChanged then Location.lifeChanged("PLAYER_DEAD") end end
EVENT_DISPATCH_TABLE.PLAYER_ALIVE = function() if Location.lifeChanged then Location.lifeChanged("PLAYER_ALIVE") end end
EVENT_DISPATCH_TABLE.PLAYER_UNGHOST = function() if Location.lifeChanged then Location.lifeChanged("PLAYER_UNGHOST") end end
EVENT_DISPATCH_TABLE.PLAYER_LEAVING_WORLD = function()
    if ns.IndoorGPS and ns.IndoorGPS.StopWingProbe then ns.IndoorGPS.StopWingProbe() end
    if Location.leave then Location.leave() else Location.reset() end
end
EVENT_DISPATCH_TABLE.NAME_PLATE_UNIT_REMOVED = function(unit) Location.nameplate(unit, true) end
EVENT_DISPATCH_TABLE.UNIT_HEALTH = function(unit) if unitState.current and DungeonProgressTracker.isNpcTrackedInDungeon(unit) then DungeonProgressTracker.verifyUnitDeath(unit) end end
EVENT_DISPATCH_TABLE.NAME_PLATE_UNIT_ADDED = function(unit)
    DungeonProgressTracker.noteInstance(unit)
    DungeonProgressTracker.resolveRareAlert(unit)
    DungeonProgressTracker.verifyUnitDeath(unit)
    Location.nameplate(unit)
end
EVENT_DISPATCH_TABLE.LOOT_OPENED = DungeonProgressTracker.verifyLoot
local function onPlayerInteract() if Location.onInteract then Location.onInteract() end end
EVENT_DISPATCH_TABLE.GOSSIP_SHOW = onPlayerInteract
EVENT_DISPATCH_TABLE.QUEST_DETAIL = onPlayerInteract
EVENT_DISPATCH_TABLE.QUEST_PROGRESS = onPlayerInteract
EVENT_DISPATCH_TABLE.QUEST_COMPLETE = onPlayerInteract
EVENT_DISPATCH_TABLE.QUEST_GREETING = onPlayerInteract

EVENT_DISPATCH_TABLE.ITEM_DATA_LOAD_RESULT = function(...) return EVENT_DISPATCH_TABLE.GET_ITEM_INFO_RECEIVED(...) end
local itemRefreshQueued = false
EVENT_DISPATCH_TABLE.GET_ITEM_INFO_RECEIVED = function(itemID, success)
    local entityID = ns.CoerceSafeNumber(itemID)

    if not entityID or not (ns.itemRequested[entityID] or ns.itemAsked[entityID]
        or ns.itemMissing[entityID] or ns.itemSeen[entityID]) then return end
    if ns.IsReadableValue(success) then
        if success == true then
            ns.itemMissing[entityID] = nil
        elseif success == false and not ns.itemSeen[entityID] then
            ns.itemMissing[entityID] = true
        end
    end
    if itemRefreshQueued or not (C_Timer and C_Timer.After) then return end
    itemRefreshQueued = true
    C_Timer.After(0.3, function()
        itemRefreshQueued = false
        if ns.RefreshMap then ns.RefreshMap() end

        local W = ns.DungeonRouteWindow
        if W and W.refreshStepTooltip then W.refreshStepTooltip() end
    end)
end
local questRefreshQueued = false
EVENT_DISPATCH_TABLE.QUEST_LOG_UPDATE = function()
    if questRefreshQueued then return end
    if C_Timer and C_Timer.After then
        questRefreshQueued = true
        C_Timer.After(0.2, function()
            questRefreshQueued = false
            if ns.RefreshMap then ns.RefreshMap() end
        end)
    elseif ns.RefreshMap then ns.RefreshMap() end
end
EVENT_DISPATCH_TABLE.QUEST_ACCEPTED = EVENT_DISPATCH_TABLE.QUEST_LOG_UPDATE
EVENT_DISPATCH_TABLE.QUEST_TURNED_IN = EVENT_DISPATCH_TABLE.QUEST_LOG_UPDATE
EVENT_DISPATCH_TABLE.QUEST_REMOVED = EVENT_DISPATCH_TABLE.QUEST_LOG_UPDATE
EVENT_DISPATCH_TABLE.BAG_UPDATE_DELAYED = function()
    local d = ns.state and ns.state.viewed
    if d and d.key == "barrow-deeps" and (ns.db.listTab == "quest" or ns.state.selectedQuest) then
        EVENT_DISPATCH_TABLE.QUEST_LOG_UPDATE()
    end
end
EVENT_DISPATCH_TABLE.BANKFRAME_OPENED = EVENT_DISPATCH_TABLE.BAG_UPDATE_DELAYED
EVENT_DISPATCH_TABLE.PLAYERBANKSLOTS_CHANGED = EVENT_DISPATCH_TABLE.BAG_UPDATE_DELAYED
EVENT_DISPATCH_TABLE.UPDATE_FACTION = EVENT_DISPATCH_TABLE.BAG_UPDATE_DELAYED
EVENT_DISPATCH_TABLE.CHAT_MSG_SYSTEM = DungeonProgressTracker.onSystemMessage
EVENT_DISPATCH_TABLE.CHAT_MSG_ADDON = function(...) if Location.onAddonMessage then Location.onAddonMessage(...) end end
EVENT_DISPATCH_TABLE.UPDATE_MOUSEOVER_UNIT = function()
    DungeonProgressTracker.noteInstance("mouseover")
    ns.LearnName("mouseover")
    DungeonProgressTracker.verifyUnitDeath("mouseover")
    if Location.mouseover then Location.mouseover() end
end
EVENT_DISPATCH_TABLE.UNIT_TARGET = function(unit)
    unit = ns.CoerceSafeString(unit)
    if unitState.current and unit and (unit:find("^party%d$") or unit:find("^raid%d+$")) then
        local targetUnit = unit .. "target"
        DungeonProgressTracker.verifyUnitDeath(targetUnit)
        if Location.unitTarget then Location.unitTarget(targetUnit) end
    end
end
EVENT_DISPATCH_TABLE.ENCOUNTER_START = function(id, name)
    if Location.onEncounterStart then Location.onEncounterStart(id, name) end
end
EVENT_DISPATCH_TABLE.ENCOUNTER_END = function(id, name, _, _, success) DungeonProgressTracker.onEncounter(name, success, id) end
EVENT_DISPATCH_TABLE.BOSS_KILL = function(id, name) DungeonProgressTracker.onEncounter(name, nil, id) end
EVENT_DISPATCH_TABLE.DAMAGE_METER_COMBAT_SESSION_UPDATED = function()
    DungeonProgressTracker.checkDamageMeterSessions()
end
EVENT_DISPATCH_TABLE.DAMAGE_METER_RESET = function()
    DungeonProgressTracker.resetDamageMeterSeen()
end
EVENT_DISPATCH_TABLE.PLAYER_REGEN_DISABLED = function()
    unitState.inCombat = true
    if ns.ApplyAlpha then ns.ApplyAlpha() end
end
EVENT_DISPATCH_TABLE.PLAYER_REGEN_ENABLED = function()
    unitState.inCombat = false
    Location.stopped()
    if ns.ApplyAlpha then ns.ApplyAlpha() end
    DungeonProgressTracker.sweepDeaths()
    DungeonProgressTracker.checkDamageMeterSessions()
    if C_Timer and C_Timer.After then
        C_Timer.After(1.5, function()
            DungeonProgressTracker.sweepDeaths()
            DungeonProgressTracker.checkDamageMeterSessions()
        end)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    if not ns.db and event ~= "ADDON_LOADED" then return end
    local headerBar = EVENT_DISPATCH_TABLE[event]
    if headerBar then
        local isCallOk, errorObj = pcall(headerBar, ...)
        if not isCallOk and ns.db and ns.db.debug then ns.Print("|cffff5555" .. event .. ": " .. tostring(errorObj) .. "|r") end
    end
end)

function ns.ToggleFieldMap(quiet)
    if not ns.db then ns.InitDB() end
    ns.db.fieldMap = not ns.db.fieldMap
    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
    if ns.DungeonRouteWindow and ns.DungeonRouteWindow.syncOverlayButton then
        ns.DungeonRouteWindow.syncOverlayButton()
    end
    DungeonProgressTracker.refreshOpenConfig()
    if not quiet and not unitState.current and not ns.fieldMapEdit then
        local status = L.FIELD_MAP .. ": " .. ns.FormatEnabledStateLabel(ns.db.fieldMap)
        if ns.db.fieldMap and L.FIELD_MAP_OUTSIDE then
            status = status .. " (" .. L.FIELD_MAP_OUTSIDE .. ")"
        end
        ns.Print(status)
    end
end

function BayzUI_DungeonGuide_Toggle() if ns.ToggleMap then ns.ToggleMap() end end
function BayzUI_DungeonGuide_MarkNext() ns.CompleteNextRouteStep() end
function BayzUI_DungeonGuide_Announce() ns.BroadcastCurrentStepToChat() end
function BayzUI_DungeonGuide_ToggleFieldMap() ns.ToggleFieldMap() end

local mapKeyButton = CreateFrame("Button", "BayzUI_DungeonGuideMapKey", UIParent)
mapKeyButton:SetSize(1, 1)
mapKeyButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
mapKeyButton:SetScript("OnClick", function() if ns.ToggleMap then ns.ToggleMap() end end)

mapKeyButton:EnableMouse(false)
local mapKeysSet = ""

local fieldMapKeyButton = CreateFrame("Button", "BayzUI_DungeonGuideFieldMapKey", UIParent)
fieldMapKeyButton:SetSize(1, 1)
fieldMapKeyButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
fieldMapKeyButton:SetScript("OnClick", function() ns.ToggleFieldMap() end)
fieldMapKeyButton:EnableMouse(false)
local fieldMapKeySet = ""

function DungeonProgressTracker.inDungeonOrRaid()
    local _, itype = ns.InstanceInfo()
    if itype == "party" or itype == "raid" then return true end
    local okList, list = pcall(ns.DungeonCandidates)
    return okList and type(list) == "table" and #list > 0
end

function DungeonProgressTracker.worldMapKeys()
    local keys = {}
    if type(GetBindingKey) == "function" then
        local function collect(...)
            local n = select("#", ...)
            for i = 1, n do
                local key = select(i, ...)
                if ns.CoerceSafeString then key = ns.CoerceSafeString(key) end
                if type(key) == "string" and key ~= "" then keys[#keys + 1] = key:upper() end
            end
        end
        collect(GetBindingKey("TOGGLEWORLDMAP"))
    end
    if #keys == 0 then keys[1] = "M" end
    return keys
end

function DungeonProgressTracker.wantedMapKeys()
    if not ns.db or ns.db.mapKeyInDungeon == false then return "" end
    local okList, list = pcall(ns.DungeonCandidates)
    if not okList or type(list) ~= "table" or #list == 0 then return "" end
    return table.concat(DungeonProgressTracker.worldMapKeys(), ",")
end

function DungeonProgressTracker.wantedFieldMapKey()
    if not ns.db then return "" end
    local key = ns.NormalizeFieldMapKey(ns.db.fieldMapKey)
    if key == "" then return "" end
    if not DungeonProgressTracker.inDungeonOrRaid() then return "" end
    return key
end

function ns.DescribeFieldMapKeyConflict(key)
    key = ns.NormalizeFieldMapKey(key)
    if key == "" then return nil end
    if ns.db and ns.db.mapKeyInDungeon ~= false then
        for _, mkey in ipairs(DungeonProgressTracker.worldMapKeys()) do
            if mkey == key then
                return L.FIELD_KEY_CONFLICT:format(key, L.FIELD_KEY_CONFLICT_MAP), "BAYZUIDUNGEONGUIDE_MAPKEY"
            end
        end
    end
    if type(GetBindingAction) == "function" then
        local action = ns.CoerceSafeString(ns.UnwrapSafeValue(GetBindingAction, key, true))
        if (not action or action == "") then
            action = ns.CoerceSafeString(ns.UnwrapSafeValue(GetBindingAction, key))
        end
        if action and action ~= "" and action ~= "BAYZUIDUNGEONGUIDE_FIELD_MAP" then
            local pretty = ns.CoerceSafeString(_G["BINDING_NAME_" .. action]) or action
            return L.FIELD_KEY_CONFLICT:format(key, pretty), action
        end
    end
    return nil
end

function ns.GetFieldMapKeyTooltip()
    local base = L.FIELD_KEY_TIP or ""
    local key = ns.db and ns.NormalizeFieldMapKey(ns.db.fieldMapKey) or ""
    local conflict = ns.DescribeFieldMapKeyConflict(key)
    if conflict then
        return base .. "\n\n|cffffcf68" .. conflict .. "|r"
    end
    return base
end

function ns.SetFieldMapKey(key)
    if not ns.db then ns.InitDB() end
    key = ns.NormalizeFieldMapKey(key)
    ns.db.fieldMapKey = key
    ns.UpdateFieldMapKey()
    local conflict = ns.DescribeFieldMapKeyConflict(key)
    if conflict then
        ns.Print("|cffffcf68" .. conflict .. "|r")
    end
    return key, conflict
end

function ns.UpdateDungeonMapKey()
    local want = DungeonProgressTracker.wantedMapKeys()
    if want == mapKeysSet then return end
    if InCombatLockdown and InCombatLockdown() then return end
    ClearOverrideBindings(mapKeyButton)
    for key in want:gmatch("[^,]+") do
        SetOverrideBindingClick(mapKeyButton, true, key, "BayzUI_DungeonGuideMapKey")
    end
    mapKeysSet = want
    if fieldMapKeySet ~= "" then ns.UpdateFieldMapKey(true) end
end

function ns.UpdateFieldMapKey(force)
    local want = DungeonProgressTracker.wantedFieldMapKey()
    if not force and want == fieldMapKeySet then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if ClearOverrideBindings then ClearOverrideBindings(fieldMapKeyButton) end
    if want ~= "" and SetOverrideBindingClick then
        SetOverrideBindingClick(fieldMapKeyButton, true, want, "BayzUI_DungeonGuideFieldMapKey")
    end
    fieldMapKeySet = want
end

local mapKeyEvents = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "UPDATE_BINDINGS", "PLAYER_REGEN_ENABLED" }) do
    pcall(mapKeyEvents.RegisterEvent, mapKeyEvents, event)
end
mapKeyEvents:SetScript("OnEvent", function(_, event)
    pcall(ns.UpdateDungeonMapKey)
    pcall(ns.UpdateFieldMapKey)

    if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then
        C_Timer.After(2, function()
            pcall(ns.UpdateDungeonMapKey)
            pcall(ns.UpdateFieldMapKey)
        end)
    end
end)

function DungeonProgressTracker.printDebugMessage()
    local name, itype, itemIDVal = ns.InstanceInfo()
    ns.Print(("instance: %s / type: %s / id: %s"):format(tostring(name), tostring(itype), tostring(itemIDVal)))
    ns.Print(("zone: %s / sub: %s / minimap: %s"):format(tostring(ns.CoerceSafeString(ns.UnwrapSafeValue(GetZoneText))),
        tostring(ns.CoerceSafeString(ns.UnwrapSafeValue(GetSubZoneText))), tostring(ns.CoerceSafeString(ns.UnwrapSafeValue(GetMinimapZoneText)))))
    local dataEntry = ns.DetectDungeon()
    ns.Print("detected: " .. (dataEntry and translationHelper(dataEntry.name) or "-"))
    local npc = ns.UnitNpcID("target")
    if npc then ns.Print(("target npc: %d %s"):format(npc, tostring(ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, "target"))))) end
    if Location.DebugString then ns.Print(Location.DebugString()) end
end

function DungeonProgressTracker.refreshOpenConfig()
    local configWindow = ns.GetConfigFrame and ns.GetConfigFrame()
    if configWindow and configWindow:IsShown() and configWindow.RefreshCfg then configWindow.RefreshCfg() end
end

SLASH_BAYZUIDUNGEONGUIDE1 = "/bzdg"
SLASH_BAYZUIDUNGEONGUIDE2 = "/drg"
SLASH_BAYZUIDUNGEONGUIDE3 = "/dungeonroute"
SLASH_BAYZUIDUNGEONGUIDE4 = "/던전길잡이"
SlashCmdList.BAYZUIDUNGEONGUIDE = function(msg)
    if not ns.db then ns.InitDB() end
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    if cmd == "" then ns.ToggleMap()
    elseif cmd == "config" or cmd == "opt" or cmd == "options" or cmd == "settings" or cmd == "설정" then
        if ns.ToggleConfig then ns.ToggleConfig() end
    elseif cmd == "history" or cmd == "결산" then ns.ShowEarningsHistory()
    elseif cmd == "overlay" or cmd == "field" or cmd == "오버레이" then
        local sub, arg = rest:match("^(%S*)%s*(.-)$")
        if sub == "" or sub == "toggle" then
            ns.ToggleFieldMap(true)
            local status = L.FIELD_MAP .. ": " .. ns.FormatEnabledStateLabel(ns.db.fieldMap)
            if ns.db.fieldMap and not unitState.current and L.FIELD_MAP_OUTSIDE then
                status = status .. " (" .. L.FIELD_MAP_OUTSIDE .. ")"
            end
            ns.Print(status)
        elseif sub == "style" then
            local style = ns.NormalizeFieldStyle(arg)
            ns.db.fieldStyle = style
            if ns.RefreshFieldMap then ns.RefreshFieldMap() end
            DungeonProgressTracker.refreshOpenConfig()
            local label = L["FIELD_STYLE_" .. style:upper()] or style
            ns.Print(L.FIELD_STYLE_SET:format(label))
        elseif sub == "key" then
            local key = ns.SetFieldMapKey(arg)
            DungeonProgressTracker.refreshOpenConfig()
            ns.Print(L.FIELD_KEY_SET:format(key ~= "" and key or L.FIELD_KEY_NONE))
        elseif sub == "reset" then
            ns.db.frames.fieldMap = nil
            ns.db.fieldSize = DEFAULTS.fieldSize
            ns.db.fieldOpacity = DEFAULTS.fieldOpacity
            ns.db.fieldZoom = DEFAULTS.fieldZoom
            ns.db.fieldStyle = DEFAULTS.fieldStyle
            if ns.ResetFieldMapPosition then ns.ResetFieldMapPosition() end
            if ns.RefreshFieldMap then ns.RefreshFieldMap() end
            DungeonProgressTracker.refreshOpenConfig()
            ns.Print(L.RESET_POS_DONE)
        else
            ns.ToggleFieldMap(true)
            local status = L.FIELD_MAP .. ": " .. ns.FormatEnabledStateLabel(ns.db.fieldMap)
            if ns.db.fieldMap and not unitState.current and L.FIELD_MAP_OUTSIDE then
                status = status .. " (" .. L.FIELD_MAP_OUTSIDE .. ")"
            end
            ns.Print(status)
        end
    elseif cmd == "gps" or cmd == "위치" then
        local sub = rest:match("^(%S*)") or ""
        if sub == "on" or sub == "enable" then
            ns.SetPlayerLocEnabled(true)
            DungeonProgressTracker.refreshOpenConfig()
            ns.Print(L.OPT_INDOOR_GPS:format(ns.FormatEnabledStateLabel(true)))
        elseif sub == "off" or sub == "disable" then
            ns.SetPlayerLocEnabled(false)
            DungeonProgressTracker.refreshOpenConfig()
            ns.Print(L.OPT_INDOOR_GPS:format(ns.FormatEnabledStateLabel(false)))
        elseif sub == "toggle" then
            local nextOn = ns.SetPlayerLocEnabled(not ns.IsPlayerLocEnabled())
            DungeonProgressTracker.refreshOpenConfig()
            ns.Print(L.OPT_INDOOR_GPS:format(ns.FormatEnabledStateLabel(nextOn)))
        elseif sub == "resume" or sub == "retry" then
            ns.SetPlayerLocEnabled(true)
            DungeonProgressTracker.refreshOpenConfig()
            ns.Print(L.GPS_RESUMED)
        elseif sub == "diag" or sub == "debug" then
            if ns.IndoorGPS and ns.IndoorGPS.DiagString then
                ns.Print(ns.IndoorGPS.DiagString())
            end
            if ns.PlayerLocation and ns.PlayerLocation.DebugString then
                ns.Print(ns.PlayerLocation.DebugString())
            end
        else
            local st = ns.IndoorGPS and ns.IndoorGPS.GetStatus and ns.IndoorGPS.GetStatus()
            local detail
            if not st or not st.enabled then
                detail = L.GPS_STATE_OFF
            elseif st.locked then
                detail = L.GPS_STATE_LOCKED:format(tostring(st.mode or "gps3d"), st.anchorsUsed or 0, st.rmsErr or 0)
            elseif st.yielded then
                detail = L.GPS_STATE_YIELDED:format(tostring(st.yieldReason or "external"))
            elseif st.apiBlocked then
                detail = L.GPS_STATE_UNAVAIL
            else
                detail = L.GPS_STATE_SEARCHING
            end
            local diag = ""
            if st then
                local locSt = ns.PlayerLocation and ns.PlayerLocation._state
                local f2 = locSt and locSt.freeActive and "2D" or "1D"
                local hdg = (locSt and locSt.liveFacing) and ("%.0f°"):format(math.deg(locSt.liveFacing)) or "-"
                diag = (" [mode=%s hdg=%s dist=%s scr=%s obs=%d good=%d]"):format(
                    f2, hdg, st.hasDist and "Y" or "N", st.hasScreen and "Y" or "N",
                    st.obsCount or 0, st.goodNodes or 0)
            end
            ns.Print(L.GPS_STATUS_FMT:format(detail) .. diag)
        end
    elseif cmd == "find" or cmd == "me" or cmd == "내위치" then
        if ns.CenterOnPlayer and ns.CenterOnPlayer(true) then
            return
        end
        ns.Print(L.FIND_ME_OUTSIDE or "Enter a dungeon to locate your position.")
    elseif cmd == "hud" then ns.db.hud = not ns.db.hud; ns.RefreshHUD(); ns.Print(L.OPT_HUD:format(ns.FormatEnabledStateLabel(ns.db.hud)))
    elseif cmd == "next" or cmd == "skip" then ns.CompleteNextRouteStep()
    elseif cmd == "undo" then ns.UndoLastCompletedStep()
    elseif cmd == "reset" then ns.ResetProgress()
    elseif cmd == "lock" then ns.db.locked = not ns.db.locked; ns.RefreshAll(); ns.Print(L.OPT_LOCK:format(ns.FormatEnabledStateLabel(ns.db.locked)))
    elseif cmd == "alpha" then
        local entryValue = tonumber(rest)
        if entryValue and entryValue == entryValue then
            ns.db.alpha = ns.ClampAlpha(entryValue > 1 and entryValue / 100 or entryValue); ns.ApplyAlpha()
            DungeonProgressTracker.refreshOpenConfig()
        end
        ns.Print(L.OPT_ALPHA:format(math.floor(ns.db.alpha * 100 + 0.5)) .. (" (%d-%d%%)"):format(math.floor(ns.ALPHA_MIN * 100 + 0.5), math.floor(ns.ALPHA_MAX * 100 + 0.5)))
    elseif cmd == "size" then
        local entryValue = tonumber(rest)
        if entryValue and entryValue == entryValue then
            ns.db.mapSize = ns.ClampMapSize(entryValue); ns.RebuildMap()
            DungeonProgressTracker.refreshOpenConfig()
        end
        ns.Print(L.OPT_SIZE:format(ns.db.mapSize) .. (" (%d-%d)"):format(ns.MAP_SIZE_MIN, ns.MAP_SIZE_MAX))
    elseif cmd == "auto" then ns.db.autoOpen = not ns.db.autoOpen; ns.Print(L.OPT_AUTO:format(ns.FormatEnabledStateLabel(ns.db.autoOpen)))
    elseif cmd == "floor" or cmd == "층" then
        ns.db.autoFloor = not ns.db.autoFloor
        ns.Print(L.OPT_AUTOFLOOR:format(ns.FormatEnabledStateLabel(ns.db.autoFloor)))
        ns.RefreshAll()
    elseif cmd == "lang" or cmd == "language" or cmd == "언어" then
        local want = ({
            auto = "auto", ["자동"] = "auto",
            ko = "ko", kr = "ko", kokr = "ko", ["한국어"] = "ko",
            en = "en", enus = "en", engb = "en", english = "en", ["영어"] = "en",
            de = "de", dede = "de", german = "de", ["독일어"] = "de",
            fr = "fr", frfr = "fr", french = "fr", ["프랑스어"] = "fr",
            es = "es", eses = "es", esmx = "es", spanish = "es", ["스페인어"] = "es",
            ru = "ru", ruru = "ru", russian = "ru", ["러시아어"] = "ru",
            zhcn = "zhCN", cn = "zhCN", ["중국어"] = "zhCN",
            zhtw = "zhTW", tw = "zhTW",
        })[rest]
        ns.ChangeLanguage(want)
    elseif cmd == "tactic" or cmd == "tactics" or cmd == "raid" or cmd == "전술" or cmd == "전술도" then
        if ns.RaidTacticsView and ns.RaidTacticsView.Toggle then
            local dk = (rest and rest ~= "" and ns.HasRaidTactics and ns.HasRaidTactics(rest)) and rest or nil
            ns.RaidTacticsView.Toggle(dk)
        end
    elseif cmd == "map" then
        if rest == "official" or rest == "art" or rest == "공식" then
            ns.db.viewOfficial = true
            ns.db.view3d = false
            if ns.RefreshMap then ns.RefreshMap(true) end
        elseif rest == "3d" then
            ns.db.viewOfficial = false
            ns.db.view3d = true
            if ns.RefreshMap then ns.RefreshMap(true) end
        elseif rest == "2d" then
            ns.db.viewOfficial = false
            ns.db.view3d = false
            if ns.RefreshMap then ns.RefreshMap(true) end
        else
            ns.SetMapStyle("blizzard")
        end
    elseif cmd == "wing" or cmd == "지역" or cmd == "구역" then
        if rest == "auto" or rest == "자동" then
            unitState.wingOverride, unitState.detectedWing = nil, nil
            ns.UpdateLocation()
        else
            local dataEntry = ns.DungeonByKey[rest]
            if not dataEntry then
                for _, candidate in ipairs(ns.Dungeons) do
                    for _, alias in ipairs(candidate.nameMatch or {}) do
                        if ns.Normalize(alias) == ns.Normalize(rest) then dataEntry = candidate; break end
                    end
                    if dataEntry then break end
                end
            end
            if dataEntry then ns.SelectDungeon(dataEntry) else ns.Print(L.WING_HELP) end
        end
    elseif cmd == "icon" then ns.SetIconShown(not ns.db.showIcon); ns.Print(L.OPT_ICON:format(ns.FormatEnabledStateLabel(ns.db.showIcon)))
    elseif cmd == "rare" then ns.db.rareAlert = not ns.db.rareAlert; ns.Print(L.OPT_RARE:format(ns.FormatEnabledStateLabel(ns.db.rareAlert)))
    elseif cmd == "go" then
        if rest == "stop" or rest == "off" then ns.StopEntrance() else ns.StartEntrance(ns.DungeonByKey[rest] or unitState.viewed) end
    elseif cmd == "entrance" and rest == "set" then ns.SaveEntranceHere()
    elseif cmd == "entrance" and rest == "clear" then
        if unitState.viewed then ns.db.entrances[unitState.viewed.key] = nil end
        if ns.RefreshWorldMap then ns.RefreshWorldMap() end
    elseif cmd == "spirit" or cmd == "유령" then
        local d = (unitState.viewed and unitState.viewed.spiritShortcut and unitState.viewed) or (ns.DungeonByKey and ns.DungeonByKey["barrow-deeps"])
        if rest == "set" or rest == "저장" then
            if ns.SaveSpiritShortcutHere then ns.SaveSpiritShortcutHere(d) end
        elseif rest == "clear" or rest == "reset" or rest == "초기화" then
            if ns.ClearSpiritShortcut then ns.ClearSpiritShortcut(d) end
        elseif d then
            local sc = ns.GetSpiritShortcut and ns.GetSpiritShortcut(d) or d.spiritShortcut
            if sc and ns.StartEntrance then
                ns.StartEntrance(d, sc)
                if ns.WorldMapPinProvider and ns.WorldMapPinProvider.setEntranceWaypoint then
                    ns.WorldMapPinProvider.setEntranceWaypoint(d, sc)
                end
            end
        end
    elseif cmd == "edit" then ns.SetEditMode(not unitState.edit)
    elseif cmd == "export" then ns.ShowExport()
    elseif cmd == "donate" or cmd == "support" or cmd == "후원" then ns.ShowDonate()
    elseif cmd == "mapscan" then ns.MapScan()
    elseif cmd == "pathcheck" then if ns.PathCheck then ns.PathCheck(rest) end
    elseif cmd == "stepcheck" then if ns.StepCheck then ns.StepCheck(rest) end
        ns.RefreshMap(true)
    elseif cmd == "item" then

        local entityID = tonumber(rest)
        if entityID then
            local full = ns.CoerceSafeString(ns.UnwrapSafeValue((C_Item and C_Item.GetItemInfo) or GetItemInfo, entityID))
            local short = ns.CoerceSafeString(ns.UnwrapSafeValue(C_Item and C_Item.GetItemNameByID, entityID))
            local exists = ns.UnwrapSafeValue(C_Item and C_Item.DoesItemExistByID, entityID)
            ns.Print(("item %d: info=%s name=%s exists=%s state=%s"):format(entityID, tostring(full), tostring(short),
                tostring(ns.IsReadableValue(exists) and exists), ns.ItemState(entityID)))
        end
    elseif cmd == "cap" or cmd == "limit" or cmd == "횟수" or cmd == "인던횟수" then
        if ns.InstanceCap and ns.InstanceCap.ToggleBadge then ns.InstanceCap.ToggleBadge() end
    elseif cmd == "debug" then DungeonProgressTracker.printDebugMessage()
    elseif cmd == "verbose" then ns.db.debug = not ns.db.debug; ns.Print("debug " .. ns.FormatEnabledStateLabel(ns.db.debug))
    else
        ns.Print(L.HELP)
    end
end

DungeonProgressTracker.BroadcastCurrentStepToChat = ns.BroadcastCurrentStepToChat
DungeonProgressTracker.ResolveBossEncounterOrderIndex = ns.ResolveBossEncounterOrderIndex
DungeonProgressTracker.ComputeDungeonProgressCounts = ns.ComputeDungeonProgressCounts
DungeonProgressTracker.IsBossEncounterStep = ns.IsBossEncounterStep
DungeonProgressTracker.GetDungeonManualRouteEdits = ns.GetDungeonManualRouteEdits
DungeonProgressTracker.IsRouteStepCompleted = ns.IsRouteStepCompleted
DungeonProgressTracker.IsPrimaryRouteStep = ns.IsPrimaryRouteStep
DungeonProgressTracker.IsRouteStepSkipped = ns.IsRouteStepSkipped
DungeonProgressTracker.ResolveStepCategoryIcon = ns.ResolveStepCategoryIcon
DungeonProgressTracker.CompleteNextRouteStep = ns.CompleteNextRouteStep
DungeonProgressTracker.ResolveNextIncompleteStep = ns.ResolveNextIncompleteStep
DungeonProgressTracker.SetRouteStepCompleted = ns.SetRouteStepCompleted
DungeonProgressTracker.ResolveRouteStepCoordinates = ns.ResolveRouteStepCoordinates
DungeonProgressTracker.ResolveRouteStepFloorSegment = ns.ResolveRouteStepFloorSegment
DungeonProgressTracker.FormatRouteStepBadgeTag = ns.FormatRouteStepBadgeTag
DungeonProgressTracker.ResolveRouteStepDisplayTitle = ns.ResolveRouteStepDisplayTitle
DungeonProgressTracker.IsRouteStepVisibleOnFloor = ns.IsRouteStepVisibleOnFloor
DungeonProgressTracker.UndoLastCompletedStep = ns.UndoLastCompletedStep
