local _, ns = ...

local DungeonRouteWindow = ns.DungeonRouteWindow or {}
ns.DungeonRouteWindow = DungeonRouteWindow
local L, translationHelper = ns.L, ns.GetLocalizedText
local unitState = ns.state

local HEADER, PAD, LISTW = 28, 6, 268
local LIST_CONTENT_W = LISTW - PAD - 24
local FOOT_H = 16

local FLOOR_ROW, LEGEND_ROW = 24, 18
local DD_W = 200
local BOX_MIN_W = 60
local NEXT_MIN_W = 60

local DOOR_SIZE, LINK_SIZE = 10, 7
local MAP_PATH = "Interface\\AddOns\\BayzUI-DungeonGuide\\Maps\\"
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

local CAT = {
    entrance = { 0.30, 0.85, 0.45 },
    boss     = { 0.78, 0.14, 0.10 },
    rare     = { 0.66, 0.30, 0.90 },
    npc      = { 0.20, 0.50, 0.95 },
    quest    = { 0.95, 0.76, 0.10 },
    done     = { 0.38, 0.38, 0.38 },
    link     = { 0.70, 0.70, 0.70 },
}

local MARK_ATLAS = {
    boss = "skull-gold", rare = "skull-silver", npc = "QuestRepeatableTurnin",
    quest = "QuestNormal", object = "VignetteLoot", entrance = "poi-door-down",
}
local QUEST_BADGE_ATLAS = "QuestNormal"
local function atlasExists(name)
    if not name or not (C_Texture and C_Texture.GetAtlasInfo) then return false end
    local ok, info = pcall(C_Texture.GetAtlasInfo, name)
    return ok and info ~= nil
end

local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local SKULL_COLOR = { ["skull-gold"] = { 1, 0.78, 0.18 }, ["skull-silver"] = { 0.80, 0.84, 0.92 } }
ns.SKULL_TEXTURE, ns.SKULL_COLOR = SKULL, SKULL_COLOR

local MAP_MARK_SIZE, MAP_SKULL_SIZE = 11, 10
DungeonRouteWindow.MAP_MARK_SIZE, DungeonRouteWindow.MAP_SKULL_SIZE = MAP_MARK_SIZE, MAP_SKULL_SIZE
ns.MARK_ATLAS = MARK_ATLAS
local atlasOk = {}
function DungeonRouteWindow.setMarkAtlas(tex, name)
    local skull = SKULL_COLOR[name]
    if skull then
        tex:SetTexture(SKULL)
        tex:SetVertexColor(skull[1], skull[2], skull[3], 1)
        return true
    end
    if tex.SetVertexColor then tex:SetVertexColor(1, 1, 1, 1) end
    if atlasOk[name] == nil then atlasOk[name] = atlasExists(name) end
    if not atlasOk[name] or not tex.SetAtlas then return false end
    tex:SetAtlas(name)
    return true
end
function DungeonRouteWindow.markAtlasFor(step)
    if step.kind == "object" then return MARK_ATLAS.object end
    return MARK_ATLAS[DungeonRouteWindow.resolveCategory(step)]
end

function DungeonRouteWindow.resolveCategory(step)
    if step.kind == "object" or step.kind == "task" then return "quest" end
    return CAT[step.kind] and step.kind or "boss"
end

local containerFrame, canvasFrame, map2DLayer, overlay, mapTex, noMapText, titleStr, footerRegion, legend, itemList, picker
local markers, alts, links, rowWidgets, qrows, masks, tiles, questSpotPins = {}, {}, {}, {}, {}, {}, {}, {}
local hoveredQuestRow, questModFrame
local floorBtn, floorNext, floorList, floorRows = nil, nil, nil, {}
local dropdown, currentBtn
local cardLayout, anchorCard, buildCard, plotCard, buildFloorPicker
local CARD_W = 256
local lootBar, lootLabel, lootBtns = nil, nil, {}
local trashBtns = {}
local TRASH_ICON = "Interface\\Icons\\INV_Misc_Bag_10"
local entranceMark, tabRoute, tabQuest, tabNotes, progressText, tipText, questNote
local orientationBadge
local listScroll, listContent, listScrollKey, listRestoreOffset
local listOffsets = {}
local zoomReset, findMeBtn, roomBadge, floorModeBtn, overlayBtn
local entranceBtn, tacticsBtn
local lastSingleFloor = {}
local navigation, baseView, nav = {}, nil, nil

function DungeonRouteWindow.applyPanelBackdrop(f, a)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.071, 0.094, 0.122, a or 0.94)
    f:SetBackdropBorderColor(0.918, 0.514, 0.494, 0.90)
    if ns.Skin then ns.Skin.Window(f) end
end

function DungeonRouteWindow.createStyledButton(parent, text, w, tip, onClick)
    local buttonWidget = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    buttonWidget:SetSize(w, 20)
    if buttonWidget.SetBackdrop then
        buttonWidget:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        buttonWidget:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
        buttonWidget:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        if ns.Skin then ns.Skin.Button(buttonWidget) end
    end
    local labelRegion = buttonWidget:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    labelRegion:SetPoint("CENTER")
    labelRegion:SetTextColor(0.929, 0.957, 0.969, 1.00)
    labelRegion:SetText(text or "")
    ns.UIKit:FitFontString(labelRegion, w - 8, 1)
    buttonWidget.label = labelRegion
    function buttonWidget:SetText(txt)
        labelRegion:SetText(txt or "")

        if not buttonWidget.minW then ns.UIKit:FitFontString(labelRegion, buttonWidget:GetWidth() - 8, 1) end
    end
    function buttonWidget:GetText() return labelRegion:GetText() end
    function buttonWidget:GetFontString() return labelRegion end
    buttonWidget:SetScript("OnClick", onClick)
    buttonWidget:SetScript("OnEnter", function(self)
        local isTab = type(self) == "table" and rawget(self, "__bzTab") ~= nil
        if not isTab then
            local tone = type(self) == "table" and rawget(self, "__bzTone") or nil
            if tone == "red" then
                if ns.UIKit and ns.UIKit.SetButtonStateColors then
                    ns.UIKit:SetButtonStateColors(self, 0.34, 0.14, 0.15, 1.00, 0.96, 0.46, 0.43, 1.00)
                elseif self.SetBackdropColor then
                    self:SetBackdropColor(0.34, 0.14, 0.15, 1.00)
                    if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.96, 0.46, 0.43, 1.00) end
                end
            else
                if ns.UIKit and ns.UIKit.SetButtonStateColors then
                    ns.UIKit:SetButtonStateColors(self, 0.18, 0.23, 0.29, 1.00, 0.918, 0.514, 0.494, 1.00)
                elseif self.SetBackdropColor then
                    self:SetBackdropColor(0.18, 0.23, 0.29, 1.00)
                    if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00) end
                end
            end
        end
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(type(tip) == "function" and tip() or tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    buttonWidget:SetScript("OnLeave", function(self)
        local isTab = type(self) == "table" and rawget(self, "__bzTab") ~= nil
        if not isTab then
            local tone = type(self) == "table" and rawget(self, "__bzTone") or nil
            if tone == "red" then
                if ns.UIKit and ns.UIKit.SetButtonStateColors then
                    ns.UIKit:SetButtonStateColors(self, 0.227, 0.110, 0.118, 1.00, 0.878, 0.388, 0.361, 1.00)
                elseif self.SetBackdropColor then
                    self:SetBackdropColor(0.227, 0.110, 0.118, 1.00)
                    if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.878, 0.388, 0.361, 1.00) end
                end
            else
                if ns.UIKit and ns.UIKit.SetButtonStateColors then
                    ns.UIKit:SetButtonStateColors(self, 0.114, 0.157, 0.192, 0.96, 0.204, 0.298, 0.357, 1.00)
                elseif self.SetBackdropColor then
                    self:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
                    if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00) end
                end
            end
        end
        if tip then GameTooltip_Hide() end
    end)
    buttonWidget:SetScript("OnMouseDown", function() labelRegion:SetPoint("CENTER", 1, -1) end)
    buttonWidget:SetScript("OnMouseUp", function() labelRegion:SetPoint("CENTER", 0, 0) end)
    return buttonWidget
end

function DungeonRouteWindow.applyCloseButtonTone(btn)
    if not btn then return end
    btn.__bzTone = "red"
    if ns.Skin and ns.Skin.Button then
        ns.Skin.Button(btn, "red")
    end
    if ns.UIKit and ns.UIKit.SetButtonStateColors then
        ns.UIKit:SetButtonStateColors(btn, 0.227, 0.110, 0.118, 1.00, 0.878, 0.388, 0.361, 1.00)
    elseif btn.SetBackdropColor then
        btn:SetBackdropColor(0.227, 0.110, 0.118, 1.00)
        if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.878, 0.388, 0.361, 1.00) end
    end
    if btn.label and btn.label.SetTextColor then
        btn.label:SetTextColor(1, 0.96, 0.95)
    end
end

function DungeonRouteWindow.closeAllPopups(except)
    if picker and picker ~= except and picker.Hide then picker:Hide() end
    if floorList and floorList ~= except and floorList.Hide then floorList:Hide() end
    local fm = DungeonRouteWindow.findMeMenu
    if fm and fm ~= except and fm.Hide then fm:Hide() end
    if ns.Map3D and ns.Map3D.CloseMenus then
        ns.Map3D.CloseMenus(except)
    end
end

function DungeonRouteWindow.getSafeFrameWidth(f, def) return ns.CoerceSafeNumber(ns.UnwrapSafeValue(f and f.GetWidth, f)) or def or 0 end
function DungeonRouteWindow.getSafeFrameHeight(f, def) return ns.CoerceSafeNumber(ns.UnwrapSafeValue(f and f.GetHeight, f)) or def or 0 end
function DungeonRouteWindow.getSafeStringWidth(labelRegion, def) return ns.CoerceSafeNumber(ns.UnwrapSafeValue(labelRegion and labelRegion.GetStringWidth, labelRegion)) or def or 0 end
function DungeonRouteWindow.getSafeStringHeight(labelRegion, def) return ns.CoerceSafeNumber(ns.UnwrapSafeValue(labelRegion and labelRegion.GetStringHeight, labelRegion)) or def or 0 end

function DungeonRouteWindow.fullTextWidth(labelRegion, def)
    if labelRegion and type(labelRegion.GetUnboundedStringWidth) == "function" then
        local v = ns.CoerceSafeNumber(ns.UnwrapSafeValue(labelRegion.GetUnboundedStringWidth, labelRegion))
        if v and v > 0 then return v end
    end
    return DungeonRouteWindow.getSafeStringWidth(labelRegion, def)
end
function DungeonRouteWindow.titleText(d)
    return ("%s |cffaaaaaa%s|r"):format(translationHelper(d.name), d.levels or "")
end

local fitBtns = {}

function DungeonRouteWindow.fitButtonWidthToLabel(buttonWidget)
    local labelRegion = buttonWidget:GetFontString()
    if buttonWidget.maxW then
        ns.UIKit:SizeButtonToText(buttonWidget, labelRegion, buttonWidget.minW or 20, buttonWidget.maxW, 14)
        return
    end
    local swVal = DungeonRouteWindow.getSafeStringWidth(labelRegion, 0)
    buttonWidget:SetWidth(math.max(buttonWidget.minW or 20, math.floor(swVal + 14)))
end
function DungeonRouteWindow.shrinkFontStringToFit(buttonWidget, minW, maxW)
    buttonWidget.minW = minW
    buttonWidget.maxW = maxW
    fitBtns[#fitBtns + 1] = buttonWidget
    DungeonRouteWindow.fitButtonWidthToLabel(buttonWidget)
    return buttonWidget
end

function DungeonRouteWindow.applyCircularMask(parent, layer, size, sub)
    local resolvedValue = parent:CreateTexture(nil, layer, nil, sub)
    resolvedValue:SetSize(size, size)
    resolvedValue:SetPoint("CENTER")
    resolvedValue:SetColorTexture(1, 1, 1, 1)
    if parent.CreateMaskTexture then
        local matchRef = parent:CreateMaskTexture()
        matchRef:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        matchRef:SetAllPoints(resolvedValue)
        resolvedValue:AddMaskTexture(matchRef)
    end
    return resolvedValue
end

local AVIEW = { 0, 0, 512, 512 }
local blizFailed = {}

function DungeonRouteWindow.useBliz(d)
    return (d and d.bliz and not blizFailed[d.key]) and true or false
end

function DungeonRouteWindow.resolveFlowGeo(d)
    if d.flowGeo then return d.flowGeo end
    local order = {}
    for index, stateFlag in ipairs(d.steps) do
        if stateFlag.kind ~= "fork" then order[#order + 1] = index end
    end
    local nodeEntry = #order
    local cols = (nodeEntry <= 3) and math.max(1, nodeEntry) or 3
    local rowWidgets = math.max(1, math.ceil(nodeEntry / cols))
    local steps = {}
    for entryKey, index in ipairs(order) do
        local rowEntry, themeColor = math.floor((entryKey - 1) / cols), (entryKey - 1) % cols
        if rowEntry % 2 == 1 then themeColor = cols - 1 - themeColor end
        steps[d.steps[index].id] = { page = "flow", pos = { math.floor(512 * (themeColor + 1) / (cols + 1)), math.floor(60 + 400 * (rowEntry + 0.5) / rowWidgets) } }
    end
    d.flowGeo = { pages = { { key = "flow", flow = true, colW = 512 / (cols + 1) } }, steps = steps, order = order }
    return d.flowGeo
end

function DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    if DungeonRouteWindow.useBliz(d) then return d.bliz end
    return DungeonRouteWindow.resolveFlowGeo(d)
end
function DungeonRouteWindow.containsMap(d) local greenVal = DungeonRouteWindow.resolveDungeonFloorGeometry(d); return greenVal.pages and #greenVal.pages > 0 end
function DungeonRouteWindow.viewOf(page)
    if page and page.view then return page.view end
    return AVIEW
end

function DungeonRouteWindow.stepGeo(d, index)
    local step = d.steps[index]
    local recordEntry = ns.GetDungeonManualRouteEdits(d, step)
    local g0Val = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    if g0Val ~= d then
        local greenVal = g0Val.steps and g0Val.steps[step.id]
        if not greenVal then return nil end
        return greenVal.page, (g0Val == d.bliz and recordEntry and recordEntry.bpos) or greenVal.pos, greenVal.alt
    end
    if not step.pos then return nil end
    return step.page, (recordEntry and recordEntry.pos) or step.pos, step.alt
end
ns.ProjectStepToCanvasGeometry = DungeonRouteWindow.stepGeo

function DungeonRouteWindow.allKey(d)
    local geo = d and DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    return geo and geo ~= d and geo.all and geo.all.key or nil
end
function DungeonRouteWindow.stepOn(d, index, pageKey)
    local spage, spos, salt = DungeonRouteWindow.stepGeo(d, index)
    if pageKey and spage ~= pageKey then
        local geo = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
        local all = geo ~= d and geo.all
        local at
        if all and all.key == pageKey then
            local t = all.composed and spage and all.offsets[spage]
            if t and spos then
                at = { spos[1] * t[3] + t[1], spos[2] * t[3] + t[2] }
            else
                at = all.marks[d.steps[index].id]
            end
        end
        if at then return pageKey, at, nil end
    end
    return spage, spos, salt
end

function DungeonRouteWindow.entranceOn(geo, pageKey)
    local start, all = geo.start, geo.all
    if not start or not start.pos then return nil end
    if start.page == pageKey then return start.pos end
    if all and all.key == pageKey then
        return all.start or (all.from == start.page and start.pos) or nil
    end
end
function DungeonRouteWindow.stepShown(d, index)
    local allKey = DungeonRouteWindow.allKey(d)
    if allKey and unitState.shownPage == allKey then return DungeonRouteWindow.stepOn(d, index, allKey) end
    return DungeonRouteWindow.stepGeo(d, index)
end

local view = AVIEW
function DungeonRouteWindow.calculateCanvasScale() return (ns.db.mapSize or 380) / view[4] end
function DungeonRouteWindow.clampCenter(nodeEntry, buttonWidget)
    local w, headerBar = buttonWidget[3] / nodeEntry.zoom, buttonWidget[4] / nodeEntry.zoom
    nodeEntry.x = math.max(buttonWidget[1] + w / 2, math.min(buttonWidget[1] + buttonWidget[3] - w / 2, nodeEntry.x))
    nodeEntry.y = math.max(buttonWidget[2] + headerBar / 2, math.min(buttonWidget[2] + buttonWidget[4] - headerBar / 2, nodeEntry.y))
end
function DungeonRouteWindow.resolveNavigationView(d, page)
    baseView = DungeonRouteWindow.viewOf(page)
    if not page or page.flow or page.unavailable then nav = nil; return baseView end
    local lookupKey = d.key .. "/" .. page.key
    nav = navigation[lookupKey]
    if not nav then
        nav = { zoom = 1, x = baseView[1] + baseView[3]/2, y = baseView[2] + baseView[4]/2 }
        navigation[lookupKey] = nav
    end
    DungeonRouteWindow.clampCenter(nav, baseView)
    return {nav.x-baseView[3]/nav.zoom/2, nav.y-baseView[4]/nav.zoom/2, baseView[3]/nav.zoom, baseView[4]/nav.zoom}
end
function DungeonRouteWindow.zoomMap(delta)
    if not nav or unitState.edit or not canvasFrame then return end
    local previousVal = nav.zoom
    local cxVal, cyVal = ns.UnwrapSafeValue(GetCursorPosition)
    cxVal, cyVal = ns.CoerceSafeNumber(cxVal), ns.CoerceSafeNumber(cyVal)
    local esVal = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetEffectiveScale, canvasFrame))
    local left = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetLeft, canvasFrame))
    local top = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetTop, canvasFrame))
    local cwVal, chVal = DungeonRouteWindow.getSafeFrameWidth(canvasFrame, 380), DungeonRouteWindow.getSafeFrameHeight(canvasFrame, 380)
    if not cxVal or not cyVal or not esVal or esVal <= 0 or not left or not top or cwVal <= 0 or chVal <= 0 then return end
    local fxVal = math.max(0, math.min(1, (cxVal/esVal-left)/cwVal))
    local fyVal = math.max(0, math.min(1, (top-cyVal/esVal)/chVal))
    local pxVal, pyVal = view[1]+fxVal*view[3], view[2]+fyVal*view[4]
    nav.zoom = math.max(1, math.min(5, previousVal * (delta>0 and 1.25 or 0.8)))
    nav.x = pxVal + (0.5-fxVal)*baseView[3]/nav.zoom
    nav.y = pyVal + (0.5-fyVal)*baseView[4]/nav.zoom
    ns.RefreshMap(true)
end

local shownTip, tipToken = nil, 0
function DungeonRouteWindow.refreshStepTooltip(token)
    local t = shownTip
    if not t or (token and t.token ~= token) then return end
    local owner = t.owner
    if not (GameTooltip:IsShown() and GameTooltip:GetOwner() == owner and owner:IsVisible() and owner:IsMouseOver()) then
        shownTip = nil
        return
    end
    if owner.index ~= nil and owner.index ~= t.index then shownTip = nil; return end
    DungeonRouteWindow.stepTooltip(owner, t.d, t.index)
end
function DungeonRouteWindow.stepTooltip(owner, d, index)
    local step = d.steps[index]
    local loading = false
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.ResolveRouteStepDisplayTitle(d, index), 1, 0.82, 0)
    local kind = L["KIND_" .. step.kind] or step.kind
    if step.optional then kind = kind .. " · " .. L.OPTIONAL end
    if step.unconfirmed then kind = kind .. " · " .. L.UNCONFIRMED end
    if step.outside then kind = kind .. " · " .. translationHelper(step.outside) end
    GameTooltip:AddLine(kind, 0.7, 0.7, 0.7)
    local _, remaining = ns.BossMembers(d, index)
    if remaining and #remaining > 0 then GameTooltip:AddLine(L.MEMBERS_LEFT:format(table.concat(remaining, ", ")), 1, 0.82, 0.35, true) end
    if step.quest then GameTooltip:AddLine("! " .. L.QUEST_MARK, 1, 0.82, 0) end
    ns.QuestColors.TooltipLines(d, step)
    local position = d.bliz and d.bliz.steps and d.bliz.steps[step.id]
    if position and position.candidates then GameTooltip:AddLine(L.PIN_CANDIDATES, 1, 0.75, 0.3, true) end

    local bossArea = ns.BossAreas and ns.BossAreas.stepArea(d, step)
    if bossArea then GameTooltip:AddLine(L.BOSS_AREA:format(bossArea), 0.55, 0.8, 1, true) end
    local tip = translationHelper(step.tip)
    if tip and tip ~= "" then GameTooltip:AddLine(tip, 1, 1, 1, true) end
    local tactic = DungeonRouteWindow.resolveStepTactic and DungeonRouteWindow.resolveStepTactic(d, step, tip)
    if tactic then GameTooltip:AddLine(tactic, 0.62, 0.90, 0.72, true) end
    local summonHint = ns.ForeverCompanion and ns.ForeverCompanion.GetBossSummonHint and ns.ForeverCompanion.GetBossSummonHint(d.key, step)
    if summonHint then GameTooltip:AddLine(summonHint, 1.0, 0.78, 0.32, true) end
    if ns.PlayerLocation and ns.PlayerLocation.GetBossNavInfo and ns.PlayerLocation.FormatNavSummary then
        local _, navSummary = ns.PlayerLocation.GetBossNavInfo(d, index)
        if navSummary then
            local navHead, navWarns = ns.PlayerLocation.FormatNavSummary(navSummary)
            if navHead then GameTooltip:AddLine(navHead, 0.36, 0.90, 0.86, true) end
            if navWarns then
                for _, wLine in ipairs(navWarns) do
                    GameTooltip:AddLine(wLine, 1, 0.75, 0.35, true)
                end
            end
        end
    end
    local bossSpells = ns.GetBossSpells and ns.GetBossSpells(d.key, step.id)
    if bossSpells and #bossSpells > 0 and L.SPELL_TIP_COUNT then
        GameTooltip:AddLine(L.SPELL_TIP_COUNT:format(#bossSpells), 0.72, 0.82, 1.0, true)
    end
    local loot = DungeonRouteWindow.visibleStepLoot(step)
    if loot and #loot > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.LOOT, 1, 0.82, 0)
        for entryKey, entityID in ipairs(loot) do
            if entryKey > 12 then GameTooltip:AddLine(("+%d"):format(#loot - 12), 0.7, 0.7, 0.7); break end
            local itemState = ns.ItemState(entityID)
            local displayName, _, priorityQueue, iconTex = ns.ItemInfo(entityID)
            local textureRegion = iconTex and ("|T" .. iconTex .. ":14:14|t ") or ""

            local missingItem = not displayName and itemState == "missing"
            GameTooltip:AddLine(textureRegion .. (displayName and (ns.QualityHex(priorityQueue) .. displayName .. "|r")
                or ("|cff888888" .. (missingItem and L.ITEM_MISSING or L.LOADING) .. "|r")))
            if not displayName and not missingItem then loading = true end
        end
    end
    GameTooltip:AddLine(L.CLICK_HINT, 0.5, 0.8, 1, true)
    GameTooltip:Show()

    tipToken = tipToken + 1
    local token = tipToken
    shownTip = loading and { owner = owner, d = d, index = index, token = token } or nil
    if shownTip and C_Timer and C_Timer.After then
        C_Timer.After(0.5, function() DungeonRouteWindow.refreshStepTooltip(token) end)
    end
end

function DungeonRouteWindow.focusMapPosition(d, pageKey, pos)
    if not pageKey then return end
    unitState.page, unitState.pageManual = pageKey, true
    DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
    if pos then
        unitState.mapFocusSerial = (unitState.mapFocusSerial or 0) + 1
        local key = d.key .. "/" .. pageKey
        local position = navigation[key]
        if position then
            position.x, position.y = pos[1], pos[2]
        else
            navigation[key] = { x = pos[1], y = pos[2], zoom = 1 }
        end
    end
end

function DungeonRouteWindow.stepClick(d, index, button, fromList)
    local step = d.steps[index]
    local locOn = (ns.IsPlayerLocEnabled and ns.IsPlayerLocEnabled())
        or (ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false)
    if not fromList and button == "LeftButton" and d == unitState.current and not unitState.edit
        and locOn
        and ((IsShiftKeyDown and IsShiftKeyDown()) or (ns.RoomGuide and ns.RoomGuide.WantsClick(button)))
        and ns.PlayerLocation and ns.PlayerLocation.SetManualStep then
        if ns.PlayerLocation.SetManualStep(d, index) then
            if ns.RoomGuide then ns.RoomGuide.SetPicking(false) end
            ns.RefreshMap(true)
            return
        end
    end
    if not fromList and button == "LeftButton" and step and step.floorLink then
        DungeonRouteWindow.selectFloor(d, step.floorLink)
        ns.RefreshMap()
        return
    end
    if button == "RightButton" then
        ns.SetRouteStepCompleted(d, index, not ns.IsRouteStepCompleted(d, index))
    else
        if fromList or unitState.selected ~= index then unitState.selected = index else unitState.selected = nil end
        unitState.cardTrash = nil
        unitState.selectedQuest = nil
        if fromList then
            -- Keep the current map floor/overview (never switch floor when clicking a boss in the route list)
            local curPage = unitState.shownPage
            if not curPage then
                local resolved = DungeonRouteWindow.resolveCurrentPage(d)
                curPage = resolved and resolved.key or nil
            end
            if curPage and unitState.selected then
                local onPage, onPos = DungeonRouteWindow.stepOn(d, index, curPage)
                if onPage == curPage and onPos then
                    unitState.mapFocusSerial = (unitState.mapFocusSerial or 0) + 1
                    local navKey = d.key .. "/" .. curPage
                    local position = navigation[navKey]
                    if position then
                        position.x, position.y = onPos[1], onPos[2]
                    else
                        navigation[navKey] = { x = onPos[1], y = onPos[2], zoom = 1 }
                    end
                end
            end
        else
            local pageKey, pos = DungeonRouteWindow.stepShown(d, index)
            DungeonRouteWindow.focusMapPosition(d, pageKey, unitState.selected and pos)
        end
        ns.RefreshMap()
        if ns.RefreshHUD then ns.RefreshHUD() end
    end
end

function DungeonRouteWindow.showEntrance(d)
    local geo = d and DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    local start = geo and geo.start
    if not (start and start.pos) then return end
    unitState.selected, unitState.cardTrash, unitState.selectedQuest = nil, nil, nil
    local curPage = unitState.shownPage
    local onCurPos = curPage and DungeonRouteWindow.entranceOn(geo, curPage)
    if onCurPos then
        unitState.mapFocusSerial = (unitState.mapFocusSerial or 0) + 1
        local navKey = d.key .. "/" .. curPage
        local position = navigation[navKey]
        if position then
            position.x, position.y = onCurPos[1], onCurPos[2]
        else
            navigation[navKey] = { x = onCurPos[1], y = onCurPos[2], zoom = 1 }
        end
    else
        DungeonRouteWindow.focusMapPosition(d, start.page, start.pos)
    end
    if not DungeonRouteWindow.markKindShown("entrance") then DungeonRouteWindow.toggleMarkKind("entrance") end
    ns.RefreshMap()
    if ns.RefreshHUD then ns.RefreshHUD() end
    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
end

function DungeonRouteWindow.resolvePageHasArea(p, area)
    if not area or not p.areas then return false end
    if not p.areaSet then
        p.areaSet = {}
        for _, a in ipairs(p.areas) do
            local nodeEntry = ns.Normalize(a)
            if nodeEntry then p.areaSet[nodeEntry] = true end
        end
    end
    return p.areaSet[area] == true
end

function DungeonRouteWindow.resolvePageByKey(greenVal, lookupKey)
    if not lookupKey then return nil end
    for _, p in ipairs(greenVal.pages) do if p.key == lookupKey then return p end end
end

function DungeonRouteWindow.learnedSet(d, greenVal)
    local all = ns.db.floorAreas
    return all and all[d.key .. (d.editSpace or "") .. (greenVal == d.bliz and ":b" or ":a")]
end

function DungeonRouteWindow.bossAreaPage(d, area)
    local bossAreas = ns.BossAreas
    if not (area and bossAreas and bossAreas.stepArea) then return nil end
    local found
    for index, step in ipairs(d.steps or {}) do
        local text = bossAreas.stepArea(d, step)
        if text and ns.Normalize(text) == area then
            local pageKey = DungeonRouteWindow.stepGeo(d, index)
            if pageKey then
                if found and found ~= pageKey then return nil end
                found = pageKey
            end
        end
    end
    return found
end

function DungeonRouteWindow.learnedPage(d, greenVal, area)
    if not area or (ns.IsMainDungeonZone and ns.IsMainDungeonZone(d, area)) then return nil end
    local resolvedValue = DungeonRouteWindow.learnedSet(d, greenVal)
    local pageKey = resolvedValue and resolvedValue[area]

    if pageKey == nil then pageKey = DungeonRouteWindow.bossAreaPage(d, area) end
    return pageKey and DungeonRouteWindow.resolvePageByKey(greenVal, pageKey) or nil
end
function ns.LearnFloor(d, index)
    local area = unitState.area
    if not area or area == "" or (ns.IsMainDungeonZone and ns.IsMainDungeonZone(d, area)) then return end
    local greenVal = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    if not (greenVal.pages and #greenVal.pages > 1) then return end
    local pgVal = DungeonRouteWindow.stepGeo(d, index)
    if not pgVal then return end
    ns.db.floorAreas = ns.db.floorAreas or {}
    local lookupKey = d.key .. (d.editSpace or "") .. (greenVal == d.bliz and ":b" or ":a")
    local resolvedValue = ns.db.floorAreas[lookupKey] or {}
    ns.db.floorAreas[lookupKey] = resolvedValue
    if resolvedValue[area] == nil then resolvedValue[area] = pgVal elseif resolvedValue[area] ~= pgVal then resolvedValue[area] = false end
end

function DungeonRouteWindow.resolveFirstStepOnPage(d, pageKey)
    if not d or not pageKey then return nil end
    local firstVisible, firstUndone
    for index, step in ipairs(d.steps) do
        if ns.IsRouteStepVisibleOnFloor(step) and DungeonRouteWindow.stepOn(d, index, pageKey) == pageKey then
            if not firstVisible then firstVisible = index end
            if not firstUndone and not ns.IsRouteStepCompleted(d, index) then firstUndone = index end
            if ns.IsPrimaryRouteStep(step) and not ns.IsRouteStepCompleted(d, index) then return index end
        end
    end
    return firstUndone or firstVisible
end

function DungeonRouteWindow.selectFloor(d, pageKey)
    if not pageKey then return end

    local geo = d and DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    local offsets = geo and geo ~= d and geo.all and geo.all.offsets
    local fromKey = unitState.shownPage
    unitState.keep3DView = nil
    if offsets and fromKey and fromKey ~= pageKey and offsets[fromKey] and offsets[pageKey] then
        unitState.keep3DView = d
        local fromNav = navigation[d.key .. "/" .. fromKey]
        if fromNav then
            local a, b = offsets[fromKey], offsets[pageKey]
            local sa, sb = a[3] or 1, b[3] or 1
            navigation[d.key .. "/" .. pageKey] = {
                zoom = fromNav.zoom,
                x = (fromNav.x * sa + a[1] - b[1]) / sb,
                y = (fromNav.y * sa + a[2] - b[2]) / sb,
            }
        end
    end
    unitState.pageDungeon, unitState.pageGeo = d, geo
    unitState.page, unitState.pageManual = pageKey, true
    DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
    if d and d.key and ns and ns.db then
        if type(ns.db.floorPrefs) ~= "table" then ns.db.floorPrefs = {} end
        ns.db.floorPrefs[d.key] = pageKey
    end
    unitState.cardTrash = nil
    if d and (not unitState.selected or DungeonRouteWindow.stepOn(d, unitState.selected, pageKey) ~= pageKey) then

        local first = DungeonRouteWindow.resolveFirstStepOnPage(d, pageKey)
        unitState.selected = (first and not ns.IsRouteStepCompleted(d, first)) and first or nil
    end
end

function DungeonRouteWindow.confirmedFloor(d)
    if d ~= unitState.current then return end
    local geo = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    if unitState.area then
        local observed = DungeonRouteWindow.learnedSet(d, geo)
        if not (observed and observed[unitState.area] == false) then
            local learned = DungeonRouteWindow.learnedPage(d, geo, unitState.area)
            local found
            for _, page in ipairs(geo.pages or {}) do
                if DungeonRouteWindow.resolvePageHasArea(page, unitState.area) then
                    if found then found = false; break end
                    found = page
                end
            end
            if found == false then found = nil end
            if found and learned and found ~= learned then
                -- ambiguous between area list and learned; fall through to 3D GPS if locked
            elseif found or learned then
                return found or learned
            end
        end
    end
    local gps = ns.IndoorGPS and ns.IndoorGPS.GetEstimate and ns.IndoorGPS.GetEstimate(d)
    if gps and gps.locked and gps.page and geo then
        local gp = DungeonRouteWindow.resolvePageByKey(geo, gps.page)
        if gp and gp.key ~= "all" then return gp end
    end
end

local AUTO_FLOOR_DEBOUNCE = 0.45

function DungeonRouteWindow.resolveCurrentPage(d)
    if not DungeonRouteWindow.containsMap(d) then return nil end
    local greenVal = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    if unitState.pageDungeon ~= d or unitState.pageGeo ~= greenVal then
        unitState.pageDungeon, unitState.pageGeo, unitState.page, unitState.pageManual = d, greenVal, nil, false
        DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
    end

    local savedPref = d and d.key and ns and ns.db and ns.db.floorPrefs and ns.db.floorPrefs[d.key]
    local allPage = greenVal.all and DungeonRouteWindow.resolvePageByKey(greenVal, greenVal.all.key)
    if allPage and not ns.db.autoFloor then
        if unitState.pageManual and unitState.page then
            local p = DungeonRouteWindow.resolvePageByKey(greenVal, unitState.page)
            if p then return p end
        end
        return allPage
    end
    local here = (d == unitState.current) and #greenVal.pages > 1

    if here and unitState.areaChanged then
        unitState.areaChanged = nil
        for _, p in ipairs(greenVal.pages) do
            if DungeonRouteWindow.resolvePageHasArea(p, unitState.area) then unitState.pageManual = false; break end
        end
        if DungeonRouteWindow.learnedPage(d, greenVal, unitState.area) then unitState.pageManual = false end
    end
    if unitState.pageManual and unitState.page then
        local p = DungeonRouteWindow.resolvePageByKey(greenVal, unitState.page)
        if p then return p end
    end
    if here and ns.db and ns.db.autoFloor and not unitState.targetStep then
        local loc = ns.PlayerLocation
        local est = loc and loc.GetEstimate and loc.GetEstimate(d)
        local trusted = loc and loc.TrustedPage and loc.TrustedPage(est)
        if trusted then
            local estPage = DungeonRouteWindow.resolvePageByKey(greenVal, trusted)
            if estPage then
                local now = (type(GetTime) == "function" and GetTime()) or 0
                if DungeonRouteWindow.pendingAutoFloorPage == trusted
                    and (now - (DungeonRouteWindow.pendingAutoFloorAt or 0)) < AUTO_FLOOR_DEBOUNCE
                    and unitState.shownPage and unitState.shownPage ~= trusted then
                    local curPage = DungeonRouteWindow.resolvePageByKey(greenVal, unitState.shownPage)
                    if curPage then return curPage end
                end
                return estPage
            end
        end
    end
    if here and allPage and ns.db.autoFloor and not unitState.targetStep then
        return DungeonRouteWindow.confirmedFloor(d) or allPage
    end
    if here then

        local p = unitState.targetStep and DungeonRouteWindow.resolvePageByKey(greenVal, (DungeonRouteWindow.stepGeo(d, unitState.targetStep)))
        if p then return p end

        if savedPref == "all" and allPage and not (ns.db and ns.db.autoFloor) then
            return allPage
        end

        local fits = {}
        for _, priorityQueue in ipairs(greenVal.pages) do
            if DungeonRouteWindow.resolvePageHasArea(priorityQueue, unitState.area) then fits[#fits + 1] = priorityQueue end
        end
        if #fits > 0 then
            local niVal = ns.ResolveNextIncompleteStep(d)
            local want = niVal and DungeonRouteWindow.stepGeo(d, niVal)
            for _, priorityQueue in ipairs(fits) do if priorityQueue.key == want then return priorityQueue end end
            for _, priorityQueue in ipairs(fits) do if priorityQueue.key == unitState.shownPage then return priorityQueue end end
            return fits[1]
        end
        local lpVal = DungeonRouteWindow.learnedPage(d, greenVal, unitState.area)
        if lpVal then return lpVal end
    end
    if savedPref then
        local prefPage = DungeonRouteWindow.resolvePageByKey(greenVal, savedPref)
        if prefPage then return prefPage end
    end
    local index = ns.ResolveNextIncompleteStep(d)
    local want = index and DungeonRouteWindow.stepGeo(d, index)
    for _, p in ipairs(greenVal.pages) do if p.key == want then return p end end
    return greenVal.pages[1]
end

function DungeonRouteWindow.syncMenu()
    local cfVal = ns.GetConfigFrame and ns.GetConfigFrame()
        if cfVal and cfVal:IsShown() and cfVal.RefreshCfg then
            cfVal.RefreshCfg()
    end
end

local PICKER_MIN_W = 200
local PICKER_ROW_H, PICKER_EDGE, PICKER_GAP = 22, 8, 2
function DungeonRouteWindow.pickerWidth(boxWidth)
    local w = tonumber(boxWidth) or 0
    return math.max(PICKER_MIN_W, math.floor(w + 0.5))
end
function DungeonRouteWindow.fitPickerWidth(maxWidth)
    if not (picker and dropdown) then return end
    local w = DungeonRouteWindow.pickerWidth(math.max(252, dropdown:GetWidth(), canvasFrame and canvasFrame:GetWidth() or 0))
    w = math.min(w, maxWidth or w)
    picker:SetWidth(w)
    local rowWidth = math.max(1, w - (picker.scrollable and 30 or 12))
    if picker.content then picker.content:SetWidth(rowWidth) end
    for _, buttonWidget in ipairs(picker.buttons or {}) do buttonWidget:SetWidth(rowWidth) end
    for _, hdr in ipairs(picker.headers or {}) do hdr:SetWidth(rowWidth) end
    if picker.layoutFilterBar then picker.layoutFilterBar(w - 12) end
    return w
end

function DungeonRouteWindow.scrollPicker(offset)
    offset = math.max(0, math.min(picker.maxOffset or 0, offset))
    picker.scroll:SetVerticalScroll(offset)
    if picker.scrollBar then picker.scrollBar:SetValue(offset) end
end

function DungeonRouteWindow.layoutPicker(selectedY)
    local left, bottom, top = dropdown:GetLeft(), dropdown:GetBottom(), dropdown:GetTop()
    if not (left and bottom and top) then return end

    local ddScale = dropdown:GetEffectiveScale()
    local uiScale = UIParent:GetEffectiveScale()
    if not (ddScale and ddScale > 0 and uiScale and uiScale > 0) then return end
    local scale = uiScale / ddScale
    local screenW, screenH = UIParent:GetWidth() * scale, UIParent:GetHeight() * scale
    local barH = 26
    local contentHeight = math.max(PICKER_ROW_H, picker.totalContentH or (#picker.buttons * PICKER_ROW_H))
    local desired = contentHeight + barH + 8
    local below, above = bottom - PICKER_EDGE - PICKER_GAP, screenH - top - PICKER_EDGE - PICKER_GAP
    local opensUp = below < desired and above > below
    local room = math.max(barH + PICKER_ROW_H + 8, math.floor(opensUp and above or below))
    local scrollRoom = math.max(PICKER_ROW_H, room - barH - 8)
    local rows = math.max(1, math.floor(scrollRoom / PICKER_ROW_H))
    local height = math.min(desired, room, rows * PICKER_ROW_H + barH + 8)
    picker.maxOffset = math.max(0, contentHeight - math.max(1, height - barH - 8))
    picker.scrollable = picker.maxOffset > 0
    local offset = picker.scroll:GetVerticalScroll()

    local width = DungeonRouteWindow.fitPickerWidth(math.max(1, screenW - 2 * PICKER_EDGE))
    local x = math.max(PICKER_EDGE, math.min(left, screenW - PICKER_EDGE - width)) - left
    picker:ClearAllPoints()
    picker:SetPoint(opensUp and "BOTTOMLEFT" or "TOPLEFT", dropdown, opensUp and "TOPLEFT" or "BOTTOMLEFT", x,
                    opensUp and PICKER_GAP or -PICKER_GAP)
    picker:SetHeight(height)
    picker.scroll:ClearAllPoints()
    picker.scroll:SetPoint("TOPLEFT", 6, -(barH + 4))
    picker.scroll:SetPoint("BOTTOMRIGHT", picker.scrollable and -24 or -6, 4)
    if picker.scroll.UpdateScrollChildRect then picker.scroll:UpdateScrollChildRect() end
    if picker.scrollBar then
        picker.scrollBar:SetMinMaxValues(0, picker.maxOffset)
        picker.scrollBar:SetShown(picker.scrollable)
    end
    if selectedY then offset = selectedY - math.floor((height - barH - 8) * 0.5) end
    DungeonRouteWindow.scrollPicker(offset)
end

function DungeonRouteWindow.resolveDungeonCategory(d)
    local rs = d and d.raidSize
    if rs == 10 then return "10" end
    if rs == 20 then return "20" end
    if rs == 40 then return "40" end
    if type(rs) == "number" and rs > 5 then return tostring(rs) end
    return "5"
end

function DungeonRouteWindow.buildPicker()
    picker = CreateFrame("Frame", nil, containerFrame, "BackdropTemplate")
    DungeonRouteWindow.applyPanelBackdrop(picker, 0.97)
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetFrameLevel(containerFrame:GetFrameLevel() + 40)
    if picker.SetClampedToScreen then picker:SetClampedToScreen(true) end
    picker:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -2)
    picker:SetSize(268, PICKER_ROW_H + 34)
    picker:EnableMouse(true)

    local filterBar = CreateFrame("Frame", nil, picker)
    filterBar:SetPoint("TOPLEFT", 6, -4)
    filterBar:SetPoint("TOPRIGHT", -6, -4)
    filterBar:SetHeight(20)
    picker.filterBar = filterBar
    picker.filterKey = "all"
    picker.catButtons = {}
    picker.headers = {}

    local scroll = CreateFrame("ScrollFrame", "BayzUI_DungeonGuidePickerScroll", picker, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(256, math.max(1, #ns.Dungeons * PICKER_ROW_H))
    scroll:SetScrollChild(content)
    picker.scroll, picker.content = scroll, content
    picker.scrollBar = scroll.ScrollBar or _G.BayzUI_DungeonGuidePickerScrollScrollBar
    local function wheel(_, delta)
        DungeonRouteWindow.scrollPicker(scroll:GetVerticalScroll() - delta * PICKER_ROW_H * 3)
    end
    picker:EnableMouseWheel(true)
    picker:SetScript("OnMouseWheel", wheel)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", wheel)

    local catDefs = {
        { key = "all", shortKey = "CAT_ALL",       fb = "All" },
        { key = "5",   shortKey = "CAT_SHORT_5",   labelKey = "CAT_DUNGEON_5", fb = "5P",  hdrFb = "5-Player Dungeons", col = { 0.44, 0.86, 0.92 } },
        { key = "10",  shortKey = "CAT_SHORT_10",  labelKey = "CAT_RAID_10",   fb = "10P", hdrFb = "10-Player Raids",   col = { 0.48, 0.72, 1.00 } },
        { key = "20",  shortKey = "CAT_SHORT_20",  labelKey = "CAT_RAID_20",   fb = "20P", hdrFb = "20-Player Raids",   col = { 0.80, 0.56, 1.00 } },
        { key = "40",  shortKey = "CAT_SHORT_40",  labelKey = "CAT_RAID_40",   fb = "40P", hdrFb = "40-Player Raids",   col = { 1.00, 0.72, 0.28 } },
    }
    picker.catDefs = catDefs

    picker.buttons = {}
    for entryKey, d in ipairs(ns.Dungeons) do
        local buttonWidget = CreateFrame("Button", nil, content)
        buttonWidget:SetSize(256, PICKER_ROW_H)
        buttonWidget:SetPoint("TOPLEFT", 0, -(entryKey - 1) * PICKER_ROW_H)
        buttonWidget:EnableMouseWheel(true)
        buttonWidget:SetScript("OnMouseWheel", wheel)
        local hlVal = buttonWidget:CreateTexture(nil, "HIGHLIGHT"); hlVal:SetAllPoints(); hlVal:SetColorTexture(1, 1, 1, 0.1)
        buttonWidget.text = buttonWidget:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        buttonWidget.text:SetPoint("LEFT", 6, 0)
        buttonWidget.lv = buttonWidget:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        buttonWidget.lv:SetPoint("RIGHT", -4, 0)
        buttonWidget.text:SetPoint("RIGHT", buttonWidget.lv, "LEFT", -6, 0)
        buttonWidget.text:SetJustifyH("LEFT")
        if buttonWidget.text.SetWordWrap then buttonWidget.text:SetWordWrap(false) end
        buttonWidget:SetScript("OnClick", function()
            DungeonRouteWindow.closeAllPopups()
            ns.SelectDungeon(d)
        end)
        buttonWidget.dungeon = d
        buttonWidget.catKey = DungeonRouteWindow.resolveDungeonCategory(d)
        picker.buttons[entryKey] = buttonWidget
    end

    local function acquireHeader(idx)
        local hdr = picker.headers[idx]
        if hdr then return hdr end
        hdr = CreateFrame("Frame", nil, content)
        hdr:SetHeight(19)
        hdr.bg = hdr:CreateTexture(nil, "BACKGROUND")
        hdr.bg:SetAllPoints()
        hdr.bg:SetColorTexture(0.11, 0.15, 0.20, 0.92)
        hdr.bar = hdr:CreateTexture(nil, "ARTWORK")
        hdr.bar:SetPoint("LEFT", 0, 0)
        hdr.bar:SetSize(3, 15)
        hdr.text = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hdr.text:SetPoint("LEFT", 7, 0)
        hdr.text:SetPoint("RIGHT", -6, 0)
        hdr.text:SetJustifyH("LEFT")
        if hdr.text.SetWordWrap then hdr.text:SetWordWrap(false) end
        picker.headers[idx] = hdr
        return hdr
    end

    function picker.styleCatButton(cb)
        if not cb then return end
        local active = (picker.filterKey == cb.catKey)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            if active then
                ns.UIKit:SetButtonStateColors(cb, 0.18, 0.26, 0.33, 0.98, 0.35, 0.88, 0.84, 0.95)
            else
                ns.UIKit:SetButtonStateColors(cb, 0.09, 0.12, 0.16, 0.98, 0.20, 0.28, 0.34, 0.85)
            end
        else
            if cb.SetBackdropColor then
                cb:SetBackdropColor(active and 0.18 or 0.09, active and 0.26 or 0.12, active and 0.33 or 0.16, 0.98)
            end
            if cb.SetBackdropBorderColor then
                if active then
                    cb:SetBackdropBorderColor(0.35, 0.88, 0.84, 0.95)
                else
                    cb:SetBackdropBorderColor(0.20, 0.28, 0.34, 0.85)
                end
            end
        end
        if cb.label then
            cb.label:SetText(L[cb.shortKey] or cb.fb)
            if active then
                cb.label:SetTextColor(0.42, 0.98, 0.92)
            else
                cb.label:SetTextColor(0.80, 0.85, 0.90)
            end
        end
    end

    function picker.layoutFilterBar(availW)
        local n = #picker.catButtons
        if n == 0 then return end
        local gap = 3
        local bw = math.max(36, math.floor((math.max(200, availW or 240) - gap * (n - 1)) / n))
        for i, cb in ipairs(picker.catButtons) do
            cb:ClearAllPoints()
            cb:SetPoint("LEFT", filterBar, "LEFT", (i - 1) * (bw + gap), 0)
            cb:SetSize(bw, 19)
            picker.styleCatButton(cb)
        end
    end

    function DungeonRouteWindow.refreshPickerList(resetScroll)
        local activeFilter = picker.filterKey or "all"
        local groups = {}
        for _, cd in ipairs(catDefs) do
            if cd.key ~= "all" then
                groups[cd.key] = {}
            end
        end
        for entryKey, d in ipairs(ns.Dungeons) do
            local ck = DungeonRouteWindow.resolveDungeonCategory(d)
            if not groups[ck] then groups[ck] = {} end
            groups[ck][#groups[ck] + 1] = entryKey
        end

        for _, btn in ipairs(picker.buttons) do btn:Hide() end
        for _, hdr in ipairs(picker.headers) do hdr:Hide() end

        local y = 0
        local hdrIdx = 0
        local selectedY = nil
        local rowW = math.max(180, (picker.content and picker.content:GetWidth()) or 240)
        for _, cd in ipairs(catDefs) do
            local ck = cd.key
            if ck ~= "all" and (activeFilter == "all" or activeFilter == ck) then
                local list = groups[ck]
                if list and #list > 0 then
                    hdrIdx = hdrIdx + 1
                    local hdr = acquireHeader(hdrIdx)
                    local col = cd.col or { 0.8, 0.85, 0.9 }
                    hdr:ClearAllPoints()
                    hdr:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
                    hdr:SetWidth(rowW)
                    hdr.bar:SetColorTexture(col[1], col[2], col[3], 0.95)
                    local title = (L[cd.labelKey] or cd.hdrFb) .. (" (%d)"):format(#list)
                    hdr.text:SetText(title)
                    hdr.text:SetTextColor(col[1], col[2], col[3])
                    hdr:Show()
                    y = y + 20

                    for _, entryKey in ipairs(list) do
                        local d = ns.Dungeons[entryKey]
                        local btn = picker.buttons[entryKey]
                        btn:ClearAllPoints()
                        btn:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
                        btn:SetWidth(rowW)
                        btn.text:SetText((d == unitState.current and "|cff55ff55> |r" or "") .. translationHelper(d.name))
                        if d.raidSize then
                            local shortTag = L["CAT_SHORT_" .. tostring(d.raidSize)] or (tostring(d.raidSize) .. "P")
                            btn.lv:SetText(("%s · %s"):format(d.levels or "60", shortTag))
                            btn.lv:SetTextColor(col[1], col[2], col[3])
                        else
                            btn.lv:SetText(d.levels or "")
                            btn.lv:SetTextColor(0.86, 0.78, 0.45)
                        end
                        if d == unitState.viewed then
                            selectedY = y
                            btn.text:SetTextColor(1, 0.82, 0)
                        else
                            btn.text:SetTextColor(1, 1, 1)
                        end
                        btn:Show()
                        y = y + PICKER_ROW_H
                    end
                    y = y + 2
                end
            end
        end
        picker.totalContentH = math.max(PICKER_ROW_H, y)
        content:SetHeight(picker.totalContentH)
        for _, cb in ipairs(picker.catButtons or {}) do
            picker.styleCatButton(cb)
        end
        DungeonRouteWindow.layoutPicker(resetScroll and 0 or selectedY)
    end

    for i, cd in ipairs(catDefs) do
        local cb = DungeonRouteWindow.createStyledButton(filterBar, L[cd.shortKey] or cd.fb, 42, nil, function()
            picker.filterKey = cd.key
            DungeonRouteWindow.refreshPickerList(true)
        end)
        cb.catKey = cd.key
        cb.shortKey = cd.shortKey
        cb.fb = cd.fb
        cb:SetHeight(19)
        cb:HookScript("OnLeave", function(self)
            picker.styleCatButton(self)
        end)
        picker.catButtons[i] = cb
    end

    picker:SetScript("OnShow", function()
        DungeonRouteWindow.refreshPickerList(false)
    end)
    pcall(picker.RegisterEvent, picker, "DISPLAY_SIZE_CHANGED")
    pcall(picker.RegisterEvent, picker, "UI_SCALE_CHANGED")
    picker:SetScript("OnEvent", function(self)
        if self:IsShown() then DungeonRouteWindow.layoutPicker() end
    end)
    picker:Hide()
end

DungeonRouteWindow.MEDALLION_TEX = {
    bg       = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionBg",
    numBg    = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionNumBg",
    final    = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionFinal",
    boss     = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionBoss",
    optional = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionOptional",
    rare     = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionRare",
    npc      = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionRare",
    other    = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionRare",
}

DungeonRouteWindow._npcDisplayCache = DungeonRouteWindow._npcDisplayCache or {}
DungeonRouteWindow._probedNpcs = DungeonRouteWindow._probedNpcs or {}

function DungeonRouteWindow.cacheStepDisplayID(npcID, did, step)
    did = tonumber(did)
    if not did or did <= 0 then return false end
    if npcID and tonumber(npcID) then
        DungeonRouteWindow._npcDisplayCache[tonumber(npcID)] = did
        if ns and ns.db then
            if type(ns.db.npcDisplayCache) ~= "table" then ns.db.npcDisplayCache = {} end
            ns.db.npcDisplayCache[tonumber(npcID)] = did
        end
    end
    if step and (type(step.model) ~= "number" or step.model <= 0) then
        step.model = did
        return true
    end
    return false
end

function DungeonRouteWindow.resolveStepDisplayID(step)
    if not step then return nil end
    if type(step.model) == "number" and step.model > 0 then
        return step.model
    elseif type(step.models) == "table" and step.models[1] then
        local m1 = step.models[1]
        if type(m1) == "number" and m1 > 0 then
            return m1
        elseif type(m1) == "table" and type(m1.id) == "number" and m1.id > 0 then
            return m1.id
        end
    end
    local dbCache = ns and ns.db and ns.db.npcDisplayCache
    local memCache = DungeonRouteWindow._npcDisplayCache
    local npcs = step.npc
    if type(npcs) == "number" and npcs > 0 then
        local did = (memCache and memCache[npcs]) or (dbCache and dbCache[npcs])
        if type(did) == "number" and did > 0 then return did end
    elseif type(npcs) == "table" then
        for _, nid in ipairs(npcs) do
            if type(nid) == "number" and nid > 0 then
                local did = (memCache and memCache[nid]) or (dbCache and dbCache[nid])
                if type(did) == "number" and did > 0 then return did end
            end
        end
    end
    return nil
end

function DungeonRouteWindow.probeMissingPortraits(d)
    DungeonRouteWindow._probeGen = (DungeonRouteWindow._probeGen or 0) + 1
    local myGen = DungeonRouteWindow._probeGen
    if not d or not d.steps or not CreateFrame or not (C_Timer and C_Timer.After) then return end
    if type(SetPortraitTextureFromCreatureDisplayID) ~= "function" then return end
    local queue, seen = {}, {}
    for _, step in ipairs(d.steps) do
        if (step.kind == "boss" or step.kind == "rare") and not DungeonRouteWindow.resolveStepDisplayID(step) then
            local npcs = type(step.npc) == "table" and step.npc or (type(step.npc) == "number" and { step.npc } or nil)
            if npcs then
                for _, nid in ipairs(npcs) do
                    if type(nid) == "number" and nid > 0 and not seen[nid] and not DungeonRouteWindow._probedNpcs[nid] then
                        seen[nid] = true
                        queue[#queue + 1] = { nid = nid, step = step }
                        break
                    end
                end
            end
        end
    end
    if #queue == 0 then
        if DungeonRouteWindow._portraitProbe and DungeonRouteWindow._portraitProbe.Hide then
            DungeonRouteWindow._portraitProbe:Hide()
        end
        return
    end
    local probe = DungeonRouteWindow._portraitProbe
    if not probe then
        local okP, pm = pcall(CreateFrame, "PlayerModel", nil, UIParent or containerFrame)
        if not okP or not pm or not pm.SetCreature or not pm.GetDisplayInfo then return end
        pm:SetSize(2, 2)
        if pm.SetPoint then pm:SetPoint("BOTTOMLEFT", UIParent or containerFrame, "BOTTOMLEFT", -10, -10) end
        if pm.SetAlpha then pm:SetAlpha(0) end
        if pm.EnableMouse then pm:EnableMouse(false) end
        probe = pm
        DungeonRouteWindow._portraitProbe = probe
    end
    local idx = 1
    local anyUpdated = false
    local function stepProbe()
        if DungeonRouteWindow._probeGen ~= myGen or unitState.viewed ~= d then
            if probe.Hide then probe:Hide() end
            return
        end
        local item = queue[idx]
        if not item then
            if probe.Hide then probe:Hide() end
            if anyUpdated and unitState.viewed == d and ns.RefreshMap then ns.RefreshMap(true) end
            return
        end
        DungeonRouteWindow._probedNpcs[item.nid] = true
        if probe.Show then probe:Show() end
        if probe.ClearModel then pcall(probe.ClearModel, probe) end
        local okD0, prevDisp = pcall(probe.GetDisplayInfo, probe)
        local okF0, prevFile = pcall(probe.GetModelFileID or function() end, probe)
        prevDisp = okD0 and tonumber(prevDisp) or 0
        prevFile = okF0 and tonumber(prevFile) or 0
        local okS = pcall(probe.SetCreature, probe, item.nid)
        if not okS then
            idx = idx + 1; stepProbe(); return
        end
        local function checkLoaded(retries)
            if DungeonRouteWindow._probeGen ~= myGen or unitState.viewed ~= d then
                if probe.Hide then probe:Hide() end
                return
            end
            local okD, did = pcall(probe.GetDisplayInfo, probe)
            local okF, fid = pcall(probe.GetModelFileID or function() end, probe)
            did = okD and tonumber(did) or 0
            fid = okF and tonumber(fid) or 0
            local changed = (did > 0 and did ~= prevDisp) or (did > 0 and fid > 0 and fid ~= prevFile)
            if changed then
                if DungeonRouteWindow.cacheStepDisplayID(item.nid, did, item.step) then
                    anyUpdated = true
                end
                idx = idx + 1; stepProbe()
            elseif retries > 0 then
                C_Timer.After(0.55, function() checkLoaded(retries - 1) end)
            else
                idx = idx + 1; stepProbe()
            end
        end
        C_Timer.After(0.25, function() checkLoaded(1) end)
    end
    stepProbe()
end

DungeonRouteWindow.TIER_COLORS = {
    final    = { 1.00, 0.72, 0.14 },
    optional = { 0.78, 0.56, 0.30 },
    boss     = { 0.96, 0.80, 0.24 },
    rare     = { 0.72, 0.84, 0.96 },
    npc      = { 0.35, 0.78, 0.98 },
    other    = { 0.82, 0.85, 0.90 },
}

function DungeonRouteWindow.resolveStepTier(d, index)
    local tc = DungeonRouteWindow.TIER_COLORS
    local step = d and d.steps and d.steps[index]
    if not step then
        return "other", nil, tc.other, 0.90
    end
    if d._finalBossIdx == nil then
        local lastMain, bossCnt = nil, 0
        for i, s in ipairs(d.steps or {}) do
            if s.kind == "boss" then
                bossCnt = bossCnt + 1
                if not s.optional then lastMain = i end
            end
        end
        d._finalBossIdx = lastMain or false
        d._bossCount = bossCnt
    end
    local displayID = DungeonRouteWindow.resolveStepDisplayID(step)
    if step.kind == "boss" then
        if (d._finalBossIdx and index == d._finalBossIdx) or (d.raidSize and not step.optional and (d._bossCount or 0) == 1) then
            return "final", displayID, tc.final, 1.54
        elseif step.optional then
            return "optional", displayID, tc.optional, 1.06
        else
            return "boss", displayID, tc.boss, 1.28
        end
    elseif step.kind == "rare" then
        return "rare", displayID, tc.rare, 1.00
    elseif step.kind == "npc" then
        return "npc", displayID, tc.npc, 0.88
    end
    local cat = DungeonRouteWindow.resolveCategory(step)
    return "other", displayID, CAT[cat] or tc.other, 0.86
end

function DungeonRouteWindow.applyPortraitToMarker(marker, d, index, step, baseSize, done, selected, optPortraitBase)
    baseSize = baseSize or MAP_SKULL_SIZE
    local tier, displayID, ringCol, sizeScale = DungeonRouteWindow.resolveStepTier(d, index)
    local portraitBase = optPortraitBase or math.max(22, baseSize)
    local portraitSize = math.max(16, math.floor(portraitBase * sizeScale + 0.5))
    local fallbackSize = math.max(10, math.floor(baseSize * sizeScale + 0.5))
    local mTex = DungeonRouteWindow.MEDALLION_TEX
    local curBg = rawget(marker, "medallionBg")
    local curPortrait = rawget(marker, "portrait")
    local curFrame = rawget(marker, "medallionFrame")
    local curRing = rawget(marker, "tierRing")
    local canPortrait = (displayID ~= nil and type(SetPortraitTextureFromCreatureDisplayID) == "function")
    if canPortrait then
        if not curBg and marker.CreateTexture then
            local bg = marker:CreateTexture(nil, "BORDER", nil, 1)
            bg:SetPoint("CENTER", 0, 0)
            bg:SetTexture(mTex.bg)
            curBg = bg
            marker.medallionBg = bg
        end
        if not curPortrait and marker.CreateTexture then
            local p = marker:CreateTexture(nil, "ARTWORK", nil, 2)
            p:SetPoint("CENTER", 0, 0)
            if marker.CreateMaskTexture and p.AddMaskTexture then
                local pm = marker:CreateMaskTexture()
                pm:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                pm:SetAllPoints(p)
                p:AddMaskTexture(pm)
                marker.portraitMask = pm
            else
                p:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            end
            curPortrait = p
            marker.portrait = p
        end
        if not curFrame and marker.CreateTexture then
            local fr = marker:CreateTexture(nil, "OVERLAY", nil, 1)
            fr:SetPoint("CENTER", 0, 0)
            curFrame = fr
            marker.medallionFrame = fr
        end
        local ok = false
        if curPortrait then
            if rawget(marker, "_portraitModel") == displayID then
                ok = true
            else
                ok = pcall(SetPortraitTextureFromCreatureDisplayID, curPortrait, displayID)
                marker._portraitModel = ok and displayID or false
            end
        end
        if ok then
            marker:SetSize(portraitSize, portraitSize)
            marker._isPortrait = true
            local curBack = rawget(marker, "back")
            if type(curBack) == "table" and curBack.Hide then curBack:Hide() end
            if type(curRing) == "table" and curRing.Hide then curRing:Hide() end

            local frameSz = math.floor(portraitSize * (tier == "final" and 1.10 or 1.06) + 0.5)
            local innerFace = math.max(13, math.floor(frameSz * 0.87 + 0.5))
            if curBg then
                curBg:SetSize(innerFace, innerFace)
                curBg:SetVertexColor(done and 0.72 or 1, done and 0.72 or 1, done and 0.72 or 1, 1)
                curBg:Show()
            end
            curPortrait:SetSize(innerFace, innerFace)
            if curPortrait.SetDesaturated then pcall(curPortrait.SetDesaturated, curPortrait, done and true or false) end
            if done then
                curPortrait:SetVertexColor(0.80, 0.80, 0.80, 1)
                curPortrait:SetAlpha(0.78)
            else
                curPortrait:SetVertexColor(1, 1, 1, 1)
                curPortrait:SetAlpha(step and step.optional and 0.92 or 1)
            end
            curPortrait:Show()
            if curFrame then
                curFrame:SetTexture(mTex[tier] or mTex.boss)
                curFrame:SetSize(frameSz, frameSz)
                if curFrame.SetDesaturated then pcall(curFrame.SetDesaturated, curFrame, done and true or false) end
                if selected then
                    curFrame:SetVertexColor(1.00, 0.96, 0.65, 1.0)
                elseif done then
                    curFrame:SetVertexColor(0.58, 0.76, 0.64, 0.94)
                elseif tier == "npc" then
                    curFrame:SetVertexColor(0.54, 0.86, 1.00, 1.0)
                elseif tier == "rare" then
                    curFrame:SetVertexColor(0.95, 0.98, 1.00, 1.0)
                else
                    curFrame:SetVertexColor(1.00, 1.00, 1.00, 1.0)
                end
                curFrame:Show()
            end
            return true, portraitSize, tier
        end
    end
    marker._isPortrait = false
    marker._portraitModel = false
    if type(curBg) == "table" and curBg.Hide then curBg:Hide() end
    if type(curPortrait) == "table" and curPortrait.Hide then curPortrait:Hide() end
    if type(curFrame) == "table" and curFrame.Hide then curFrame:Hide() end
    if type(curRing) == "table" and curRing.Hide then curRing:Hide() end
    return false, fallbackSize, tier
end

function DungeonRouteWindow.resolveMarker(entryKey)
    local matchRef = markers[entryKey]
    if matchRef then return matchRef end
    matchRef = CreateFrame("Button", nil, overlay)
    matchRef:SetSize(MAP_MARK_SIZE, MAP_MARK_SIZE)
    matchRef:SetFrameLevel(overlay:GetFrameLevel() + 4)
    matchRef.leader = overlay:CreateLine(nil, "ARTWORK")
    matchRef.leader:SetThickness(1)
    matchRef.leader:SetColorTexture(1, 1, 1, 0.65)
    matchRef.leader:Hide()
    matchRef.glow = DungeonRouteWindow.applyCircularMask(matchRef, "BACKGROUND", 13)
    matchRef.glow:SetVertexColor(1, 0.82, 0, 0.55)
    matchRef.glow:SetBlendMode("ADD")
    if matchRef.glow.CreateAnimationGroup then
        local agVal = matchRef.glow:CreateAnimationGroup()
        local a = agVal:CreateAnimation("Alpha")
        a:SetFromAlpha(1); a:SetToAlpha(0.25); a:SetDuration(0.7)
        agVal:SetLooping("BOUNCE")
        matchRef.pulse = agVal
    end
    matchRef.ring = DungeonRouteWindow.applyCircularMask(matchRef, "BORDER", 8.5)
    matchRef.circle = DungeonRouteWindow.applyCircularMask(matchRef, "ARTWORK", 8)
    matchRef.text = matchRef:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    matchRef.text:SetPoint("CENTER", 0, 0)
    matchRef.icon = matchRef:CreateTexture(nil, "OVERLAY")
    matchRef.icon:SetSize(6.5, 6.5); matchRef.icon:SetPoint("CENTER", 0, 0)
    matchRef.label = matchRef:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    matchRef.label:SetPoint("TOP", matchRef, "BOTTOM", 0, -3)
    matchRef.label:Hide()
    matchRef.badge = DungeonRouteWindow.applyCircularMask(matchRef, "OVERLAY", 4, 1)
    matchRef.badge:ClearAllPoints(); matchRef.badge:SetPoint("TOPRIGHT", 1.5, 1.5)
    matchRef.badge:SetVertexColor(1, 0.82, 0, 1)
    matchRef.badgeText = matchRef:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    matchRef.badgeText:SetPoint("CENTER", matchRef.badge, "CENTER", 0, 0)
    matchRef.badgeText:SetText("!"); matchRef.badgeText:SetTextColor(0, 0, 0)

    matchRef.back = DungeonRouteWindow.applyCircularMask(matchRef, "BORDER", MAP_MARK_SIZE, 1)
    matchRef.back:SetVertexColor(0, 0, 0, 0.55)
    matchRef.back:Hide()
    matchRef.mark = matchRef:CreateTexture(nil, "ARTWORK", nil, 2)
    matchRef.mark:SetSize(MAP_MARK_SIZE, MAP_MARK_SIZE); matchRef.mark:SetPoint("CENTER", 0, 0)
    matchRef.mark:Hide()
    matchRef.numBg = matchRef:CreateTexture(nil, "OVERLAY", nil, 4)
    matchRef.numBg:SetTexture(DungeonRouteWindow.MEDALLION_TEX.numBg)
    matchRef.numBg:SetSize(14, 14)
    matchRef.numBg:SetPoint("CENTER", matchRef, "BOTTOMRIGHT", -1, 1)
    matchRef.numBg:Hide()
    matchRef.num = matchRef:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    matchRef.num:SetPoint("CENTER", matchRef.numBg, "CENTER", 0, 0)
    do local face = matchRef.num:GetFont(); if face then matchRef.num:SetFont(face, 10, "OUTLINE") end end
    matchRef.num:SetTextColor(1, 0.94, 0.55)
    matchRef.num:Hide()
    matchRef.questMark = matchRef:CreateTexture(nil, "OVERLAY", nil, 5)
    matchRef.questMark:SetSize(9, 11); matchRef.questMark:SetPoint("CENTER", matchRef, "TOPRIGHT", 1, 1)
    matchRef.questMark:Hide()
    matchRef.checkBg = DungeonRouteWindow.applyCircularMask(matchRef, "OVERLAY", 13, 4)
    matchRef.checkBg:ClearAllPoints()
    matchRef.checkBg:SetPoint("CENTER", matchRef, "BOTTOMRIGHT", -1, 1)
    matchRef.checkBg:SetVertexColor(0.05, 0.14, 0.08, 0.92)
    matchRef.checkBg:Hide()
    matchRef.check = matchRef:CreateTexture(nil, "OVERLAY", nil, 5)
    matchRef.check:SetTexture(CHECK)
    matchRef.check:SetSize(11, 11)
    matchRef.check:SetPoint("CENTER", matchRef.checkBg, "CENTER", 0, 0)
    matchRef.doneX = matchRef:CreateTexture(nil, "OVERLAY", nil, 4)
    matchRef.doneX:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    matchRef.doneX:SetSize(12, 12)
    matchRef.doneX:SetPoint("CENTER", 0, 0)
    matchRef.doneX:SetVertexColor(1.0, 0.25, 0.22, 0.94)
    matchRef.doneX:Hide()
    matchRef._isPortrait = false
    matchRef._savedLevel = false
    matchRef._ax = false
    matchRef._ay = false
    matchRef:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    matchRef:SetScript("OnEnter", function(self)
        if rawget(self, "_isPortrait") == true then
            if self.SetScale then
                pcall(self.SetScale, self, 1.18)
                local ax, ay = rawget(self, "_ax"), rawget(self, "_ay")
                if type(ax) == "number" and type(ay) == "number" then
                    self:ClearAllPoints()
                    self:SetPoint("CENTER", canvasFrame, "TOPLEFT", ax / 1.18, ay / 1.18)
                end
            end
            local curLvl = self.GetFrameLevel and self:GetFrameLevel() or nil
            if type(curLvl) == "number" and self.SetFrameLevel then
                if type(rawget(self, "_savedLevel")) ~= "number" then self._savedLevel = curLvl end
                self:SetFrameLevel(overlay:GetFrameLevel() + 18)
            end
        end
        DungeonRouteWindow.stepTooltip(self, unitState.viewed, self.index)
    end)
    matchRef:SetScript("OnLeave", function(self)
        if self.SetScale then
            pcall(self.SetScale, self, 1.0)
            local ax, ay = rawget(self, "_ax"), rawget(self, "_ay")
            if type(ax) == "number" and type(ay) == "number" then
                self:ClearAllPoints()
                self:SetPoint("CENTER", canvasFrame, "TOPLEFT", ax, ay)
            end
        end
        local savedLvl = rawget(self, "_savedLevel")
        if type(savedLvl) == "number" and self.SetFrameLevel then
            self:SetFrameLevel(savedLvl)
            self._savedLevel = false
        end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)
    matchRef:SetScript("OnHide", function(self)
        if self.SetScale then pcall(self.SetScale, self, 1.0) end
        local savedLvl = rawget(self, "_savedLevel")
        if type(savedLvl) == "number" and self.SetFrameLevel then
            self:SetFrameLevel(savedLvl)
            self._savedLevel = false
        end
        if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == self and GameTooltip_Hide then
            GameTooltip_Hide()
        end
    end)
    matchRef:SetScript("OnClick", function(self, button) DungeonRouteWindow.stepClick(unitState.viewed, self.index, button) end)
    markers[entryKey] = matchRef
    return matchRef
end

local DOOR_ATLAS = { "Dungeon", "poi-door-down", "poi-door" }
local LINK_ATLAS = { "poi-door-arrow-up", "poi-door-up", "poi-door" }
function DungeonRouteWindow.createDoorMark(labelKey, color, parent)
    parent = parent or overlay
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(DOOR_SIZE, DOOR_SIZE)
    f:SetFrameLevel(parent:GetFrameLevel() + 3)
    f.back = DungeonRouteWindow.applyCircularMask(f, "BORDER", DOOR_SIZE + 1)
    f.back:SetVertexColor(0, 0, 0, 0.6)
    f.ring = DungeonRouteWindow.applyCircularMask(f, "BACKGROUND", DOOR_SIZE + 2.5)
    f.ring:SetVertexColor(color[1], color[2], color[3], 0.9)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(DOOR_SIZE - 1.5, DOOR_SIZE - 1.5); f.icon:SetPoint("CENTER", 0, 0)
    local ok = false
    for _, name in ipairs(DOOR_ATLAS) do
        if DungeonRouteWindow.setMarkAtlas(f.icon, name) then ok = true; break end
    end
    if not ok then
        f.icon:SetColorTexture(color[1], color[2], color[3], 1)
        f.icon:SetSize(4, 4)
    end
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.text:SetPoint("TOP", f, "BOTTOM", 0, -2)
    do local face, size = f.text:GetFont(); if face then f.text:SetFont(face, (size or 12), "OUTLINE") end end
    ns.GetLocalizedEntryField(f.text, labelKey)
    f.text:SetTextColor(color[1], color[2], color[3])
    return f
end

function DungeonRouteWindow.createEntranceMark(parent)
    return DungeonRouteWindow.createDoorMark("LEG_ENTRANCE", CAT.entrance, parent)
end

local portalMarks = {}
function DungeonRouteWindow.plotPortals(greenVal, page, sc)
    local n = 0
    for _, po in ipairs(greenVal and greenVal.portals or {}) do
        if page and po.page == page.key and DungeonRouteWindow.inView(po.pos) then
            n = n + 1
            local f = portalMarks[n]
            if not f then f = DungeonRouteWindow.createDoorMark("LEG_EXIT", CAT.link); portalMarks[n] = f end
            DungeonRouteWindow.updateWidgetAnchorPosition(f, sc, po.pos)
            f:Show()
        end
    end
    for i = n + 1, #portalMarks do portalMarks[i]:Hide() end
end

function DungeonRouteWindow.resolveAlt(entryKey)
    local a = alts[entryKey]
    if a then return a end
    a = CreateFrame("Button", nil, overlay)
    a:SetSize(5.5, 5.5)
    a:SetFrameLevel(overlay:GetFrameLevel() + 2)
    a.ring = DungeonRouteWindow.applyCircularMask(a, "BORDER", 5.5)
    a.inner = DungeonRouteWindow.applyCircularMask(a, "ARTWORK", 4)
    a.inner:SetVertexColor(0, 0, 0, 0.3)
    a.text = a:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    a.text:SetPoint("CENTER", 0, 0)
    a.icon = a:CreateTexture(nil, "OVERLAY")
    a.icon:SetSize(4, 4); a.icon:SetPoint("CENTER", 0, 0)
    a:SetAlpha(0.6)
    a:SetScript("OnEnter", function(self)
        DungeonRouteWindow.stepTooltip(self, unitState.viewed, self.index)
        GameTooltip:AddLine(L.LEG_ALT, 0.8, 0.8, 0.8); GameTooltip:Show()
    end)
    a:SetScript("OnLeave", GameTooltip_Hide)
    alts[entryKey] = a
    return a
end

local LINK_ICON = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
function DungeonRouteWindow.resolveLink(entryKey)
    local leftPos = links[entryKey]
    if leftPos then return leftPos end
    leftPos = CreateFrame("Button", nil, overlay)
    leftPos:SetFrameLevel(overlay:GetFrameLevel() + 3)
    leftPos.leader = overlay:CreateLine(nil, "ARTWORK")
    leftPos.leader:SetThickness(1); leftPos.leader:SetColorTexture(0.45,0.8,1,0.65); leftPos.leader:Hide()
    leftPos:SetSize(LINK_SIZE, LINK_SIZE)
    leftPos.bg = DungeonRouteWindow.applyCircularMask(leftPos, "BACKGROUND", LINK_SIZE + 1)
    leftPos.bg:SetVertexColor(0.02, 0.06, 0.12, 0.8)
    leftPos.tex = leftPos:CreateTexture(nil, "ARTWORK")

    local doorOk = false
    for _, name in ipairs(LINK_ATLAS) do
        if DungeonRouteWindow.setMarkAtlas(leftPos.tex, name) then doorOk = true; break end
    end
    if doorOk then leftPos.tex:SetSize(LINK_SIZE - 1.5, LINK_SIZE - 1.5); leftPos.tex:SetPoint("CENTER", 0, 0)
    else leftPos.tex:SetSize(4.5, 4.5); leftPos.tex:SetPoint("BOTTOMRIGHT", 1.5, -1); leftPos.tex:SetTexture(LINK_ICON) end
    leftPos.doorIcon = doorOk
    leftPos.number=leftPos:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
    leftPos.number:SetPoint("CENTER");leftPos.number:SetTextColor(0.55,0.85,1)
    leftPos.name = leftPos:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    leftPos.name:SetPoint("TOP", leftPos, "BOTTOM", 0, -1)
    do local face, size = leftPos.name:GetFont(); if face then leftPos.name:SetFont(face, (size or 12), "OUTLINE") end end
    leftPos.name:SetTextColor(0.55, 0.85, 1)
    leftPos.nameBg = leftPos:CreateTexture(nil, "BORDER")
    leftPos.nameBg:SetColorTexture(0, 0, 0, 0.6)
    leftPos.nameBg:SetPoint("TOPLEFT", leftPos.name, "TOPLEFT", -3, 1)
    leftPos.nameBg:SetPoint("BOTTOMRIGHT", leftPos.name, "BOTTOMRIGHT", 3, -1)
    leftPos:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label or "", 1, 1, 1, 1, true)
        if not self.name:IsShown() and (self.name:GetText() or "") ~= "" then GameTooltip:AddLine(self.name:GetText(), 0.55, 0.85, 1) end
        if self.approx then GameTooltip:AddLine(L.APPROX, 1, 0.75, 0.3, true) end
        if self.toPage then GameTooltip:AddLine(L.LINK_CLICK, 0.5, 0.8, 1) end
        GameTooltip:Show()
    end)
    leftPos:SetScript("OnLeave", GameTooltip_Hide)
    leftPos:SetScript("OnClick", function(self)
        if not self.toPage then return end
        DungeonRouteWindow.selectFloor(unitState.viewed, self.toPage)
        if self.toPos then DungeonRouteWindow.focusMapPosition(unitState.viewed, self.toPage, self.toPos) end
        GameTooltip_Hide(); ns.RefreshMap()
    end)
    links[entryKey] = leftPos
    return leftPos
end

function DungeonRouteWindow.listScrollBar()
    return listScroll and (listScroll.ScrollBar or _G.BayzUI_DungeonGuideListScrollScrollBar)
end

function DungeonRouteWindow.assignListOffset(offset)
    local maximum = listScroll.maxOffset or 0
    offset = math.max(0, math.min(maximum, offset or 0))
    listScroll:SetVerticalScroll(offset)
    local statusBar = DungeonRouteWindow.listScrollBar()
    if statusBar and statusBar.SetValue then statusBar:SetValue(offset) end
    if listScrollKey then listOffsets[listScrollKey] = offset end
end

function DungeonRouteWindow.listWheel(_, delta)
    DungeonRouteWindow.assignListOffset((listOffsets[listScrollKey] or 0) - delta * 36)
end

function DungeonRouteWindow.listParts()
    return listContent, qrows, rowWidgets, tipText, questNote, LIST_CONTENT_W
end

function DungeonRouteWindow.beginList(d, tab)
    if ns.QuestPickupView then ns.QuestPickupView.Hide() end
    listScrollKey = d.key .. ":" .. tab
    listRestoreOffset = listOffsets[listScrollKey] or 0
end

function DungeonRouteWindow.finishList(height)
    local viewport = DungeonRouteWindow.getSafeFrameHeight(listScroll, 300)
    listContent:SetHeight(math.max(viewport, height))
    listScroll.maxOffset = math.max(0, height - viewport)
    if listScroll.UpdateScrollChildRect then listScroll:UpdateScrollChildRect() end
    local statusBar = DungeonRouteWindow.listScrollBar()
    if statusBar then
        if statusBar.SetMinMaxValues then statusBar:SetMinMaxValues(0, listScroll.maxOffset) end
        statusBar:SetShown(listScroll.maxOffset > 0)
    end
    DungeonRouteWindow.assignListOffset(listRestoreOffset or 0)
end

function DungeonRouteWindow.resolveTextHeight(labelRegion, text, width)
    labelRegion:SetWidth(width)
    labelRegion:SetHeight(0)
    labelRegion:SetText(text)
    local height = math.max(12, math.ceil(DungeonRouteWindow.getSafeStringHeight(labelRegion, 12)))
    labelRegion:SetHeight(height)
    return height
end

function DungeonRouteWindow.resolveRow(entryKey)
    local rowEntry = rowWidgets[entryKey]
    if rowEntry then return rowEntry end
    rowEntry = CreateFrame("Button", nil, listContent)
    rowEntry:SetSize(LIST_CONTENT_W, 17)
    rowEntry:EnableMouseWheel(true)
    rowEntry:SetScript("OnMouseWheel", DungeonRouteWindow.listWheel)
    rowEntry.hl = rowEntry:CreateTexture(nil, "HIGHLIGHT"); rowEntry.hl:SetAllPoints(); rowEntry.hl:SetColorTexture(1, 1, 1, 0.08)
    rowEntry.bg = rowEntry:CreateTexture(nil, "BACKGROUND"); rowEntry.bg:SetAllPoints(); rowEntry.bg:SetColorTexture(1, 0.82, 0, 0.12)
    rowEntry.dot = DungeonRouteWindow.applyCircularMask(rowEntry, "ARTWORK", 8)

    rowEntry.dot:ClearAllPoints(); rowEntry.dot:SetPoint("CENTER", rowEntry, "TOPLEFT", 10, -10)
    rowEntry.mark = rowEntry:CreateTexture(nil, "ARTWORK", nil, 1)
    rowEntry.mark:SetSize(14, 14); rowEntry.mark:SetPoint("CENTER", rowEntry, "TOPLEFT", 10, -10)
    rowEntry.mark:Hide()
    rowEntry.check = rowEntry:CreateTexture(nil, "OVERLAY", nil, 2)
    rowEntry.check:SetTexture(CHECK); rowEntry.check:SetSize(13, 13); rowEntry.check:SetPoint("CENTER", rowEntry, "TOPLEFT", 10, -10)
    rowEntry.num = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    rowEntry.num:SetPoint("LEFT", rowEntry, "TOPLEFT", 20, -10); rowEntry.num:SetSize(16, 14); rowEntry.num:SetJustifyH("RIGHT")
    if rowEntry.num.SetJustifyV then rowEntry.num:SetJustifyV("MIDDLE") end
    rowEntry.kicon = rowEntry:CreateTexture(nil, "ARTWORK")
    rowEntry.kicon:SetSize(13, 13); rowEntry.kicon:SetPoint("CENTER", rowEntry, "TOPLEFT", 28, -10)
    rowEntry.tag = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"); rowEntry.tag:SetTextColor(0.75, 0.82, 0.88)
    rowEntry.tag:SetPoint("RIGHT", rowEntry, "TOPRIGHT", -2, -10)
    rowEntry.tag:SetHeight(14)
    rowEntry.tag:SetJustifyH("RIGHT")
    if rowEntry.tag.SetJustifyV then rowEntry.tag:SetJustifyV("MIDDLE") end
    if rowEntry.tag.SetWordWrap then rowEntry.tag:SetWordWrap(false) end
    rowEntry.name = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    rowEntry.name:SetPoint("LEFT", rowEntry, "TOPLEFT", 40, -10)
    rowEntry.name:SetJustifyH("LEFT")
    if rowEntry.name.SetJustifyV then rowEntry.name:SetJustifyV("MIDDLE") end
    if rowEntry.name.SetWordWrap then rowEntry.name:SetWordWrap(true) end
    rowEntry:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    rowEntry:SetScript("OnEnter", function(self)
        if self.entrance then
            local c = CAT.entrance
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L.LEG_ENTRANCE, c[1], c[2], c[3])
            GameTooltip:AddLine(L.ENTRANCE_ROW_TIP, 1, 1, 1, true)
            GameTooltip:Show()
        elseif self.group then
            local greenVal = unitState.viewed.trashGroups[self.group]
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(translationHelper(greenVal.name), 1, 0.82, 0)
            GameTooltip:AddLine(L.TRASH_ROW_TIP, 1, 1, 1, true)
            GameTooltip:Show()
        else
            DungeonRouteWindow.stepTooltip(self, unitState.viewed, self.index)
        end
    end)
    rowEntry:SetScript("OnLeave", GameTooltip_Hide)
    rowEntry:SetScript("OnClick", function(self, button)
        if self.entrance then
            DungeonRouteWindow.showEntrance(unitState.viewed)
        elseif self.group then

            unitState.selected = nil
            unitState.cardTrash = (unitState.cardTrash == self.group) and nil or self.group
            ns.RefreshMap()
        else
            DungeonRouteWindow.stepClick(unitState.viewed, self.index, button, true)
        end
    end)
    rowWidgets[entryKey] = rowEntry
    return rowEntry
end

function DungeonRouteWindow.locateQuestSteps(d, qid)
    if not d or not qid then return nil, nil end
    local firstIdx, names = nil, {}
    for index, step in ipairs(d.steps or {}) do
        for _, entityID in ipairs(step.quests or {}) do
            if entityID == qid then
                if not firstIdx then firstIdx = index end
                names[#names + 1] = ns.ResolveRouteStepDisplayTitle(d, index)
                break
            end
        end
    end
    return firstIdx, (#names > 0 and table.concat(names, ", ") or nil)
end

function DungeonRouteWindow.launchQuestInMapFinder(priorityQueue, npcName)
    if not priorityQueue then return end
    local qName = (priorityQueue.name and (translationHelper(priorityQueue.name) or priorityQueue.name.ko or priorityQueue.name.en)) or ns.QuestTitle(priorityQueue)
    if not qName or qName == "" then return end

    local padOn = ns.GamePad and ns.GamePad.IsActive()

    if WorldMapFrame and not WorldMapFrame:IsShown() and not padOn and C_Map and C_Map.OpenWorldMap
        and not (InCombatLockdown and InCombatLockdown()) then
        pcall(C_Map.OpenWorldMap)
    end
    local mfApi = rawget(_G, "BayzUIMapFinderAPI")
    if type(mfApi) == "table" then
        local itemID = tonumber(priorityQueue.itemID or priorityQueue.item)
        if itemID and itemID > 0 and type(mfApi.ShowItemSource) == "function" then
            local ok, res = pcall(mfApi.ShowItemSource, itemID, qName)
            if ok and res ~= false then return end
        end
        local mapID = tonumber(priorityQueue.mapID)
        local px, py = tonumber(priorityQueue.x), tonumber(priorityQueue.y)
        if mapID and px and py and type(mfApi.PlanSmartRoute) == "function" then
            local ok, res = pcall(mfApi.PlanSmartRoute, mapID, px, py, qName)
            if ok and res ~= false then return end
        end
        if type(mfApi.PointAtSpawn) == "function" and type(mfApi.EntityIndex) == "function" then
            local okIdx, idx = pcall(mfApi.EntityIndex)
            if okIdx and type(idx) == "table" then
                local qEntry = priorityQueue.id and type(idx.quest) == "table" and idx.quest[tonumber(priorityQueue.id)] or nil
                if not qEntry and priorityQueue.giverNpcID and type(idx.npc) == "table" then
                    qEntry = idx.npc[tonumber(priorityQueue.giverNpcID)]
                end
                if qEntry then
                    local okPt, pointed = pcall(mfApi.PointAtSpawn, qEntry, 1)
                    if okPt and pointed == true then return end
                end
            end
        end
    end
    if _G.SlashCmdList and type(_G.SlashCmdList.BAYZUIMAPFINDER) == "function" then
        local npc = npcName and translationHelper(npcName)
        pcall(_G.SlashCmdList.BAYZUIMAPFINDER, npc and ("N " .. npc) or ("Q " .. qName))
    end
end

function DungeonRouteWindow.questSpotsFor(d, qid)
    local byDungeon = d and qid and ns.QuestSpots and ns.QuestSpots[d.key]
    return byDungeon and byDungeon[qid] or nil
end

function DungeonRouteWindow.questById(d, qid)
    if not (d and qid and d.quests) then return nil end
    for _, q in ipairs(d.quests) do
        if q.id == qid then return q end
    end
end

function DungeonRouteWindow.summarizeQuestSpots(spots)
    if not spots or #spots == 0 then return nil end
    local counts, order = {}, {}
    for _, sp in ipairs(spots) do
        local label = translationHelper(sp.name)
        if label and label ~= "" then
            if not counts[label] then
                counts[label] = 0
                order[#order + 1] = label
            end
            counts[label] = counts[label] + 1
        end
    end
    local parts = {}
    for i = 1, math.min(#order, 4) do
        local label = order[i]
        parts[#parts + 1] = counts[label] > 1 and ("%s (%d)"):format(label, counts[label]) or label
    end
    if #order > 4 then parts[#parts + 1] = "..." end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

function DungeonRouteWindow.questSpotTooltip(owner, d, qid, spot)
    if not (owner and d and spot) then return end
    local q = DungeonRouteWindow.questById(d, qid)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local color = ns.QuestColors and ns.QuestColors.Of(d, qid) or { 1, 0.82, 0 }
    GameTooltip:SetText(q and ns.QuestTitle(q) or translationHelper(spot.name), color[1], color[2], color[3])
    local target = translationHelper(spot.name)
    if target and target ~= "" and (not q or target ~= ns.QuestTitle(q)) then
        GameTooltip:AddLine(target, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

function DungeonRouteWindow.liveQuestObjectives(questID)
    local objectives = ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.GetQuestObjectives, questID)
    if ns.IsReadableValue(objectives) and type(objectives) == "table" then return objectives end
    return {}
end

local function questReady(questID)
    return ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.IsComplete, questID))
end

local function itemCount(itemID, includeBank)
    return ns.CoerceSafeNumber(ns.UnwrapSafeValue((C_Item and C_Item.GetItemCount) or GetItemCount, itemID, includeBank))
end

local function itemInBank(itemID, carried)
    if carried ~= 0 then return false end
    local total = itemCount(itemID, true)
    return total ~= nil and total > 0
end

local function questObjectiveDone(objective)
    if ns.IsTruthySafeValue(objective.finished) then return true end
    local have = ns.CoerceSafeNumber(objective.numFulfilled)
    local want = ns.CoerceSafeNumber(objective.numRequired)
    return have ~= nil and want ~= nil and want > 0 and have >= want
end

local BARROW_SHARDS = { 277172, 277175, 277174, 277178, 277179 }
local WARDENS_BROOCH, CORRUPTED_GEMSTONE, INTRICATE_FILIGREE = 277136, 277154, 277153
local HONORED_REACTION = 6

function DungeonRouteWindow.barrowBroochProgress()
    local first = DungeonRouteWindow.resolveQuestStatus(96265)
    local followup = DungeonRouteWindow.resolveQuestStatus(96266)
    local out = {
        first = first,
        followup = followup,
        brooch = itemCount(WARDENS_BROOCH, false),
        gemstone = itemCount(CORRUPTED_GEMSTONE, false),
        filigree = itemCount(INTRICATE_FILIGREE, false),
        materials = {},
    }
    out.inBank = itemInBank(WARDENS_BROOCH, out.brooch)
    out.gemstoneInBank = first ~= "done" and itemInBank(CORRUPTED_GEMSTONE, out.gemstone)
    out.filigreeInBank = followup == "active" and itemInBank(INTRICATE_FILIGREE, out.filigree)
    if first ~= "missing" or followup ~= "missing" or (out.gemstone and out.gemstone > 0)
        or out.gemstoneInBank or (out.brooch and out.brooch > 0) or out.inBank then
        out.shards = #BARROW_SHARDS
        out.combined = true
    else
        local collected = 0
        for _, id in ipairs(BARROW_SHARDS) do
            local count = itemCount(id, false)
            if not count then collected = nil; break end
            if count > 0 then collected = collected + 1 end
        end
        out.shards = collected
    end
    local faction = ns.UnwrapSafeValue(C_Reputation and C_Reputation.GetFactionDataByID, 2819)
    if ns.IsReadableValue(faction) and type(faction) == "table" then
        out.reaction = ns.CoerceSafeNumber(faction.reaction)
        local current = ns.CoerceSafeNumber(faction.currentStanding)
        local lo = ns.CoerceSafeNumber(faction.currentReactionThreshold)
        local hi = ns.CoerceSafeNumber(faction.nextReactionThreshold)
        if current and lo and hi and hi > lo then out.reputation = ("%d/%d"):format(current - lo, hi - lo) end
    end
    if followup == "active" then
        out.turnIn = questReady(96266)
        for _, objective in ipairs(DungeonRouteWindow.liveQuestObjectives(96266)) do
            if ns.IsReadableValue(objective) and type(objective) == "table" then
                local what = ns.CoerceSafeString(objective.text)
                if what and not questObjectiveDone(objective) then
                    out.materials[#out.materials + 1] = what
                end
            end
        end
    end
    return out
end

function DungeonRouteWindow.barrowBroochText(q, state)
    local unknown = L.Q_GOAL_UNKNOWN or "Progress unavailable"
    if q.id == 96265 then
        if state.first == "done" then return L.BROOCH_GEM_TURNED_IN end
        if state.gemstoneInBank and not questReady(q.id) then return L.BROOCH_GEM_BANK end
        if state.first == "active" then return L.BROOCH_GEM_RETURN end
        if state.gemstone and state.gemstone > 0 then return L.BROOCH_GEM_USE end
        return state.shards and L.BROOCH_SHARDS:format(state.shards, #BARROW_SHARDS) or unknown
    end
    if state.brooch and state.brooch > 0 then return L.BROOCH_CARRIED end
    if state.inBank then return L.BROOCH_BANK end
    local phase = state.followup == "done" and L.BROOCH_CHECK_BAGS
        or state.turnIn and L.BROOCH_TURN_IN
        or state.followup == "active" and L.BROOCH_COLLECT
        or state.first == "done" and L.BROOCH_ACCEPT
        or L.BROOCH_START_FIRST
    local rank = state.reaction and ns.CoerceSafeString(_G["FACTION_STANDING_LABEL" .. state.reaction]) or unknown
    if state.reputation then rank = rank .. " " .. state.reputation end
    local filigree = state.filigree and (state.filigree > 0 and L.Q_DONE
        or state.filigreeInBank and L.BROOCH_FILIGREE_BANK
        or state.reaction and (state.reaction < HONORED_REACTION and L.BROOCH_FILIGREE_HONORED
            or L.BROOCH_FILIGREE_NEEDED)) or unknown
    local lines = { phase, L.BROOCH_WATCHERS:format(rank), L.BROOCH_FILIGREE:format(filigree) }
    if not state.turnIn and #state.materials > 0 then lines[#lines + 1] = table.concat(state.materials, "\n") end
    return table.concat(lines, "\n")
end

function DungeonRouteWindow.questSpotState(q, spot, status, objectives, brooch)
    if spot.item then
        if brooch and brooch.combined then return "done" end
        local count = itemCount(spot.item, false)
        if count then return count > 0 and "done" or "pending" end
    end
    if not spot.match then return "unknown" end
    if status == "done" or (status == "active" and questReady(q.id)) then return "done" end
    local function objectiveState(objective)
        local have = ns.CoerceSafeNumber(objective.numFulfilled)
        local want = ns.CoerceSafeNumber(objective.numRequired)
        if questObjectiveDone(objective) then return "done" end
        if ns.IsReadableValue(objective.finished) or (have and want and want > 0) then return "pending" end
        return "unknown"
    end
    for _, objective in ipairs(objectives) do
        if ns.IsReadableValue(objective) and type(objective) == "table" then
            local label = ns.CoerceSafeString(objective.text)
            if label then
                label = label:lower()
                for _, match in ipairs(spot.match) do
                    if label:find(match:lower(), 1, true) then
                        return objectiveState(objective)
                    end
                end
            end
        end
    end
    if spot.objective and #objectives == spot.objectiveCount then
        local objective = objectives[spot.objective]
        if ns.IsReadableValue(objective) and type(objective) == "table" then return objectiveState(objective) end
    end
    return "unknown"
end

function DungeonRouteWindow.questGoalRows(d, q, status, brooch)
    local spots = DungeonRouteWindow.questSpotsFor(d, q.id)
    local objectives = status == "active" and DungeonRouteWindow.liveQuestObjectives(q.id) or {}
    local rows = {}
    for _, spot in ipairs(spots or {}) do
        if DungeonRouteWindow.showQuestSpot(spot, q.id, status, brooch) then
            rows[#rows + 1] = { spot = spot, state = spot.phase and "pending"
                or DungeonRouteWindow.questSpotState(q, spot, status, objectives, brooch) }
        end
    end
    return rows
end

function DungeonRouteWindow.showQuestSpot(spot, questID, status, brooch)
    if not spot.phase then return true end
    if spot.phase == "unlock" then
        local carried = brooch and brooch.brooch or itemCount(WARDENS_BROOCH, false)
        return carried ~= nil and carried > 0
    end
    status = status or DungeonRouteWindow.resolveQuestStatus(questID)
    return (spot.phase == "accept" and status == "missing"
            and (not spot.requires or DungeonRouteWindow.resolveQuestStatus(spot.requires) == "done"))
        or (spot.phase == "turnin" and status == "active" and questReady(questID))
end

function DungeonRouteWindow.nextQuestSpot(rows)
    local pending, unknown
    for _, row in ipairs(rows) do
        if row.spot.phase == "turnin" then return row.spot end
        if row.state == "pending" and not pending then pending = row.spot end
        if row.state == "unknown" and not unknown then unknown = row.spot end
    end
    return pending or unknown
end

function DungeonRouteWindow.focusedQuestSpot(d, questID)
    local focus = unitState.questFocus
    if focus and focus.d == d and focus.id == questID then return focus.spot end
end

function DungeonRouteWindow.focusQuestGoal(d, q, spot, follow)
    unitState.selectedQuest, unitState.cardTrash = q.id, nil
    unitState.questFocus = (spot or follow) and { d = d, id = q.id, spot = spot, follow = follow } or nil
    unitState.selected = nil
    if spot then DungeonRouteWindow.focusMapPosition(d, spot.page, spot.pos) end
end

function DungeonRouteWindow.questGuideStage(d, q)
    local status = DungeonRouteWindow.resolveQuestStatus(q.id)
    if status == "missing" and d.key == "hyjal-summit" then
        for i = #d.quests, 1, -1 do
            local previous = d.quests[i]
            if previous.nextQuest == q.id then
                local previousStatus = DungeonRouteWindow.resolveQuestStatus(previous.id)
                if previousStatus == "done" then break end
                q, status = previous, previousStatus
                if status == "active" then break end
            end
        end
    end
    if status == "done" and q.nextQuest then
        local nextID = q.nextQuest
        for _, followup in ipairs(d.quests or {}) do
            if followup.id == nextID then
                local nextStatus = DungeonRouteWindow.resolveQuestStatus(nextID)
                if nextStatus ~= "done" then
                    q, status = followup, nextStatus
                    break
                end
                nextID = followup.nextQuest
            end
        end
    end
    return q, status
end

function DungeonRouteWindow.updateTrackedQuest(d, focus)
    local q = DungeonRouteWindow.questById(d, focus.id)
    if not q then return end
    local stage, status = DungeonRouteWindow.questGuideStage(d, q)
    local rows = DungeonRouteWindow.questGoalRows(d, stage, status)
    local spot = DungeonRouteWindow.nextQuestSpot(rows)
    if stage.id ~= focus.id or spot ~= focus.spot then
        DungeonRouteWindow.focusQuestGoal(d, stage, spot, status ~= "done")
    end
end

function DungeonRouteWindow.clickQuestSpot(pin, button)
    if button == "RightButton" then
        unitState.selectedQuest, unitState.questFocus = nil, nil
    elseif button == "LeftButton" then
        local q = DungeonRouteWindow.questById(pin.d, pin.qid)
        if not (q and pin.spot) then return end
        DungeonRouteWindow.focusQuestGoal(pin.d, q, pin.spot)
    else
        return
    end
    ns.RefreshMap()
end

function DungeonRouteWindow.activateQuestGoal(d, q)
    if not d then return end
    local status
    q, status = DungeonRouteWindow.questGuideStage(d, q)
    local barrow = d.key == "barrow-deeps" and (q.id == 96265 or q.id == 96266)
    local brooch = barrow and DungeonRouteWindow.barrowBroochProgress() or nil
    if brooch and q.id == 96266 and status == "missing" and brooch.first ~= "done"
        and not ((brooch.brooch and brooch.brooch > 0) or brooch.inBank) then
        local first = DungeonRouteWindow.questById(d, 96265)
        if first then q, status = first, brooch.first end
    end
    local rows = DungeonRouteWindow.questGoalRows(d, q, status, brooch)
    local stepIdx = DungeonRouteWindow.locateQuestSteps(d, q.id)
    local spot = DungeonRouteWindow.nextQuestSpot(rows)
    if spot and stepIdx and not (barrow or spot.match or spot.phase) then
        spot, rows = nil, {}
    end
    if spot then
        DungeonRouteWindow.focusQuestGoal(d, q, spot, d.key == "hyjal-summit")
    elseif brooch then
        DungeonRouteWindow.focusQuestGoal(d, q)
        if q.id == 96265 and brooch.first == "active"
            and (not brooch.gemstoneInBank or questReady(q.id)) then
            DungeonRouteWindow.launchQuestInMapFinder(q, q.finish and q.finish.name)
        elseif q.id == 96266 and not brooch.inBank then
            if brooch.turnIn or (brooch.first == "done" and brooch.followup == "missing") then
                DungeonRouteWindow.launchQuestInMapFinder(q, q.start and q.start.name)
            elseif brooch.followup == "active" and brooch.filigree == 0 and not brooch.filigreeInBank
                and brooch.reaction and brooch.reaction >= HONORED_REACTION then
                DungeonRouteWindow.launchQuestInMapFinder(q, { ko = "넬란나 킨아이", en = "Nelanna Keeneye" })
            end
        end
    elseif status == "active" and questReady(q.id) and q.finish then
        DungeonRouteWindow.focusQuestGoal(d, q)
        DungeonRouteWindow.launchQuestInMapFinder(q, q.finish.name)
    elseif #rows > 0 then
        DungeonRouteWindow.focusQuestGoal(d, q)
        if q.finish then DungeonRouteWindow.launchQuestInMapFinder(q) end
    else
        DungeonRouteWindow.focusQuestGoal(d, q)
        unitState.selected = stepIdx
        if stepIdx then
            local pageKey, pos = DungeonRouteWindow.stepGeo(d, stepIdx)
            DungeonRouteWindow.focusMapPosition(d, pageKey, pos)
        else
            DungeonRouteWindow.launchQuestInMapFinder(q)
        end
    end
    ns.RefreshMap()
end

function DungeonRouteWindow.resolveQuestRow(entryKey)
    local rowEntry = qrows[entryKey]
    if rowEntry then return rowEntry end
    rowEntry = CreateFrame("Button", nil, listContent)
    rowEntry:SetSize(LIST_CONTENT_W, 30)
    rowEntry:EnableMouse(true)
    rowEntry:EnableMouseWheel(true)
    rowEntry:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    rowEntry:SetScript("OnMouseWheel", DungeonRouteWindow.listWheel)
    rowEntry.sel = rowEntry:CreateTexture(nil, "BACKGROUND")
    rowEntry.sel:SetAllPoints()
    rowEntry.sel:SetColorTexture(1, 0.82, 0.25, 0.14)
    rowEntry.sel:Hide()
    rowEntry.hl = rowEntry:CreateTexture(nil, "HIGHLIGHT")
    rowEntry.hl:SetAllPoints()
    rowEntry.hl:SetColorTexture(1, 1, 1, 0.08)
    rowEntry.name = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    rowEntry.name:SetPoint("TOPLEFT", 2, 0)
    rowEntry.name:SetJustifyH("LEFT")
    if rowEntry.name.SetWordWrap then rowEntry.name:SetWordWrap(true) end
    rowEntry.status = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    rowEntry.status:SetPoint("TOPRIGHT", -2, 0)
    rowEntry.status:SetJustifyH("RIGHT")
    if rowEntry.status.SetWordWrap then rowEntry.status:SetWordWrap(false) end
    rowEntry.giver = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"); rowEntry.giver:SetTextColor(0.78, 0.85, 0.91)
    rowEntry.giver:SetPoint("TOPLEFT", rowEntry.name, "BOTTOMLEFT", 6, -2)
    rowEntry.giver:SetJustifyH("LEFT")
    if rowEntry.giver.SetWordWrap then rowEntry.giver:SetWordWrap(true) end
    if not questModFrame and CreateFrame then
        questModFrame = CreateFrame("Frame")
        if questModFrame.RegisterEvent then
            pcall(questModFrame.RegisterEvent, questModFrame, "MODIFIER_STATE_CHANGED")
            questModFrame:SetScript("OnEvent", function(_, _, key)
                if (key == "LSHIFT" or key == "RSHIFT") and hoveredQuestRow and hoveredQuestRow.q and type(hoveredQuestRow.goal) ~= "table"
                    and (not hoveredQuestRow.IsShown or hoveredQuestRow:IsShown())
                    and GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(hoveredQuestRow)) then
                    DungeonRouteWindow.showQuestRowTooltip(hoveredQuestRow)
                end
            end)
        end
    end
    rowEntry:SetScript("OnEnter", function(self)
        if not self.q then return end
        hoveredQuestRow = self
        if type(self.goal) == "table" then
            DungeonRouteWindow.questSpotTooltip(self, unitState.viewed, self.q.id, self.goal)
        else
            DungeonRouteWindow.showQuestRowTooltip(self)
        end
    end)
    rowEntry:SetScript("OnLeave", function(self)
        if hoveredQuestRow == self then hoveredQuestRow = nil end
        GameTooltip_Hide()
    end)
    rowEntry:SetScript("OnClick", function(self, button)
        if not self.q then return end
        if button == "RightButton" then
            DungeonRouteWindow.launchQuestInMapFinder(self.q)
            return
        end
        local d = unitState.viewed
        if type(self.goal) == "table" then
            DungeonRouteWindow.focusQuestGoal(d, self.q, self.goal)
            ns.RefreshMap()
        else
            DungeonRouteWindow.activateQuestGoal(d, self.q)
        end
    end)
    qrows[entryKey] = rowEntry
    return rowEntry
end

function DungeonRouteWindow.showQuestRowTooltip(self)
    if not (self and self.q) then return end
    local expanded = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
    local shiftHint = L.Q_SHIFT_EXPAND or "Hold Shift to expand"
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.QuestTitle(self.q), 1, 0.82, 0)
    if self.q.level then GameTooltip:AddLine(("Lv %d"):format(self.q.level), 0.7, 0.7, 0.7) end
    if self.q.minLevel then
        local low = (ns.CoerceSafeNumber(ns.UnwrapSafeValue(UnitLevel, "player")) or 0) < self.q.minLevel
        GameTooltip:AddLine(L.Q_MINLEVEL_TIP:format(self.q.minLevel), low and 1 or 0.7, low and 0.4 or 0.7, low and 0.4 or 0.7)
    end

    for _, row in ipairs({ { self.q.start, L.Q_START }, { self.q.finish, L.Q_FINISH } }) do
        local place, fmt = row[1], row[2]
        local who = place and translationHelper(place.name)
        if who and who ~= "" and fmt then
            local zone = place.zone and translationHelper(place.zone) or ""
            GameTooltip:AddLine(fmt:format(zone ~= "" and (who .. " (" .. zone .. ")") or who), 0.85, 0.85, 0.85, true)
        end
    end
    GameTooltip:AddLine(translationHelper(self.q.giver), 1, 1, 1, true)
    if DungeonRouteWindow.resolveQuestPrereqs then
        local preList, preDone, preTotal = DungeonRouteWindow.resolveQuestPrereqs(self.q)
        if preTotal > 0 then
            GameTooltip:AddLine(" ")
            local allDone = preDone == preTotal
            local header = (L.Q_PREREQS or "Prerequisites (%d/%d)"):format(preDone, preTotal)
            if allDone then
                GameTooltip:AddLine(header, 0.33, 1, 0.33)
            else
                GameTooltip:AddLine(header, 1, 0.82, 0)
            end
            local firstTodo
            for idx, entry in ipairs(preList) do
                if entry.status ~= "done" then firstTodo = idx; break end
            end
            local fromIdx, toIdx = 1, preTotal
            if not expanded and preTotal > 8 then
                if not firstTodo then
                    fromIdx = preTotal - 1
                else
                    fromIdx = math.max(1, firstTodo - 2)
                    toIdx = math.min(preTotal, fromIdx + 7)
                end
            end
            if fromIdx > 1 then
                local topLine = "  " .. (L.Q_PREREQ_MORE_DONE or "... %d earlier done"):format(fromIdx - 1)
                if toIdx >= preTotal then topLine = topLine .. " (" .. shiftHint .. ")" end
                GameTooltip:AddLine(topLine, 0.45, 0.85, 0.45)
            end
            local READY_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t "
            local WAIT_ICON  = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:12:12|t "
            local TODO_ICON  = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:12:12|t "
            for idx = fromIdx, toIdx do
                local entry = preList[idx]
                local title = (ns.QuestTitle and ns.QuestTitle(entry.p)) or translationHelper(entry.p.name)
                if entry.status == "done" then
                    GameTooltip:AddLine(("%s|cff55ff55%d. %s (%s)|r"):format(READY_ICON, idx, title, L.Q_DONE or "Done"))
                elseif entry.status == "active" then
                    GameTooltip:AddLine(("%s|cffffd100%d. %s (%s)|r"):format(WAIT_ICON, idx, title, L.Q_ACTIVE or "In log"))
                else
                    GameTooltip:AddLine(("%s|cffcccccc%d. %s|r |cff999999(%s)|r"):format(TODO_ICON, idx, title, L.Q_PREREQ_TODO or "Incomplete"))
                end
            end
            if toIdx < preTotal then
                local moreLine = "  " .. (L.Q_PREREQ_MORE or "... and %d more"):format(preTotal - toIdx) .. " (" .. shiftHint .. ")"
                GameTooltip:AddLine(moreLine, 0.65, 0.80, 0.95)
            end
        end
    end
    local stepIdx, stepNames = DungeonRouteWindow.locateQuestSteps(unitState.viewed, self.q.id)
    local spots = DungeonRouteWindow.questSpotsFor and DungeonRouteWindow.questSpotsFor(unitState.viewed, self.q.id) or nil
    local spotNames = (not stepNames) and DungeonRouteWindow.summarizeQuestSpots and DungeonRouteWindow.summarizeQuestSpots(spots) or nil
    if stepNames or spotNames then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.Q_TARGET_STEPS:format(stepNames or spotNames), 0.95, 0.78, 0.35, true)
    end
    if self.q.rewards and #self.q.rewards > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.Q_REWARDS, 1, 0.82, 0)
        local rewTotal = #self.q.rewards
        local rewLimit = (not expanded and rewTotal > 8) and 8 or rewTotal
        for idx = 1, rewLimit do
            local reward = self.q.rewards[idx]
            local displayName, _, quality, iconTex = ns.ItemInfo(reward.id)
            displayName = displayName or translationHelper(reward.name)
            local textureRegion = iconTex and ("|T" .. iconTex .. ":14:14|t ") or ""
            GameTooltip:AddLine(textureRegion .. ns.QualityHex(quality) .. displayName .. "|r")
        end
        if rewLimit < rewTotal then
            local moreRew = "  " .. (L.Q_PREREQ_MORE or "... and %d more"):format(rewTotal - rewLimit) .. " (" .. shiftHint .. ")"
            GameTooltip:AddLine(moreRew, 0.65, 0.80, 0.95)
        end
    end
    local containsStep = (stepIdx ~= nil) or (spots ~= nil and #spots > 0)
    local containsEMF = _G.SlashCmdList and type(_G.SlashCmdList.BAYZUIMAPFINDER) == "function"
    if containsStep or containsEMF then
        GameTooltip:AddLine(" ")
        if containsStep then
            GameTooltip:AddLine(L.Q_CLICK_STEP, 0.5, 0.8, 1, true)
        end
        if containsEMF then
            GameTooltip:AddLine(L.Q_CLICK_MAP, 0.294, 0.784, 0.910, true)
        end
    end
    GameTooltip:Show()
end

function DungeonRouteWindow.resolveQuestStatus(entityID)
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, entityID))
        or ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsQuestFlaggedCompleted, entityID)) then return "done" end
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.IsOnQuest, entityID)) then return "active" end
    return "missing"
end
ns.QuestStatus = DungeonRouteWindow.resolveQuestStatus

function DungeonRouteWindow.resolvePrereqStatus(prereq)
    if not prereq then return "missing" end
    if prereq.ids then
        local anyActive = false
        for _, qid in ipairs(prereq.ids) do
            local st = DungeonRouteWindow.resolveQuestStatus(qid)
            if st == "done" then return "done" end
            if st == "active" then anyActive = true end
        end
        return anyActive and "active" or "missing"
    end
    return DungeonRouteWindow.resolveQuestStatus(prereq.id)
end

function DungeonRouteWindow.resolveQuestPrereqs(q)
    local out, doneCnt = {}, 0
    if not q or not q.prereqs or #q.prereqs == 0 then return out, 0, 0 end
    local pFac = ns.CoerceSafeString and ns.CoerceSafeString(ns.UnwrapSafeValue(UnitFactionGroup, "player")) or nil
    for _, p in ipairs(q.prereqs) do
        if not p.faction or not pFac or p.faction == pFac then
            local st = DungeonRouteWindow.resolvePrereqStatus(p)
            if st == "done" then doneCnt = doneCnt + 1 end
            out[#out + 1] = { p = p, status = st }
        end
    end
    return out, doneCnt, #out
end

function DungeonRouteWindow.assignTab(tab) ns.db.listTab = tab; ns.RefreshMap() end

function DungeonRouteWindow.persistPosition()
    local p, _, relativePoint, coordX, coordY = containerFrame:GetPoint(1)
    ns.db.frames.map = { p, relativePoint, coordX, coordY }
    if cardLayout and cardLayout:IsShown() then anchorCard() end
end

function DungeonRouteWindow.layoutHeaderButtons(w, CW)
    local hb = DungeonRouteWindow.headerButtons
    if not hb or #hb == 0 then return w - PAD end
    local close = hb[1]
    local btns = {}
    for i = #hb, 2, -1 do
        local btn = hb[i]
        if btn then
            DungeonRouteWindow.fitButtonWidthToLabel(btn)
            btns[#btns + 1] = btn
        end
    end
    if tabRoute then DungeonRouteWindow.fitButtonWidthToLabel(tabRoute) end
    if tabQuest then DungeonRouteWindow.fitButtonWidthToLabel(tabQuest) end
    if tabNotes then DungeonRouteWindow.fitButtonWidthToLabel(tabNotes) end
    local closeW = (close and close:GetWidth()) or 22
    local listLeft = PAD + CW + PAD
    if ns.db.showList and #btns > 0 then
        local need, sum = {}, 0
        for i, btn in ipairs(btns) do
            need[i] = DungeonRouteWindow.fullTextWidth(btn:GetFontString(), 24)
            sum = sum + need[i]
        end
        local budget = (w - PAD) - listLeft - closeW - (#btns * 2)
        local pad = 12
        while pad > 6 and sum + #btns * pad > budget do pad = pad - 1 end
        if sum + #btns * pad <= budget then
            local extra = math.floor((budget - (sum + #btns * pad)) / #btns)
            for i, btn in ipairs(btns) do
                btn:ClearAllPoints()
                if i == 1 then
                    btn:SetPoint("TOPLEFT", containerFrame, "TOPLEFT", listLeft, -4)
                else
                    btn:SetPoint("LEFT", btns[i - 1], "RIGHT", 2, 0)
                end
                local bw = math.floor(need[i] + pad + math.max(0, extra))
                btn:SetWidth(bw)
                if ns.UIKit and ns.UIKit.FitFontString and btn.GetFontString then
                    ns.UIKit:FitFontString(btn:GetFontString(), bw - 6, 1)
                end
            end
            return listLeft
        end
    end
    local prev = close
    local used = closeW
    for i = 2, #hb do
        local btn = hb[i]
        if btn then
            btn:ClearAllPoints()
            local gap = (i == #hb) and 4 or 2
            if prev then
                btn:SetPoint("RIGHT", prev, "LEFT", -gap, 0)
            else
                btn:SetPoint("TOPRIGHT", containerFrame, "TOPRIGHT", -PAD, -4)
            end
            used = used + gap + (btn:GetWidth() or 0)
            prev = btn
        end
    end
    return w - PAD - used
end

local SCALE_MIN, SCALE_MAX = 0.6, 2.0
local resizeGrip, resizing
function DungeonRouteWindow.clampScale(s)
    s = tonumber(s) or 1
    if s ~= s then s = 1 end
    return math.max(SCALE_MIN, math.min(SCALE_MAX, s))
end

function DungeonRouteWindow.resizeScaleAt(left, top, w, h, cx, cy, screenW, screenH)
    if not (w and h and w > 0 and h > 0) then return DungeonRouteWindow.clampScale(1) end
    local dx, dy = cx - left, top - cy
    local s = (dx * w + dy * h) / (w * w + h * h)
    if screenW and screenH then s = math.min(s, (screenW - left) / w, top / h) end
    return DungeonRouteWindow.clampScale(s)
end

local function gripTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
    GameTooltip:SetText(L.TIP_RESIZE:format(math.floor((containerFrame:GetScale() or 1) * 100 + 0.5)), 1, 1, 1, 1, true)
    GameTooltip:Show()
end

function DungeonRouteWindow.resizeTick()
    if not resizing or not containerFrame then return end
    local ui = UIParent:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    if not (cx and cy and ui and ui > 0) then return end
    local s = DungeonRouteWindow.resizeScaleAt(resizing.left, resizing.top, containerFrame:GetWidth(), containerFrame:GetHeight(),
        cx / ui, cy / ui, UIParent:GetWidth(), UIParent:GetHeight())
    if math.abs(s - (containerFrame:GetScale() or 1)) < 0.005 then return end
    containerFrame:SetScale(s)
    containerFrame:ClearAllPoints()
    containerFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", resizing.left / s, resizing.top / s)
    ns.db.scale = s
    if cardLayout and cardLayout:IsShown() and anchorCard then anchorCard() end
    if GameTooltip:IsOwned(resizeGrip) then gripTooltip(resizeGrip) end
end

function DungeonRouteWindow.beginResize()
    if not containerFrame or ns.db.locked then return end
    local s = containerFrame:GetScale() or 1
    local left, top = containerFrame:GetLeft(), containerFrame:GetTop()
    if not (left and top) then return end
    DungeonRouteWindow.closeAllPopups()
    resizing = { left = left * s, top = top * s }
    resizeGrip:SetScript("OnUpdate", DungeonRouteWindow.resizeTick)
end

function DungeonRouteWindow.endResize()
    if not resizing then return end
    resizing = nil
    resizeGrip:SetScript("OnUpdate", nil)
    DungeonRouteWindow.persistPosition()

    containerFrame.layoutSig = nil
    DungeonRouteWindow.layoutWindowRegions()
    if ns.OnLanguageChanged then ns.OnLanguageChanged() else ns.RefreshMap() end
end

function DungeonRouteWindow.buildResizeGrip()
    containerFrame.__bzHasResizeGrip = true
    resizeGrip = CreateFrame("Button", nil, containerFrame)
    resizeGrip:SetSize(16, 16)
    resizeGrip:SetPoint("BOTTOMRIGHT", -2, 2)
    resizeGrip:SetFrameLevel(containerFrame:GetFrameLevel() + 30)
    resizeGrip:RegisterForClicks("RightButtonUp")
    if ns.GamePad and ns.GamePad.StyleResizeGrip then ns.GamePad.StyleResizeGrip(resizeGrip, containerFrame, -2, 2) end
    resizeGrip:SetScript("OnClick", function(_, button)
        if button == "RightButton" and not ns.db.locked then
            if ns.GamePad and ns.GamePad.ScaleFromTopLeft then
                ns.GamePad.ScaleFromTopLeft(containerFrame, 1)
            else
                containerFrame:SetScale(1)
            end
            ns.db.scale = 1
            DungeonRouteWindow.persistPosition()
            containerFrame.layoutSig = nil
            DungeonRouteWindow.layoutWindowRegions()
            if ns.OnLanguageChanged then ns.OnLanguageChanged() else ns.RefreshMap() end
        end
    end)
    resizeGrip:SetScript("OnMouseDown", function(_, button) if button == "LeftButton" then DungeonRouteWindow.beginResize() end end)
    resizeGrip:SetScript("OnMouseUp", function() DungeonRouteWindow.endResize() end)
    resizeGrip:SetScript("OnHide", function() DungeonRouteWindow.endResize() end)
    resizeGrip:HookScript("OnEnter", gripTooltip)
    resizeGrip:HookScript("OnLeave", GameTooltip_Hide)
    resizeGrip:SetShown(not ns.db.locked)
end

function ns.ResetMapWindowScale()
    ns.db.scale = 1
    if containerFrame then containerFrame:SetScale(1) end
end

function DungeonRouteWindow.layoutWindowRegions()
    local StyleService = ns.db.mapSize
    local d = unitState.viewed
    local isOfficial = ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d) or false
    local is3D = (not isOfficial) and ns.Map3D and ns.Map3D.Active(d) or false
    local entryValue = DungeonRouteWindow.viewOf(d and DungeonRouteWindow.resolveCurrentPage(d))
    local CW = (is3D or isOfficial) and StyleService or math.floor(StyleService * entryValue[3] / entryValue[4] + 0.5)
    local w = math.max(360, PAD + CW + PAD + (ns.db.showList and LISTW or 0))

    local supportsAreas = (not isOfficial) and (not is3D or (ns.Map3D.HasRegions and ns.Map3D.HasRegions(d)))
    local floors = supportsAreas and d and #(DungeonRouteWindow.resolveDungeonFloorGeometry(d).pages or {}) >= 2
    local floorRow, floorRoom, floorBox = false, 0, 0
    local headerLeft = DungeonRouteWindow.layoutHeaderButtons(w, CW)
    if dropdown and DungeonRouteWindow.headerButtons then
        local rawRoom = headerLeft - 4 - PAD
        local room = math.max(BOX_MIN_W, rawRoom)
        local ddW = math.max(BOX_MIN_W, math.min(DD_W, room))
        if floors then
            if rawRoom < 130 then
                floorRow = true
                floorBox = 0
                floorRoom = math.max(120, w - PAD * 2)
            else
                ddW = math.max(BOX_MIN_W, math.min(DD_W, math.floor((room - 4) / 2)))
                floorBox = ddW
                floorRoom = math.max(0, room - ddW - 4)
            end
            if titleStr then titleStr:SetText(DungeonRouteWindow.titleText(d)) end
        end
        dropdown:SetWidth(ddW)
    end
    if floorBtn then
        floorBtn:ClearAllPoints()
        if floorRow then floorBtn:SetPoint("TOPLEFT", containerFrame, "TOPLEFT", PAD, -(HEADER - 2))
        else floorBtn:SetPoint("LEFT", dropdown, "RIGHT", 4, 0) end
        floorBtn.room, floorBtn.box = floorRoom, floorBox
    end
    local top = HEADER + (floorRow and FLOOR_ROW or 0)
    local legendH = DungeonRouteWindow.layoutLegend(CW)
    containerFrame:SetSize(w, top + StyleService + 3 + legendH + FOOT_H + 6)
    canvasFrame:ClearAllPoints()
    canvasFrame:SetPoint("TOPLEFT", PAD, -top)
    canvasFrame:SetSize(CW, StyleService)
    if picker and picker:IsShown() then DungeonRouteWindow.layoutPicker() end
    legend:ClearAllPoints()
    legend:SetPoint("TOPLEFT", canvasFrame, "BOTTOMLEFT", 0, -3)
    itemList:SetShown(ns.db.showList)
    itemList:SetHeight(StyleService + 3 + legendH)
    listScroll:SetHeight(StyleService + 3 + legendH - 26)
end

local legendItems = {}
local LEGEND_KEYS = { "entrance", "boss", "rare", "npc", "quest", "link", "path" }

function DungeonRouteWindow.hiddenMarks()
    local hidden = ns.db and ns.db.hiddenMarks
    if type(hidden) ~= "table" then
        hidden = {}
        if ns.db then ns.db.hiddenMarks = hidden end
    end
    return hidden
end

function DungeonRouteWindow.markKindShown(key)
    if key == "path" then return not (ns.db and ns.db.showPath == false) end
    if key == "playerloc" then return not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false)) end
    return not DungeonRouteWindow.hiddenMarks()[key]
end

function DungeonRouteWindow.syncLegend(d)
    d = d or (unitState and unitState.viewed)
    for _, it in ipairs(legendItems) do
        local on = DungeonRouteWindow.markKindShown(it.key)
        it.check:SetShown(on)
        if it.key == "path" then
            local has = (not d) or (ns.RoutePaths and ns.RoutePaths[d.key]) and true or false
            it.dot:SetAlpha(has and (on and 1 or 0.35) or 0.25)
            it.fs:SetAlpha(has and (on and 1 or 0.45) or 0.35)
        else
            it.dot:SetAlpha(on and 1 or 0.35)
            it.fs:SetAlpha(on and 1 or 0.45)
        end
    end
end

function DungeonRouteWindow.toggleMarkKind(key)
    if key == "path" then
        if ns.db then
            local nextOn = not (ns.db.showPath ~= false)
            if ns.SetRouteMode then
                ns.SetRouteMode(nextOn and (ns.db.routeMode == "boss" and "boss" or "all") or "off")
            else
                ns.db.showPath = nextOn
            end
        end
    elseif key == "playerloc" then
        if ns.SetPlayerLocEnabled then
            ns.SetPlayerLocEnabled(not DungeonRouteWindow.markKindShown("playerloc"))
        elseif ns.db then
            local nextOn = not (ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false)
            ns.db.showPlayerLoc = nextOn
            ns.db.indoorGps = nextOn
            if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
        end
    else
        local hidden = DungeonRouteWindow.hiddenMarks()
        hidden[key] = (not hidden[key]) or nil
    end
    DungeonRouteWindow.syncLegend()
    local cfg = ns.GetConfigFrame and ns.GetConfigFrame()
    if cfg and cfg:IsShown() and cfg.RefreshCfg then cfg.RefreshCfg() end
    ns.RefreshMap(true)
end

function DungeonRouteWindow.layoutLegend(width)
    if not legend then return LEGEND_ROW end
    width = width or DungeonRouteWindow.getSafeFrameWidth(canvasFrame, 300)
    local x, row = 0, 0
    for _, it in ipairs(legendItems) do
        it.fs:SetText(L["LEG_" .. it.key:upper()])
        local w = 30 + math.ceil(DungeonRouteWindow.getSafeStringWidth(it.fs, 40)) + 2
        if x > 0 and x + w > width then x, row = 0, row + 1 end
        it:ClearAllPoints()
        it:SetPoint("TOPLEFT", legend, "TOPLEFT", x, -row * LEGEND_ROW)
        it:SetSize(w, LEGEND_ROW)
        x = x + w + 8
    end
    if orientationBadge and orientationBadge:IsShown() then
        if x > 0 and x + orientationBadge:GetWidth() > width then row = row + 1 end
        orientationBadge:ClearAllPoints()
        orientationBadge:SetPoint("TOPRIGHT", legend, "TOPLEFT", width, -row * LEGEND_ROW - 1)
    end
    legend:SetSize(math.max(1, width), (row + 1) * LEGEND_ROW)
    return (row + 1) * LEGEND_ROW
end

function DungeonRouteWindow.buildLegend()
    legend = CreateFrame("Frame", nil, containerFrame)
    legend:SetSize(400, LEGEND_ROW)
    for _, lookupKey in ipairs(LEGEND_KEYS) do
        local it = CreateFrame("Button", nil, legend)
        it.key = lookupKey
        it.edge = it:CreateTexture(nil, "BORDER")
        it.edge:SetSize(12, 12); it.edge:SetPoint("LEFT", 0, 0)
        it.edge:SetColorTexture(0.42, 0.52, 0.60, 0.95)
        it.box = it:CreateTexture(nil, "ARTWORK")
        it.box:SetSize(10, 10); it.box:SetPoint("CENTER", it.edge, "CENTER", 0, 0)
        it.box:SetColorTexture(0.06, 0.09, 0.11, 1)
        it.check = it:CreateTexture(nil, "OVERLAY")
        it.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        it.check:SetSize(16, 16); it.check:SetPoint("CENTER", it.edge, "CENTER", 1, 1)
        local dot = it:CreateTexture(nil, "ARTWORK")
        if lookupKey == "path" then
            dot:SetSize(12, 3); dot:SetPoint("LEFT", 16, 0)
            dot:SetColorTexture(1, 0.84, 0.25, 1)
        else
            dot:SetSize(14, 14); dot:SetPoint("LEFT", 15, 0)
            local names = (lookupKey == "entrance" and DOOR_ATLAS) or (lookupKey == "link" and LINK_ATLAS) or { MARK_ATLAS[lookupKey] }
            local okIcon = false
            for _, name in ipairs(names) do
                if DungeonRouteWindow.setMarkAtlas(dot, name) then okIcon = true; break end
            end
            if not okIcon then
                dot:Hide()
                dot = DungeonRouteWindow.applyCircularMask(it, "ARTWORK", 9)
                dot:ClearAllPoints(); dot:SetPoint("LEFT", 17, 0)
                dot:SetVertexColor(CAT[lookupKey][1], CAT[lookupKey][2], CAT[lookupKey][3], 1)
            end
        end
        it.dot = dot
        it.fs = it:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        it.fs:SetPoint("LEFT", 30, 0)
        local hl = it:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
        it:SetScript("OnClick", function(self) DungeonRouteWindow.toggleMarkKind(self.key) end)
        it:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(L["LEG_" .. self.key:upper()], 1, 1, 1)
            if self.key == "path" then
                GameTooltip:AddLine(L.TIP_PATH, 0.8, 0.8, 0.8, true)
                local d = unitState and unitState.viewed
                if d and not (ns.RoutePaths and ns.RoutePaths[d.key]) then
                    GameTooltip:AddLine(L.NO_PATH, 0.65, 0.65, 0.65, true)
                end
            else
                GameTooltip:AddLine(L.LEGEND_TOGGLE_TIP, 0.8, 0.8, 0.8, true)
            end
            GameTooltip:Show()
        end)
        it:SetScript("OnLeave", GameTooltip_Hide)
        legendItems[#legendItems + 1] = it
    end
    DungeonRouteWindow.syncLegend()
    DungeonRouteWindow.layoutLegend()
end

function ns.OnLanguageChanged()
    for _, buttonWidget in ipairs(fitBtns) do DungeonRouteWindow.fitButtonWidthToLabel(buttonWidget) end
    if legend then DungeonRouteWindow.layoutLegend() end
    if containerFrame then DungeonRouteWindow.layoutWindowRegions() end
    if ns.RefreshAll then ns.RefreshAll() end
end

function DungeonRouteWindow.resolvePageName(p, entryKey) return p.name and translationHelper(p.name) or L.PAGE:format(entryKey) end

function DungeonRouteWindow.resolveDarkBackdrop(f, a)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    f:SetBackdropColor(0.114, 0.157, 0.192, a or 0.92)
    f:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.90)
    if ns.Skin and type(f.IsEnabled) == "function" then ns.Skin.Button(f) end
end

local plotFloors

function buildFloorPicker()

    floorBtn = CreateFrame("Button", nil, containerFrame, "BackdropTemplate")
    floorBtn:SetFrameLevel(containerFrame:GetFrameLevel() + 6)
    floorBtn:SetPoint("LEFT", dropdown, "RIGHT", 4, 0)
    floorBtn:SetSize(160, 20)
    floorBtn:EnableMouse(true)
    floorBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    DungeonRouteWindow.resolveDarkBackdrop(floorBtn, 0.94)
    local arrow = floorBtn:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    arrow:SetSize(14, 14); arrow:SetPoint("RIGHT", -4, -2)
    floorBtn.text = floorBtn:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    floorBtn.text:SetPoint("LEFT", 6, 0)
    floorBtn.text:SetPoint("RIGHT", arrow, "LEFT", -2, 0)
    floorBtn.text:SetJustifyH("LEFT")
    if floorBtn.text.SetWordWrap then floorBtn.text:SetWordWrap(false) end
    local hlVal = floorBtn:CreateTexture(nil, "HIGHLIGHT"); hlVal:SetAllPoints(); hlVal:SetColorTexture(1, 1, 1, 0.08)
    floorBtn:SetScript("OnClick", function()
        local willShow = not floorList:IsShown()
        DungeonRouteWindow.closeAllPopups(willShow and floorList or nil)
        floorList:SetShown(willShow)
    end)
    floorBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(L.AREA_TIP:format(self.count or 0), 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    floorBtn:SetScript("OnLeave", GameTooltip_Hide)

    floorNext = CreateFrame("Button", nil, containerFrame, "BackdropTemplate")
    floorNext:SetFrameLevel(containerFrame:GetFrameLevel() + 6)
    floorNext:SetPoint("LEFT", floorBtn, "RIGHT", 3, 0)
    floorNext:SetSize(120, 20)
    floorNext:EnableMouse(true)
    floorNext:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    DungeonRouteWindow.resolveDarkBackdrop(floorNext, 0.94)
    if ns.UIKit and ns.UIKit.SetButtonStateColors then
        ns.UIKit:SetButtonStateColors(floorNext, 0.114, 0.157, 0.192, 0.94, 0.918, 0.514, 0.494, 0.90)
    elseif floorNext.SetBackdropBorderColor then
        floorNext:SetBackdropBorderColor(0.918, 0.514, 0.494, 0.85)
    end
    floorNext.text = floorNext:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    floorNext.text:SetPoint("LEFT", 5, 0)
    floorNext.text:SetPoint("RIGHT", -5, 0)
    floorNext.text:SetJustifyH("LEFT")
    if floorNext.text.SetWordWrap then floorNext.text:SetWordWrap(false) end
    local nhl = floorNext:CreateTexture(nil, "HIGHLIGHT"); nhl:SetAllPoints(); nhl:SetColorTexture(0.918, 0.514, 0.494, 0.14)
    floorNext:SetScript("OnClick", function(self)
        DungeonRouteWindow.selectFloor(unitState.viewed, self.key)
        DungeonRouteWindow.closeAllPopups(); ns.RefreshMap()
    end)
    floorNext:SetScript("OnEnter", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.18, 0.23, 0.29, 1.00, 0.98, 0.62, 0.58, 1.00)
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.full or "", 1, 1, 1, 1, true)
        GameTooltip:AddLine(L.LINK_CLICK, 0.5, 0.8, 1)
        GameTooltip:Show()
    end)
    floorNext:SetScript("OnLeave", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.114, 0.157, 0.192, 0.94, 0.918, 0.514, 0.494, 0.90)
        end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)

    floorList = CreateFrame("Frame", nil, containerFrame, "BackdropTemplate")
    DungeonRouteWindow.applyPanelBackdrop(floorList, 0.97)
    floorList:SetFrameStrata("FULLSCREEN_DIALOG")
    floorList:SetFrameLevel(containerFrame:GetFrameLevel() + 40)
    floorList:SetClampedToScreen(true)
    floorList:SetPoint("TOPLEFT", floorBtn, "BOTTOMLEFT", 0, -2)
    floorList:SetSize(220, 6 * 20 + 8)
    floorList:EnableMouse(true)
    for entryKey = 1, 6 do
        DungeonRouteWindow.resolveFloorRow(entryKey)
    end
    floorList:SetScript("OnShow", function()
        if unitState.viewed then plotFloors(unitState.viewed, DungeonRouteWindow.resolveCurrentPage(unitState.viewed)) end
    end)
    floorList:Hide()
    floorBtn:Hide(); floorNext:Hide()
end

function DungeonRouteWindow.resolveFloorRow(entryKey)
    local rowEntry = floorRows[entryKey]
    if rowEntry or not floorList then return rowEntry end
    rowEntry = CreateFrame("Button", nil, floorList)
    rowEntry:SetSize(208, 20)
    rowEntry:SetPoint("TOPLEFT", 6, -4 - (entryKey - 1) * 20)
    local rhl = rowEntry:CreateTexture(nil, "HIGHLIGHT"); rhl:SetAllPoints(); rhl:SetColorTexture(1, 1, 1, 0.1)
    rowEntry.text = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    rowEntry.text:SetPoint("LEFT", 4, 0)
    rowEntry.text:SetJustifyH("LEFT")
    if rowEntry.text.SetWordWrap then rowEntry.text:SetWordWrap(false) end
    rowEntry.tag = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"); rowEntry.tag:SetTextColor(0.75, 0.82, 0.88)
    rowEntry.tag:SetPoint("RIGHT", -4, 0)
    rowEntry:SetScript("OnClick", function(self)
        DungeonRouteWindow.selectFloor(unitState.viewed, self.key)
        floorList:Hide(); ns.RefreshMap()
    end)
    floorRows[entryKey] = rowEntry
    return rowEntry
end

function DungeonRouteWindow.resolveFloorInfo(d)
    local left, nextPage = {}, nil
    local niVal = ns.ResolveNextIncompleteStep(d)
    for index, step in ipairs(d.steps) do
        local pgVal = DungeonRouteWindow.stepGeo(d, index)
        if pgVal and ns.IsPrimaryRouteStep(step) and not ns.IsRouteStepCompleted(d, index) then left[pgVal] = (left[pgVal] or 0) + 1 end
        if index == niVal then nextPage = pgVal end
    end
    local allKey = DungeonRouteWindow.allKey(d)
    if allKey then
        local sum = 0
        for _, count in pairs(left) do sum = sum + count end
        left[allKey] = sum
    end
    return left, nextPage
end

plotFloors = function(d, page)
    local pages = DungeonRouteWindow.resolveDungeonFloorGeometry(d).pages or {}
    local isOfficial = ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d) or false
    local map3D = ns.Map3D
    local hideAreas = isOfficial or (map3D and map3D.Active(d) and not (map3D.HasRegions and map3D.HasRegions(d)))
    if #pages < 2 or not page or hideAreas then
        floorNext.hasNext = false
        floorBtn:Hide(); floorNext:Hide(); floorList:Hide()
        return
    end
    if floorList.d ~= d then floorList:Hide(); floorList.d = d end
    local left, nextPage = DungeonRouteWindow.resolveFloorInfo(d)
    local current = DungeonRouteWindow.confirmedFloor(d)
    local entryIndex, nextName = 1, nil
    for entryKey, p in ipairs(pages) do
        if p == page then entryIndex = entryKey end
        if p.key == nextPage then nextName = DungeonRouteWindow.resolvePageName(p, entryKey) end
    end

    local room = floorBtn.room or 0
    if room <= 0 then room = math.floor(ns.db.mapSize * view[3] / view[4] + 0.5) - 8 end
    floorBtn.count = #pages
    local pageName = DungeonRouteWindow.resolvePageName(page, entryIndex)
    local hasNext = (nextName and nextPage ~= page.key) and true or false
    local textW = DungeonRouteWindow.fullTextWidth

    floorBtn.text:SetText(("|cffea837e%s|r  %s"):format(L.AREA:format(entryIndex, #pages), pageName))
    local btnWant = textW(floorBtn.text, 110) + 30
    local nextWant = 0
    if hasNext then
        floorNext.full = L.NEXT_AREA:format(nextName)
        floorNext.text:SetText(floorNext.full)
        nextWant = textW(floorNext.text, 100) + 12
    end
    if btnWant + (hasNext and nextWant + 3 or 0) > room then
        floorBtn.text:SetText(("|cffea837e%d/%d|r %s"):format(entryIndex, #pages, pageName))
        btnWant = textW(floorBtn.text, 90) + 30
        if hasNext then
            floorNext.text:SetText("→ " .. nextName)
            nextWant = textW(floorNext.text, 60) + 12
        end
    end
    local btnW
    local box = floorBtn.box or 0
    if box > 0 then

        if btnWant > box then
            floorBtn.text:SetText(("|cffea837e%d/%d|r %s"):format(entryIndex, #pages, pageName))
            if hasNext then
                floorNext.text:SetText("→ " .. nextName)
                nextWant = textW(floorNext.text, 60) + 12
            end
        end
        btnW = box
        local over = room - box - 3
        if hasNext and over >= NEXT_MIN_W then floorNext:SetWidth(math.floor(math.min(nextWant, over))) else hasNext = false end
    else
        btnW = math.min(btnWant, room)
        if hasNext then
            local nextW = math.min(nextWant, math.max(60, room - btnWant - 3))
            btnW = math.min(btnWant, room - nextW - 3)
            if btnW < 100 then

                hasNext, btnW = false, math.min(btnWant, room)
            else
                floorNext:SetWidth(math.floor(nextW))
            end
        end
        btnW = math.floor(math.max(100, btnW))
    end
    floorBtn:SetWidth(btnW)
    floorBtn:Show()
    floorNext.hasNext = hasNext
    if hasNext then
        floorNext.key = nextPage
        floorNext:Show()
    else
        floorNext:Hide()
    end

    local w = math.max(220, btnW)
    for entryKey, p in ipairs(pages) do
        local rowEntry = DungeonRouteWindow.resolveFloorRow(entryKey)
        if rowEntry then
            rowEntry.key = p.key
            rowEntry.text:SetText((p == page and "|cff55ff55> |r" or "") .. entryKey .. ". " .. DungeonRouteWindow.resolvePageName(p, entryKey))
            if p == page then rowEntry.text:SetTextColor(1, 0.82, 0) else rowEntry.text:SetTextColor(1, 1, 1) end
            local tag = {}
            if p == current then tag[#tag + 1] = L.FLOOR_HERE end
            if p.key == nextPage then tag[#tag + 1] = "|cffea837e" .. L.AREA_NEXT .. "|r" end
            if left[p.key] then tag[#tag + 1] = L.AREA_LEFT:format(left[p.key]) end
            rowEntry.tag:SetText(table.concat(tag, " · "))
            local need = DungeonRouteWindow.fullTextWidth(rowEntry.text, 150) + DungeonRouteWindow.fullTextWidth(rowEntry.tag, 0) + 32
            if need > w then w = math.floor(need + 0.5) end
            rowEntry:Show()
        end
    end
    floorList:SetSize(w, #pages * 20 + 8)
    for entryKey = 1, #pages do
        local rowEntry = DungeonRouteWindow.resolveFloorRow(entryKey)
        if rowEntry then rowEntry:SetWidth(w - 12) end
    end
    for subIndex = #pages + 1, #floorRows do floorRows[subIndex]:Hide() end
end

function ns.ResolveFloorEncounterWidgets() return floorBtn, floorNext, floorList, floorRows end

function DungeonRouteWindow.createPrimaryWidget()
    containerFrame = CreateFrame("Frame", "BayzUI_DungeonGuideFrame", UIParent, "BackdropTemplate")

    DungeonRouteWindow.applyPanelBackdrop(containerFrame)
    containerFrame:SetFrameStrata("HIGH")
    containerFrame:SetClampedToScreen(false)
    containerFrame:SetMovable(true)
    containerFrame:EnableMouse(true)
    containerFrame:RegisterForDrag("LeftButton")
    local lk = rawget(_G, "BayzUILook")
    if type(lk) == "table" and type(lk.ManageWindow) == "function" then lk.ManageWindow(containerFrame) end
    containerFrame:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving() end end)
    containerFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        DungeonRouteWindow.persistPosition()
        if picker and picker:IsShown() then DungeonRouteWindow.layoutPicker() end
    end)

    containerFrame:SetScale(DungeonRouteWindow.clampScale(ns.db.scale))
    local coordPos = ns.db.frames.map
    if coordPos then containerFrame:SetPoint(coordPos[1], UIParent, coordPos[2], coordPos[3], coordPos[4]) else containerFrame:SetPoint("CENTER", 200, 40) end

    local close = DungeonRouteWindow.createStyledButton(containerFrame, "X", 22, nil, function() containerFrame:Hide() end)
    DungeonRouteWindow.applyCloseButtonTone(close)
    close:SetPoint("TOPRIGHT", -PAD, -4)
    local menuBtn = DungeonRouteWindow.createStyledButton(containerFrame, L.BTN_MENU, 44, function() return L.BTN_MENU .. " (/bzdg config)" end, function()
        DungeonRouteWindow.closeAllPopups()
        ns.ToggleConfig()
    end)
    menuBtn:SetPoint("RIGHT", close, "LEFT", -2, 0)
    local historyBtn = DungeonRouteWindow.createStyledButton(containerFrame, L.BTN_HISTORY or "결산", 42, function() return L.TIP_HISTORY or L.EARNINGS_HISTORY end, function()
        DungeonRouteWindow.closeAllPopups()
        local h = _G.BayzUIDungeonEarningsHistory
        if h and h:IsShown() then h:Hide() elseif ns.ShowEarningsHistory then ns.ShowEarningsHistory() end
    end)
    historyBtn:SetPoint("RIGHT", menuBtn, "LEFT", -2, 0)
    local lfgBtn = DungeonRouteWindow.createStyledButton(containerFrame, L.BTN_LFG or "LFG", 34, function()
        if rawget(L, "TIP_LFG") then return L.TIP_LFG end
        local gfApi = rawget(_G, "BayzUI_GroupFinderAPI")
        local hasGF = (type(gfApi) == "table" and type(gfApi.OpenForDungeon) == "function")
            or type(rawget(_G, "BayzUI_GroupFinder")) == "table"
        if ns.locale == "ko" or ns.locale == "koKR" then
            return hasGF and "이 던전의 파티 찾기 바로가기 (BayzUI 파티 찾기)"
                or "이 던전의 파티 찾기 바로가기 (게임 기본 파티 찾기)"
        end
        return hasGF and "Quick LFG search for this dungeon (BayzUI Group Finder)"
            or "Quick LFG search for this dungeon (Blizzard Group Finder)"
    end, function()
        if ns.ForeverCompanion and ns.ForeverCompanion.OpenDungeonLFG then
            ns.ForeverCompanion.OpenDungeonLFG(unitState.viewed or unitState.current)
        end
    end)
    lfgBtn:SetPoint("RIGHT", historyBtn, "LEFT", -2, 0)
    tacticsBtn = DungeonRouteWindow.createStyledButton(containerFrame, rawget(L, "BTN_TACTICS_SHORT") or "Board", 36, function()
        return rawget(L, "TIP_TACTICS_BTN") or "Open or close the Tactics Board"
    end, function()
        local rtv = ns.RaidTacticsView
        if not (rtv and type(rtv.Toggle) == "function") then return end
        local dCur = unitState.viewed or unitState.current
        local idx = unitState.selected
        local step = dCur and idx and dCur.steps and dCur.steps[idx] or nil
        rtv.Toggle(dCur and dCur.key or nil, step and step.id or nil)
    end)
    tacticsBtn:SetPoint("RIGHT", lfgBtn, "LEFT", -2, 0)
    entranceBtn = DungeonRouteWindow.createStyledButton(containerFrame, rawget(L, "BTN_ENTRANCE_SHORT") or "Entry", 36, function()
        return rawget(L, "TIP_ENTRANCE_BTN") or "Start or stop entrance arrow for this dungeon"
    end, function()
        if ns.EntranceActive and ns.EntranceActive() then
            if ns.StopEntrance then ns.StopEntrance() end
        elseif ns.StartEntrance then
            ns.StartEntrance(unitState.viewed or unitState.current)
        end
        if ns.RefreshMap then ns.RefreshMap(true) end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end)
    entranceBtn:SetPoint("RIGHT", tacticsBtn, "LEFT", -2, 0)
    local listBtn = DungeonRouteWindow.createStyledButton(containerFrame, L.BTN_LIST, 40, function()
        return rawget(L, "BTN_LIST_TIP") or L.BTN_LIST_TIP or "Show or hide the route list panel"
    end, function()
        ns.db.showList = not ns.db.showList
        if ns.Skin and ns.Skin.Select then ns.Skin.Select(DungeonRouteWindow.listBtn, ns.db.showList and true or false) end
        DungeonRouteWindow.layoutWindowRegions()
        ns.RefreshMap()
    end)
    DungeonRouteWindow.listBtn = listBtn
    if ns.Skin and ns.Skin.Select then ns.Skin.Select(listBtn, ns.db.showList and true or false) end
    listBtn:SetPoint("RIGHT", entranceBtn, "LEFT", -2, 0)

    currentBtn = DungeonRouteWindow.createStyledButton(containerFrame, L.BTN_CURRENT, 64, function() return L.TIP_CURRENT end, function()
        if unitState.current then
            if unitState.viewed == unitState.current and ns.CenterOnPlayer then
                ns.CenterOnPlayer(true)
            else
                unitState.viewed, unitState.selected, unitState.cardTrash, unitState.selectedQuest = unitState.current, nil, nil, nil
                unitState.page, unitState.pageManual = nil, false
                DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
                DungeonRouteWindow.closeAllPopups()
                if ns.CenterOnPlayer then ns.CenterOnPlayer(true) else ns.RefreshMap() end
            end
        end
    end)
    currentBtn:SetPoint("RIGHT", listBtn, "LEFT", -6, 0)
    ns.GetLocalizedEntryField(menuBtn, "BTN_MENU"); ns.GetLocalizedEntryField(historyBtn, "BTN_HISTORY"); ns.GetLocalizedEntryField(lfgBtn, "BTN_LFG"); ns.GetLocalizedEntryField(tacticsBtn, "BTN_TACTICS_SHORT"); ns.GetLocalizedEntryField(entranceBtn, "BTN_ENTRANCE_SHORT"); ns.GetLocalizedEntryField(listBtn, "BTN_LIST"); ns.GetLocalizedEntryField(currentBtn, "BTN_CURRENT")
    DungeonRouteWindow.shrinkFontStringToFit(menuBtn, 36, 68); DungeonRouteWindow.shrinkFontStringToFit(historyBtn, 36, 68); DungeonRouteWindow.shrinkFontStringToFit(lfgBtn, 28, 44); DungeonRouteWindow.shrinkFontStringToFit(tacticsBtn, 30, 52); DungeonRouteWindow.shrinkFontStringToFit(entranceBtn, 30, 52); DungeonRouteWindow.shrinkFontStringToFit(listBtn, 34, 62); DungeonRouteWindow.shrinkFontStringToFit(currentBtn, 48, 92)

    local titleBtn = CreateFrame("Button", nil, containerFrame, "BackdropTemplate")
    dropdown = titleBtn
    titleBtn:SetPoint("TOPLEFT", PAD, -4)
    titleBtn:SetSize(200, 20)
    DungeonRouteWindow.headerButtons = { close, menuBtn, historyBtn, lfgBtn, tacticsBtn, entranceBtn, listBtn, currentBtn }
    if titleBtn.SetBackdrop then
        titleBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        titleBtn:SetBackdropColor(0.114, 0.157, 0.192, 0.94)
        titleBtn:SetBackdropBorderColor(0.918, 0.514, 0.494, 0.90)
        if ns.Skin then ns.Skin.Button(titleBtn) end
    end
    local arrow = titleBtn:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    arrow:SetSize(14, 14)
    arrow:SetPoint("RIGHT", -4, -2)
    local thl = titleBtn:CreateTexture(nil, "HIGHLIGHT"); thl:SetAllPoints(); thl:SetColorTexture(1, 1, 1, 0.08)
    titleStr = titleBtn:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    titleStr:SetPoint("LEFT", 6, 0)
    titleStr:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
    titleStr:SetJustifyH("LEFT")
    if titleStr.SetWordWrap then titleStr:SetWordWrap(false) end
    titleBtn:SetScript("OnClick", function()
        local willShow = not picker:IsShown()
        DungeonRouteWindow.closeAllPopups(willShow and picker or nil)
        picker:SetShown(willShow)
    end)
    titleBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(L.PICK_DUNGEON, 1, 1, 1); GameTooltip:Show()
    end)
    titleBtn:SetScript("OnLeave", GameTooltip_Hide)

    canvasFrame = CreateFrame("Frame", nil, containerFrame)
    canvasFrame:SetPoint("TOPLEFT", PAD, -HEADER)
    local backdropTex = canvasFrame:CreateTexture(nil, "BACKGROUND", nil, -8)
    backdropTex:SetAllPoints(); backdropTex:SetColorTexture(0, 0, 0, 0.5)
    map2DLayer = CreateFrame("Frame", nil, canvasFrame)
    map2DLayer:SetAllPoints()
    map2DLayer:SetFrameLevel(canvasFrame:GetFrameLevel())
    mapTex = map2DLayer:CreateTexture(nil, "BACKGROUND")
    mapTex:SetAllPoints()
    for entryKey = 1, 12 do tiles[entryKey] = map2DLayer:CreateTexture(nil, "BACKGROUND") end
    noMapText = map2DLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    noMapText:SetPoint("CENTER"); ns.GetLocalizedEntryField(noMapText, "NO_MAP")
    overlay = CreateFrame("Frame", nil, map2DLayer)
    overlay:SetAllPoints()
    if overlay.SetClipsChildren then overlay:SetClipsChildren(true) end
    overlay:SetFrameLevel(canvasFrame:GetFrameLevel() + 2)

    orientationBadge = CreateFrame("Button", nil, containerFrame)
    orientationBadge:SetSize(40, 16)
    orientationBadge:SetPoint("TOPRIGHT", canvasFrame, "BOTTOMRIGHT", 0, -4)
    orientationBadge.text = orientationBadge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    orientationBadge.text:SetPoint("RIGHT")
    orientationBadge:Hide()
    orientationBadge:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.northUp and L.MAP_NORTH_TIP or L.MAP_GUIDE_TIP, 1, 1, 1, 1, true)
        if self.partial then GameTooltip:AddLine(L.PARTIAL_MINIMAP, 1, 0.7, 0.3, true) end
        if self.supplementalNative then GameTooltip:AddLine(L.MAP_CLASSIC_SUPPLEMENT, 1, 0.8, 0.4, true) end
        GameTooltip:Show()
    end)
    orientationBadge:SetScript("OnLeave", GameTooltip_Hide)

    canvasFrame:EnableMouse(true)
    canvasFrame:EnableMouseWheel(true)
    canvasFrame:SetScript("OnMouseWheel", function(_, delta) DungeonRouteWindow.zoomMap(delta) end)
    canvasFrame:RegisterForDrag("LeftButton")
    canvasFrame:SetScript("OnDragStart", function(self)
        if nav and nav.zoom > 1 and not unitState.edit then
            if ns.db and ns.db.followPlayer and ns.SetFollowPlayer then ns.SetFollowPlayer(false, true) end
            local coordX, coordY = ns.UnwrapSafeValue(GetCursorPosition)
            coordX, coordY = ns.CoerceSafeNumber(coordX), ns.CoerceSafeNumber(coordY)
            local panSc = DungeonRouteWindow.calculateCanvasScale()
            local panEs = ns.CoerceSafeNumber(ns.UnwrapSafeValue(self.GetEffectiveScale, self))
            if coordX and coordY and panSc and panSc > 0 and panEs and panEs > 0 then
                self.pan = {coordX, coordY, nav.x, nav.y, panSc, panEs}
                self:SetScript("OnUpdate", function(themeColor)
                    local cxVal, cyVal = ns.UnwrapSafeValue(GetCursorPosition)
                    cxVal, cyVal = ns.CoerceSafeNumber(cxVal), ns.CoerceSafeNumber(cyVal)
                    local p = themeColor.pan
                    if not p or not nav or not cxVal or not cyVal or not p[5] or p[5] <= 0 or not p[6] or p[6] <= 0 then return end
                    if cxVal == p[7] and cyVal == p[8] then return end
                    p[7], p[8] = cxVal, cyVal
                    nav.x = p[3] - (cxVal-p[1])/p[6]/p[5]
                    nav.y = p[4] + (cyVal-p[2])/p[6]/p[5]
                    ns.RefreshMap(true)
                end)
            end
        elseif not ns.db.locked then containerFrame:StartMoving() end
        self.dragged = true
    end)
    canvasFrame:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil); self.pan = nil
        containerFrame:StopMovingOrSizing(); DungeonRouteWindow.persistPosition()
    end)
    canvasFrame:SetScript("OnMouseDown", function(self) self.dragged = false end)
    canvasFrame:SetScript("OnMouseUp", function(self, button)
        if self.dragged then return end
        if unitState.edit then ns.HandleRouteCanvasEditClick(button) else DungeonRouteWindow.pathClick(button) end
    end)
    canvasFrame:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        self.pan = nil
        if self.pathHover then
            self.pathHover.elapsed = 0
            self.pathHover:Hide()
        end
        DungeonRouteWindow.pathHoverEnd()
    end)

    local pathHover = CreateFrame("Frame", nil, canvasFrame)
    canvasFrame.pathHover = pathHover
    pathHover.elapsed = 0
    pathHover:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = self.elapsed + elapsed
        if self.elapsed < 0.08 then return end
        self.elapsed = 0
        DungeonRouteWindow.pathHoverTick()
    end)
    pathHover:Hide()
    canvasFrame:HookScript("OnEnter", function() pathHover:Show() end)
    canvasFrame:HookScript("OnLeave", function() pathHover.elapsed = 0; pathHover:Hide(); DungeonRouteWindow.pathHoverEnd() end)
    zoomReset = DungeonRouteWindow.createStyledButton(canvasFrame, L.MAP_FIT, 46, L.MAP_ZOOM_TIP, function()
        if nav then nav.zoom=1; ns.RefreshMap(true) end
    end)
    zoomReset:SetHeight(16)
    zoomReset:SetFrameLevel(overlay:GetFrameLevel() + 6)
    zoomReset:SetPoint("TOPRIGHT", canvasFrame, "TOPRIGHT", -5, -5)
    function DungeonRouteWindow.resolveGpsSensorState()
        if ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false) then
            return "off", 0.50, 0.56, 0.62, nil
        end
        local gps = ns.IndoorGPS
        local st = gps and gps.GetStatus and gps.GetStatus() or nil
        if not st then
            return "searching", 0.58, 0.72, 0.86, nil
        end
        if st.apiBlocked then
            return "blocked", 0.94, 0.45, 0.36, st
        end
        if st.locked then
            if st.mode == "clamped2d" then
                return "clamp_lock", 0.36, 0.80, 1.00, st
            end
            return "locked", 0.24, 0.92, 0.62, st
        end
        if st.active and st.lastClamped and (st.obsCount or 0) == 0 then
            return "clamped", 1.00, 0.74, 0.24, st
        end
        if st.yielded then
            return "yielded", 0.58, 0.72, 0.86, st
        end
        return "searching", 0.58, 0.72, 0.86, st
    end

    function DungeonRouteWindow.setGpsMode(mode)
        if not ns.db then return end
        if mode == "off" then
            if ns.SetPlayerLocEnabled then
                ns.SetPlayerLocEnabled(false)
            else
                ns.db.showPlayerLoc = false
                ns.db.indoorGps = false
                ns.db.followPlayer = false
                if ns.IndoorGPS and ns.IndoorGPS.Deactivate then ns.IndoorGPS.Deactivate(false) end
            end
        elseif mode == "follow" then
            if ns.SetPlayerLocEnabled then
                ns.SetPlayerLocEnabled(true)
            else
                ns.db.showPlayerLoc = true
                ns.db.indoorGps = true
            end
            if ns.SetFollowPlayer then
                ns.SetFollowPlayer(true)
            else
                ns.db.followPlayer = true
            end
        else
            if ns.SetPlayerLocEnabled then
                ns.SetPlayerLocEnabled(true)
            else
                ns.db.showPlayerLoc = true
                ns.db.indoorGps = true
            end
            if ns.SetFollowPlayer then
                ns.SetFollowPlayer(false, true)
            else
                ns.db.followPlayer = false
            end
        end
        if DungeonRouteWindow.findMeMenu then DungeonRouteWindow.findMeMenu:Hide() end
        local cfg = ns.GetConfigFrame and ns.GetConfigFrame()
        if cfg and cfg:IsShown() and cfg.RefreshCfg then cfg.RefreshCfg() end
        if DungeonRouteWindow.syncFindMeButton then DungeonRouteWindow.syncFindMeButton() end
        if ns.RefreshMap then ns.RefreshMap(true) end
        if ns.RefreshFieldMap then ns.RefreshFieldMap() end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end

    findMeBtn = DungeonRouteWindow.createStyledButton(canvasFrame, L.BTN_FIND_ME or "Find Me", 60, nil, function(_, button)
        local gpsOn = not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false))
        if button == "RightButton" then
            DungeonRouteWindow.setGpsMode(gpsOn and "off" or "manual")
            return
        end
        -- 3-state left-click cycle: 내 위치 -> 추적 중 -> GPS 끔 -> 내 위치
        if not gpsOn then
            DungeonRouteWindow.setGpsMode("manual")
        elseif ns.db and ns.db.followPlayer == true then
            DungeonRouteWindow.setGpsMode("off")
        else
            DungeonRouteWindow.setGpsMode("follow")
        end
    end)
    if findMeBtn.RegisterForClicks then findMeBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    findMeBtn:SetHeight(16)
    findMeBtn:SetFrameLevel(canvasFrame:GetFrameLevel() + 34)
    findMeBtn:SetPoint("TOPLEFT", canvasFrame, "TOPLEFT", 5, -5)
    local statusDot = DungeonRouteWindow.applyCircularMask(findMeBtn, "OVERLAY", 6, 2)
    if statusDot.ClearAllPoints then statusDot:ClearAllPoints() end
    statusDot:SetPoint("LEFT", findMeBtn, "LEFT", 5, 0)
    if statusDot.SetVertexColor then statusDot:SetVertexColor(0.58, 0.72, 0.86, 1.0) end
    findMeBtn.statusDot = statusDot
    if findMeBtn.label then
        if findMeBtn.label.ClearAllPoints then findMeBtn.label:ClearAllPoints() end
        findMeBtn.label:SetPoint("CENTER", 4, 0)
    end
    findMeBtn:SetScript("OnMouseDown", function()
        if findMeBtn.label then findMeBtn.label:SetPoint("CENTER", 5, -1) end
    end)
    findMeBtn:SetScript("OnMouseUp", function()
        if findMeBtn.label then findMeBtn.label:SetPoint("CENTER", 4, 0) end
    end)
    findMeBtn:Hide()
    DungeonRouteWindow.getFindMeButton = function() return findMeBtn end

    -- Attached mode-picker chevron (▾) & 3-mode dropdown: 내 위치 / 추적 중 / GPS 끔
    local fmMenu = CreateFrame("Frame", nil, containerFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    DungeonRouteWindow.applyPanelBackdrop(fmMenu, 0.97)
    fmMenu:SetFrameStrata("FULLSCREEN_DIALOG")
    fmMenu:SetFrameLevel(containerFrame:GetFrameLevel() + 45)
    if fmMenu.SetClampedToScreen then fmMenu:SetClampedToScreen(true) end
    fmMenu:SetSize(112, 66)
    fmMenu:EnableMouse(true)
    fmMenu:Hide()
    fmMenu.rows = {}
    local fmModes = {
        { key = "manual", labelKey = "BTN_FIND_ME",   fb = "Find Me",   dot = { 0.24, 0.92, 0.62 } },
        { key = "follow", labelKey = "BTN_FOLLOW_ON", fb = "Following", dot = { 0.35, 0.98, 0.90 } },
        { key = "off",    labelKey = "BTN_GPS_OFF",   fb = "GPS Off",   dot = { 0.52, 0.58, 0.64 } },
    }
    for i, md in ipairs(fmModes) do
        local row = CreateFrame("Button", nil, fmMenu)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 20)
        row:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 20)
        row:SetHeight(19)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.10)
        row.dot = DungeonRouteWindow.applyCircularMask(row, "OVERLAY", 5, 2)
        if row.dot.ClearAllPoints then row.dot:ClearAllPoints() end
        row.dot:SetPoint("LEFT", 4, 0)
        row.dot:SetVertexColor(md.dot[1], md.dot[2], md.dot[3], 1)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 14, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row.modeKey = md.key
        row.labelKey = md.labelKey
        row.fb = md.fb
        row:SetScript("OnClick", function()
            DungeonRouteWindow.setGpsMode(md.key)
        end)
        fmMenu.rows[i] = row
    end
    fmMenu:SetScript("OnShow", function(self)
        local gpsOn = not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false))
        local curMode = (not gpsOn) and "off" or ((ns.db and ns.db.followPlayer == true) and "follow" or "manual")
        local maxW = 92
        for _, row in ipairs(self.rows) do
            local active = (row.modeKey == curMode)
            local lbl = (L and L[row.labelKey]) or row.fb
            row.text:SetText((active and "|cff55f0e0> |r" or "  ") .. lbl)
            if active then
                row.text:SetTextColor(0.35, 0.98, 0.90)
            elseif row.modeKey == "off" then
                row.text:SetTextColor(0.70, 0.75, 0.80)
            else
                row.text:SetTextColor(0.92, 0.95, 0.98)
            end
            local rw = (DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(row.text, 64)) or (#lbl * 7)
            if rw + 28 > maxW then maxW = rw + 28 end
        end
        self:SetWidth(math.min(180, math.ceil(maxW)))
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", findMeBtn, "BOTTOMLEFT", 0, -2)
    end)
    DungeonRouteWindow.findMeMenu = fmMenu
    DungeonRouteWindow.getFindMeMenu = function() return fmMenu end

    local fmDropBtn = DungeonRouteWindow.createStyledButton(canvasFrame, "", 16, function()
        return (L and L.GPS_HINT_TOGGLE) or "Left-click: toggle follow · Right-click/menu: GPS on/off"
    end, function()
        local willShow = not fmMenu:IsShown()
        DungeonRouteWindow.closeAllPopups(willShow and fmMenu or nil)
        fmMenu:SetShown(willShow)
    end)
    fmDropBtn:SetHeight(16)
    fmDropBtn:SetFrameLevel(canvasFrame:GetFrameLevel() + 34)
    fmDropBtn:SetPoint("LEFT", findMeBtn, "RIGHT", -1, 0)
    local fmArrow = fmDropBtn:CreateTexture(nil, "ARTWORK")
    fmArrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    fmArrow:SetSize(12, 12)
    fmArrow:SetPoint("CENTER", 0, -2)
    fmDropBtn.arrow = fmArrow
    fmDropBtn:HookScript("OnLeave", function()
        if DungeonRouteWindow.syncFindMeSensorDot then DungeonRouteWindow.syncFindMeSensorDot(true) end
    end)
    fmDropBtn:Hide()
    DungeonRouteWindow.findMeMenuBtn = fmDropBtn
    DungeonRouteWindow.getFindMeMenuButton = function() return fmDropBtn end

    DungeonRouteWindow.syncFindMeSensorDot = function(force)
        if not (findMeBtn and (force or findMeBtn:IsShown())) then return end
        local gpsOn = not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false))
        local on = gpsOn and ns.db and ns.db.followPlayer == true
        local kind, dr, dg, db = DungeonRouteWindow.resolveGpsSensorState()
        if not force and findMeBtn._sensorKind == kind and findMeBtn._followOn == on then
            return
        end
        findMeBtn._sensorKind = kind
        findMeBtn._followOn = on
        if findMeBtn.statusDot and findMeBtn.statusDot.SetVertexColor then
            findMeBtn.statusDot:SetVertexColor(dr, dg, db, 1.0)
        end
        local bgR, bgG, bgB, bgA = 0.114, 0.157, 0.192, 0.96
        local bdR, bdG, bdB, bdA = 0.204, 0.298, 0.357, 0.90
        if kind == "off" then
            bgR, bgG, bgB, bgA = 0.080, 0.100, 0.128, 0.92
            bdR, bdG, bdB, bdA = 0.24, 0.28, 0.32, 0.85
        elseif on then
            bgR, bgG, bgB, bgA = 0.090, 0.205, 0.230, 0.98
            bdR, bdG, bdB, bdA = dr, dg, db, 0.98
        elseif kind == "locked" or kind == "clamp_lock" or kind == "clamped" or kind == "blocked" then
            bdR, bdG, bdB, bdA = dr * 0.72 + 0.08, dg * 0.72 + 0.08, db * 0.72 + 0.08, 0.92
        end
        local hovered = findMeBtn.IsMouseOver and findMeBtn:IsMouseOver()
        if force or not hovered then
            if ns.UIKit and ns.UIKit.SetButtonStateColors then
                ns.UIKit:SetButtonStateColors(findMeBtn, bgR, bgG, bgB, bgA, bdR, bdG, bdB, bdA)
            else
                if findMeBtn.SetBackdropColor then findMeBtn:SetBackdropColor(bgR, bgG, bgB, bgA) end
                if findMeBtn.SetBackdropBorderColor then findMeBtn:SetBackdropBorderColor(bdR, bdG, bdB, bdA) end
            end
        end
        if fmDropBtn then
            local dropHover = fmDropBtn.IsMouseOver and fmDropBtn:IsMouseOver()
            if force or not dropHover then
                local dBdR, dBdG, dBdB, dBdA = 0.204, 0.298, 0.357, 0.90
                if kind == "off" then
                    dBdR, dBdG, dBdB, dBdA = 0.24, 0.28, 0.32, 0.85
                elseif on then
                    dBdR, dBdG, dBdB, dBdA = dr, dg, db, 0.98
                end
                if ns.UIKit and ns.UIKit.SetButtonStateColors then
                    ns.UIKit:SetButtonStateColors(fmDropBtn, bgR, bgG, bgB, bgA, dBdR, dBdG, dBdB, dBdA)
                else
                    if fmDropBtn.SetBackdropColor then fmDropBtn:SetBackdropColor(bgR, bgG, bgB, bgA) end
                    if fmDropBtn.SetBackdropBorderColor then fmDropBtn:SetBackdropBorderColor(dBdR, dBdG, dBdB, dBdA) end
                end
            end
        end
    end
    DungeonRouteWindow.syncFindMeButton = function()
        if not findMeBtn then return end
        local gpsOn = not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false))
        local on = gpsOn and ns.db and ns.db.followPlayer == true
        local lbl
        if not gpsOn then
            lbl = (L and L.BTN_GPS_OFF) or "GPS Off"
        elseif on then
            lbl = (L and L.BTN_FOLLOW_ON) or "Following"
        else
            lbl = (L and L.BTN_FIND_ME) or "Find Me"
        end
        if findMeBtn.label then findMeBtn.label:SetText(lbl) end
        if findMeBtn.label and ns.UIKit and ns.UIKit.FitFontString then
            ns.UIKit:FitFontString(findMeBtn.label, 200, 1)
        end
        local fw = (findMeBtn.label and DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(findMeBtn.label, 42)) or (#lbl * 6)
        local btnW = math.max(58, math.min(104, math.ceil(fw) + 22))
        findMeBtn:SetWidth(btnW)
        if findMeBtn.label and ns.UIKit and ns.UIKit.FitFontString then
            ns.UIKit:FitFontString(findMeBtn.label, btnW - 20, 1)
        end
        if findMeBtn.label and findMeBtn.label.SetTextColor then
            if not gpsOn then
                findMeBtn.label:SetTextColor(0.60, 0.66, 0.72)
            elseif on then
                findMeBtn.label:SetTextColor(0.35, 0.98, 0.90)
            else
                findMeBtn.label:SetTextColor(0.86, 0.90, 0.95)
            end
        end
        DungeonRouteWindow.syncFindMeSensorDot(true)
    end
    findMeBtn:SetScript("OnEnter", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.18, 0.23, 0.29, 1.00, 0.918, 0.514, 0.494, 1.00)
        elseif self.SetBackdropColor then
            self:SetBackdropColor(0.18, 0.23, 0.29, 1.00)
            if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00) end
        end
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local baseTip = L.TIP_FOLLOW_PLAYER or L.TIP_FIND_ME or "Center map on your current location and toggle auto-follow"
        GameTooltip:SetText(baseTip, 1, 1, 1, 1, true)
        local kind, dr, dg, db, st = DungeonRouteWindow.resolveGpsSensorState()
        local d = unitState and unitState.current
        local gpsEst = d and ns.IndoorGPS and ns.IndoorGPS.GetEstimate and ns.IndoorGPS.GetEstimate(d)
        local acc = (gpsEst and gpsEst.radiusYd) or (st and (st.sigmaXY or st.kfStdXY or st.rmsErr))
        local accTag = (st and st.locked and acc and acc > 0) and (" (±%dm)"):format(math.max(1, math.floor(acc + 0.5))) or ""
        local stateLine
        if kind == "off" then
            stateLine = L.GPS_STATE_OFF or "GPS disabled"
        elseif kind == "blocked" then
            stateLine = L.PLAYER_LOC_GPS_BLOCKED or "Client GPS restricted — running in basic sensor mode"
        elseif kind == "locked" then
            local raw = L.GPS_STATE_LOCKED
            if type(raw) == "string" and raw:find("%", 1, true) then
                local ok, fmt = pcall(string.format, raw, tostring((st and st.mode) or "gps3d"), (st and st.anchorsUsed) or 0, acc or (st and st.rmsErr) or 0)
                stateLine = (ok and fmt) or ("3D GPS 잠금" .. accTag)
                if accTag ~= "" and not stateLine:find("±", 1, true) then
                    stateLine = stateLine .. accTag
                end
            else
                stateLine = (raw or "3D GPS 잠금") .. accTag
            end
        elseif kind == "clamp_lock" then
            stateLine = (L.GPS_STATE_CLAMP_LOCK or "경계각 GPS 잠금") .. accTag
        elseif kind == "clamped" then
            stateLine = L.GPS_STATE_CLAMPED or "시점 숙임 · 추측항법"
        elseif kind == "yielded" then
            local raw = L.GPS_STATE_YIELDED
            if type(raw) == "string" and raw:find("%", 1, true) then
                local ok, fmt = pcall(string.format, raw, tostring((st and st.yieldReason) or "external"))
                stateLine = (ok and fmt) or "외부 추적 우선 · 기본 센서"
            else
                stateLine = raw or "외부 추적 우선 · 기본 센서"
            end
        else
            stateLine = L.GPS_STATE_SEARCHING or "GPS 탐색 중"
        end
        if stateLine and stateLine ~= "" then
            GameTooltip:AddLine("• " .. stateLine, dr, dg, db, true)
        end
        if st and not st.locked and st.lastClamped and (st.obsCount or 0) == 0 then
            GameTooltip:AddLine(L.GPS_HINT_PITCH or "카메라를 약간 수평으로 올리면 3D GPS가 더 빠르게 고정됩니다", 1.0, 0.82, 0.38, true)
        end
        if st and st.apiBlocked and kind ~= "blocked" then
            GameTooltip:AddLine(L.PLAYER_LOC_GPS_BLOCKED or "Client GPS restricted — running in basic sensor mode", 0.94, 0.45, 0.36, true)
        end
        GameTooltip:AddLine(L.GPS_HINT_TOGGLE or "좌클릭: 자동 추적 전환 · 우클릭/▾: GPS 켜기·끄기", 0.78, 0.92, 0.96, true)
        if kind ~= "off" then
            GameTooltip:AddLine(L.GPS_HINT_RIGHTCLICK or "지도 우클릭으로 현재 위치 즉시 보정", 0.62, 0.84, 1.0, true)
        end
        GameTooltip:Show()
    end)
    findMeBtn:SetScript("OnLeave", function(self)
        if DungeonRouteWindow.syncFindMeButton then
            DungeonRouteWindow.syncFindMeButton()
        elseif ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.114, 0.157, 0.192, 0.96, 0.204, 0.298, 0.357, 0.90)
        elseif self.SetBackdropColor then
            self:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
        end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)

    roomBadge = CreateFrame("Frame", nil, canvasFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    roomBadge:SetHeight(16)
    roomBadge:SetFrameLevel(canvasFrame:GetFrameLevel() + 34)
    roomBadge:SetPoint("LEFT", findMeBtn, "RIGHT", 4, 0)
    if DungeonRouteWindow.resolveDarkBackdrop then DungeonRouteWindow.resolveDarkBackdrop(roomBadge, 0.88) end
    roomBadge.text = roomBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    roomBadge.text:SetPoint("LEFT", 6, 0)
    roomBadge.text:SetPoint("RIGHT", -6, 0)
    roomBadge.text:SetJustifyH("LEFT")
    if roomBadge.text.SetWordWrap then roomBadge.text:SetWordWrap(false) end
    roomBadge.text:SetTextColor(0.62, 0.94, 0.98)
    roomBadge:Hide()
    DungeonRouteWindow.getRoomBadge = function() return roomBadge end

    floorModeBtn = DungeonRouteWindow.createStyledButton(canvasFrame, L.BTN_FLOOR_ALL or "One Plate", 54, function()
        return L.TIP_FLOOR_MODE or "Toggle between single unified view and individual floors"
    end, function()
        local d = unitState.viewed
        if not d then return end
        local allKey = DungeonRouteWindow.allKey(d)
        if not allKey then return end
        local geo = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
        if unitState.shownPage == allKey then
            local targetKey = lastSingleFloor[d.key]
            local loc = ns.PlayerLocation
            if d == unitState.current and loc and loc.GetEstimate then
                local est = loc.GetEstimate(d)
                if est and est.active and est.page and est.page ~= allKey then
                    targetKey = est.page
                end
            end
            if not targetKey or targetKey == allKey then
                for _, p in ipairs(geo and geo.pages or {}) do
                    if p.key ~= allKey then targetKey = p.key; break end
                end
            end
            if targetKey then
                DungeonRouteWindow.selectFloor(d, targetKey)
                ns.RefreshMap()
            end
        else
            if unitState.shownPage then lastSingleFloor[d.key] = unitState.shownPage end
            DungeonRouteWindow.selectFloor(d, allKey)
            ns.RefreshMap()
        end
    end)
    floorModeBtn:SetHeight(16)
    floorModeBtn:SetFrameLevel(canvasFrame:GetFrameLevel() + 34)
    floorModeBtn:SetPoint("BOTTOMLEFT", canvasFrame, "BOTTOMLEFT", 5, 5)
    floorModeBtn:Hide()
    DungeonRouteWindow.getFloorModeButton = function() return floorModeBtn end

    overlayBtn = DungeonRouteWindow.createStyledButton(canvasFrame, L.BTN_OVERLAY or "Overlay", 56, function()
        return L.FIELD_MAP_TIP or L.FIELD_MAP or "Toggle dungeon overlay map"
    end, function()
        if ns.ToggleFieldMap then ns.ToggleFieldMap() end
    end)
    overlayBtn:SetHeight(16)
    overlayBtn:SetFrameLevel(canvasFrame:GetFrameLevel() + 34)
    overlayBtn:SetPoint("BOTTOMRIGHT", canvasFrame, "BOTTOMRIGHT", -5, 5)
    DungeonRouteWindow.getOverlayButton = function() return overlayBtn end
    DungeonRouteWindow.syncOverlayButton = function()
        if not overlayBtn then return end
        local on = ns.db and ns.db.fieldMap == true
        local lbl = (L and L.BTN_OVERLAY) or "Overlay"
        if overlayBtn.label then overlayBtn.label:SetText(lbl) end
        local ow = (overlayBtn.label and DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(overlayBtn.label, 42)) or (#lbl * 6)
        overlayBtn:SetWidth(math.max(52, math.min(96, math.ceil(ow) + 14)))
        overlayBtn:SetText(lbl)
        if overlayBtn.label and overlayBtn.label.SetTextColor then
            if on then
                overlayBtn.label:SetTextColor(0.35, 0.98, 0.90)
            else
                overlayBtn.label:SetTextColor(0.86, 0.90, 0.95)
            end
        end
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            if on then
                ns.UIKit:SetButtonStateColors(overlayBtn, 0.09, 0.21, 0.23, 0.98, 0.18, 0.86, 0.80, 0.96)
            else
                ns.UIKit:SetButtonStateColors(overlayBtn, 0.114, 0.157, 0.192, 0.96, 0.204, 0.298, 0.357, 0.90)
            end
        else
            if overlayBtn.SetBackdropColor then
                if on then
                    overlayBtn:SetBackdropColor(0.09, 0.21, 0.23, 0.98)
                else
                    overlayBtn:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
                end
            end
            if overlayBtn.SetBackdropBorderColor then
                if on then
                    overlayBtn:SetBackdropBorderColor(0.18, 0.86, 0.80, 0.96)
                else
                    overlayBtn:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.90)
                end
            end
        end
    end
    overlayBtn:HookScript("OnLeave", function()
        if DungeonRouteWindow.syncOverlayButton then DungeonRouteWindow.syncOverlayButton() end
    end)
    if ns.Map3D then ns.Map3D.Attach(canvasFrame, zoomReset) end
    if ns.OfficialMapView then ns.OfficialMapView.Attach(canvasFrame) end

    entranceMark = DungeonRouteWindow.createEntranceMark()

    buildFloorPicker()

    DungeonRouteWindow.buildLegend()
    footerRegion = containerFrame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    footerRegion:SetPoint("BOTTOMLEFT", PAD, 4)
    footerRegion:SetPoint("BOTTOMRIGHT", -(PAD + 16), 4)
    footerRegion:SetJustifyH("LEFT")
    if footerRegion.SetWordWrap then footerRegion:SetWordWrap(false) end
    DungeonRouteWindow.buildResizeGrip()

    itemList = CreateFrame("Frame", nil, containerFrame)
    itemList:SetPoint("TOPLEFT", canvasFrame, "TOPRIGHT", PAD, 0)
    itemList:SetWidth(LISTW - PAD)
    tabRoute = DungeonRouteWindow.createStyledButton(itemList, L.TAB_ROUTE, 54, nil, function() DungeonRouteWindow.assignTab("route") end)
    tabRoute:SetPoint("TOPLEFT", 0, 0)
    tabQuest = DungeonRouteWindow.createStyledButton(itemList, L.TAB_QUEST, 58, nil, function() DungeonRouteWindow.assignTab("quest") end)
    tabQuest:SetPoint("LEFT", tabRoute, "RIGHT", 2, 0)
    tabNotes = DungeonRouteWindow.createStyledButton(itemList, L.TAB_NOTES, 50, nil, function() DungeonRouteWindow.assignTab("notes") end)
    tabNotes:SetPoint("LEFT", tabQuest, "RIGHT", 2, 0)
    ns.GetLocalizedEntryField(tabRoute, "TAB_ROUTE"); ns.GetLocalizedEntryField(tabQuest, "TAB_QUEST"); ns.GetLocalizedEntryField(tabNotes, "TAB_NOTES")
    DungeonRouteWindow.shrinkFontStringToFit(tabRoute, 40, 62); DungeonRouteWindow.shrinkFontStringToFit(tabQuest, 40, 62); DungeonRouteWindow.shrinkFontStringToFit(tabNotes, 36, 62)
    progressText = itemList:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    progressText:SetPoint("TOPRIGHT", -4, -4)
    listScroll = CreateFrame("ScrollFrame", "BayzUI_DungeonGuideListScroll", itemList, "UIPanelScrollFrameTemplate")
    listScroll:SetPoint("TOPLEFT", 0, -26)
    listScroll:SetWidth(LIST_CONTENT_W)
    listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(LIST_CONTENT_W, 1)
    listScroll:SetScrollChild(listContent)
    listScroll:EnableMouseWheel(true)
    listScroll:SetScript("OnMouseWheel", DungeonRouteWindow.listWheel)
    listScroll:HookScript("OnVerticalScroll", function(_, offset)
        if listScrollKey then listOffsets[listScrollKey] = offset end
    end)
    tipText = listContent:CreateFontString(nil, "ARTWORK", "GameFontHighlight"); if tipText.SetSpacing then tipText:SetSpacing(3) end
    tipText:SetJustifyH("LEFT"); tipText:SetJustifyV("TOP")
    tipText:SetWidth(LIST_CONTENT_W - 8)
    if tipText.SetWordWrap then tipText:SetWordWrap(true) end

    lootBar = CreateFrame("Frame", nil, listContent)
    lootBar:SetSize(LIST_CONTENT_W, 62)
    lootLabel = lootBar:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    local initFilterLbl = rawget(L, "LOOT_FILTER_ALL") or ((ns.locale == "ko" or ns.locale == "koKR") and "전체" or "All")
    local lootFilterBtn = DungeonRouteWindow.createStyledButton(lootBar, initFilterLbl, 54, function()
        local lblAll = rawget(L, "LOOT_FILTER_ALL") or ((ns.locale == "ko" or ns.locale == "koKR") and "전체" or "All")
        local lblCls = rawget(L, "LOOT_FILTER_CLASS") or ((ns.locale == "ko" or ns.locale == "koKR") and "착용가능" or "Usable")
        local lblWish = rawget(L, "LOOT_FILTER_WISH") or ((ns.locale == "ko" or ns.locale == "koKR") and "관심" or "Wish")
        if ns.locale == "ko" or ns.locale == "koKR" then
            return ("전리품 필터 전환 (%s·%s·저항력·티어1·%s) · 아이템 우클릭으로 찜"):format(lblAll, lblCls, lblWish)
        end
        return ("Cycle loot filter (%s / %s / Resist / Tier 1 / %s) · Right-click items to wishlist"):format(lblAll, lblCls, lblWish)
    end, function()
        if ns.ForeverCompanion and ns.ForeverCompanion.CycleLootFilter then
            ns.ForeverCompanion.CycleLootFilter()
            if ns.RefreshMap then ns.RefreshMap() end
        end
    end)
    lootFilterBtn:SetPoint("TOPRIGHT", lootBar, "TOPRIGHT", -2, 0)
    lootBar.filterBtn = lootFilterBtn
    lootLabel:SetPoint("TOPLEFT", 4, 0)
    lootLabel:SetPoint("RIGHT", lootFilterBtn, "LEFT", -6, 0)
    lootLabel:SetJustifyH("LEFT")
    if lootLabel.SetWordWrap then lootLabel:SetWordWrap(true) end
    lootBar:EnableMouseWheel(true)
    lootBar:SetScript("OnMouseWheel", DungeonRouteWindow.listWheel)
    questNote = listContent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"); questNote:SetTextColor(0.80, 0.86, 0.92)
    questNote:SetJustifyH("LEFT"); questNote:SetJustifyV("TOP")
    questNote:SetWidth(LIST_CONTENT_W - 8)
    if questNote.SetWordWrap then questNote:SetWordWrap(true) end

    DungeonRouteWindow.buildPicker()
    buildCard()
    containerFrame:SetScript("OnShow", function()
        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end)
    containerFrame:SetScript("OnHide", function()
        if canvasFrame and canvasFrame.pathHover then
            canvasFrame.pathHover.elapsed = 0
            canvasFrame.pathHover:Hide()
        end
        DungeonRouteWindow.pathHoverEnd()
        DungeonRouteWindow.closeAllPopups()
        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end)
    DungeonRouteWindow.layoutWindowRegions()
    ns.ApplyAlpha()
end

local lootTipOwner = nil

local function addLootLines(tip, btn)
    if btn.from == "worldBonus" then
        tip:AddLine(L.SRC_WORLD_BONUS, 0.75, 0.75, 0.75, true)
    elseif btn.from == "world" then
        tip:AddLine(L.SRC_WORLD, 0.75, 0.75, 0.75, true)
    elseif type(btn.from) == "table" then
        tip:AddLine(L.SRC_FROM, 1, 0.82, 0)
        for _, stateFlag in ipairs(btn.from) do
            tip:AddDoubleLine(translationHelper(stateFlag.n), ("%.1f%%"):format(stateFlag.r), 1, 1, 1, 0.75, 0.75, 0.75)
        end
    end
    tip:AddLine(L.LOOT_HINT, 0.5, 0.8, 1)
    if ns and ns.ForeverCompanion and ns.ForeverCompanion.ToggleWishlist and btn.id then
        local wished = ns.ForeverCompanion.IsWishlisted and ns.ForeverCompanion.IsWishlisted(btn.id)
        if wished and L.LOOT_WISHLISTED then
            tip:AddLine("|cff4eff78★|r " .. L.LOOT_WISHLISTED, 0.30, 0.95, 0.50)
        end
        if L.LOOT_WISH_HINT then
            tip:AddLine(L.LOOT_WISH_HINT, 0.5, 0.8, 1)
        end
    end
end

local lootFillHooked = false
local function hookLootFills()
    if lootFillHooked then return true end
    local processor = _G.TooltipDataProcessor
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if type(processor) ~= "table" or type(processor.AddTooltipPostCall) ~= "function" or itemType == nil then
        return false
    end
    processor.AddTooltipPostCall(itemType, function(tip)
        local btn = lootTipOwner
        if tip ~= GameTooltip or not btn then return end
        local ok, owner = pcall(tip.GetOwner, tip)
        if not ok or owner ~= btn then return end
        pcall(addLootLines, tip, btn)
    end)
    lootFillHooked = true
    return true
end

function DungeonRouteWindow.resolveLootOnEnter(self)
    local perFill = hookLootFills()
    lootTipOwner = perFill and self or nil
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, self.id) then
        GameTooltip:SetHyperlink("item:" .. self.id)
    end

    if not perFill then addLootLines(GameTooltip, self) end
    GameTooltip:Show()
end

function DungeonRouteWindow.resolveSourceText(from)
    if from == "worldBonus" then return L.SRC_WORLD_BONUS end
    if from == "world" then return L.SRC_WORLD end
    if type(from) ~= "table" or not from[1] then return nil end
    local stateFlag = ("%s %.1f%%"):format(translationHelper(from[1].n), from[1].r)
    if #from > 1 then stateFlag = stateFlag .. " " .. L.SRC_MORE:format(#from - 1) end
    return stateFlag
end

function DungeonRouteWindow.resolveLootOnClick(self, button)
    if button == "RightButton" and self.id and ns.ForeverCompanion and ns.ForeverCompanion.ToggleWishlist then
        local wished = ns.ForeverCompanion.ToggleWishlist(self.id)
        if self.wishStar then self.wishStar:SetShown(wished) end
        if ns.RefreshMap then pcall(ns.RefreshMap) end
        if GameTooltip and (not GameTooltip.IsOwned or GameTooltip:IsOwned(self)) then
            DungeonRouteWindow.resolveLootOnEnter(self)
        end
        return
    end
    local _, link = ns.ItemInfo(self.id)
    if link and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(link)
    elseif link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
end

function DungeonRouteWindow.resolveQualityBorder(resolvedValue, priorityQueue)
    local themeColor = priorityQueue and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[priorityQueue]
    if themeColor then resolvedValue:SetColorTexture(themeColor.r, themeColor.g, themeColor.b, 0.9) else resolvedValue:SetColorTexture(0, 0, 0, 0) end
end

local cardRows = {}
local cardSpellRows = {}
local MODEL_H = 170

local SPELL_TAG_COLOR = {
    interrupt = { 1.00, 0.42, 0.28 },
    dispel    = { 0.38, 0.76, 1.00 },
    avoid     = { 1.00, 0.76, 0.24 },
    tank      = { 0.64, 0.78, 0.94 },
    heal      = { 0.34, 0.92, 0.56 },
    adds      = { 0.80, 0.54, 1.00 },
    phase     = { 1.00, 0.86, 0.36 },
}

local function resolveSpellLiveInfo(sp)
    local sid = sp and (ns.CoerceSafeNumber and ns.CoerceSafeNumber(sp.id) or tonumber(sp.id)) or nil
    local name, icon, castMs
    local function safeIcon(v)
        if ns.IsReadableValue and not ns.IsReadableValue(v) then return nil end
        if type(v) == "number" then return (v == v and v > 0) and v or nil end
        if type(v) == "string" then return v ~= "" and v or nil end
        return nil
    end
    if sid and C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, sid)
        if ok and (not ns.IsReadableValue or ns.IsReadableValue(info)) and type(info) == "table" then
            if ns.CoerceSafeString then
                name = ns.CoerceSafeString(info.name)
            else
                name = type(info.name) == "string" and info.name or nil
            end
            icon = safeIcon(info.iconID)
            if ns.CoerceSafeNumber then
                castMs = ns.CoerceSafeNumber(info.castTime)
            else
                castMs = tonumber(info.castTime)
            end
        end
    elseif sid and GetSpellInfo then
        local ok, nm, _, ic, ct = pcall(GetSpellInfo, sid)
        if ok then
            if ns.CoerceSafeString then
                name = ns.CoerceSafeString(nm)
            else
                name = type(nm) == "string" and nm or nil
            end
            icon = safeIcon(ic)
            if ns.CoerceSafeNumber then
                castMs = ns.CoerceSafeNumber(ct)
            else
                castMs = tonumber(ct)
            end
        end
    end
    if not name or name == "" then
        local lang = ns.db and ns.db.lang
        if not lang or lang == "auto" then
            lang = (ns.CoerceSafeString and ns.UnwrapSafeValue and ns.CoerceSafeString(ns.UnwrapSafeValue(GetLocale)))
                or (GetLocale and GetLocale()) or "koKR"
        end
        local isKo = type(lang) == "string" and lang:sub(1, 2) == "ko"
        name = (isKo and sp and sp.ko) or (sp and sp.en) or (sp and sp.ko) or ("Spell #" .. tostring(sid))
    end
    return name, icon or "Interface\\Icons\\INV_Misc_QuestionMark", castMs
end

function DungeonRouteWindow.resolveCardSpellOnEnter(self)
    if not self.spellID then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local usedNative = false
    if GameTooltip.SetSpellByID then
        local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)
        usedNative = ok and true or false
    end
    if not usedNative then
        GameTooltip:SetText(self.spellName or ("Spell #" .. tostring(self.spellID)), 1, 0.84, 0.25)
    end
    local tagKey = self.spellTag or "avoid"
    local tagLabel = L["SPELL_TAG_" .. tagKey] or tagKey
    local tc = SPELL_TAG_COLOR[tagKey] or SPELL_TAG_COLOR.avoid
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(tagLabel, tc[1], tc[2], tc[3])
    if L.SPELL_HINT then
        GameTooltip:AddLine(L.SPELL_HINT, 0.5, 0.8, 1, true)
    end
    GameTooltip:Show()
end

function DungeonRouteWindow.resolveCardSpellOnClick(self)
    local sid = self and (ns.CoerceSafeNumber and ns.CoerceSafeNumber(self.spellID) or tonumber(self.spellID)) or nil
    if not sid then return end
    if IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink then
        local link
        if C_Spell and C_Spell.GetSpellLink then
            local ok, lk = pcall(C_Spell.GetSpellLink, sid)
            if ok and (not ns.IsReadableValue or ns.IsReadableValue(lk)) then
                lk = ns.CoerceSafeString and ns.CoerceSafeString(lk) or (type(lk) == "string" and lk or nil)
                if lk and lk ~= "" then link = lk end
            end
        elseif GetSpellLink then
            local ok, lk = pcall(GetSpellLink, sid)
            if ok and (not ns.IsReadableValue or ns.IsReadableValue(lk)) then
                lk = ns.CoerceSafeString and ns.CoerceSafeString(lk) or (type(lk) == "string" and lk or nil)
                if lk and lk ~= "" then link = lk end
            end
        end
        if not link then
            local spName = (ns.CoerceSafeString and ns.CoerceSafeString(self.spellName))
                or ((not ns.IsReadableValue or ns.IsReadableValue(self.spellName)) and type(self.spellName) == "string" and self.spellName)
                or tostring(sid)
            link = ("|cff71d5ff|Hspell:%d|h[%s]|h|r"):format(sid, spName)
        end
        pcall(ChatEdit_InsertLink, link)
    end
end

function DungeonRouteWindow.resolveCardSpellRow(entryKey)
    local row = cardSpellRows[entryKey]
    if row then return row end
    row = CreateFrame("Button", nil, cardLayout.content)
    row:SetSize(CARD_W - 40, 28)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20); row.icon:SetPoint("LEFT", 1, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.border = row:CreateTexture(nil, "BACKGROUND")
    row.border:SetPoint("TOPLEFT", row.icon, "TOPLEFT", -1, 1)
    row.border:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 1, -1)
    row.badge = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    row.badge:SetPoint("RIGHT", -2, 0)
    row.badge:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 1)
    row.name:SetPoint("RIGHT", row.badge, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap then row.name:SetWordWrap(false) end
    row.sub = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
    row.sub:SetPoint("RIGHT", row.badge, "LEFT", -4, 0)
    row.sub:SetJustifyH("LEFT")
    if row.sub.SetWordWrap then row.sub:SetWordWrap(false) end
    local hlVal = row:CreateTexture(nil, "HIGHLIGHT"); hlVal:SetAllPoints(); hlVal:SetColorTexture(1, 1, 1, 0.08)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnEnter", DungeonRouteWindow.resolveCardSpellOnEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", DungeonRouteWindow.resolveCardSpellOnClick)
    cardSpellRows[entryKey] = row
    return row
end

function DungeonRouteWindow.resolveCardRow(entryKey)
    local rowEntry = cardRows[entryKey]
    if rowEntry then return rowEntry end
    rowEntry = CreateFrame("Button", nil, cardLayout.content)
    rowEntry:SetSize(CARD_W - 40, 22)
    rowEntry.icon = rowEntry:CreateTexture(nil, "ARTWORK")
    rowEntry.icon:SetSize(18, 18); rowEntry.icon:SetPoint("LEFT", 1, 0)
    rowEntry.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    rowEntry.border = rowEntry:CreateTexture(nil, "BACKGROUND")
    rowEntry.border:SetPoint("TOPLEFT", rowEntry.icon, "TOPLEFT", -1, 1); rowEntry.border:SetPoint("BOTTOMRIGHT", rowEntry.icon, "BOTTOMRIGHT", 1, -1)
    rowEntry.name = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    rowEntry.name:SetPoint("LEFT", rowEntry.icon, "RIGHT", 5, 0); rowEntry.name:SetPoint("RIGHT", -2, 0)
    rowEntry.name:SetJustifyH("LEFT")
    if rowEntry.name.SetWordWrap then rowEntry.name:SetWordWrap(false) end
    rowEntry.src = rowEntry:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    rowEntry.src:SetPoint("TOPLEFT", rowEntry.name, "BOTTOMLEFT", 0, -1); rowEntry.src:SetPoint("RIGHT", -2, 0)
    rowEntry.src:SetJustifyH("LEFT")
    if rowEntry.src.SetWordWrap then rowEntry.src:SetWordWrap(false) end
    rowEntry.wishStar = rowEntry:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rowEntry.wishStar:SetPoint("RIGHT", -2, 0)
    rowEntry.wishStar:SetJustifyH("RIGHT")
    rowEntry.wishStar:SetText("|cff4eff78★|r")
    rowEntry.wishStar:Hide()
    local hlVal = rowEntry:CreateTexture(nil, "HIGHLIGHT"); hlVal:SetAllPoints(); hlVal:SetColorTexture(1, 1, 1, 0.08)
    rowEntry:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    rowEntry:SetScript("OnEnter", DungeonRouteWindow.resolveLootOnEnter)
    rowEntry:SetScript("OnLeave", GameTooltip_Hide)
    rowEntry:SetScript("OnClick", DungeonRouteWindow.resolveLootOnClick)
    cardRows[entryKey] = rowEntry
    return rowEntry
end

local FIT_DISTANCE = 1.24
local previewNPC = { rfk = { s5 = 4438 }, ["hyjal-summit"] = { s3 = 250081 } }

local function resolveStepCreatureIDs(d, step)
    local out, seen = {}, {}
    local function add(v)
        local id = tonumber(v)
        if id and id > 0 and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if step then
        if type(step.npc) == "table" then
            for _, v in ipairs(step.npc) do add(v) end
        else
            add(step.npc)
        end
        if d and d.key and step.id and previewNPC[d.key] then
            add(previewNPC[d.key][step.id])
        end
    end
    return out
end

function DungeonRouteWindow.resolveStepTactic(d, step, existingTip)
    if not (d and d.key and step and step.id) then return nil end
    local tac = ns.GetBossTactic and ns.GetBossTactic(d.key, step.id) or nil
    if not tac or tac == "" then return nil end
    if type(existingTip) == "string" and existingTip:find(tac, 1, true) then return nil end
    return tac
end

local function applyModelView(m)
    if not m or not m.routeActive or m.adjusting then return end
    m.adjusting = true
    if m.SetPosition then pcall(m.SetPosition, m, 0, 0, 0) end
    if m.SetPortraitZoom then pcall(m.SetPortraitZoom, m, 0) end
    if m.SetCamDistanceScale then pcall(m.SetCamDistanceScale, m, m.zoom or FIT_DISTANCE) end
    local rotate = m.SetRotation or m.SetFacing
    if rotate then pcall(rotate, m, m.rot or 0.42) end
    m.adjusting = nil
end

function DungeonRouteWindow.resolveModelCall(matchRef, method, ...)
    if not matchRef[method] then return false end
    local ok, res = pcall(matchRef[method], matchRef, ...)
    return ok and res ~= false
end

function DungeonRouteWindow.resolveModelRotate(self)
    if not IsMouseButtonDown or not IsMouseButtonDown("LeftButton") then
        self:SetScript("OnUpdate", nil)
        return
    end
    local coordX = ns.CoerceSafeNumber and ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetCursorPosition)) or GetCursorPosition()
    if type(coordX) ~= "number" then return end
    self.rot = (self.rot or 0.42) + (coordX - (self.dragX or coordX)) * 0.015
    self.dragX = coordX
    local rotate = self.SetRotation or self.SetFacing
    if rotate then pcall(rotate, self, self.rot) end
end

function DungeonRouteWindow.getCardLayout()
    return cardLayout
end

function buildCard()
    cardLayout = CreateFrame("Frame", nil, containerFrame, "BackdropTemplate")
    DungeonRouteWindow.applyPanelBackdrop(cardLayout, 0.92)
    if ns.Skin and ns.Skin.WindowAlpha then
        ns.Skin.WindowAlpha(cardLayout, tonumber(ns.db and ns.db.alpha) or 0.94)
    end
    cardLayout:SetWidth(CARD_W)
    cardLayout:SetFrameLevel((containerFrame:GetFrameLevel() or 1) + 10)
    if cardLayout.SetClampedToScreen then cardLayout:SetClampedToScreen(true) end
    cardLayout:EnableMouse(true)
    local close = DungeonRouteWindow.createStyledButton(cardLayout, "X", 22, nil, function() unitState.selected, unitState.cardTrash = nil, nil; ns.RefreshMap() end)
    DungeonRouteWindow.applyCloseButtonTone(close)
    cardLayout.close = close
    close:SetPoint("TOPRIGHT", -4, -4)
    cardLayout.title = cardLayout:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    cardLayout.title:SetPoint("TOPLEFT", 8, -8); cardLayout.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
    cardLayout.title:SetJustifyH("LEFT")
    if cardLayout.title.SetWordWrap then cardLayout.title:SetWordWrap(false) end
    cardLayout.kind = cardLayout:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"); cardLayout.kind:SetTextColor(0.78, 0.85, 0.91)
    cardLayout.kind:SetPoint("TOPLEFT", cardLayout.title, "BOTTOMLEFT", 0, -2)

    -- 1-click Boss Action Strip directly below header
    local actStrip = CreateFrame("Frame", nil, cardLayout)
    actStrip:SetPoint("TOPLEFT", 6, -42)
    actStrip:SetSize(CARD_W - 12, 22)
    local function cardActTip(btn, getTxt)
        btn:HookScript("OnEnter", function(self)
            local txt = type(getTxt) == "function" and getTxt() or getTxt
            if txt and txt ~= "" and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(txt, 0.93, 0.96, 0.97, 1, true)
                GameTooltip:Show()
            end
        end)
        btn:HookScript("OnLeave", GameTooltip_Hide)
    end
    local function stepCardDelta(delta)
        local dCur = unitState.viewed or unitState.current
        if not (dCur and type(dCur.steps) == "table" and #dCur.steps > 0) then return end
        local n = #dCur.steps
        local idx = unitState.selected or 1
        for _ = 1, n do
            idx = ((idx - 1 + delta) % n) + 1
            if dCur.steps[idx] and dCur.steps[idx].kind ~= "fork" then break end
        end
        unitState.selected, unitState.cardTrash = idx, nil
        local pageKey, pos = DungeonRouteWindow.stepShown(dCur, idx)
        DungeonRouteWindow.focusMapPosition(dCur, pageKey, pos)
        ns.RefreshMap()
        if ns.RefreshHUD then ns.RefreshHUD() end
    end
    local actPrev = DungeonRouteWindow.createStyledButton(actStrip, "◀", 22, nil, function() stepCardDelta(-1) end)
    actPrev:SetPoint("LEFT", 0, 0); actPrev:SetHeight(20)
    local actNext = DungeonRouteWindow.createStyledButton(actStrip, "▶", 22, nil, function() stepCardDelta(1) end)
    actNext:SetPoint("LEFT", actPrev, "RIGHT", 2, 0); actNext:SetHeight(20)
    local actDone = DungeonRouteWindow.createStyledButton(actStrip, rawget(L, "BOSS_ACT_DONE") or "Done", 50, nil, function()
        local dCur = unitState.viewed or unitState.current
        local idx = unitState.selected
        if dCur and idx and ns.SetRouteStepCompleted and ns.IsRouteStepCompleted then
            ns.SetRouteStepCompleted(dCur, idx, not ns.IsRouteStepCompleted(dCur, idx))
            ns.RefreshMap()
            if ns.RefreshHUD then ns.RefreshHUD() end
        end
    end)
    actDone:SetPoint("LEFT", actNext, "RIGHT", 2, 0); actDone:SetHeight(20)
    local actShare = DungeonRouteWindow.createStyledButton(actStrip, rawget(L, "BOSS_ACT_SHARE") or "Share", 44, nil, function()
        if ns.BroadcastCurrentStepToChat then ns.BroadcastCurrentStepToChat() end
    end)
    actShare:SetPoint("LEFT", actDone, "RIGHT", 2, 0); actShare:SetHeight(20)
    local actBoard = DungeonRouteWindow.createStyledButton(actStrip, rawget(L, "BOSS_ACT_BOARD") or "Board", 56, nil, function()
        local rtv = ns.RaidTacticsView
        local dCur = unitState.viewed or unitState.current
        local idx = unitState.selected
        local stp = dCur and idx and dCur.steps and dCur.steps[idx] or nil
        if rtv and type(rtv.Toggle) == "function" and dCur and stp then
            rtv.Toggle(dCur.key, stp.id)
        end
    end)
    actBoard:SetPoint("LEFT", actShare, "RIGHT", 2, 0); actBoard:SetHeight(20)
    local actPin = DungeonRouteWindow.createStyledButton(actStrip, rawget(L, "BOSS_ACT_PIN") or "Pin", 40, nil, function(_, button)
        local dCur = unitState.viewed or unitState.current
        local idx = unitState.selected
        if not dCur then return end
        if button == "RightButton" or not idx then
            if ns.EntranceActive and ns.EntranceActive() then
                if ns.StopEntrance then ns.StopEntrance() end
            elseif ns.StartEntrance then
                ns.StartEntrance(dCur)
            end
        else
            local pageKey, pos = DungeonRouteWindow.stepShown(dCur, idx)
            if pos then
                DungeonRouteWindow.focusMapPosition(dCur, pageKey, pos)
                ns.RefreshMap()
            elseif ns.StartEntrance then
                ns.StartEntrance(dCur)
            end
        end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end)
    actPin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    actPin:SetPoint("LEFT", actBoard, "RIGHT", 2, 0); actPin:SetHeight(20)
    cardActTip(actPrev, function() return rawget(L, "HUD_PREV_TIP") or "Previous step" end)
    cardActTip(actNext, function() return rawget(L, "HUD_NEXT_TIP") or "Next step" end)
    cardActTip(actDone, function() return rawget(L, "BOSS_ACT_DONE_TIP") or "Toggle completed state" end)
    cardActTip(actShare, function() return rawget(L, "BOSS_ACT_SHARE_TIP") or "Share boss/step to chat" end)
    cardActTip(actBoard, function() return rawget(L, "BOSS_ACT_BOARD_TIP") or "Open Tactics Board" end)
    cardActTip(actPin, function() return rawget(L, "BOSS_ACT_PIN_TIP") or "Left-click: pin · Right-click: entrance arrow" end)
    actStrip.prevBtn, actStrip.nextBtn, actStrip.doneBtn = actPrev, actNext, actDone
    actStrip.shareBtn, actStrip.boardBtn, actStrip.pinBtn = actShare, actBoard, actPin
    cardLayout.actionStrip = actStrip

    local mbg = cardLayout:CreateTexture(nil, "BACKGROUND", nil, 1)
    mbg:SetPoint("TOPLEFT", 6, -68); mbg:SetPoint("TOPRIGHT", -6, -68); mbg:SetHeight(MODEL_H)
    mbg:SetColorTexture(0, 0, 0, 0.45)
    cardLayout.mbg = mbg
    local matchRef = CreateFrame("PlayerModel", nil, cardLayout)
    matchRef:SetPoint("TOPLEFT", 6, -68)
    matchRef:SetSize(CARD_W - 12, MODEL_H)
    matchRef:SetFrameLevel(cardLayout:GetFrameLevel() + 2)
    matchRef:EnableMouse(true)
    if matchRef.EnableMouseWheel then matchRef:EnableMouseWheel(true) end
    if matchRef.SetKeepModelOnHide then pcall(matchRef.SetKeepModelOnHide, matchRef, false) end
    pcall(matchRef.SetScript, matchRef, "OnModelLoaded", function(self)
        if self.request and self.routeActive then
            self.request.loaded = true
            applyModelView(self)
        end
    end)
    matchRef:SetScript("OnMouseDown", function(self, button)
        if button == "RightButton" then
            self:SetScript("OnUpdate", nil)
            self.rot, self.zoom = 0.42, FIT_DISTANCE
            applyModelView(self)
        elseif button == "LeftButton" then
            self.dragX = GetCursorPosition()
            self:SetScript("OnUpdate", DungeonRouteWindow.resolveModelRotate)
        end
    end)
    matchRef:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    matchRef:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    matchRef:SetScript("OnMouseWheel", function(self, delta)
        self.zoom = math.max(0.45, math.min(2.5, (self.zoom or FIT_DISTANCE) - delta * 0.12))
        applyModelView(self)
    end)
    matchRef:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(L.MODEL_HINT, 1, 1, 1, 1, true); GameTooltip:Show()
    end)
    matchRef:SetScript("OnLeave", GameTooltip_Hide)
    cardLayout.model = matchRef
    cardLayout.noModel = cardLayout:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    cardLayout.noModel:SetPoint("CENTER", mbg, "CENTER")
    ns.GetLocalizedEntryField(cardLayout.noModel, "NO_MODEL")

    cardLayout.navInfo = cardLayout:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    cardLayout.navInfo:SetPoint("TOPLEFT", mbg, "BOTTOMLEFT", 2, -5)
    cardLayout.navInfo:SetPoint("TOPRIGHT", mbg, "BOTTOMRIGHT", -2, -5)
    cardLayout.navInfo:SetJustifyH("LEFT")
    if cardLayout.navInfo.SetWordWrap then cardLayout.navInfo:SetWordWrap(true) end
    cardLayout.navInfo:Hide()

    local tabW = math.floor((CARD_W - 20) * 0.5)
    cardLayout.tabLoot = DungeonRouteWindow.createStyledButton(cardLayout, L.CARD_TAB_LOOT or L.LOOT, tabW, nil, function()
        if unitState.cardTab ~= "loot" then
            unitState.cardTab = "loot"
            if cardLayout.scroll and cardLayout.scroll.SetVerticalScroll then cardLayout.scroll:SetVerticalScroll(0) end
            if unitState.viewed then plotCard(unitState.viewed) end
        end
    end)
    cardLayout.tabLoot:SetHeight(20)
    cardLayout.tabSpells = DungeonRouteWindow.createStyledButton(cardLayout, L.CARD_TAB_SPELLS or "Abilities", tabW, nil, function()
        if unitState.cardTab ~= "spells" then
            unitState.cardTab = "spells"
            if cardLayout.scroll and cardLayout.scroll.SetVerticalScroll then cardLayout.scroll:SetVerticalScroll(0) end
            if unitState.viewed then plotCard(unitState.viewed) end
        end
    end)
    cardLayout.tabSpells:SetHeight(20)
    cardLayout.tabTactic = DungeonRouteWindow.createStyledButton(cardLayout, L.CARD_TAB_TACTIC or "Diagram", tabW, nil, function()
        if unitState.cardTab ~= "tactic" then
            unitState.cardTab = "tactic"
            if cardLayout.scroll and cardLayout.scroll.SetVerticalScroll then cardLayout.scroll:SetVerticalScroll(0) end
            if unitState.viewed then plotCard(unitState.viewed) end
        end
    end)
    cardLayout.tabTactic:SetHeight(20)
    cardLayout.tabLoot:Hide()
    cardLayout.tabSpells:Hide()
    cardLayout.tabTactic:Hide()

    cardLayout.lootLabel = cardLayout:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    cardLayout.lootLabel:SetPoint("TOPLEFT", mbg, "BOTTOMLEFT", 2, -8)

    cardLayout.scroll = CreateFrame("ScrollFrame", nil, cardLayout, "UIPanelScrollFrameTemplate")
    cardLayout.content = CreateFrame("Frame", nil, cardLayout.scroll)
    cardLayout.content:SetSize(CARD_W - 40, 10)
    cardLayout.scroll:SetScrollChild(cardLayout.content)

    cardLayout.tacticText = cardLayout.content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    cardLayout.tacticText:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 2, -2)
    cardLayout.tacticText:SetWidth(CARD_W - 44)
    cardLayout.tacticText:SetJustifyH("LEFT")
    if cardLayout.tacticText.SetWordWrap then cardLayout.tacticText:SetWordWrap(true) end
    cardLayout.tacticText:Hide()
    cardLayout.tacticBlocks = {}
    cardLayout.spellTagSummary = cardLayout.content:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    cardLayout.spellTagSummary:SetJustifyH("LEFT")
    cardLayout.spellTagSummary:SetWidth(CARD_W - 44)
    if cardLayout.spellTagSummary.SetWordWrap then cardLayout.spellTagSummary:SetWordWrap(true) end
    cardLayout.spellTagSummary:Hide()

    local lbVal = CreateFrame("StatusBar", nil, cardLayout)
    lbVal:SetPoint("BOTTOMLEFT", 8, 7); lbVal:SetPoint("BOTTOMRIGHT", -8, 7)
    lbVal:SetHeight(12)
    lbVal:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    lbVal:SetStatusBarColor(0.25, 0.6, 1)
    lbVal:SetMinMaxValues(0, 1)
    local lbg = lbVal:CreateTexture(nil, "BACKGROUND"); lbg:SetAllPoints(); lbg:SetColorTexture(0, 0, 0, 0.6)
    lbVal.text = lbVal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbVal.text:SetPoint("CENTER")
    lbVal:Hide()
    cardLayout.loadBar = lbVal
    cardLayout.more = cardLayout.content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    cardLayout.more:SetJustifyH("LEFT")
    cardLayout:SetScript("OnShow", function() cardLayout.modelFor = nil end)
    cardLayout:SetScript("OnHide", function()
        cardLayout.modelFor = nil
        if cardLayout.model then
            cardLayout.model.routeActive = nil
            cardLayout.model.request = nil
        end
    end)
    cardLayout:Hide()
end

function anchorCard()
    cardLayout:ClearAllPoints()
    local right = ns.CoerceSafeNumber(ns.UnwrapSafeValue(containerFrame.GetRight, containerFrame)) or 0
    local screen = (UIParent and ns.CoerceSafeNumber(ns.UnwrapSafeValue(UIParent.GetRight, UIParent))) or (GetScreenWidth and ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetScreenWidth))) or 1e6
    local cScale = ns.CoerceSafeNumber(ns.UnwrapSafeValue(containerFrame.GetEffectiveScale, containerFrame)) or 1
    local uScale = (UIParent and ns.CoerceSafeNumber(ns.UnwrapSafeValue(UIParent.GetEffectiveScale, UIParent))) or cScale
    if (right + CARD_W + 4) * cScale > screen * uScale then
        cardLayout:SetPoint("TOPRIGHT", containerFrame, "TOPLEFT", -2, 0)
    else
        cardLayout:SetPoint("TOPLEFT", containerFrame, "TOPRIGHT", 2, 0)
    end
    cardLayout:SetHeight(DungeonRouteWindow.getSafeFrameHeight(containerFrame, 480))
    if DungeonRouteWindow.syncCardScrollBar then DungeonRouteWindow.syncCardScrollBar() end
end

function DungeonRouteWindow.syncCardScrollBar()
    if not (cardLayout and cardLayout.scroll and cardLayout.content) then return end
    local scroll = cardLayout.scroll
    if scroll.UpdateScrollChildRect then pcall(scroll.UpdateScrollChildRect, scroll) end
    local sb = type(scroll) == "table" and rawget(scroll, "ScrollBar") or nil
    if type(sb) ~= "table" and type(sb) ~= "userdata" then
        local maybeSb = scroll.ScrollBar
        if type(maybeSb) == "table" or type(maybeSb) == "userdata" then sb = maybeSb end
    end
    local contentH = DungeonRouteWindow.getSafeFrameHeight(cardLayout.content, 0)
    local viewH = DungeonRouteWindow.getSafeFrameHeight(scroll, 0)
    if viewH <= 0 then
        local cardH = DungeonRouteWindow.getSafeFrameHeight(cardLayout, 420)
        viewH = math.max(80, cardH - (unitState.cardTrash and 72 or 260))
    end
    local needScroll = contentH > (viewH + 2)
    if sb and sb.SetShown then sb:SetShown(needScroll) end
    if not needScroll and scroll.SetVerticalScroll then
        scroll:SetVerticalScroll(0)
    end
end

function DungeonRouteWindow.anchorCardNavBelow()
    if not (cardLayout and cardLayout.mbg) then return end
    if unitState.cardTrash then return end
    local navShown = cardLayout.navInfo and cardLayout.navInfo:IsShown() and (cardLayout._lastNavText or "") ~= ""
    local navAnchor = navShown and cardLayout.navInfo or cardLayout.mbg
    if cardLayout._showTabs and cardLayout.tabLoot then
        cardLayout.tabLoot:ClearAllPoints()
        cardLayout.tabLoot:SetPoint("TOPLEFT", navAnchor, "BOTTOMLEFT", 0, -6)
    elseif cardLayout.lootLabel and cardLayout.lootLabel:IsShown() then
        cardLayout.lootLabel:ClearAllPoints()
        cardLayout.lootLabel:SetPoint("TOPLEFT", navAnchor, "BOTTOMLEFT", 2, -8)
    end
    DungeonRouteWindow.syncCardScrollBar()
end

local function hasModelLoadedData(m, prevFileID, prevDisplayID)
    if not m then return false end
    if m.GetModelFileID then
        local ok, fid = pcall(m.GetModelFileID, m)
        if ok and type(fid) == "number" and fid > 0 and fid ~= prevFileID then return true end
    end
    if m.GetDisplayInfo then
        local ok, did = pcall(m.GetDisplayInfo, m)
        if ok and type(did) == "number" and did > 0 and did ~= prevDisplayID then return true end
    end
    return false
end

function DungeonRouteWindow.assignCardModel(step, d)
    local matchRef = cardLayout.model
    local modelKey = (d and d.key or "?") .. ":" .. tostring(step and step.id or "?")
    if cardLayout.modelFor == modelKey then return end
    cardLayout.modelFor = modelKey

    local candidates = {}
    local displayID = tonumber(step and step.model)
    if displayID and displayID > 0 then
        candidates[#candidates + 1] = { method = "SetDisplayInfo", id = displayID }
    end
    for _, npcID in ipairs(resolveStepCreatureIDs(d, step)) do
        candidates[#candidates + 1] = { method = "SetCreature", id = npcID }
    end

    matchRef:SetScript("OnUpdate", nil)
    matchRef.rot, matchRef.zoom = 0.42, FIT_DISTANCE

    if #candidates == 0 then
        matchRef.routeActive, matchRef.request = nil, nil
        DungeonRouteWindow.resolveModelCall(matchRef, "ClearModel")
        matchRef:Hide()
        cardLayout.noModel:Show()
        return
    end

    local function tryCandidate(idx)
        local cand = candidates[idx]
        if not cand then
            matchRef.routeActive, matchRef.request = nil, nil
            DungeonRouteWindow.resolveModelCall(matchRef, "ClearModel")
            matchRef:Hide()
            cardLayout.noModel:Show()
            return false
        end
        local fn = matchRef[cand.method]
        if not fn then return tryCandidate(idx + 1) end
        local ticket = {}
        matchRef.request = ticket
        matchRef.routeActive = true
        cardLayout.noModel:Hide()
        matchRef:Show()
        DungeonRouteWindow.resolveModelCall(matchRef, "ClearModel")
        local okF, prevFile = pcall(matchRef.GetModelFileID or function() end, matchRef)
        local okD, prevDisp = pcall(matchRef.GetDisplayInfo or function() end, matchRef)
        prevFile = okF and type(prevFile) == "number" and prevFile or nil
        prevDisp = okD and type(prevDisp) == "number" and prevDisp or nil
        local ok, res = pcall(fn, matchRef, cand.id)
        if not ok or res == false then
            matchRef.request = nil
            return tryCandidate(idx + 1)
        end
        local function captureLoadedDisplay()
            if cand.method == "SetCreature" and matchRef.GetDisplayInfo then
                local okG, gotDid = pcall(matchRef.GetDisplayInfo, matchRef)
                gotDid = okG and tonumber(gotDid) or 0
                if gotDid > 0 and gotDid ~= prevDisp then
                    if DungeonRouteWindow.cacheStepDisplayID(cand.id, gotDid, step) and ns.RefreshMap then
                        ns.RefreshMap(true)
                    end
                end
            end
        end
        if hasModelLoadedData(matchRef, prevFile, prevDisp) then
            ticket.loaded = true
            captureLoadedDisplay()
        end
        applyModelView(matchRef)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.05, function()
                if matchRef.request == ticket and matchRef.routeActive then
                    if hasModelLoadedData(matchRef, prevFile, prevDisp) then
                        ticket.loaded = true
                        captureLoadedDisplay()
                    end
                    applyModelView(matchRef)
                end
            end)
            C_Timer.After(0.95, function()
                if matchRef.request ~= ticket or not matchRef.routeActive then return end
                if ticket.loaded or hasModelLoadedData(matchRef, prevFile, prevDisp) then
                    ticket.loaded = true
                    captureLoadedDisplay()
                    applyModelView(matchRef)
                    return
                end
                tryCandidate(idx + 1)
            end)
        end
        return true
    end

    tryCandidate(1)
end

function DungeonRouteWindow.filterExistingLoot(loot)
    if not loot then return loot end
    local out
    for i, item in ipairs(loot) do
        local ok = not ns.IsItemInGame or ns.IsItemInGame(item)
        if not ok and not out then
            out = {}
            for j = 1, i - 1 do out[#out + 1] = loot[j] end
        elseif ok and out then
            out[#out + 1] = item
        end
    end
    return out or loot
end

function DungeonRouteWindow.visibleStepLoot(step)
    local loot = DungeonRouteWindow.filterExistingLoot(step and step.loot)
    if not loot then return loot end
    local visible = loot
    if step and step.lootFactions then
        local faction = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitFactionGroup, "player"))
        if faction then
            visible = {}
            for _, item in ipairs(loot) do
                local requiredFaction = step.lootFactions[item]
                if not requiredFaction or requiredFaction == faction then visible[#visible + 1] = item end
            end
        end
    end
    if ns.ForeverCompanion and ns.ForeverCompanion.lootFilter ~= "all" then
        return ns.ForeverCompanion.FilterLoot(visible)
    end
    return visible
end

function DungeonRouteWindow.refreshCardNavInfo(d)
    if not (cardLayout and cardLayout.navInfo and cardLayout:IsShown()) then return end
    if unitState.cardTrash then return end
    d = d or unitState.viewed
    local index = unitState.selected
    if not (d and index and d == unitState.current and d.steps and d.steps[index]) then return end
    local now = (ns.CoerceSafeNumber and ns.UnwrapSafeValue and ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime))) or 0
    if now > 0 and cardLayout._lastNavAt and (now - cardLayout._lastNavAt) < 0.4 then return end
    cardLayout._lastNavAt = now
    local navLines = nil
    if ns.PlayerLocation and ns.PlayerLocation.GetBossNavInfo and ns.PlayerLocation.FormatNavSummary then
        local _, navSummary = ns.PlayerLocation.GetBossNavInfo(d, index)
        if navSummary then
            local navHead, navWarns = ns.PlayerLocation.FormatNavSummary(navSummary)
            local buf = {}
            if navHead then buf[#buf + 1] = navHead end
            if navWarns then
                for _, wl in ipairs(navWarns) do buf[#buf + 1] = wl end
            end
            if #buf > 0 then navLines = table.concat(buf, "\n") end
        end
    end
    if navLines then
        if navLines ~= cardLayout._lastNavText or not cardLayout.navInfo:IsShown() then
            cardLayout._lastNavText = navLines
            if cardLayout.navInfo.SetHeight then cardLayout.navInfo:SetHeight(0) end
            cardLayout.navInfo:SetText(navLines)
            cardLayout.navInfo:Show()
            DungeonRouteWindow.anchorCardNavBelow()
        end
    elseif cardLayout._lastNavText ~= nil or cardLayout.navInfo:IsShown() then
        cardLayout._lastNavText = nil
        cardLayout.navInfo:SetText("")
        cardLayout.navInfo:Hide()
        DungeonRouteWindow.anchorCardNavBelow()
    end
end

function plotCard(d)
    local index = unitState.selected
    local step = index and d.steps[index]
    local radioOptionGroup = unitState.cardTrash and d.trashGroups and d.trashGroups[unitState.cardTrash]
    if unitState.cardTrash and not radioOptionGroup then unitState.cardTrash = nil end
    local stepCreatures = step and resolveStepCreatureIDs(d, step) or nil
    local bossSpells = (not radioOptionGroup and step and ns.GetBossSpells) and ns.GetBossSpells(d.key, step.id) or nil
    local raidPhases = (not radioOptionGroup and step and ns.GetRaidTactic) and ns.GetRaidTactic(d.key, step.id) or nil
    local hasRaidTactic = (raidPhases ~= nil and #raidPhases > 0)
    local hasSpellsOrTactic = (not radioOptionGroup and step) and ((bossSpells and #bossSpells > 0) or hasRaidTactic or (DungeonRouteWindow.resolveStepTactic and DungeonRouteWindow.resolveStepTactic(d, step) ~= nil)) or false
    if not radioOptionGroup and (not step or not (step.model or (stepCreatures and #stepCreatures > 0) or (step.loot and #step.loot > 0) or hasSpellsOrTactic)) then
        cardLayout:Hide(); cardLayout.modelFor = nil
        return
    end
    cardLayout:Show()
    anchorCard()
    local ids
    local showTabs = false
    if radioOptionGroup then
        local gLoot = DungeonRouteWindow.filterExistingLoot(radioOptionGroup.loot) or {}
        cardLayout.title:SetText(translationHelper(radioOptionGroup.name))
        cardLayout.kind:SetText(radioOptionGroup.trash and L.TRASH_ALL or (radioOptionGroup.source and L.LOOT or L.TRASH_NAMED))
        cardLayout.mbg:Hide(); cardLayout.model.routeActive = nil; cardLayout.model.request = nil; cardLayout.model:Hide(); cardLayout.noModel:Hide(); cardLayout.modelFor = nil
        if cardLayout.actionStrip then cardLayout.actionStrip:Hide() end
        if cardLayout.navInfo then cardLayout.navInfo:SetText(""); cardLayout.navInfo:Hide() end
        cardLayout._lastNavText = nil
        cardLayout._showTabs = false
        if cardLayout.tabLoot then cardLayout.tabLoot:Hide() end
        if cardLayout.tabSpells then cardLayout.tabSpells:Hide() end
        if cardLayout.tabTactic then cardLayout.tabTactic:Hide() end
        if ns.RaidTacticsView and ns.RaidTacticsView.HideCardPanel then ns.RaidTacticsView.HideCardPanel(cardLayout.content) end
        cardLayout.lootLabel:Show()
        cardLayout.lootLabel:ClearAllPoints(); cardLayout.lootLabel:SetPoint("TOPLEFT", 10, -44)
        cardLayout.lootLabel:SetText(L.LOOT .. (" (%d)"):format(#gLoot))
        ids = gLoot
    else
        cardLayout.title:SetText(ns.ResolveRouteStepDisplayTitle(d, index))
        local kind = L["KIND_" .. step.kind] or step.kind
        if step.optional then kind = kind .. " · " .. L.OPTIONAL end
        cardLayout.kind:SetText(kind)
        if cardLayout.actionStrip then
            local as = cardLayout.actionStrip
            as:Show()
            local isDone = ns.IsRouteStepCompleted and ns.IsRouteStepCompleted(d, index) or false
            as.doneBtn:SetText(isDone and ("↩ " .. (rawget(L, "BOSS_ACT_UNDONE") or "Undo")) or ("✓ " .. (rawget(L, "BOSS_ACT_DONE") or "Done")))
            if as.doneBtn.SetBackdropBorderColor then
                if isDone then
                    as.doneBtn:SetBackdropBorderColor(0.32, 0.86, 0.56, 0.96)
                else
                    as.doneBtn:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
                end
            end
            as.shareBtn:SetText(rawget(L, "BOSS_ACT_SHARE") or "Share")
            as.boardBtn:SetText(rawget(L, "BOSS_ACT_BOARD") or "Board")
            local canBoard = hasRaidTactic and ns.RaidTacticsView and type(ns.RaidTacticsView.Toggle) == "function"
            if as.boardBtn.SetEnabled then as.boardBtn:SetEnabled(canBoard and true or false) end
            as.boardBtn:SetAlpha(canBoard and 1 or 0.42)
            as.pinBtn:SetText(rawget(L, "BOSS_ACT_PIN") or "Pin")
        end
        cardLayout.mbg:Show()
        DungeonRouteWindow.assignCardModel(step, d)
        ids = DungeonRouteWindow.visibleStepLoot(step) or {}

        -- Dynamic pathfinding distance & hazard banner for clicked boss
        local navAnchor = cardLayout.mbg
        local navLines = nil
        if ns.PlayerLocation and ns.PlayerLocation.GetBossNavInfo and ns.PlayerLocation.FormatNavSummary then
            local _, navSummary = ns.PlayerLocation.GetBossNavInfo(d, index)
            if navSummary then
                local navHead, navWarns = ns.PlayerLocation.FormatNavSummary(navSummary)
                local buf = {}
                if navHead then buf[#buf + 1] = navHead end
                if navWarns then
                    for _, wl in ipairs(navWarns) do buf[#buf + 1] = wl end
                end
                if #buf > 0 then navLines = table.concat(buf, "\n") end
            end
        end
        if cardLayout.navInfo then
            if navLines then
                if cardLayout.navInfo.SetHeight then cardLayout.navInfo:SetHeight(0) end
                cardLayout.navInfo:SetText(navLines)
                cardLayout.navInfo:Show()
                navAnchor = cardLayout.navInfo
            else
                cardLayout.navInfo:SetText("")
                cardLayout.navInfo:Hide()
            end
            cardLayout._lastNavText = navLines
            cardLayout._lastNavAt = (ns.CoerceSafeNumber and ns.UnwrapSafeValue and ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime))) or 0
        end

        if not hasRaidTactic and unitState.cardTab == "tactic" then
            unitState.cardTab = "loot"
        end
        showTabs = (step.kind == "boss" or hasSpellsOrTactic) and (cardLayout.tabLoot ~= nil and cardLayout.tabSpells ~= nil)
        cardLayout._showTabs = showTabs
        if showTabs then
            local spCount = bossSpells and #bossSpells or 0
            local tab = (unitState.cardTab == "tactic" and hasRaidTactic) and "tactic"
                or (unitState.cardTab == "spells" and "spells" or "loot")
            local nTabs = (hasRaidTactic and cardLayout.tabTactic) and 3 or 2
            local totalW = CARD_W - 16 - (nTabs - 1) * 4
            local lblLoot = (L.CARD_TAB_LOOT or L.LOOT) .. (#ids > 0 and (" (%d)"):format(#ids) or "")
            local lblSpells = (L.CARD_TAB_SPELLS or "Abilities") .. (spCount > 0 and (" (%d)"):format(spCount) or "")
            local lblTactic = L.CARD_TAB_TACTIC or "Diagram"

            local function measureTabW(btnObj, txt)
                local fs = btnObj and (btnObj.label or (btnObj.GetFontString and btnObj:GetFontString()))
                if fs then
                    if fs.SetWordWrap then fs:SetWordWrap(false) end
                    if fs.SetWidth then fs:SetWidth(0) end
                    fs:SetText(txt)
                    local sw = DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(fs, 0)
                        or ((fs.GetStringWidth and fs:GetStringWidth()) or 0)
                    if sw and sw > 0 then return math.ceil(sw) + 12 end
                end
                return math.max(48, #txt * 6 + 12)
            end

            local tabBtns = nTabs == 3
                and { cardLayout.tabLoot, cardLayout.tabSpells, cardLayout.tabTactic }
                or { cardLayout.tabLoot, cardLayout.tabSpells }
            local tabLbls = nTabs == 3 and { lblLoot, lblSpells, lblTactic } or { lblLoot, lblSpells }
            local wants, sumWant = {}, 0
            for ti = 1, nTabs do
                local wv = math.max(46, measureTabW(tabBtns[ti], tabLbls[ti]))
                wants[ti] = wv
                sumWant = sumWant + wv
            end
            local widths, usedW = {}, 0
            for ti = 1, nTabs do
                if ti < nTabs then
                    local alloc = math.max(46, math.floor(totalW * wants[ti] / math.max(1, sumWant) + 0.5))
                    local maxAllow = totalW - usedW - 46 * (nTabs - ti)
                    if alloc > maxAllow then alloc = maxAllow end
                    widths[ti] = alloc
                    usedW = usedW + alloc
                else
                    widths[ti] = math.max(46, totalW - usedW)
                end
            end

            cardLayout.tabLoot:SetWidth(widths[1])
            cardLayout.tabSpells:SetWidth(widths[2])
            cardLayout.tabLoot:ClearAllPoints()
            cardLayout.tabLoot:SetPoint("TOPLEFT", navAnchor, "BOTTOMLEFT", 0, -6)
            cardLayout.tabSpells:ClearAllPoints()
            cardLayout.tabSpells:SetPoint("LEFT", cardLayout.tabLoot, "RIGHT", 4, 0)
            cardLayout.tabLoot:SetText(lblLoot)
            cardLayout.tabSpells:SetText(lblSpells)
            cardLayout.tabLoot:SetAlpha(tab == "loot" and 1 or 0.62)
            cardLayout.tabSpells:SetAlpha(tab == "spells" and 1 or 0.62)
            if ns.Skin and ns.Skin.Select then
                ns.Skin.Select(cardLayout.tabLoot, tab == "loot")
                ns.Skin.Select(cardLayout.tabSpells, tab == "spells")
            end
            cardLayout.tabLoot:Show()
            cardLayout.tabSpells:Show()
            if cardLayout.tabTactic then
                if nTabs == 3 then
                    cardLayout.tabTactic:SetWidth(widths[3])
                    cardLayout.tabTactic:ClearAllPoints()
                    cardLayout.tabTactic:SetPoint("LEFT", cardLayout.tabSpells, "RIGHT", 4, 0)
                    cardLayout.tabTactic:SetText(lblTactic)
                    cardLayout.tabTactic:SetAlpha(tab == "tactic" and 1 or 0.62)
                    if ns.Skin and ns.Skin.Select then ns.Skin.Select(cardLayout.tabTactic, tab == "tactic") end
                    cardLayout.tabTactic:Show()
                else
                    cardLayout.tabTactic:Hide()
                end
            end
            cardLayout.lootLabel:Hide()
        else
            if cardLayout.tabLoot then cardLayout.tabLoot:Hide() end
            if cardLayout.tabSpells then cardLayout.tabSpells:Hide() end
            if cardLayout.tabTactic then cardLayout.tabTactic:Hide() end
            cardLayout.lootLabel:Show()
            cardLayout.lootLabel:ClearAllPoints(); cardLayout.lootLabel:SetPoint("TOPLEFT", navAnchor, "BOTTOMLEFT", 2, -8)
            cardLayout.lootLabel:SetText(L.LOOT .. (#ids > 0 and (" (%d)"):format(#ids) or ""))
        end
    end

    local activeTab = (showTabs and unitState.cardTab == "tactic" and hasRaidTactic) and "tactic"
        or ((showTabs and unitState.cardTab == "spells") and "spells" or "loot")
    local listKey = radioOptionGroup and ("g" .. tostring(radioOptionGroup)) or ("s" .. tostring(step) .. ":" .. activeTab)
    if cardLayout.listKey ~= listKey then
        cardLayout.listKey = listKey
        if cardLayout.scroll.SetVerticalScroll then cardLayout.scroll:SetVerticalScroll(0) end
    end

    if activeTab == "tactic" and ns.RaidTacticsView and ns.RaidTacticsView.RenderCardPanel then
        cardLayout.loadBar:Hide()
        cardLayout.scroll:ClearAllPoints()
        cardLayout.scroll:SetPoint("TOPLEFT", cardLayout.tabLoot, "BOTTOMLEFT", 0, -6)
        cardLayout.scroll:SetPoint("BOTTOMRIGHT", cardLayout, "BOTTOMRIGHT", -28, 8)
        for subIndex = 1, #cardRows do cardRows[subIndex]:Hide() end
        for subIndex = 1, #cardSpellRows do cardSpellRows[subIndex]:Hide() end
        if cardLayout.tacticText then cardLayout.tacticText:Hide() end
        if cardLayout.tacticBlocks then
            for bi = 1, #cardLayout.tacticBlocks do cardLayout.tacticBlocks[bi]:Hide() end
        end
        if cardLayout.spellTagSummary then cardLayout.spellTagSummary:Hide() end
        cardLayout.more:SetText("")
        local totalH = ns.RaidTacticsView.RenderCardPanel(cardLayout.content, d.key, step.id, CARD_W - 40, function()
            if unitState.viewed then plotCard(unitState.viewed) end
        end)
        cardLayout.content:SetHeight(math.max(120, (totalH or 160) + 8))
        DungeonRouteWindow.syncCardScrollBar()
        return
    end
    if ns.RaidTacticsView and ns.RaidTacticsView.HideCardPanel then
        ns.RaidTacticsView.HideCardPanel(cardLayout.content)
    end
    if activeTab ~= "spells" then
        if cardLayout.tacticBlocks then
            for bi = 1, #cardLayout.tacticBlocks do cardLayout.tacticBlocks[bi]:Hide() end
        end
        if cardLayout.spellTagSummary then cardLayout.spellTagSummary:Hide() end
    end

    if activeTab == "spells" then
        cardLayout.loadBar:Hide()
        cardLayout.scroll:ClearAllPoints()
        cardLayout.scroll:SetPoint("TOPLEFT", cardLayout.tabLoot, "BOTTOMLEFT", 0, -6)
        cardLayout.scroll:SetPoint("BOTTOMRIGHT", cardLayout, "BOTTOMRIGHT", -28, 8)
        for subIndex = 1, #cardRows do cardRows[subIndex]:Hide() end
        if cardLayout.tacticText then cardLayout.tacticText:SetText(""); cardLayout.tacticText:Hide() end

        local rowTop = 2
        local tip = translationHelper(step.tip)
        local tac = DungeonRouteWindow.resolveStepTactic and DungeonRouteWindow.resolveStepTactic(d, step, tip)
        local summonHint = ns.ForeverCompanion and ns.ForeverCompanion.GetBossSummonHint and ns.ForeverCompanion.GetBossSummonHint(d.key, step)
        local subBlocks = {}
        if tac and tac ~= "" then
            subBlocks[#subBlocks + 1] = { lbl = rawget(L, "TACTIC_LBL_SUMMARY") or "Tactic", txt = tac, c = { 0.34, 0.85, 0.64 }, hex = "5ce0a8" }
        end
        if tip and tip ~= "" and tip ~= tac then
            subBlocks[#subBlocks + 1] = { lbl = rawget(L, "TACTIC_LBL_TIP") or "Tip", txt = tip, c = { 0.45, 0.72, 0.96 }, hex = "72b8f5" }
        end
        if summonHint and summonHint ~= "" then
            subBlocks[#subBlocks + 1] = { lbl = rawget(L, "TACTIC_LBL_SUMMON") or "Summon", txt = summonHint, c = { 1.00, 0.78, 0.32 }, hex = "ffc852" }
        end
        cardLayout.tacticBlocks = cardLayout.tacticBlocks or {}
        for bi = 1, #cardLayout.tacticBlocks do cardLayout.tacticBlocks[bi]:Hide() end
        local blkW = CARD_W - 44
        for bi, info in ipairs(subBlocks) do
            local blk = cardLayout.tacticBlocks[bi]
            if not blk then
                blk = CreateFrame("Frame", nil, cardLayout.content)
                blk.bg = blk:CreateTexture(nil, "BACKGROUND")
                blk.bg:SetAllPoints()
                blk.bg:SetColorTexture(0.08, 0.11, 0.14, 0.82)
                blk.bar = blk:CreateTexture(nil, "ARTWORK")
                blk.bar:SetPoint("TOPLEFT", 0, 0)
                blk.bar:SetPoint("BOTTOMLEFT", 0, 0)
                blk.bar:SetWidth(2)
                blk.lbl = blk:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                blk.lbl:SetPoint("TOPLEFT", 6, -3)
                blk.lbl:SetJustifyH("LEFT")
                blk.txt = blk:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                blk.txt:SetPoint("TOPLEFT", 6, -16)
                blk.txt:SetJustifyH("LEFT")
                if blk.txt.SetWordWrap then blk.txt:SetWordWrap(true) end
                cardLayout.tacticBlocks[bi] = blk
            end
            blk:ClearAllPoints()
            blk:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 2, -rowTop)
            blk:SetWidth(blkW)
            blk.bar:SetColorTexture(info.c[1], info.c[2], info.c[3], 0.96)
            blk.lbl:SetText("|cff" .. info.hex .. "[" .. info.lbl .. "]|r")
            blk.txt:SetWidth(blkW - 10)
            blk.txt:SetText(info.txt)
            local th = (blk.txt.GetStringHeight and blk.txt:GetStringHeight()) or 0
            if th < 12 then th = math.max(14, math.ceil(#info.txt / 30) * 13) end
            local bh = math.ceil(19 + th + 4)
            blk:SetHeight(bh)
            blk:Show()
            rowTop = rowTop + bh + 4
        end
        if cardLayout.spellTagSummary then
            if bossSpells and #bossSpells > 0 then
                local tagCounts, tagOrder = {}, {}
                for _, sp in ipairs(bossSpells) do
                    local tk = sp.tag or "avoid"
                    if not tagCounts[tk] then
                        tagCounts[tk] = 0
                        tagOrder[#tagOrder + 1] = tk
                    end
                    tagCounts[tk] = tagCounts[tk] + 1
                end
                local tagChips = {}
                for _, tk in ipairs(tagOrder) do
                    local tc = SPELL_TAG_COLOR[tk] or SPELL_TAG_COLOR.avoid
                    local hex = string.format("%02x%02x%02x", math.floor(tc[1] * 255), math.floor(tc[2] * 255), math.floor(tc[3] * 255))
                    tagChips[#tagChips + 1] = ("|cff%s%s %d|r"):format(hex, L["SPELL_TAG_" .. tk] or tk, tagCounts[tk])
                end
                cardLayout.spellTagSummary:ClearAllPoints()
                cardLayout.spellTagSummary:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 4, -rowTop)
                cardLayout.spellTagSummary:SetWidth(blkW - 4)
                cardLayout.spellTagSummary:SetText(table.concat(tagChips, " · "))
                cardLayout.spellTagSummary:Show()
                rowTop = rowTop + 16
            else
                cardLayout.spellTagSummary:SetText("")
                cardLayout.spellTagSummary:Hide()
            end
        end

        local spShown = 0
        for si, sp in ipairs(bossSpells or {}) do
            local row = DungeonRouteWindow.resolveCardSpellRow(si)
            local spName, spIcon, castMs = resolveSpellLiveInfo(sp)
            local tagKey = sp.tag or "avoid"
            local tc = SPELL_TAG_COLOR[tagKey] or SPELL_TAG_COLOR.avoid
            local tagLabel = L["SPELL_TAG_" .. tagKey] or tagKey
            row.spellID = sp.id
            row.spellName = spName
            row.spellTag = tagKey
            row.icon:SetTexture(spIcon)
            row.border:SetColorTexture(tc[1], tc[2], tc[3], 0.92)
            row.name:SetText(spName)
            row.badge:SetText(tagLabel)
            row.badge:SetTextColor(tc[1], tc[2], tc[3])
            local castTxt
            if castMs and castMs > 0 then
                castTxt = (L.SPELL_CAST_SEC or "%.1fs"):format(castMs / 1000)
            else
                castTxt = L.SPELL_INSTANT or "Instant"
            end
            row.sub:SetText(castTxt .. (" · #%d"):format(sp.id))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 0, -rowTop)
            row:Show()
            rowTop = rowTop + 30
            spShown = si
        end
        for subIndex = spShown + 1, #cardSpellRows do cardSpellRows[subIndex]:Hide() end
        cardLayout.more:ClearAllPoints()
        cardLayout.more:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 2, -2 - rowTop)
        cardLayout.more:SetText(spShown == 0 and (L.SPELL_EMPTY or "No spell data recorded.") or "")
        cardLayout.content:SetHeight(rowTop + (spShown == 0 and 20 or 6))
        DungeonRouteWindow.syncCardScrollBar()
        return
    end

    if cardLayout.tacticText then cardLayout.tacticText:Hide() end
    for subIndex = 1, #cardSpellRows do cardSpellRows[subIndex]:Hide() end

    local from = radioOptionGroup and radioOptionGroup.from
    local world = not radioOptionGroup and step and step.lootWorld
    local rowTop = 0
    local settled, grandTotal, missing = ns.ItemProgress(ids)
    local loading = settled < grandTotal
    if loading then
        cardLayout.loadBar:SetMinMaxValues(0, grandTotal)
        cardLayout.loadBar:SetValue(settled)
        cardLayout.loadBar.text:SetText(L.ITEMS_LOADING:format(settled, grandTotal))
        cardLayout.loadBar:Show()

        if not cardLayout.ticking and C_Timer and C_Timer.After then
            cardLayout.ticking = true
            C_Timer.After(1, function() cardLayout.ticking = false; if cardLayout:IsShown() then ns.RefreshMap() end end)
        end
    else
        cardLayout.loadBar:Hide()
    end
    cardLayout.scroll:ClearAllPoints()
    local scrollTopAnchor = showTabs and cardLayout.tabLoot or cardLayout.lootLabel
    cardLayout.scroll:SetPoint("TOPLEFT", scrollTopAnchor, "BOTTOMLEFT", showTabs and 0 or -2, showTabs and -6 or -4)
    cardLayout.scroll:SetPoint("BOTTOMRIGHT", cardLayout, "BOTTOMRIGHT", -28, loading and 24 or 8)

    local shown = 0
    for entryKey, entityID in ipairs(ids) do
        local rowEntry = DungeonRouteWindow.resolveCardRow(entryKey)
        rowEntry.id = entityID
        rowEntry.from = world and world[entityID] and "worldBonus" or (from and from[entityID])
        local rowH = (from or rowEntry.from) and 30 or 21
        local stateEntry = DungeonRouteWindow.resolveSourceText(rowEntry.from)
        local wished = ns.ForeverCompanion and ns.ForeverCompanion.IsWishlisted and ns.ForeverCompanion.IsWishlisted(entityID) or false
        local rightPad = wished and -14 or -2
        rowEntry:SetHeight(rowH)
        rowEntry.name:ClearAllPoints()
        rowEntry.name:SetPoint(stateEntry and "TOPLEFT" or "LEFT", rowEntry.icon, stateEntry and "TOPRIGHT" or "RIGHT", 5, stateEntry and 2 or 0)
        rowEntry.name:SetPoint("RIGHT", rightPad, 0)
        rowEntry.src:ClearAllPoints()
        rowEntry.src:SetPoint("TOPLEFT", rowEntry.name, "BOTTOMLEFT", 0, -1)
        rowEntry.src:SetPoint("RIGHT", rightPad, 0)
        rowEntry.src:SetText(stateEntry or "")
        rowEntry.src:SetShown(stateEntry ~= nil)
        local displayName, _, priorityQueue, iconTex = ns.ItemInfo(entityID)
        rowEntry.icon:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
        DungeonRouteWindow.resolveQualityBorder(rowEntry.border, priorityQueue)
        if rowEntry.wishStar then
            rowEntry.wishStar:SetShown(wished)
            if wished then rowEntry.border:SetColorTexture(0.24, 0.92, 0.45, 0.95) end
        end
        local missingItem = not displayName and ns.ItemState(entityID) == "missing"
        rowEntry.name:SetText(displayName and (ns.QualityHex(priorityQueue) .. displayName .. "|r")
            or ("|cff888888" .. (missingItem and L.ITEM_MISSING or L.LOADING) .. "|r"))
        rowEntry:ClearAllPoints()
        rowEntry:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 0, -rowTop)
        rowTop = rowTop + rowH
        rowEntry:Show()
        shown = entryKey
    end
    for subIndex = shown + 1, #cardRows do cardRows[subIndex]:Hide() end
    cardLayout.more:ClearAllPoints()
    cardLayout.more:SetPoint("TOPLEFT", cardLayout.content, "TOPLEFT", 2, -2 - rowTop)
    local empty = not radioOptionGroup and step and step.lootPending and L.PENDING_LOOT or L.NO_LOOT
    cardLayout.more:SetText(#ids == 0 and empty or (missing > 0 and L.ITEMS_MISSING:format(missing) or ""))
    cardLayout.content:SetHeight(rowTop + ((#ids == 0 or missing > 0) and 18 or 4))
    DungeonRouteWindow.syncCardScrollBar()
end

function DungeonRouteWindow.updateWidgetAnchorPosition(f, sc, p, dx, dy)
    local ax = (p[1] - view[1]) * sc + (dx or 0)
    local ay = -(p[2] - view[2]) * sc + (dy or 0)
    f._ax, f._ay = ax, ay
    f:ClearAllPoints()
    f:SetPoint("CENTER", canvasFrame, "TOPLEFT", ax, ay)
end
function DungeonRouteWindow.inView(p)
    return p and p[1]>=view[1] and p[1]<=view[1]+view[3] and p[2]>=view[2] and p[2]<=view[2]+view[4]
end
do
    local offs = { { 0, 0 } }
    local radii = { 13, 22, 32, 44, 60, 80, 104, 132 }
    for ri = 1, #radii do
        local r = radii[ri]
        for angle = 0, 15 do
            local a = angle * math.pi / 8
            offs[#offs + 1] = { r * math.cos(a), r * math.sin(a) }
        end
    end
    DungeonRouteWindow._spotOffsets = offs
end

function DungeonRouteWindow.resolveMarkerSpot(p, sc, occupied)
    local axVal, ayVal = (p[1]-view[1])*sc, (p[2]-view[2])*sc
    local widgetHelper, headerFrameRef = DungeonRouteWindow.getSafeFrameWidth(canvasFrame, ns.db.mapSize), DungeonRouteWindow.getSafeFrameHeight(canvasFrame, ns.db.mapSize)
    local offs = DungeonRouteWindow._spotOffsets
    local nOcc = #occupied
    for oi = 1, #offs do
        local off = offs[oi]
        local coordX = math.max(8, math.min(widgetHelper - 8, axVal + off[1]))
        local coordY = math.max(8, math.min(headerFrameRef - 8, ayVal + off[2]))
        local ok = true
        for k = 1, nOcc do
            local q = occupied[k]
            local dx, dy = q[1] - coordX, q[2] - coordY
            if dx * dx + dy * dy < 144 then ok = false; break end
        end
        if ok then
            occupied[nOcc + 1] = { coordX, coordY }
            return coordX - axVal, ayVal - coordY
        end
    end
    occupied[nOcc + 1] = { axVal, ayVal }
    return 0, 0
end

function DungeonRouteWindow.resolveMarkerSpotXY(p, sc, occX, occY, nOcc, widgetHelper, headerFrameRef)
    local axVal, ayVal = (p[1] - view[1]) * sc, (p[2] - view[2]) * sc
    local offs = DungeonRouteWindow._spotOffsets
    local maxX, maxY = widgetHelper - 8, headerFrameRef - 8
    for oi = 1, #offs do
        local off = offs[oi]
        local coordX = axVal + off[1]
        if coordX > maxX then coordX = maxX end
        if coordX < 8 then coordX = 8 end
        local coordY = ayVal + off[2]
        if coordY > maxY then coordY = maxY end
        if coordY < 8 then coordY = 8 end
        local ok = true
        for k = 1, nOcc do
            local dx, dy = occX[k] - coordX, occY[k] - coordY
            if dx * dx + dy * dy < 144 then ok = false; break end
        end
        if ok then
            nOcc = nOcc + 1
            occX[nOcc], occY[nOcc] = coordX, coordY
            return coordX - axVal, ayVal - coordY, nOcc
        end
    end
    nOcc = nOcc + 1
    occX[nOcc], occY[nOcc] = axVal, ayVal
    return 0, 0, nOcc
end

function DungeonRouteWindow._labelFits(mctx, nOcc, nLbl, widgetHelper, headerFrameRef, x0, y0, x1, y1)
    if x0 < 0 or y1 > headerFrameRef or (widgetHelper > 0 and x1 > widgetHelper) then return false end
    local lx0, ly0, lx1, ly1 = mctx.lblX0, mctx.lblY0, mctx.lblX1, mctx.lblY1
    for i = 1, nLbl do
        if x0 < lx1[i] and x1 > lx0[i] and y0 < ly1[i] and y1 > ly0[i] then return false end
    end
    local ox, oy = mctx.occX, mctx.occY
    local x0m, x1p, y0m, y1p = x0 - 9, x1 + 9, y0 - 9, y1 + 9
    for i = 1, nOcc do
        local px, py = ox[i], oy[i]
        if px > x0m and px < x1p and py > y0m and py < y1p then return false end
    end
    return true
end

function DungeonRouteWindow.plotMarkers(d, page, nextIndex, sc)
    local entryKey, kaVal = 0, 0
    local greenVal = DungeonRouteWindow.resolveDungeonFloorGeometry(d)

    local hidden = DungeonRouteWindow.hiddenMarks()
    local doorPos = DungeonRouteWindow.entranceOn(greenVal, page.key)
    local showDoor = not hidden.entrance and doorPos and DungeonRouteWindow.inView(doorPos)
    local mctx = DungeonRouteWindow._markCtx
    if not mctx then
        mctx = {
            occX = {}, occY = {},
            linkOccX = {}, linkOccY = {},
            lblX0 = {}, lblY0 = {}, lblX1 = {}, lblY1 = {},
            namedKey = {}, namedX = {}, namedY = {},
            numStr = {},
        }
        DungeonRouteWindow._markCtx = mctx
    end
    local widgetHelper = DungeonRouteWindow.getSafeFrameWidth(canvasFrame, ns.db.mapSize)
    local headerFrameRef = DungeonRouteWindow.getSafeFrameHeight(canvasFrame, ns.db.mapSize)
    local occX, occY = mctx.occX, mctx.occY
    local nOcc = 0
    local v1, v2 = view[1], view[2]
    local geoLinks = greenVal.links
    if not hidden.link and geoLinks then
        for li = 1, #geoLinks do
            local lnVal = geoLinks[li]
            if lnVal.page == page.key and DungeonRouteWindow.inView(lnVal.pos) then
                nOcc = nOcc + 1
                occX[nOcc], occY[nOcc] = (lnVal.pos[1] - v1) * sc, (lnVal.pos[2] - v2) * sc
            end
        end
    end
    if showDoor then
        nOcc = nOcc + 1
        occX[nOcc], occY[nOcc] = (doorPos[1] - v1) * sc, (doorPos[2] - v2) * sc
    end
    local reservedCount = nOcc
    local numStrCache = mctx.numStr
    local steps = d.steps
    for index = 1, #steps do
        local step = steps[index]
        local spage, spos, salt = DungeonRouteWindow.stepOn(d, index, page.key)
        if spos and spage == page.key and DungeonRouteWindow.inView(spos) and ns.IsRouteStepVisibleOnFloor(step)
            and (unitState.selected == index or not hidden[DungeonRouteWindow.resolveCategory(step)]) then
            local done = ns.IsRouteStepCompleted(d, index)
            local categoryKey = DungeonRouteWindow.resolveCategory(step)
            local themeColor = done and CAT.done or CAT[categoryKey]

            if (unitState.selected == index or unitState.targetStep == index) and salt then
                for ai = 1, #salt do
                    local apVal = salt[ai]
                    if DungeonRouteWindow.inView(apVal) then
                        kaVal = kaVal + 1
                        local a = DungeonRouteWindow.resolveAlt(kaVal)
                        a.index = index
                        DungeonRouteWindow.updateWidgetAnchorPosition(a, sc, apVal)
                        a.ring:SetVertexColor(themeColor[1], themeColor[2], themeColor[3], 1)
                        local abn, aic = ns.ResolveBossEncounterOrderIndex(d, index), ns.ResolveStepCategoryIcon(step)
                        local abnStr = ""
                        if abn then
                            abnStr = numStrCache[abn]
                            if not abnStr then abnStr = tostring(abn); numStrCache[abn] = abnStr end
                        end
                        a.text:SetText(abnStr)
                        if not abn and aic then a.icon:SetTexture(aic); a.icon:Show() else a.icon:Hide() end
                        a:Show()
                    end
                end
            end
            entryKey = entryKey + 1
            local matchRef = DungeonRouteWindow.resolveMarker(entryKey)
            matchRef.index = index
            local selected = unitState.selected == index
            local baseLevel = overlay:GetFrameLevel() + (selected and 6 or 4)
            local dx, dy = 0, 0
            if not page.flow then
                dx, dy, nOcc = DungeonRouteWindow.resolveMarkerSpotXY(spos, sc, occX, occY, nOcc, widgetHelper, headerFrameRef)
            end
            if matchRef.SetScale then pcall(matchRef.SetScale, matchRef, 1.0) end
            DungeonRouteWindow.updateWidgetAnchorPosition(matchRef, sc, spos, dx, dy)
            local displaced = dx * dx + dy * dy > 1
            matchRef.leader:SetShown(displaced)
            if displaced then
                local axVal, ayVal = (spos[1] - v1) * sc, -(spos[2] - v2) * sc
                matchRef.leader:SetStartPoint("TOPLEFT", canvasFrame, axVal, ayVal)
                matchRef.leader:SetEndPoint("TOPLEFT", canvasFrame, axVal + dx, ayVal + dy)
            end
            if page.flow then

                matchRef.label:SetWidth(math.max(40, page.colW * sc - 8))
                if matchRef.label.SetWordWrap then matchRef.label:SetWordWrap(true) end
                matchRef.label:SetText(translationHelper(step.name)); matchRef.label:Show()
            else
                matchRef.label:Hide()
            end

            local bnVal, icVal = ns.ResolveBossEncounterOrderIndex(d, index), ns.ResolveStepCategoryIcon(step)
            local bnStr = ""
            if bnVal then
                bnStr = numStrCache[bnVal]
                if not bnStr then bnStr = tostring(bnVal); numStrCache[bnVal] = bnStr end
            end
            local presentBadge = step.quest and not done and step.kind ~= "object" and step.kind ~= "task"
            local usedPortrait, tierSize = DungeonRouteWindow.applyPortraitToMarker(matchRef, d, index, step, MAP_SKULL_SIZE, done, selected)
            local isHover = (not matchRef.IsShown or matchRef:IsShown()) and matchRef.IsMouseOver and matchRef:IsMouseOver() and true or false
            if isHover and usedPortrait then
                matchRef._savedLevel = baseLevel
                matchRef:SetFrameLevel(overlay:GetFrameLevel() + 18)
                if matchRef.SetScale then pcall(matchRef.SetScale, matchRef, 1.18) end
                local ax, ay = rawget(matchRef, "_ax"), rawget(matchRef, "_ay")
                if type(ax) == "number" and type(ay) == "number" then
                    matchRef:ClearAllPoints()
                    matchRef:SetPoint("CENTER", canvasFrame, "TOPLEFT", ax / 1.18, ay / 1.18)
                end
            else
                matchRef._savedLevel = false
                matchRef:SetFrameLevel(baseLevel)
            end
            local members = ns.BossMembers(d, index)
            local numStr = (members and not done) and ("|cffffd460" .. members .. "|r") or bnStr
            if usedPortrait then
                matchRef.mark:Hide()
                matchRef.circle:Hide(); matchRef.text:SetText(""); matchRef.icon:Hide()
                matchRef.ring:Hide()
                matchRef.num:SetText(done and "" or numStr)
                local showNum = (not done) and (numStr ~= "")
                matchRef.num:SetShown(showNum)
                if matchRef.numBg then
                    matchRef.numBg:SetShown(showNum)
                    if showNum then
                        local pillSz = (#bnStr >= 2 or (members and #members >= 2)) and 16 or 14
                        matchRef.numBg:SetSize(pillSz, pillSz)
                    end
                end
                matchRef.badge:Hide(); matchRef.badgeText:Hide()
                matchRef.questMark:SetShown(presentBadge and DungeonRouteWindow.setMarkAtlas(matchRef.questMark, QUEST_BADGE_ATLAS))
                matchRef.glow:SetSize(tierSize + 10, tierSize + 10)
                if matchRef.checkBg then matchRef.checkBg:SetShown(done) end
                matchRef.check:SetShown(done and (usedPortrait or step.kind ~= "boss"))
                if matchRef.doneX then matchRef.doneX:SetShown((not usedPortrait) and done and step.kind == "boss") end
            else
                if matchRef.numBg then matchRef.numBg:Hide() end
                if matchRef.checkBg then matchRef.checkBg:Hide() end
                local markAtlas = DungeonRouteWindow.markAtlasFor(step)
                local useAtlas = DungeonRouteWindow.setMarkAtlas(matchRef.mark, markAtlas)
                if useAtlas then
                    local markSize = SKULL_COLOR[markAtlas] and tierSize or math.max(MAP_MARK_SIZE, math.floor(tierSize * 0.88 + 0.5))
                    matchRef:SetSize(markSize, markSize)
                    matchRef.mark:SetSize(markSize, markSize); matchRef.back:SetSize(markSize, markSize)
                    matchRef.ring:SetSize(markSize + 3.5, markSize + 3.5)
                    matchRef.glow:SetSize(markSize + 7, markSize + 7)

                    matchRef.mark:SetDesaturated(done and true or false)
                    if done then matchRef.mark:SetVertexColor(0.6, 0.6, 0.6, 1) end
                    matchRef.mark:SetAlpha((done or step.optional) and 0.6 or 1)
                    matchRef.mark:Show(); matchRef.back:Show()
                    matchRef.circle:Hide(); matchRef.text:SetText(""); matchRef.icon:Hide()
                    matchRef.ring:SetShown(selected)
                    matchRef.ring:SetVertexColor(1, 0.82, 0.25, 0.95)
                    matchRef.num:SetText(numStr); matchRef.num:SetShown(numStr ~= "")
                    matchRef.badge:Hide(); matchRef.badgeText:Hide()
                    matchRef.questMark:SetShown(presentBadge and DungeonRouteWindow.setMarkAtlas(matchRef.questMark, QUEST_BADGE_ATLAS))
                else
                    matchRef:SetSize(MAP_MARK_SIZE, MAP_MARK_SIZE)
                    matchRef.mark:Hide(); matchRef.back:Hide(); matchRef.num:Hide(); matchRef.questMark:Hide()
                    matchRef.circle:Show(); matchRef.ring:Show()
                    matchRef.circle:SetVertexColor(themeColor[1], themeColor[2], themeColor[3], step.optional and 0.45 or 0.6)
                    local ringSize = selected and 11.5 or 8.5
                    matchRef.ring:SetSize(ringSize, ringSize)
                    if selected then matchRef.ring:SetVertexColor(1, 0.82, 0.25, 0.95) else matchRef.ring:SetVertexColor(0, 0, 0, 0.5) end
                    matchRef.text:SetText(bnStr)
                    if not bnVal and icVal then matchRef.icon:SetTexture(icVal); matchRef.icon:Show() else matchRef.icon:Hide() end
                    matchRef.badge:SetShown(presentBadge); matchRef.badgeText:SetShown(presentBadge)
                end
                matchRef.check:SetShown(done and (usedPortrait or step.kind ~= "boss"))
                if matchRef.doneX then matchRef.doneX:SetShown((not usedPortrait) and done and step.kind == "boss") end
            end
            ns.QuestColors.Dots(matchRef, d, step, done)
            local hasNext2 = (index == nextIndex) or (unitState.targetStep == index and unitState.current == d)
            matchRef.glow:SetShown(hasNext2)
            if matchRef.pulse then if hasNext2 then matchRef.pulse:Play() else matchRef.pulse:Stop() end end
            matchRef:Show()
        end
    end
    for subIndex = entryKey + 1, #markers do
        local mk = markers[subIndex]
        if mk.SetScale then pcall(mk.SetScale, mk, 1.0) end
        mk._savedLevel = false
        mk:Hide()
        mk.leader:Hide()
    end
    for subIndex = kaVal + 1, #alts do alts[subIndex]:Hide() end

    if showDoor then
        DungeonRouteWindow.updateWidgetAnchorPosition(entranceMark, sc, doorPos)
        entranceMark.text:ClearAllPoints()
        if (doorPos[2] - v2) / view[4] > 0.92 then
            entranceMark.text:SetPoint("BOTTOM", entranceMark, "TOP", 0, 1)
        else
            entranceMark.text:SetPoint("TOP", entranceMark, "BOTTOM", 0, -1)
        end
        entranceMark:Show()
    else
        entranceMark:Hide()
    end
    DungeonRouteWindow.plotPortals(not hidden.entrance and greenVal or nil, page, sc)
    local klVal = 0
    local linkOccX, linkOccY = mctx.linkOccX, mctx.linkOccY
    local nLinkOcc = 0
    for subIndex = reservedCount + 1, nOcc do
        nLinkOcc = nLinkOcc + 1
        linkOccX[nLinkOcc], linkOccY[nLinkOcc] = occX[subIndex], occY[subIndex]
    end
    if showDoor then
        nLinkOcc = nLinkOcc + 1
        linkOccX[nLinkOcc], linkOccY[nLinkOcc] = (doorPos[1] - v1) * sc, (doorPos[2] - v2) * sc
    end

    local lblX0, lblY0, lblX1, lblY1 = mctx.lblX0, mctx.lblY0, mctx.lblX1, mctx.lblY1
    local namedKey, namedX, namedY = mctx.namedKey, mctx.namedX, mctx.namedY
    local nLbl, namedN = 0, 0
    local labelFits = DungeonRouteWindow._labelFits
    if not hidden.link and geoLinks then
        for li = 1, #geoLinks do
            local lnVal = geoLinks[li]
            if lnVal.page == page.key and DungeonRouteWindow.inView(lnVal.pos) then
                klVal = klVal + 1
                local leftPos = DungeonRouteWindow.resolveLink(klVal)
                leftPos.label = translationHelper(lnVal.text)
                leftPos.toPage, leftPos.toPos = lnVal.toPage, lnVal.toPos
                leftPos.approx = lnVal.approx
                local dest = DungeonRouteWindow.resolvePageByKey(greenVal, lnVal.toPage)
                local nameText = (dest and dest.name and translationHelper(dest.name)) or (lnVal.to and translationHelper(lnVal.to)) or ""
                leftPos.name:SetText(nameText ~= "" and ("→ " .. nameText) or "")
                leftPos.number:SetText(leftPos.doorIcon and "" or (lnVal.caption and translationHelper(lnVal.caption):match("^(%d+)") or "↗"))
                local dx, dy
                dx, dy, nLinkOcc = DungeonRouteWindow.resolveMarkerSpotXY(lnVal.pos, sc, linkOccX, linkOccY, nLinkOcc, widgetHelper, headerFrameRef)
                DungeonRouteWindow.updateWidgetAnchorPosition(leftPos, sc, lnVal.pos, dx, dy)
                local cxVal, cyVal = (lnVal.pos[1] - v1) * sc + dx, (lnVal.pos[2] - v2) * sc - dy
                local show = nameText ~= ""
                if show then
                    for ni = 1, namedN do
                        if namedKey[ni] == nameText then
                            local ndx, ndy = namedX[ni] - cxVal, namedY[ni] - cyVal
                            if ndx * ndx + ndy * ndy < 8100 then show = false; break end
                        end
                    end
                end
                if show then

                    local w = DungeonRouteWindow.getSafeStringWidth(leftPos.name, 40) / 2 + 3
                    local shift = 0
                    if widgetHelper > 0 then shift = math.max(0 - (cxVal - w), math.min(0, widgetHelper - (cxVal + w))) end
                    local x0, x1 = cxVal - w + shift, cxVal + w + shift
                    local placed
                    if labelFits(mctx, nOcc, nLbl, widgetHelper, headerFrameRef, x0, cyVal + 10, x1, cyVal + 24) then placed = "below"
                    elseif labelFits(mctx, nOcc, nLbl, widgetHelper, headerFrameRef, x0, cyVal - 24, x1, cyVal - 10) then placed = "above" end
                    show = placed ~= nil
                    if show then
                        nLbl = nLbl + 1
                        if placed == "below" then
                            lblX0[nLbl], lblY0[nLbl], lblX1[nLbl], lblY1[nLbl] = x0, cyVal + 10, x1, cyVal + 24
                        else
                            lblX0[nLbl], lblY0[nLbl], lblX1[nLbl], lblY1[nLbl] = x0, cyVal - 24, x1, cyVal - 10
                        end
                        namedN = namedN + 1
                        namedKey[namedN], namedX[namedN], namedY[namedN] = nameText, cxVal, cyVal
                        leftPos.name:ClearAllPoints()
                        if placed == "below" then leftPos.name:SetPoint("TOP", leftPos, "BOTTOM", shift, -1)
                        else leftPos.name:SetPoint("BOTTOM", leftPos, "TOP", shift, 1) end
                    end
                end
                leftPos.name:SetShown(show); leftPos.nameBg:SetShown(show)
                local linkDisplaced = dx * dx + dy * dy > 1
                leftPos.leader:SetShown(linkDisplaced)
                if linkDisplaced then
                    local axVal, ayVal = (lnVal.pos[1] - v1) * sc, -(lnVal.pos[2] - v2) * sc
                    leftPos.leader:SetStartPoint("TOPLEFT", canvasFrame, axVal, ayVal); leftPos.leader:SetEndPoint("TOPLEFT", canvasFrame, axVal + dx, ayVal + dy)
                end
                leftPos:Show()
            end
        end
    end
    for subIndex = klVal + 1, #links do links[subIndex]:Hide(); links[subIndex].leader:Hide() end
    DungeonRouteWindow.plotQuestSpots(d, page, sc)
end

function DungeonRouteWindow.resolveQuestSpotPin(i)
    local pin = questSpotPins[i]
    if pin then return pin end
    pin = CreateFrame("Button", nil, overlay)
    pin:SetSize(MAP_MARK_SIZE + 6, MAP_MARK_SIZE + 6)
    pin:SetFrameLevel(overlay:GetFrameLevel() + 8)
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pin.ring = DungeonRouteWindow.applyCircularMask(pin, "BACKGROUND", MAP_MARK_SIZE + 6)
    pin.ring:SetVertexColor(1, 0.85, 0.15, 0.95)
    pin.back = DungeonRouteWindow.applyCircularMask(pin, "BORDER", MAP_MARK_SIZE + 2)
    pin.back:SetVertexColor(0.08, 0.06, 0.02, 0.92)
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetSize(MAP_MARK_SIZE + 1, MAP_MARK_SIZE + 1)
    pin.icon:SetPoint("CENTER")
    pin:SetScript("OnEnter", function(self)
        DungeonRouteWindow.questSpotTooltip(self, self.d, self.qid, self.spot)
    end)
    pin:SetScript("OnLeave", GameTooltip_Hide)
    pin:SetScript("OnClick", DungeonRouteWindow.clickQuestSpot)
    questSpotPins[i] = pin
    return pin
end

function DungeonRouteWindow.plotQuestSpots(d, page, sc)
    local shown = 0
    if page and not page.flow then
        local allOffsets = (page.key == DungeonRouteWindow.allKey(d)) and d.bliz and d.bliz.all and d.bliz.all.offsets or nil
        for _, entry in ipairs(ns.QuestColors.Spots(d)) do
            local spot, pos = entry.spot, nil
            if spot.pos then
                if spot.page == page.key then
                    pos = spot.pos
                elseif allOffsets and spot.page and allOffsets[spot.page] then
                    local t = allOffsets[spot.page]
                    pos = { spot.pos[1] * t[3] + t[1], spot.pos[2] * t[3] + t[2] }
                end
            end
            if pos and DungeonRouteWindow.inView(pos) then
                shown = shown + 1
                local pin = DungeonRouteWindow.resolveQuestSpotPin(shown)
                pin.d, pin.qid, pin.spot = d, entry.q.id, spot
                ns.QuestColors.PaintPin(pin, entry)
                DungeonRouteWindow.updateWidgetAnchorPosition(pin, sc, pos, entry.shift)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", canvasFrame, "TOPLEFT", pin._ax / pin:GetScale(), pin._ay / pin:GetScale())
                local atlas = spot.kind == "npc" and MARK_ATLAS.npc or QUEST_BADGE_ATLAS
                if not DungeonRouteWindow.setMarkAtlas(pin.icon, atlas) then
                    pin.icon:SetColorTexture(1, 0.85, 0.15, 1)
                end
                pin:Show()
            end
        end
    end
    for i = shown + 1, #questSpotPins do questSpotPins[i]:Hide() end
end

function DungeonRouteWindow.plotMasks(page, sc)
    local entryKey = 0
    for _, p in ipairs(page.mask or {}) do
        if p[1] >= view[1] - 12 and p[1] <= view[1] + view[3] + 12
            and p[2] >= view[2] - 12 and p[2] <= view[2] + view[4] + 12 then
            entryKey = entryKey + 1
            local matchRef = masks[entryKey]
            if not matchRef then
                matchRef = { outer = map2DLayer:CreateTexture(nil, "BACKGROUND", nil, 2), inner = map2DLayer:CreateTexture(nil, "BACKGROUND", nil, 3) }
                for _, resolvedValue in ipairs({ matchRef.outer, matchRef.inner }) do
                    resolvedValue:SetColorTexture(1, 1, 1, 1)
                    if canvasFrame.CreateMaskTexture then
                        local mkVal = canvasFrame:CreateMaskTexture()
                        mkVal:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                        mkVal:SetAllPoints(resolvedValue)
                        resolvedValue:AddMaskTexture(mkVal)
                    end
                end
                matchRef.outer:SetVertexColor(0.08, 0.07, 0.06, 0.45)
                matchRef.inner:SetVertexColor(0.08, 0.07, 0.06, 0.85)
                masks[entryKey] = matchRef
            end
            local mx = (p[1] - view[1]) * sc
            local my = -(p[2] - view[2]) * sc
            matchRef.outer:SetSize(24 * sc, 24 * sc); matchRef.inner:SetSize(17 * sc, 17 * sc)
            for _, resolvedValue in ipairs({ matchRef.outer, matchRef.inner }) do
                resolvedValue:ClearAllPoints()
                resolvedValue:SetPoint("CENTER", canvasFrame, "TOPLEFT", mx, my)
                resolvedValue:Show()
            end
        end
    end
    for subIndex = entryKey + 1, #masks do masks[subIndex].outer:Hide(); masks[subIndex].inner:Hide() end
end

function DungeonRouteWindow.resolveTileSet(page, probe)
    probe = probe or tiles[1]
    if page.set ~= nil then return page.set or nil end
    page.set = false
    if page.img then page.set = page.img; return page.set end
    if page.grid then
        if #page.grid.tiles == 0 then return nil end
        for _, tile in ipairs(page.grid.tiles) do
            local isCallOk, loaded = pcall(probe.SetTexture, probe, tile[1])
            if not isCallOk or loaded == false then return nil end
        end
        page.set = page.grid
        return page.set
    end
    for _, set in ipairs(page.tiles) do
        local isCallOk, loaded = pcall(probe.SetTexture, probe, set[1])
        if isCallOk and loaded ~= false then page.set = set; break end
    end
    return page.set or nil
end

function DungeonRouteWindow.drawTileLayer(page, set, view, sc, canvasFrame, map2DLayer, tiles)
    local nodeEntry = 0
    local function put(file, tx, ty, size, layer, th, border, fileSize)
        local twVal = size
        th = th or size
        local x0, x1 = math.max(tx, view[1]), math.min(tx + twVal, view[1] + view[3])
        local y0, y1 = math.max(ty, view[2]), math.min(ty + th, view[2] + view[4])
        if x1 <= x0 or y1 <= y0 then return end
        nodeEntry = nodeEntry + 1
        local resolvedValue = tiles[nodeEntry]
        if not resolvedValue then resolvedValue = map2DLayer:CreateTexture(nil, "BACKGROUND"); tiles[nodeEntry] = resolvedValue end
        resolvedValue:SetTexture(file)
        resolvedValue:SetDrawLayer("BACKGROUND", layer or 0)
        if border and fileSize then
            resolvedValue:SetTexCoord((border+x0-tx)/fileSize,(border+x1-tx)/fileSize,(border+y0-ty)/fileSize,(border+y1-ty)/fileSize)
        else
            resolvedValue:SetTexCoord((x0 - tx) / twVal, (x1 - tx) / twVal, (y0 - ty) / th, (y1 - ty) / th)
        end
        resolvedValue:ClearAllPoints()
        resolvedValue:SetPoint("TOPLEFT", canvasFrame, "TOPLEFT", (x0 - view[1]) * sc, -(y0 - view[2]) * sc)
        resolvedValue:SetSize((x1 - x0) * sc, (y1 - y0) * sc)
        resolvedValue:Show()
    end
    if set and page.img then
        put(MAP_PATH .. page.img[1], page.img[2], page.img[3], page.img[4])
    elseif set and page.grid then
        local size = page.grid.size or 512
        for _, greenVal in ipairs(page.grid.tiles) do
            if page.grid.px then

                put(greenVal[1], greenVal[2], greenVal[3], greenVal[4], math.min(1, (greenVal[6] or 0) - 7), greenVal[5], greenVal[7], greenVal[8])
            else
                put(greenVal[1], greenVal[2] * size, greenVal[3] * size, size)
            end
        end
    elseif set then
        for entryKey = 1, 12 do put(set[entryKey], ((entryKey - 1) % 4) * 256, math.floor((entryKey - 1) / 4) * 256, 256) end
    end
    for entryKey = nodeEntry + 1, #tiles do tiles[entryKey]:Hide() end
    return set ~= nil
end

function DungeonRouteWindow.plotTiles(page, sc)
    local set = page and (page.tiles or page.grid or page.img) and DungeonRouteWindow.resolveTileSet(page)
    return DungeonRouteWindow.drawTileLayer(page, set, view, sc, canvasFrame, map2DLayer, tiles)
end

local bannerText

local BANNER_FONTS = {
    koKR = "Fonts\\K_Pagetext.TTF", zhCN = "Fonts\\ARKai_T.ttf", zhTW = "Fonts\\bKAI00M.ttf", ruRU = "Fonts\\MORPHEUS_CYR.TTF",
}
local function setBannerFont(fs, size)
    local face = BANNER_FONTS[GetLocale()] or "Fonts\\MORPHEUS.TTF"
    if not fs:SetFont(face, size, "") then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
end
function DungeonRouteWindow.plotBannerTitle(d, page, sc)
    local spot = d and page and not page.unavailable and page.title
    if not spot then
        if bannerText then bannerText:Hide() end
        return
    end
    if not bannerText then
        bannerText = overlay:CreateFontString(nil, "OVERLAY")
        setBannerFont(bannerText, 14)
        bannerText:SetTextColor(0.35, 0.22, 0.08)
        bannerText:SetShadowColor(1, 0.9, 0.6, 0.5)
        bannerText:SetShadowOffset(1, -1)
    end
    local x, y = spot[1], spot[2]
    if x < view[1] or x > view[1] + view[3] or y < view[2] or y > view[2] + view[4] then
        bannerText:Hide()
        return
    end
    setBannerFont(bannerText, math.max(8, math.floor((spot[3] or 26) * sc + 0.5)))
    bannerText:SetText(translationHelper(d.name))
    bannerText:ClearAllPoints()
    bannerText:SetPoint("CENTER", canvasFrame, "TOPLEFT", (x - view[1]) * sc, -(y - view[2]) * sc)
    bannerText:Show()
end

local flowLines = {}
function DungeonRouteWindow.plotFlowLines(d, page, sc)
    local entryKey = 0
    if page and page.flow and not d.raidSize then
        local greenVal = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
        local prev
        for _, index in ipairs(greenVal.order or {}) do
            local stateFlag = greenVal.steps[d.steps[index].id]
            if stateFlag and ns.IsRouteStepVisibleOnFloor(d.steps[index]) then
                if prev then
                    entryKey = entryKey + 1
                    local lnVal = flowLines[entryKey]
                    if not lnVal then lnVal = overlay:CreateLine(nil, "BACKGROUND"); flowLines[entryKey] = lnVal end
                    lnVal:SetThickness(2)
                    lnVal:SetColorTexture(0.7, 0.7, 0.7, 0.45)
                    lnVal:SetStartPoint("TOPLEFT", canvasFrame, prev[1] * sc, -prev[2] * sc)
                    lnVal:SetEndPoint("TOPLEFT", canvasFrame, stateFlag.pos[1] * sc, -stateFlag.pos[2] * sc)
                    lnVal:Show()
                end
                prev = stateFlag.pos
            end
        end
    end
    for subIndex = entryKey + 1, #flowLines do flowLines[subIndex]:Hide() end
end

do
local W = DungeonRouteWindow

local rooms = {
    dm = { s4 = { "Goblin Foundry", "고블린 주물 공장" } },
    sfk = { s12 = { "Arugal's Chamber", "아루갈의 방" } },
    st = { s9 = { "Chamber of the Dreamer", "꿈꾸는 자의 방" } },
    brd = {
        s12 = { "The Black Vault", "검은 금고" },
        s20 = { "The Grim Guzzler", "험상궂은 주정뱅이 선술집" },
        s26 = { "The Lyceum", "훈련강당" },
        s27 = { "The Iron Hall", "철의 전당" },
        s28 = { "The Imperial Seat", "옥좌" },
    },
    ["barrow-deeps"] = { s3 = { "Silken Hollow", "비단결 공동" } },
    ["hyjal-summit"] = {
        s6 = { "The Sunken Monolith", "가라앉은 비석" },
        s7 = { "Burial Chamber", "매장실" },
        s13 = { "Dreambound Pinnacle", "Pinnacle of the Dream", "꿈결속 최정상" },
    },
}
local function roomIndex(d, area)
    local found
    local known = rooms[d.key]
    for i, step in ipairs(d.steps) do
        local point = d.bliz and d.bliz.steps and d.bliz.steps[step.id]
        local names = known and known[step.id]
        if point and point.source == "wmo-area" then names = step.name end
        local hit
        if names then
            for _, name in pairs(names) do
                if ns.Normalize(name) == area then hit = true; break end
            end
        end
        if not hit and ns.BossAreas and ns.BossAreas.stepArea then
            hit = ns.Normalize(ns.BossAreas.stepArea(d, step)) == area
        end
        if hit then
            if found or not point or not point.pos or point.alt then return end
            found = i
        end
    end
    return found
end

local cache = {}
function W.playerEstimate(d)
    local loc = ns and ns.PlayerLocation
    if not loc or not loc.enabled(d) or ns.state.edit or ns.db.showPath == false then return end
    local geo = W.resolveDungeonFloorGeometry(d)
    if geo ~= d.bliz then return end
    local area = ns.state.area
    if not area and not loc.near and not loc.plate then return end
    local version, now = ns.BossAreas and ns.BossAreas.version, GetTime()
    local learned = W.learnedSet(d, geo)
    local observed = learned and learned[area]
    if d ~= cache.d or area ~= cache.area or version ~= cache.version or observed ~= cache.observed
        or now < cache.time or now - cache.time > 60 then
        cache.d, cache.area, cache.version, cache.observed, cache.time = d, area, version, observed, now
        cache.index, cache.floor = nil, nil
        if area then
            cache.floor = W.confirmedFloor(d)
            local ambiguous = observed == false
            if not cache.floor then
                for _, p in ipairs(geo.pages) do
                    if W.resolvePageHasArea(p, area) then ambiguous = true; break end
                end
            end
            if not ambiguous then cache.index = roomIndex(d, area) end
        end
    end
    local index = loc.near or cache.index or loc.plate
    if not index then return end
    local key, pos, alt = W.stepGeo(d, index)
    if pos and not alt and (not cache.floor or cache.floor.key == key) then
        return index, loc.near == index
    end
end

local match = {}
local function matchWaypoint(legs, page, scene, id, pos, limit)
    local stride = scene and 3 or 2
    local best, at, nearest
    local maxDist = limit * limit
    for _, leg in ipairs(legs) do
        if scene or leg.page == page.key then
            local points = scene and leg.p or leg.pts
            if points and #points >= stride * 2 then

                local last = #points - stride + 1
                local function distance(j)
                    local dx, dy = points[j] - pos[1], points[j + 1] - pos[2]
                    local dz = scene and points[j + 2] - pos[3] or 0
                    return dx * dx + dy * dy + dz * dz
                end
                if leg.to == id and distance(last) <= maxDist then
                    return leg, last
                end
                for j = 1, last, stride do
                    local dist = distance(j)
                    if dist <= maxDist and (not nearest or dist < nearest) then
                        best, at, nearest = leg, j, dist
                    end
                end
            end
        end
    end
    return best, at
end

local function matchContinuousLeg(d, legs, page, scene, est, px, py)
    if not legs or not est then return nil end
    if scene then
        if est.r3 and legs[est.r3] and legs[est.r3].to == est.to then
            return legs[est.r3]
        end
        for _, leg in ipairs(legs) do
            if leg.to == est.to then return leg end
        end
        return nil
    end
    if page.key == est.page and est.r2 and legs[est.r2] and legs[est.r2].page == page.key then
        return legs[est.r2]
    end
    local best, bestD2
    for _, leg in ipairs(legs) do
        if leg.page == page.key and leg.to == est.to and leg.pts and #leg.pts >= 4 then
            local pts = leg.pts
            for j = 1, #pts - 1, 2 do
                local dx, dy = pts[j] - px, pts[j + 1] - py
                local d2 = dx * dx + dy * dy
                if not bestD2 or d2 < bestD2 then best, bestD2 = leg, d2 end
            end
        end
    end
    return best
end

function W.routeEstimate(d, legs, page, scene)
    if ns.db and (ns.db.showPath == false or ns.db.showPlayerLoc == false or ns.db.indoorGps == false) then return nil end
    local loc = ns and ns.PlayerLocation
    if loc and loc.GetEstimate and not (ns.state and ns.state.edit) then
        local est = loc.GetEstimate(d)
        if est and est.active then
            if scene then
                if ns.Map3D and ns.Map3D.HasRegions and ns.Map3D.HasRegions(d) then
                    local shown = ns.state and ns.state.shownPage
                    if est.r3reg and est.r3reg ~= shown then return nil end
                    if not est.r3reg and est.page ~= shown then return nil end
                end
                local leg = matchContinuousLeg(d, legs, nil, scene, est)
                if leg then
                    return { leg = leg, x = est.x, y = est.y, z = est.z,
                             close = est.close, radius = est.close and 20 or 32, est = est }
                end
            elseif page and loc.ProjectToPage then
                local pu, pv = loc.ProjectToPage(d, page.key, est.page, est.u, est.v, est.dirU, est.dirV)
                if pu and pv then
                    local leg = matchContinuousLeg(d, legs, page, nil, est, pu, pv)
                    if leg then
                        return { leg = leg, x = pu, y = pv,
                                 close = est.close, radius = est.close and 20 or 32, est = est }
                    end
                end
            end
            return nil
        end
    end
    local index, close = W.playerEstimate(d)
    if not index then return end
    local id = d.steps[index].id
    local pos, span
    if scene then
        pos, span = scene.marks[id], 2 * scene.half
    else
        local key, point = W.stepOn(d, index, page.key)
        if key ~= page.key then return end
        pos, span = point, W.viewOf(page)[4]
    end
    if not pos then return end

    if legs ~= match.legs or page ~= match.page or scene ~= match.scene or id ~= match.id
        or pos[1] ~= match.x or pos[2] ~= match.y or pos[3] ~= match.z then
        match.legs, match.page, match.scene, match.id = legs, page, scene, id
        match.x, match.y, match.z = pos[1], pos[2], pos[3]
        match.leg, match.at = matchWaypoint(legs, page, scene, id, pos, span * 10 / 380)
    end
    if not match.leg then return end
    local p, j = scene and match.leg.p or match.leg.pts, match.at
    return { leg = match.leg, x = p[j], y = p[j + 1], z = scene and p[j + 2],
             close = close, radius = close and 19 or 31 }
end

function W.collectEstimate(trail, x0, y0, x1, y1, dashed)
    local x, y, r = trail.x, trail.y, trail.radius + 6
    if (x0 < x - r and x1 < x - r) or (x0 > x + r and x1 > x + r)
        or (y0 < y - r and y1 < y - r) or (y0 > y + r and y1 > y + r) then return end
    local dx, dy, n = x1 - x0, y1 - y0, #trail
    local sq = dx * dx + dy * dy
    if sq < 0.0001 then return end
    trail[n+1], trail[n+2], trail[n+3], trail[n+4] = x0, y0, x1, y1
    if dashed then
        trail.dash = trail.dash or {}
        trail.dash[n+1] = true
    end
    local t = math.max(0, math.min(1, ((x - x0) * dx + (y - y0) * dy) / sq))
    local px, py = x0 + t * dx, y0 + t * dy
    local dist = (px - x)^2 + (py - y)^2
    if dist <= 36 and (not trail.best or dist < trail.best) then
        trail.best, trail.first, trail.px, trail.py = dist, n + 1, px, py
    end
end

local edge, near, area, core = {0.01, 0.12, 0.16}, {0.05, 1, 0.87}, {0.14, 0.89, 0.83}, {0.9, 1, 1}
function W.paintEstimate(trail, put)
    if not trail or not trail.first then return end

    for direction = -1, 1, 2 do
        local j, left, x, y = trail.first, trail.radius, trail.px, trail.py
        while left > 0 and trail[j] do
            local dest = direction == 1 and j + 2 or j
            local dx, dy = trail[dest] - x, trail[dest + 1] - y
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 0.01 then
                local f = math.min(1, left / len)
                local bx, by = x + dx * f, y + dy * f
                put(x, y, bx, by, 9, edge, 0.94, 3)
                put(x, y, bx, by, 6, trail.close and near or area, trail.close and 1 or 0.85, 4)
                if trail.close then put(x, y, bx, by, 2, core, 1, 5) end
                x, y, left = bx, by, left - len
            end
            local previous = j
            j = j + 4 * direction
            local start = direction == 1 and j or j + 2
            if not trail[start] or left <= 0 then break end
            local gap = math.sqrt((trail[start] - x)^2 + (trail[start + 1] - y)^2)
            if gap > 0.01 then

                if not (trail.dash and (trail.dash[previous] or trail.dash[j])) or gap > trail.dashOff + 0.01 then break end
                left = left - gap
            end
            x, y = trail[start], trail[start+1]
        end
    end
end
end

local pathLines = {}
local MIN_SEG_PX = 2
local DASH_ON, DASH_OFF = 6, 4
local BRIDGE_MIN_PX = 6

local pathHits = { n = 0 }
local PATH_HIT_PX = 7
local pathHoverIndex
local PATH_GOLD, PATH_DONE = { 1.0, 0.84, 0.30 }, { 0.55, 0.55, 0.55 }

local PATH_COLORS = {
    PATH_GOLD,
    { 0.35, 0.85, 1.00 },
    { 1.00, 0.45, 0.80 },
    { 0.55, 1.00, 0.40 },
    { 1.00, 0.58, 0.25 },
    { 0.70, 0.55, 1.00 },
    { 0.30, 1.00, 0.80 },
    { 1.00, 0.40, 0.40 },
}
function DungeonRouteWindow.pathColor(stepIndex)
    return PATH_COLORS[((stepIndex or 1) - 1) % #PATH_COLORS + 1]
end

function DungeonRouteWindow.pathLine(n)
    local ln = pathLines[n]
    if not ln then ln = overlay:CreateLine(nil, "BACKGROUND"); pathLines[n] = ln end
    return ln
end

local pathDots, pathFlow, pathFlowDriver = {}, nil, nil
local FLOW_SPEED, FLOW_EVERY, FLOW_MAX = 90, 3.0, 80

local function pathDot(dots, parent, layer, n)
    local dot = dots[n]
    if not dot then
        dot = { back = DungeonRouteWindow.applyCircularMask(parent, layer, 9, 4),
                core = DungeonRouteWindow.applyCircularMask(parent, layer, 6, 5) }
        dot.back:SetVertexColor(0, 0, 0, 0.65)
        dots[n] = dot
    end
    return dot
end

function DungeonRouteWindow.renderPathFlow(f, dots, parent, anchor, layer)
    local n = 0
    if f and f.total > 0 then
        local gap = FLOW_SPEED * FLOW_EVERY
        local at = ((GetTime and GetTime() or 0) % FLOW_EVERY) * FLOW_SPEED
        local segs, si = f.segs, 1
        while at <= f.total and n < FLOW_MAX do
            while segs[si] and segs[si].cum + segs[si].len < at do si = si + 1 end
            local s = segs[si]
            if not s then break end
            local u = at - s.cum
            local px, py = s.x0 + s.ux * u, s.y0 + s.uy * u
            n = n + 1
            local dot = pathDot(dots, parent, layer, n)
            dot.back:ClearAllPoints(); dot.back:SetPoint("CENTER", anchor, "TOPLEFT", px, py); dot.back:Show()
            dot.core:ClearAllPoints(); dot.core:SetPoint("CENTER", anchor, "TOPLEFT", px, py)
            dot.core:SetVertexColor(f.col[1], f.col[2], f.col[3], 1); dot.core:Show()
            at = at + gap
        end
    end
    for i = n + 1, #dots do dots[i].back:Hide(); dots[i].core:Hide() end
end

function DungeonRouteWindow.placePathFlow()
    DungeonRouteWindow.renderPathFlow(pathFlow, pathDots, overlay, canvasFrame, "BACKGROUND")
end

local PATH_OVERLAP_PX = 3.8
local PATH_BUCKET_PX = 24
local PATH_LANE_PX = 4.5
local PATH_MAX_LANE = 3
local PATH_MIN_DOT = 0.88

local function routePiecesMeet(a, b)
    if not (a and b and a.step == b.step) then return false end
    local dx, dy = a.x1 - b.x0, a.y1 - b.y0
    return dx * dx + dy * dy <= 0.0001
end

local function shortRouteChord(pieces, first, last)
    local pf, pl = pieces[first], pieces[last]
    local x, y = pf.x0, pf.y0
    local dx, dy = pl.x1 - x, pl.y1 - y
    local lengthSq = dx * dx + dy * dy

    for i = first, last - 1 do
        local pi = pieces[i]
        local vx, vy = pi.x1 - x, pi.y1 - y
        local t = 0
        if lengthSq > 0 then
            t = (vx * dx + vy * dy) / lengthSq
            if t < 0 then t = 0 elseif t > 1 then t = 1 end
        end
        local ex, ey = vx - t * dx, vy - t * dy
        if ex * ex + ey * ey > 4 then return false end
    end
    return true
end

local function smoothRoutePieces(pieces, sep)
    local smooth = sep.smooth
    local smoothPool = sep.smoothPool
    local nPieces = #pieces
    local sn, poolN, first = 0, 0, 1
    local sqrt = math.sqrt
    while first <= nPieces do
        local p = pieces[first]
        local dx0, dy0 = p.x1 - p.x0, p.y1 - p.y0
        local last, walked = first, sqrt(dx0 * dx0 + dy0 * dy0)
        if not (p.skipLanes or p.dashed or p.fixed) then
            while last < nPieces and last - first < 10 do
                local q = pieces[last + 1]
                if q.skipLanes or q.dashed or q.fixed or q.style ~= p.style or not routePiecesMeet(pieces[last], q) then break end
                local qdx, qdy = q.x1 - q.x0, q.y1 - q.y0
                walked = walked + sqrt(qdx * qdx + qdy * qdy)
                if walked > 24 or not shortRouteChord(pieces, first, last + 1) then break end
                last = last + 1
            end
        end
        sn = sn + 1
        if first == last then
            smooth[sn] = p
        else
            local q = pieces[last]
            poolN = poolN + 1
            local slot = smoothPool[poolN]
            if not slot then slot = {}; smoothPool[poolN] = slot end
            slot.x0, slot.y0 = p.x0, p.y0
            slot.x1, slot.y1 = q.x1, q.y1
            slot.step, slot.style = p.step, p.style
            slot.skipLanes, slot.dashed, slot.fixed = nil, nil, nil
            smooth[sn] = slot
        end
        first = last + 1
    end
    for i = sn + 1, sep.prevSmoothN do smooth[i] = nil end
    sep.prevSmoothN = sn
    return smooth, sn
end

local function sharedAtJoin(a, b, rngLo, rngHi)
    return routePiecesMeet(a, b) and a.rStart and b.rStart
        and a.len - rngHi[a.rEnd] <= PATH_OVERLAP_PX and rngLo[b.rStart] <= PATH_OVERLAP_PX
end

local function laneAtJoin(a, b, rngLo, rngHi)
    if not sharedAtJoin(a, b, rngLo, rngHi) then return 0, 0 end
    if a.shift == b.shift and a.ux and b.ux then
        local dot = a.ux * b.ux + a.uy * b.uy
        if dot > -0.5 then
            local denom = 1 + dot
            if denom < 0.65 then denom = 0.65 end
            return (a.sx + b.sx) / denom, (a.sy + b.sy) / denom
        end
    end
    return (a.sx + b.sx) * 0.5, (a.sy + b.sy) * 0.5
end

local function laneClear(cand, occs, occN, minGap)
    for i = 1, occN do
        local d = cand - occs[i]
        if d < 0 then d = -d end
        if d < minGap then return false end
    end
    return true
end

local function stepSeparatedDraw(draw, p, x, y, distance, ox, oy)
    local nx, ny = p.x0 + distance * p.ux + ox, p.y0 + distance * p.uy + oy
    local dx, dy = nx - x, ny - y
    if dx * dx + dy * dy > 0.0001 then draw(p, x, y, nx, ny) end
    return nx, ny
end

function DungeonRouteWindow.drawSeparatedRoutes(pieces, draw)
    if not pieces or #pieces == 0 then return end
    local sep = DungeonRouteWindow._sep
    if not sep then
        sep = {
            smooth = {}, smoothPool = {}, prevSmoothN = 0,
            cells = {}, cellGen = 0, cellKeyN = 0,
            checkedGen = {}, checkStamp = 0,
            ovLo = {}, ovHi = {}, occs = {},
            rngLo = {}, rngHi = {},
            qxA = {}, qyA = {}, qlenA = {}, quxA = {}, quyA = {}, qstepA = {},
        }
        DungeonRouteWindow._sep = sep
    end
    local sn
    pieces, sn = smoothRoutePieces(pieces, sep)
    if sep.cellKeyN > 2048 then
        sep.cells = {}
        sep.cellKeyN = 0
    end
    local cellGen = sep.cellGen + 1
    sep.cellGen = cellGen
    local cells = sep.cells
    local cellKeyN = sep.cellKeyN
    local checkedGen = sep.checkedGen
    local checkStamp = sep.checkStamp
    local ovLo, ovHi, occs = sep.ovLo, sep.ovHi, sep.occs
    local rngLo, rngHi = sep.rngLo, sep.rngHi
    local qxA, qyA, qlenA, quxA, quyA, qstepA = sep.qxA, sep.qyA, sep.qlenA, sep.quxA, sep.quyA, sep.qstepA
    local rngTotal = 0
    local searchPad = PATH_LANE_PX * PATH_MAX_LANE + PATH_OVERLAP_PX
    local mergeGap = PATH_LANE_PX * 2
    local invBucket = 1 / PATH_BUCKET_PX
    local floor, sqrt = math.floor, math.sqrt

    for index = 1, sn do
        local p = pieces[index]
        local px0, py0, px1, py1 = p.x0, p.y0, p.x1, p.y1
        local dx, dy = px1 - px0, py1 - py0
        local plen = sqrt(dx * dx + dy * dy)
        p.len = plen
        p.rStart, p.rEnd, p.shift, p.sx, p.sy, p.ux, p.uy = nil, nil, nil, nil, nil, nil, nil
        if not p.skipLanes and plen > 0.5 then
            local pux, puy = dx / plen, dy / plen
            p.ux, p.uy = pux, puy
            local pStep = p.step
            local minSpan = plen * 0.55
            if minSpan > 2 then minSpan = 2 end
            local loX = px0 < px1 and px0 or px1
            local hiX = px0 < px1 and px1 or px0
            local loY = py0 < py1 and py0 or py1
            local hiY = py0 < py1 and py1 or py0
            local minX = floor((loX - searchPad) * invBucket)
            local maxX = floor((hiX + searchPad) * invBucket)
            local minY = floor((loY - searchPad) * invBucket)
            local maxY = floor((hiY + searchPad) * invBucket)
            checkStamp = checkStamp + 1
            local earliest, direction = index, 1
            local ovN, occN = 0, 0
            for x = minX, maxX do
                local xKey = (x + 32768) * 65536 + 32768
                for y = minY, maxY do
                    local bucket = cells[xKey + y]
                    if bucket and bucket.gen == cellGen then
                        for bi = 1, bucket.n do
                            local j = bucket[bi]
                            if checkedGen[j] ~= checkStamp then
                                checkedGen[j] = checkStamp
                                local qStep = qstepA[j]
                                if qStep ~= pStep or index - j >= 4 then
                                    local qux, quy = quxA[j], quyA[j]
                                    local dot = pux * qux + puy * quy
                                    if (qStep ~= pStep and (dot >= PATH_MIN_DOT or dot <= -PATH_MIN_DOT))
                                        or (qStep == pStep and dot < -PATH_MIN_DOT) then
                                        local qdx, qdy = qxA[j] - px0, qyA[j] - py0
                                        local along = qdx * pux + qdy * puy
                                        local side = qdy * pux - qdx * puy
                                        local slope = quy * pux - qux * puy
                                        local absSlope = slope < 0 and -slope or slope
                                        local absSide = side < 0 and -side or side
                                        local qlen = qlenA[j]

                                        local matched = false
                                        local first, last = 0, qlen
                                        local ovOk = true
                                        if absSlope > 0.0001 then
                                            local a, b = (-PATH_OVERLAP_PX - side) / slope, (PATH_OVERLAP_PX - side) / slope
                                            local loAB = a < b and a or b
                                            local hiAB = a < b and b or a
                                            if loAB > first then first = loAB end
                                            if hiAB < last then last = hiAB end
                                            if last <= first then ovOk = false end
                                        elseif absSide > PATH_OVERLAP_PX then
                                            ovOk = false
                                        end
                                        if ovOk then
                                            local a, b = along + dot * first, along + dot * last
                                            local lo = a < b and a or b
                                            local hi = a < b and b or a
                                            if lo < 0 then lo = 0 end
                                            if hi > plen then hi = plen end
                                            if hi - lo >= minSpan then
                                                ovN = ovN + 1
                                                ovLo[ovN], ovHi[ovN] = lo, hi
                                                occN = occN + 1
                                                occs[occN] = side + slope * ((first + last) * 0.5)
                                                if j < earliest then earliest, direction = j, dot < 0 and -1 or 1 end
                                                matched = true
                                            end
                                        end

                                        if not matched then
                                            first, last = 0, qlen
                                            local nearOk = true
                                            if absSlope > 0.0001 then
                                                local a, b = (-searchPad - side) / slope, (searchPad - side) / slope
                                                local loAB = a < b and a or b
                                                local hiAB = a < b and b or a
                                                if loAB > first then first = loAB end
                                                if hiAB < last then last = hiAB end
                                                if last <= first then nearOk = false end
                                            elseif absSide > searchPad then
                                                nearOk = false
                                            end
                                            if nearOk then
                                                local a, b = along + dot * first, along + dot * last
                                                local lo = a < b and a or b
                                                local hi = a < b and b or a
                                                if lo < 0 then lo = 0 end
                                                if hi > plen then hi = plen end
                                                if hi - lo >= minSpan then
                                                    occN = occN + 1
                                                    occs[occN] = side + slope * ((first + last) * 0.5)
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if ovN > 0 then
                for ii = 2, ovN do
                    local kLo, kHi = ovLo[ii], ovHi[ii]
                    local jj = ii - 1
                    while jj >= 1 and ovLo[jj] > kLo do
                        ovLo[jj + 1] = ovLo[jj]
                        ovHi[jj + 1] = ovHi[jj]
                        jj = jj - 1
                    end
                    ovLo[jj + 1] = kLo
                    ovHi[jj + 1] = kHi
                end
                local rStart = rngTotal + 1
                local rEnd = rStart
                rngLo[rEnd], rngHi[rEnd] = ovLo[1], ovHi[1]
                for ii = 2, ovN do
                    local sLo, sHi = ovLo[ii], ovHi[ii]
                    if sLo <= rngHi[rEnd] + mergeGap then
                        if sHi > rngHi[rEnd] then rngHi[rEnd] = sHi end
                    else
                        rEnd = rEnd + 1
                        rngLo[rEnd], rngHi[rEnd] = sLo, sHi
                    end
                end
                rngTotal = rEnd
                p.rStart, p.rEnd = rStart, rEnd

                local minGap = PATH_OVERLAP_PX
                local prev = pieces[index - 1]
                local chosen
                if sharedAtJoin(prev, p, rngLo, rngHi) and prev.shift and laneClear(prev.shift, occs, occN, minGap) then
                    chosen = prev.shift
                end
                if not chosen then
                    for ring = 1, PATH_MAX_LANE do
                        local c1 = ring * PATH_LANE_PX * direction
                        if laneClear(c1, occs, occN, minGap) then chosen = c1; break end
                        local c2 = -c1
                        if laneClear(c2, occs, occN, minGap) then chosen = c2; break end
                    end
                end
                if not chosen then
                    local bestDist = -1
                    for ring = 1, PATH_MAX_LANE do
                        for sign = 1, 2 do
                            local cand = ring * PATH_LANE_PX * (sign == 1 and direction or -direction)
                            local dMin = 1e9
                            for k = 1, occN do
                                local dd = cand - occs[k]
                                if dd < 0 then dd = -dd end
                                if dd < dMin then dMin = dd end
                            end
                            if dMin > bestDist then bestDist, chosen = dMin, cand end
                        end
                    end
                end
                local shift = chosen or (PATH_LANE_PX * direction)
                p.shift = shift
                p.sx, p.sy = -puy * shift, pux * shift
            end
            local ox, oy = p.sx or 0, p.sy or 0
            qxA[index], qyA[index] = px0 + ox, py0 + oy
            qlenA[index], quxA[index], quyA[index], qstepA[index] = plen, pux, puy, pStep
            local bx0 = floor((loX + ox - PATH_OVERLAP_PX) * invBucket)
            local bx1 = floor((hiX + ox + PATH_OVERLAP_PX) * invBucket)
            local by0 = floor((loY + oy - PATH_OVERLAP_PX) * invBucket)
            local by1 = floor((hiY + oy + PATH_OVERLAP_PX) * invBucket)
            for x = bx0, bx1 do
                local xKey = (x + 32768) * 65536 + 32768
                for y = by0, by1 do
                    local key = xKey + y
                    local bucket = cells[key]
                    if not bucket then
                        bucket = { gen = cellGen, n = 1, index }
                        cells[key] = bucket
                        cellKeyN = cellKeyN + 1
                    elseif bucket.gen ~= cellGen then
                        bucket.gen = cellGen
                        bucket.n = 1
                        bucket[1] = index
                    else
                        local bn = bucket.n + 1
                        bucket.n = bn
                        bucket[bn] = index
                    end
                end
            end
        end
    end
    sep.cellKeyN = cellKeyN
    sep.checkStamp = checkStamp

    for index = 1, sn do
        local p = pieces[index]
        local previous, following = pieces[index - 1], pieces[index + 1]
        if not p.rStart and p.ux and p.len <= PATH_LANE_PX * 3.0 and routePiecesMeet(previous, p)
            and routePiecesMeet(p, following) and previous.rStart and following.rStart
            and previous.len - rngHi[previous.rEnd] <= PATH_OVERLAP_PX
            and rngLo[following.rStart] <= PATH_OVERLAP_PX then
            rngTotal = rngTotal + 1
            rngLo[rngTotal], rngHi[rngTotal] = 0, p.len
            p.rStart, p.rEnd, p.shift = rngTotal, rngTotal, previous.shift
        end
        if p.rStart then
            if p.len < PATH_LANE_PX and not sharedAtJoin(previous, p, rngLo, rngHi) and not sharedAtJoin(p, following, rngLo, rngHi) then
                p.rStart, p.rEnd, p.sx, p.sy = nil, nil, nil, nil
            else
                p.sx, p.sy = -p.uy * p.shift, p.ux * p.shift
            end
        end
    end

    for index = 1, sn do
        local p = pieces[index]
        local rStart = p.rStart
        if rStart then
            local sx, sy = laneAtJoin(pieces[index - 1], p, rngLo, rngHi)
            local ex, ey = laneAtJoin(p, pieces[index + 1], rngLo, rngHi)
            local x, y = p.x0 + sx, p.y0 + sy
            local psx, psy, plen = p.sx, p.sy, p.len
            local taper = plen / 3
            if taper > PATH_LANE_PX then taper = PATH_LANE_PX end
            local dsx, dsy = sx - psx, sy - psy
            local startOff = dsx * dsx + dsy * dsy > 1.0
            local dex, dey = ex - psx, ey - psy
            local endOff = dex * dex + dey * dey > 1.0
            local rEnd = p.rEnd
            for ri = rStart, rEnd do
                local first, last = rngLo[ri], rngHi[ri]
                local spanHi = last
                if first > taper then x, y = stepSeparatedDraw(draw, p, x, y, first - taper, 0, 0) end
                if startOff and first < taper then first = taper end
                if endOff and last > plen - taper then last = plen - taper end
                if last >= first then
                    if first > 0.01 then x, y = stepSeparatedDraw(draw, p, x, y, first, psx, psy) end
                    if last < plen - 0.01 then x, y = stepSeparatedDraw(draw, p, x, y, last, psx, psy) end
                end
                if spanHi + taper < plen then x, y = stepSeparatedDraw(draw, p, x, y, spanHi + taper, 0, 0) end
            end
            stepSeparatedDraw(draw, p, x, y, plen, ex, ey)
        else
            draw(p, p.x0, p.y0, p.x1, p.y1)
        end
    end
end

local function clipEdge(p, q, t0, t1)
    if p == 0 then return q >= 0, t0, t1 end
    local r = q / p
    if p < 0 then
        if r > t1 then return false end
        if r > t0 then t0 = r end
    else
        if r < t0 then return false end
        if r < t1 then t1 = r end
    end
    return true, t0, t1
end

function DungeonRouteWindow.clipToView(x0, y0, x1, y1)
    local dx, dy = x1 - x0, y1 - y0
    local ok, t0, t1 = true, 0, 1
    ok, t0, t1 = clipEdge(-dx, x0 - view[1], t0, t1); if not ok then return nil end
    ok, t0, t1 = clipEdge(dx, view[1] + view[3] - x0, t0, t1); if not ok then return nil end
    ok, t0, t1 = clipEdge(-dy, y0 - view[2], t0, t1); if not ok then return nil end
    ok, t0, t1 = clipEdge(dy, view[2] + view[4] - y0, t0, t1); if not ok then return nil end
    return x0 + t0 * dx, y0 + t0 * dy, x0 + t1 * dx, y0 + t1 * dy
end

function DungeonRouteWindow.pathLegs(d)
    if not d or ns.db.showPath == false then return nil end
    local legs = ns.RoutePaths and ns.RoutePaths[d.key]
    if type(legs) ~= "table" or #legs == 0 then return nil end
    return legs
end

function DungeonRouteWindow.pathCurrentTo(d, legs, nextIndex, byId)
    local focus = DungeonRouteWindow.focusedQuestSpot and DungeonRouteWindow.focusedQuestSpot(d, unitState.selectedQuest)
    if focus and focus.step then
        for _, leg in ipairs(legs) do
            if leg.to == focus.step then return focus.step, true end
        end
    end
    local picked = unitState.selected and d.steps[unitState.selected]
    if picked then
        for _, leg in ipairs(legs) do
            if leg.to == picked.id then return leg.to, true end
        end

        return nil, true
    end
    local nextStep = nextIndex and d.steps[nextIndex]
    if nextStep then
        for _, leg in ipairs(legs) do
            if leg.to == nextStep.id then

                local also
                for k = nextIndex - 1, 1, -1 do
                    if ns.IsRouteStepCompleted(d, k) then break end
                    if ns.IsRouteStepVisibleOnFloor(d.steps[k]) then
                        also = also or {}
                        also[d.steps[k].id] = true
                    end
                end
                return leg.to, nil, also
            end
        end
    end
    for _, leg in ipairs(legs) do
        local i = byId[leg.to]
        if i and not ns.IsRouteStepCompleted(d, i) and ns.IsRouteStepVisibleOnFloor(d.steps[i]) then return leg.to end
    end
    return nil
end

function DungeonRouteWindow.plotPath(d, page, sc, nextIndex)
    local ctx = DungeonRouteWindow._pathCtx
    if not ctx then
        local pathCtx = {
            pieces = {}, piecePool = {}, prevPieceN = 0, pieceN = 0,
            stylePool = {}, styleN = 0,
            lastEndX = {}, lastEndY = {}, lastEndGen = {}, gen = 0,
            flowSegs = {}, flowPool = {}, prevFlowN = 0, flowN = 0,
            flowTotal = 0, flowCol = nil,
            flowObj = { segs = nil, total = 0, col = { 0, 0, 0 } },
            n = 0, nh = 0, sc = 1, outline = nil,
        }
        pathCtx.flowObj.segs = pathCtx.flowSegs
        pathCtx.queueFn = function(ax, ay, bx, by, style, dashed, bridge)
            ax, ay, bx, by = DungeonRouteWindow.clipToView(ax, ay, bx, by)
            if not ax then return end
            local pn = pathCtx.pieceN + 1
            pathCtx.pieceN = pn
            local slot = pathCtx.piecePool[pn]
            if not slot then slot = {}; pathCtx.piecePool[pn] = slot end
            local curSc = pathCtx.sc
            slot.x0, slot.y0 = (ax - view[1]) * curSc, -(ay - view[2]) * curSc
            slot.x1, slot.y1 = (bx - view[1]) * curSc, -(by - view[2]) * curSc
            slot.step = style.step
            slot.style = style
            slot.dashed = dashed
            slot.skipLanes = bridge
            slot.fixed = nil
            slot.dashPhase = nil
            pathCtx.pieces[pn] = slot
        end
        pathCtx.putFn = function(x0, y0, x1, y1, width, col, alpha, layer)
            local pn = pathCtx.n + 1
            pathCtx.n = pn
            local line = pathLines[pn]
            if not line then line = DungeonRouteWindow.pathLine(pn) end
            line:SetDrawLayer("BACKGROUND", layer)
            line:SetThickness(width)
            line:SetColorTexture(col[1], col[2], col[3], alpha)
            line:SetStartPoint("TOPLEFT", canvasFrame, x0, y0)
            line:SetEndPoint("TOPLEFT", canvasFrame, x1, y1)
            line:Show()
        end
        pathCtx.drawFn = function(p, x0, y0, x1, y1)
            local dx, dy = x1 - x0, y1 - y0
            local len = math.sqrt(dx * dx + dy * dy)
            if len <= 0 then return end
            local style = p.style
            local col, alpha, width = style.col, style.alpha, style.width
            local nh = pathCtx.nh + 1
            pathCtx.nh = nh
            local hit = pathHits[nh]
            if not hit then hit = {}; pathHits[nh] = hit end
            hit[1], hit[2], hit[3], hit[4], hit[5] = x0, y0, x1, y1, p.step
            local put = pathCtx.putFn
            if p.dashed then
                local ux, uy = dx / len, dy / len
                local t0 = p.dashPhase or 0
                while t0 < len do
                    local current = t0 > 0 and t0 or 0
                    local t1 = t0 + DASH_ON
                    if t1 > len then t1 = len end
                    if t1 > current then
                        local ax, ay = x0 + ux * current, y0 + uy * current
                        local bx, by = x0 + ux * t1, y0 + uy * t1
                        local dw = p.skipLanes and (width - 1 > 2 and width - 1 or 2) or width
                        put(ax, ay, bx, by, dw, col, alpha, 2)
                        if style.trail and not p.skipLanes then
                            style.trail.dashOff = DASH_OFF
                            DungeonRouteWindow.collectEstimate(style.trail, ax, ay, bx, by, true)
                        end
                    end
                    t0 = t0 + DASH_ON + DASH_OFF
                end
                p.dashPhase = t0 - len - DASH_ON - DASH_OFF
            else
                if not style.done then put(x0, y0, x1, y1, width + 2, pathCtx.outline, alpha * 0.55, 1) end
                put(x0, y0, x1, y1, width, col, alpha, 2)
                if style.trail then DungeonRouteWindow.collectEstimate(style.trail, x0, y0, x1, y1) end
            end
            if style.current then
                local fn = pathCtx.flowN + 1
                pathCtx.flowN = fn
                local fslot = pathCtx.flowPool[fn]
                if not fslot then fslot = {}; pathCtx.flowPool[fn] = fslot end
                fslot.x0, fslot.y0 = x0, y0
                fslot.ux, fslot.uy = dx / len, dy / len
                fslot.len, fslot.cum = len, pathCtx.flowTotal
                pathCtx.flowSegs[fn] = fslot
                pathCtx.flowTotal = pathCtx.flowTotal + len
                pathCtx.flowCol = col
            end
        end
        DungeonRouteWindow._pathCtx = pathCtx
        ctx = pathCtx
    end

    ctx.n, ctx.nh = 0, 0
    ctx.pieceN, ctx.styleN = 0, 0
    ctx.flowN, ctx.flowTotal, ctx.flowCol = 0, 0, nil
    ctx.sc = sc

    local legs = page and not page.flow and DungeonRouteWindow.pathLegs(d)
    local loc = ns and ns.PlayerLocation
    local navPath = (page and not page.flow and d == unitState.current and not unitState.edit
        and ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false and loc and loc.GetNavPath)
        and loc.GetNavPath(d, unitState.selected or nextIndex) or nil
    local trail = (not navPath) and legs and DungeonRouteWindow.routeEstimate and DungeonRouteWindow.routeEstimate(d, legs, page) or nil
    if trail then
        trail.x, trail.y = (trail.x - view[1]) * sc, -(trail.y - view[2]) * sc
        if trail.x < 0 or trail.y > 0 or trail.x > view[3] * sc or -trail.y > view[4] * sc then trail = nil end
    end
    local queue = ctx.queueFn
    local routeMode = ns.GetRouteMode and ns.GetRouteMode() or (ns.db and ns.db.showPath == false and "off" or "all")
    local bossOnly = (routeMode == "boss")
    if legs and not (bossOnly and navPath) then
        local byId = d.stepIndexById
        if not byId then
            byId = {}
            for i, s in ipairs(d.steps) do byId[s.id] = i end
            d.stepIndexById = byId
        end
        local currentTo, picked, also = DungeonRouteWindow.pathCurrentTo(d, legs, nextIndex, byId)
        local gen = ctx.gen + 1
        ctx.gen = gen
        local lastEndX, lastEndY, lastEndGen = ctx.lastEndX, ctx.lastEndY, ctx.lastEndGen
        local stylePool = ctx.stylePool
        local styleN = 0
        local bridgeMinSq = BRIDGE_MIN_PX * BRIDGE_MIN_PX
        local sc2 = sc * sc
        local minSegSq = MIN_SEG_PX * MIN_SEG_PX
        local pageKey = page.key
        local steps = d.steps
        for li = 1, #legs do
            local leg = legs[li]
            local to = leg.to
            local skipBossFilter = bossOnly and (to ~= currentTo and not (also ~= nil and also[to] == true))
            local i = byId[to]
            local stepRef = i and steps[i]
            local pts = leg.pts
            if not skipBossFilter and stepRef and leg.page == pageKey and type(pts) == "table" and #pts >= 4 and ns.IsRouteStepVisibleOnFloor(stepRef) then
                local done = ns.IsRouteStepCompleted(d, i)
                local current = (not navPath) and (to == currentTo or (also ~= nil and also[to] == true)) and (picked or not done)
                if current then done = false end
                local col = done and PATH_DONE or DungeonRouteWindow.pathColor(i)
                local alpha = navPath and (done and 0.16 or 0.36) or (done and 0.22 or (current and 0.95 or 0.55))
                styleN = styleN + 1
                local style = stylePool[styleN]
                if not style then style = {}; stylePool[styleN] = style end
                style.step = i
                style.done = done
                style.current = current
                style.col = col
                style.alpha = alpha
                style.width = current and 4 or 2
                style.trail = (trail and trail.leg == leg) and trail or nil

                if lastEndGen[to] == gen and not leg.noGapConnector then
                    local wx, wy = lastEndX[to], lastEndY[to]
                    local gx, gy = pts[1] - wx, pts[2] - wy
                    if gx * gx + gy * gy > bridgeMinSq then
                        queue(wx, wy, pts[1], pts[2], style, true, true)
                    end
                end
                local nPts = #pts
                lastEndGen[to] = gen
                lastEndX[to], lastEndY[to] = pts[nPts - 1], pts[nPts]
                local outSet = leg._outSet
                if outSet == nil then
                    if leg.out and #leg.out > 0 then
                        outSet = {}
                        for oi = 1, #leg.out do outSet[leg.out[oi]] = true end
                    else
                        outSet = false
                    end
                    leg._outSet = outSet
                end
                local ax, ay = pts[1], pts[2]
                local last = nPts - 1
                local dashed = false
                for k = 3, last, 2 do
                    local bx, by = pts[k], pts[k + 1]
                    local dx, dy = bx - ax, by - ay
                    dashed = dashed or (outSet and outSet[(k - 1) * 0.5])
                    if k == last or (dx * dx + dy * dy) * sc2 >= minSegSq then
                        queue(ax, ay, bx, by, style, dashed)
                        ax, ay, dashed = bx, by, false
                    end
                end
            end
        end
        ctx.styleN = styleN
    end
    local put = ctx.putFn
    DungeonRouteWindow.PATH_COLORS = DungeonRouteWindow.PATH_COLORS or {
        outline = { 0, 0, 0 },
        navEdge = { 0.01, 0.14, 0.18 },
        navBody = { 0.08, 0.96, 0.88 },
        navCore = { 0.90, 1.00, 1.00 },
        navDrop = { 1.00, 0.66, 0.14 },
        navPortal = { 0.78, 0.42, 1.00 },
        navFloor = { 0.36, 0.82, 1.00 },
    }
    local pCols = DungeonRouteWindow.PATH_COLORS
    ctx.outline = pCols.outline
    local pieces = ctx.pieces
    for i = ctx.pieceN + 1, ctx.prevPieceN do pieces[i] = nil end
    ctx.prevPieceN = ctx.pieceN
    DungeonRouteWindow.drawSeparatedRoutes(pieces, ctx.drawFn)
    if navPath and navPath.n >= 2 and loc and loc.ProjectToPage then
        local navEdge, navBody, navCore = pCols.navEdge, pCols.navBody, pCols.navCore
        local navDrop, navPortal, navFloor = pCols.navDrop, pCols.navPortal, pCols.navFloor
        local pts = navPath.pts
        local flowPool, flowSegs = ctx.flowPool, ctx.flowSegs
        local v1, v2 = view[1], view[2]
        for k = 1, navPath.n - 1 do
            local a, b = pts[k], pts[k + 1]
            local au, av = loc.ProjectToPage(d, page.key, a.page, a.u, a.v, 1, 0)
            local bu, bv = loc.ProjectToPage(d, page.key, b.page, b.u, b.v, 1, 0)
            if au and av and bu and bv then
                local cx0, cy0, cx1, cy1 = DungeonRouteWindow.clipToView(au, av, bu, bv)
                if cx0 then
                    local x0, y0 = (cx0 - v1) * sc, -(cy0 - v2) * sc
                    local x1, y1 = (cx1 - v1) * sc, -(cy1 - v2) * sc
                    local dx, dy = x1 - x0, y1 - y0
                    local len = math.sqrt(dx * dx + dy * dy)
                    if len >= 0.5 then
                        local ek = b.edgeKind or ((b.jump or a.page ~= b.page) and (a.page ~= b.page and 3 or 2) or 0)
                        if ek ~= 0 or b.jump or a.page ~= b.page then
                            local col = (ek == 1 and navDrop) or (ek == 2 and navPortal) or (ek == 3 and navFloor) or navBody
                            local ux, uy = dx / len, dy / len
                            local t0 = 0
                            while t0 < len do
                                local t1 = t0 + DASH_ON
                                if t1 > len then t1 = len end
                                put(x0 + ux * t0, y0 + uy * t0, x0 + ux * t1, y0 + uy * t1, 3.0, col, 0.92, 4)
                                t0 = t0 + DASH_ON + DASH_OFF
                            end
                        else
                            put(x0, y0, x1, y1, 7.0, navEdge, 0.92, 3)
                            put(x0, y0, x1, y1, 4.5, navBody, 0.98, 4)
                            put(x0, y0, x1, y1, 1.6, navCore, 0.95, 5)
                            local fn = ctx.flowN + 1
                            ctx.flowN = fn
                            local fslot = flowPool[fn]
                            if not fslot then fslot = {}; flowPool[fn] = fslot end
                            fslot.x0, fslot.y0 = x0, y0
                            fslot.ux, fslot.uy = dx / len, dy / len
                            fslot.len, fslot.cum = len, ctx.flowTotal
                            flowSegs[fn] = fslot
                            ctx.flowTotal = ctx.flowTotal + len
                            ctx.flowCol = navBody
                        end
                    end
                end
            end
        end
    elseif trail then
        DungeonRouteWindow.paintEstimate(trail, put)
    end
    for i = ctx.n + 1, #pathLines do pathLines[i]:Hide() end
    pathHits.n = ctx.nh
    local flowSegs = ctx.flowSegs
    for i = ctx.flowN + 1, ctx.prevFlowN do flowSegs[i] = nil end
    ctx.prevFlowN = ctx.flowN
    if ctx.flowCol then
        local fObj = ctx.flowObj
        local fc = ctx.flowCol
        fObj.total = ctx.flowTotal
        fObj.col[1] = (fc[1] + 1) * 0.5
        fObj.col[2] = (fc[2] + 1) * 0.5
        fObj.col[3] = (fc[3] + 1) * 0.5
        pathFlow = fObj
    else
        pathFlow = nil
    end
    DungeonRouteWindow.placePathFlow()
    if pathFlow and not pathFlowDriver and CreateFrame then
        pathFlowDriver = CreateFrame("Frame", nil, overlay)
        pathFlowDriver:SetScript("OnUpdate", function(self, elapsed)
            self.wait = (self.wait or 0) - elapsed
            if self.wait > 0 then return end
            self.wait = 0.033
            if pathFlow then DungeonRouteWindow.placePathFlow() else self:Hide() end
        end)
    end
    if pathFlowDriver then pathFlowDriver:SetShown(pathFlow ~= nil) end
end

function DungeonRouteWindow.pathStepAt(x, y)
    local best, bestD = nil, PATH_HIT_PX * PATH_HIT_PX
    for k = 1, pathHits.n or 0 do
        local h = pathHits[k]
        local dx, dy = h[3] - h[1], h[4] - h[2]
        local len2 = dx * dx + dy * dy
        local t = len2 > 0 and ((x - h[1]) * dx + (y - h[2]) * dy) / len2 or 0
        if t < 0 then t = 0 elseif t > 1 then t = 1 end
        local ex, ey = h[1] + t * dx - x, h[2] + t * dy - y
        local d2 = ex * ex + ey * ey
        if d2 < bestD then best, bestD = h[5], d2 end
    end
    return best
end

function DungeonRouteWindow.pathStepAtCursor()
    if not canvasFrame or (pathHits.n or 0) == 0 then return nil end
    local cx, cy = GetCursorPosition()
    local s = canvasFrame:GetEffectiveScale()
    local left, top = canvasFrame:GetLeft(), canvasFrame:GetTop()
    if not (cx and cy and s and s > 0 and left and top) then return nil end
    return DungeonRouteWindow.pathStepAt(cx / s - left, cy / s - top)
end

function DungeonRouteWindow.pathClick(button)
    local isManual = (button == "RightButton")
        or (button == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown())
        or (ns.RoomGuide and ns.RoomGuide.WantsClick(button))
    local d = unitState.viewed
    local locOn = (ns.IsPlayerLocEnabled and ns.IsPlayerLocEnabled())
        or (ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false)
    if isManual and d and d == unitState.current and not unitState.edit
        and locOn
        and ns.PlayerLocation and ns.PlayerLocation.SetManualPoint
        and canvasFrame and view then
        local cx, cy = GetCursorPosition()
        local s = canvasFrame:GetEffectiveScale()
        local sc = DungeonRouteWindow.calculateCanvasScale()
        local left, top = canvasFrame:GetLeft(), canvasFrame:GetTop()
        if cx and cy and s and s > 0 and sc and sc > 0 and left and top then
            local mapU = (cx / s - left) / sc + view[1]
            local mapV = (top - cy / s) / sc + view[2]
            if ns.PlayerLocation.SetManualPoint(d, unitState.shownPage, mapU, mapV) then
                if ns.RoomGuide then ns.RoomGuide.SetPicking(false) end
                ns.RefreshMap(true)
                return
            end
        end
    end
    if button ~= "LeftButton" then return end
    local index = DungeonRouteWindow.pathStepAtCursor()
    if not (d and index and d.steps and d.steps[index]) then return end
    unitState.selected, unitState.cardTrash = index, nil
    pathHoverIndex = nil
    ns.RefreshMap()
end

function DungeonRouteWindow.pathHoverEnd()
    pathHoverIndex = nil
    if canvasFrame and GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == canvasFrame then GameTooltip:Hide() end
end

function DungeonRouteWindow.pathHoverTick()
    if not (canvasFrame and canvasFrame:IsVisible()) then
        DungeonRouteWindow.pathHoverEnd()
        return
    end
    local d = unitState.viewed
    if ns.Map3D and ns.Map3D.Active(d) then return end
    if ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d) then return end
    local index = (not unitState.edit) and DungeonRouteWindow.pathStepAtCursor() or nil
    if index and not (d and d.steps and d.steps[index]) then index = nil end
    if index == pathHoverIndex then return end
    pathHoverIndex = index
    if index then
        GameTooltip:SetOwner(canvasFrame, "ANCHOR_CURSOR")
        GameTooltip:SetText(ns.ResolveRouteStepDisplayTitle(d, index) or "", 1, 0.84, 0.30)
        GameTooltip:AddLine(L.PATH_CLICK, 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    elseif GameTooltip:GetOwner() == canvasFrame then
        GameTooltip:Hide()
    end
end

function ns.PathCheck(delay)
    delay = math.max(1, tonumber(delay) or 2)
    local jobs = {}
    for _, d in ipairs(ns.Dungeons or {}) do
        local pages = DungeonRouteWindow.resolveDungeonFloorGeometry(d).pages or {}
        for index, p in ipairs(pages) do jobs[#jobs + 1] = { d = d, page = p, index = index } end
        if #pages == 0 then jobs[#jobs + 1] = { d = d } end
    end
    local wasPath = ns.db.showPath
    ns.db.showPath = true
    local out = { at = time(), rows = {} }
    ns.db.pathCheck = out
    local i = 0
    local function step()
        i = i + 1
        local job = jobs[i]
        if not job then
            ns.db.showPath = wasPath
            local bad = 0
            for _, r in ipairs(out.rows) do
                if r.problem then bad = bad + 1; ns.Print(r.name .. ": " .. r.problem) end
            end
            ns.Print(("path check: %d areas, %d with a problem"):format(#out.rows, bad))
            ns.RefreshMap()
            return
        end
        local d, page = job.d, job.page
        ns.ShowMap(d)
        if page then
            DungeonRouteWindow.selectFloor(d, page.key)
            unitState.selected = nil
            local view = navigation[d.key .. "/" .. page.key]
            if view then view.zoom = 1 end
        end
        ns.RefreshMap()
        local legs, steps = 0, 0
        if page then
            for _, leg in ipairs((ns.RoutePaths and ns.RoutePaths[d.key]) or {}) do
                if leg.page == page.key then legs = legs + 1 end
            end
            for index in ipairs(d.steps or {}) do
                if DungeonRouteWindow.stepOn(d, index, page.key) == page.key then steps = steps + 1 end
            end
        end
        local drawn = pathHits.n or 0
        local problem
        if not page then problem = "no map"
        elseif unitState.shownPage ~= page.key then problem = "area not shown"
        elseif legs > 0 and drawn == 0 then problem = "path data but no line drawn"
        elseif steps > 0 and legs == 0 then problem = "steps but no path data" end
        local name = translationHelper(d.name) .. " · " .. (page and DungeonRouteWindow.resolvePageName(page, job.index) or "-")
        out.rows[#out.rows + 1] = { key = d.key, page = page and page.key, name = name, steps = steps, legs = legs,
            drawn = drawn, problem = problem, shot = date("%H:%M:%S") }
        C_Timer.After(0.6, function() if type(Screenshot) == "function" then pcall(Screenshot) end end)
        C_Timer.After(delay, step)
    end
    step()
end

function ns.StepCheck(delay)
    delay = math.max(0.05, tonumber(delay) or 0.1)
    local jobs = {}
    for _, d in ipairs(ns.Dungeons or {}) do
        local legs = ns.RoutePaths and ns.RoutePaths[d.key]
        for index, stepRef in ipairs(d.steps or {}) do
            local pages, seen = {}, {}
            for _, leg in ipairs(legs or {}) do

                local pts, long = leg.pts or {}, 0
                for k = 3, #pts - 1, 2 do
                    long = long + math.sqrt((pts[k] - pts[k - 2]) ^ 2 + (pts[k + 1] - pts[k - 1]) ^ 2)
                end
                if leg.to == stepRef.id and long >= 5 and not seen[leg.page] then seen[leg.page] = true; pages[#pages + 1] = leg.page end
            end
            for _, pageKey in ipairs(pages) do jobs[#jobs + 1] = { d = d, index = index, page = pageKey, mode = "pick" } end
            if pages[1] then jobs[#jobs + 1] = { d = d, index = index, page = pages[1], mode = "next" } end
        end
    end
    local savedProgress, savedSelected, savedViewed = ns.char.progress, unitState.selected, unitState.viewed
    local savedPage, savedManual, savedPath = unitState.page, unitState.pageManual, ns.db.showPath
    ns.db.showPath = true
    local out = { at = time(), rows = {}, clicks = 0 }
    ns.db.stepCheck = out
    local i = 0
    local function finish()
        ns.char.progress = savedProgress
        ns.db.showPath = savedPath
        if savedViewed then ns.ShowMap(savedViewed) end
        unitState.selected, unitState.page, unitState.pageManual = savedSelected, savedPage, savedManual
        for _, row in ipairs(out.rows) do ns.Print(row) end
        ns.Print(("step check: %d clicks, %d with a problem"):format(out.clicks, #out.rows))
        ns.RefreshAll()
    end
    local function step()
        i = i + 1
        local job = jobs[i]
        if not job then finish(); return end
        local d, index = job.d, job.index
        local ok, err = pcall(function()
            local progress = { key = d.key, done = {}, history = {}, lastSeen = time() }
            if job.mode == "next" then
                for before = 1, index - 1 do progress.done[d.steps[before].id] = true end
            end
            ns.char.progress = progress
            if unitState.viewed ~= d then ns.ShowMap(d) end
            unitState.page, unitState.pageManual = job.page, true
            unitState.selected = job.mode == "pick" and index or nil
            ns.RefreshMap()
            out.clicks = out.clicks + 1
            local name = translationHelper(d.name) .. " · " .. translationHelper(d.steps[index].name)
            if unitState.shownPage ~= job.page then
                out.rows[#out.rows + 1] = name .. ": area " .. tostring(job.page) .. " not shown (" .. job.mode .. ")"
            elseif not pathFlow or (pathFlow.total or 0) <= 0 then
                out.rows[#out.rows + 1] = name .. ": no bright way on " .. tostring(job.page) .. " (" .. job.mode .. ")"
            end
        end)
        if not ok then out.rows[#out.rows + 1] = d.key .. " " .. tostring(index) .. ": " .. tostring(err) end
        C_Timer.After(delay, step)
    end
    step()
end

function DungeonRouteWindow.syncPathButton(d)
    DungeonRouteWindow.syncLegend(d)
end

local PLAYER_ARROW_TEX = "Interface\\Minimap\\MinimapArrow"
local playerMarker2D, playerRing2D, playerLocDriver2D
local partyDots2D = {}
local last2DLocPage, last2DLocSc, last2DLocLeg, last2DLocDist, last2DLocU, last2DLocV

function DungeonRouteWindow.showPlayerLocTooltip(owner, est)
    if not (owner and est and GameTooltip) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.PLAYER_LOC_TITLE or "Estimated Position", 0.25, 0.96, 0.90)
    local srcKey = "PLAYER_LOC_SRC_" .. tostring(est.source or "start")
    local srcLabel = L[srcKey] or est.source or ""
    if est.source == "odometer" and est.anchorSource and est.anchorSource ~= "odometer" then
        local baseLabel = L["PLAYER_LOC_SRC_" .. tostring(est.anchorSource)]
        if baseLabel then srcLabel = srcLabel .. " (" .. baseLabel .. ")" end
    end
    GameTooltip:AddLine(srcLabel, 1, 1, 1, true)
    if est.source == "gps3d" and est.floorSnapped and L.PLAYER_LOC_GPS_FLOOR then
        GameTooltip:AddLine(L.PLAYER_LOC_GPS_FLOOR, 0.35, 0.95, 0.72, true)
    elseif est.source ~= "gps3d" and ns.IndoorGPS and ns.IndoorGPS.GetStatus then
        local gst = ns.IndoorGPS.GetStatus()
        if gst and gst.yielded and L.PLAYER_LOC_GPS_YIELDED then
            GameTooltip:AddLine(L.PLAYER_LOC_GPS_YIELDED, 1.0, 0.80, 0.35, true)
        elseif gst and gst.apiBlocked and L.PLAYER_LOC_GPS_BLOCKED then
            GameTooltip:AddLine(L.PLAYER_LOC_GPS_BLOCKED, 1.0, 0.72, 0.32, true)
        end
    end
    local pct = math.floor((est.confidence or 0) * 100 + 0.5)
    local rad = math.floor((est.radiusYd or 12) + 0.5)
    if L.PLAYER_LOC_CONF then
        GameTooltip:AddLine(L.PLAYER_LOC_CONF:format(pct, rad), 0.78, 0.88, 0.94, true)
    end
    local d = unitState and unitState.viewed
    if d and ns.PlayerLocation and ns.PlayerLocation.GetNavPath then
        local nav = ns.PlayerLocation.GetNavPath(d)
        if nav and nav.targetId and nav.totalYd and nav.totalYd >= 2 then
            local byId = d.stepIndexById
            local ti = byId and byId[nav.targetId]
            local tName = ti and ns.ResolveRouteStepDisplayTitle and ns.ResolveRouteStepDisplayTitle(d, ti)
            if tName then
                GameTooltip:AddLine(("→ %s (~%d yd)"):format(tName, math.floor(nav.totalYd + 0.5)), 0.15, 0.96, 0.88)
            end
        end
    end
    if L.GPS_HINT_RIGHTCLICK then
        GameTooltip:AddLine(L.GPS_HINT_RIGHTCLICK, 0.65, 0.82, 1, true)
    elseif L.PLAYER_LOC_SHIFT then
        GameTooltip:AddLine(L.PLAYER_LOC_SHIFT, 0.65, 0.82, 1, true)
    end
    GameTooltip:Show()
end

function DungeonRouteWindow.createPlayerLocWidgets(parent, level)
    local ring = CreateFrame("Frame", nil, parent)
    ring:SetSize(28, 28)
    ring:SetFrameLevel(level)
    ring:EnableMouse(false)
    ring.outer = DungeonRouteWindow.applyCircularMask(ring, "BACKGROUND", 28, 1)
    ring.inner = DungeonRouteWindow.applyCircularMask(ring, "BACKGROUND", 24, 2)
    ring.findPulse = DungeonRouteWindow.applyCircularMask(ring, "BORDER", 32, 3)
    ring.findPulse:Hide()
    ring:Hide()

    local mark = CreateFrame("Frame", nil, parent)
    mark:SetSize(20, 20)
    mark:SetFrameLevel(level + 2)
    mark:EnableMouse(true)
    mark.back = DungeonRouteWindow.applyCircularMask(mark, "BORDER", 17, 1)
    mark.back:SetVertexColor(0.02, 0.08, 0.12, 0.78)
    mark.arrow = mark:CreateTexture(nil, "OVERLAY", nil, 3)
    mark.arrow:SetTexture(PLAYER_ARROW_TEX)
    mark.arrow:SetSize(18, 18)
    mark.arrow:SetPoint("CENTER")
    mark:SetScript("OnEnter", function(self)
        local d = unitState.viewed
        local est = d and ns.PlayerLocation and ns.PlayerLocation.GetEstimate and ns.PlayerLocation.GetEstimate(d)
        if est then DungeonRouteWindow.showPlayerLocTooltip(self, est) end
    end)
    mark:SetScript("OnLeave", GameTooltip_Hide)
    mark:Hide()
    return ring, mark
end

function DungeonRouteWindow.stylePlayerLocWidgets(ring, mark, anchor, ax, ay, diamPx, rotRad, est)
    local close = est and est.close
    local pal = ns.GetPlayerArrowPalette and ns.GetPlayerArrowPalette() or nil
    diamPx = math.max(20, math.min(96, diamPx or 26))
    ring:SetSize(diamPx, diamPx)
    ring.outer:SetSize(diamPx, diamPx)
    ring.inner:SetSize(math.max(14, diamPx - 3.5), math.max(14, diamPx - 3.5))
    if pal then
        local oc = close and pal.outer or pal.outerDim
        local ic = close and pal.inner or pal.innerDim
        local ac = close and pal.arrow or pal.arrowDim
        ring.outer:SetVertexColor(oc[1], oc[2], oc[3], oc[4])
        ring.inner:SetVertexColor(ic[1], ic[2], ic[3], ic[4])
        if pal.tex and mark.arrow.SetTexture then mark.arrow:SetTexture(pal.tex) end
        mark.arrow:SetVertexColor(ac[1], ac[2], ac[3], ac[4])
    elseif close then
        ring.outer:SetVertexColor(0.08, 0.98, 0.90, 0.50)
        ring.inner:SetVertexColor(0.04, 0.42, 0.45, 0.18)
        mark.arrow:SetVertexColor(0.92, 1.00, 1.00, 1.0)
    else
        ring.outer:SetVertexColor(0.18, 0.80, 0.88, 0.28)
        ring.inner:SetVertexColor(0.08, 0.35, 0.42, 0.11)
        mark.arrow:SetVertexColor(0.76, 0.94, 0.98, 0.95)
    end
    if ring.findPulse then
        local now = (type(GetTime) == "function" and GetTime()) or 0
        local untilAt = unitState.findMeUntil or 0
        if untilAt > now then
            local rem = untilAt - now
            local frac = 1 - (rem / 1.5)
            local wave = (frac * 2) % 1
            local psz = math.max(22, diamPx * (0.9 + wave * 1.45))
            local pc = (pal and pal.pulse) or { 0.12, 1.00, 0.92 }
            ring.findPulse:SetSize(psz, psz)
            ring.findPulse:SetVertexColor(pc[1], pc[2], pc[3], (1 - wave) * 0.78)
            ring.findPulse:Show()
        else
            ring.findPulse:Hide()
        end
    end
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", anchor, "TOPLEFT", ax, ay)
    ring:Show()

    mark:ClearAllPoints()
    mark:SetPoint("CENTER", anchor, "TOPLEFT", ax, ay)
    if mark.arrow.SetRotation then mark.arrow:SetRotation(rotRad or 0) end
    mark:Show()
end

function ns.SetFollowPlayer(on, quiet)
    if not ns.db then return false end
    local want = on == true
    ns.db.followPlayer = want
    if DungeonRouteWindow.syncFindMeButton then DungeonRouteWindow.syncFindMeButton() end
    if want and not quiet and ns.CenterOnPlayer then
        ns.CenterOnPlayer(true)
    end
    return want
end

function ns.CenterOnPlayer(withPulse)
    local d = unitState.current
    if not d then return false end
    if not containerFrame or not containerFrame:IsShown() then
        ns.ShowMap(d)
    end
    unitState.viewed = d
    unitState.cardTrash = nil
    unitState.selectedQuest = nil
    if withPulse ~= false then
        local now = (type(GetTime) == "function" and GetTime()) or 0
        unitState.findMeUntil = now + 1.5
    end

    local loc = ns.PlayerLocation
    local est = loc and loc.GetEstimate and loc.GetEstimate(d)
    local isOfficial = ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d) or false
    local is3D = (not isOfficial) and ns.Map3D and ns.Map3D.Active and ns.Map3D.Active(d) or false

    if est and est.active then
        if est.page and unitState.shownPage ~= "all" and unitState.shownPage ~= est.page then
            unitState.page, unitState.pageManual = est.page, true
            DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
        end
        if isOfficial and ns.OfficialMapView and ns.OfficialMapView.CenterOnPlayer then
            ns.OfficialMapView.CenterOnPlayer(d, est)
        elseif is3D and ns.Map3D and ns.Map3D.CenterOnPlayer then
            ns.Map3D.CenterOnPlayer(d, est)
        else
            local page = DungeonRouteWindow.resolveCurrentPage(d)
            local targetPageKey = (page and page.key) or est.page
            if targetPageKey and loc.ProjectToPage then
                local pu, pv = loc.ProjectToPage(d, targetPageKey, est.page, est.u, est.v, est.dirU, est.dirV)
                if pu and pv then
                    local navKey = d.key .. "/" .. targetPageKey
                    local cur = navigation[navKey]
                    local z = (cur and cur.zoom and cur.zoom > 1.05) and cur.zoom or 1.4
                    navigation[navKey] = { x = pu, y = pv, zoom = z }
                end
            end
        end
    end
    ns.RefreshMap(true)
    return true
end

function DungeonRouteWindow.createPartyLocDot(parent, level)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(14, 14)
    f:SetFrameLevel(level + 1)
    f:EnableMouse(true)
    f.combatRing = DungeonRouteWindow.applyCircularMask(f, "BACKGROUND", 17, 1)
    f.combatRing:SetVertexColor(1.0, 0.28, 0.16, 0.85)
    f.combatRing:Hide()
    f.rim = DungeonRouteWindow.applyCircularMask(f, "BORDER", 12, 1)
    f.rim:SetVertexColor(0, 0, 0, 0.84)
    f.core = DungeonRouteWindow.applyCircularMask(f, "OVERLAY", 8, 2)
    f.core:SetVertexColor(0.45, 0.85, 1.0, 1.0)
    f.arrow = f:CreateTexture(nil, "OVERLAY", nil, 3)
    f.arrow:SetTexture(PLAYER_ARROW_TEX)
    f.arrow:SetSize(13, 13)
    f.arrow:SetPoint("CENTER")
    f.arrow:Hide()
    f:SetScript("OnEnter", function(self)
        if not (self.peerName and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.peerName, self.cr or 0.5, self.cg or 0.9, self.cb or 1.0)
        GameTooltip:AddLine(L.PLAYER_LOC_PARTY or "Party member (est.)", 0.82, 0.88, 0.92, true)
        if self.peerDead then
            GameTooltip:AddLine("|cffff5555" .. (L.PARTY_STATUS_DEAD or "Dead") .. "|r", 1, 1, 1, true)
        elseif self.peerInCombat then
            GameTooltip:AddLine("|cffffaa44" .. (L.PARTY_STATUS_COMBAT or "In Combat") .. "|r", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    f:Hide()
    return f
end

function DungeonRouteWindow.stylePartyLocDot(dot, anchor, ax, ay, peer, rotRad)
    local cc = peer.classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[peer.classFile]
    local r, g, b = (cc and cc.r) or 0.45, (cc and cc.g) or 0.85, (cc and cc.b) or 1.0
    local isDead = peer.dead == true
    local inCombat = (peer.inCombat == true) and not isDead
    local mr, mg, mb, ma = r, g, b, 0.96
    if isDead then
        mr, mg, mb, ma = 0.62, 0.34, 0.34, 0.65
    end
    dot.peerName, dot.cr, dot.cg, dot.cb = peer.name, r, g, b
    dot.peerDead, dot.peerInCombat = isDead, inCombat
    if dot.rim then
        dot.rim:SetVertexColor(0, 0, 0, isDead and 0.55 or 0.84)
    end
    if dot.combatRing then
        if inCombat then
            dot.combatRing:SetVertexColor(1.0, 0.28, 0.16, 0.85)
            dot.combatRing:Show()
        else
            dot.combatRing:Hide()
        end
    end
    local rot = rotRad
    if rot == nil then
        if peer.dirU ~= nil and peer.dirV ~= nil then
            rot = math.atan2(-peer.dirU, -peer.dirV)
        elseif peer.heading ~= nil then
            rot = math.atan2(math.sin(peer.heading), math.cos(peer.heading))
        end
    end
    if rot ~= nil and dot.arrow then
        if dot.arrow.SetDesaturated then pcall(dot.arrow.SetDesaturated, dot.arrow, isDead) end
        dot.arrow:SetVertexColor(mr, mg, mb, ma)
        if dot.arrow.SetRotation then dot.arrow:SetRotation(rot) end
        dot.arrow:Show()
        if dot.core then dot.core:Hide() end
    else
        if dot.arrow then dot.arrow:Hide() end
        if dot.core then
            if dot.core.SetDesaturated then pcall(dot.core.SetDesaturated, dot.core, isDead) end
            dot.core:SetVertexColor(mr, mg, mb, ma)
            dot.core:Show()
        end
    end
    dot:ClearAllPoints()
    dot:SetPoint("CENTER", anchor, "TOPLEFT", ax, ay)
    dot:Show()
end

function DungeonRouteWindow.getMapCanvas() return canvasFrame end

local room2D = {}
-- Where a room point lands on the page that is shown now (nil on another floor).
function DungeonRouteWindow.projectRoom2D(run, u, v)
    local pu, pv = ns.PlayerLocation.ProjectToPage(room2D.d, room2D.pageKey, run.page, u, v)
    if not (pu and pv) then return nil end
    return (pu - view[1]) * room2D.sc, (pv - view[2]) * room2D.sc
end

function DungeonRouteWindow.hidePlayerLoc2D()
    if ns.RoomGuide then ns.RoomGuide.Hide("map") end
    if playerRing2D then playerRing2D:Hide() end
    if playerMarker2D then playerMarker2D:Hide() end
    DungeonRouteWindow._loc2dAx = nil
    for i = 1, #partyDots2D do partyDots2D[i]:Hide() end
    DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
end

function DungeonRouteWindow.plotPlayerLoc2D(d, page, sc, fromTick)
    last2DLocPage, last2DLocSc = page, sc
    local now = (type(GetTime) == "function" and GetTime()) or 0
    if DungeonRouteWindow.syncFindMeSensorDot
        and ((not fromTick) or (not DungeonRouteWindow._last2DSensorAt)
            or (now - DungeonRouteWindow._last2DSensorAt) >= 0.40
            or now < DungeonRouteWindow._last2DSensorAt) then
        DungeonRouteWindow._last2DSensorAt = now
        DungeonRouteWindow.syncFindMeSensorDot()
    end
    local loc = ns and ns.PlayerLocation
    if not (d and page and not page.flow and not page.unavailable and sc and sc > 0 and view and overlay
        and loc and loc.GetEstimate and loc.ProjectToPage
        and ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false and not unitState.edit) then
        DungeonRouteWindow.hidePlayerLoc2D()
        if playerLocDriver2D then playerLocDriver2D:Hide() end
        return
    end
    local est = loc.GetEstimate(d)
    if not (est and est.active) then
        DungeonRouteWindow.hidePlayerLoc2D()
        if playerLocDriver2D then playerLocDriver2D:Hide() end
        return
    end

    if not playerMarker2D and CreateFrame then
        playerRing2D, playerMarker2D = DungeonRouteWindow.createPlayerLocWidgets(overlay, overlay:GetFrameLevel() + 7)
        playerMarker2D:SetScript("OnMouseUp", function(_, button)
            if button == "RightButton" or (button == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown()) then
                DungeonRouteWindow.pathClick(button)
            end
        end)
    end
    if not playerLocDriver2D and CreateFrame then
        playerLocDriver2D = CreateFrame("Frame", nil, overlay)
        playerLocDriver2D.wait = 0
        playerLocDriver2D:SetScript("OnUpdate", function(self, elapsed)
            self.wait = self.wait - elapsed
            if self.wait > 0 then return end
            self.wait = 0.033
            local vd = unitState.viewed
            if not (vd and vd == unitState.current and last2DLocPage and last2DLocSc) then
                self:Hide()
                return
            end
            if ns.Map3D and ns.Map3D.Active and ns.Map3D.Active(vd) then return end
            if ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(vd) then return end
            if ns.PlayerLocation and ns.PlayerLocation.Step then
                ns.PlayerLocation.Step()
            end
            DungeonRouteWindow.plotPlayerLoc2D(vd, last2DLocPage, last2DLocSc, true)
            if DungeonRouteWindow.refreshCardNavInfo then
                DungeonRouteWindow.refreshCardNavInfo(vd)
            end
        end)
    end
    if playerLocDriver2D then playerLocDriver2D:Show() end

    local curPageKey = (page and page.key) or unitState.shownPage
    local trustedPage = loc.TrustedPage and loc.TrustedPage(est)
    local validAutoEst = trustedPage ~= nil and trustedPage == est.page
    local canAutoFloor = validAutoEst and ns.db and ns.db.autoFloor and not unitState.pageManual and not unitState.targetStep
    local canFollowFloor = est.page and est.page ~= "all"
        and ns.db and ns.db.followPlayer == true and not (canvasFrame and canvasFrame.pan)
        and curPageKey ~= "all"
    local floorSwitch = false
    if canAutoFloor or canFollowFloor then
        if curPageKey == est.page then
            DungeonRouteWindow.pendingAutoFloorPage = nil
            DungeonRouteWindow.pendingAutoFloorAt = nil
        else
            local geo = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
            if geo and DungeonRouteWindow.resolvePageByKey(geo, est.page) then
                if not curPageKey then
                    DungeonRouteWindow.pendingAutoFloorPage = nil
                    DungeonRouteWindow.pendingAutoFloorAt = nil
                    floorSwitch = true
                elseif DungeonRouteWindow.pendingAutoFloorPage ~= est.page then
                    DungeonRouteWindow.pendingAutoFloorPage = est.page
                    DungeonRouteWindow.pendingAutoFloorAt = now
                elseif (now - (DungeonRouteWindow.pendingAutoFloorAt or now)) >= AUTO_FLOOR_DEBOUNCE then
                    DungeonRouteWindow.pendingAutoFloorPage = nil
                    DungeonRouteWindow.pendingAutoFloorAt = nil
                    floorSwitch = true
                end
            else
                DungeonRouteWindow.pendingAutoFloorPage = nil
                DungeonRouteWindow.pendingAutoFloorAt = nil
            end
        end
    elseif DungeonRouteWindow.pendingAutoFloorPage then
        DungeonRouteWindow.pendingAutoFloorPage = nil
        DungeonRouteWindow.pendingAutoFloorAt = nil
    end
    if floorSwitch then
        unitState.page, unitState.pageManual = est.page, false
        last2DLocLeg, last2DLocDist = est.leg, est.distYd
        last2DLocU, last2DLocV = est.u, est.v
        if fromTick and ns.RefreshMap then
            ns.RefreshMap(true)
            return
        end
    end

    local useLiveDir = (est.source == "gps3d" or est.liveFacing == true)
    local nav = nil
    if not (useLiveDir and est.dirU and est.dirV) and loc.GetNavPath then
        nav = loc.GetNavPath(d)
    end
    local useDirU = (useLiveDir and est.dirU) or (nav and nav.dirU) or est.dirU
    local useDirV = (useLiveDir and est.dirV) or (nav and nav.dirV) or est.dirV
    local pu, pv, dirU, dirV = loc.ProjectToPage(d, page.key, est.page, est.u, est.v, useDirU, useDirV)
    if fromTick and ns.db and ns.db.followPlayer == true and not (canvasFrame and canvasFrame.pan) then
        if pu and pv then
            local navKey = DungeonRouteWindow._lastNavKey
            if DungeonRouteWindow._lastNavDKey ~= d.key or DungeonRouteWindow._lastNavPKey ~= page.key or not navKey then
                navKey = d.key .. "/" .. page.key
                DungeonRouteWindow._lastNavDKey = d.key
                DungeonRouteWindow._lastNavPKey = page.key
                DungeonRouteWindow._lastNavKey = navKey
            end
            local curNav = navigation[navKey]
            if curNav and curNav.zoom and curNav.zoom > 1.02 then
                local dx, dy = pu - (curNav.x or pu), pv - (curNav.y or pv)
                local screenErrSq = (dx * sc) * (dx * sc) + (dy * sc) * (dy * sc)
                if screenErrSq >= 100.0 and (now == 0 or not DungeonRouteWindow.last2DPanAt or (now - DungeonRouteWindow.last2DPanAt) >= 0.066) then
                    DungeonRouteWindow.last2DPanAt = now
                    curNav.x = (curNav.x or pu) + dx * 0.15
                    curNav.y = (curNav.y or pv) + dy * 0.15
                    ns.RefreshMap(true)
                    return
                end
            end
        end
    end
    local roomShown = false
    if ns.RoomGuide then
        room2D.d, room2D.pageKey, room2D.sc = d, page.key, sc
        roomShown = ns.RoomGuide.Paint("map", overlay, "BACKGROUND", est, DungeonRouteWindow.projectRoom2D,
            page.key, view[1], view[2], view[3] * 4096 + sc)
        if not fromTick or DungeonRouteWindow._room2D ~= est.room then
            DungeonRouteWindow._room2D = est.room
            ns.RoomGuide.Sync()
        end
    end
    if not roomShown and pu and pv and pu >= view[1] and pu <= view[1] + view[3] and pv >= view[2] and pv <= view[2] + view[4] then
        local ax, ay = (pu - view[1]) * sc, -(pv - view[2]) * sc
        local pageScale = 1
        if page.key == "all" and d.bliz and d.bliz.all and d.bliz.all.offsets then
            local off = d.bliz.all.offsets[est.page]
            if off and off[3] then pageScale = off[3] end
        end
        local diam = (est.radiusYd or 12) * (est.pxPerYd or 1.5) * pageScale * sc * 2
        local rot = math.atan2(-(dirU or 0), -(dirV or -1))
        local isClose = est.close == true
        local changed = (not fromTick) or (not playerMarker2D:IsShown())
            or (not DungeonRouteWindow._loc2dAx)
            or math.abs(ax - DungeonRouteWindow._loc2dAx) >= 0.35
            or math.abs(ay - (DungeonRouteWindow._loc2dAy or 0)) >= 0.35
            or math.abs(rot - (DungeonRouteWindow._loc2dRot or 0)) >= 0.015
            or math.abs(diam - (DungeonRouteWindow._loc2dDiam or 0)) >= 0.5
            or (DungeonRouteWindow._loc2dClose ~= isClose)
        if changed then
            DungeonRouteWindow._loc2dAx, DungeonRouteWindow._loc2dAy = ax, ay
            DungeonRouteWindow._loc2dRot, DungeonRouteWindow._loc2dDiam = rot, diam
            DungeonRouteWindow._loc2dClose = isClose
            DungeonRouteWindow.stylePlayerLocWidgets(playerRing2D, playerMarker2D, canvasFrame, ax, ay, diam, rot, est)
        end
    else
        playerRing2D:Hide()
        playerMarker2D:Hide()
        DungeonRouteWindow._loc2dAx = nil
    end

    local shownPeers = 0
    if loc.GetPartyEstimates and ns.db.sharePlayerLoc ~= false then
        local peers, pCount = loc.GetPartyEstimates(d)
        for i = 1, (pCount or 0) do
            local peer = peers[i]
            local hasDir = (peer.dirU ~= nil and peer.dirV ~= nil) or (peer.heading ~= nil)
            local rawDU, rawDV = peer.dirU, peer.dirV
            if (rawDU == nil or rawDV == nil) and peer.heading ~= nil then
                rawDU, rawDV = -math.sin(peer.heading), -math.cos(peer.heading)
            end
            local xu, xv, xdu, xdv = loc.ProjectToPage(d, page.key, peer.page, peer.u, peer.v, rawDU or 1, rawDV or 0)
            if xu and xv and xu >= view[1] and xu <= view[1] + view[3] and xv >= view[2] and xv <= view[2] + view[4] then
                shownPeers = shownPeers + 1
                local dot = partyDots2D[shownPeers]
                if not dot then
                    dot = DungeonRouteWindow.createPartyLocDot(overlay, overlay:GetFrameLevel() + 7)
                    partyDots2D[shownPeers] = dot
                end
                local rot = hasDir and math.atan2(-(xdu or rawDU or 0), -(xdv or rawDV or -1)) or nil
                DungeonRouteWindow.stylePartyLocDot(dot, canvasFrame, (xu - view[1]) * sc, -(xv - view[2]) * sc, peer, rot)
            end
        end
    end
    for i = shownPeers + 1, #partyDots2D do partyDots2D[i]:Hide() end

    local latMoved = (est.source == "gps3d" or est.free2d == true)
        and (not last2DLocU or math.abs((est.u or 0) - last2DLocU) >= 14 or math.abs((est.v or 0) - last2DLocV) >= 14)
    if latMoved or last2DLocLeg ~= est.leg or not last2DLocDist or math.abs((est.distYd or 0) - last2DLocDist) >= 10 then
        if not fromTick or now == 0 or not DungeonRouteWindow.last2DRedrawAt or (now - DungeonRouteWindow.last2DRedrawAt) >= 0.22 then
            last2DLocLeg, last2DLocDist = est.leg, est.distYd
            last2DLocU, last2DLocV = est.u, est.v
            if fromTick and DungeonRouteWindow.plotPath then
                DungeonRouteWindow.last2DRedrawAt = now
                DungeonRouteWindow.plotPath(d, page, sc, ns.ResolveNextIncompleteStep(d))
            end
        end
    end
end

function DungeonRouteWindow.dismissMapLayer()
    for _, resolvedValue in ipairs(markers) do
        if resolvedValue.SetScale then pcall(resolvedValue.SetScale, resolvedValue, 1.0) end
        resolvedValue._savedLevel = false
        resolvedValue:Hide()
        resolvedValue.leader:Hide()
    end
    for _, resolvedValue in ipairs(alts) do resolvedValue:Hide() end
    for _, resolvedValue in ipairs(links) do resolvedValue:Hide();resolvedValue.leader:Hide() end
    for _, resolvedValue in ipairs(portalMarks) do resolvedValue:Hide() end
    for _, resolvedValue in ipairs(questSpotPins) do resolvedValue:Hide() end
    for _, matchRef in ipairs(masks) do matchRef.outer:Hide(); matchRef.inner:Hide() end
    for _, ln in ipairs(pathLines) do ln:Hide() end
    pathFlow = nil
    if pathFlowDriver then pathFlowDriver:Hide() end
    for _, dot in ipairs(pathDots) do dot.back:Hide(); dot.core:Hide() end
    pathHits.n = 0
    entranceMark:Hide()
    DungeonRouteWindow.hidePlayerLoc2D()
    if playerLocDriver2D then playerLocDriver2D:Hide() end
end

function DungeonRouteWindow.resolvePageIndex(d, pageKey)
    if not d or not pageKey then return nil, 0 end
    local pages = DungeonRouteWindow.resolveDungeonFloorGeometry(d).pages or {}
    if #pages < 2 then return nil, #pages end
    for entryIndex, p in ipairs(pages) do
        if p.key == pageKey then return entryIndex, #pages end
    end
    return nil, #pages
end

function DungeonRouteWindow.resolveRowTag(step, d, index)
    local base = ""
    if step.outside then base = L.OUTSIDE
    elseif step.unconfirmed and step.kind ~= "fork" then base = L.UNCONFIRMED
    elseif step.kind == "rare" then base = L.KIND_rare
    elseif step.optional then base = L.OPTIONAL
    elseif step.kind ~= "boss" then base = L["KIND_" .. step.kind] or "" end
    local spage = d and index and DungeonRouteWindow.stepGeo(d, index)
    local fIdx = DungeonRouteWindow.resolvePageIndex(d, spage)
    if fIdx then
        local fLabel = (L.AREA_SHORT or "지역 %d"):format(fIdx)
        local allKey = DungeonRouteWindow.allKey(d)
        local lit = spage == unitState.shownPage or (allKey ~= nil and unitState.shownPage == allKey)
        local fTag = lit and ("|cffea837e" .. fLabel .. "|r") or ("|cff6e7f8d" .. fLabel .. "|r")
        if base ~= "" then return fTag .. " " .. base end
        return fTag
    end
    return base
end

function DungeonRouteWindow.resolveLootBtn(entryKey)
    local buttonWidget = lootBtns[entryKey]
    if buttonWidget then return buttonWidget end
    buttonWidget = CreateFrame("Button", nil, lootBar)
    buttonWidget:SetSize(22, 22)
    buttonWidget.icon = buttonWidget:CreateTexture(nil, "ARTWORK"); buttonWidget.icon:SetAllPoints()
    buttonWidget.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    buttonWidget.border = buttonWidget:CreateTexture(nil, "BACKGROUND")
    buttonWidget.border:SetPoint("TOPLEFT", -1, 1); buttonWidget.border:SetPoint("BOTTOMRIGHT", 1, -1)
    buttonWidget.border:SetColorTexture(1, 1, 1, 0)
    local hlVal = buttonWidget:CreateTexture(nil, "HIGHLIGHT"); hlVal:SetAllPoints(); hlVal:SetColorTexture(1, 1, 1, 0.25)
    buttonWidget.wishStar = buttonWidget:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    buttonWidget.wishStar:SetPoint("TOPRIGHT", 2, 2)
    buttonWidget.wishStar:SetText("|cff4eff78★|r")
    buttonWidget.wishStar:Hide()
    buttonWidget:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    buttonWidget:SetScript("OnEnter", DungeonRouteWindow.resolveLootOnEnter)
    buttonWidget:SetScript("OnLeave", GameTooltip_Hide)
    buttonWidget:SetScript("OnClick", DungeonRouteWindow.resolveLootOnClick)
    lootBtns[entryKey] = buttonWidget
    return buttonWidget
end

local lootFrom

function DungeonRouteWindow.resolveLootFilterLabel()
    local mode = ns.ForeverCompanion and ns.ForeverCompanion.lootFilter or "all"
    if mode == "usable" and rawget(L, "LOOT_FILTER_CLASS") then return L.LOOT_FILTER_CLASS end
    if mode == "wish" and rawget(L, "LOOT_FILTER_WISH") then return L.LOOT_FILTER_WISH end
    if mode == "all" and rawget(L, "LOOT_FILTER_ALL") then return L.LOOT_FILTER_ALL end
    if ns.ForeverCompanion and ns.ForeverCompanion.GetLootFilterLabel then
        return ns.ForeverCompanion.GetLootFilterLabel(mode)
    end
    return rawget(L, "LOOT_FILTER_ALL") or "All"
end

function DungeonRouteWindow.plotLoot(ids, label, from)
    lootFrom = from
    local filterActive = ns.ForeverCompanion and ns.ForeverCompanion.lootFilter ~= "all"
    if lootBar and lootBar.filterBtn then
        lootBar.filterBtn:SetText(DungeonRouteWindow.resolveLootFilterLabel())
    end
    if (not ids or #ids == 0) and not filterActive then lootBar:Hide(); return 0 end
    ids = ids or {}
    lootBar:Show()
    local perRow = math.floor(LIST_CONTENT_W / 24)
    local settled, grandTotal = ns.ItemProgress(ids)
    if settled < grandTotal then label = label .. (" |cff66b3ff%s|r"):format(L.ITEMS_LOADING:format(settled, grandTotal)) end
    local filterW = (lootBar and lootBar.filterBtn and (not lootBar.filterBtn.IsShown or lootBar.filterBtn:IsShown()))
        and (DungeonRouteWindow.getSafeFrameWidth(lootBar.filterBtn, 54) + 10) or 4
    local labelW = math.max(80, LIST_CONTENT_W - 4 - filterW)
    local labelHeight = math.max(20, DungeonRouteWindow.resolveTextHeight(lootLabel, label, labelW))
    for entryKey, entityID in ipairs(ids) do
        local buttonWidget = DungeonRouteWindow.resolveLootBtn(entryKey)
        buttonWidget.id = entityID
        buttonWidget.from = lootFrom and lootFrom[entityID]
        local _, _, priorityQueue, iconTex = ns.ItemInfo(entityID)
        buttonWidget.icon:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
        DungeonRouteWindow.resolveQualityBorder(buttonWidget.border, priorityQueue)
        if buttonWidget.wishStar and ns.ForeverCompanion then
            local wished = ns.ForeverCompanion.IsWishlisted(entityID)
            buttonWidget.wishStar:SetShown(wished)
            if wished then buttonWidget.border:SetColorTexture(0.24, 0.92, 0.45, 0.95) end
        end
        buttonWidget:ClearAllPoints()
        local rowWidget, columnIndex = math.floor((entryKey - 1) / perRow), (entryKey - 1) % perRow
        buttonWidget:SetPoint("TOPLEFT", lootBar, "TOPLEFT", 2 + columnIndex * 24, -labelHeight - 2 - rowWidget * 24)
        buttonWidget:EnableMouseWheel(true)
        buttonWidget:SetScript("OnMouseWheel", DungeonRouteWindow.listWheel)
        buttonWidget:Show()
    end
    for subIndex = #ids + 1, #lootBtns do lootBtns[subIndex]:Hide() end
    local height = labelHeight + 2 + math.ceil(#ids / perRow) * 24
    lootBar:SetHeight(height)
    return height + 4
end

function DungeonRouteWindow.dismissTrashBtns() for _, buttonWidget in ipairs(trashBtns) do buttonWidget:Hide() end end

function DungeonRouteWindow.alignRouteRow(rowEntry, rowH, textH, usePortrait, done)
    local singleLine = (textH or 12) <= 16
    local lineCY = singleLine and (-math.floor(rowH * 0.5 + 0.5)) or -10
    local iconCX = 10
    local pBg = rawget(rowEntry, "pBg")
    local pRing = rawget(rowEntry, "pRing")
    if usePortrait and pBg then
        pBg:ClearAllPoints()
        pBg:SetPoint("CENTER", rowEntry, "TOPLEFT", iconCX, lineCY)
    end
    rowEntry.mark:ClearAllPoints()
    rowEntry.mark:SetPoint("CENTER", rowEntry, "TOPLEFT", iconCX, lineCY)
    rowEntry.dot:ClearAllPoints()
    rowEntry.dot:SetPoint("CENTER", rowEntry, "TOPLEFT", iconCX, lineCY)
    rowEntry.check:ClearAllPoints()
    if usePortrait and done and pRing then
        rowEntry.check:SetSize(10, 10)
        if rowEntry.check.SetDrawLayer then rowEntry.check:SetDrawLayer("OVERLAY", 3) end
        rowEntry.check:SetPoint("CENTER", pRing, "BOTTOMRIGHT", -2, 2)
    else
        rowEntry.check:SetSize(13, 13)
        if rowEntry.check.SetDrawLayer then rowEntry.check:SetDrawLayer("OVERLAY", 2) end
        rowEntry.check:SetPoint("CENTER", rowEntry, "TOPLEFT", iconCX, lineCY)
    end
    rowEntry.num:ClearAllPoints()
    rowEntry.num:SetSize(16, 14)
    rowEntry.num:SetPoint("LEFT", rowEntry, "TOPLEFT", 20, lineCY)
    rowEntry.kicon:ClearAllPoints()
    rowEntry.kicon:SetSize(13, 13)
    rowEntry.kicon:SetPoint("CENTER", rowEntry, "TOPLEFT", 28, lineCY)
    rowEntry.name:ClearAllPoints()
    if singleLine then
        if rowEntry.name.SetJustifyV then rowEntry.name:SetJustifyV("MIDDLE") end
        rowEntry.name:SetPoint("LEFT", rowEntry, "TOPLEFT", 40, lineCY)
    else
        if rowEntry.name.SetJustifyV then rowEntry.name:SetJustifyV("TOP") end
        rowEntry.name:SetPoint("TOPLEFT", rowEntry, "TOPLEFT", 40, -3)
    end
    rowEntry.tag:ClearAllPoints()
    rowEntry.tag:SetHeight(14)
    rowEntry.tag:SetPoint("RIGHT", rowEntry, "TOPRIGHT", -2, lineCY)
    rowEntry._lineCY = lineCY
    rowEntry._iconCX = iconCX
end

function DungeonRouteWindow.plotRouteList(d, nextIndex)
    DungeonRouteWindow.beginList(d, "route")
    DungeonRouteWindow.dismissTrashBtns()
    local hideJunctions = d.key == "rfc"
    if hideJunctions and nextIndex then
        while d.steps[nextIndex] and d.steps[nextIndex].kind == "fork" do
            nextIndex = nextIndex + 1
        end
        if not d.steps[nextIndex] then nextIndex = nil end
    end
    local groups = d.trashGroups or {}
    local geo = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
    local multiFloor = #(geo.pages or {}) > 1
    local coordY, entryKey = 0, 0

    local start = geo.start
    if start and start.pos then
        entryKey = entryKey + 1
        local rowEntry = DungeonRouteWindow.resolveRow(entryKey)
        rowEntry.index, rowEntry.group, rowEntry.entrance = nil, nil, true
        rowEntry:SetAlpha(1)
        rowEntry:ClearAllPoints()
        rowEntry:SetPoint("TOPLEFT", 0, coordY)
        rowEntry.check:Hide(); rowEntry.kicon:Hide()
        if rawget(rowEntry, "pBg") then rowEntry.pBg:Hide() end
        if rawget(rowEntry, "pTex") then rowEntry.pTex:Hide() end
        if rawget(rowEntry, "pRing") then rowEntry.pRing:Hide() end
        rowEntry.num:SetText("")
        local doorOk = false
        for _, name in ipairs(DOOR_ATLAS) do
            if DungeonRouteWindow.setMarkAtlas(rowEntry.mark, name) then doorOk = true; break end
        end
        local c = CAT.entrance
        rowEntry.mark:SetDesaturated(false); rowEntry.mark:SetAlpha(1)
        rowEntry.mark:SetShown(doorOk)
        rowEntry.dot:SetVertexColor(c[1], c[2], c[3], 1); rowEntry.dot:SetShown(not doorOk)
        rowEntry.name:SetTextColor(c[1], c[2], c[3])
        local fIdx = multiFloor and DungeonRouteWindow.resolvePageIndex(d, start.page)
        local tagText = ""
        if fIdx then
            local allKey = DungeonRouteWindow.allKey(d)
            local lit = start.page == unitState.shownPage or (allKey ~= nil and unitState.shownPage == allKey)
            tagText = (lit and "|cffea837e" or "|cff6e7f8d") .. (L.AREA_SHORT or "%d"):format(fIdx) .. "|r"
        end
        rowEntry.tag:SetWidth(0)
        rowEntry.tag:SetText(tagText)
        local tagWidth = tagText ~= "" and math.min(84, DungeonRouteWindow.getSafeStringWidth(rowEntry.tag, 36)) or 0
        rowEntry.tag:SetWidth(tagWidth)
        local textH = DungeonRouteWindow.resolveTextHeight(rowEntry.name, L.LEG_ENTRANCE, math.max(60, LIST_CONTENT_W - 46 - tagWidth))
        local rowH = math.max(19, textH + 5)
        rowEntry:SetHeight(rowH)
        DungeonRouteWindow.alignRouteRow(rowEntry, rowH, textH, false, false)
        coordY = coordY - rowH
        rowEntry.bg:Hide()
        rowEntry:Show()
    end
    for index, step in ipairs(d.steps) do
        if (not hideJunctions or step.kind ~= "fork") and ns.IsRouteStepVisibleOnFloor(step) then
            entryKey = entryKey + 1
            local rowEntry = DungeonRouteWindow.resolveRow(entryKey)
            rowEntry.index, rowEntry.entrance = index, nil
            rowEntry:ClearAllPoints()
            rowEntry:SetPoint("TOPLEFT", 0, coordY)
            local done = ns.IsRouteStepCompleted(d, index)
            local spage = DungeonRouteWindow.stepGeo(d, index)
            local allKey = DungeonRouteWindow.allKey(d)
            local onShownFloor = (not multiFloor) or (not spage) or (spage == unitState.shownPage)
                or (allKey ~= nil and unitState.shownPage == allKey)
            rowEntry:SetAlpha((onShownFloor or unitState.selected == index) and 1 or 0.72)
            rowEntry.check:SetShown(done)
            local themeColor = CAT[DungeonRouteWindow.resolveCategory(step)]
            local rbn, ric = ns.ResolveBossEncounterOrderIndex(d, index), ns.ResolveStepCategoryIcon(step)
            rowEntry.num:SetText(rbn and tostring(rbn) or "")
            local rowTier, rowDispId = DungeonRouteWindow.resolveStepTier(d, index)
            local useRowPortrait = (rowDispId ~= nil and type(SetPortraitTextureFromCreatureDisplayID) == "function"
                and (step.kind == "boss" or step.kind == "rare" or step.kind == "npc"))
            local rowMinH = 19
            if useRowPortrait then
                local pBg = rawget(rowEntry, "pBg")
                local pTex = rawget(rowEntry, "pTex")
                local pRing = rawget(rowEntry, "pRing")
                if not pBg and rowEntry.CreateTexture then
                    pBg = rowEntry:CreateTexture(nil, "BORDER", nil, 1)
                    pBg:SetTexture(DungeonRouteWindow.MEDALLION_TEX.bg)
                    rowEntry.pBg = pBg
                end
                if not pTex and rowEntry.CreateTexture then
                    pTex = rowEntry:CreateTexture(nil, "ARTWORK", nil, 2)
                    if rowEntry.CreateMaskTexture and pTex.AddMaskTexture then
                        local pm = rowEntry:CreateMaskTexture()
                        pm:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                        pm:SetAllPoints(pTex)
                        pTex:AddMaskTexture(pm)
                        rowEntry.pMask = pm
                    else
                        pTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    end
                    rowEntry.pTex = pTex
                end
                if not pRing and rowEntry.CreateTexture then
                    pRing = rowEntry:CreateTexture(nil, "OVERLAY", nil, 1)
                    rowEntry.pRing = pRing
                end
                local pOk = false
                if pTex then
                    if rawget(rowEntry, "_portraitModel") == rowDispId then
                        pOk = true
                    else
                        pOk = pcall(SetPortraitTextureFromCreatureDisplayID, pTex, rowDispId)
                        rowEntry._portraitModel = pOk and rowDispId or false
                    end
                end
                if pOk then
                    local frSz = (rowTier == "final" and 20) or (rowTier == "boss" and 18) or 16
                    local faceSz = math.floor(frSz * 0.87 + 0.5)
                    rowMinH = (rowTier == "final" and 22) or 20
                    if pBg then
                        pBg:SetSize(faceSz, faceSz); pBg:Show()
                    end
                    pTex:ClearAllPoints(); pTex:SetPoint("CENTER", pBg or rowEntry, "CENTER", 0, 0)
                    pTex:SetSize(faceSz, faceSz)
                    if pTex.SetDesaturated then pcall(pTex.SetDesaturated, pTex, done and true or false) end
                    pTex:SetAlpha(done and 0.72 or 1)
                    pTex:Show()
                    if pRing then
                        pRing:ClearAllPoints(); pRing:SetPoint("CENTER", pTex, "CENTER", 0, 0)
                        pRing:SetTexture(DungeonRouteWindow.MEDALLION_TEX[rowTier] or DungeonRouteWindow.MEDALLION_TEX.boss)
                        pRing:SetSize(frSz, frSz)
                        if pRing.SetDesaturated then pcall(pRing.SetDesaturated, pRing, done and true or false) end
                        if done then pRing:SetVertexColor(0.58, 0.76, 0.64, 0.92)
                        elseif rowTier == "npc" then pRing:SetVertexColor(0.54, 0.86, 1.0, 1)
                        else pRing:SetVertexColor(1, 1, 1, 1) end
                        pRing:Show()
                    end
                    rowEntry.mark:Hide(); rowEntry.dot:Hide(); rowEntry.kicon:Hide()
                else
                    useRowPortrait = false
                end
            end
            if not useRowPortrait then
                rowEntry._portraitModel = false
                if rawget(rowEntry, "pBg") then rowEntry.pBg:Hide() end
                if rawget(rowEntry, "pTex") then rowEntry.pTex:Hide() end
                if rawget(rowEntry, "pRing") then rowEntry.pRing:Hide() end
                local rowAtlas = step.kind ~= "fork" and DungeonRouteWindow.setMarkAtlas(rowEntry.mark, DungeonRouteWindow.markAtlasFor(step))
                if rowAtlas then
                    rowEntry.mark:SetDesaturated(done and true or false)
                    if done then rowEntry.mark:SetVertexColor(0.6, 0.6, 0.6, 1) end
                    rowEntry.mark:SetAlpha(done and 0.5 or 1)
                    rowEntry.mark:Show(); rowEntry.dot:Hide(); rowEntry.kicon:Hide()
                else
                    rowEntry.mark:Hide()
                    rowEntry.dot:SetVertexColor(themeColor[1], themeColor[2], themeColor[3], 1)
                    rowEntry.dot:SetShown(not done and step.kind ~= "fork")
                    if not rbn and ric then rowEntry.kicon:SetTexture(ric); rowEntry.kicon:Show() else rowEntry.kicon:Hide() end
                end
            end
            if done then rowEntry.name:SetTextColor(0.55, 0.55, 0.55)
            elseif index == nextIndex then rowEntry.name:SetTextColor(1, 0.82, 0)
            elseif step.kind == "fork" then rowEntry.name:SetTextColor(0.7, 0.7, 0.7)
            elseif step.optional then rowEntry.name:SetTextColor(0.82, 0.7, 1)
            else rowEntry.name:SetTextColor(1, 1, 1) end
            rowEntry.group = nil
            local tagText = ns.BossMembers(d, index) or DungeonRouteWindow.resolveRowTag(step, d, index)
            rowEntry.tag:SetWidth(0)
            rowEntry.tag:SetText(tagText)
            local tagWidth = tagText ~= "" and math.min(92, math.ceil(DungeonRouteWindow.getSafeStringWidth(rowEntry.tag, 36)) + 4) or 0
            rowEntry.tag:SetWidth(tagWidth)
            local textH = DungeonRouteWindow.resolveTextHeight(rowEntry.name, translationHelper(step.name), math.max(60, LIST_CONTENT_W - 46 - tagWidth))
            local rowH = math.max(rowMinH, textH + 5)
            rowEntry:SetHeight(rowH)
            DungeonRouteWindow.alignRouteRow(rowEntry, rowH, textH, useRowPortrait, done)
            coordY = coordY - rowH
            rowEntry.bg:SetShown(unitState.selected == index)
            rowEntry:Show()
        end
    end

    for gkVal, greenVal in ipairs(groups) do
        entryKey = entryKey + 1
        local rowEntry = DungeonRouteWindow.resolveRow(entryKey)
        rowEntry.index, rowEntry.group, rowEntry.entrance = nil, gkVal, nil
        rowEntry:SetAlpha(1)
        rowEntry:ClearAllPoints()
        rowEntry:SetPoint("TOPLEFT", 0, coordY)
        rowEntry.check:Hide()
        rowEntry.mark:Hide()
        if rawget(rowEntry, "pBg") then rowEntry.pBg:Hide() end
        if rawget(rowEntry, "pTex") then rowEntry.pTex:Hide() end
        if rawget(rowEntry, "pRing") then rowEntry.pRing:Hide() end
        rowEntry.dot:SetVertexColor(0.6, 0.6, 0.6, 1); rowEntry.dot:Show()
        rowEntry.num:SetText("")
        rowEntry.kicon:SetTexture(TRASH_ICON); rowEntry.kicon:Show()
        rowEntry.name:SetTextColor(0.8, 0.8, 0.8)
        rowEntry.tag:SetWidth(0)
        rowEntry.tag:SetText(L.LOOT .. " " .. #greenVal.loot)
        local tagWidth = math.min(64, DungeonRouteWindow.getSafeStringWidth(rowEntry.tag, 42))
        rowEntry.tag:SetWidth(tagWidth)
        local textH = DungeonRouteWindow.resolveTextHeight(rowEntry.name, translationHelper(greenVal.name), math.max(60, LIST_CONTENT_W - 46 - tagWidth))
        local rowH = math.max(19, textH + 5)
        rowEntry:SetHeight(rowH)
        DungeonRouteWindow.alignRouteRow(rowEntry, rowH, textH, false, false)
        coordY = coordY - rowH
        rowEntry.bg:SetShown(unitState.cardTrash == gkVal)
        rowEntry:Show()
    end
    for subIndex = entryKey + 1, #rowWidgets do rowWidgets[subIndex]:Hide() end
    local tgVal = unitState.cardTrash and groups[unitState.cardTrash]
    local floorStep = (multiFloor and unitState.shownPage) and DungeonRouteWindow.resolveFirstStepOnPage(d, unitState.shownPage) or nil

    if floorStep and nextIndex and ns.IsRouteStepCompleted(d, floorStep) then floorStep = nil end
    local index = (d.steps[unitState.selected] and unitState.selected) or floorStep or nextIndex
    local step = index and d.steps[index]
    local trashName = tgVal and (translationHelper(tgVal.name) or L.TRASH_ALL)
    tipText:ClearAllPoints()
    tipText:SetPoint("TOPLEFT", 4, coordY - 6)
    local text
    if tgVal then
        text = "|cffffd100" .. trashName .. "|r\n" .. L.TRASH_TIP:format(#tgVal.loot)
    elseif step then
        text = "|cffffd100" .. ns.ResolveRouteStepDisplayTitle(d, index) .. "|r"
        local tip = translationHelper(step.tip)
        if tip and tip ~= "" then text = text .. "\n" .. tip end
        local tactic = DungeonRouteWindow.resolveStepTactic(d, step, tip)
        if tactic then text = text .. "\n|cff9fe6b8" .. (L.TACTIC_PREFIX or "핵심 공략:") .. "|r " .. tactic end
        local bossArea = ns.BossAreas and ns.BossAreas.stepArea(d, step)
        if bossArea then text = text .. "\n|cff8cccff" .. L.BOSS_AREA:format(bossArea) .. "|r" end
    else
        text = "|cff55ff55" .. L.DONE_ALL .. "|r"
    end
    coordY = coordY - 6 - DungeonRouteWindow.resolveTextHeight(tipText, text, LIST_CONTENT_W - 8) - 8
    lootBar:ClearAllPoints()
    lootBar:SetPoint("TOPLEFT", 0, coordY)
    local used
    if tgVal then
        used = DungeonRouteWindow.plotLoot(DungeonRouteWindow.filterExistingLoot(tgVal.loot), L.LOOT .. " · " .. trashName, tgVal.from)
    else
        local lootName = step and translationHelper(step.name)
        used = DungeonRouteWindow.plotLoot(DungeonRouteWindow.visibleStepLoot(step), L.LOOT .. (lootName and (" · " .. lootName) or ""))
    end
    DungeonRouteWindow.finishList(-coordY + used + 8)
    tipText:Show()
    for subIndex = 1, #qrows do qrows[subIndex]:Hide() end
    questNote:Hide()
end

function DungeonRouteWindow.plotQuestList(d)
    if ns.QuestPickupView and ns.QuestPickupView.Plot(d) then return end
    DungeonRouteWindow.beginList(d, "quest")
    DungeonRouteWindow.dismissTrashBtns()
    for subIndex = 1, #rowWidgets do rowWidgets[subIndex]:Hide() end
    tipText:Hide()
    DungeonRouteWindow.plotLoot(nil)
    local coordY, entryKey = ns.QuestPickupView and ns.QuestPickupView.Header(d) or 0, 0
    local brooch = d.key == "barrow-deeps" and DungeonRouteWindow.barrowBroochProgress() or nil
    local anyColor
    for _, priorityQueue in ipairs(d.quests or {}) do
        if ns.IsRouteStepVisibleOnFloor(priorityQueue) then
            entryKey = entryKey + 1
            local rowEntry = DungeonRouteWindow.resolveQuestRow(entryKey)
            rowEntry.q, rowEntry.goal = priorityQueue, nil
            if rowEntry.sel then rowEntry.sel:SetShown(unitState.selectedQuest == priorityQueue.id) end
            rowEntry:ClearAllPoints()
            rowEntry:SetPoint("TOPLEFT", 0, coordY)
            local stateEntry = DungeonRouteWindow.resolveQuestStatus(priorityQueue.id)
            if stateEntry == "done" then rowEntry.status:SetText("|cff55ff55" .. L.Q_DONE .. "|r")
            elseif stateEntry == "active" and questReady(priorityQueue.id) then
                rowEntry.status:SetText("|cff55ff55" .. L.Q_READY_TURN_IN .. "|r")
            elseif stateEntry == "active" then rowEntry.status:SetText("|cffffd100" .. L.Q_ACTIVE .. "|r")
            elseif priorityQueue.minLevel and (ns.CoerceSafeNumber(ns.UnwrapSafeValue(UnitLevel, "player")) or 0) < priorityQueue.minLevel then
                rowEntry.status:SetText("|cffff6666" .. L.Q_MINLEVEL:format(priorityQueue.minLevel) .. "|r")
            else
                local _, preDone, preTotal = DungeonRouteWindow.resolveQuestPrereqs(priorityQueue)
                if preTotal > 0 and preDone < preTotal then
                    rowEntry.status:SetText("|cffffaa44" .. (L.Q_PREREQ_SHORT or "Pre %d/%d"):format(preDone, preTotal) .. "|r")
                else
                    rowEntry.status:SetText("|cff999999" .. L.Q_MISSING .. "|r")
                end
            end
            local statusW = math.ceil(DungeonRouteWindow.getSafeStringWidth(rowEntry.status, 48))
            local questColor = ns.QuestColors.Of(d, priorityQueue.id)
            local indent = questColor and 6 or 0
            anyColor = anyColor or questColor
            ns.QuestColors.Bar(rowEntry, questColor)
            rowEntry.name:SetPoint("TOPLEFT", 2 + indent, 0)
            local nameHeight = DungeonRouteWindow.resolveTextHeight(rowEntry.name, ns.QuestTitle(priorityQueue), math.max(84, LIST_CONTENT_W - indent - math.max(54, statusW + 10)))
            local description = translationHelper(priorityQueue.giver)
            if brooch and (priorityQueue.id == 96265 or priorityQueue.id == 96266) then
                local preparation = DungeonRouteWindow.barrowBroochText(priorityQueue, brooch)
                if preparation then description = preparation .. "\n" .. (description or "") end
            end
            local giverHeight = DungeonRouteWindow.resolveTextHeight(rowEntry.giver, description, LIST_CONTENT_W - 10 - indent)
            local rowHeight = nameHeight + 2 + giverHeight + 6
            rowEntry:SetHeight(rowHeight)
            coordY = coordY - rowHeight
            rowEntry:Show()
            if unitState.selectedQuest == priorityQueue.id then
                for _, entry in ipairs(DungeonRouteWindow.questGoalRows(d, priorityQueue, stateEntry, brooch)) do
                    entryKey = entryKey + 1
                    local goal = DungeonRouteWindow.resolveQuestRow(entryKey)
                    goal.q, goal.goal = priorityQueue, entry.spot
                    goal.sel:SetShown(DungeonRouteWindow.focusedQuestSpot(d, priorityQueue.id) == entry.spot)
                    goal:ClearAllPoints()
                    goal:SetPoint("TOPLEFT", 0, coordY)
                    ns.QuestColors.Bar(goal, questColor)
                    goal.name:SetPoint("TOPLEFT", 2, 0)
                    if entry.state == "done" then
                        goal.status:SetText("|cff55ff55" .. L.Q_DONE .. "|r")
                    elseif entry.state == "pending" then
                        goal.status:SetText("|cffffd100" .. L.Q_GOAL_PENDING .. "|r")
                    else
                        goal.status:SetText("")
                    end
                    local width = math.ceil(DungeonRouteWindow.getSafeStringWidth(goal.status, 48))
                    local nameHeight = DungeonRouteWindow.resolveTextHeight(goal.name,
                        "    " .. (translationHelper(entry.spot.name) or ""), LIST_CONTENT_W - math.max(54, width + 12))
                    goal.giver:SetText("")
                    goal:SetHeight(nameHeight + 6)
                    coordY = coordY - nameHeight - 6
                    goal:Show()
                end
            end
        end
    end
    for subIndex = entryKey + 1, #qrows do qrows[subIndex]:Hide() end
    questNote:ClearAllPoints()
    questNote:SetPoint("TOPLEFT", 4, coordY - 6)
    local noteHeight = DungeonRouteWindow.resolveTextHeight(questNote, entryKey == 0 and L.NO_QUESTS
        or anyColor and (L.Q_NOTE .. "\n" .. L.Q_COLORS) or L.Q_NOTE, LIST_CONTENT_W - 8)
    DungeonRouteWindow.finishList(-coordY + 6 + noteHeight + 8)
    questNote:Show()
end

function DungeonRouteWindow.plotNotes(d)
    DungeonRouteWindow.beginList(d, "notes")
    for subIndex = 1, #rowWidgets do rowWidgets[subIndex]:Hide() end
    for subIndex = 1, #qrows do qrows[subIndex]:Hide() end
    questNote:Hide()
    local parts = {}
    for _, nodeEntry in ipairs(d.notes or {}) do parts[#parts + 1] = "• " .. translationHelper(nodeEntry) end
    for _,connection in ipairs(d.routeConnections or {}) do
        parts[#parts + 1] = translationHelper(connection.text)
    end
    local first, other = ns.GetDungeonEntrances(d)
    for _, e in ipairs({ first, other }) do
        local label = d.alternateEntrance and translationHelper(ns.EntranceName(d, e)) or L.LEG_ENTRANCE
        local line = ("|cff4fd96f%s|r %s (%.1f, %.1f)"):format(label, translationHelper(e.zone), e.x, e.y)
        if e.note then line = line .. "\n" .. translationHelper(e.note) end
        parts[#parts + 1] = line
    end
    local spirit = ns.GetSpiritShortcut and ns.GetSpiritShortcut(d) or nil
    if spirit then
        local slabel = translationHelper(ns.EntranceName(d, spirit))
        local sline = ("|cff7cd4ff%s|r %s (%.1f, %.1f)"):format(slabel, translationHelper(spirit.zone), spirit.x, spirit.y)
        if spirit.note then sline = sline .. "\n" .. translationHelper(spirit.note) end
        parts[#parts + 1] = sline
    end
    DungeonRouteWindow.plotLoot(nil)

    local groups = d.trashGroups or {}
    tipText:ClearAllPoints()
    tipText:SetPoint("TOPLEFT", 4, 0)
    local height = DungeonRouteWindow.resolveTextHeight(tipText, #parts > 0 and table.concat(parts, "\n\n") or L.NO_NOTES, LIST_CONTENT_W - 8)
    local coordY = -height - 10
    for entryKey, greenVal in ipairs(groups) do
        local buttonWidget = trashBtns[entryKey]
        if not buttonWidget then
            buttonWidget = DungeonRouteWindow.createStyledButton(listContent, "", LIST_CONTENT_W, nil, function(self)
                unitState.selected = nil
                unitState.selectedQuest = nil
                unitState.cardTrash = (unitState.cardTrash == self.index) and nil or self.index
                ns.RefreshMap()
            end)
            trashBtns[entryKey] = buttonWidget
            buttonWidget:EnableMouseWheel(true)
            buttonWidget:SetScript("OnMouseWheel", DungeonRouteWindow.listWheel)
        end
        buttonWidget.index = entryKey
        buttonWidget:SetText(("%s · %s %d"):format(translationHelper(greenVal.name), L.LOOT, #greenVal.loot))
        buttonWidget:ClearAllPoints()
        buttonWidget:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, coordY)
        buttonWidget:SetAlpha(unitState.cardTrash == entryKey and 1 or 0.85)
        buttonWidget:Show()
        coordY = coordY - 22
    end
    for subIndex = #groups + 1, #trashBtns do trashBtns[subIndex]:Hide() end
    DungeonRouteWindow.finishList(-coordY + 8)
    tipText:Show()
end

function DungeonRouteWindow.syncOrientationBadge(page)
    local orientation = page and not page.unavailable and page.orientation
    orientationBadge:SetShown(orientation and true or false)
    if not orientation then return end
    orientationBadge.northUp = orientation.mode == "north-up"
    orientationBadge.partial = page.partial
    orientationBadge.supplementalNative = page.supplementalNative
    orientationBadge.text:SetText(orientationBadge.northUp and L.MAP_NORTH_UP or L.MAP_GUIDE_UP)
    orientationBadge:SetWidth(math.ceil(DungeonRouteWindow.getSafeStringWidth(orientationBadge.text, 30)) + 4)
end

function ns.RefreshMap(mapOnly)
    if not containerFrame or not containerFrame:IsShown() then return end
    local d = unitState.viewed
    if not d then return end

    if unitState.selected and not (d.steps and d.steps[unitState.selected]) then unitState.selected = nil end
    if unitState.cardTrash and not (d.trashGroups and d.trashGroups[unitState.cardTrash]) then unitState.cardTrash = nil end
    if unitState.selectedQuest and not DungeonRouteWindow.questById(d, unitState.selectedQuest) then unitState.selectedQuest = nil end
    local questFocus = unitState.questFocus
    if questFocus then
        if questFocus.d ~= d or questFocus.id ~= unitState.selectedQuest then
            unitState.questFocus = nil
        elseif questFocus.follow and ns.db.listTab == "quest" then
            DungeonRouteWindow.updateTrackedQuest(d, questFocus)
        end
    end
    local nextIndex = ns.ResolveNextIncompleteStep(d)
    local page = DungeonRouteWindow.resolveCurrentPage(d)
    local isOfficial = ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d) or false
    local is3D = (not isOfficial) and ns.Map3D and ns.Map3D.Active(d) or false
    local hide2D = is3D or isOfficial

    if not hide2D and page and not page.unavailable and (page.tiles or page.grid) and not DungeonRouteWindow.resolveTileSet(page) then
        blizFailed[d.key] = true
        page = DungeonRouteWindow.resolveCurrentPage(d)
    end
    view = DungeonRouteWindow.resolveNavigationView(d, page)
    unitState.shownPage = page and page.key

    local isZoomed2D = (nav ~= nil and (nav.zoom or 1) > 1.01)
    zoomReset:SetShown(isZoomed2D and not hide2D)
    if nav then zoomReset:SetText(isZoomed2D and ("%.1f×"):format(nav.zoom) or L.MAP_FIT) end
    if hide2D then orientationBadge:Hide() else DungeonRouteWindow.syncOrientationBadge(page) end
    local sig = tostring(d) .. (isOfficial and "OFF" or (is3D and "3D" or tostring(page))) .. tostring(ns.db.mapSize) .. tostring(ns.db.showList)
    if containerFrame.layoutSig ~= sig then containerFrame.layoutSig = sig; DungeonRouteWindow.layoutWindowRegions() end
    local sc = DungeonRouteWindow.calculateCanvasScale()
    titleStr:SetText(DungeonRouteWindow.titleText(d))
    if resizeGrip then resizeGrip:SetShown(not ns.db.locked) end
    local hasCurrent = unitState.current ~= nil
    currentBtn:SetEnabled(hasCurrent)
    currentBtn:SetAlpha(hasCurrent and 1 or 0.45)
    if DungeonRouteWindow.listBtn and ns.Skin and ns.Skin.Select then
        ns.Skin.Select(DungeonRouteWindow.listBtn, ns.db.showList and true or false)
    end
    if findMeBtn then
        local showFind = (unitState.current ~= nil and unitState.current == d)
        findMeBtn:SetShown(showFind)
        if DungeonRouteWindow.findMeMenuBtn then DungeonRouteWindow.findMeMenuBtn:SetShown(showFind) end
        if not showFind and DungeonRouteWindow.findMeMenu then DungeonRouteWindow.findMeMenu:Hide() end
        if showFind then
            if DungeonRouteWindow.syncFindMeButton then
                DungeonRouteWindow.syncFindMeButton()
            else
                local lbl = L.BTN_FIND_ME or "Find Me"
                findMeBtn:SetText(lbl)
                local fw = (findMeBtn.label and DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(findMeBtn.label, 42)) or (#lbl * 6)
                findMeBtn:SetWidth(math.max(50, math.min(94, math.ceil(fw) + 14)))
            end
        end
    end
    if roomBadge then
        local inCur = (unitState.current ~= nil and unitState.current == d)
        local roomTxt = nil
        if inCur then
            local rawSub = unitState.areaRaw
            if (not rawSub or rawSub == "") and type(GetSubZoneText) == "function" then
                local sub = ns.CoerceSafeString and ns.CoerceSafeString(ns.UnwrapSafeValue(GetSubZoneText)) or nil
                if sub and sub ~= "" and not (ns.IsMainDungeonZone and ns.IsMainDungeonZone(d, ns.Normalize(sub))) then
                    rawSub = sub
                end
            end
            if (not rawSub or rawSub == "") and type(GetMinimapZoneText) == "function" then
                local mm = ns.CoerceSafeString and ns.CoerceSafeString(ns.UnwrapSafeValue(GetMinimapZoneText)) or nil
                if mm and mm ~= "" and not (ns.IsMainDungeonZone and ns.IsMainDungeonZone(d, ns.Normalize(mm))) then
                    rawSub = mm
                end
            end
            if rawSub and rawSub ~= "" then
                roomTxt = rawSub
            elseif unitState.area and unitState.area ~= "" then
                roomTxt = unitState.area
            else
                local geoCur = DungeonRouteWindow.resolveDungeonFloorGeometry(d)
                local multiFloor = geoCur and geoCur.pages and #geoCur.pages >= 2
                if multiFloor and page and page.key ~= "all" and page.key ~= "main" and page.name then
                    roomTxt = translationHelper(page.name)
                end
            end
        end
        if roomTxt and roomTxt ~= "" then
            roomBadge.text:SetText(roomTxt)
            local rw = (DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(roomBadge.text, 48)) or (#roomTxt * 6)
            local cW = DungeonRouteWindow.getSafeFrameWidth(canvasFrame, (ns.db and ns.db.mapSize) or 380)
            local anchorLeft = (DungeonRouteWindow.findMeMenuBtn and DungeonRouteWindow.findMeMenuBtn:IsShown() and DungeonRouteWindow.findMeMenuBtn)
                or (findMeBtn and findMeBtn:IsShown() and findMeBtn) or nil
            local leftEnd = 5
            if findMeBtn and findMeBtn:IsShown() then
                leftEnd = leftEnd + DungeonRouteWindow.getSafeFrameWidth(findMeBtn, 60)
                if DungeonRouteWindow.findMeMenuBtn and DungeonRouteWindow.findMeMenuBtn:IsShown() then
                    leftEnd = leftEnd + math.max(0, DungeonRouteWindow.getSafeFrameWidth(DungeonRouteWindow.findMeMenuBtn, 16) - 1)
                end
                leftEnd = leftEnd + 4
            end
            local hasModeBtn = isOfficial or is3D
                or (d and ns.Views3D and ns.Views3D[d.key] ~= nil)
                or (d and ns.OfficialMapView and ns.OfficialMapView.Available and ns.OfficialMapView.Available(d))
            local rightUsed = 5
            if hasModeBtn then
                local mToggle = ns.Map3D and ns.Map3D.GetModeControls and (ns.Map3D.GetModeControls()) or nil
                local tW = mToggle and DungeonRouteWindow.getSafeFrameWidth(mToggle, 52) or 52
                rightUsed = rightUsed + math.max(48, tW) + 5
            end
            if is3D then
                rightUsed = rightUsed + 72
            elseif zoomReset and zoomReset:IsShown() then
                rightUsed = rightUsed + math.max(46, DungeonRouteWindow.getSafeFrameWidth(zoomReset, 46)) + 5
            end
            local availGap = math.floor(cW - leftEnd - rightUsed - 4)
            if availGap < 46 then
                roomBadge:Hide()
            else
                roomBadge:ClearAllPoints()
                if anchorLeft then
                    roomBadge:SetPoint("LEFT", anchorLeft, "RIGHT", 4, 0)
                else
                    roomBadge:SetPoint("TOPLEFT", canvasFrame, "TOPLEFT", 5, -5)
                end
                roomBadge:SetWidth(math.max(46, math.min(availGap, math.ceil(rw) + 14)))
                roomBadge:Show()
            end
        else
            roomBadge:Hide()
        end
    end
    if ns.RoomGuide then ns.RoomGuide.Sync() end
    if floorModeBtn then
        local allKey = DungeonRouteWindow.allKey(d)
        local is3DNoRegions = is3D and not (ns.Map3D and ns.Map3D.HasRegions and ns.Map3D.HasRegions(d))
        local showFM = (allKey ~= nil and not isOfficial and not is3DNoRegions)
        floorModeBtn:SetShown(showFM)
        if showFM then
            if unitState.shownPage and unitState.shownPage ~= allKey then
                lastSingleFloor[d.key] = unitState.shownPage
            end
            local isAll = (unitState.shownPage == allKey)
            local lbl = isAll and (L.BTN_FLOOR_LEVELS or "By Floor") or (L.BTN_FLOOR_ALL or "One Plate")
            floorModeBtn:SetText(lbl)
            local fw = (floorModeBtn.label and DungeonRouteWindow.getSafeStringWidth and DungeonRouteWindow.getSafeStringWidth(floorModeBtn.label, 40)) or (#lbl * 6)
            floorModeBtn:SetWidth(math.max(46, math.min(92, math.ceil(fw) + 14)))
        end
    end
    if DungeonRouteWindow.syncOverlayButton then DungeonRouteWindow.syncOverlayButton() end
    if not mapOnly and ns.db.showList then
        local done, grandTotal = ns.ComputeDungeonProgressCounts(d)

        local gold = SKULL_COLOR["skull-gold"]
        progressText:SetText(("|T%s:12:12:0:0:64:64:0:64:0:64:%d:%d:%d|t %d/%d"):format(SKULL,
            gold[1] * 255, gold[2] * 255, gold[3] * 255, done, grandTotal))
        local tab = ns.db.listTab
        if tab == "quest" then DungeonRouteWindow.plotQuestList(d) elseif tab == "notes" then DungeonRouteWindow.plotNotes(d) else DungeonRouteWindow.plotRouteList(d, nextIndex) end
        tabRoute:SetAlpha((tab ~= "quest" and tab ~= "notes") and 1 or 0.55)
        tabQuest:SetAlpha(tab == "quest" and 1 or 0.55)
        tabNotes:SetAlpha(tab == "notes" and 1 or 0.55)
        if ns.Skin then ns.Skin.Select(tabRoute, tab ~= "quest" and tab ~= "notes") end
        if ns.Skin then ns.Skin.Select(tabQuest, tab == "quest") end
        if ns.Skin then ns.Skin.Select(tabNotes, tab == "notes") end
    end

    if hide2D and map2DLayer:IsShown() then DungeonRouteWindow.dismissMapLayer() end
    map2DLayer:SetShown(not hide2D)
    if not hide2D then
        if page then
            if page.unavailable then
                mapTex:Hide()
                DungeonRouteWindow.plotTiles(nil)
                DungeonRouteWindow.dismissMapLayer()
                DungeonRouteWindow.plotFlowLines(d, nil, sc)
            elseif page.flow then
                mapTex:Hide()
                DungeonRouteWindow.plotTiles(nil)
            elseif page.tiles or page.grid or page.img then
                mapTex:Hide()
                DungeonRouteWindow.plotTiles(page, sc)
            else
                DungeonRouteWindow.plotTiles(nil)
                mapTex:SetTexture(MAP_PATH .. page.map)
                mapTex:Show()
            end
            noMapText:SetText(page.unavailable and L.UNAVAILABLE_MINIMAP or L.NO_MAP)
            noMapText:SetShown(page.unavailable or false)
            if not page.unavailable then
                DungeonRouteWindow.plotMasks(page, sc)
                DungeonRouteWindow.plotPath(d, page, sc, nextIndex)
                DungeonRouteWindow.plotMarkers(d, page, nextIndex, sc)
                DungeonRouteWindow.plotFlowLines(d, page, sc)
                if DungeonRouteWindow.plotPlayerLoc2D then
                    DungeonRouteWindow.plotPlayerLoc2D(d, page, sc)
                end
            end
        else
            mapTex:Hide()
            DungeonRouteWindow.plotTiles(nil)
            noMapText:Show()
            DungeonRouteWindow.dismissMapLayer()
            DungeonRouteWindow.plotFlowLines(d, nil, sc)
        end
        DungeonRouteWindow.plotBannerTitle(d, page, sc)
    end
    DungeonRouteWindow.syncPathButton(d)
    plotFloors(d, page)
    if ns.Map3D then ns.Map3D.Sync(d, nextIndex) end
    if ns.OfficialMapView then ns.OfficialMapView.Sync(d) end
    if mapOnly then return end

    if entranceBtn then
        local entOn = ns.EntranceActive and ns.EntranceActive() == true
        if entranceBtn.SetBackdropBorderColor then
            if entOn then
                entranceBtn:SetBackdropBorderColor(0.24, 0.88, 0.80, 0.98)
            else
                entranceBtn:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
            end
        end
        if ns.Skin and ns.Skin.Select then ns.Skin.Select(entranceBtn, entOn) end
    end
    if tacticsBtn then
        local hasAnyTactic = false
        if ns.GetRaidTactic and d and type(d.steps) == "table" then
            for _, stp in ipairs(d.steps) do
                local ph = ns.GetRaidTactic(d.key, stp.id)
                if ph and #ph > 0 then hasAnyTactic = true; break end
            end
        end
        local canTactics = hasAnyTactic and ns.RaidTacticsView and type(ns.RaidTacticsView.Toggle) == "function"
        if tacticsBtn.SetEnabled then tacticsBtn:SetEnabled(canTactics and true or false) end
        tacticsBtn:SetAlpha(canTactics and 1 or 0.45)
    end
    local parts = {}
    if unitState.edit then parts[#parts + 1] = "|cffff5555[EDIT]|r" end
    if unitState.current ~= d then parts[#parts + 1] = "|cff9ab0c4" .. L.BROWSE_ONLY .. "|r" end
    if page and page.schematic then parts[#parts + 1] = "|cffffcc66[" .. L.SCHEMATIC .. "]|r" end
    if page and page.flow then parts[#parts + 1] = "|cff99bbff[" .. L.FLOW_ONLY .. "]|r" end
    if page and page.partial then parts[#parts + 1] = "|cffffaa55[" .. L.PARTIAL_MINIMAP .. "]|r" end
    if page and page.approx then parts[#parts + 1] = "|cffffb866[" .. L.APPROX .. "]|r" end
    if page and page.tiles and d.bliz and d.bliz.preview then parts[#parts + 1] = "|cff88ddcc[" .. L.PREVIEW_MAP .. "]|r" end
    footerRegion:SetText(table.concat(parts, "  "))
    plotCard(d)
    DungeonRouteWindow.syncMenu()
    if ns.RefreshHUD then ns.RefreshHUD() end
    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
end

function ns.ApplyAlpha()
    if ns.ApplyFieldMapAlpha then ns.ApplyFieldMapAlpha() end
    if not containerFrame then return end
    local a = tonumber(ns.db.alpha) or 0.94
    if unitState.inCombat and ns.db.combatFade then
        local combatAlpha = math.min(a, tonumber(ns.db.combatAlpha) or 0.45)
        containerFrame:SetAlpha(math.max(0.42, combatAlpha))
        if ns.Skin and ns.Skin.WindowAlpha then
            ns.Skin.WindowAlpha(containerFrame, combatAlpha)
            if cardLayout then ns.Skin.WindowAlpha(cardLayout, combatAlpha) end
            local tb = ns.RaidTacticsView and ns.RaidTacticsView.GetBoard and ns.RaidTacticsView.GetBoard()
            if tb then ns.Skin.WindowAlpha(tb, combatAlpha) end
        end
        return
    end
    containerFrame:SetAlpha(1)
    if ns.Skin and ns.Skin.WindowAlpha then
        ns.Skin.WindowAlpha(containerFrame, a)
        if cardLayout then ns.Skin.WindowAlpha(cardLayout, a) end
        local tb = ns.RaidTacticsView and ns.RaidTacticsView.GetBoard and ns.RaidTacticsView.GetBoard()
        if tb then ns.Skin.WindowAlpha(tb, a) end
    end
end

function ns.RebuildMap()
    if not containerFrame then return end
    containerFrame.layoutSig = nil
    DungeonRouteWindow.layoutWindowRegions()
    ns.RefreshMap()
end

function ns.SetMapStyle(style)
    ns.db.mapStyle = "blizzard"
    for entryKey in pairs(blizFailed) do blizFailed[entryKey] = nil end
    for _, d in ipairs(ns.Dungeons) do
        for _, p in ipairs(d.bliz and d.bliz.pages or {}) do p.set = nil end
    end
    ns.Print(L.MAP_BLIZ)
    ns.RebuildMap()
end

local wingPicker
function ns.ShowWingPicker(candidates)
    if containerFrame then containerFrame:Hide() end
    if not wingPicker then
        wingPicker = CreateFrame("Frame", "BayzUI_DungeonGuideWingPicker", UIParent, "BackdropTemplate")
        if type(UISpecialFrames) == "table" then
            local hasSpecial = false
            for _, fn in ipairs(UISpecialFrames) do
                if fn == "BayzUI_DungeonGuideWingPicker" then hasSpecial = true; break end
            end
            if not hasSpecial then UISpecialFrames[#UISpecialFrames + 1] = "BayzUI_DungeonGuideWingPicker" end
        end
        DungeonRouteWindow.applyPanelBackdrop(wingPicker, 0.97)
        wingPicker:SetPoint("CENTER")
        wingPicker:EnableMouse(true)
        ns.UIKit:ElevateModal(wingPicker, 240)
        wingPicker:SetSize(330, 90 + #candidates * 28)
        wingPicker.heading = wingPicker:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        wingPicker.heading:SetPoint("TOP", -10, -14)
        wingPicker.heading:SetWidth(276)
        wingPicker.heading:SetJustifyH("CENTER")
        if wingPicker.heading.SetWordWrap then wingPicker.heading:SetWordWrap(false) end
        wingPicker.note = wingPicker:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        wingPicker.note:SetPoint("BOTTOM", 0, 14)
        wingPicker.note:SetWidth(306)
        wingPicker.note:SetJustifyH("CENTER")
        if wingPicker.note.SetWordWrap then wingPicker.note:SetWordWrap(false) end
        wingPicker.buttons = {}
        local close = DungeonRouteWindow.createStyledButton(wingPicker, "X", 20, nil, function() wingPicker:Hide() end)
        DungeonRouteWindow.applyCloseButtonTone(close)
        wingPicker.close = close
        close:SetPoint("TOPRIGHT", -6, -6)
    end
    wingPicker.heading:SetText(L.WING_TITLE)
    wingPicker.note:SetText(L.WING_WAIT)
    wingPicker:SetHeight(90 + #candidates * 28)
    for index, d in ipairs(candidates) do
        local buttonWidget = wingPicker.buttons[index]
        if not buttonWidget then
            buttonWidget = DungeonRouteWindow.createStyledButton(wingPicker, "", 306)
            buttonWidget:SetPoint("TOPLEFT", 12, -44 - (index - 1) * 28)
            buttonWidget:SetScript("OnClick", function(self) ns.SelectDungeon(self.dungeon) end)
            wingPicker.buttons[index] = buttonWidget
        end
        buttonWidget.dungeon = d; buttonWidget:SetText(translationHelper(d.name)); buttonWidget:Show()
    end
    for index = #candidates + 1, #wingPicker.buttons do wingPicker.buttons[index]:Hide() end
    wingPicker:Show()
end

function ns.HideWingPicker()
    if wingPicker then wingPicker:Hide() end
end

function ns.ShowMap(d, auto)
    if not d and unitState.detectionPending and not unitState.current then
        ns.ShowWingPicker(unitState.detectionPending)
        return
    end
    if d and wingPicker and wingPicker:IsShown() then wingPicker:Hide() end
    if not containerFrame then DungeonRouteWindow.createPrimaryWidget() end
    local target = d or unitState.viewed or unitState.current or (ns.SuggestDungeon and ns.SuggestDungeon()) or ns.Dungeons[1]
    if target ~= unitState.viewed then
        unitState.selected, unitState.cardTrash, unitState.selectedQuest = nil, nil, nil
        unitState.page, unitState.pageManual = nil, false
        DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
    end
    unitState.viewed = target
    containerFrame.autoShown = auto and true or false
    containerFrame:Show()
    if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
    if DungeonRouteWindow.probeMissingPortraits then DungeonRouteWindow.probeMissingPortraits(target) end
    ns.RefreshMap()
end

function ns.HideMapIfAuto()
    if containerFrame and containerFrame:IsShown() and containerFrame.autoShown then containerFrame:Hide() end
end

function ns.ToggleMap()
    if containerFrame and containerFrame:IsShown() then containerFrame:Hide() else ns.ShowMap(unitState.current or unitState.viewed) end
end

function ns.CycleViewedDungeonRoute(dir)
    local all = ns.Dungeons
    local entryIndex = 1
    for entryKey, d in ipairs(all) do if d == unitState.viewed then entryIndex = entryKey end end
    entryIndex = (entryIndex - 1 + dir) % #all + 1
    unitState.viewed = all[entryIndex]
    unitState.selected, unitState.cardTrash, unitState.selectedQuest = nil, nil, nil
    unitState.page, unitState.pageManual = nil, false
    DungeonRouteWindow.pendingAutoFloorPage, DungeonRouteWindow.pendingAutoFloorAt = nil, nil
    if DungeonRouteWindow.probeMissingPortraits then DungeonRouteWindow.probeMissingPortraits(unitState.viewed) end
    ns.RefreshMap()
end

function ns.SetEditMode(on)
    unitState.edit = on and true or false
    if on and (not containerFrame or not containerFrame:IsShown()) then ns.ShowMap(unitState.viewed or unitState.current) end
    ns.Print(unitState.edit and L.EDIT_ON or L.EDIT_OFF)
    ns.RefreshMap()
end

function ns.HandleRouteCanvasEditClick(button)
    if not unitState.edit or not canvasFrame then return end
    local d = unitState.viewed
    local index = unitState.selected or ns.ResolveNextIncompleteStep(d)
    if not d or not index then return end
    local step = d.steps[index]
    local cxVal, cyVal = ns.UnwrapSafeValue(GetCursorPosition)
    cxVal, cyVal = ns.CoerceSafeNumber(cxVal), ns.CoerceSafeNumber(cyVal)
    local stateFlag = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetEffectiveScale, canvasFrame))
    local left = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetLeft, canvasFrame))
    local top = ns.CoerceSafeNumber(ns.UnwrapSafeValue(canvasFrame.GetTop, canvasFrame))
    local sc = DungeonRouteWindow.calculateCanvasScale()
    if not (cxVal and cyVal and stateFlag and stateFlag > 0 and left and top and sc and sc > 0) then return end
    local coordX = math.floor((cxVal / stateFlag - left) / sc + view[1] + 0.5)
    local coordY = math.floor((top - cyVal / stateFlag) / sc + view[2] + 0.5)
    if not (d.pages and #d.pages > 0) and not DungeonRouteWindow.useBliz(d) then return end
    local field = DungeonRouteWindow.useBliz(d) and "bpos" or "pos"
    if button == "RightButton" then
        local recordEntry = ns.GetDungeonManualRouteEdits(d, step)
        if recordEntry then recordEntry[field] = nil end
        ns.Print(L.EDIT_CLEAR:format(translationHelper(step.name)))
    else
        ns.GetDungeonManualRouteEdits(d, step, true)[field] = { coordX, coordY }
        ns.Print(L.EDIT_MARK:format(translationHelper(step.name), coordX, coordY))
    end
    ns.RefreshMap()
end

ns.ApplyFrameBackdrop = DungeonRouteWindow.applyPanelBackdrop
ns.CreateStyledButton = DungeonRouteWindow.createStyledButton
ns.SavePosition = DungeonRouteWindow.persistPosition
ns.Layout = DungeonRouteWindow.layoutWindowRegions
ns.GetMapFrame = function() return containerFrame end

DungeonRouteWindow.ResolveFloorEncounterWidgets = ns.ResolveFloorEncounterWidgets
DungeonRouteWindow.ApplyFrameBackdrop = ns.ApplyFrameBackdrop
DungeonRouteWindow.CreateStyledButton = ns.CreateStyledButton
DungeonRouteWindow.CycleViewedDungeonRoute = ns.CycleViewedDungeonRoute
DungeonRouteWindow.HandleRouteCanvasEditClick = ns.HandleRouteCanvasEditClick
DungeonRouteWindow.ProjectStepToCanvasGeometry = ns.ProjectStepToCanvasGeometry
