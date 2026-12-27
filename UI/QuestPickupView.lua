local _, ns = ...

-- Quest tab, "pickup order" view: numbered stops outside the dungeon, then the quests that cannot be put in the order.
local View = {}
ns.QuestPickupView = View

local Pickup, W = ns.QuestPickup, ns.DungeonRouteWindow
local L, text = ns.L, ns.GetLocalizedText
local BUTTON_H, GAP = 20, 4
local orderBtn, guideBtn, restTitle
local rows = {}

local function hasPlan(d) return Pickup and d and d.quests and #d.quests > 0 and ns.QuestPickups ~= nil end

function View.Hide()
    if orderBtn then orderBtn:Hide(); guideBtn:Hide(); restTitle:Hide() end
    for _, row in ipairs(rows) do row:Hide() end
end

local function create()
    if orderBtn then return end
    local content, _, _, _, _, width = W.listParts()
    local half = math.floor((width - GAP) / 2)
    orderBtn = W.createStyledButton(content, "", half, function() return L.QP_VIEW_TIP end, function()
        ns.db.questOrder = not ns.db.questOrder
        ns.RefreshMap()
    end)
    orderBtn:SetPoint("TOPLEFT", 0, 0)
    guideBtn = W.createStyledButton(content, "", half, function() return L.QP_START_TIP end, function()
        local d = ns.state.viewed
        if Pickup.Active(d) then Pickup.Stop() else Pickup.Start(d) end
    end)
    guideBtn:SetPoint("LEFT", orderBtn, "RIGHT", GAP, 0)
    if guideBtn.SetMotionScriptsWhileDisabled then guideBtn:SetMotionScriptsWhileDisabled(true) end
    for _, button in ipairs({ orderBtn, guideBtn }) do
        button:EnableMouseWheel(true)
        button:SetScript("OnMouseWheel", W.listWheel)
    end
    restTitle = content:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    restTitle:SetJustifyH("LEFT")
end

-- buttons above the list; returns where the list starts
function View.Header(d)
    if not hasPlan(d) then return 0 end
    create()
    orderBtn:SetText(ns.db.questOrder and L.QP_VIEW_ALL or L.QP_VIEW_ORDER)
    orderBtn:Show()
    return -(BUTTON_H + 6)
end

local function reason(entry)
    local place = entry.spots and entry.spots.any
    local who = place and Pickup.PlaceName(place) or Pickup.TargetTitle(entry)
    if entry.limit then return L.QP_LIMIT end
    if entry.group == "inside" then return L.QP_INSIDE:format(who) end
    if entry.group == "elsewhere" then return L.QP_ELSEWHERE:format(who) end
    if entry.group == "level" then return L.Q_MINLEVEL:format(entry.quest.minLevel) end
    if entry.group == "active" then
        return L.QP_RUNNING:format(math.min(entry.done + 1, entry.total), entry.total, Pickup.TargetTitle(entry))
    end
    return L.QP_NO_SPOT:format(who)
end

local function itemLine(place)
    if not place.item then return nil end
    local name = ns.ItemInfo and ns.ItemInfo(place.item)
    return L.QP_ITEM:format(name or text({ ko = place.itemKo, en = place.itemEn }))
end

