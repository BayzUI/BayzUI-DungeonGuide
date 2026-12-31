local _, ns = ...
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall

local EntranceArrowNavigator = ns.EntranceArrowNavigator or {}
ns.EntranceArrowNavigator = EntranceArrowNavigator
local L, translationHelper = ns.L, ns.GetLocalizedText
local unitState = ns.state

local ARROW = "Interface\\Minimap\\MinimapArrow"
local windowFrame, targetKey, targetEntrance, elapsedAcc = nil, nil, nil, 0
local usedSharedArrow = false
local pinMap, pinX, pinY
local entCacheMap, entCacheX, entCacheY, entCacheCont, entCacheWPos
local lastArrowText = nil

local function setArrowText(txt)
    if txt ~= lastArrowText and windowFrame and windowFrame.text then
        lastArrowText = txt
        windowFrame.text:SetText(txt)
    end
end

function ns.GetDungeonEntrances(d)
    local saved = ns.db and ns.db.entrances and ns.db.entrances[d.key]
    local other = d.alternateEntrance
    if saved and other and saved.map == other.map then other = d.entrance end
    return saved or d.entrance, other
end

function ns.GetSpiritShortcut(d)
    if not d then return nil end
    if C_GameRules and type(C_GameRules.IsHardcoreActive) == "function" then
        local ok, hardcore = pcall(C_GameRules.IsHardcoreActive)
        if ok and hardcore == true then return nil end
    end
    local base = d.spiritShortcut
    local saved = ns.db and type(ns.db.spiritShortcuts) == "table" and ns.db.spiritShortcuts[d.key] or nil
    if saved and saved.map and saved.x and saved.y then
        return {
            map = saved.map, x = saved.x, y = saved.y, approx = false, isSpiritShortcut = true,
            zone = saved.zone or (base and base.zone),
            label = (base and base.label) or saved.label,
            note = (base and base.note) or saved.note,
            destMap = base and base.destMap, destX = base and base.destX, destY = base and base.destY,
        }
    end
    return base
end

function ns.EntranceName(d, e)
    if e and e.label then return e.label end
    if e and not e.label and d.alternateEntrance then
        if e.map == d.alternateEntrance.map then e = d.alternateEntrance
        elseif e.map == d.entrance.map then e = d.entrance end
    end
    return e and e.label or d.name
end

function EntranceArrowNavigator.resolveDungeonEntrancePoint(d)
    local first, other = ns.GetDungeonEntrances(d)
    if other and first == d.entrance and C_Map then
        local map = ns.CoerceSafeNumber(ns.UnwrapSafeValue(C_Map.GetBestMapForUnit, "player"))
        if map == other.map then return other end
    end
    return first
end

function EntranceArrowNavigator.resolvePlayerMapPos()
    local map = ns.CoerceSafeNumber(ns.UnwrapSafeValue(C_Map.GetBestMapForUnit, "player"))
    if not map then return end
    local coordPos = ns.UnwrapSafeValue(C_Map.GetPlayerMapPosition, map, "player")
    if not coordPos then return end
    local coordX, coordY = ns.UnwrapSafeValue(coordPos.GetXY, coordPos)
    coordX, coordY = ns.CoerceSafeNumber(coordX), ns.CoerceSafeNumber(coordY)
    if not coordX or not coordY or (coordX == 0 and coordY == 0) then return end
    return map, coordX, coordY
end

function EntranceArrowNavigator.resolveWorldPos(map, coordX, coordY)
    if not CreateVector2D then return end
    local cont, windowPos = ns.UnwrapSafeValue(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(coordX, coordY))
    if not windowPos then return end
    return ns.CoerceSafeNumber(cont), windowPos
end

local function getCachedEntranceWorldPos(e)
    if not e then return nil, nil end
    if entCacheMap == e.map and entCacheX == e.x and entCacheY == e.y and entCacheWPos ~= nil then
        return entCacheCont, entCacheWPos
    end
    local cont, wpos = EntranceArrowNavigator.resolveWorldPos(e.map, e.x / 100, e.y / 100)
    entCacheMap, entCacheX, entCacheY = e.map, e.x, e.y
    entCacheCont, entCacheWPos = cont, wpos or false
    return cont, wpos
