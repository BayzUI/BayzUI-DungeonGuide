local _, ns = ...

local CreateFrame = (ns.GamePad and ns.GamePad.MakeFrame) or CreateFrame
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall

local WorldMapDungeonSearch = ns.WorldMapDungeonSearch or {}
ns.WorldMapDungeonSearch = WorldMapDungeonSearch
local L, translationHelper = ns.L, ns.GetLocalizedText
local controls
ns.worldMapQuery = ""

local PANEL_WIDTH = 300
local combatResumeFrame
local pendingButtonArgs
local pendingPanelAnchor = false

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

local function isTooltipOwnedBy(frame)
    if not (frame and GameTooltip) then return false end
    if GameTooltip.IsOwned then
        local ok, owned = pcall(GameTooltip.IsOwned, GameTooltip, frame)
        if ok then return owned == true end
    end
    if GameTooltip.GetOwner then
        local ok, owner = pcall(GameTooltip.GetOwner, GameTooltip)
        if ok then return owner == frame end
    end
    return false
end

local function showRowTooltip(self)
    if not (self and self.dungeon and GameTooltip) then return end
    local d = self.dungeon
    local recordEntry = self.entrance
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(translationHelper(ns.EntranceName(d, recordEntry)), 0.918, 0.514, 0.494)
    if d.levels then
        GameTooltip:AddLine("Lv " .. d.levels, 0.929, 0.957, 0.969)
    end
    if recordEntry and recordEntry.zone then
        GameTooltip:AddLine(translationHelper(recordEntry.zone) .. (" (%.1f, %.1f)"):format(recordEntry.x or 0, recordEntry.y or 0), 0.655, 0.725, 0.773)
        if recordEntry.note then GameTooltip:AddLine(translationHelper(recordEntry.note), 0.8, 0.8, 0.8, true) end
    end
    local qTotal, qActive, qDone = 0, 0, 0
    for _, priorityQueue in ipairs(d.quests or {}) do
        if not ns.IsRouteStepVisibleOnFloor or ns.IsRouteStepVisibleOnFloor(priorityQueue) then
            qTotal = qTotal + 1
            local stateEntry = ns.QuestStatus and ns.QuestStatus(priorityQueue.id)
            if stateEntry == "done" then qDone = qDone + 1
            elseif stateEntry == "active" then qActive = qActive + 1 end
        end
    end
    if qTotal > 0 and L.WORLD_ROW_QUESTS then
        GameTooltip:AddLine(L.WORLD_ROW_QUESTS:format(qTotal, qActive, qDone), 0.95, 0.78, 0.35)
    end
    if L.WORLD_ROW_HINT then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.WORLD_ROW_HINT, 0.5, 0.8, 1, true)
    end
    GameTooltip:Show()
end

local function ensureCombatResume()
    if combatResumeFrame or type(CreateFrame) ~= "function" then return end
    combatResumeFrame = CreateFrame("Frame")
    pcall(combatResumeFrame.RegisterEvent, combatResumeFrame, "PLAYER_REGEN_ENABLED")
    combatResumeFrame:SetScript("OnEvent", function()
        if inCombat() then return end
        if pendingButtonArgs then
            local args = pendingButtonArgs
            pendingButtonArgs = nil
            WorldMapDungeonSearch.positionButton(args.c, args.x, args.y, args.save)
        end
        if pendingPanelAnchor then
            pendingPanelAnchor = false
            if controls and controls.panel then
                WorldMapDungeonSearch.anchorPanel(controls)
                if controls.panel:IsShown() then
                    ns.RefreshWorldMapControls()
                end
            end
        end
    end)
end