local function stopText(stop)
    local place = stop.place
    local lines = { "|cffffd100" .. Pickup.ZoneText(place) .. "|r" }
    if place.ref then lines[1] = lines[1] .. " |cffffaa44(" .. L.QP_REF_SHORT .. ")|r" end
    lines[#lines + 1] = itemLine(place)
    for _, line in ipairs(Pickup.StopLines(stop)) do lines[#lines + 1] = line end
    for _, entry in ipairs(stop.entries) do
        if entry.unsure then lines[#lines + 1] = "|cffffaa44" .. L.QP_UNSURE .. "|r"; break end
    end
    return table.concat(lines, "\n")
end

local function tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.stop then
        local place = self.stop.place
        GameTooltip:SetText(Pickup.PlaceName(place), 1, 0.82, 0)
        GameTooltip:AddLine(stopText(self.stop), 1, 1, 1, true)
        if place.ref then GameTooltip:AddLine(L.QP_REF, 1, 0.67, 0.27, true) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.QP_ROW_TIP, 0.5, 0.8, 1, true)
    else
        GameTooltip:SetText(ns.QuestTitle(self.entry.quest), 1, 0.82, 0)
        GameTooltip:AddLine(reason(self.entry), 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.Q_CLICK_MAP, 0.294, 0.784, 0.910, true)
    end
    GameTooltip:Show()
end

local function click(self, button)
    if button == "RightButton" then
        W.launchQuestInMapFinder((self.stop and self.stop.entries[1] or self.entry).target)
    elseif self.stop then
        Pickup.Start(ns.state.viewed, self.stop.key)
    end
end

local function rowAt(index)
    local row = rows[index]
    if row then return row end
    local content, _, _, _, _, width = W.listParts()
    row = CreateFrame("Button", nil, content)
    row:SetSize(width, 30)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", W.listWheel)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(1, 0.82, 0.25, 0.14)
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.08)
    row.num = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.num:SetPoint("TOPLEFT", 2, -2)
    row.num:SetWidth(20)
    row.num:SetJustifyH("LEFT")
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", 24, -2)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap then row.name:SetWordWrap(true) end
    row.info = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.info:SetJustifyH("LEFT")
    row.info:SetTextColor(0.78, 0.85, 0.91)
    if row.info.SetWordWrap then row.info:SetWordWrap(true) end
    if row.info.SetSpacing then row.info:SetSpacing(2) end
    row:SetScript("OnEnter", tooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", click)
    rows[index] = row
    return row
end

local function place(row, y, number, name, info, width)
    row.num:SetText(number)
    local height = W.resolveTextHeight(row.name, name, width - 28)
    height = height + 2 + W.resolveTextHeight(row.info, info, width - 28) + 8
    row:SetHeight(height)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, y)
    row:Show()
    return y - height
end

-- true when the ordered view has drawn the quest tab
function View.Plot(d)
    if not (ns.db.questOrder and hasPlan(d)) then return false end
    local plan = Pickup.Plan(d)
    if not plan then return false end
    W.beginList(d, "order")
    W.dismissTrashBtns()
    W.plotLoot(nil)
    local _, questRows, stepRows, tip, note, width = W.listParts()
    for _, row in ipairs(questRows) do row:Hide() end
    for _, row in ipairs(stepRows) do row:Hide() end
    tip:Hide()

    local y, used = View.Header(d), 0
    local guiding = Pickup.Active(d)
    guideBtn:SetText(guiding and L.QP_STOP or L.QP_START)
    guideBtn:SetEnabled(guiding or #plan.stops > 0)
    guideBtn:SetAlpha((guiding or #plan.stops > 0) and 1 or 0.45)
    guideBtn:Show()

    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", 4, y)
    y = y - W.resolveTextHeight(note, #plan.stops > 0 and L.QP_NOTE or L.QP_EMPTY, width - 8) - 6
    note:Show()

    for index, stop in ipairs(plan.stops) do
        used = used + 1
        local row = rowAt(used)
        row.stop, row.entry = stop, nil
        row.sel:SetShown(guiding and Pickup.ActiveKey() == stop.key)
        y = place(row, y, index .. ".", Pickup.PlaceName(stop.place), stopText(stop), width)
    end

    local first = true
    for _, group in ipairs({ "active", "inside", "elsewhere", "level", "unknown" }) do
        for _, entry in ipairs(plan[group]) do
            if first then
                first = false
                restTitle:ClearAllPoints()
                restTitle:SetPoint("TOPLEFT", 4, y - 4)
                y = y - 4 - W.resolveTextHeight(restTitle, L.QP_REST, width - 8) - 4
                restTitle:Show()
            end
            used = used + 1
            local row = rowAt(used)
            row.stop, row.entry = nil, entry
            row.sel:Hide()
            y = place(row, y, "-", ns.QuestTitle(entry.quest), reason(entry), width)
        end
    end
    W.finishList(-y + 8)
    return true
end