end

function EntranceArrowNavigator.resolveTargetOnMap(map, e)
    if e.map == map then return e.x / 100, e.y / 100 end
    local cont, windowPos = getCachedEntranceWorldPos(e)
    if not windowPos then return end
    local _, mpVal = ns.UnwrapSafeValue(C_Map.GetMapPosFromWorldPos, cont, windowPos, map)
    if not mpVal then return end
    local coordX, coordY = ns.UnwrapSafeValue(mpVal.GetXY, mpVal)
    return ns.CoerceSafeNumber(coordX), ns.CoerceSafeNumber(coordY), cont
end

function EntranceArrowNavigator.resolveZoneName(map)
    local apiInfo = ns.UnwrapSafeValue(C_Map.GetMapInfo, map)
    return apiInfo and ns.CoerceSafeString(apiInfo.name) or tostring(map)
end

function EntranceArrowNavigator.updateFrameOnTick()
    local d = targetKey
    if not d then return end
    local _, itype = ns.InstanceInfo()
    if itype and itype ~= "none" then
        windowFrame.arrow:Hide()
        setArrowText(L.ENTRANCE_INSIDE)
        return
    end
    local e = targetEntrance or EntranceArrowNavigator.resolveDungeonEntrancePoint(d)
    local map, pxVal, pyVal = EntranceArrowNavigator.resolvePlayerMapPos()
    if not map then
        windowFrame.arrow:Hide()
        setArrowText(translationHelper(e.zone) .. ("\n%.1f, %.1f"):format(e.x, e.y))
        return
    end
    local txVal, tyVal = EntranceArrowNavigator.resolveTargetOnMap(map, e)
    local pcont = EntranceArrowNavigator.resolveWorldPos(map, pxVal, pyVal)
    local tcont = getCachedEntranceWorldPos(e)
    if not txVal or (pcont and tcont and pcont ~= tcont) then
        windowFrame.arrow:Hide()
        setArrowText(L.ENTRANCE_OTHER:format(translationHelper(e.zone)))
        return
    end
    local boxWidth, headerBar = ns.UnwrapSafeValue(C_Map.GetMapWorldSize, map)
    boxWidth, headerBar = ns.CoerceSafeNumber(boxWidth), ns.CoerceSafeNumber(headerBar)
    if not boxWidth or not headerBar or boxWidth == 0 or headerBar == 0 then boxWidth, headerBar = 1500, 1000 end
    local east, south = (txVal - pxVal) * boxWidth, (tyVal - pyVal) * headerBar
    local dist = math.sqrt(east * east + south * south)
    if dist < 12 then
        windowFrame.arrow:Hide()
        setArrowText("|cff55ff55" .. L.ENTRANCE_ARRIVE .. "|r")
        return
    end

    local angle = math.atan2(-east, -south)
    local facing = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetPlayerFacing))
    if facing then
        windowFrame.arrow:SetRotation(angle - facing)
        windowFrame.arrow:Show()
    else
        windowFrame.arrow:Hide()
    end
    local entryIndex = math.floor((angle % (2 * math.pi)) / (2 * math.pi) * 8 + 0.5) % 8
    setArrowText(L.DIST:format(L["DIR_" .. entryIndex], math.floor(dist + 0.5)))
end

