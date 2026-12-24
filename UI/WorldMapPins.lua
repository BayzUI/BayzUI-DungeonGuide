local _, ns = ...

local function bzMapOn(sharedOnly)
    local share = _G.BayzUI_Share
    local fn = type(share) == "table" and share[sharedOnly and "SharedMarksOn" or "MapMarksOn"]
    if type(fn) ~= "function" then return true end
    local ok, on = pcall(fn)
    return not ok or on ~= false
end
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall

local function acquirePin(map, template, ...)
    local pad = ns.GamePad
    if pad and pad.AcquireMapPin then return pad.AcquireMapPin(map, template, ...) end
    return map:AcquirePin(template, ...)
end
local function removePins(map, template)
    local pad = ns.GamePad
    if pad and pad.RemoveMapPins then return pad.RemoveMapPins(map, template) end
    map:RemoveAllPinsByTemplate(template)
end

local WorldMapPinProvider = ns.WorldMapPinProvider or {}
ns.WorldMapPinProvider = WorldMapPinProvider
local L, translationHelper = ns.L, ns.GetLocalizedText
local TEMPLATE = "BayzUIRouteGuideWorldPinTemplate"
local WorldMapDataProvider
local PinMixin, MapDataProvider = {}, {}
BayzUIRouteGuideWorldPinMixin = PinMixin

local mapPinFront
local combatPinResumeFrame
local pendingCombatRefresh = false
local pendingCombatProvider
local pendingCombatRestore = {}

local function inCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, locked = pcall(InCombatLockdown)
    return ok and locked and true or false
end

local function hideTooltip()
    if type(GameTooltip_Hide) == "function" then
        GameTooltip_Hide()
    elseif GameTooltip and GameTooltip.Hide then
        GameTooltip:Hide()
    end
end

local function ensureCombatPinResume()
    if combatPinResumeFrame or type(CreateFrame) ~= "function" then return end
    combatPinResumeFrame = CreateFrame("Frame")
    pcall(combatPinResumeFrame.RegisterEvent, combatPinResumeFrame, "PLAYER_REGEN_ENABLED")
    combatPinResumeFrame:SetScript("OnEvent", function()
        if inCombat() then return end
        for pin in pairs(pendingCombatRestore) do
            pendingCombatRestore[pin] = nil
            local hovered = pin.IsMouseOver and ns.IsTruthySafeValue(ns.UnwrapSafeValue(pin.IsMouseOver, pin))
            if not hovered then
                mapPinFront().Restore(pin)
            end
        end
        if pendingCombatRefresh then
            local provider = pendingCombatProvider or WorldMapDataProvider
            pendingCombatRefresh = false
            pendingCombatProvider = nil
            if provider then
                local map = (provider.GetMap and provider:GetMap()) or WorldMapFrame
                if not map or ns.IsTruthySafeValue(ns.UnwrapSafeValue(map.IsShown, map)) then
                    provider:RefreshAllData(true)
                end
            end
        end
    end)
end

local function deferCombatRefresh(provider)
    pendingCombatRefresh = true
    if provider then pendingCombatProvider = provider end
    ensureCombatPinResume()
end

local function restorePinFront(pin)
    if not pin then return end
    mapPinFront().Restore(pin)
    if inCombat() and pin.bzBaseLevel ~= nil then
        pendingCombatRestore[pin] = true
        ensureCombatPinResume()
    end
end

function WorldMapPinProvider.resolveDungeonEntrancePoint(d)
    return ns.GetDungeonEntrances(d)
end

function WorldMapPinProvider.resolveMapInfo(id)
    local apiInfo = ns.UnwrapSafeValue(C_Map and C_Map.GetMapInfo, id)
    if ns.IsReadableValue(apiInfo) and type(apiInfo) == "table" then return apiInfo end
end

function WorldMapPinProvider.normalizePointCoordinates(pos)
    if not ns.IsReadableValue(pos) or not pos then return end
    local coordX, coordY = ns.UnwrapSafeValue(pos.GetXY, pos)
    return ns.CoerceSafeNumber(coordX), ns.CoerceSafeNumber(coordY)
end