function WorldMapDungeonSearch.anchorPanel(c)
    if not (c and c.panel and c.button) then return end
    if inCombat() then
        pendingPanelAnchor = true
        ensureCombatResume()
        return
    end
    if c.panel.SetClampedToScreen then
        c.panel:SetClampedToScreen(true)
    end
    local btnCX, btnCY = ns.UnwrapSafeValue(c.button.GetCenter, c.button)
    btnCX, btnCY = ns.CoerceSafeNumber(btnCX), ns.CoerceSafeNumber(btnCY)
    local mapFrame = WorldMapFrame
    local mapCX, mapCY
    if mapFrame and mapFrame.GetCenter then
        mapCX, mapCY = ns.UnwrapSafeValue(mapFrame.GetCenter, mapFrame)
        mapCX, mapCY = ns.CoerceSafeNumber(mapCX), ns.CoerceSafeNumber(mapCY)
    end
    local btnScale = ns.CoerceSafeNumber(ns.UnwrapSafeValue(c.button.GetEffectiveScale, c.button))
    local mapScale = mapFrame and ns.CoerceSafeNumber(ns.UnwrapSafeValue(mapFrame.GetEffectiveScale, mapFrame))
    if btnCX and mapCX and btnScale and btnScale > 0 and mapScale and mapScale > 0 then
        btnCX = btnCX * btnScale
        mapCX = mapCX * mapScale
        if btnCY and mapCY then
            btnCY = btnCY * btnScale
            mapCY = mapCY * mapScale
        end
    end
    local openLeft = false
    if btnCX and mapCX then
        openLeft = btnCX > mapCX
    elseif c.buttonX and c.container then
        local cw = ns.CoerceSafeNumber(ns.UnwrapSafeValue(c.container.GetWidth, c.container))
        if cw and cw > 0 then
            openLeft = c.buttonX > (cw * 0.5)
        end
    end
    c.panel:ClearAllPoints()
    if openLeft then
        c.panel:SetPoint("TOPRIGHT", c.button, "TOPLEFT", -6, 0)
    elseif btnCY and mapCY and btnCY > mapCY then
        c.panel:SetPoint("TOPLEFT", c.button, "TOPRIGHT", 6, 0)
    else
        c.panel:SetPoint("BOTTOMLEFT", c.button, "BOTTOMRIGHT", 6, 0)
    end
end

function WorldMapDungeonSearch.hasAutoAlign()
    return not ns.db or ns.db.worldMapAutoAlign ~= false
end

function WorldMapDungeonSearch.positionButton(c, x, y, save)
    if not (c and c.button) then return end
    if inCombat() then
        pendingButtonArgs = { c = c, x = x, y = y, save = save }
        ensureCombatResume()
        return
    end
    local dock = _G.BayzUIWorldMapDock
    local container = (dock and dock:GetCanvas()) or c.container
    c.container = container
    if not container then return end
    if dock and dock.NormalizeButtonParent then
        dock:NormalizeButtonParent(c.button, container)
    end
    local boxWidth = ns.CoerceSafeNumber(ns.UnwrapSafeValue(container.GetWidth, container))
    local headerBar = ns.CoerceSafeNumber(ns.UnwrapSafeValue(container.GetHeight, container))
    if not boxWidth or not headerBar or boxWidth <= 0 or headerBar <= 0 then return end
    if WorldMapDungeonSearch.hasAutoAlign() and not save and not x and not y and dock then
        dock:Layout()
        return
    end
    local coordPos = (ns.db and ns.db.frames and ns.db.frames.worldMapTools) or {}
    x = x or (ns.CoerceSafeNumber(coordPos.x) or 0.04) * boxWidth
    y = y or (ns.CoerceSafeNumber(coordPos.y) or 0.22) * headerBar
    local mxVal, myVal = math.min(18, boxWidth / 2), math.min(18, headerBar / 2)
    x, y = math.max(mxVal, math.min(boxWidth - mxVal, x)), math.max(myVal, math.min(headerBar - myVal, y))
    c.button:SetSize(28, 28)
    c.button:ClearAllPoints(); c.button:SetPoint("CENTER", container, "BOTTOMLEFT", x, y)
    c.buttonX, c.buttonY = x, y
    if save and ns.db then
        ns.db.frames = ns.db.frames or {}
        ns.db.frames.worldMapTools = {x = x / boxWidth, y = y / headerBar}
    end
    if c.panel and c.panel:IsShown() then
        WorldMapDungeonSearch.anchorPanel(c)
    end
