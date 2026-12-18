local _, ns = ...
local L, W = ns.L, ns.DungeonRouteWindow
local money = ns.EarningsMoney

local function settlementPanel(f, height)
    ns.ApplyFrameBackdrop(f, 0.97)
    local t = ns.UIKit.Theme
    local band = f:CreateTexture(nil, "BACKGROUND")
    band:SetPoint("TOPLEFT", 1, -1)
    band:SetPoint("TOPRIGHT", -1, -1)
    band:SetHeight(height)
    band:SetColorTexture(unpack(t.bgSecondary))
    local line = f:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT", band, "BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT")
    line:SetHeight(1)
    line:SetColorTexture(unpack(t.accent))
    if ns.Skin then ns.Skin.Header(f, line, band) end
end

local function tintProfit(text, net)
    if net < 0 then text:SetTextColor(unpack(ns.UIKit.Theme.warning))
    elseif net > 0 then text:SetTextColor(.53, .87, .67)
    else text:SetTextColor(unpack(ns.UIKit.Theme.textBody)) end
end

local function isPartial(run)
    return not run.audit or run.partial or (run.unknown or 0) > 0
end

local history, selected
local selectedDungeonOnly = false
local historyPage = 1
local historyMode = "runs"
local PAGE_ROWS = 10
local columns = { { 9, 90 }, { 103, 182 }, { 289, 60 }, { 353, 112 }, { 470, 119 }, { 596, 118 } }
local function makeCells(parent, font)
    local result = {}
    for i, col in ipairs(columns) do
        local text = parent:CreateFontString(nil, "OVERLAY", font)
        text:SetPoint("LEFT", parent, "LEFT", col[1], 0)
        text:SetWidth(col[2])
        text:SetJustifyH(i <= 2 and "LEFT" or "RIGHT")
        text:SetWordWrap(false)
        result[i] = text
    end
    return result
end
local function historySummary(runs, dungeon)
    local count, seconds, cash, total = 0, 0, 0, 0
    local partial = ""
    for _, run in ipairs(runs) do
        local sameDungeon = not dungeon or (run.mapID and dungeon.mapID and run.mapID == dungeon.mapID)
            or ((not run.mapID or not dungeon.mapID) and run.name == dungeon.name)
        if sameDungeon then
            count, seconds = count + 1, seconds + run.seconds
            cash, total = cash + run.cash, total + (run.net or run.total)
            if isPartial(run) then partial = "≈" end
        end
    end
    if count == 0 then return "" end
    return L.HISTORY_SUMMARY:format(count, math.floor(seconds / 3600), math.floor(seconds / 60) % 60,
        seconds % 60, money(cash), partial .. money(total), partial .. money(total * 3600 / math.max(1, seconds)))