function EntranceArrowNavigator.createPrimaryWidget()
    windowFrame = CreateFrame("Frame", "BayzUI_DungeonGuideArrow", UIParent, "BackdropTemplate")
    windowFrame:SetSize(170, 112)
    if windowFrame.SetBackdrop then
        windowFrame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        windowFrame:SetBackdropColor(0.071, 0.094, 0.122, 0.90)
        windowFrame:SetBackdropBorderColor(0.918, 0.514, 0.494, 0.85)
    end
    windowFrame:SetClampedToScreen(true)
    windowFrame:SetMovable(true)
    windowFrame:EnableMouse(true)
    windowFrame:RegisterForDrag("LeftButton")
    windowFrame:SetScript("OnDragStart", function(self) if not (ns.db and ns.db.locked) then self:StartMoving() end end)
    windowFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local anchorTarget, _, relativePoint, coordX, coordY = self:GetPoint(1)
        if ns.db then
            ns.db.frames = ns.db.frames or {}
            ns.db.frames.arrow = { anchorTarget, relativePoint, coordX, coordY }
        end
    end)
    local coordPos = ns.db and ns.db.frames and ns.db.frames.arrow
    if coordPos then windowFrame:SetPoint(coordPos[1], UIParent, coordPos[2], coordPos[3], coordPos[4]) else windowFrame:SetPoint("TOP", 0, -190) end
    windowFrame.title = windowFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    windowFrame.title:SetPoint("TOP", 0, -5)
    windowFrame.arrow = windowFrame:CreateTexture(nil, "ARTWORK")
    windowFrame.arrow:SetTexture(ARROW)
    windowFrame.arrow:SetSize(48, 48)
    windowFrame.arrow:SetPoint("TOP", 0, -20)
    windowFrame.text = windowFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    windowFrame.text:SetPoint("TOP", windowFrame.arrow, "BOTTOM", 0, -2)
    windowFrame.text:SetWidth(160)
    local stop = CreateFrame("Button", nil, windowFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    stop:SetSize(20, 16)
    if stop.SetBackdrop then
        stop:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        stop:SetBackdropColor(0.227, 0.110, 0.118, 0.96)
        stop:SetBackdropBorderColor(0.878, 0.388, 0.361, 1.00)
    end
    local stopLabel = stop:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    stopLabel:SetPoint("CENTER")
    stopLabel:SetTextColor(1.00, 0.96, 0.95, 1.00)
    stopLabel:SetText("X")
    stop.label = stopLabel
    stop:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.36, 0.14, 0.15, 1.00)
            self:SetBackdropBorderColor(0.95, 0.45, 0.42, 1.00)
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.TIP_ARROW_STOP, 1, 1, 1)
        GameTooltip:AddDoubleLine(" ", "BayzUI - Dungeon Guide", 0, 0, 0, 0.5, 0.5, 0.5)
        GameTooltip:Show()
        if _G.BayzUITooltipTagSizer and _G.BayzUITooltipTagSizer.Refit then pcall(_G.BayzUITooltipTagSizer.Refit, GameTooltip) end
    end)
    stop:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.227, 0.110, 0.118, 0.96)
            self:SetBackdropBorderColor(0.878, 0.388, 0.361, 1.00)
        end
        GameTooltip:Hide()
    end)
    stop:SetPoint("TOPRIGHT", -2, -2)
    stop:SetScript("OnClick", function() ns.StopEntrance() end)
    if ns.Skin and ns.Skin.Button then ns.Skin.Button(stop, "red") end
    windowFrame.stop = stop
    windowFrame.title:ClearAllPoints()
    windowFrame.title:SetPoint("TOPLEFT", 6, -5)
    windowFrame.title:SetPoint("TOPRIGHT", stop, "TOPLEFT", -4, -3)
    windowFrame.title:SetJustifyH("CENTER")
    if windowFrame.title.SetWordWrap then windowFrame.title:SetWordWrap(false) end
    windowFrame:SetScript("OnUpdate", function(_, elapsed)
        elapsedAcc = elapsedAcc + elapsed
        if elapsedAcc < 0.1 then return end
        elapsedAcc = 0
        local isCallOk, errorObj = pcall(EntranceArrowNavigator.updateFrameOnTick)
        if not isCallOk and ns.db.debug then ns.Print(errorObj) end
    end)
end

local function sharedWaypointArrow()
    local arrow = _G.BayzUI_WaypointArrow or ns.WaypointArrow
    if type(arrow) == "table" and type(arrow.Refresh) == "function" then return arrow end
    return nil
end