function WorldMapPinProvider.isMapEligibleForPins(e, mapID)
    if not e then return end
    local sourceVal, coordX, coordY = ns.CoerceSafeNumber(e.map), ns.CoerceSafeNumber(e.x), ns.CoerceSafeNumber(e.y)
    if not sourceVal or not coordX or not coordY or coordX < 0 or coordX > 100 or coordY < 0 or coordY > 100 then return end
    coordX, coordY = coordX / 100, coordY / 100
    if sourceVal == mapID then return coordX, coordY end
    local current, visitedMap, ancestor = sourceVal, {}, false
    for _ = 1, 20 do
        if current == mapID then ancestor = true; break end
        if visitedMap[current] then break end
        visitedMap[current] = true
        local apiInfo = WorldMapPinProvider.resolveMapInfo(current)
        current = apiInfo and ns.CoerceSafeNumber(apiInfo.parentMapID)
        if not current or current == 0 then break end
    end
    if not ancestor then return end
    local minX, maxX, minY, maxY = ns.UnwrapSafeValue(C_Map.GetMapRectOnMap, sourceVal, mapID)
    minX, maxX, minY, maxY = ns.CoerceSafeNumber(minX), ns.CoerceSafeNumber(maxX), ns.CoerceSafeNumber(minY), ns.CoerceSafeNumber(maxY)
    if minX and maxX and minY and maxY and maxX > minX and maxY > minY then
        coordX, coordY = minX + coordX * (maxX - minX), minY + coordY * (maxY - minY)
    elseif CreateVector2D then
        local continent, world = ns.UnwrapSafeValue(C_Map.GetWorldPosFromMapPos, sourceVal, CreateVector2D(coordX, coordY))
        continent = ns.CoerceSafeNumber(continent)
        if not continent or not ns.IsReadableValue(world) or not world then return end
        local result, pos = ns.UnwrapSafeValue(C_Map.GetMapPosFromWorldPos, continent, world, mapID)
        if ns.CoerceSafeNumber(result) ~= mapID then return end
        coordX, coordY = WorldMapPinProvider.normalizePointCoordinates(pos)
    else return end
    if coordX and coordY and coordX >= 0 and coordX <= 1 and coordY >= 0 and coordY <= 1 then return coordX, coordY end
end

function PinMixin:OnLoad()
    self:SetSize(16, 16)
    self:UseFrameLevelType("PIN_FRAME_LEVEL_DUNGEON_ENTRANCE")
    self:SetIgnoreGlobalPinScale(true)
    self:SetScalingLimits(1, 1, 1)
    self.icon = self:CreateTexture(nil, "ARTWORK")
    if self.icon.SetAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Dungeon") then
        self.icon:SetAtlas("Dungeon", false)
        self.icon:SetSize(20, 20)
    else
        self.icon:SetTexture("Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\dungeon_pin")
        self.icon:SetSize(15, 15)
    end
    self.icon:SetPoint("CENTER")
    self.count = self:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    self.count:SetPoint("TOPRIGHT", 2, 2)
    self.count:SetTextColor(0.3, 0.9, 1)

    local tag = CreateFrame("Frame", nil, self, "BackdropTemplate")
    if tag.SetBackdrop then
        tag:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        tag:SetBackdropColor(0.04, 0.05, 0.07, 0.72)
        tag:SetBackdropBorderColor(0.80, 0.64, 0.30, 0.50)
    end
    tag:SetHeight(WorldMapPinProvider.TAG_H)

    local pin = self
    if tag.EnableMouse then tag:EnableMouse(true) end
    tag:SetScript("OnEnter", function() pin:OnMouseEnter() end)
    tag:SetScript("OnLeave", function() pin:OnMouseLeave() end)
    tag:SetScript("OnMouseUp", function(_, button) pin:OnMouseClickAction(button) end)
    tag:Hide()
    self.tag = tag

    if ns.GamePad and ns.GamePad.MapMark then ns.GamePad.MapMark(tag) end
    self.label = tag:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local font = self.label:GetFont()
    self.label:SetFont(font, 11, "")
    self.label:SetTextColor(1.0, 0.86, 0.45)
    self.label:SetShadowColor(0, 0, 0, 1); self.label:SetShadowOffset(1, -1)
    self.label:SetJustifyH("LEFT")
    self.label:SetPoint("LEFT", tag, "LEFT", WorldMapPinProvider.TAG_PAD, 0)
    self.level = tag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.level:SetFont(font, 10, "")
    self.level:SetShadowColor(0, 0, 0, 1); self.level:SetShadowOffset(1, -1)
    self.level:SetPoint("LEFT", self.label, "RIGHT", 4, 0)
    if self.HookScript then
        self:HookScript("OnHide", function(f)
            if f.OnHide then f:OnHide() end
        end)
    elseif self.SetScript then
        self:SetScript("OnHide", function(f)
            if f.OnHide then f:OnHide() end
        end)
    end