end
local function refreshHistory()
    if not history or not history:IsShown() then return end
    local runs = ns.char.earningsHistory or {}
    local isKo = (ns.locale == "ko" or ns.locale == "koKR")
    if history.modeBtn then
        local rollCount = ns.ForeverCompanion and #(ns.ForeverCompanion.GetRollHistory()) or 0
        if historyMode == "rolls" then
            history.modeBtn:SetText(isKo and ("실행 일지 (" .. #runs .. "/150)") or ("Run Log (" .. #runs .. "/150)"))
        else
            history.modeBtn:SetText(isKo and ("주사위 (" .. rollCount .. "/60)") or ("Rolls (" .. rollCount .. "/60)"))
        end
    end
    if historyMode == "rolls" then
        for _, button in ipairs(history.rows) do button:Hide() end
        if history.pager then history.pager:Hide() end
        history.scope:Hide()
        history.title:SetText(isKo and "전리품 주사위 순위 기록 (최근 60건)" or "Live Loot Roll History (Last 60)")
        local rolls = ns.ForeverCompanion and ns.ForeverCompanion.GetRollHistory() or {}
        history.summary:SetText(isKo and ("기록된 주사위: " .. #rolls .. "건 (입찰·부특·형상·차비·마출·포기)") or ("Recorded rolls: " .. #rolls .. " (Need/OS/Mog/Greed/DE/Pass)"))
        local lines = {}
        if #rolls == 0 then
            lines[1] = isKo and "아직 기록된 전리품 주사위 내역이 없습니다." or "No loot rolls recorded yet."
        else
            for idx, r in ipairs(rolls) do
                local stamp = r.ts and r.ts > 0 and date("%H:%M:%S", r.ts) or ""
                local rv = r.roll and (" [" .. r.roll .. "]") or ""
                lines[#lines + 1] = string.format("|cff8fa0b0%s|r %s[%s]|r%s  %s",
                    stamp, r.color or "|cffffffff", r.actionLabel or r.action or "", rv, r.link or r.itemName or r.text or "")
            end
        end
        history.body:SetText(table.concat(lines, "\n"))
        history.content:SetHeight(math.max(1, history.body:GetStringHeight() + 16))
        return
    end
    history.scope:Show()
    local maxPage = math.max(1, math.ceil(#runs / PAGE_ROWS))
    if historyPage > maxPage then historyPage = maxPage end
    if historyPage < 1 then historyPage = 1 end
    local offset = (historyPage - 1) * PAGE_ROWS
    if history.pager then
        history.pager:SetShown(maxPage > 1)
        history.pageText:SetText(string.format("%d / %d (%d)", historyPage, maxPage, #runs))
    end
    local active = runs[offset + 1] or runs[1]
    for i, button in ipairs(history.rows) do
        local run = runs[offset + i]
        button.run = run
        if run then
            if run == selected then active = run end
            local stamp = run.ended and date("%m/%d %H:%M", run.ended) or ""
            local cells = button.cells
            cells[1]:SetText(stamp)
            cells[2]:SetText(run.name)
            cells[3]:SetText(("%d:%02d"):format(math.floor(run.seconds / 60), run.seconds % 60))
            cells[4]:SetText(money(run.cash))
            local partial = isPartial(run) and "≈" or ""
            cells[5]:SetText(partial .. money(run.net or run.total))
            tintProfit(cells[5], run.net or run.total)
            cells[6]:SetText(partial .. money(run.netHourly or run.hourly))
            button:Show()
        else button:Hide() end
    end
    selected = active
    history.scope:SetText(selectedDungeonOnly and L.HISTORY_DUNGEON or L.HISTORY_ALL)
    history.summary:SetText(historySummary(runs, selectedDungeonOnly and active))
    for _, button in ipairs(history.rows) do
        if ns.Skin then ns.Skin.Row(button, active and button.run == active) end
        if active and button.run == active then button:LockHighlight() else button:UnlockHighlight() end
    end
    history.title:SetText(L.EARNINGS_HISTORY)
    local i = 1
    for label in L.HISTORY_COLUMNS:gmatch("[^|]+") do
        history.columns[i]:SetText(label)
        i = i + 1
    end
    local lines = {}
    if active then
        lines[1] = L.SETTLEMENT_TITLE:format(active.name, math.floor(active.seconds / 60), active.seconds % 60)
        lines[2] = L.SETTLEMENT_LOOT:format(money(active.cash), money(active.vendor))
        lines[3] = L.SETTLEMENT_TOTAL:format(money(active.total), money(active.hourly),
            active.useAuction and L.SETTLEMENT_AUCTION or L.SETTLEMENT_VENDOR)
        if active.audit then ns.EarningsLines(active, lines, true)
        else lines[#lines + 1] = L.EARN_LEGACY end
        for _, item in ipairs(active.details) do
            local label = item.name or ns.CoerceSafeString(ns.UnwrapSafeValue((C_Item and C_Item.GetItemInfo) or GetItemInfo, item.item)) or item.item
            lines[#lines + 1] = "\n|cffffcf68" .. label .. " ×" .. item.count .. "|r"
            if item.vendor then
                local quote = item.auction and money(item.auction) or "—"
                local unit = active.useAuction and item.auction or item.vendor
                lines[#lines + 1] = L.HISTORY_PRICES:format(money(item.vendor), quote)
                local basis = active.useAuction and item.auction and L.SETTLEMENT_AUCTION or L.SETTLEMENT_VENDOR
                lines[#lines + 1] = basis .. " · " .. money(unit * item.count)
            else
                lines[#lines + 1] = L.SETTLEMENT_UNKNOWN:format(item.count)
            end
        end
    else lines[1] = L.HISTORY_EMPTY end
    history.body:SetText(table.concat(lines, "\n"))
    history.content:SetHeight(math.max(1, history.body:GetStringHeight() + 16))
end
ns.RefreshEarningsHistory = refreshHistory

function ns.ShowEarningsHistory(focus)
    if not history then
        local f = CreateFrame("Frame", "BayzUIDungeonEarningsHistory", UIParent, "BackdropTemplate")
        history = f
        f:SetSize(752, 540)
        f:SetPoint("CENTER")
        f:SetClampedToScreen(true)
        if ns.GamePad then ns.GamePad.KeepOnScreen(f) end
        settlementPanel(f, 34)
        ns.UIKit:ElevateModal(f, 270)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        f.title:SetPoint("TOPLEFT", 16, -14)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT")
        close:SetScript("OnClick", function() f:Hide() end)
        f.scope = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        if ns.Skin then ns.Skin.Button(f.scope) end
        f.scope:SetSize(188, 22)
        f.scope:SetPoint("TOPRIGHT", -36, -8)
        f.scope:SetScript("OnClick", function()
            selectedDungeonOnly = not selectedDungeonOnly
            refreshHistory()
        end)
        f.modeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        if ns.Skin then ns.Skin.Button(f.modeBtn) end
        f.modeBtn:SetSize(136, 22)
        f.modeBtn:SetPoint("RIGHT", f.scope, "LEFT", -6, 0)
        f.modeBtn:SetScript("OnClick", function()
            historyMode = historyMode == "runs" and "rolls" or "runs"
            f.scroll:SetVerticalScroll(0)
            refreshHistory()
        end)
        local pager = CreateFrame("Frame", nil, f)
        pager:SetSize(160, 20)
        pager:SetPoint("TOPRIGHT", -14, -304)
        local prevBtn = CreateFrame("Button", nil, pager, "UIPanelButtonTemplate")
        prevBtn:SetSize(24, 18)
        prevBtn:SetPoint("LEFT")
        prevBtn:SetText("<")
        prevBtn:SetScript("OnClick", function() historyPage = math.max(1, historyPage - 1); refreshHistory() end)
        local nextBtn = CreateFrame("Button", nil, pager, "UIPanelButtonTemplate")
        nextBtn:SetSize(24, 18)
        nextBtn:SetPoint("RIGHT")
        nextBtn:SetText(">")
        nextBtn:SetScript("OnClick", function() historyPage = historyPage + 1; refreshHistory() end)
        f.pageText = pager:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.pageText:SetPoint("CENTER")
        f.pager = pager
        pager:Hide()
        local header = CreateFrame("Frame", nil, f)
        header:SetPoint("TOPLEFT", 12, -38)
        header:SetSize(726, 19)
        f.columns = makeCells(header, "GameFontNormal")
        f.rows = {}
        for i = 1, 10 do
            local b = CreateFrame("Button", nil, f)
            local hover = b:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(.86, .63, .32, .18)
            b:SetHighlightTexture(hover)
            b:SetSize(726, 22)
            b:SetPoint("TOPLEFT", 12, -61 - (i - 1) * 24)
            b.cells = makeCells(b, "GameFontHighlight")
            b:SetScript("OnClick", function(self)
                selected = self.run
                f.scroll:SetVerticalScroll(0)
                refreshHistory()
            end)
            f.rows[i] = b
        end
        f.summary = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        f.summary:SetPoint("TOPLEFT", 21, -306)
        f.summary:SetWidth(706)
        f.summary:SetJustifyH("LEFT")
        f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        f.scroll:SetPoint("TOPLEFT", 21, -342)
        f.scroll:SetPoint("BOTTOMRIGHT", -34, 14)
        f.content = CreateFrame("Frame", nil, f.scroll)
        f.content:SetSize(688, 1)
        f.body = f.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        f.body:SetPoint("TOPLEFT", 2, -3)
        f.body:SetWidth(680)
        f.body:SetJustifyH("LEFT")
        f.body:SetSpacing(3)
        f.scroll:SetScrollChild(f.content)
        if ns.GamePad and ns.GamePad.AttachScrollFrameBar then
            ns.GamePad.AttachScrollFrameBar(f.scroll)
        end
        if UISpecialFrames then table.insert(UISpecialFrames, "BayzUIDungeonEarningsHistory") end
    end
    selected = focus
    history:Show()
    history:Raise()
    history.scroll:SetVerticalScroll(0)
    refreshHistory()
end

local toast, queue = nil, {}
local lifetime, width = 3, 436
local bars = { "MainMenuBar", "MainActionBar", "ActionButton1", "MultiBarBottomLeft", "MultiBarBottomRight" }
local function toastOffset()
    local scale, limit = UIParent:GetEffectiveScale(), UIParent:GetHeight() / 3
    local top = 0
    for _, name in ipairs(bars) do
        local bar = _G[name]
        if bar and bar.IsVisible and bar:IsVisible() then
            local y = ns.CoerceSafeNumber(ns.UnwrapSafeValue(bar.GetTop, bar))
            local factor = ns.CoerceSafeNumber(ns.UnwrapSafeValue(bar.GetEffectiveScale, bar))
            if y and factor then
                local height = y * factor / scale
                if height > top and height < limit then top = height end
            end
        end
    end
    return top > 0 and top + 12 or 108
end

local function showCountdown(f)
    local seconds = math.ceil(f.left)
    if f.seconds ~= seconds or f.held ~= f.hover then
        f.seconds, f.held = seconds, f.hover
        f.clock:SetText((f.hover and "Ⅱ  " or "") .. L.EARN_SECONDS:format(seconds))
    end
    f.bar:SetWidth(math.max(1, (width - 28) * f.left / lifetime))
end

function ns.RefreshEarningsToast()
    local f, entry = toast, toast and toast.entry
    if not entry then return end
    local a = entry.audit
    local net = entry.net or entry.total
    local mark = (entry.partial or (entry.unknown or 0) > 0) and "≈" or ""
    f.title:SetText(("%s  ·  %d:%02d"):format(entry.name, math.floor(entry.seconds / 60), entry.seconds % 60))
    f.profit:SetText(mark .. money(net))
    tintProfit(f.profit, net)
    f.rate:SetText(mark .. money(entry.netHourly or entry.hourly))
    f.wallet:SetText(L.EARN_DELTA .. "  " .. (a and a.delta and money(a.delta) or "—"))
    f.supply:SetText(L.EARN_SUPPLY .. (a and a.hasBags and (" ×" .. a.used .. "  " .. money(a.cost)) or "  —"))
    f.hint:SetText((mark ~= "" and L.EARN_APPROX .. "  ·  " or "") .. L.EARN_HINT)
    for _, label in ipairs(f.labels) do ns.UIKit:FitFontString(label, label:GetWidth()) end
end

local function nextToast(f)
    f:Hide()
    if #queue > 0 then ns.ShowEarningsToast(table.remove(queue, 1)) end
end

local function makeToast()
    local f = CreateFrame("Button", "BayzUIDungeonEarningsToast", UIParent, "BackdropTemplate")
    f:Hide()
    f:SetSize(width, 132)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    settlementPanel(f, 30)
    local theme = ns.UIKit.Theme
    local function label(font, x, y, w, color, align)
        local text = f:CreateFontString(nil, "OVERLAY", font)
        text:SetPoint("TOPLEFT", x, -y)
        text:SetWidth(w)
        text:SetJustifyH(align or "LEFT")
        text:SetWordWrap(false)
        if color then text:SetTextColor(unpack(color)) end
        return text
    end
    f.title = label("GameFontNormal", 15, 8, 320)
    f.clock = label("GameFontNormal", 337, 8, 84, nil, "RIGHT")
    f.profitTitle = label("GameFontHighlightSmall", 16, 38, 197, theme.textMuted)
    f.rateTitle = label("GameFontHighlightSmall", 228, 38, 193, theme.textMuted)
    f.profit = label("GameFontNormalLarge", 15, 54, 198)
    f.rate = label("GameFontNormalLarge", 227, 54, 194, theme.textBody)
    f.wallet = label("GameFontHighlightSmall", 16, 80, 198, theme.textBody)
    f.supply = label("GameFontHighlightSmall", 228, 80, 194, theme.textBody)
    f.hint = label("GameFontHighlightSmall", 14, 102, width - 28, theme.textMuted, "CENTER")
    f.labels = { f.title, f.profit, f.rate, f.wallet, f.supply, f.hint }
    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(unpack(theme.border))
    divider:SetPoint("TOP", 0, -39)
    divider:SetSize(1, 54)
    local track = f:CreateTexture(nil, "ARTWORK")
    track:SetColorTexture(unpack(theme.border))
    track:SetSize(width - 28, 3)
    track:SetPoint("BOTTOMLEFT", 14, 8)
    f.bar = f:CreateTexture(nil, "OVERLAY")
    f.bar:SetColorTexture(unpack(theme.accent))
    f.bar:SetHeight(3)
    f.bar:SetPoint("LEFT", track, "LEFT")
    f:EnableMouse(true)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:SetScript("OnEnter", function(self)
        self.hover = true
        showCountdown(self)
    end)
    f:SetScript("OnLeave", function(self)
        self.hover = false
        self.since = GetTime()
        showCountdown(self)
    end)
    f:SetScript("OnClick", function(self, button)
        local entry = self.entry
        nextToast(self)
        if button == "LeftButton" then ns.ShowEarningsHistory(entry) end
    end)
    f:SetScript("OnHide", function(self) self.entry = nil end)
    f:SetScript("OnUpdate", function(self, dt)
        if self.hover then return end

        if self.since then
            dt = math.min(dt, math.max(0, GetTime() - self.since))
            self.since = nil
        end
        self.left = self.left - dt
        if self.left <= 0.000001 then nextToast(self) else showCountdown(self) end
    end)
    return f
end

function ns.ShowEarningsToast(entry)
    if not toast then toast = makeToast() end
    local f = toast
    if f:IsShown() then
        if #queue >= 10 then table.remove(queue, 1) end
        queue[#queue + 1] = entry
        return
    end
    f.entry, f.left, f.seconds, f.hover = entry, lifetime, nil, false
    f.since = GetTime()
    f.profitTitle:SetText(entry.net and L.EARN_NET or L.EARN_GROSS)
    f.rateTitle:SetText(L.EARN_RATE)
    f:ClearAllPoints()
    f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, toastOffset())
    ns.RefreshEarningsToast()
    showCountdown(f)
    f:Show()
    if f:IsMouseOver() then f.hover = true; showCountdown(f) end
end

function ns.HideEarningsToast()
    wipe(queue)
    if toast then toast:Hide() end
end

local field
local function createField()
    local f = CreateFrame("Frame", nil, UIParent)
    field = f
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    local pos = ns.db.frames.fieldMap
    if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 65) end
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if ns.fieldMapEdit then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        ns.db.frames.fieldMap = { p, rp, x, y }
    end)
    f:SetScript("OnMouseWheel", function(_, delta)
        if not ns.fieldMapEdit then return end
        if IsShiftKeyDown() then
            ns.db.fieldOpacity = math.max(0.2, math.min(1, (ns.db.fieldOpacity or 0.62) + delta * 0.05))
        else ns.db.fieldSize = math.max(140, math.min(420, (ns.db.fieldSize or 230) + delta * 12)) end
        ns.RefreshFieldMap()
    end)
    f:SetScript("OnHide", function(self) self:StopMovingOrSizing() end)
    f.tiles, f.labels = {}, {}
    f.probe = f:CreateTexture(nil, "BACKGROUND")
    f.probe:Hide()
    f.caption = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.caption:SetPoint("BOTTOM", f, "TOP", 0, 2)
    f.objective = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.objective:SetPoint("TOP", f, "BOTTOM", 0, -2)
    f.entrance = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.goal = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    return f
end

local function onFieldMap(pos, view)
    return pos and pos[1] >= view[1] and pos[1] <= view[1] + view[3]
        and pos[2] >= view[2] and pos[2] <= view[2] + view[4]
end

local function placeFieldMark(mark, f, pos, view, scale, text)
    mark:ClearAllPoints()
    mark:SetPoint("CENTER", f, "TOPLEFT", (pos[1] - view[1]) * scale, -(pos[2] - view[2]) * scale)
    mark:SetText(text)
    mark:Show()
end

function ns.RefreshFieldMap()
    local d = ns.state.current
    if not (ns.db and ns.db.fieldMap) or not d or not d.bliz then
        if field then field:Hide() end
        return
    end
    local geo = W.resolveDungeonFloorGeometry(d)
    local here = W.confirmedFloor(d)
    local page = here or (geo.all and W.resolvePageByKey(geo, geo.all.key)) or (geo.pages and geo.pages[1])
    if not page or not (page.grid or page.img or page.tiles) then
        if field then field:Hide() end
        return
    end
    local f = field or createField()
    local v, size = W.viewOf(page), ns.db.fieldSize or 230
    local scale = size / math.max(v[3], v[4])
    f:SetSize(v[3] * scale, v[4] * scale)
    f:SetAlpha(ns.db.fieldOpacity or 0.62)
    if f.page ~= page or f.size ~= size then
        local set = W.resolveTileSet(page, f.probe)
        if not set then f:Hide(); return end
        W.drawTileLayer(page, set, v, scale, f, f, f.tiles)
        f.page, f.size = page, size
    end
    local title = ns.GetLocalizedText(d.name)
    if #geo.pages > 1 then
        title = title .. " · " .. (here and (L.FLOOR_HERE .. " " .. ns.GetLocalizedText(here.name or here.key)) or L.FLOOR_UNKNOWN)
    end
    f.caption:SetText(title)
    local entrance = geo.start and W.entranceOn(geo, page.key)
    if onFieldMap(entrance, v) then
        placeFieldMark(f.entrance, f, entrance, v, scale, "|cff80e6ad" .. L.LEG_ENTRANCE .. "|r")
    else f.entrance:Hide() end
    local nextIndex = ns.ResolveNextIncompleteStep and ns.ResolveNextIncompleteStep(d)
    local nextStep = d.steps[nextIndex]
    f.goal:Hide()
    if nextStep then
        local key, pos = W.stepOn(d, nextIndex, page.key)
        local objective = L.NEXT .. " · " .. (ns.GetLocalizedText(nextStep.name) or nextStep.id or L.TARGET)
        if key == page.key and onFieldMap(pos, v) then
            if nextStep.kind ~= "boss" then placeFieldMark(f.goal, f, pos, v, scale, "|cffffcf68→|r") end
        elseif key and key ~= page.key then
            local floor = W.resolvePageByKey(geo, key)
            if floor then objective = objective .. " (" .. ns.GetLocalizedText(floor.name or floor.key) .. ")" end
        end
        f.objective:SetWidth(math.max(140, size))
        f.objective:SetText(objective)
        f.objective:Show()
    else f.objective:Hide() end
    local n = 0
    for i, step in ipairs(d.steps) do
        if step.kind == "boss" then
            local key, pos = W.stepOn(d, i, page.key)
            if key == page.key and onFieldMap(pos, v) then
                n = n + 1
                local mark = f.labels[n] or f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                f.labels[n] = mark
                local progress = ns.BossMembers(d, i)
                local number = ns.ResolveBossEncounterOrderIndex(d, i)
                local label = ns.IsRouteStepCompleted(d, i) and "|cff80db89✓|r" or progress or tostring(number or "•")
                if i == nextIndex then label = "|cffffcf68→|r" .. label end
                placeFieldMark(mark, f, pos, v, scale, label)
            end
        end
    end
    for i = n + 1, #f.labels do f.labels[i]:Hide() end
    f:EnableMouse(ns.fieldMapEdit == true)
    f:EnableMouseWheel(ns.fieldMapEdit == true)
    f:Show()
end