local function tryStartSharedArrow(e, name)
    local arrow = sharedWaypointArrow()
    if not arrow then return false end
    local shared = rawget(_G, "BayzUI_SharedData")
    if type(shared) == "table" and shared.waypointArrow == false then return false end
    if not (C_Map and type(C_Map.SetUserWaypoint) == "function"
        and UiMapPoint and type(UiMapPoint.CreateFromCoordinates) == "function") then
        return false
    end
    local mapID = tonumber(e and e.map)
    local ex, ey = tonumber(e and e.x), tonumber(e and e.y)
    if not (mapID and ex and ey) then return false end
    if type(C_Map.CanSetUserWaypointOnMap) == "function" then
        local okCan, canSet = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
        if okCan and canSet == false then return false end
    end
    local okPt, pt = pcall(UiMapPoint.CreateFromCoordinates, mapID, ex / 100, ey / 100)
    if not okPt or not pt then return false end
    if windowFrame then windowFrame:Hide() end
    local okSet = pcall(C_Map.SetUserWaypoint, pt)
    if not okSet then return false end
    if type(C_Map.HasUserWaypoint) == "function" then
        local okHas, has = pcall(C_Map.HasUserWaypoint)
        if okHas and has == false then return false end
    end
    if C_SuperTrack and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end
    if type(arrow.SetLabel) == "function" then
        pcall(arrow.SetLabel, name, "BayzUI - Dungeon Guide")
    end
    pcall(arrow.Refresh)
    return true
end

ns.PointSharedArrow = tryStartSharedArrow

function ns.WaypointNow()
    if not (C_Map and C_Map.HasUserWaypoint and C_Map.GetUserWaypoint) then return end
    if not ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_Map.HasUserWaypoint)) then return end
    local point = ns.UnwrapSafeValue(C_Map.GetUserWaypoint)
    local pos = type(point) == "table" and point.position or nil
    if type(pos) ~= "table" then return end
    return ns.CoerceSafeNumber(point.uiMapID), ns.CoerceSafeNumber(pos.x), ns.CoerceSafeNumber(pos.y)
end

-- false when the player has set another waypoint since: theirs stays
function ns.WaypointStillAt(wantMap, wantX, wantY)
    local map, x, y = ns.WaypointNow()
    if not (map and x and y and wantMap) then return true end
    return map == wantMap and math.abs(x - wantX) < 0.002 and math.abs(y - wantY) < 0.002
end
ns.PlayerMapSpot = EntranceArrowNavigator.resolvePlayerMapPos
ns.WorldFromMap = EntranceArrowNavigator.resolveWorldPos
ns.ZoneName = EntranceArrowNavigator.resolveZoneName

function ns.ClearSharedArrow()
    local arrow = sharedWaypointArrow()
    if arrow and type(arrow.SetLabel) == "function" then pcall(arrow.SetLabel, nil) end
    if C_Map and type(C_Map.ClearUserWaypoint) == "function" then pcall(C_Map.ClearUserWaypoint) end
    if arrow then pcall(arrow.Refresh) end
end

function ns.StartEntrance(d, entrance)
    d = d or unitState.viewed or unitState.current or ns.Dungeons[1]
    if not d then return end
    local e = entrance or EntranceArrowNavigator.resolveDungeonEntrancePoint(d)
    if not e then
        ns.Print(L.ENTRANCE_UNKNOWN)
        return
    end

    if ns.QuestPickup then ns.QuestPickup.Release() end
    targetKey = d
    targetEntrance = (e and e.isSpiritShortcut and e) or (d.alternateEntrance and (e == d.entrance or e == d.alternateEntrance) and e) or nil
    entCacheMap, entCacheWPos, lastArrowText = nil, nil, nil
    local name = translationHelper(ns.EntranceName(d, e))
    if tryStartSharedArrow(e, name) then
        usedSharedArrow = true
        pinMap, pinX, pinY = tonumber(e.map), tonumber(e.x) / 100, tonumber(e.y) / 100
    else
        usedSharedArrow = false
        if not windowFrame then EntranceArrowNavigator.createPrimaryWidget() end
        windowFrame.title:SetText(name)
        windowFrame:Show()
    end
    ns.Print(L.ENTRANCE_START:format(name) .. " " .. translationHelper(e.zone) .. (" %.1f, %.1f"):format(e.x, e.y))
    if e.note then ns.Print(translationHelper(e.note)) end