end

WorldMapPinProvider.TAG_H = 17
WorldMapPinProvider.TAG_PAD = 5

function WorldMapPinProvider.levelColor(levels)
    local low, high = tostring(levels or ""):match("(%d+)%D+(%d+)")
    low, high = tonumber(low), tonumber(high)
    if not low then
        low = tonumber(tostring(levels or ""):match("(%d+)"))
        high = low
    end
    local level = ns.CoerceSafeNumber(ns.UnwrapSafeValue(UnitLevel, "player"))
    if not (low and level) then return 0.85, 0.85, 0.85 end
    if level < low - 3 then return 1.00, 0.38, 0.30 end
    if level < low then return 1.00, 0.62, 0.25 end
    if level <= high then return 0.45, 0.90, 0.45 end
    return 0.62, 0.62, 0.62
end

function PinMixin:OnAcquired(group)
    self:SetMouseClickEnabled(true)
    self:SetMouseMotionEnabled(true)
    self.entries = group.entries
    self.entrances = group.entrances
    self.count:SetText(#self.entries > 1 and tostring(#self.entries) or "")
    local nameText = translationHelper(ns.EntranceName(self.entries[1], self.entrances and self.entrances[1]))
    local levels = self.entries[1].levels
    if #self.entries > 1 then
        nameText = L.WORLD_PIN_GROUP:format(nameText, #self.entries - 1)
        levels = nil
    elseif not ns.db.worldMapLevels or type(levels) ~= "string" or levels == "" then
        levels = nil
    end
    self.label:SetWidth(0); self.label:SetText(nameText)
    self.level:SetText(levels or "")
    self.level:SetShown(levels ~= nil)
    if levels then self.level:SetTextColor(WorldMapPinProvider.levelColor(levels)) end
    local nameW = ns.CoerceSafeNumber(ns.UnwrapSafeValue(self.label.GetStringWidth, self.label)) or 80
    local levelW = levels and (ns.CoerceSafeNumber(ns.UnwrapSafeValue(self.level.GetStringWidth, self.level)) or 30) + 4 or 0
    self.tag:SetWidth(math.ceil(nameW + levelW + WorldMapPinProvider.TAG_PAD * 2))
    self.tag:Hide()
    self:SetPosition(group.x, group.y)
    self:ApplyCurrentScale()
end

function PinMixin:ShouldMouseButtonBePassthrough(button) return button ~= "LeftButton" end

function PinMixin:SetPassThroughButtons(...)
    if inCombat() then return end
    getmetatable(self).__index.SetPassThroughButtons(self, ...)
end

function PinMixin:SetPropagateMouseClicks(...)
    if inCombat() then return end
    getmetatable(self).__index.SetPropagateMouseClicks(self, ...)
end

function PinMixin:SetPropagateMouseMotion(...)
    if inCombat() then return end
    getmetatable(self).__index.SetPropagateMouseMotion(self, ...)
end

mapPinFront = function()
    local f = _G.BayzUIMapPinFront
    if type(f) == "table" and (tonumber(f.v) or 0) >= 2 then return f end
    f = { v = 2 }
    local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
        FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
    function f.Restore(pin)
        if not pin or (type(InCombatLockdown) == "function" and InCombatLockdown()) then return end
        if pin.bzBaseLevel ~= nil then
            if pin.bzBaseStrata then pcall(pin.SetFrameStrata, pin, pin.bzBaseStrata) end

            if pin:GetFrameLevel() == pin.bzFrontLevel then pcall(pin.SetFrameLevel, pin, pin.bzBaseLevel) end
        end
        pin.bzBaseLevel, pin.bzBaseStrata, pin.bzFrontLevel = nil, nil, nil
        if f.pin == pin then f.pin = nil end
    end
    function f.Raise(pin)
        if not pin or (type(InCombatLockdown) == "function" and InCombatLockdown()) then return end
        if f.pin == pin then
            if pin:GetFrameLevel() == pin.bzFrontLevel then return end

            pin.bzBaseLevel = pin:GetFrameLevel()
        else
            if f.pin then f.Restore(f.pin) end
            pin.bzBaseLevel, pin.bzBaseStrata = pin:GetFrameLevel(), pin:GetFrameStrata()
            f.pin = pin
        end

        if (STRATA[pin.bzBaseStrata] or 0) < STRATA.HIGH then pcall(pin.SetFrameStrata, pin, "HIGH") end
        local parent = pin:GetParent()
        pcall(pin.SetFrameLevel, pin, ((parent and parent:GetFrameLevel()) or 0) + 1200)
        pin.bzFrontLevel = pin:GetFrameLevel()
    end
    _G.BayzUIMapPinFront = f
    return f
end

function PinMixin:OnMouseEnter()
    mapPinFront().Raise(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("BayzUI - Dungeon Guide", 1, 0.82, 0)

    local rows = {}
    for i, d in ipairs(self.entries) do
        local e = self.entrances and self.entrances[i] or WorldMapPinProvider.resolveDungeonEntrancePoint(d)
        local apiInfo = e and WorldMapPinProvider.resolveMapInfo(e.map)
        local place = e and ((apiInfo and ns.CoerceSafeString(apiInfo.name) or (e.zone and translationHelper(e.zone)) or "")
            .. ("  %.1f, %.1f"):format(e.x, e.y)) or nil
        local note = e and e.note and translationHelper(e.note) or nil
        local name = (e and e.isSpiritShortcut and ns.EntranceName(d, e)) or (d.alternateEntrance and ns.EntranceName(d, e)) or d.name
        rows[i] = { name = name, levels = e and e.isSpiritShortcut and "" or d.levels, place = place, note = note, spirit = e and e.isSpiritShortcut }
    end
    for i, row in ipairs(rows) do
        local titleText = translationHelper(row.name) .. (row.levels and row.levels ~= "" and ("  |cffffffff" .. row.levels .. "|r") or "")
        if row.spirit then
            GameTooltip:AddLine(titleText, 0.58, 0.88, 1.0, true)
        else
            GameTooltip:AddLine(titleText, 1, 0.82, 0, true)
        end
        local nextRow = rows[i + 1]
        local samePlace = nextRow and nextRow.place == row.place
        if not samePlace or nextRow.note ~= row.note then
            if row.place and not samePlace then GameTooltip:AddLine(row.place, 0.8, 0.8, 0.8, true) end
            if row.note then GameTooltip:AddLine(row.note, 0.8, 0.8, 0.8, true) end
        end
    end
    if L.WORLD_PIN_CLICK then GameTooltip:AddLine(L.WORLD_PIN_CLICK, 0.5, 0.8, 1, true) end
    GameTooltip:Show()
end

function PinMixin:OnMouseLeave()
    restorePinFront(self)
    hideTooltip()
end

function PinMixin:OnHide()
    restorePinFront(self)
    if GameTooltip and ns.IsTruthySafeValue(ns.UnwrapSafeValue(GameTooltip.IsOwned, GameTooltip, self)) then
        hideTooltip()
    end
end

function WorldMapPinProvider.setEntranceWaypoint(d, entrance)
    local e = entrance or WorldMapPinProvider.resolveDungeonEntrancePoint(d)
    local mapID, x, y = e and ns.CoerceSafeNumber(e.map), e and ns.CoerceSafeNumber(e.x), e and ns.CoerceSafeNumber(e.y)
    if not (mapID and x and y and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return end
    if C_Map.CanSetUserWaypointOnMap and not ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_Map.CanSetUserWaypointOnMap, mapID)) then return end
    local ok, point = pcall(UiMapPoint.CreateFromCoordinates, mapID, x / 100, y / 100)
    if not (ok and point) then return end
    if pcall(C_Map.SetUserWaypoint, point) and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    end

    local arrow = _G.BayzUI_WaypointArrow
    if type(arrow) == "table" and type(arrow.SetLabel) == "function" then
        pcall(arrow.SetLabel, translationHelper(ns.EntranceName(d, e)), "BayzUI - Dungeon Guide")
    end
end

function WorldMapPinProvider.activateDungeon(d, guide, entrance)
    if not d then return end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
    if guide then
        if ns.StartEntrance then ns.StartEntrance(d, entrance) end
        WorldMapPinProvider.setEntranceWaypoint(d, entrance)
    elseif ns.ShowMap then
        local state = ns.state
        if type(state) == "table" then
            state.viewed, state.selected, state.cardTrash = d, nil, nil
            state.page, state.pageManual = nil, false
        end
        ns.ShowMap(d)
    end
end

function PinMixin:OnMouseClickAction(button)
    if button and button ~= "LeftButton" then return end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then return end
    local entries = self.entries
    if not entries or #entries == 0 then return end
    local guide = IsShiftKeyDown and IsShiftKeyDown()
    if #entries == 1 or not (MenuUtil and MenuUtil.CreateContextMenu) then
        WorldMapPinProvider.activateDungeon(entries[1], guide, self.entrances and self.entrances[1])
        return
    end

    local entrances = self.entrances
    MenuUtil.CreateContextMenu(self, function(_, rootDescription)
        for i, d in ipairs(entries) do
            local e = entrances and entrances[i]
            local name = translationHelper(ns.EntranceName(d, e))
            if e and e.isSpiritShortcut then
                rootDescription:CreateButton("|cff94e0ff" .. name .. "|r", function()
                    WorldMapPinProvider.activateDungeon(d, true, e)
                end)
            else
                if d.alternateEntrance and e and e.zone then name = name .. " · " .. translationHelper(e.zone) end
                rootDescription:CreateButton(name .. "  |cffffffff" .. (d.levels or "") .. "|r", function()
                    WorldMapPinProvider.activateDungeon(d, guide, e)
                end)
            end
        end
        rootDescription:CreateDivider()
        rootDescription:CreateTitle("|cff8c8c8cBayzUI - Dungeon Guide|r")
    end)
end

function PinMixin:OnReleased()
    self.entries, self.entrances = nil, nil
    restorePinFront(self)
    if GameTooltip and ns.IsTruthySafeValue(ns.UnwrapSafeValue(GameTooltip.IsOwned, GameTooltip, self)) then hideTooltip() end
    if MapCanvasPinMixin and MapCanvasPinMixin.OnReleased then
        MapCanvasPinMixin.OnReleased(self)
    end
end

function WorldMapPinProvider.canvasSize(map)
    local canvasFrame = ns.UnwrapSafeValue(map.GetCanvas, map)
    local calculateCanvasScale = ns.CoerceSafeNumber(ns.UnwrapSafeValue(map.GetCanvasScale, map)) or 1
    if not canvasFrame or calculateCanvasScale <= 0 then return end
    local boxWidth, headerBar = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetWidth, canvasFrame)), ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetHeight, canvasFrame))
    if boxWidth and headerBar and boxWidth > 0 and headerBar > 0 then return boxWidth * calculateCanvasScale, headerBar * calculateCanvasScale end
