local _, ns = ...
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall

local FloatingLauncherButton = ns.FloatingLauncherButton or {}
ns.FloatingLauncherButton = FloatingLauncherButton
local L, translationHelper = ns.L, ns.GetLocalizedText
local unitState = ns.state

local iconTex = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\icon"

local actionBtn

function ns.SuggestDungeon()
    local level = ns.CoerceSafeNumber(ns.UnwrapSafeValue(UnitLevel, "player")) or 1
    local inRange, inDist, upcoming, upLo, last
    for _, dataEntry in ipairs(ns.Dungeons) do
        local loVal, hiVal = (dataEntry.levels or ""):match("(%d+)%D+(%d+)")
        loVal, hiVal = tonumber(loVal), tonumber(hiVal)
        if loVal and hiVal then
            last = dataEntry
            if level >= loVal and level <= hiVal then
                local dist = math.abs(level - (loVal + hiVal) / 2)
                if not inDist or dist < inDist then inRange, inDist = dataEntry, dist end
            elseif level < loVal and (not upLo or loVal < upLo) then
                upcoming, upLo = dataEntry, loVal
            end
        end
    end
    return inRange or upcoming or last or ns.Dungeons[1]
end

function FloatingLauncherButton.tooltip(self)
    if self.dragging then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("BayzUI - Dungeon Guide", 0.918, 0.514, 0.494)
    GameTooltip:AddLine(L.ICON_LEFT, 0.929, 0.957, 0.969)
    GameTooltip:AddLine(L.ICON_RIGHT, 0.655, 0.725, 0.773)
    GameTooltip:AddLine(L.ICON_DRAG, 0.655, 0.725, 0.773)
    GameTooltip:Show()
end

function FloatingLauncherButton.handleWidgetMouseClick(self, button)
    if self and self.dragging then return end
    if button == "RightButton" then
        if ns.EntranceActive() then
            ns.StopEntrance()
        else
            ns.StartEntrance(unitState.viewed or ns.SuggestDungeon())
        end
    else
        if not unitState.current and not unitState.viewed then unitState.viewed = ns.SuggestDungeon() end
        ns.ToggleMap()
    end
end

function ns.CreateIcon()
    if actionBtn then return actionBtn end
    actionBtn = CreateFrame("Button", "BayzUI_DungeonGuideIcon", UIParent)
    actionBtn:SetSize(36, 36)
    actionBtn:SetScale(1)
    actionBtn:SetFrameStrata("MEDIUM")
    actionBtn:SetClampedToScreen(true)
    actionBtn:SetMovable(true)
    actionBtn:EnableMouse(true)
    actionBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    actionBtn:RegisterForDrag("LeftButton")

    local iconTex2 = actionBtn:CreateTexture(nil, "ARTWORK")
    iconTex2:SetTexture(iconTex)
    iconTex2:SetAllPoints()
    local hlVal = actionBtn:CreateTexture(nil, "HIGHLIGHT")
    hlVal:SetTexture(iconTex)
    hlVal:SetAllPoints()
    hlVal:SetBlendMode("ADD")
    hlVal:SetAlpha(0.35)
    actionBtn.icon, actionBtn.hl = iconTex2, hlVal
    local gpInit = _G.BayzUI_GamePad or ns.GamePad
    if gpInit and gpInit.RegisterLauncher then
        gpInit.RegisterLauncher(actionBtn, 1, {
            save = function(x, y)
                if ns.db and ns.db.frames then
                    ns.db.frames.icon = { "CENTER", "BOTTOMLEFT", x, y }
                end
            end,
            reset = function()
                if ns.db and ns.db.frames then ns.db.frames.icon = nil end
            end,
        })
    end

    local coordPos = ns.db.frames.icon
    if coordPos then
        if gpInit and gpInit.MarkLauncherCustom then gpInit.MarkLauncherCustom(actionBtn) end
        actionBtn:SetPoint(coordPos[1], UIParent, coordPos[2], coordPos[3], coordPos[4])
    elseif gpInit and gpInit.PlaceLauncherDefault then
        gpInit.PlaceLauncherDefault(actionBtn)
    else
        actionBtn:SetPoint("RIGHT", UIParent, "RIGHT", -260, 120)
    end

    actionBtn:SetScript("OnDragStart", function(self)
        local gp = _G.BayzUI_GamePad or ns.GamePad
        if gp and gp.BeginLauncherDrag then
            gp.BeginLauncherDrag(self)
        end
    end)
    actionBtn:SetScript("OnDragStop", function(self)
        local gp = _G.BayzUI_GamePad or ns.GamePad
        if gp and gp.EndLauncherDrag then
            gp.EndLauncherDrag(self)
        end
    end)
    actionBtn:SetScript("OnClick", FloatingLauncherButton.handleWidgetMouseClick)
    actionBtn:SetScript("OnEnter", FloatingLauncherButton.tooltip)
    actionBtn:SetScript("OnLeave", GameTooltip_Hide)
    actionBtn:SetShown(ns.db.showIcon)
    return actionBtn
end

function ns.SetIconShown(show)
    ns.db.showIcon = show and true or false
    ns.CreateIcon():SetShown(ns.db.showIcon)
end