end

function ns.StopEntrance(quiet)
    targetKey, targetEntrance = nil, nil
    if usedSharedArrow then
        usedSharedArrow = false
        if ns.WaypointStillAt(pinMap, pinX, pinY) then ns.ClearSharedArrow() end
    end
    if windowFrame then windowFrame:Hide() end
    if not quiet then ns.Print(L.ENTRANCE_STOP) end
end

function ns.EntranceActive()
    if not targetKey then return false end
    if usedSharedArrow and C_Map and type(C_Map.HasUserWaypoint) == "function" then
        local okHas, has = pcall(C_Map.HasUserWaypoint)
        if (okHas and has == false) or not ns.WaypointStillAt(pinMap, pinX, pinY) then
            targetKey, targetEntrance, usedSharedArrow = nil, nil, false
            return false
        end
    end
    return true
end

function ns.StopEntranceIfInside()
    if targetKey then ns.StopEntrance(true) end
end

function ns.SaveEntranceHere(d)
    d = d or targetKey or unitState.viewed
    if not d then return end
    local _, itype = ns.InstanceInfo()
    local map, coordX, coordY = EntranceArrowNavigator.resolvePlayerMapPos()
    if (itype and itype ~= "none") or not map then ns.Print(L.ENTRANCE_NOPOS); return end
    ns.db.entrances[d.key] = { map = map, x = coordX * 100, y = coordY * 100, zone = { ko = EntranceArrowNavigator.resolveZoneName(map), en = EntranceArrowNavigator.resolveZoneName(map) } }
    if targetKey == d then targetEntrance = nil end
    if ns.RefreshWorldMap then ns.RefreshWorldMap() end
    ns.Print(L.ENTRANCE_SET:format(translationHelper(d.name), coordX * 100, coordY * 100))
end

function ns.SaveSpiritShortcutHere(d)
    d = d or (unitState.viewed and unitState.viewed.spiritShortcut and unitState.viewed) or (ns.DungeonByKey and ns.DungeonByKey["barrow-deeps"])
    if not d then return false end
    local _, itype = ns.InstanceInfo()
    local map, coordX, coordY = EntranceArrowNavigator.resolvePlayerMapPos()
    if (itype and itype ~= "none") or not map then
        ns.Print(L.ENTRANCE_NOPOS)
        return false
    end
    if type(ns.db.spiritShortcuts) ~= "table" then ns.db.spiritShortcuts = {} end
    local z = EntranceArrowNavigator.resolveZoneName(map)
    ns.db.spiritShortcuts[d.key] = { map = map, x = coordX * 100, y = coordY * 100, zone = { ko = z, en = z } }
    if ns.RefreshWorldMap then ns.RefreshWorldMap() end
    if ns.RefreshMap then ns.RefreshMap() end
    local sc = ns.GetSpiritShortcut(d)
    local lbl = translationHelper((sc and sc.label) or d.name)
    ns.Print((L.SPIRIT_SET or "%s pin saved: %.1f, %.1f"):format(lbl, coordX * 100, coordY * 100))
    return true
end

function ns.ClearSpiritShortcut(d)
    d = d or (unitState.viewed and unitState.viewed.spiritShortcut and unitState.viewed) or (ns.DungeonByKey and ns.DungeonByKey["barrow-deeps"])
    if not (d and ns.db and type(ns.db.spiritShortcuts) == "table") then return false end
    ns.db.spiritShortcuts[d.key] = nil
    if ns.RefreshWorldMap then ns.RefreshWorldMap() end
    if ns.RefreshMap then ns.RefreshMap() end
    ns.Print(L.SPIRIT_CLEARED or "Spirit teleport pin reset to default.")
    return true
end

local BossAreas = {}
ns.BossAreas = BossAreas
local BOSS_CLASSES = { worldboss = true, rare = true, rareelite = true }
local MAX_PEERS = 20
local MAX_AREAS = 4

BossAreas.version = 0
function BossAreas.touch()
    BossAreas.version = BossAreas.version + 1
end