end

function WorldMapDungeonSearch.resolveCursor(c)
    local dock = _G.BayzUIWorldMapDock
    if dock and dock.GetCursorCanvasXY then
        local rx, ry = dock:GetCursorCanvasXY(c.button)
        if rx and ry then return rx, ry end
    end
    local x, y = ns.UnwrapSafeValue(GetCursorPosition)
    x, y = ns.CoerceSafeNumber(x), ns.CoerceSafeNumber(y)
    local calculateCanvasScale = ns.CoerceSafeNumber(ns.UnwrapSafeValue(c.button.GetEffectiveScale, c.button))
        or ns.CoerceSafeNumber(ns.UnwrapSafeValue(c.container.GetEffectiveScale, c.container))
    local left = ns.CoerceSafeNumber(ns.UnwrapSafeValue(c.container.GetLeft, c.container))
    local bottom = ns.CoerceSafeNumber(ns.UnwrapSafeValue(c.container.GetBottom, c.container))
    if x and y and calculateCanvasScale and calculateCanvasScale > 0 and left and bottom then
        return x / calculateCanvasScale - left, y / calculateCanvasScale - bottom
    end
end

function ns.WorldMapMatches(d, entrance)
    local query = ns.worldMapQuery or ""
    if query == "" then return true end
    if d.raidSize then query = query:gsub("입구$", ""):gsub("entrance$", "") end
    local values = ns.AllLocalizedTexts(d.name)
    values[#values + 1], values[#values + 2] = d.key, d.slug
    if d.raidSize then
        for _, alias in ipairs(d.nameMatch or {}) do values[#values + 1] = alias end
    end
    if entrance and d.alternateEntrance then
        for _, text in ipairs(ns.AllLocalizedTexts(ns.EntranceName(d, entrance))) do
            values[#values + 1] = text
        end
    end
    for _, value in ipairs(values) do
        local extractSafeTooltipText = ns.Normalize(value)
        if extractSafeTooltipText and extractSafeTooltipText:find(query, 1, true) then return true end
    end
    return false
end

function WorldMapDungeonSearch.launchDungeonOnWorldMap(d, entrance)
    if not d then return end
    local recordEntry = entrance
        or (ns.EntranceArrowNavigator and ns.EntranceArrowNavigator.resolveDungeonEntrancePoint and ns.EntranceArrowNavigator.resolveDungeonEntrancePoint(d))
        or (ns.GetDungeonEntrances and ns.GetDungeonEntrances(d))
    if not recordEntry then return end
    local entityID, x, y = ns.CoerceSafeNumber(recordEntry.map), ns.CoerceSafeNumber(recordEntry.x), ns.CoerceSafeNumber(recordEntry.y)
    if not entityID or entityID <= 0 or not x or not y or x < 0 or x > 100 or y < 0 or y > 100 then return end
    local apiInfo = ns.UnwrapSafeValue(C_Map and C_Map.GetMapInfo, entityID)
    if not ns.IsReadableValue(apiInfo) or type(apiInfo) ~= "table" then return end

    if inCombat() or (ns.InCombat and ns.InCombat()) then return end

    if ns.GamePad and ns.GamePad.IsActive() then return end

    if C_Map and C_Map.OpenWorldMap then pcall(C_Map.OpenWorldMap, entityID) end
end

function WorldMapDungeonSearch.locateDungeon()
    local query = ns.worldMapQuery or ""
    if query == "" then return end
    local first, firstDoor
    for _, d in ipairs(ns.Dungeons) do
        local primary, other = ns.GetDungeonEntrances(d)
        local matches = ns.WorldMapMatches(d, primary)
        local matchesOther = other and ns.WorldMapMatches(d, other)
        if matches or matchesOther then
            if not first then
                first = d

                if matches and not matchesOther then firstDoor = primary
                elseif not matches then firstDoor = other end
            end
            local values = ns.AllLocalizedTexts(d.name)
            values[#values + 1], values[#values + 2] = d.key, d.slug
            for _, value in ipairs(values) do
                if ns.Normalize(value) == query then return d end
            end
        end
    end
    return first, firstDoor
end

function WorldMapDungeonSearch.launchSearchRegion()
    local d, door = WorldMapDungeonSearch.locateDungeon()
    if d then WorldMapDungeonSearch.launchDungeonOnWorldMap(d, door) end
end

function WorldMapDungeonSearch.createActionButton(parent, extractSafeTooltipText, width, action)
    local buttonWidget = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    buttonWidget:SetSize(width, 20)
    if buttonWidget.SetBackdrop then
        buttonWidget:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        buttonWidget:SetBackdropColor(0.071, 0.094, 0.122, 0.96)
        buttonWidget:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        if ns.Skin then ns.Skin.Button(buttonWidget) end
    end
    local labelRegion = buttonWidget:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    labelRegion:SetPoint("CENTER")
    labelRegion:SetTextColor(0.929, 0.957, 0.969, 1.00)
    labelRegion:SetText(extractSafeTooltipText or "")
    buttonWidget.label = labelRegion

    function buttonWidget:SetText(txt)
        labelRegion:SetText(txt or "")
        ns.UIKit:SizeButtonToText(buttonWidget, labelRegion, width, buttonWidget.maxW or width, 10)
    end
    function buttonWidget:GetText() return labelRegion:GetText() end
    buttonWidget:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.18, 0.23, 0.29, 1.00)
            self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00)
        end
    end)
    buttonWidget:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.071, 0.094, 0.122, 0.96)
            self:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        end
    end)
    buttonWidget:SetScript("OnMouseDown", function() labelRegion:SetPoint("CENTER", 1, -1) end)
    buttonWidget:SetScript("OnMouseUp", function() labelRegion:SetPoint("CENTER", 0, 0) end)
    buttonWidget:SetScript("OnClick", action)
    return buttonWidget
