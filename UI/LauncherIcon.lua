local _, ns = ...
local type, pairs, ipairs, tonumber, tostring, select, pcall = type, pairs, ipairs, tonumber, tostring, select, pcall

local FloatingLauncherButton = ns.FloatingLauncherButton or {}
ns.FloatingLauncherButton = FloatingLauncherButton
local L, translationHelper = ns.L, ns.GetLocalizedText
local unitState = ns.state

local iconTex = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\icon"

local actionBtn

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

local function safeNum(v)
    if ns.CoerceSafeNumber then return ns.CoerceSafeNumber(v) end
    if ns.IsReadableValue and not ns.IsReadableValue(v) then return nil end
    if type(v) == "number" and v == v then return v end
end

function ns.SuggestDungeon()
    local level = safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(UnitLevel, "player")) or 1
    local inRange, inDist, upcoming, upLo, last
    for _, dataEntry in ipairs(ns.Dungeons or {}) do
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
    return inRange or upcoming or last or (ns.Dungeons and ns.Dungeons[1])
end

function FloatingLauncherButton.tooltip(self)
    if not self or self.dragging or not GameTooltip then return end
    local anchor = "ANCHOR_LEFT"
    local cx = safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(self.GetCenter, self))
    local scale = safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(self.GetEffectiveScale, self))
    local uiW = UIParent and safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(UIParent.GetWidth, UIParent))
    local uiScale = UIParent and safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(UIParent.GetEffectiveScale, UIParent))
    if cx and scale and scale > 0 and uiW and uiW > 0 and uiScale and uiScale > 0 then
        if (cx * scale) < (uiW * uiScale * 0.5) then
            anchor = "ANCHOR_RIGHT"
        end
    end
    GameTooltip:SetOwner(self, anchor)
    GameTooltip:SetText("BayzUI - Dungeon Guide", 0.918, 0.514, 0.494)
    local st = ns.state or unitState
    local activeDungeon = st and (st.current or st.viewed) or nil
    local sugDungeon = ns.SuggestDungeon and ns.SuggestDungeon() or nil
    local translate = ns.GetLocalizedText or translationHelper
    local function locFmt(key, fallback, ...)
        local tmpl = (L and L[key]) or fallback
        if type(tmpl) ~= "string" then return nil end
        local ok, res = pcall(string.format, tmpl, ...)
        return ok and res or tmpl
    end
    if activeDungeon and ns.ComputeDungeonProgressCounts then
        local done, total = ns.ComputeDungeonProgressCounts(activeDungeon)
        local dName = (translate and translate(activeDungeon.name)) or activeDungeon.key or "?"
        local line = locFmt("ICON_PROG", "Progress: %s (%d/%d)", dName, done or 0, total or 0)
        if line then
            local allDone = (total or 0) > 0 and (done or 0) >= (total or 0)
            GameTooltip:AddLine(line, allDone and 0.34 or 1.0, allDone and 0.88 or 0.84, allDone and 0.56 or 0.42)
        end
    end
    if sugDungeon and sugDungeon ~= activeDungeon then
        local sName = (translate and translate(sugDungeon.name)) or sugDungeon.key or "?"
        local sLvl = tostring(sugDungeon.levels or "?")
        local line = locFmt("ICON_SUGGEST", "Suggested: %s (%s)", sName, sLvl)
        if line then GameTooltip:AddLine(line, 0.56, 0.82, 0.96) end
    end
    if ns.EntranceActive and ns.EntranceActive() then
        local line = (L and L.ICON_ARROW_ON) or "Entrance arrow: active (Right-click: stop)"
        GameTooltip:AddLine(line, 0.36, 0.92, 0.84)
    end
    GameTooltip:AddLine(" ")
    if L and L.ICON_LEFT then GameTooltip:AddLine(L.ICON_LEFT, 0.929, 0.957, 0.969) end
    if L and L.ICON_RIGHT then GameTooltip:AddLine(L.ICON_RIGHT, 0.655, 0.725, 0.773) end
    if L and L.ICON_DRAG then GameTooltip:AddLine(L.ICON_DRAG, 0.655, 0.725, 0.773) end
    GameTooltip:Show()
end

function FloatingLauncherButton.handleWidgetMouseClick(self, button)
    if self and self.dragging then return end
    local st = ns.state or unitState
    if button == "RightButton" then
        if ns.EntranceActive and ns.EntranceActive() then
            if ns.StopEntrance then ns.StopEntrance() end
        elseif ns.StartEntrance then
            ns.StartEntrance((st and st.viewed) or ns.SuggestDungeon())
        end
    else
        if st and not st.current and not st.viewed then st.viewed = ns.SuggestDungeon() end
        if ns.ToggleMap then ns.ToggleMap() end
    end
end