function BossAreas.store()
    if ns.Share and ns.Share.Store then
        local ok, s = pcall(ns.Share.Store, "B")
        if ok and type(s) == "table" then return s end
    end
    local db = ns.db
    if type(db) ~= "table" then return nil end
    db.bossAreas = type(db.bossAreas) == "table" and db.bossAreas or {}
    return db.bossAreas
end

function BossAreas.isStepNpc(npcID)
    local d = unitState.current
    if not d then return false end
    for _, step in ipairs(d.steps or {}) do
        if (step.kind == "boss" or step.kind == "rare") and step.npc then
            for _, id in ipairs(step.npc) do
                if id == npcID then return true end
            end
        end
    end
    return false
end

function BossAreas.isBossUnit(npcID)
    for _, unit in ipairs({ "target", "mouseover" }) do
        if ns.UnitNpcID(unit) == npcID then
            local class = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitClassification, unit))
            local level = ns.CoerceSafeNumber(ns.UnwrapSafeValue(UnitLevel, unit))
            if (class and BOSS_CLASSES[class]) or level == -1 then return true end
        end
    end
    return false
end

function BossAreas.currentArea()
    for _, api in ipairs({ "GetSubZoneText", "GetMinimapZoneText" }) do
        local text = ns.CoerceSafeString(ns.UnwrapSafeValue(_G[api]))
        if text and text ~= "" and not text:find("[,;|]") and #text < 120 then return text end
    end
end

function BossAreas.record(npcID, instanceID)
    local area = BossAreas.currentArea()
    if not area then return end
    local s = BossAreas.store()
    if not s then return end
    local key = tostring(npcID)
    local row = type(s[key]) == "table" and s[key] or {}
    s[key] = row
    row.i = instanceID
    row.own = type(row.own) == "table" and row.own or {}
    if not row.own[area] then
        local n = 0
        for _ in pairs(row.own) do n = n + 1 end
        if n >= MAX_AREAS then return end
    end
    row.own[area] = math.min((row.own[area] or 0) + 1, 99)
    BossAreas.touch()
end

function BossAreas.onLoot()
    local _, itype, instanceID = ns.InstanceInfo()
    if not itype or itype == "none" or not instanceID then return end
    local slots = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetNumLootItems))
    if not slots or slots < 1 or slots > 100 then return end
    local seen = {}
    for slot = 1, slots do
        local sources = { ns.UnwrapSafeValue(GetLootSourceInfo, slot) }
        for k = 1, #sources, 2 do
            local npcID = ns.NpcIDFromGUID(sources[k])
            if npcID and not seen[npcID] then
                seen[npcID] = true
                if BossAreas.isStepNpc(npcID) or BossAreas.isBossUnit(npcID) then BossAreas.record(npcID, instanceID) end
            end
        end
    end
end

local MIN_PLAYERS = 2
local OWN = {}
local picked, pickedVersion, pickedAt = {}, -1, 0

function BossAreas.isMainName(d, area)
    local z = ns.Normalize(area)
    if not z or z == "" then return true end
    if ns.IsMainDungeonZone and ns.IsMainDungeonZone(d, z) then return true end
    for _, name in ipairs(d.resetNames or {}) do
        if ns.Normalize(name) == z then return true end
    end
    for _, id in ipairs(d.instanceIDs or {}) do

        if ns.Normalize(ns.CoerceSafeString(ns.UnwrapSafeValue(GetRealZoneText, id))) == z then return true end
    end
    return false
end