end

local VISIBLE_DUNGEON_ROWS = 6

function ns.RefreshWorldMapControls()
    if not controls then return end
    if not controls.panel:IsShown() then return end
    if inCombat() then
        pendingPanelAnchor = true
        ensureCombatResume()
        return
    end
    local c = controls
    c.title:SetText("BayzUI - Dungeon Guide")
    if c.cfgBtn then c.cfgBtn:SetText(L.BTN_MENU) end
    if c.mapBtn then c.mapBtn:SetText(L.BTN_MAP) end
    if c.searchHint then
        local priorityQueue = c.search:GetText() or ""
        c.searchHint:SetText(L.BTN_PICK or "Search...")
        c.searchHint:SetShown(priorityQueue == "" and not c.search:HasFocus())
        if c.clear then c.clear:SetShown(priorityQueue ~= "") end
    end

    local matches, entrances = {}, {}
    for _, d in ipairs(ns.Dungeons) do
        local first, other = ns.GetDungeonEntrances(d)
        if ns.WorldMapMatches(d, first) then
            matches[#matches + 1] = d
            entrances[#matches] = first
        end
        if other and ns.WorldMapMatches(d, other) then
            matches[#matches + 1] = d
            entrances[#matches] = other
        end
    end
    c.matches = matches
    c.matchCount = #matches

    local maxScroll = math.max(0, #matches - VISIBLE_DUNGEON_ROWS)
    c.scrollOffset = math.max(0, math.min(c.scrollOffset or 0, maxScroll))

    for index = 1, VISIBLE_DUNGEON_ROWS do
        local rowEntry = c.rows[index]
        local d = matches[c.scrollOffset + index]
        local prevD, prevE = rowEntry.dungeon, rowEntry.entrance
        local nextE = d and entrances[c.scrollOffset + index] or nil
        if d then
            rowEntry:SetPoint("RIGHT", maxScroll > 0 and -12 or -6, 0)
            rowEntry.dungeon = d
            rowEntry.entrance = nextE
            local name = translationHelper(ns.EntranceName(d, rowEntry.entrance))
            rowEntry.name:SetText(name)
            rowEntry.lvl:SetText(d.levels or "")
            rowEntry:Show()
            if isTooltipOwnedBy(rowEntry) and (prevD ~= d or prevE ~= nextE) then
                if rowEntry.IsMouseOver and rowEntry:IsMouseOver() then
                    showRowTooltip(rowEntry)
                else
                    hideTooltip()
                end
            end
        else
            rowEntry.dungeon, rowEntry.entrance = nil, nil
            if isTooltipOwnedBy(rowEntry) then hideTooltip() end
            rowEntry:Hide()
        end
    end

    if #matches == 0 then
        c.emptyText:SetText(L.WORLD_NO_RESULT)
        c.emptyText:Show()
    else
        c.emptyText:Hide()
    end

    local rowsCount = math.min(VISIBLE_DUNGEON_ROWS, math.max(1, #matches))
    c.panel:SetHeight(64 + rowsCount * 20 + 6)
    if c.scrollBar then c.scrollBar:Sync() end
end

function ns.CreateWorldMapControls()
    if controls then return end
    controls = { rows = {}, scrollOffset = 0 }
    ns.WorldMapControls = controls
    local c = controls
    local container = (_G.BayzUIWorldMapDock and _G.BayzUIWorldMapDock:GetCanvas()) or WorldMapFrame.ScrollContainer or WorldMapFrame
    c.container = container
    local strata = ns.CoerceSafeString(ns.UnwrapSafeValue(WorldMapFrame.GetFrameStrata, WorldMapFrame)) or "HIGH"
    local level = ns.CoerceSafeNumber(ns.UnwrapSafeValue(WorldMapFrame.GetFrameLevel, WorldMapFrame)) or 0

    c.button = CreateFrame("Button", "BayzUI_DungeonGuideWorldMapButton", WorldMapFrame)
    c.button:SetSize(28, 28)
    local iconTex = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\icon"
    c.button.icon = c.button:CreateTexture(nil, "ARTWORK")
    c.button.icon:SetTexture(iconTex)
    c.button.icon:SetAllPoints()
    local highlight = c.button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture(iconTex)
    highlight:SetAllPoints()
    highlight:SetBlendMode("ADD"); highlight:SetAlpha(0.35)
    c.button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    c.button:RegisterForDrag("LeftButton")
    c.button:SetScript("OnMouseDown", function() c.ignoreClick = nil end)
    c.button:SetScript("OnClick", function(_, button)
        if c.ignoreClick then c.ignoreClick = nil; return end
        if inCombat() or (ns.InCombat and ns.InCombat()) then return end
        if button == "RightButton" then
            if ns.db then
                ns.db.worldMapAutoAlign = true
                if ns.db.frames then ns.db.frames.worldMapTools = nil end
            end
            if _G.BayzUIWorldMapDock then _G.BayzUIWorldMapDock:Layout() end
            ns.RefreshWorldMapControls()
            return
        end
        hideTooltip()
        if c.panel:IsShown() then
            c.panel:Hide()
        else
            if _G.BayzUIWorldMapDock and _G.BayzUIWorldMapDock.CloseOthers then
                _G.BayzUIWorldMapDock:CloseOthers("BayzUI_DungeonGuide")
            end
            WorldMapDungeonSearch.anchorPanel(c)
            c.panel:Show()
        end
    end)
    c.button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("BayzUI - Dungeon Guide", 0.918, 0.514, 0.494)
        local lineList = {}
        for line in tostring(L.WORLD_RIGHT_CLICK or ""):gmatch("[^\n]+") do
            lineList[#lineList + 1] = line
        end
        if lineList[1] then GameTooltip:AddLine(lineList[1], 0.929, 0.957, 0.969) end
        for index = 2, #lineList do
            GameTooltip:AddLine(lineList[index], 0.655, 0.725, 0.773)
        end
        GameTooltip:Show()
    end)
    c.button:SetScript("OnLeave", hideTooltip)
    c.button:SetScript("OnDragStart", function(self)
        if inCombat() then return end
        local dock = _G.BayzUIWorldMapDock
        local x, y = WorldMapDungeonSearch.resolveCursor(c)
        if not x then return end
        local btnCX, btnCY = c.buttonX, c.buttonY
        if dock and dock.GetButtonCanvasCenter then
            local cx, cy = dock:GetButtonCanvasCenter(self)
            if cx and cy then btnCX, btnCY = cx, cy end
        end
        btnCX = btnCX or x
        btnCY = btnCY or y
        c.dragX, c.dragY = btnCX - x, btnCY - y
        WorldMapDungeonSearch.positionButton(c, btnCX, btnCY, true)
        if WorldMapDungeonSearch.hasAutoAlign() then
            if ns.db then ns.db.worldMapAutoAlign = false end
            if dock then dock:Layout() end
        end
        c.ignoreClick = true; c.panel:Hide(); hideTooltip()
        self:SetScript("OnUpdate", function(btn)
            if inCombat() then
                btn:SetScript("OnUpdate", nil)
                pendingButtonArgs = { c = c, x = c.buttonX, y = c.buttonY, save = true }
                ensureCombatResume()
                return
            end
            local cxVal, cyVal = WorldMapDungeonSearch.resolveCursor(c)
            if cxVal then WorldMapDungeonSearch.positionButton(c, cxVal + c.dragX, cyVal + c.dragY, true) end
        end)
    end)
    c.button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        if inCombat() then
            pendingButtonArgs = { c = c, x = c.buttonX, y = c.buttonY, save = true }
            ensureCombatResume()
            return
        end
        WorldMapDungeonSearch.positionButton(c, c.buttonX, c.buttonY, true)
        if _G.BayzUIWorldMapDock then _G.BayzUIWorldMapDock:Layout() end
    end)
    c.button:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    c.button:SetScript("OnShow", function() WorldMapDungeonSearch.positionButton(c) end)
    if container and container.HookScript then
        container:HookScript("OnSizeChanged", function() WorldMapDungeonSearch.positionButton(c) end)
    end
    if not inCombat() then
        c.button:SetFrameStrata(strata); c.button:SetFrameLevel(level + 500)
    end

    if _G.BayzUIWorldMapDock then
        _G.BayzUIWorldMapDock:Register("BayzUI_DungeonGuide", {
            order = 3,
            button = c.button,
            isAuto = WorldMapDungeonSearch.hasAutoAlign,
            closePanel = function()
                if c.panel then c.panel:Hide() end
            end,
            onDockedLayout = function(btn, canvas, idx, total, x, y)
                c.buttonX = x + 14
                c.buttonY = y + 14
                if c.panel and c.panel:IsShown() then
                    WorldMapDungeonSearch.anchorPanel(c)
                end
            end,
            onFreeLayout = function()
                WorldMapDungeonSearch.positionButton(c)
            end,
        })
    else
        WorldMapDungeonSearch.positionButton(c)
    end

    c.panel = CreateFrame("Frame", "BayzUI_DungeonGuideMapPanel", WorldMapFrame, "BackdropTemplate")
    if not inCombat() then
        c.panel:SetFrameStrata(strata); c.panel:SetFrameLevel(level + 510)
    end
    c.panel:SetClampedToScreen(true); c.panel:EnableMouse(true)
    c.panel:SetSize(PANEL_WIDTH, 190)
    WorldMapDungeonSearch.anchorPanel(c)
    c.panel:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1})
    c.panel:SetBackdropColor(0.071, 0.094, 0.122, 0.96)
    c.panel:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
    if ns.Skin then ns.Skin.Window(c.panel) end

    local headerBg = c.panel:CreateTexture(nil, "BACKGROUND")
    headerBg:SetPoint("TOPLEFT", 1, -1)
    headerBg:SetPoint("TOPRIGHT", -1, -1)
    headerBg:SetHeight(29)
    headerBg:SetColorTexture(0.114, 0.157, 0.192, 0.96)

    local headerLine = c.panel:CreateTexture(nil, "ARTWORK")
    headerLine:SetPoint("TOPLEFT", headerBg, "BOTTOMLEFT", 0, 0)
    headerLine:SetPoint("TOPRIGHT", headerBg, "BOTTOMRIGHT", 0, 0)
    headerLine:SetHeight(1)
    headerLine:SetColorTexture(0.918, 0.514, 0.494, 1.00)
    if ns.Skin then ns.Skin.Header(c.panel, headerLine, headerBg) end

    c.closeBtn = WorldMapDungeonSearch.createActionButton(c.panel, "X", 20, function() c.panel:Hide() end)
    c.closeBtn:SetPoint("TOPRIGHT", -5, -5)

    c.cfgBtn = WorldMapDungeonSearch.createActionButton(c.panel, L.BTN_MENU, 40, function()
        if ns.ToggleConfig then ns.ToggleConfig() end
    end)
    c.cfgBtn:SetPoint("RIGHT", c.closeBtn, "LEFT", -3, 0)
    c.cfgBtn.maxW = 70

    c.mapBtn = WorldMapDungeonSearch.createActionButton(c.panel, L.BTN_MAP, 44, function()
        if ns.ToggleMap then ns.ToggleMap() end
    end)
    c.mapBtn:SetPoint("RIGHT", c.cfgBtn, "LEFT", -3, 0)
    c.mapBtn.maxW = 70

    c.title = c.panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.title:SetPoint("TOPLEFT", 10, -9)
    c.title:SetPoint("RIGHT", c.mapBtn, "LEFT", -4, 0)
    c.title:SetJustifyH("LEFT")
    if c.title.SetWordWrap then c.title:SetWordWrap(false) end
    c.title:SetTextColor(0.918, 0.514, 0.494)

    c.search = CreateFrame("EditBox", nil, c.panel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    c.search:SetSize(PANEL_WIDTH - 16, 20)
    c.search:SetPoint("TOPLEFT", 8, -36)
    c.search:SetPoint("TOPRIGHT", -8, -36)
    c.search:SetFontObject(ChatFontNormal)
    c.search:SetTextInsets(6, 22, 0, 0)
    c.search:SetAutoFocus(false); c.search:SetMaxLetters(64)
    if c.search.SetBackdrop then
        c.search:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        c.search:SetBackdropColor(0.047, 0.067, 0.086, 0.96)
        c.search:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        if ns.Skin then ns.Skin.Input(c.search) end
    end
    c.searchHint = c.search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.searchHint:SetPoint("LEFT", c.search, "LEFT", 6, 0)
    c.searchHint:SetTextColor(0.655, 0.725, 0.773, 0.85)

    c.clear = WorldMapDungeonSearch.createActionButton(c.search, "X", 16, function() c.search:SetText(""); c.search:SetFocus() end)
    c.clear:SetSize(16, 16)
    c.clear:SetPoint("RIGHT", c.search, "RIGHT", -2, 0)
    c.clear:Hide()

    c.search:SetScript("OnEditFocusGained", function(self)
        c.searchHint:Hide()
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00)
        end
    end)
    c.search:SetScript("OnEditFocusLost", function(self)
        c.searchHint:SetShown((self:GetText() or "") == "")
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        end
    end)

    c.panel:EnableMouseWheel(true)
    c.panel:SetScript("OnMouseWheel", function(_, delta)
        c.scrollOffset = (c.scrollOffset or 0) - delta * 2
        ns.RefreshWorldMapControls()
    end)
    if ns.GamePad and ns.GamePad.AttachRowListBar then
        c.scrollBar = ns.GamePad.AttachRowListBar(c.panel, {
            topOffset = -62, bottomOffset = 6, rightOffset = -3, wheelStep = 2,
            color = { 0.918, 0.514, 0.494 },
            getState = function() return c.scrollOffset or 0, VISIBLE_DUNGEON_ROWS, c.matchCount or 0 end,
            setOffset = function(v) c.scrollOffset = v; ns.RefreshWorldMapControls() end,
        })
    end

    for index = 1, VISIBLE_DUNGEON_ROWS do
        local rowEntry = CreateFrame("Button", nil, c.panel)
        rowEntry:SetHeight(20)
        rowEntry:SetPoint("TOPLEFT", 6, -62 - (index - 1) * 20)
        rowEntry:SetPoint("RIGHT", -6, 0)
        rowEntry:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        rowEntry:EnableMouseWheel(true)
        rowEntry:SetScript("OnMouseWheel", function(_, delta)
            c.scrollOffset = (c.scrollOffset or 0) - delta * 2
            ns.RefreshWorldMapControls()
        end)

        rowEntry.hl = rowEntry:CreateTexture(nil, "HIGHLIGHT")
        rowEntry.hl:SetAllPoints()
        rowEntry.hl:SetColorTexture(0.918, 0.514, 0.494, 0.14)

        rowEntry.lvl = rowEntry:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rowEntry.lvl:SetPoint("RIGHT", -6, 0)
        rowEntry.lvl:SetJustifyH("RIGHT")
        rowEntry.lvl:SetTextColor(0.655, 0.725, 0.773)

        rowEntry.name = rowEntry:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rowEntry.name:SetPoint("LEFT", 6, 0)
        rowEntry.name:SetPoint("RIGHT", rowEntry.lvl, "LEFT", -6, 0)
        rowEntry.name:SetJustifyH("LEFT")
        if rowEntry.name.SetWordWrap then rowEntry.name:SetWordWrap(false) end
        rowEntry.name:SetTextColor(0.929, 0.957, 0.969)

        rowEntry:SetScript("OnEnter", showRowTooltip)
        rowEntry:SetScript("OnLeave", hideTooltip)
        rowEntry:SetScript("OnHide", function(self)
            if isTooltipOwnedBy(self) then hideTooltip() end
        end)
        rowEntry:SetScript("OnClick", function(self, btn)
            if not self.dungeon then return end
            if inCombat() or (ns.InCombat and ns.InCombat()) then return end
            if btn == "RightButton" then
                if ns.ShowMap then ns.ShowMap(self.dungeon) end
            else
                WorldMapDungeonSearch.launchDungeonOnWorldMap(self.dungeon, self.entrance)
            end
        end)
        c.rows[index] = rowEntry
    end

    c.emptyText = c.panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.emptyText:SetPoint("TOP", 0, -68)
    c.emptyText:SetTextColor(0.655, 0.725, 0.773)
    c.emptyText:Hide()

    c.search:SetScript("OnTextChanged", function(self)
        if c.suppress then return end
        c.scrollOffset = 0
        ns.worldMapQuery = ns.Normalize(ns.CoerceSafeString(ns.UnwrapSafeValue(self.GetText, self))) or ""
        ns.RefreshWorldMap()
    end)
    c.search:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        WorldMapDungeonSearch.launchSearchRegion()
    end)
    c.search:SetScript("OnEscapePressed", function(self)
        if (ns.worldMapQuery or "") ~= "" then self:SetText("") else c.panel:Hide() end
        self:ClearFocus()
    end)
    c.panel:SetScript("OnShow", function()
        WorldMapDungeonSearch.anchorPanel(c)
        ns.RefreshWorldMapControls()
    end)
    c.panel:SetScript("OnHide", function()
        hideTooltip()
        c.suppress = true; c.search:SetText(""); c.search:ClearFocus(); c.suppress = false
        ns.worldMapQuery = ""; ns.RefreshWorldMap()
    end)
    c.panel:Hide()
    c.button:Show()
    if _G.BayzUIWorldMapDock then _G.BayzUIWorldMapDock:Layout() end
end
