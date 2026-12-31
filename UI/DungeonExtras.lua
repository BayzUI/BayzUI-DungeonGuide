local _, ns = ...
local L, W = ns.L, ns.DungeonRouteWindow
local money = ns.EarningsMoney

local function locText(key, fallback)
    local tbl = ns.L or L
    if type(tbl) == "table" then
        local raw = rawget(tbl, key)
        if type(raw) == "string" and raw ~= "" and raw ~= key then return raw end
        local val = tbl[key]
        if type(val) == "string" and val ~= "" and val ~= key then return val end
    end
    return fallback
end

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
local function makeFlatHistoryBtn(parent, text, w, h, onClick, isClose)
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(w, h)
    b:EnableMouse(true)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        if isClose then
            b:SetBackdropColor(0.24, 0.11, 0.12, 0.96)
            b:SetBackdropBorderColor(0.88, 0.39, 0.36, 0.95)
        else
            b:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
            b:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
            if ns.Skin and ns.Skin.Button then ns.Skin.Button(b) end
        end
    end
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    fs:SetTextColor(0.929, 0.957, 0.969, 1.00)
    fs:SetText(text or "")
    b.label = fs
    function b:SetText(txt) fs:SetText(txt or "") end
    function b:GetText() return fs:GetText() end
    function b:GetFontString() return fs end
    b:SetScript("OnEnter", function(self)
        if not self.SetBackdropColor then return end
        if isClose then
            self:SetBackdropColor(0.36, 0.15, 0.16, 1)
            self:SetBackdropBorderColor(0.98, 0.48, 0.44, 1)
        else
            self:SetBackdropColor(0.18, 0.24, 0.30, 1)
            self:SetBackdropBorderColor(0.918, 0.514, 0.494, 0.95)
        end
    end)
    b:SetScript("OnLeave", function(self)
        if not self.SetBackdropColor then return end
        if isClose then
            self:SetBackdropColor(0.24, 0.11, 0.12, 0.96)
            self:SetBackdropBorderColor(0.88, 0.39, 0.36, 0.95)
        else
            self:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
            self:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        end
    end)
    b:SetScript("OnMouseDown", function() fs:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function() fs:SetPoint("CENTER", 0, 0) end)
    b:SetScript("OnClick", onClick)
    return b
end

local function makeKpiTile(parent, x, y, w, h)
    local t = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    t:SetPoint("TOPLEFT", x, -y)
    t:SetSize(w, h)
    if t.SetBackdrop then
        t:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        t:SetBackdropColor(0.082, 0.114, 0.145, 0.96)
        t:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.85)
    end
    t.bar = t:CreateTexture(nil, "ARTWORK")
    t.bar:SetPoint("TOPLEFT", 0, 0)
    t.bar:SetPoint("BOTTOMLEFT", 0, 0)
    t.bar:SetWidth(2)
    t.bar:SetColorTexture(0.831, 0.651, 0.290, 0.90)
    t.k = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    t.k:SetPoint("TOPLEFT", 7, -4)
    t.k:SetPoint("TOPRIGHT", -5, -4)
    t.k:SetJustifyH("LEFT")
    if t.k.SetWordWrap then t.k:SetWordWrap(false) end
    t.v = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.v:SetPoint("BOTTOMLEFT", 7, 4)
    t.v:SetPoint("BOTTOMRIGHT", -5, 4)
    t.v:SetJustifyH("LEFT")
    if t.v.SetWordWrap then t.v:SetWordWrap(false) end
    function t:Set(kText, vText, r, g, b)
        self.k:SetText(kText or "")
        self.v:SetText(vText or "—")
        if r then
            self.v:SetTextColor(r, g, b)
            self.bar:SetColorTexture(r, g, b, 0.90)
        else
            self.v:SetTextColor(0.929, 0.957, 0.969)
            self.bar:SetColorTexture(0.204, 0.298, 0.357, 0.85)
        end
    end
    return t
end

local function acquireDetailRow(f, idx)
    f.detailRows = f.detailRows or {}
    local row = f.detailRows[idx]
    if row then return row end
    row = CreateFrame("Frame", nil, f.content)
    row:SetHeight(20)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, (idx % 2 == 0) and 0.035 or 0.012)
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetPoint("TOPLEFT", 0, 0)
    row.bar:SetPoint("BOTTOMLEFT", 0, 0)
    row.bar:SetWidth(2)
    row.bar:SetColorTexture(0.204, 0.298, 0.357, 0.75)
    row.left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.left:SetPoint("LEFT", 8, 0)
    row.left:SetJustifyH("LEFT")
    if row.left.SetWordWrap then row.left:SetWordWrap(false) end
    row.mid = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.mid:SetPoint("LEFT", 310, 0)
    row.mid:SetWidth(210)
    row.mid:SetJustifyH("LEFT")
    if row.mid.SetWordWrap then row.mid:SetWordWrap(false) end
    row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.right:SetPoint("RIGHT", -8, 0)
    row.right:SetWidth(150)
    row.right:SetJustifyH("RIGHT")
    if row.right.SetWordWrap then row.right:SetWordWrap(false) end
    row.left:SetPoint("RIGHT", row.mid, "LEFT", -8, 0)
    f.detailRows[idx] = row
    return row
end

local function clearDetailRows(f)
    if not (f and f.detailRows) then return end
    for i = 1, #f.detailRows do
        f.detailRows[i]:Hide()
    end
end

local function syncHistoryScrollBar(f)
    if not (f and f.scroll and f.track and f.thumb) then return end
    if f.scroll.UpdateScrollChildRect then pcall(f.scroll.UpdateScrollChildRect, f.scroll) end
    local maxScroll = f.scroll.GetVerticalScrollRange and (f.scroll:GetVerticalScrollRange() or 0) or 0
    if maxScroll <= 1 then
        f.track:Hide()
        return
    end
    local trackH = (f.track.GetHeight and f.track:GetHeight()) or 160
    if trackH <= 0 then trackH = 160 end
    local th = math.max(18, math.floor(trackH * 0.35))
    local cur = f.scroll.GetVerticalScroll and (f.scroll:GetVerticalScroll() or 0) or 0
    local ratio = math.max(0, math.min(1, cur / maxScroll))
    f.thumb:SetHeight(th)
    f.thumb:SetPoint("TOP", f.track, "TOP", 0, -math.floor((trackH - th) * ratio + 0.5))
    f.track:Show()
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
    if count == 0 then return nil end
    return {
        count = count,
        seconds = seconds,
        cash = cash,
        total = total,
        hourly = total * 3600 / math.max(1, seconds),
        partial = partial,
    }
end