function ns.CreateIcon()
    if actionBtn then return actionBtn end
    actionBtn = CreateFrame("Button", "BayzUI_DungeonGuideIcon", UIParent)
    actionBtn:SetSize(36, 36)
    actionBtn:SetScale(1)
    actionBtn:SetFrameStrata("MEDIUM")
    if actionBtn.SetClampedToScreen then actionBtn:SetClampedToScreen(true) end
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
                local sx, sy = safeNum(x), safeNum(y)
                if sx and sy and ns.db then
                    ns.db.frames = ns.db.frames or {}
                    ns.db.frames.icon = { "CENTER", "BOTTOMLEFT", sx, sy }
                end
            end,
            reset = function()
                if ns.db and ns.db.frames then ns.db.frames.icon = nil end
            end,
        })
    end

    local coordPos = ns.db and ns.db.frames and ns.db.frames.icon
    local validPos = type(coordPos) == "table"
        and type(coordPos[1]) == "string" and type(coordPos[2]) == "string"
        and safeNum(coordPos[3]) and safeNum(coordPos[4])
    if validPos then
        if gpInit and gpInit.MarkLauncherCustom then gpInit.MarkLauncherCustom(actionBtn) end
        actionBtn:SetPoint(coordPos[1], UIParent, coordPos[2], coordPos[3], coordPos[4])
    elseif gpInit and gpInit.PlaceLauncherDefault then
        gpInit.PlaceLauncherDefault(actionBtn, ns.db and ns.db.firstLayout)
    else
        actionBtn:SetPoint("RIGHT", UIParent, "RIGHT", -260, 120)
    end

    actionBtn:SetScript("OnDragStart", function(self)
        if inCombat() then return end
        local gp = _G.BayzUI_GamePad or ns.GamePad
        if gp and gp.BeginLauncherDrag then
            gp.BeginLauncherDrag(self)
        elseif self.StartMoving then
            local scale = safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(self.GetEffectiveScale, self))
            if scale and scale <= 0 then return end
            hideTooltip()
            self.dragging = true
            self.moving = true
            self:StartMoving()
        end
    end)
    actionBtn:SetScript("OnDragStop", function(self)
        if inCombat() then
            local gp = _G.BayzUI_GamePad or ns.GamePad
            if gp and gp.EndLauncherDrag then
                pcall(gp.EndLauncherDrag, self)
            end
            self:SetScript("OnUpdate", nil)
            if self.StopMovingOrSizing then pcall(self.StopMovingOrSizing, self) end
            self.dragging = false
            self.moving = false
            return
        end
        local gp = _G.BayzUI_GamePad or ns.GamePad
        if gp and gp.EndLauncherDrag then
            gp.EndLauncherDrag(self)
        else
            if self.StopMovingOrSizing then pcall(self.StopMovingOrSizing, self) end
            local cx, cy = ns.UnwrapSafeValue and ns.UnwrapSafeValue(self.GetCenter, self)
            local scale = safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(self.GetEffectiveScale, self))
            local uiScale = UIParent and safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(UIParent.GetEffectiveScale, UIParent))
            local uiLeft = UIParent and safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(UIParent.GetLeft, UIParent)) or 0
            local uiBottom = UIParent and safeNum(ns.UnwrapSafeValue and ns.UnwrapSafeValue(UIParent.GetBottom, UIParent)) or 0
            cx, cy = safeNum(cx), safeNum(cy)
            if cx and cy and scale and scale > 0 and uiScale and uiScale > 0 and ns.db then
                local ux = (cx * scale - uiLeft * uiScale) / uiScale
                local uy = (cy * scale - uiBottom * uiScale) / uiScale
                ns.db.frames = ns.db.frames or {}
                ns.db.frames.icon = { "CENTER", "BOTTOMLEFT", ux, uy }
            end
            self.dragging = false
            self.moving = false
        end
    end)
    actionBtn:HookScript("OnHide", function(self)
        if self.dragging or self.moving then
            local gp = _G.BayzUI_GamePad or ns.GamePad
            if gp and gp.EndLauncherDrag then
                gp.EndLauncherDrag(self)
            else
                self:SetScript("OnUpdate", nil)
                if self.StopMovingOrSizing then pcall(self.StopMovingOrSizing, self) end
                self.dragging = false
                self.moving = false
            end
        end
        if GameTooltip and ns.IsTruthySafeValue and ns.IsTruthySafeValue(ns.UnwrapSafeValue(GameTooltip.IsOwned, GameTooltip, self)) then
            hideTooltip()
        end
    end)
    actionBtn:SetScript("OnClick", FloatingLauncherButton.handleWidgetMouseClick)
    actionBtn:SetScript("OnEnter", FloatingLauncherButton.tooltip)
    actionBtn:SetScript("OnLeave", hideTooltip)
    actionBtn:SetShown(ns.db and ns.db.showIcon and true or false)
    return actionBtn
end

function ns.SetIconShown(show)
    local shown = show and true or false
    if ns.db then ns.db.showIcon = shown end
    local btn = ns.CreateIcon()
    if btn then btn:SetShown(shown) end
end

-- Minimap Addon Compartment integration:
--   Left-click  : toggle Dungeon Guide window
--   Right-click : toggle Settings dialog
--   Middle-click: toggle realtime overlay map
function _G.BayzUI_DungeonGuide_OnAddonCompartmentClick(_, button)
    if button == "RightButton" then
        if ns.ToggleConfig then ns.ToggleConfig() end
        return
    end
    if button == "MiddleButton" then
        if ns.ToggleFieldMap then ns.ToggleFieldMap() end
        return
    end
    local st = ns.state or unitState
    if st and not st.current and not st.viewed then
        st.viewed = ns.SuggestDungeon()
    end
    if ns.ToggleMap then ns.ToggleMap() end
end