end

function MapDataProvider:RemoveAllData()
    if inCombat() then
        deferCombatRefresh(self)
        return
    end
    local map = self:GetMap()
    if not map then return end
    for _, pin in ipairs(self.pins or {}) do
        restorePinFront(pin)
    end
    removePins(map, TEMPLATE)
    self.pins = {}
end

function MapDataProvider:RefreshAllData()
    if inCombat() then
        deferCombatRefresh(self)
        return
    end
    self:RemoveAllData()
    do
        local w, h = WorldMapPinProvider.canvasSize(self:GetMap())
        self.canvasKey = w and h and string.format("%.1f:%.1f", w, h) or nil
    end
    if not ns.db or not ns.db.worldMapPins or not bzMapOn() then return end
    local map = self:GetMap()
    local id = ns.CoerceSafeNumber(ns.UnwrapSafeValue(map.GetMapID, map))
    local apiInfo = id and WorldMapPinProvider.resolveMapInfo(id)
    local kind = apiInfo and ns.CoerceSafeNumber(apiInfo.mapType)

    local mapTypes = Enum and Enum.UIMapType or {}
    local worldType, continentType, zoneType = mapTypes.World or 1, mapTypes.Continent or 2, mapTypes.Zone or 3
    if kind ~= worldType and kind ~= continentType and kind ~= zoneType then return end
    local boxWidth, headerBar = WorldMapPinProvider.canvasSize(map)
    if not boxWidth then return end
    local groups = {}
    local function addEntrance(d, e)
        local coordX, coordY = WorldMapPinProvider.isMapEligibleForPins(e, id)
        if coordX then
            local group
            for _, greenVal in ipairs(groups) do
                if ((coordX - greenVal.x) * boxWidth)^2 + ((coordY - greenVal.y) * headerBar)^2 < 32^2 then group = greenVal; break end
            end
            if not group then group = { x = coordX, y = coordY, entries = {}, entrances = {} }; groups[#groups + 1] = group end
            group.entries[#group.entries + 1] = d
            group.entrances[#group.entries] = e
        end
    end
    for _, d in ipairs(ns.Dungeons) do
        local first, other = WorldMapPinProvider.resolveDungeonEntrancePoint(d)
        if first and (not ns.WorldMapMatches or ns.WorldMapMatches(d, first)) then addEntrance(d, first) end
        if other and (not ns.WorldMapMatches or ns.WorldMapMatches(d, other)) then addEntrance(d, other) end
        local spirit = ns.GetSpiritShortcut and ns.GetSpiritShortcut(d) or nil
        if spirit and (not ns.WorldMapMatches or ns.WorldMapMatches(d, spirit)) then addEntrance(d, spirit) end
    end
    for _, group in ipairs(groups) do self.pins[#self.pins + 1] = acquirePin(map, TEMPLATE, group) end
    self:PlaceLabels()
end

function MapDataProvider:PlaceLabels()
    if inCombat() then
        deferCombatRefresh(self)
        return
    end
    local boxWidth, headerBar = WorldMapPinProvider.canvasSize(self:GetMap())
    if not boxWidth then return end
    local used = {}
    local function canLabelFitWithoutOverlap(coordX, coordY, width, height)
        if coordX < 3 or coordY < 3 or coordX + width > boxWidth - 3 or coordY + height > headerBar - 3 then return false end

        for _, anchorTarget in ipairs(self.pins or {}) do
            local pxVal, pyVal = anchorTarget.normalizedX * boxWidth, anchorTarget.normalizedY * headerBar
            if coordX < pxVal + 10 and coordX + width > pxVal - 10 and coordY < pyVal + 10 and coordY + height > pyVal - 10 then return false end
        end
        for _, rowEntry in ipairs(used) do
            if coordX < rowEntry[3] and coordX + width > rowEntry[1] and coordY < rowEntry[4] and coordY + height > rowEntry[2] then return false end
        end
        return true
    end

    local GAP = 11
    for _, pinFrame in ipairs(self.pins or {}) do
        local tag = pinFrame.tag

        local separateDoor = pinFrame.entries and #pinFrame.entries == 1 and pinFrame.entries[1].alternateEntrance
        if not ns.db.worldMapLabels and not separateDoor then
            tag:Hide()
        else
            local coordX, coordY = pinFrame.normalizedX * boxWidth, pinFrame.normalizedY * headerBar
            local width = ns.CoerceSafeNumber(ns.UnwrapSafeValue(tag.GetWidth, tag)) or 100
            local height = WorldMapPinProvider.TAG_H
            local leftOut = pinFrame.normalizedX < 0.5
            local upOut = pinFrame.normalizedY < 0.5
            local outX = leftOut and (-GAP - width) or GAP
            local inX = leftOut and GAP or (-GAP - width)
            local outCornerX = leftOut and (-GAP - width + 3) or (GAP - 3)
            local inCornerX = leftOut and (GAP - 3) or (-GAP - width + 3)
            local outY = upOut and (-GAP - height) or GAP
            local inY = upOut and GAP or (-GAP - height)
            local outCornerY = upOut and (-GAP - height + 5) or (GAP - 5)
            local inCornerY = upOut and (GAP - 5) or (-GAP - height + 5)
            local candidates = {
                { outX, -height / 2 },
                { outCornerX, outCornerY },
                { outCornerX, inCornerY },
                { -width / 2, outY },
                { -width / 2, inY },
                { inX, -height / 2 },
                { inCornerX, outCornerY },
                { inCornerX, inCornerY },
            }
            local placed
            for _, offset in ipairs(candidates) do
                if canLabelFitWithoutOverlap(coordX + offset[1], coordY + offset[2], width, height) then
                    used[#used + 1] = { coordX + offset[1], coordY + offset[2], coordX + offset[1] + width, coordY + offset[2] + height }
                    tag:ClearAllPoints()
                    tag:SetPoint("TOPLEFT", pinFrame, "CENTER", offset[1], -offset[2])
                    placed = true
                    break
                end
            end
            tag:SetShown(placed == true)
        end
    end
end

function MapDataProvider:RefreshIfCanvasChanged()
    if inCombat() then
        deferCombatRefresh(self)
        return
    end
    local w, h = WorldMapPinProvider.canvasSize(self:GetMap())
    local key = w and h and string.format("%.1f:%.1f", w, h) or nil
    if key and key == self.canvasKey then return end
    self:RefreshAllData()
end
function MapDataProvider:OnCanvasScaleChanged() self:RefreshIfCanvasChanged() end
function MapDataProvider:OnCanvasSizeChanged() self:RefreshIfCanvasChanged() end
function MapDataProvider:OnHide()
    if ns.WorldMapControls and ns.WorldMapControls.panel then
        pcall(ns.WorldMapControls.panel.Hide, ns.WorldMapControls.panel)
    end
    for _, pin in ipairs(self.pins or {}) do
        restorePinFront(pin)
    end
end

local function attachMapLayer(map, layer)
    layer.owningMap = map
    layer.GetMap = function() return map end
    local function run(method, ...)
        if (method == "RefreshAllData" or method == "RemoveAllData" or method == "OnMapChanged"
            or method == "OnCanvasScaleChanged" or method == "OnCanvasSizeChanged" or method == "OnGlobalAlphaChanged")
            and inCombat() then
            deferCombatRefresh(layer)
            return
        end
        local fn = layer[method]
        if type(fn) == "function" then fn(layer, ...) end
    end
    hooksecurefunc(map, "OnMapChanged", function() run("OnMapChanged") end)
    for _, method in ipairs({ "OnCanvasScaleChanged", "OnCanvasSizeChanged", "SetGlobalAlpha" }) do
        if type(map[method]) == "function" then
            local target = method == "SetGlobalAlpha" and "OnGlobalAlphaChanged" or method
            hooksecurefunc(map, method, function() run(target) end)
        end
    end
    map:HookScript("OnShow", function() run("OnShow"); run("RefreshAllData", true) end)
    map:HookScript("OnHide", function() run("OnHide") end)
end

function ns.InitWorldMap()
    if WorldMapDataProvider or not ns.db or not WorldMapFrame or not MapCanvasDataProviderMixin or not MapCanvasPinMixin then return end
    ensureCombatPinResume()
    for lookupKey, value in pairs(MapCanvasPinMixin) do if PinMixin[lookupKey] == nil then PinMixin[lookupKey] = value end end
    WorldMapDataProvider = CreateFromMixins(MapCanvasDataProviderMixin, MapDataProvider)
    attachMapLayer(WorldMapFrame, WorldMapDataProvider)
    if ns.CreateWorldMapControls then ns.CreateWorldMapControls() end
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(WorldMapFrame.IsShown, WorldMapFrame)) then WorldMapDataProvider:RefreshAllData() end
end

function ns.RefreshWorldMap()
    ns.InitWorldMap()
    if ns.RefreshWorldMapControls then ns.RefreshWorldMapControls() end
    if WorldMapDataProvider and WorldMapFrame and ns.IsTruthySafeValue(ns.UnwrapSafeValue(WorldMapFrame.IsShown, WorldMapFrame)) then WorldMapDataProvider:RefreshAllData() end
end

_G.BayzUIRouteGuideWorldPinMixin = BayzUIRouteGuideWorldPinMixin

do
    local share = _G.BayzUI_Share
    if type(share) == "table" and type(share.RegisterCallback) == "function" then
        share.RegisterCallback("BayzUI-DungeonGuide-Marks", function(kinds)
            if type(kinds) ~= "table" or not kinds.mapMarks then return end
            if ns.RefreshWorldMap then pcall(ns.RefreshWorldMap) end
        end)
    end
end