local function refreshHistory()
    if not history or not history:IsShown() then return end
    local runs = ns.char.earningsHistory or {}
    clearDetailRows(history)
    if history.modeBtn then
        local rollCount = ns.ForeverCompanion and #(ns.ForeverCompanion.GetRollHistory()) or 0
        if historyMode == "rolls" then
            history.modeBtn:SetText(L.ROLL_RUN_LOG_BTN:format(#runs))
        else
            history.modeBtn:SetText(L.ROLL_HISTORY_BTN:format(rollCount))
        end
    end
    if historyMode == "rolls" then
        local hdr = rawget(history, "header")
        if type(hdr) == "table" and hdr.Hide then hdr:Hide() end
        for _, button in ipairs(history.rows) do button:Hide() end
        if history.pager then history.pager:Hide() end
        if history.kpiStrip then history.kpiStrip:Hide() end
        history.scope:Hide()
        history.title:SetText(L.ROLL_HISTORY_TITLE)
        local rolls = ns.ForeverCompanion and ns.ForeverCompanion.GetRollHistory() or {}
        history.summary:ClearAllPoints()
        history.summary:SetPoint("TOPLEFT", 18, -42)
        history.summary:SetWidth(716)
        history.summary:SetText(L.ROLL_HISTORY_SUMMARY:format(#rolls))
        history.scroll:ClearAllPoints()
        history.scroll:SetPoint("TOPLEFT", 16, -66)
        history.scroll:SetPoint("BOTTOMRIGHT", -22, 14)
        local rowW = 706
        if #rolls == 0 then
            history.body:SetText(L.ROLL_HISTORY_EMPTY)
            history.body:Show()
            history.content:SetHeight(40)
        else
            history.body:SetText("")
            history.body:Hide()
            local y = 2
            for idx, r in ipairs(rolls) do
                local dr = acquireDetailRow(history, idx)
                dr:SetPoint("TOPLEFT", 0, -y)
                dr:SetWidth(rowW)
                local stamp = r.ts and r.ts > 0 and date("%H:%M:%S", r.ts) or ""
                local rv = r.roll and (" [" .. r.roll .. "]") or ""
                dr.bar:SetColorTexture(0.831, 0.651, 0.290, 0.72)
                dr.left:SetText((r.color or "|cffffffff") .. "[" .. (r.actionLabel or r.action or "") .. "]|r" .. rv .. "  " .. (r.link or r.itemName or r.text or ""))
                dr.mid:SetText("")
                dr.right:SetText("|cff8fa0b0" .. stamp .. "|r")
                dr:Show()
                y = y + 21
            end
            history.content:SetHeight(math.max(1, y + 6))
        end
        syncHistoryScrollBar(history)
        return
    end
    local hdr = rawget(history, "header")
    if type(hdr) == "table" and hdr.Show then hdr:Show() end
    history.scope:Show()
    local maxPage = math.max(1, math.ceil(#runs / PAGE_ROWS))
    if historyPage > maxPage then historyPage = maxPage end
    if historyPage < 1 then historyPage = 1 end
    local offset = (historyPage - 1) * PAGE_ROWS
    local showPager = maxPage > 1
    if history.pager then
        history.pager:SetShown(showPager)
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
    history.title:SetText(L.EARNINGS_HISTORY)
    local i = 1
    for label in L.HISTORY_COLUMNS:gmatch("[^|]+") do
        history.columns[i]:SetText(label)
        i = i + 1
    end
    for _, button in ipairs(history.rows) do
        if ns.Skin then ns.Skin.Row(button, active and button.run == active) end
        if active and button.run == active then button:LockHighlight() else button:UnlockHighlight() end
    end

    local sumData = historySummary(runs, selectedDungeonOnly and active)
    local kpi = history.kpiStrip
    if kpi and kpi.tiles then
        kpi:Show()
        local tiles = kpi.tiles
        if active then
            local a = active.audit
            local netVal = active.net or active.total or 0
            local rateVal = active.netHourly or active.hourly or 0
            local mark = isPartial(active) and "≈" or ""
            local pr, pg, pb = 0.929, 0.957, 0.969
            if netVal > 0 then pr, pg, pb = 0.34, 0.88, 0.56
            elseif netVal < 0 then pr, pg, pb = 0.96, 0.45, 0.36 end
            local durText = ("%d:%02d"):format(math.floor(active.seconds / 60), active.seconds % 60)
            local runsTxt = sumData and ("%d · %s"):format(sumData.count, durText) or durText
            tiles[1]:Set(locText("EARN_KPI_RUNS", "Runs") .. " / " .. locText("EARN_KPI_TIME", "Time"), runsTxt, 0.68, 0.86, 0.98)
            tiles[2]:Set(locText("EARN_KPI_NET", "Net"), mark .. money(netVal), pr, pg, pb)
            tiles[3]:Set(locText("EARN_KPI_RATE", "G/hr"), mark .. money(rateVal), pr, pg, pb)
            tiles[4]:Set(locText("EARN_KPI_DELTA", "Wallet"), a and a.delta and money(a.delta) or "—", 0.98, 0.86, 0.48)
            tiles[5]:Set(locText("EARN_KPI_SUPPLY", "Supply"), (a and a.hasBags) and ("×" .. a.used .. " " .. money(a.cost)) or "—", 0.92, 0.62, 0.42)
            local basisTxt = active.useAuction and locText("EARN_BASIS_AH", "Auction") or locText("EARN_BASIS_VENDOR", "Vendor")
            tiles[6]:Set(active.name or "-", basisTxt, 0.56, 0.82, 0.96)
        else
            for ti = 1, #tiles do tiles[ti]:Set("—", "—") end
        end
    end
    history.summary:ClearAllPoints()
    history.summary:SetPoint("TOPLEFT", 18, -348)
    history.summary:SetWidth(showPager and 548 or 716)
    if sumData then
        history.summary:SetText(string.format("%s · %s %s · %s %s",
            selectedDungeonOnly and L.HISTORY_DUNGEON or L.HISTORY_ALL,
            locText("EARN_KPI_NET", "Net"), sumData.partial .. money(sumData.total),
            locText("EARN_KPI_RATE", "G/hr"), sumData.partial .. money(sumData.hourly)))
    else
        history.summary:SetText("")
    end
    history.scroll:ClearAllPoints()
    history.scroll:SetPoint("TOPLEFT", 16, -370)
    history.scroll:SetPoint("BOTTOMRIGHT", -22, 14)

    if not active then
        history.body:SetText(L.HISTORY_EMPTY)
        history.body:Show()
        history.content:SetHeight(40)
        syncHistoryScrollBar(history)
        return
    end
    history.body:SetText("")
    history.body:Hide()
    local rowIdx, y, rowW = 0, 2, 706
    local function pushSection(title, r, g, b)
        rowIdx = rowIdx + 1
        local dr = acquireDetailRow(history, rowIdx)
        dr:SetPoint("TOPLEFT", 0, -y)
        dr:SetWidth(rowW)
        dr.bar:SetColorTexture(r, g, b, 0.95)
        dr.left:SetText(string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255), title))
        dr.mid:SetText("")
        dr.right:SetText("")
        dr:Show()
        y = y + 21
    end
    local function pushRow(leftTxt, midTxt, rightTxt, r, g, b)
        rowIdx = rowIdx + 1
        local dr = acquireDetailRow(history, rowIdx)
        dr:SetPoint("TOPLEFT", 0, -y)
        dr:SetWidth(rowW)
        dr.bar:SetColorTexture(r or 0.25, g or 0.34, b or 0.42, 0.80)
        dr.left:SetText(leftTxt or "")
        dr.mid:SetText(midTxt or "")
        dr.right:SetText(rightTxt or "")
        dr:Show()
        y = y + 21
    end

    local record = ns.RunRecordText(active)
    if record ~= "" then
        pushSection(L.EARN_RECORD_TITLE, 1, 0.82, 0.29)
        pushRow(record, "", "", 0.83, 0.65, 0.29)
        if active.kills and not active.clear then pushRow("|cff8fa4b4" .. L.EARN_NO_CLEAR .. "|r", "", "", 0.55, 0.58, 0.62) end
    end
    if active.kills and #active.kills > 0 then
        pushSection(L.EARN_KILLS_TITLE, 0.56, 0.82, 0.96)
        for _, kill in ipairs(active.kills) do pushRow(ns.RunKillName(kill), "", ns.RunClock(kill.at), 0.38, 0.62, 0.78) end
    end

    if active.audit and type(active.audit.rows) == "table" then
        local hasAudit = false
        for _, row in ipairs(active.audit.rows) do
            if not row.ready or (row.used or 0) > 0 or (row.unclear or 0) > 0 then
                if not hasAudit then
                    hasAudit = true
                    pushSection(locText("EARN_AUDIT_TITLE", "Audit Breakdown"), 0.38, 0.78, 0.96)
                end
                local name = row.name or ("item:" .. tostring(row.id))
                local mid = ("%d → %d"):format(row.before or 0, row.after or 0)
                local right = (not row.ready) and "?" or ((row.used or 0) > 0 and ("×" .. row.used .. " " .. (row.unit and row.unit > 0 and money(row.unit * row.used) or "?")) or "")
                pushRow(name, mid, right, 0.92, 0.62, 0.42)
            end
        end
    else
        pushRow("|cffffaa44" .. L.EARN_LEGACY .. "|r", "", "", 0.95, 0.68, 0.28)
    end

    if type(active.details) == "table" and #active.details > 0 then
        pushSection(locText("EARN_LOOT_TITLE", "Loot Details") .. " (" .. #active.details .. ")", 0.98, 0.80, 0.34)
        for _, item in ipairs(active.details) do
            local label = item.name or ns.CoerceSafeString(ns.UnwrapSafeValue((C_Item and C_Item.GetItemInfo) or GetItemInfo, item.item)) or tostring(item.item)
            local qty = item.count or 1
            if item.vendor then
                local quote = item.auction and money(item.auction) or "—"
                local useAh = active.useAuction and item.auction ~= nil
                local unit = useAh and item.auction or item.vendor
                local basis = useAh and ("|cff45d4a0[" .. locText("EARN_BASIS_AH", "AH") .. "]|r") or ("|cff8fa4b4[" .. locText("EARN_BASIS_VENDOR", "V") .. "]|r")
                pushRow("|cffffcf68" .. label .. "|r ×" .. qty, L.HISTORY_PRICES:format(money(item.vendor), quote), basis .. " " .. money(unit * qty), useAh and 0.27 or 0.56, useAh and 0.83 or 0.64, useAh and 0.63 or 0.72)
            else
                pushRow("|cffffcf68" .. label .. "|r ×" .. qty, L.SETTLEMENT_UNKNOWN:format(qty), "—", 0.55, 0.58, 0.62)
            end
        end
    end
    history.content:SetHeight(math.max(1, y + 8))
    syncHistoryScrollBar(history)
end
ns.RefreshEarningsHistory = refreshHistory

function ns.ShowEarningsHistory(focus)
    if not history then
        local f = CreateFrame("Frame", "BayzUIDungeonEarningsHistory", UIParent, "BackdropTemplate")
        history = f
        f:SetSize(752, 540)
        local savedPos = ns.db and ns.db.frames and ns.db.frames.earningsHistory
        if type(savedPos) == "table" and savedPos[1] then
            f:SetPoint(savedPos[1], UIParent, savedPos[2] or savedPos[1], savedPos[3] or 0, savedPos[4] or 0)
        else
            f:SetPoint("CENTER")
        end
        f:SetClampedToScreen(true)
        if ns.GamePad then ns.GamePad.KeepOnScreen(f) end
        settlementPanel(f, 34)
        ns.UIKit:ElevateModal(f, 270)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local p, _, rp, x, y = self:GetPoint(1)
            if p and ns.db then
                ns.db.frames = ns.db.frames or {}
                ns.db.frames.earningsHistory = { p, rp, x, y }
            end
        end)
        f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        f.title:SetPoint("TOPLEFT", 16, -10)
        local close = makeFlatHistoryBtn(f, "X", 22, 22, function() f:Hide() end, true)
        close:SetPoint("TOPRIGHT", -8, -6)
        f.scope = makeFlatHistoryBtn(f, "", 188, 22, function()
            selectedDungeonOnly = not selectedDungeonOnly
            refreshHistory()
        end, false)
        f.scope:SetPoint("TOPRIGHT", -36, -6)
        f.modeBtn = makeFlatHistoryBtn(f, "", 136, 22, function()
            historyMode = historyMode == "runs" and "rolls" or "runs"
            f.scroll:SetVerticalScroll(0)
            refreshHistory()
        end, false)
        f.modeBtn:SetPoint("RIGHT", f.scope, "LEFT", -6, 0)
        local pager = CreateFrame("Frame", nil, f)
        pager:SetSize(156, 20)
        pager:SetPoint("TOPRIGHT", -14, -345)
        local prevBtn = makeFlatHistoryBtn(pager, "<", 24, 18, function() historyPage = math.max(1, historyPage - 1); refreshHistory() end, false)
        prevBtn:SetPoint("LEFT")
        local nextBtn = makeFlatHistoryBtn(pager, ">", 24, 18, function() historyPage = historyPage + 1; refreshHistory() end, false)
        nextBtn:SetPoint("RIGHT")
        f.pageText = pager:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.pageText:SetPoint("CENTER")
        f.pager = pager
        pager:Hide()
        local header = CreateFrame("Frame", nil, f)
        header:SetPoint("TOPLEFT", 12, -38)
        header:SetSize(726, 19)
        f.header = header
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
        local kpiStrip = CreateFrame("Frame", nil, f)
        kpiStrip:SetPoint("TOPLEFT", 16, -304)
        kpiStrip:SetSize(720, 38)
        kpiStrip.tiles = {}
        local kpiWidths = { 104, 128, 128, 118, 120, 102 }
        local kx = 0
        for ti = 1, #kpiWidths do
            kpiStrip.tiles[ti] = makeKpiTile(kpiStrip, kx, 0, kpiWidths[ti], 36)
            kx = kx + kpiWidths[ti] + 4
        end
        f.kpiStrip = kpiStrip

        f.summary = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        f.summary:SetPoint("TOPLEFT", 18, -348)
        f.summary:SetWidth(716)
        f.summary:SetJustifyH("LEFT")
        if f.summary.SetWordWrap then f.summary:SetWordWrap(false) end

        f.scroll = CreateFrame("ScrollFrame", nil, f)
        f.scroll:SetPoint("TOPLEFT", 16, -370)
        f.scroll:SetPoint("BOTTOMRIGHT", -22, 14)
        f.scroll:EnableMouseWheel(true)
        local track = CreateFrame("Frame", nil, f)
        track:SetPoint("TOPLEFT", f.scroll, "TOPRIGHT", 4, 0)
        track:SetPoint("BOTTOMLEFT", f.scroll, "BOTTOMRIGHT", 4, 0)
        track:SetWidth(6)
        local trackBg = track:CreateTexture(nil, "BACKGROUND")
        trackBg:SetAllPoints()
        trackBg:SetColorTexture(0.047, 0.067, 0.086, 0.96)
        local thumb = track:CreateTexture(nil, "ARTWORK")
        thumb:SetWidth(6)
        thumb:SetHeight(24)
        thumb:SetPoint("TOP", track, "TOP", 0, 0)
        thumb:SetColorTexture(0.831, 0.651, 0.290, 0.85)
        track:EnableMouse(true)
        track:Hide()
        f.track, f.thumb = track, thumb
        local function dragScrollTo()
            local maxScroll = f.scroll.GetVerticalScrollRange and (f.scroll:GetVerticalScrollRange() or 0) or 0
            local top = track.GetTop and track:GetTop()
            local scale = track.GetEffectiveScale and track:GetEffectiveScale()
            local _, cy = GetCursorPosition()
            local room = (track.GetHeight and track:GetHeight() or 160) - (thumb.GetHeight and thumb:GetHeight() or 24)
            if not (maxScroll > 1 and top and scale and scale > 0 and cy and room > 0) then return end
            local ratio = math.max(0, math.min(1, (top - cy / scale) / room))
            f.scroll:SetVerticalScroll(ratio * maxScroll)
            syncHistoryScrollBar(f)
        end
        track:SetScript("OnMouseDown", function(self, btn)
            if btn ~= "LeftButton" then return end
            dragScrollTo()
            self:SetScript("OnUpdate", function(s)
                if type(IsMouseButtonDown) == "function" and not IsMouseButtonDown("LeftButton") then
                    s:SetScript("OnUpdate", nil)
                    return
                end
                dragScrollTo()
            end)
        end)
        track:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
        track:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
        f.scroll:SetScript("OnMouseWheel", function(self, delta)
            local maxScroll = self.GetVerticalScrollRange and (self:GetVerticalScrollRange() or 0) or 0
            local cur = self.GetVerticalScroll and (self:GetVerticalScroll() or 0) or 0
            self:SetVerticalScroll(math.max(0, math.min(maxScroll, cur - delta * 42)))
            syncHistoryScrollBar(f)
        end)
        f.content = CreateFrame("Frame", nil, f.scroll)
        f.content:SetSize(708, 1)
        f.body = f.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        f.body:SetPoint("TOPLEFT", 6, -6)
        f.body:SetWidth(694)
        f.body:SetJustifyH("LEFT")
        f.body:SetSpacing(3)
        f.scroll:SetScrollChild(f.content)
        if UISpecialFrames then table.insert(UISpecialFrames, "BayzUIDungeonEarningsHistory") end
    end
    if focus ~= nil then
        historyMode = "runs"
        historyPage = 1
    end
    selected = focus
    history:Show()
    history:Raise()
    history.scroll:SetVerticalScroll(0)
    refreshHistory()
end

local toast, queue = nil, {}
local DEFAULT_LIFETIME, width = 10, 436
local TOAST_KILLS = 14

local function settlementDuration()
    local raw = ns.db and ns.db.settlementDuration
    if ns.ClampSettlementDuration then
        return ns.ClampSettlementDuration(raw == nil and DEFAULT_LIFETIME or raw)
    end
    raw = tonumber(raw)
    if not raw or raw ~= raw then return DEFAULT_LIFETIME end
    return math.max(0, math.min(60, math.floor(raw + 0.5)))
end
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
    local dur = f.totalDuration
    if dur == nil then dur = DEFAULT_LIFETIME end
    if dur <= 0 then
        if f.seconds ~= 0 or f.held ~= false then
            f.seconds, f.held = 0, false
            f.clock:SetText(locText("EARN_MANUAL", "Manual"))
        end
        f.bar:SetWidth(width - 28)
        return
    end
    local left = math.max(0, f.left or 0)
    local seconds = math.ceil(left)
    if f.seconds ~= seconds or f.held ~= f.hover then
        f.seconds, f.held = seconds, f.hover
        f.clock:SetText((f.hover and "Ⅱ  " or "") .. L.EARN_SECONDS:format(seconds))
    end
    f.bar:SetWidth(math.max(1, (width - 28) * math.min(1, left / dur)))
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
    local record, kills = ns.RunRecordText(entry), entry.kills or {}
    f.record:SetText(record)
    local shown = #kills > TOAST_KILLS and TOAST_KILLS - 1 or #kills
    for i, cell in ipairs(f.kills) do
        local kill = i <= shown and kills[i]
        cell:SetText(kill and ("|cffffd24a" .. ns.RunClock(kill.at) .. "|r  " .. ns.RunKillName(kill))
            or (i == shown + 1 and #kills > shown and L.EARN_KILLS_MORE:format(#kills - shown)) or "")
    end
    local extra = (record ~= "" and 19 or 0) + math.ceil(math.min(#kills, TOAST_KILLS) / 2) * 16
    f:SetHeight(132 + extra)
    f.hint:ClearAllPoints()
    f.hint:SetPoint("TOPLEFT", 14, -(102 + extra))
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
    f.record = label("GameFontHighlightSmall", 16, 102, width - 32, theme.textBody)
    f.labels = { f.title, f.profit, f.rate, f.wallet, f.supply, f.hint, f.record }
    f.kills = {}
    for i = 1, TOAST_KILLS do
        local right = i % 2 == 0
        local cell = label("GameFontHighlightSmall", right and 228 or 16, 121 + math.floor((i - 1) / 2) * 16,
            right and 194 or 198, theme.textBody)
        f.kills[i], f.labels[#f.labels + 1] = cell, cell
    end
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
        if button == "LeftButton" then
            historyMode = "runs"
            historyPage = 1
            ns.ShowEarningsHistory(entry)
        end
    end)
    f:SetScript("OnHide", function(self) self.entry = nil end)
    f:SetScript("OnUpdate", function(self, dt)
        local dur = self.totalDuration
        if dur == nil then dur = DEFAULT_LIFETIME end
        if dur <= 0 or self.hover then return end

        if self.since then
            dt = math.min(dt, math.max(0, GetTime() - self.since))
            self.since = nil
        end
        self.left = self.left - dt
        if self.left <= 0.000001 then nextToast(self) else showCountdown(self) end
    end)
    return f
end

function ns.ApplySettlementDuration()
    local f = toast
    if not (f and f:IsShown()) then return end
    local dur = settlementDuration()
    f.totalDuration = dur
    f.left = dur
    f.seconds = nil
    f.since = GetTime()
    showCountdown(f)
end

function ns.ShowEarningsToast(entry)
    if not toast then toast = makeToast() end
    local f = toast
    if f:IsShown() then
        if #queue >= 10 then table.remove(queue, 1) end
        queue[#queue + 1] = entry
        return
    end
    local dur = settlementDuration()
    f.entry, f.totalDuration, f.left, f.seconds, f.hover = entry, dur, dur, nil, false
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
local FIELD_ARROW_TEX = "Interface\\Minimap\\MinimapArrow"
local FIELD_CHECK_TEX = "Interface\\RaidFrame\\ReadyCheck-Ready"
local FIELD_PORTRAIT_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local FIELD_MEDALLION_TEX = {
    bg       = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionBg",
    numBg    = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionNumBg",
    final    = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionFinal",
    boss     = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionBoss",
    optional = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionOptional",
    rare     = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionRare",
}
local FIELD_LINK_ATLAS = { "Dungeon", "poi-door-arrow-up", "poi-door-left" }
local FIELD_PATH_DONE = { 0.38, 0.42, 0.48 }
local FIELD_EDIT_BORDER = { 1.0, 0.82, 0.25, 0.95 }
local FIELD_ROUTE_OUTLINE = { 0, 0, 0 }
local FIELD_NAV_EDGE = { 0.01, 0.14, 0.18 }
local FIELD_NAV_BODY = { 0.08, 0.96, 0.88 }
local FIELD_NAV_CORE = { 0.90, 1.00, 1.00 }
local FIELD_NAV_DROP = { 1.00, 0.66, 0.14 }
local FIELD_NAV_PORTAL = { 0.78, 0.42, 1.00 }
local FIELD_NAV_FLOOR = { 0.36, 0.82, 1.00 }
local FIELD_RING_FINAL = { 1.00, 0.82, 0.22 }
local FIELD_RING_OPTIONAL = { 0.72, 0.76, 0.84 }
local FIELD_RING_BOSS = { 0.95, 0.38, 0.34 }
local fieldViewScratch = { 0, 0, 0, 0 }
local fieldCenterScratch = { 0, 0 }
local FIELD_STYLE_ORDER = { "default", "outline", "dark", "blueprint" }
local FIELD_STYLES = {
    default = {
        bg = { 0.03, 0.05, 0.08, 0.34 },
        tileDesat = false,
        tileTint = { 1.0, 1.0, 1.0 },
        tileAlphaScale = 1.0,
        borderColor = { 0.45, 0.56, 0.68, 0.55 },
        borderSize = 1,
        routeOutline = 1.6,
        routeWidth = 1.8,
        navWidth = 2.6,
        pinScale = 1.0,
    },
    outline = {
        bg = { 0.02, 0.05, 0.09, 0.46 },
        tileDesat = true,
        tileTint = { 0.72, 0.88, 1.0 },
        tileAlphaScale = 0.74,
        borderColor = { 0.16, 0.90, 0.96, 0.92 },
        borderSize = 2,
        routeOutline = 3.0,
        routeWidth = 2.2,
        navWidth = 3.2,
        pinScale = 1.08,
    },
    dark = {
        bg = { 0.01, 0.02, 0.04, 0.82 },
        tileDesat = false,
        tileTint = { 0.52, 0.58, 0.66 },
        tileAlphaScale = 0.86,
        borderColor = { 0.918, 0.514, 0.494, 0.75 },
        borderSize = 1,
        routeOutline = 2.2,
        routeWidth = 2.1,
        navWidth = 3.0,
        pinScale = 1.04,
    },
    blueprint = {
        bg = { 0.02, 0.08, 0.18, 0.76 },
        tileDesat = true,
        tileTint = { 0.48, 0.78, 1.00 },
        tileAlphaScale = 0.72,
        borderColor = { 0.30, 0.82, 1.00, 0.94 },
        borderSize = 2,
        routeOutline = 2.6,
        routeWidth = 2.2,
        navWidth = 3.2,
        pinScale = 1.06,
    },
}

local function isFieldEditActive()
    if ns.fieldMapEdit == true then return true end
    return type(IsAltKeyDown) == "function" and (IsAltKeyDown() and true or false) or false
end

local function fieldStyleSpec()
    local key = ns.NormalizeFieldStyle and ns.NormalizeFieldStyle(ns.db and ns.db.fieldStyle) or (ns.db and ns.db.fieldStyle) or "default"
    return key, FIELD_STYLES[key] or FIELD_STYLES.default
end

local function outlineFont(fs, sizeDelta)
    if not (fs and fs.GetFont and fs.SetFont) then return end
    local face, size = fs:GetFont()
    if face then
        local sz = math.max(8, (size or 11) + (sizeDelta or 0))
        pcall(fs.SetFont, fs, face, sz, "OUTLINE")
    end
end

local function makeCircle(parent, layer, size, sub)
    if W and W.applyCircularMask then
        return W.applyCircularMask(parent, layer, size, sub)
    end
    local tex = parent:CreateTexture(nil, layer, nil, sub)
    tex:SetSize(size, size)
    tex:SetPoint("CENTER")
    tex:SetColorTexture(1, 1, 1, 1)
    return tex
end

local function applyFieldBorders(f, spec, edit)
    if not f.borders then return end
    local col = edit and FIELD_EDIT_BORDER or spec.borderColor
    local th = edit and 2 or (spec.borderSize or 1)
    f.borders[1]:SetHeight(th)
    f.borders[2]:SetHeight(th)
    f.borders[3]:SetWidth(th)
    f.borders[4]:SetWidth(th)
    for i = 1, 4 do
        f.borders[i]:SetColorTexture(col[1], col[2], col[3], col[4])
    end
end

local function fitFieldPill(fs, maxW, wrap)
    if not fs then return end
    if wrap then
        fs:SetWidth(maxW)
        return
    end
    fs:SetWidth(0)
    local sw = (fs.GetStringWidth and fs:GetStringWidth()) or 0
    if sw > maxW then
        fs:SetWidth(maxW)
        if ns.UIKit and ns.UIKit.FitFontString then
            pcall(ns.UIKit.FitFontString, ns.UIKit, fs, maxW, 1)
        end
    else
        fs:SetWidth(math.max(40, math.ceil(sw + 4)))
    end
end

local function anchorFieldHint(f, hint)
    hint:ClearAllPoints()
    if f.objective and f.objective:IsShown() then
        hint:SetPoint("TOP", f.objective, "BOTTOM", 0, -4)
    else
        hint:SetPoint("TOP", f, "BOTTOM", 0, -4)
    end
end

-- The line under the overlay: how to move and zoom it, and the player's own key that hides it.
function ns.GetFieldKeyHint()
    local key = ns.db and ns.NormalizeFieldMapKey and ns.NormalizeFieldMapKey(ns.db.fieldMapKey) or ""
    if key == "" and type(GetBindingKey) == "function" then
        key = ns.CoerceSafeString(ns.UnwrapSafeValue(GetBindingKey, "BAYZUIDUNGEONGUIDE_FIELD_MAP")) or ""
    end
    if key ~= "" and type(GetBindingText) == "function" then
        key = ns.CoerceSafeString(ns.UnwrapSafeValue(GetBindingText, key)) or key
    end
    return L.FIELD_KEYS:format(key ~= "" and key or "/bzdg overlay")
end

local function isFieldCombatNow(combatOverride)
    if combatOverride ~= nil then return combatOverride == true end
    if ns.InCombat and ns.InCombat() then return true end
    if InCombatLockdown and InCombatLockdown() then return true end
    if ns.state and ns.state.inCombat == true then return true end
    return false
end

function ns.ApplyFieldMapAlpha(combatOverride)
    local f = field
    if not f then return end
    local _, spec = fieldStyleSpec()
    local baseOpacity = ns.ClampFieldOpacity and ns.ClampFieldOpacity(ns.db and ns.db.fieldOpacity)
        or (ns.db and ns.db.fieldOpacity) or 0.65
    local edit = isFieldEditActive()
    local inCombat = isFieldCombatNow(combatOverride)
    local fadeOn = not (ns.db and ns.db.combatFade == false)
    local rawCombatAlpha = tonumber(ns.db and ns.db.combatAlpha)
    local combatAlpha = (rawCombatAlpha and rawCombatAlpha == rawCombatAlpha) and rawCombatAlpha or 0.45
    local combatFading = inCombat and fadeOn and not edit and combatAlpha < 1.0
    local effOpacity = baseOpacity
    if combatFading then
        effOpacity = baseOpacity * math.max(0.35, math.min(1.0, combatAlpha))
    end
    f._lastInCombat = inCombat
    f._combatFading = combatFading
    f._effOpacity = effOpacity
    f:SetAlpha(1)

    local bg = spec.bg
    if f.bg then
        f.bg:SetColorTexture(bg[1], bg[2], bg[3], math.min(0.92, bg[4] * (0.45 + effOpacity * 0.65)))
    end
    if f.tileLayer then
        local tileMin = combatFading and 0.08 or 0.14
        f.tileLayer:SetAlpha(math.max(tileMin, math.min(1.0, effOpacity * (spec.tileAlphaScale or 1.0))))
    end
    if f.ink then
        local inkMin = combatFading and 0.55 or 0.76
        f.ink:SetAlpha(math.max(inkMin, math.min(1.0, effOpacity + 0.32)))
    end
    if f.hudLayer then
        local hudMin = combatFading and 0.65 or 0.86
        f.hudLayer:SetAlpha(math.max(hudMin, math.min(1.0, effOpacity + 0.35)))
    end
end

local function saveFieldPos(f)
    if not (f and f.GetPoint) then return end
    local p, _, rp, x, y = f:GetPoint()
    if p and ns.db and ns.db.frames then
        ns.db.frames.fieldMap = { p, rp, x, y }
    end
end

local function syncFieldEditMode(f)
    if not f then return false end
    local edit = isFieldEditActive()
    local _, spec = fieldStyleSpec()
    f.editActive = edit
    f:EnableMouse(edit)
    f:EnableMouseWheel(edit)
    if f.resizeGrip then
        f.resizeGrip:SetShown(edit)
        f.resizeGrip:EnableMouse(edit)
    end
    local styleBtn = rawget(f, "styleBtn")
    if type(styleBtn) == "table" then
        styleBtn:SetShown(edit)
        styleBtn:EnableMouse(edit)
    end
    local closeBtn = rawget(f, "closeBtn")
    if type(closeBtn) == "table" then
        closeBtn:SetShown(edit)
        closeBtn:EnableMouse(edit)
    end
    local zoomBadge = rawget(f, "zoomBadge")
    if type(zoomBadge) == "table" and zoomBadge.ClearAllPoints then
        zoomBadge:ClearAllPoints()
        if edit and type(closeBtn) == "table" then
            zoomBadge:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
        else
            zoomBadge:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -4)
        end
    end
    if f.altHint then
        local fw = (f.GetWidth and f:GetWidth()) or (ns.db and ns.db.fieldSize) or 240
        f.altHint:SetText(L.FIELD_ALT_HINT or "")
        fitFieldPill(f.altHint, math.max(180, fw + 44), true)
        anchorFieldHint(f, f.altHint)
        f.altHint:SetShown(edit)
        if f.altHintBg then f.altHintBg:SetShown(edit) end
        local keyHint = rawget(f, "keyHint")
        if type(keyHint) == "table" then
            local text = ns.GetFieldKeyHint()
            if f._lastKeyHint ~= text or f._lastKeyHintW ~= fw then
                f._lastKeyHint, f._lastKeyHintW = text, fw
                keyHint:SetText(text)
                fitFieldPill(keyHint, math.max(200, fw + 20), false)
            end
            anchorFieldHint(f, keyHint)
            keyHint:SetShown(not edit)
            f.keyHintBg:SetShown(not edit)
        end
    end
    if not edit then
        if f.moving then
            f:StopMovingOrSizing()
            saveFieldPos(f)
            f.moving = nil
        end
        f.resizing = nil
    end
    applyFieldBorders(f, spec, edit)
    ns.ApplyFieldMapAlpha()
    return edit
end

local fieldModWatcher = CreateFrame("Frame")
pcall(fieldModWatcher.RegisterEvent, fieldModWatcher, "MODIFIER_STATE_CHANGED")
pcall(fieldModWatcher.RegisterEvent, fieldModWatcher, "PLAYER_REGEN_DISABLED")
pcall(fieldModWatcher.RegisterEvent, fieldModWatcher, "PLAYER_REGEN_ENABLED")
fieldModWatcher:SetScript("OnEvent", function(_, event, key)
    if event == "MODIFIER_STATE_CHANGED" then
        if (key == "LALT" or key == "RALT") and field and field:IsShown() then
            syncFieldEditMode(field)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if field then ns.ApplyFieldMapAlpha(true) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if field then ns.ApplyFieldMapAlpha(false) end
    end
end)

local function createField()
    local f = CreateFrame("Frame", "BayzUI_DungeonGuideFieldMap", UIParent)
    field = f
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    if f.SetClampRectInsets then f:SetClampRectInsets(-12, 12, 22, -52) end
    local pos = ns.db and ns.db.frames and ns.db.frames.fieldMap
    if pos then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 65)
    end
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not isFieldEditActive() or self.resizing then return end
        self.moving = true
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self.moving = nil
        self:StopMovingOrSizing()
        saveFieldPos(self)
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and isFieldEditActive() then
            ns.db.fieldZoom = 1
            ns.RefreshFieldMap()
        end
    end)
    f:SetScript("OnMouseWheel", function(_, delta)
        if not isFieldEditActive() then return end
        if IsShiftKeyDown and IsShiftKeyDown() then
            local nextOp = (ns.db.fieldOpacity or 0.65) + delta * 0.05
            ns.db.fieldOpacity = ns.ClampFieldOpacity and ns.ClampFieldOpacity(nextOp) or math.max(0.2, math.min(1, nextOp))
        elseif IsControlKeyDown and IsControlKeyDown() then
            local nextSize = (ns.db.fieldSize or 240) + delta * 16
            ns.db.fieldSize = ns.ClampFieldSize and ns.ClampFieldSize(nextSize) or math.max(140, math.min(460, nextSize))
        else
            local cur = ns.db.fieldZoom or 1
            local nextZoom = delta > 0 and (cur * 1.18) or (cur / 1.18)
            if nextZoom < 1.06 then nextZoom = 1 end
            ns.db.fieldZoom = ns.ClampFieldZoom and ns.ClampFieldZoom(nextZoom) or math.max(1, math.min(4, nextZoom))
        end
        ns.RefreshFieldMap()
    end)

    local canvas = CreateFrame("Frame", nil, f)
    canvas:SetAllPoints(f)
    if canvas.SetClipsChildren then canvas:SetClipsChildren(true) end
    canvas:EnableMouse(false)
    f.canvas = canvas

    local bg = canvas:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints(canvas)
    bg:SetColorTexture(0.03, 0.05, 0.08, 0.34)
    f.bg = bg

    local tileLayer = CreateFrame("Frame", nil, canvas)
    tileLayer:SetAllPoints(canvas)
    tileLayer:EnableMouse(false)
    f.tileLayer = tileLayer

    local ink = CreateFrame("Frame", nil, canvas)
    ink:SetAllPoints(canvas)
    ink:SetFrameLevel(canvas:GetFrameLevel() + 2)
    ink:EnableMouse(false)
    f.ink = ink

    local hudLayer = CreateFrame("Frame", nil, f)
    hudLayer:SetAllPoints(f)
    hudLayer:SetFrameLevel(f:GetFrameLevel() + 6)
    hudLayer:EnableMouse(false)
    f.hudLayer = hudLayer

    local bTop = hudLayer:CreateTexture(nil, "OVERLAY")
    bTop:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); bTop:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    local bBot = hudLayer:CreateTexture(nil, "OVERLAY")
    bBot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); bBot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    local bLeft = hudLayer:CreateTexture(nil, "OVERLAY")
    bLeft:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); bLeft:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    local bRight = hudLayer:CreateTexture(nil, "OVERLAY")
    bRight:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); bRight:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    f.borders = { bTop, bBot, bLeft, bRight }

    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    grip:SetFrameLevel(hudLayer:GetFrameLevel() + 2)
    grip.bg = grip:CreateTexture(nil, "ARTWORK")
    grip.bg:SetAllPoints(grip)
    grip.bg:SetColorTexture(1.0, 0.82, 0.25, 0.35)
    grip.bar1 = grip:CreateTexture(nil, "OVERLAY")
    grip.bar1:SetSize(10, 2); grip.bar1:SetPoint("BOTTOMRIGHT", -2, 3)
    grip.bar1:SetColorTexture(1.0, 0.88, 0.45, 0.95)
    grip.bar2 = grip:CreateTexture(nil, "OVERLAY")
    grip.bar2:SetSize(2, 10); grip.bar2:SetPoint("BOTTOMRIGHT", -3, 2)
    grip.bar2:SetColorTexture(1.0, 0.88, 0.45, 0.95)
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or not isFieldEditActive() then return end
        local cx, cy = 0, 0
        if type(GetCursorPosition) == "function" then
            cx, cy = GetCursorPosition()
            cx, cy = cx or 0, cy or 0
        end
        local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
        if scale <= 0 then scale = 1 end
        f.resizing = { startX = cx / scale, startY = cy / scale, startSize = ns.db.fieldSize or 240 }
    end)
    grip:SetScript("OnMouseUp", function() f.resizing = nil end)
    grip:Hide()
    f.resizeGrip = grip

    f.tiles, f.routeLines, f.navLines = {}, {}, {}
    f.bossMarks, f.linkMarks, f.partyDots = {}, {}, {}
    f.labels = f.bossMarks
    f._staticSig = false
    f._lastW, f._lastH = 0, 0
    f._lastOpacity, f._lastStyleAlpha = false, false
    f._lastCaption, f._lastPillW = false, 0
    f._lastObjective, f._lastObjW = false, 0
    f.probe = tileLayer:CreateTexture(nil, "BACKGROUND")
    f.probe:Hide()

    f.captionBg = hudLayer:CreateTexture(nil, "BACKGROUND")
    f.captionBg:SetColorTexture(0.02, 0.04, 0.07, 0.72)
    f.caption = hudLayer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.caption:SetPoint("BOTTOM", f, "TOP", 0, 4)
    f.caption:SetJustifyH("CENTER")
    if f.caption.SetWordWrap then f.caption:SetWordWrap(false) end
    outlineFont(f.caption, 0)
    f.captionBg:SetPoint("TOPLEFT", f.caption, "TOPLEFT", -6, 2)
    f.captionBg:SetPoint("BOTTOMRIGHT", f.caption, "BOTTOMRIGHT", 6, -2)

    f.objectiveBg = hudLayer:CreateTexture(nil, "BACKGROUND")
    f.objectiveBg:SetColorTexture(0.02, 0.04, 0.07, 0.72)
    f.objective = hudLayer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.objective:SetPoint("TOP", f, "BOTTOM", 0, -4)
    f.objective:SetJustifyH("CENTER")
    if f.objective.SetWordWrap then f.objective:SetWordWrap(false) end
    outlineFont(f.objective, 0)
    f.objectiveBg:SetPoint("TOPLEFT", f.objective, "TOPLEFT", -6, 2)
    f.objectiveBg:SetPoint("BOTTOMRIGHT", f.objective, "BOTTOMRIGHT", 6, -2)

    f.altHintBg = hudLayer:CreateTexture(nil, "BACKGROUND")
    f.altHintBg:SetColorTexture(0.14, 0.10, 0.02, 0.86)
    f.altHint = hudLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.altHint:SetPoint("TOP", f.objective, "BOTTOM", 0, -4)
    f.altHint:SetJustifyH("CENTER")
    if f.altHint.SetWordWrap then f.altHint:SetWordWrap(true) end
    f.altHint:SetTextColor(1.0, 0.88, 0.45)
    outlineFont(f.altHint, -1)
    f.altHintBg:SetPoint("TOPLEFT", f.altHint, "TOPLEFT", -5, 2)
    f.altHintBg:SetPoint("BOTTOMRIGHT", f.altHint, "BOTTOMRIGHT", 5, -2)
    f.altHint:Hide()
    f.altHintBg:Hide()

    f.keyHintBg = hudLayer:CreateTexture(nil, "BACKGROUND")
    f.keyHintBg:SetColorTexture(0.02, 0.04, 0.07, 0.72)
    f.keyHint = hudLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.keyHint:SetPoint("TOP", f, "BOTTOM", 0, -4)
    f.keyHint:SetJustifyH("CENTER")
    if f.keyHint.SetWordWrap then f.keyHint:SetWordWrap(false) end
    f.keyHint:SetTextColor(0.78, 0.84, 0.90)
    outlineFont(f.keyHint, -1)
    f.keyHintBg:SetPoint("TOPLEFT", f.keyHint, "TOPLEFT", -5, 2)
    f.keyHintBg:SetPoint("BOTTOMRIGHT", f.keyHint, "BOTTOMRIGHT", 5, -2)
    f.keyHint:Hide()
    f.keyHintBg:Hide()

    f.zoomBadgeBg = hudLayer:CreateTexture(nil, "BACKGROUND")
    f.zoomBadgeBg:SetColorTexture(0.02, 0.04, 0.07, 0.78)
    f.zoomBadge = hudLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.zoomBadge:SetPoint("TOPRIGHT", f, "TOPRIGHT", -5, -4)
    f.zoomBadge:SetTextColor(0.55, 0.94, 0.98)
    outlineFont(f.zoomBadge, -1)
    f.zoomBadgeBg:SetPoint("TOPLEFT", f.zoomBadge, "TOPLEFT", -4, 2)
    f.zoomBadgeBg:SetPoint("BOTTOMRIGHT", f.zoomBadge, "BOTTOMRIGHT", 4, -2)
    f.zoomBadge:Hide()
    f.zoomBadgeBg:Hide()

    local styleBtn = CreateFrame("Button", nil, hudLayer)
    styleBtn:SetSize(20, 16)
    styleBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3)
    styleBtn:SetFrameLevel(hudLayer:GetFrameLevel() + 2)
    styleBtn.rim = styleBtn:CreateTexture(nil, "BACKGROUND")
    styleBtn.rim:SetAllPoints(styleBtn)
    styleBtn.rim:SetColorTexture(1.0, 0.82, 0.25, 0.88)
    styleBtn.bg = styleBtn:CreateTexture(nil, "BORDER")
    styleBtn.bg:SetPoint("TOPLEFT", 1, -1)
    styleBtn.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    styleBtn.bg:SetColorTexture(0.08, 0.12, 0.17, 0.92)
    styleBtn.label = styleBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    styleBtn.label:SetPoint("CENTER", 0, 0)
    styleBtn.label:SetText("S")
    styleBtn.label:SetTextColor(1.0, 0.92, 0.62)
    outlineFont(styleBtn.label, -1)
    styleBtn:SetScript("OnClick", function()
        if not ns.db then return end
        local cur = ns.NormalizeFieldStyle and ns.NormalizeFieldStyle(ns.db.fieldStyle) or (ns.db.fieldStyle or "default")
        local nextIdx = 1
        for i, k in ipairs(FIELD_STYLE_ORDER) do
            if k == cur then nextIdx = (i % #FIELD_STYLE_ORDER) + 1; break end
        end
        ns.db.fieldStyle = FIELD_STYLE_ORDER[nextIdx]
        if ns.RefreshFieldMap then ns.RefreshFieldMap() end
    end)
    styleBtn:SetScript("OnEnter", function(self)
        if self.bg then self.bg:SetColorTexture(0.16, 0.24, 0.32, 0.96) end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(locText("FIELD_STYLE_CYCLE_TIP", "Cycle overlay style"), 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    styleBtn:SetScript("OnLeave", function(self)
        if self.bg then self.bg:SetColorTexture(0.08, 0.12, 0.17, 0.92) end
        if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    styleBtn:EnableMouse(false)
    styleBtn:Hide()
    f.styleBtn = styleBtn

    local closeBtn = CreateFrame("Button", nil, hudLayer)
    closeBtn:SetSize(18, 16)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
    closeBtn:SetFrameLevel(hudLayer:GetFrameLevel() + 2)
    closeBtn.rim = closeBtn:CreateTexture(nil, "BACKGROUND")
    closeBtn.rim:SetAllPoints(closeBtn)
    closeBtn.rim:SetColorTexture(0.878, 0.388, 0.361, 0.95)
    closeBtn.bg = closeBtn:CreateTexture(nil, "BORDER")
    closeBtn.bg:SetPoint("TOPLEFT", 1, -1)
    closeBtn.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    closeBtn.bg:SetColorTexture(0.227, 0.110, 0.118, 0.94)
    closeBtn.label = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    closeBtn.label:SetPoint("CENTER", 0, 0)
    closeBtn.label:SetText("X")
    closeBtn.label:SetTextColor(1.0, 0.96, 0.95)
    outlineFont(closeBtn.label, -1)
    closeBtn:SetScript("OnClick", function()
        if ns.fieldMapEdit and not (ns.db and ns.db.fieldMap) then
            ns.fieldMapEdit = nil
            if ns.RefreshFieldMap then ns.RefreshFieldMap() end
        else
            ns.fieldMapEdit = nil
            if ns.ToggleFieldMap then ns.ToggleFieldMap() else f:Hide() end
        end
    end)
    closeBtn:SetScript("OnEnter", function(self)
        if self.bg then self.bg:SetColorTexture(0.36, 0.14, 0.15, 0.98) end
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(locText("FIELD_CLOSE_TIP", "Hide overlay map"), 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    closeBtn:SetScript("OnLeave", function(self)
        if self.bg then self.bg:SetColorTexture(0.227, 0.110, 0.118, 0.94) end
        if GameTooltip_Hide then GameTooltip_Hide() elseif GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    closeBtn:EnableMouse(false)
    closeBtn:Hide()
    f.closeBtn = closeBtn

    local ent = CreateFrame("Frame", nil, ink)
    ent:SetSize(14, 14)
    ent:SetFrameLevel(ink:GetFrameLevel() + 3)
    ent:EnableMouse(false)
    ent.bg = makeCircle(ent, "BORDER", 13)
    ent.bg:SetVertexColor(0.06, 0.36, 0.22, 0.92)
    ent.ring = makeCircle(ent, "ARTWORK", 9)
    ent.ring:SetVertexColor(0.45, 0.95, 0.65, 1.0)
    ent.label = ent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ent.label:SetPoint("TOP", ent, "BOTTOM", 0, -1)
    ent.label:SetTextColor(0.52, 0.94, 0.68)
    outlineFont(ent.label, -1)
    ent:Hide()
    f.entranceMark = ent
    f.entrance = ent.label

    local goal = CreateFrame("Frame", nil, ink)
    goal:SetSize(16, 16)
    goal:SetFrameLevel(ink:GetFrameLevel() + 4)
    goal:EnableMouse(false)
    goal.bg = makeCircle(goal, "BORDER", 14)
    goal.bg:SetVertexColor(0.32, 0.22, 0.02, 0.90)
    goal.label = goal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    goal.label:SetPoint("CENTER", 0, 0)
    goal.label:SetTextColor(1.0, 0.85, 0.30)
    outlineFont(goal.label, 0)
    goal:Hide()
    f.goalMark = goal
    f.goal = goal.label

    local ring = CreateFrame("Frame", nil, ink)
    ring:SetSize(24, 24)
    ring:SetFrameLevel(ink:GetFrameLevel() + 5)
    ring:EnableMouse(false)
    ring.outer = makeCircle(ring, "BACKGROUND", 24, 1)
    ring.inner = makeCircle(ring, "BACKGROUND", 20, 2)
    ring:Hide()
    f.playerRing = ring

    local arrow = CreateFrame("Frame", nil, ink)
    arrow:SetSize(18, 18)
    arrow:SetFrameLevel(ink:GetFrameLevel() + 6)
    arrow:EnableMouse(false)
    arrow.back = makeCircle(arrow, "BORDER", 15, 1)
    arrow.back:SetVertexColor(0.02, 0.08, 0.12, 0.82)
    arrow.tex = arrow:CreateTexture(nil, "OVERLAY", nil, 3)
    arrow.tex:SetTexture(FIELD_ARROW_TEX)
    arrow.tex:SetSize(16, 16)
    arrow.tex:SetPoint("CENTER")
    arrow:Hide()
    f.playerArrow = arrow

    f.tickWait = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        if self.resizing and type(GetCursorPosition) == "function" then
            if not isFieldEditActive() then
                self.resizing = nil
            else
                local cx, cy = GetCursorPosition()
                cx, cy = cx or 0, cy or 0
                local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
                if scale <= 0 then scale = 1 end
                local dx = (cx / scale) - self.resizing.startX
                local dy = self.resizing.startY - (cy / scale)
                local delta = math.abs(dx) >= math.abs(dy) and dx or dy
                local nextSize = ns.ClampFieldSize and ns.ClampFieldSize(self.resizing.startSize + delta)
                    or math.max(140, math.min(460, math.floor(self.resizing.startSize + delta + 0.5)))
                if nextSize ~= ns.db.fieldSize then
                    ns.db.fieldSize = nextSize
                    ns.RefreshFieldMap()
                end
            end
        end
        self.tickWait = (self.tickWait or 0) - (elapsed or 0)
        if self.tickWait > 0 then return end
        self.tickWait = 0.04
        local wantEdit = isFieldEditActive()
        if wantEdit ~= self.editActive then
            syncFieldEditMode(self)
        end
        local wantCombat = isFieldCombatNow()
        if wantCombat ~= self._lastInCombat then
            ns.ApplyFieldMapAlpha(wantCombat)
        end
        local d = ns.state and ns.state.current
        if not (d and ns.db and ns.db.fieldMap) then return end
        local loc = ns.PlayerLocation
        if loc and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false then
            if loc.Step then loc.Step() end
            local est = loc.GetEstimate and loc.GetEstimate(d)
            if est and est.active then
                local lu, lv = est.u or 0, est.v or 0
                local du, dv = est.dirU or 0, est.dirV or -1
                local moved = (self._lastRoom ~= est.room) or (self._lastPage ~= est.page) or (self._lastLeg ~= est.leg)
                    or (not self._lastU)
                    or ((lu - self._lastU) ^ 2 + (lv - self._lastV) ^ 2) >= 0.64
                    or ((du - (self._lastDU or 0)) ^ 2 + (dv - (self._lastDV or -1)) ^ 2) >= 0.0016
                if moved or self._camSettling then
                    self._lastRoom = est.room
                    self._lastPage, self._lastLeg = est.page, est.leg
                    self._lastU, self._lastV = lu, lv
                    self._lastDU, self._lastDV = du, dv
                    ns.RefreshFieldMap(true)
                end
            elseif self._lastU ~= nil then
                self._lastPage, self._lastLeg, self._lastU, self._lastV = nil, nil, nil, nil
                self._camSettling = false
                ns.RefreshFieldMap(true)
            end
        end
    end)
    f:SetScript("OnShow", function()
        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
    end)
    f:SetScript("OnHide", function(self)
        local target = self or f
        target.moving = nil
        target.resizing = nil
        if target.StopMovingOrSizing then target:StopMovingOrSizing() end
        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
    end)
    ns.FieldMapFrame = f
    return f
end

local function onFieldMapXY(x, y, view)
    return x and y and x >= view[1] and x <= view[1] + view[3]
        and y >= view[2] and y <= view[2] + view[4]
end

local function onFieldMap(pos, view)
    return pos and onFieldMapXY(pos[1], pos[2], view)
end

local function clipFieldSegment(ax, ay, bx, by, view)
    local xMin, yMin = view[1], view[2]
    local xMax, yMax = xMin + view[3], yMin + view[4]
    local dx, dy = bx - ax, by - ay
    local t0, t1 = 0, 1
    local function clip(p, q)
        if p == 0 then return q >= 0 end
        local r = q / p
        if p < 0 then
            if r > t1 then return false end
            if r > t0 then t0 = r end
        else
            if r < t0 then return false end
            if r < t1 then t1 = r end
        end
        return true
    end
    if not (clip(-dx, ax - xMin) and clip(dx, xMax - ax) and clip(-dy, ay - yMin) and clip(dy, yMax - ay)) then
        return nil
    end
    return ax + dx * t0, ay + dy * t0, ax + dx * t1, ay + dy * t1
end

local function acquireFieldLine(pool, parent, idx, layer, sub)
    local line = pool[idx]
    if not line then
        if not parent.CreateLine then return nil end
        line = parent:CreateLine(nil, layer, nil, sub)
        pool[idx] = line
    end
    if line.SetDrawLayer then line:SetDrawLayer(layer, sub or 0) end
    return line
end

local function resolveFieldBossTier(d, index, step)
    if W and W.resolveStepTier then
        return W.resolveStepTier(d, index)
    end
    local displayID = tonumber(step and step.model)
    if (not displayID or displayID <= 0) and step and type(step.models) == "table" and step.models[1] then
        local m1 = step.models[1]
        displayID = tonumber(type(m1) == "table" and m1.id or m1)
    end
    if displayID and displayID <= 0 then displayID = nil end
    if step and step.optional then
        return "optional", displayID, FIELD_RING_OPTIONAL
    end
    return "boss", displayID, FIELD_RING_BOSS
end

local function acquireBossMark(f, idx)
    local pin = f.bossMarks[idx]
    if pin then return pin end
    local mTex = (W and W.MEDALLION_TEX) or FIELD_MEDALLION_TEX
    pin = CreateFrame("Frame", nil, f.ink)
    pin:SetSize(16, 16)
    pin:SetFrameLevel(f.ink:GetFrameLevel() + 4)
    pin:EnableMouse(false)
    pin.halo = makeCircle(pin, "BACKGROUND", 20, 1)
    pin.halo:Hide()
    pin.rim = makeCircle(pin, "BORDER", 16, 1)
    pin.bg = makeCircle(pin, "BORDER", 13, 2)
    pin.medallionBg = pin:CreateTexture(nil, "BORDER", nil, 1)
    pin.medallionBg:SetPoint("CENTER")
    pin.medallionBg:SetTexture(mTex.bg)
    pin.medallionBg:Hide()
    pin.skull = pin:CreateTexture(nil, "ARTWORK", nil, 1)
    pin.skull:SetSize(12, 12)
    pin.skull:SetPoint("CENTER")
    pin.hasAtlas = W and W.setMarkAtlas and W.setMarkAtlas(pin.skull, "skull-gold") or false
    if not pin.hasAtlas then pin.skull:Hide() end
    pin.portrait = pin:CreateTexture(nil, "ARTWORK", nil, 2)
    pin.portrait:SetSize(13, 13)
    pin.portrait:SetPoint("CENTER")
    if pin.CreateMaskTexture then
        local mask = pin:CreateMaskTexture()
        if mask then
            if mask.SetTexture then
                mask:SetTexture(FIELD_PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            end
            if mask.SetAllPoints then mask:SetAllPoints(pin.portrait) end
            if pin.portrait.AddMaskTexture then pin.portrait:AddMaskTexture(mask) end
            pin.portraitMask = mask
        end
    end
    pin.portrait:Hide()
    pin.medallionFrame = pin:CreateTexture(nil, "OVERLAY", nil, 1)
    pin.medallionFrame:SetPoint("CENTER")
    pin.medallionFrame:Hide()
    pin.numBg = pin:CreateTexture(nil, "OVERLAY", nil, 4)
    pin.numBg:SetTexture(mTex.numBg)
    pin.numBg:SetSize(12, 12)
    pin.numBg:SetPoint("CENTER", pin, "BOTTOMRIGHT", -1, 1)
    pin.numBg:Hide()
    pin.checkBg = makeCircle(pin, "OVERLAY", 13, 4)
    pin.checkBg:ClearAllPoints()
    pin.checkBg:SetPoint("CENTER", pin, "BOTTOMRIGHT", -1, 1)
    pin.checkBg:SetVertexColor(0.05, 0.14, 0.08, 0.94)
    pin.checkBg:Hide()
    pin.check = pin:CreateTexture(nil, "OVERLAY", nil, 5)
    pin.check:SetTexture(FIELD_CHECK_TEX)
    pin.check:SetSize(11, 11)
    pin.check:SetPoint("CENTER", pin.checkBg, "CENTER", 0, 0)
    pin.check:Hide()
    pin.doneX = pin:CreateTexture(nil, "OVERLAY", nil, 3)
    pin.doneX:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    pin.doneX:SetSize(12, 12)
    pin.doneX:SetPoint("CENTER", 0, 0)
    pin.doneX:SetVertexColor(1.0, 0.25, 0.22, 0.94)
    pin.doneX:Hide()
    pin.num = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if pin.num.SetDrawLayer then pin.num:SetDrawLayer("OVERLAY", 5) end
    if pin.hasAtlas then
        pin.num:SetPoint("CENTER", pin.numBg, "CENTER", 0, 0)
        pin._numCorner = true
    else
        pin.num:SetPoint("CENTER", 0, 0)
        pin._numCorner = false
    end
    outlineFont(pin.num, -1)
    pin:Hide()
    f.bossMarks[idx] = pin
    return pin
end

local function applyFieldBossMedallion(pin, d, i, step, tier, displayID, baseSize, done, isTarget, pinScale)
    local highlight = isTarget and not done
    if W and W.applyPortraitToMarker then
        local ok, applied, actualSize = pcall(W.applyPortraitToMarker, pin, d, i, step, baseSize, done, highlight, 17 * pinScale)
        if ok and applied then
            return true, tonumber(actualSize) or baseSize
        end
    end
    pin._isPortrait = false
    if pin.medallionBg then pin.medallionBg:Hide() end
    if pin.portrait then pin.portrait:Hide() end
    if pin.medallionFrame then pin.medallionFrame:Hide() end
    return false, baseSize
end

local function acquireLinkMark(f, idx)
    local mark = f.linkMarks[idx]
    if mark then return mark end
    mark = CreateFrame("Frame", nil, f.ink)
    mark:SetSize(14, 14)
    mark:SetFrameLevel(f.ink:GetFrameLevel() + 3)
    mark:EnableMouse(false)
    mark.bg = makeCircle(mark, "BORDER", 14, 1)
    mark.bg:SetVertexColor(0.02, 0.12, 0.22, 0.88)
    mark.icon = mark:CreateTexture(nil, "ARTWORK", nil, 1)
    mark.icon:SetSize(11, 11)
    mark.icon:SetPoint("CENTER")
    local ok = false
    if W and W.setMarkAtlas then
        for _, name in ipairs(FIELD_LINK_ATLAS) do
            if W.setMarkAtlas(mark.icon, name) then ok = true; break end
        end
    end
    mark.hasDoor = ok
    if not ok then mark.icon:Hide() end
    mark.glyph = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mark.glyph:SetPoint("CENTER", 0, 0)
    mark.glyph:SetTextColor(0.42, 0.88, 1.0)
    outlineFont(mark.glyph, -1)
    mark.label = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mark.label:SetPoint("TOP", mark, "BOTTOM", 0, -1)
    mark.label:SetTextColor(0.55, 0.90, 1.0)
    outlineFont(mark.label, -2)
    mark:Hide()
    f.linkMarks[idx] = mark
    return mark
end

local function acquirePartyDot(f, idx)
    local dot = f.partyDots[idx]
    if dot then return dot end
    dot = CreateFrame("Frame", nil, f.ink)
    dot:SetSize(12, 12)
    dot:SetFrameLevel(f.ink:GetFrameLevel() + 5)
    dot:EnableMouse(false)
    dot.combatRing = makeCircle(dot, "BACKGROUND", 15, 1)
    dot.combatRing:SetVertexColor(1.0, 0.28, 0.16, 0.85)
    dot.combatRing:Hide()
    dot.rim = makeCircle(dot, "BORDER", 10, 1)
    dot.rim:SetVertexColor(0, 0, 0, 0.88)
    dot.core = makeCircle(dot, "OVERLAY", 7, 2)
    dot.core:SetVertexColor(0.45, 0.85, 1.0, 1.0)
    dot.arrow = dot:CreateTexture(nil, "OVERLAY", nil, 3)
    dot.arrow:SetTexture(FIELD_ARROW_TEX)
    dot.arrow:SetSize(11, 11)
    dot.arrow:SetPoint("CENTER")
    dot.arrow:Hide()
    dot:Hide()
    f.partyDots[idx] = dot
    return dot
end

local function computeFieldView(baseView, zoom, centerPos, out)
    out = out or fieldViewScratch
    if not zoom or zoom <= 1.01 then
        out[1], out[2], out[3], out[4] = baseView[1], baseView[2], baseView[3], baseView[4]
        return out
    end
    local vx, vy, vw, vh = baseView[1], baseView[2], baseView[3], baseView[4]
    local zw, zh = vw / zoom, vh / zoom
    local cx = (centerPos and centerPos[1]) or (vx + vw * 0.5)
    local cy = (centerPos and centerPos[2]) or (vy + vh * 0.5)
    out[1] = math.max(vx, math.min(vx + vw - zw, cx - zw * 0.5))
    out[2] = math.max(vy, math.min(vy + vh - zh, cy - zh * 0.5))
    out[3], out[4] = zw, zh
    return out
end

local function putFieldRoute(f, v, scale, rn, ax, ay, bx, by, width, col, alpha, sub)
    local cx0, cy0, cx1, cy1 = clipFieldSegment(ax, ay, bx, by, v)
    if not cx0 then return rn end
    rn = rn + 1
    local ln = acquireFieldLine(f.routeLines, f.ink, rn, "BACKGROUND", sub)
    if not ln then return rn end
    ln:SetThickness(width)
    ln:SetColorTexture(col[1], col[2], col[3], alpha)
    ln:SetStartPoint("TOPLEFT", f.canvas, (cx0 - v[1]) * scale, -(cy0 - v[2]) * scale)
    ln:SetEndPoint("TOPLEFT", f.canvas, (cx1 - v[1]) * scale, -(cy1 - v[2]) * scale)
    ln:Show()
    return rn
end

local function putFieldDashedRoute(f, v, scale, rn, ax, ay, bx, by, width, col, alpha, sub)
    local cx0, cy0, cx1, cy1 = clipFieldSegment(ax, ay, bx, by, v)
    if not cx0 then return rn end
    local x0, y0 = (cx0 - v[1]) * scale, -(cy0 - v[2]) * scale
    local x1, y1 = (cx1 - v[1]) * scale, -(cy1 - v[2]) * scale
    local dx, dy = x1 - x0, y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then return rn end
    local ux, uy = dx / len, dy / len
    local t = 0
    while t < len do
        local tEnd = math.min(len, t + 6)
        rn = rn + 1
        local ln = acquireFieldLine(f.routeLines, f.ink, rn, "BACKGROUND", sub)
        if ln then
            ln:SetThickness(width)
            ln:SetColorTexture(col[1], col[2], col[3], alpha)
            ln:SetStartPoint("TOPLEFT", f.canvas, x0 + ux * t, y0 + uy * t)
            ln:SetEndPoint("TOPLEFT", f.canvas, x0 + ux * tEnd, y0 + uy * tEnd)
            ln:Show()
        end
        t = t + 11
    end
    return rn
end

local function putFieldNav(f, nn, x0, y0, x1, y1, width, col, alpha, sub)
    nn = nn + 1
    local ln = acquireFieldLine(f.navLines, f.ink, nn, "ARTWORK", sub)
    if not ln then return nn end
    ln:SetThickness(width)
    ln:SetColorTexture(col[1], col[2], col[3], alpha)
    ln:SetStartPoint("TOPLEFT", f.canvas, x0, y0)
    ln:SetEndPoint("TOPLEFT", f.canvas, x1, y1)
    ln:Show()
    return nn
end

local function viewMatches(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    return math.abs(a[1] - b[1]) < 0.25 and math.abs(a[2] - b[2]) < 0.25
        and math.abs(a[3] - b[3]) < 0.25 and math.abs(a[4] - b[4]) < 0.25
end

local function applyTileStyle(tiles, spec)
    local tint = spec.tileTint
    for i = 1, #tiles do
        local tex = tiles[i]
        if tex and tex:IsShown() then
            if tex.SetDesaturated then pcall(tex.SetDesaturated, tex, spec.tileDesat == true) end
            if tex.SetVertexColor then tex:SetVertexColor(tint[1], tint[2], tint[3], 1) end
        end
    end
end

function ns.GetFieldMapFrame()
    return field
end

function ns.ResetFieldMapPosition()
    if ns.db and ns.db.frames then ns.db.frames.fieldMap = nil end
    if ns.db then ns.db.fieldZoom = 1 end
    if field then
        field:ClearAllPoints()
        field:SetPoint("RIGHT", UIParent, "RIGHT", -40, 65)
        field.page, field.view = nil, nil
        field._staticSig = false
        field._sigValid = false
        field._lastObjValid = false
        field._lastNavValid, field._lastNavPath, field._lastNavTickAt = false, false, false
        field._camU, field._camV, field._camKey, field._camPage, field._camAt, field._camSettling = nil, nil, nil, nil, nil, nil
    end
    if ns.db and ns.db.firstLayout then
        ns.FirstLayout(ns.db, "fieldMap")
        ns.PlaceFirst(field, "fieldMap")
    end
end

function ns.RefreshFieldMap(fromTick)
    local d = ns.state.current
    local preview = false
    if not d and ns.fieldMapEdit == true then
        d = ns.state.viewed or (ns.SuggestDungeon and ns.SuggestDungeon()) or (ns.Dungeons and ns.Dungeons[1])
        preview = d ~= nil
    end
    if not (ns.db and (ns.db.fieldMap or preview)) or not d or not d.bliz then
        if field then
            field._staticSig = false
            field._sigValid = false
            field._lastNavValid, field._lastNavPath, field._lastNavTickAt = false, false, false
            field:Hide()
        end
        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
        return
    end
    local geo = W.resolveDungeonFloorGeometry(d)
    local loc = ns.PlayerLocation
    local locOn = ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false
    local est = (not preview and locOn and loc and loc.GetEstimate) and loc.GetEstimate(d) or nil
    if est and not est.active then est = nil end

    local here = W.confirmedFloor(d)
    local estPage = (est and est.page) and W.resolvePageByKey(geo, est.page) or nil
    local page = here
        or ((ns.db.autoFloor or not geo.all) and estPage)
        or (geo.all and W.resolvePageByKey(geo, geo.all.key))
        or estPage
        or (geo.pages and geo.pages[1])
    if not page or not (page.grid or page.img or page.tiles) then
        if field then
            field._staticSig = false
            field._sigValid = false
            field._lastNavValid, field._lastNavPath, field._lastNavTickAt = false, false, false
            field:Hide()
        end
        return
    end

    local f = field or createField()
    local now = (type(GetTime) == "function" and GetTime()) or 0
    local styleKey, spec = fieldStyleSpec()
    local size = ns.ClampFieldSize and ns.ClampFieldSize(ns.db.fieldSize) or (ns.db.fieldSize or 240)
    local opacity = ns.ClampFieldOpacity and ns.ClampFieldOpacity(ns.db.fieldOpacity) or (ns.db.fieldOpacity or 0.65)
    local zoom = ns.ClampFieldZoom and ns.ClampFieldZoom(ns.db.fieldZoom) or (ns.db.fieldZoom or 1)

    local nextIndex = ns.ResolveNextIncompleteStep and ns.ResolveNextIncompleteStep(d)
    local targetIdx = (ns.state.viewed == d and ns.state.selected) or nextIndex
    local targetStep = targetIdx and d.steps[targetIdx] or nil
    local routeMode = ns.GetRouteMode and ns.GetRouteMode() or (ns.db.showPath == false and "off" or "all")

    local doneLo, doneHi, doneBit = 0, 0, 1
    local steps = d.steps
    if steps then
        for i = 1, #steps do
            if ns.IsRouteStepCompleted(d, i) then
                if i <= 30 then
                    doneLo = doneLo + doneBit
                else
                    doneHi = doneHi + i * 131 + 7
                end
            end
            if i <= 30 then doneBit = doneBit * 2 end
        end
    end

    local navPath = nil
    if not preview and not page.flow and locOn and routeMode ~= "off" and loc and loc.GetNavPath then
        local estPageKey = (est and est.page) or false
        local estU = est and (est.u or 0) or false
        local estV = est and (est.v or 0) or false
        local canReuseNav = false
        if fromTick == true and rawget(f, "_lastNavValid") == true
            and f._lastNavKey == (d.key or false)
            and f._lastNavTarget == (targetIdx or 0)
            and f._lastNavPage == estPageKey
            and f._lastNavRouteMode == (routeMode or false)
            and f._lastNavDoneLo == doneLo
            and f._lastNavDoneHi == doneHi then
            local lastAt = f._lastNavTickAt
            if type(lastAt) == "number" and now >= lastAt and (now - lastAt) < 0.25 then
                if estU == false then
                    canReuseNav = (f._lastNavU == false)
                elseif type(f._lastNavU) == "number" and type(f._lastNavV) == "number" then
                    local ndu, ndv = estU - f._lastNavU, estV - f._lastNavV
                    canReuseNav = (ndu * ndu + ndv * ndv) < 16
                end
            end
        end
        if canReuseNav then
            local cached = f._lastNavPath
            navPath = (cached ~= false) and cached or nil
        else
            navPath = loc.GetNavPath(d, targetIdx)
            f._lastNavPath = navPath or false
            f._lastNavTickAt = now
            f._lastNavKey = d.key or false
            f._lastNavTarget = targetIdx or 0
            f._lastNavPage = estPageKey
            f._lastNavRouteMode = routeMode or false
            f._lastNavU = estU
            f._lastNavV = estV
            f._lastNavDoneLo = doneLo
            f._lastNavDoneHi = doneHi
            f._lastNavValid = true
        end
    else
        f._lastNavValid = false
        f._lastNavPath = false
        f._lastNavTickAt = false
    end

    local baseView = W.viewOf(page)
    local centerPos
    local playerU, playerV, playerDirU, playerDirV
    if est and loc and loc.ProjectToPage then
        local useLiveDir = (est.source == "gps3d" or est.liveFacing == true)
        local useDirU = (useLiveDir and est.dirU) or (navPath and navPath.dirU) or est.dirU
        local useDirV = (useLiveDir and est.dirV) or (navPath and navPath.dirV) or est.dirV
        playerU, playerV, playerDirU, playerDirV = loc.ProjectToPage(d, page.key, est.page, est.u, est.v, useDirU, useDirV)
        if playerU and playerV and onFieldMapXY(playerU, playerV, baseView) then
            fieldCenterScratch[1], fieldCenterScratch[2] = playerU, playerV
            centerPos = fieldCenterScratch
        end
    end
    f._camSettling = false
    if zoom > 1.01 and playerU and playerV and onFieldMapXY(playerU, playerV, baseView) then
        local zoomScale = size / math.max(baseView[3] / zoom, baseView[4] / zoom)
        local camKey, camPage = d.key, page.key
        local camU, camV = rawget(f, "_camU"), rawget(f, "_camV")
        local snap = (type(camU) ~= "number" or type(camV) ~= "number" or rawget(f, "_camKey") ~= camKey or rawget(f, "_camPage") ~= camPage)
        if not snap then
            local rdx, rdy = playerU - camU, playerV - camV
            if rdx * rdx + rdy * rdy > 8100 then
                snap = true
            end
        end
        if snap then
            f._camU, f._camV = playerU, playerV
            f._camKey, f._camPage = camKey, camPage
            f._camAt = now
        else
            local dx, dy = playerU - camU, playerV - camV
            local errPx = math.sqrt(dx * dx + dy * dy) * zoomScale
            if errPx > 8 then
                local alpha = 0.22
                local camAt = rawget(f, "_camAt")
                if now > 0 and type(camAt) == "number" and now > camAt then
                    local dt = math.min(0.25, now - camAt)
                    alpha = math.max(0.15, math.min(0.45, 1 - math.exp(-dt * 8.0)))
                end
                camU = camU + dx * alpha
                camV = camV + dy * alpha
                f._camU, f._camV = camU, camV
                local rdx, rdy = playerU - camU, playerV - camV
                local remPx = math.sqrt(rdx * rdx + rdy * rdy) * zoomScale
                if remPx > 8 then
                    f._camSettling = true
                end
            end
            f._camAt = now
        end
        fieldCenterScratch[1], fieldCenterScratch[2] = f._camU, f._camV
        centerPos = fieldCenterScratch
    elseif zoom <= 1.01 then
        f._camU, f._camV, f._camKey, f._camPage, f._camAt = nil, nil, nil, nil, nil
    end
    if not centerPos and targetIdx then
        local tKey, tPos = W.stepOn(d, targetIdx, page.key)
        if tKey == page.key and onFieldMap(tPos, baseView) then centerPos = tPos end
    end
    local entrance = geo.start and W.entranceOn(geo, page.key)
    if not centerPos and onFieldMap(entrance, baseView) then centerPos = entrance end

    local v = computeFieldView(baseView, zoom, centerPos, fieldViewScratch)
    local scale = size / math.max(v[3], v[4])
    local frameW, frameH = v[3] * scale, v[4] * scale
    if rawget(f, "_lastW") ~= frameW or rawget(f, "_lastH") ~= frameH then
        f:SetSize(frameW, frameH)
        f._lastW, f._lastH = frameW, frameH
    end
    if not fromTick or rawget(f, "_lastOpacity") ~= opacity or rawget(f, "_lastStyleAlpha") ~= styleKey then
        f._lastOpacity, f._lastStyleAlpha = opacity, styleKey
        ns.ApplyFieldMapAlpha()
    end

    local hidden = ns.db.hiddenMarks
    local hideLink = (hidden and hidden.link) and true or false
    local sigKey = d.key or false
    local sigPage = page.key or false
    local sigHere = (here and here.key) or false
    local sigStyle = styleKey or false
    local sigV1 = math.floor(v[1] * 4 + 0.5)
    local sigV2 = math.floor(v[2] * 4 + 0.5)
    local sigV3 = math.floor(v[3] * 4 + 0.5)
    local sigV4 = math.floor(v[4] * 4 + 0.5)
    local sigRouteMode = routeMode or false
    local sigTarget = targetIdx or 0
    local sigNext = nextIndex or 0
    local sigNavN, sigNavYd, sigNavP1U, sigNavP1V, sigNavPnU, sigNavPnV = 0, 0, 0, 0, 0, 0
    if navPath and navPath.n and navPath.n >= 2 then
        local pts = navPath.pts
        local p1, pn = pts and pts[1], pts and pts[navPath.n]
        sigNavN = navPath.n
        sigNavYd = math.floor((navPath.totalYd or 0) + 0.5)
        sigNavP1U = p1 and math.floor((p1.u or 0) + 0.5) or 0
        sigNavP1V = p1 and math.floor((p1.v or 0) + 0.5) or 0
        sigNavPnU = pn and math.floor((pn.u or 0) + 0.5) or 0
        sigNavPnV = pn and math.floor((pn.v or 0) + 0.5) or 0
    end
    local fastTick = (fromTick == true)
        and rawget(f, "_sigValid") == true
        and rawget(f, "_staticSig") == "1"
        and f:IsShown()
        and f._sigKey == sigKey
        and f._sigPage == sigPage
        and f._sigHere == sigHere
        and f._sigSize == size
        and f._sigStyle == sigStyle
        and f._sigV1 == sigV1 and f._sigV2 == sigV2 and f._sigV3 == sigV3 and f._sigV4 == sigV4
        and f._sigRouteMode == sigRouteMode
        and f._sigTarget == sigTarget
        and f._sigNext == sigNext
        and f._sigDoneLo == doneLo and f._sigDoneHi == doneHi
        and f._sigNavN == sigNavN and f._sigNavYd == sigNavYd
        and f._sigNavP1U == sigNavP1U and f._sigNavP1V == sigNavP1V
        and f._sigNavPnU == sigNavPnU and f._sigNavPnV == sigNavPnV
        and f._sigHideLink == hideLink
        and f._sigPreview == preview

    if not fastTick then
        if f.page ~= page or f.size ~= size or f.style ~= styleKey or not viewMatches(f.view, v) then
            local set = W.resolveTileSet(page, f.probe)
            if not set then
                f._staticSig = false
                f._sigValid = false
                f:Hide()
                return
            end
            W.drawTileLayer(page, set, v, scale, f.canvas, f.tileLayer, f.tiles)
            applyTileStyle(f.tiles, spec)
            f.page, f.size, f.style = page, size, styleKey
            local fv = rawget(f, "view")
            if type(fv) ~= "table" then
                fv = { 0, 0, 0, 0 }
                f.view = fv
            end
            fv[1], fv[2], fv[3], fv[4] = v[1], v[2], v[3], v[4]
        end

        -- 1. Route lines
        local rn = 0
        if routeMode ~= "off" and not (routeMode == "boss" and navPath) and not page.flow and W.pathLegs then
            local legs = W.pathLegs(d)
            if legs then
                local byId = d.stepIndexById
                if not byId then
                    byId = {}
                    for i, s in ipairs(d.steps) do byId[s.id] = i end
                    d.stepIndexById = byId
                end
                local currentTo, picked, also = W.pathCurrentTo(d, legs, nextIndex, byId)
                local hasNav = navPath and navPath.n and navPath.n >= 2
                for _, leg in ipairs(legs) do
                    local i = byId[leg.to]
                    local stepRef = i and d.steps[i]
                    local pts = leg.pts
                    if stepRef and leg.page == page.key and type(pts) == "table" and #pts >= 4 and ns.IsRouteStepVisibleOnFloor(stepRef) then
                        local done = ns.IsRouteStepCompleted(d, i)
                        local current = (not hasNav) and (leg.to == currentTo or (also ~= nil and also[leg.to] == true)) and (picked or not done)
                        if current then done = false end
                        local col = done and FIELD_PATH_DONE or W.pathColor(i)
                        local alpha = hasNav and (done and 0.22 or 0.45) or (done and 0.28 or (current and 0.96 or 0.62))
                        local width = current and (spec.routeWidth + 1.1) or spec.routeWidth
                        local outSet = leg._outSet
                        if outSet == nil then
                            if leg.out and #leg.out > 0 then
                                outSet = {}
                                for _, j in ipairs(leg.out) do outSet[j] = true end
                            else
                                outSet = false
                            end
                            leg._outSet = outSet
                        end
                        local ax, ay = pts[1], pts[2]
                        local last = #pts - 1
                        local dashed = false
                        for k = 3, last, 2 do
                            local bx, by = pts[k], pts[k + 1]
                            local segDx, segDy = bx - ax, by - ay
                            dashed = dashed or (outSet and outSet[(k - 1) / 2])
                            if k == last or math.sqrt(segDx * segDx + segDy * segDy) * scale >= 3 then
                                if dashed then
                                    rn = putFieldDashedRoute(f, v, scale, rn, ax, ay, bx, by, width, col, alpha, 2)
                                else
                                    if not done then
                                        rn = putFieldRoute(f, v, scale, rn, ax, ay, bx, by, width + spec.routeOutline, FIELD_ROUTE_OUTLINE, alpha * 0.65, 1)
                                    end
                                    rn = putFieldRoute(f, v, scale, rn, ax, ay, bx, by, width, col, alpha, 2)
                                end
                                ax, ay, dashed = bx, by, false
                            end
                        end
                    end
                end
            end
        end
        for i = rn + 1, #f.routeLines do f.routeLines[i]:Hide() end

        -- 2. Live Dijkstra GPS shortest path
        local nn = 0
        if navPath and navPath.n and navPath.n >= 2 and loc and loc.ProjectToPage then
            local navW = spec.navWidth or 2.6
            local pts = navPath.pts
            for k = 1, navPath.n - 1 do
                local a, b = pts[k], pts[k + 1]
                local au, av = loc.ProjectToPage(d, page.key, a.page, a.u, a.v, 1, 0)
                local bu, bv = loc.ProjectToPage(d, page.key, b.page, b.u, b.v, 1, 0)
                if au and av and bu and bv then
                    local cx0, cy0, cx1, cy1 = clipFieldSegment(au, av, bu, bv, v)
                    if cx0 then
                        local x0, y0 = (cx0 - v[1]) * scale, -(cy0 - v[2]) * scale
                        local x1, y1 = (cx1 - v[1]) * scale, -(cy1 - v[2]) * scale
                        local dx, dy = x1 - x0, y1 - y0
                        local len = math.sqrt(dx * dx + dy * dy)
                        if len >= 0.6 then
                            local ek = b.edgeKind or ((a.jump or b.jump) and 2 or (a.page ~= b.page and 3 or 0))
                            if ek ~= 0 or a.jump or b.jump or (a.page ~= b.page) then
                                local col = (ek == 1 and FIELD_NAV_DROP) or (ek == 2 and FIELD_NAV_PORTAL) or (ek == 3 and FIELD_NAV_FLOOR) or FIELD_NAV_BODY
                                local ux, uy = dx / len, dy / len
                                local t = 0
                                while t < len do
                                    local tEnd = math.min(len, t + 5)
                                    nn = putFieldNav(f, nn, x0 + ux * t, y0 + uy * t, x0 + ux * tEnd, y0 + uy * tEnd, navW + 0.3, col, 0.92, 2)
                                    t = t + 9
                                end
                            else
                                nn = putFieldNav(f, nn, x0, y0, x1, y1, navW + 2.4, FIELD_NAV_EDGE, 0.88, 1)
                                nn = putFieldNav(f, nn, x0, y0, x1, y1, navW, FIELD_NAV_BODY, 0.96, 2)
                                nn = putFieldNav(f, nn, x0, y0, x1, y1, math.max(1, navW * 0.42), FIELD_NAV_CORE, 0.92, 3)
                            end
                        end
                    end
                end
            end
        end
        for i = nn + 1, #f.navLines do f.navLines[i]:Hide() end

        -- 3. Entrance marker
        if onFieldMap(entrance, v) then
            f.entranceMark:ClearAllPoints()
            f.entranceMark:SetPoint("CENTER", f.canvas, "TOPLEFT", (entrance[1] - v[1]) * scale, -(entrance[2] - v[2]) * scale)
            f.entranceMark.label:SetText(L.LEG_ENTRANCE or "")
            f.entranceMark:Show()
        else
            f.entranceMark:Hide()
        end

        -- 4. Floor transition markers (links)
        local lk = 0
        local seenLinkLabel = {}
        if not hideLink and geo.links then
            for _, lnVal in ipairs(geo.links) do
                if lnVal.page == page.key and onFieldMap(lnVal.pos, v) then
                    lk = lk + 1
                    local mark = acquireLinkMark(f, lk)
                    local px, py = (lnVal.pos[1] - v[1]) * scale, -(lnVal.pos[2] - v[2]) * scale
                    mark:ClearAllPoints()
                    mark:SetPoint("CENTER", f.canvas, "TOPLEFT", px, py)
                    mark.glyph:SetText(mark.hasDoor and "" or "↗")
                    local dest = W.resolvePageByKey(geo, lnVal.toPage)
                    local destName = (dest and dest.name and ns.GetLocalizedText(dest.name)) or (lnVal.to and ns.GetLocalizedText(lnVal.to)) or ""
                    if destName ~= "" and not seenLinkLabel[destName] then
                        seenLinkLabel[destName] = true
                        mark.label:SetText("→ " .. destName)
                        mark.label:Show()
                    else
                        mark.label:Hide()
                    end
                    mark:Show()
                end
            end
        end
        for i = lk + 1, #f.linkMarks do f.linkMarks[i]:Hide() end

        -- 5. Boss pins & defeated checkmarks (grade-sized metallic portrait medallions with skull fallback)
        local bn = 0
        local pinScale = spec.pinScale or 1.0
        for i, step in ipairs(d.steps) do
            if step.kind == "boss" and ns.IsRouteStepVisibleOnFloor(step) then
                local key, pos = W.stepOn(d, i, page.key)
                if key == page.key and onFieldMap(pos, v) then
                    bn = bn + 1
                    local pin = acquireBossMark(f, bn)
                    local done = ns.IsRouteStepCompleted(d, i)
                    local isTarget = (i == targetIdx)
                    local progress = ns.BossMembers and ns.BossMembers(d, i)
                    local number = ns.ResolveBossEncounterOrderIndex and ns.ResolveBossEncounterOrderIndex(d, i)
                    local tier, displayID, ringCol = resolveFieldBossTier(d, i, step)
                    local rawSz
                    if tier == "final" then
                        rawSz = isTarget and 23 or 20
                    elseif tier == "optional" then
                        rawSz = isTarget and 16 or 13
                    else
                        rawSz = isTarget and 19 or 16
                    end
                    local baseSize = math.floor(rawSz * pinScale + 0.5)
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", f.canvas, "TOPLEFT", (pos[1] - v[1]) * scale, -(pos[2] - v[2]) * scale)
                    pin.stepIndex = i
                    pin.done = done
                    pin.tier = tier
                    local usedPortrait, drawSize = applyFieldBossMedallion(pin, d, i, step, tier, displayID, baseSize, done, isTarget, pinScale)
                    pin.hasPortrait = usedPortrait
                    if usedPortrait then
                        pin:SetSize(drawSize, drawSize)
                        if pin.rim then pin.rim:Hide() end
                        if pin.bg then pin.bg:Hide() end
                        if pin.skull then pin.skull:Hide() end
                        if isTarget and not done then
                            local haloSz = math.floor(drawSize * 1.32 + 0.5)
                            pin.halo:SetSize(haloSz, haloSz)
                            pin.halo:SetVertexColor(1.0, 0.82, 0.20, 0.65)
                            pin.halo:Show()
                        else
                            pin.halo:Hide()
                        end
                    else
                        pin:SetSize(baseSize, baseSize)
                        pin.rim:SetSize(baseSize, baseSize)
                        pin.bg:SetSize(math.max(10, baseSize - 3), math.max(10, baseSize - 3))
                        pin.skull:SetSize(math.max(9, baseSize - 5), math.max(9, baseSize - 5))
                        pin.rim:Show()
                        pin.bg:Show()
                        if isTarget and not done then
                            pin.halo:SetSize(baseSize + 7, baseSize + 7)
                            pin.halo:SetVertexColor(1.0, 0.82, 0.20, 0.65)
                            pin.halo:Show()
                            pin.rim:SetVertexColor(1.0, 0.86, 0.28, 1.0)
                            pin.bg:SetVertexColor(0.18, 0.10, 0.02, 0.94)
                        elseif done then
                            pin.halo:Hide()
                            pin.rim:SetVertexColor(0.30, 0.78, 0.42, 0.92)
                            pin.bg:SetVertexColor(0.05, 0.14, 0.08, 0.88)
                        elseif tier == "final" then
                            pin.halo:Hide()
                            local rc = ringCol or FIELD_RING_FINAL
                            pin.rim:SetVertexColor(rc[1], rc[2], rc[3], 0.98)
                            pin.bg:SetVertexColor(0.16, 0.11, 0.02, 0.92)
                        elseif tier == "optional" then
                            pin.halo:Hide()
                            local rc = ringCol or FIELD_RING_OPTIONAL
                            pin.rim:SetVertexColor(rc[1], rc[2], rc[3], 0.90)
                            pin.bg:SetVertexColor(0.08, 0.10, 0.14, 0.88)
                        else
                            pin.halo:Hide()
                            local rc = ringCol or FIELD_RING_BOSS
                            pin.rim:SetVertexColor(rc[1], rc[2], rc[3], 0.95)
                            pin.bg:SetVertexColor(0.12, 0.04, 0.04, 0.90)
                        end
                        if pin.hasAtlas then
                            if W and W.setMarkAtlas then W.setMarkAtlas(pin.skull, "skull-gold") end
                            pin.skull:Show()
                            if pin.skull.SetDesaturated then pcall(pin.skull.SetDesaturated, pin.skull, done) end
                            if done and pin.skull.SetVertexColor then pin.skull:SetVertexColor(0.6, 0.6, 0.6, 1) end
                            pin.skull:SetAlpha(done and 0.50 or 0.96)
                        end
                    end
                    local wantCorner = usedPortrait or pin.hasAtlas
                    if pin._numCorner ~= wantCorner then
                        pin._numCorner = wantCorner
                        pin.num:ClearAllPoints()
                        if wantCorner then
                            pin.num:SetPoint("CENTER", pin.numBg, "CENTER", 0, 0)
                        else
                            pin.num:SetPoint("CENTER", 0, 0)
                        end
                    end
                    if pin.checkBg then pin.checkBg:SetShown(usedPortrait and done) end
                    pin.check:SetShown(done and usedPortrait)
                    if pin.doneX then
                        local dxSz = math.max(10, math.floor(baseSize * 0.72 + 0.5))
                        if pin.doneX.SetSize then pin.doneX:SetSize(dxSz, dxSz) end
                        pin.doneX:SetShown((not usedPortrait) and done)
                    end
                    if done then
                        pin.num:SetText("")
                        if pin.numBg then pin.numBg:Hide() end
                    else
                        local label = progress or tostring(number or "•")
                        pin.num:SetText(label)
                        if isTarget then
                            pin.num:SetTextColor(1.0, 0.94, 0.55)
                        else
                            pin.num:SetTextColor(1.0, 1.0, 1.0)
                        end
                        if pin.numBg then
                            local showNumBg = usedPortrait and label ~= ""
                            pin.numBg:SetShown(showNumBg)
                            if showNumBg then
                                local pillSz = (#label >= 2) and 14 or 12
                                pin.numBg:SetSize(pillSz, pillSz)
                            end
                        end
                    end
                    pin:Show()
                end
            end
        end
        for i = bn + 1, #f.bossMarks do f.bossMarks[i]:Hide() end

        -- 6. Non-boss target indicator
        f.goalMark:Hide()
        if targetStep and targetStep.kind ~= "boss" then
            local tKey, tPos = W.stepOn(d, targetIdx, page.key)
            if tKey == page.key and onFieldMap(tPos, v) then
                f.goalMark:ClearAllPoints()
                f.goalMark:SetPoint("CENTER", f.canvas, "TOPLEFT", (tPos[1] - v[1]) * scale, -(tPos[2] - v[2]) * scale)
                f.goalMark.label:SetText("→")
                f.goalMark:Show()
            end
        end

        f._sigKey = sigKey
        f._sigPage = sigPage
        f._sigHere = sigHere
        f._sigSize = size
        f._sigStyle = sigStyle
        f._sigV1, f._sigV2, f._sigV3, f._sigV4 = sigV1, sigV2, sigV3, sigV4
        f._sigRouteMode = sigRouteMode
        f._sigTarget = sigTarget
        f._sigNext = sigNext
        f._sigDoneLo, f._sigDoneHi = doneLo, doneHi
        f._sigNavN, f._sigNavYd = sigNavN, sigNavYd
        f._sigNavP1U, f._sigNavP1V = sigNavP1U, sigNavP1V
        f._sigNavPnU, f._sigNavPnV = sigNavPnU, sigNavPnV
        f._sigHideLink = hideLink
        f._sigPreview = preview
        f._sigValid = true
        f._staticSig = "1"
    end

    -- 7. Party member dots
    local pn = 0
    if not preview and loc and loc.GetPartyEstimates and loc.ProjectToPage and ns.db.sharePlayerLoc ~= false then
        local peers, pCount = loc.GetPartyEstimates(d)
        for i = 1, (pCount or 0) do
            local peer = peers[i]
            local hasDir = (peer.dirU ~= nil and peer.dirV ~= nil) or (peer.heading ~= nil)
            local rawDU, rawDV = peer.dirU, peer.dirV
            if (rawDU == nil or rawDV == nil) and peer.heading ~= nil then
                rawDU, rawDV = -math.sin(peer.heading), -math.cos(peer.heading)
            end
            local xu, xv, xdu, xdv = loc.ProjectToPage(d, page.key, peer.page, peer.u, peer.v, rawDU or 1, rawDV or 0)
            if xu and xv and onFieldMapXY(xu, xv, v) then
                pn = pn + 1
                local dot = acquirePartyDot(f, pn)
                local cc = peer.classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[peer.classFile]
                local r, g, b = (cc and cc.r) or 0.45, (cc and cc.g) or 0.85, (cc and cc.b) or 1.0
                local isDead = peer.dead == true
                local inCombat = (peer.inCombat == true) and not isDead
                local mr, mg, mb, ma = r, g, b, 0.98
                if isDead then
                    mr, mg, mb, ma = 0.62, 0.34, 0.34, 0.65
                end
                dot.peerName, dot.cr, dot.cg, dot.cb = peer.name, r, g, b
                dot.peerDead, dot.peerInCombat = isDead, inCombat
                if dot.rim then
                    dot.rim:SetVertexColor(0, 0, 0, isDead and 0.55 or 0.88)
                end
                if dot.combatRing then
                    if inCombat then
                        dot.combatRing:SetVertexColor(1.0, 0.28, 0.16, 0.85)
                        dot.combatRing:Show()
                    else
                        dot.combatRing:Hide()
                    end
                end
                if hasDir and dot.arrow then
                    local rot = math.atan2(-(xdu or rawDU or 0), -(xdv or rawDV or -1))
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
                dot:SetPoint("CENTER", f.canvas, "TOPLEFT", (xu - v[1]) * scale, -(xv - v[2]) * scale)
                dot:Show()
            end
        end
    end
    for i = pn + 1, #f.partyDots do f.partyDots[i]:Hide() end

    -- 8. Player position arrow + uncertainty ring
    local roomShown = false
    if ns.RoomGuide then
        roomShown = ns.RoomGuide.Paint("field", f.ink, "BACKGROUND", est, function(run, ru, rv)
            local pu, pv = loc.ProjectToPage(d, page.key, run.page, ru, rv)
            if not (pu and pv) then return nil end
            return (pu - v[1]) * scale, (pv - v[2]) * scale
        end, page.key, v[1], v[2], v[3] * 4096 + scale)
    end
    if not roomShown and est and playerU and playerV and onFieldMapXY(playerU, playerV, v) then
        local ax, ay = (playerU - v[1]) * scale, -(playerV - v[2]) * scale
        local pageScale = 1
        if page.key == "all" and d.bliz and d.bliz.all and d.bliz.all.offsets then
            local off = d.bliz.all.offsets[est.page]
            if off and off[3] then pageScale = off[3] end
        end
        local diam = math.max(16, math.min(72, (est.radiusYd or 12) * (est.pxPerYd or 1.5) * pageScale * scale * 2))
        f.playerRing:SetSize(diam, diam)
        f.playerRing.outer:SetSize(diam, diam)
        f.playerRing.inner:SetSize(math.max(10, diam - 3), math.max(10, diam - 3))
        local pal = ns.GetPlayerArrowPalette and ns.GetPlayerArrowPalette() or nil
        if pal then
            local oc = est.close and pal.outer or pal.outerDim
            local ic = est.close and pal.inner or pal.innerDim
            local ac = est.close and pal.arrow or pal.arrowDim
            f.playerRing.outer:SetVertexColor(oc[1], oc[2], oc[3], oc[4])
            f.playerRing.inner:SetVertexColor(ic[1], ic[2], ic[3], ic[4])
            if pal.tex and f.playerArrow.tex.SetTexture then f.playerArrow.tex:SetTexture(pal.tex) end
            f.playerArrow.tex:SetVertexColor(ac[1], ac[2], ac[3], ac[4])
        elseif est.close then
            f.playerRing.outer:SetVertexColor(0.08, 0.98, 0.90, 0.56)
            f.playerRing.inner:SetVertexColor(0.04, 0.42, 0.45, 0.22)
            f.playerArrow.tex:SetVertexColor(0.95, 1.0, 1.0, 1.0)
        else
            f.playerRing.outer:SetVertexColor(0.18, 0.82, 0.92, 0.34)
            f.playerRing.inner:SetVertexColor(0.08, 0.35, 0.42, 0.14)
            f.playerArrow.tex:SetVertexColor(0.78, 0.95, 1.0, 0.96)
        end
        f.playerRing:ClearAllPoints()
        f.playerRing:SetPoint("CENTER", f.canvas, "TOPLEFT", ax, ay)
        f.playerRing:Show()

        local rot = math.atan2(-(playerDirU or 0), -(playerDirV or -1))
        f.playerArrow:ClearAllPoints()
        f.playerArrow:SetPoint("CENTER", f.canvas, "TOPLEFT", ax, ay)
        if f.playerArrow.tex.SetRotation then f.playerArrow.tex:SetRotation(rot) end
        f.playerArrow:Show()
    else
        f.playerRing:Hide()
        f.playerArrow:Hide()
    end

    -- 9. Caption, objective, zoom badge, and Alt-edit mode sync
    f.isPreview = preview
    local maxPillW = math.max(150, frameW + 36)
    if not fastTick then
        local title = ns.GetLocalizedText(d.name)
        if preview and L.FIELD_PREVIEW then
            title = title .. " · " .. L.FIELD_PREVIEW
        elseif #geo.pages > 1 then
            local activeFloor = here or (page.key ~= "all" and page) or nil
            title = title .. " · " .. (activeFloor and (L.FLOOR_HERE .. " " .. ns.GetLocalizedText(activeFloor.name or activeFloor.key)) or L.FLOOR_UNKNOWN)
        end
        if f._lastCaption ~= title or f._lastPillW ~= maxPillW then
            f._lastCaption, f._lastPillW = title, maxPillW
            f.caption:SetText(title)
            fitFieldPill(f.caption, maxPillW, false)
        end
        local zoomBadgeBg = rawget(f, "zoomBadgeBg")
        if zoom > 1.02 then
            f.zoomBadge:SetText(string.format("%.1fx", zoom))
            f.zoomBadge:Show()
            if type(zoomBadgeBg) == "table" and zoomBadgeBg.Show then zoomBadgeBg:Show() end
        else
            f.zoomBadge:Hide()
            if type(zoomBadgeBg) == "table" and zoomBadgeBg.Hide then zoomBadgeBg:Hide() end
        end
    end

    local lastObjAt = rawget(f, "_lastObjAt")
    local estObjU = est and (est.u or 0) or false
    local estObjV = est and (est.v or 0) or false
    local estObjPage = (est and est.page) or false
    local needObjUpdate = not fastTick
    if not needObjUpdate and ((type(lastObjAt) ~= "number") or (now - lastObjAt >= 0.25) or (now < lastObjAt)) then
        if rawget(f, "_lastObjValid") ~= true
            or f._lastObjPage ~= estObjPage
            or f._lastObjRoom ~= (est and est.room or false)
            or f._lastObjNavYd ~= sigNavYd then
            needObjUpdate = true
        elseif estObjU == false then
            needObjUpdate = (f._lastObjU ~= false)
        elseif type(f._lastObjU) ~= "number" or type(f._lastObjV) ~= "number" then
            needObjUpdate = true
        else
            local odu, odv = estObjU - f._lastObjU, estObjV - f._lastObjV
            if odu * odu + odv * odv >= 1.0 then
                needObjUpdate = true
            else
                f._lastObjAt = now
            end
        end
    end
    if needObjUpdate then
        f._lastObjAt = now
        f._lastObjPage = estObjPage
        f._lastObjRoom = est and est.room or false
        f._lastObjU = estObjU
        f._lastObjV = estObjV
        f._lastObjNavYd = sigNavYd
        f._lastObjValid = true
        if targetStep then
            local tKey = W.stepOn(d, targetIdx, page.key)
            local stepTitle = (ns.ResolveRouteStepDisplayTitle and ns.ResolveRouteStepDisplayTitle(d, targetIdx))
                or ns.GetLocalizedText(targetStep.name) or targetStep.id or L.TARGET
            local prefix = (ns.state.viewed == d and ns.state.selected == targetIdx) and (L.TARGET or L.NEXT) or L.NEXT
            local objective = prefix .. ": " .. stepTitle
            local navSummary = nil
            if not preview and loc and loc.GetBossNavInfo then
                local _, sum = loc.GetBossNavInfo(d, targetIdx)
                navSummary = sum
            end
            if navSummary then
                if navSummary.arrived then
                    objective = objective .. " · |cff44ee88" .. (L.NAV_ARRIVED or "Arrived") .. "|r"
                elseif (navSummary.distYd or 0) >= 2 then
                    local distTxt = L.FIELD_DIST_YD and L.FIELD_DIST_YD:format(math.floor(navSummary.distYd + 0.5))
                        or (math.floor(navSummary.distYd + 0.5) .. "m")
                    local sec = math.max(1, navSummary.estSec or math.floor(navSummary.distYd / 7 + 0.5))
                    objective = objective .. (" · |cff5ce6dc%s (%ds)|r"):format(distTxt, sec)
                end
                if navSummary.hasDrop then
                    objective = objective .. " |cffffaa33↓|r"
                elseif navSummary.hasPortal then
                    objective = objective .. " |cffcc77ff◎|r"
                end
            elseif navPath and navPath.totalYd and navPath.totalYd >= 2 and L.FIELD_DIST_YD then
                objective = objective .. " (" .. L.FIELD_DIST_YD:format(math.floor(navPath.totalYd + 0.5)) .. ")"
            end
            if tKey and tKey ~= page.key then
                local floor = W.resolvePageByKey(geo, tKey)
                if floor then objective = objective .. " [" .. ns.GetLocalizedText(floor.name or floor.key) .. "]" end
            end
            local roomText = ns.RoomGuide and ns.RoomGuide.RoomText(est)
            if roomText then objective = "|cffffdc66" .. roomText .. "|r\n" .. objective end
            local objMaxW = math.max(maxPillW, 240)
            if f._lastObjective ~= objective or f._lastObjW ~= objMaxW or not f.objective:IsShown() then
                f._lastObjective, f._lastObjW = objective, objMaxW
                f.objective:SetText(objective)
                fitFieldPill(f.objective, objMaxW, false)
                f.objective:Show()
                f.objectiveBg:Show()
            end
        else
            if f._lastObjective ~= false or f.objective:IsShown() then
                f._lastObjective = false
                f.objective:Hide()
                f.objectiveBg:Hide()
            end
        end
    end

    if not fastTick then
        syncFieldEditMode(f)
        f:Show()
        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
    end
end