function BossAreas.pick(d, step)
    local s = BossAreas.store()
    if type(s) ~= "table" then return false end
    local inst, anyInst = {}, false
    for _, id in ipairs(d.instanceIDs or {}) do inst[id], anyInst = true, true end
    local tally, order = {}, {}
    local function add(area, who)
        if type(area) ~= "string" or area == "" then return end
        local t = tally[area]
        if not t then
            t = { area = area, n = 0, got = 0, seen = {} }
            tally[area] = t
            order[#order + 1] = t
        end
        if t.seen[who] then return end
        t.seen[who] = true
        t.n = t.n + 1
        if who == OWN then t.own = true else t.got = t.got + 1 end
    end
    for _, npc in ipairs(step.npc) do
        local row = s[tostring(npc)]
        local rowInst = type(row) == "table" and tonumber(row.i)
        if type(row) == "table" and not (anyInst and rowInst and not inst[rowInst]) then
            for area in pairs(type(row.own) == "table" and row.own or {}) do add(area, OWN) end
            for who, v in pairs(type(row.peers) == "table" and row.peers or {}) do
                if type(v) == "string" then
                    add(v, who)
                elseif type(v) == "table" then
                    for area, on in pairs(v) do
                        if on then add(area, who) end
                    end
                end
            end
        end
    end
    local best
    for _, t in ipairs(order) do
        if (t.own or t.got >= MIN_PLAYERS) and not BossAreas.isMainName(d, t.area) then
            if not best or t.n > best.n
                or (t.n == best.n and ((t.own and not best.own) or (t.own == best.own and t.area < best.area))) then
                best = t
            end
        end
    end
    if not best then return false end
    return { area = best.area, n = best.n, got = best.got }
end

function BossAreas.stepArea(d, step)
    if type(d) ~= "table" or type(step) ~= "table" or type(step.npc) ~= "table" then return nil end
    if step.kind ~= "boss" and step.kind ~= "rare" then return nil end

    local now = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime)) or 0
    if pickedVersion ~= BossAreas.version or now - pickedAt > 60 or now < pickedAt then
        picked, pickedVersion, pickedAt = {}, BossAreas.version, now
    end
    local hit = picked[step]
    if hit == nil then
        local ok, res = pcall(BossAreas.pick, d, step)
        hit = (ok and res) or false
        picked[step] = hit
    end
    if not hit then return nil end
    return hit.area, hit.n, hit.got
end

function BossAreas.usedCount()
    local n = 0
    for _, d in ipairs(ns.Dungeons or {}) do
        for _, step in ipairs(d.steps or {}) do
            local area, _, got = BossAreas.stepArea(d, step)
            if area and got and got > 0 then n = n + 1 end
        end
    end
    return n
end

if ns.Share and ns.Share.RegisterKind then
    ns.Share.RegisterKind("B", {
        localized = true,
        budgetOwn = true,
        own = function(pause)
            local out = {}
            for npc, row in pairs(BossAreas.store() or {}) do
                if type(row) == "table" and type(row.own) == "table" and tonumber(npc) and tonumber(row.i) then
                    for area, count in pairs(row.own) do
                        if type(area) == "string" and type(count) == "number" then

                            out[#out + 1] = string.format("%d,%d,%d,%s", tonumber(npc), tonumber(row.i), 1, area)
                        end
                    end
                end
                if pause then pause() end
            end
            return out
        end,
        receive = function(body, hash)
            local npc, inst, area = body:match("^(%d+),(%d+),%d+,([^,;|]+)$")
            npc, inst = tonumber(npc), tonumber(inst)
            if not (npc and inst and area) or npc < 1 or npc > 10000000 or inst < 1 or inst > 100000 or #area >= 120 then return false end
            local s = BossAreas.store()
            if not s then return false end
            local key = tostring(npc)
            local row = type(s[key]) == "table" and s[key] or {}
            s[key] = row
            row.i = row.i or inst
            row.peers = type(row.peers) == "table" and row.peers or {}
            local h = tostring(hash or "?")

            local mine = row.peers[h]
            if type(mine) == "string" then mine = { [mine] = true } end
            if type(mine) == "table" and mine[area] then return false end
            if type(mine) ~= "table" then
                local n = 0
                for _ in pairs(row.peers) do n = n + 1 end
                if n >= MAX_PEERS then return false end
                mine = {}
            else
                local n = 0
                for _ in pairs(mine) do n = n + 1 end
                if n >= MAX_AREAS then return false end
            end
            mine[area] = true
            row.peers[h] = mine
            BossAreas.touch()
            return true
        end,

        used = function()
            local ok, n = pcall(BossAreas.usedCount)
            return ok and n or 0
        end,
    })
end

do
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function() pcall(BossAreas.onLoot) end)
    pcall(f.RegisterEvent, f, "LOOT_OPENED")
end
