local _, ns = ...

local type, ipairs, pairs, tonumber, tostring, pcall, time = type, ipairs, pairs, tonumber, tostring, pcall, time
local floor, max = math.floor, math.max
local tremove, sort, concat, format = table.remove, table.sort, table.concat, string.format

local InstanceCap = ns.InstanceCap or {}
ns.InstanceCap = InstanceCap

local WINDOW_SEC = 3600
local MAX_PER_HOUR = 5
local SAME_REENTRY_SEC = 1500
local MAX_ENTRIES = 60
local ACCENT = { 0.92, 0.51, 0.49 }

local enteredAt = 0
local lastInsideKey = nil
local lastInsideAt = 0
local currentDungeon = nil
local badgeFrame = nil
local refreshTicker = nil
local forceVisible = false
local fullDungeons = {}
local readyWait = 0

local function L(key, fallback)
    local tbl = ns.L
    if type(tbl) == "table" and type(tbl[key]) == "string" and tbl[key] ~= "" then
        return tbl[key]
    end
    return fallback or key
end

-- Hardcore locks each dungeon for a day or more below level 60, so an hourly count would promise runs that do not exist.
function InstanceCap.DailyLockout()
    local rules = rawget(_G, "C_GameRules")
    if type(rules) ~= "table" or type(rules.IsHardcoreActive) ~= "function" then return false end
    local ok, active = pcall(rules.IsHardcoreActive)
    if not ok or active ~= true then return false end
    local okLevel, level = pcall(UnitLevel, "player")
    level = okLevel and (ns.CoerceSafeNumber and ns.CoerceSafeNumber(level) or tonumber(level)) or 0
    return level < 60
end

local function nowSec()
    local fn = InstanceCap._nowFn
    if type(fn) == "function" then return fn() end
    return time()
end

local function entriesTable()
    local db = ns.db
    if type(db) ~= "table" then return nil end
    if type(db.instanceEntries) ~= "table" then db.instanceEntries = {} end
    return db.instanceEntries
end

local function dungeonKey(instID, name)
    local id = tonumber(instID) or 0
    if id > 0 then return "i" .. id end
    return "n" .. tostring(name or "")
end

-- The last run of each dungeon by this character: its id once known, and when the player was last seen inside.
-- Kept apart from the entries, which are dropped after an hour however long the run goes on.
local function runsTable(fresh)
    local char = type(ns.char) == "table" and ns.char or InstanceCap
    if fresh or type(char.instanceRuns) ~= "table" then char.instanceRuns = {} end
    return char.instanceRuns
end

local function stillInside(now)
    local run = currentDungeon and runsTable()[currentDungeon]
    if run then run.seen = now or nowSec() end
end

function InstanceCap.Prune(now)
    local list = entriesTable()
    if not list then return {} end
    now = tonumber(now) or nowSec()
    local cutoff = now - WINDOW_SEC
    for i = #list, 1, -1 do
        local e = list[i]
        local ts = type(e) == "table" and tonumber(e.ts) or nil
        if not ts or ts <= cutoff or ts > now + 300 then
            tremove(list, i)
        end
    end
    return list
end

-- at: when the player came in, if that was before now
function InstanceCap.RecordEntry(instName, instID, uid, now, at)
    local list = InstanceCap.Prune(now)
    now = tonumber(now) or nowSec()
    instName = ns.CoerceSafeString and ns.CoerceSafeString(instName) or (type(instName) == "string" and instName or "")
    instID = ns.CoerceSafeNumber and ns.CoerceSafeNumber(instID) or tonumber(instID) or 0
    uid = ns.CoerceSafeString and ns.CoerceSafeString(uid) or (type(uid) == "string" and uid or nil)
    if instName == "" and instID == 0 then return false end
    if uid == "" then uid = nil end

    local key = uid and (tostring(instID) .. ":" .. uid) or (tostring(instID) .. ":" .. instName)
    if lastInsideKey == key and (now - lastInsideAt) < 15 then
        lastInsideAt = now
        return false
    end

    -- Walking back in after a death or a reload is the same run: the same id, or no id to tell and not away for long.
    local runs, dungeon = runsTable(), dungeonKey(instID, instName)
    local run = runs[dungeon]
    if type(run) == "table" then
        local same
        if uid and run.uid then same = uid == run.uid
        else same = now - (tonumber(run.seen) or 0) < SAME_REENTRY_SEC end
        if same then
            run.uid, run.seen = run.uid or uid, now
            lastInsideKey, lastInsideAt = key, now
            return false
        end
    end
    runs[dungeon] = { uid = uid, seen = now }

    list[#list + 1] = {
        ts = at or now,
        name = instName ~= "" and instName or ("#" .. tostring(instID)),
        instID = instID,
        uid = uid,
    }
    while #list > MAX_ENTRIES do tremove(list, 1) end
    lastInsideKey, lastInsideAt = key, now
    ns.db.instanceCapHidden = nil
    InstanceCap.RefreshUI(now)
    InstanceCap.CheckReady(now)
    return true
end

function InstanceCap.MarkReset(now)
    runsTable(true)
    lastInsideKey = nil
    InstanceCap.RefreshUI(tonumber(now) or nowSec())
end

function InstanceCap.Groups(now)
    now = tonumber(now) or nowSec()
    local list = InstanceCap.Prune(now)
    local groups, byKey = {}, {}
    for i = 1, #list do
        local e = list[i]
        local key = dungeonKey(e.instID, e.name)
        local g = byKey[key]
        if not g then
            g = { key = key, entries = {} }
            byKey[key] = g
            groups[#groups + 1] = g
        end
        g.entries[#g.entries + 1] = e
        g.name = e.name
        g.last = i
    end
    for i = 1, #groups do
        local g = groups[i]
        g.used = #g.entries
        g.cap = MAX_PER_HOUR
        g.locked = g.used >= MAX_PER_HOUR
        local blocking = g.entries[g.locked and (g.used - MAX_PER_HOUR + 1) or 1]
        g.nextFreeIn = max(0, (blocking.ts + WINDOW_SEC) - now)
    end
    sort(groups, function(a, b)
        if a.used ~= b.used then return a.used > b.used end
        return a.last > b.last
    end)
    return groups, list
end

function InstanceCap.Summary(now)
    local groups, list = InstanceCap.Groups(now)
    local focus = groups[1]
    if currentDungeon then
        for i = 1, #groups do
            if groups[i].key == currentDungeon then
                focus = groups[i]
                break
            end
        end
    end
    return {
        name = focus and focus.name or nil,
        used = focus and focus.used or 0,
        cap = MAX_PER_HOUR,
        locked = focus ~= nil and focus.locked,
        nextFreeIn = focus and focus.nextFreeIn or 0,
        groups = groups,
        entries = list,
    }
end

local function notifyOn()
    return not (ns.db and ns.db.instanceCapNotify == false)
end

local function announce(names)
    local text = format(L("CAP_READY_FMT", "You can enter again: %s"), concat(names, ", "))
    if ns.Print then ns.Print(text) end
    if type(UIErrorsFrame) == "table" and type(UIErrorsFrame.AddMessage) == "function" then
        pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, text, 0.45, 0.95, 0.65)
    end
    if type(PlaySound) == "function" then
        pcall(PlaySound, (type(SOUNDKIT) == "table" and SOUNDKIT.READY_CHECK) or 8960, "Master")
    end
end

-- Says once when a dungeon that had used up its five entries has a free one again. In combat it waits for the end.
function InstanceCap.CheckReady(now)
    if InstanceCap.DailyLockout() then
        fullDungeons = {}
        return
    end
    now = tonumber(now) or nowSec()
    local groups, still, soonest = InstanceCap.Groups(now), {}, nil
    for i = 1, #groups do
        local g = groups[i]
        if g.locked then
            still[g.key] = true
            fullDungeons[g.key] = tostring(g.name or "?")
            if not soonest or g.nextFreeIn < soonest then soonest = g.nextFreeIn end
        end
    end
    local names, fighting = {}, ns.InCombat and ns.InCombat()
    for key, name in pairs(fullDungeons) do
        if not still[key] and not fighting then
            names[#names + 1] = name
            fullDungeons[key] = nil
        end
    end
    if #names > 0 and notifyOn() then
        sort(names)
        announce(names)
    end
    if soonest and C_Timer and C_Timer.After then
        readyWait = readyWait + 1
        local mine = readyWait
        C_Timer.After(soonest + 1, function()
            if mine == readyWait then InstanceCap.CheckReady() end
        end)
    end
end

function InstanceCap.FormatDuration(sec)
    sec = max(0, floor((tonumber(sec) or 0) + 0.5))
    local mins = floor(sec / 60)
    local rem = sec % 60
    if mins >= 1 then
        return format("%d:%02d", mins, rem)
    end
    return format("%ds", rem)
end

function InstanceCap.CanReset()
    if ns.InCombat and ns.InCombat() then
        return false, L("CAP_RESET_ERR_COMBAT", "Not available in combat.")
    end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        return false, L("CAP_RESET_ERR_COMBAT", "Not available in combat.")
    end
    if type(IsInInstance) == "function" then
        local ok, inInst, instType = pcall(IsInInstance)
        if ok and inInst and instType and instType ~= "none" then
            return false, L("CAP_RESET_ERR_INST", "Leave the instance before resetting.")
        end
    end
    local grouped = (type(IsInGroup) == "function" and IsInGroup()) or (type(IsInRaid) == "function" and IsInRaid())
    if grouped then
        local leader = (type(UnitIsGroupLeader) == "function" and UnitIsGroupLeader("player")) and true or false
        if not leader then
            return false, L("CAP_RESET_ERR_LEADER", "Only the party/raid leader can reset instances.")
        end
    end
    return true, nil
end

function InstanceCap.TryReset()
    local ok, reason = InstanceCap.CanReset()
    if not ok then
        if ns.Print and reason then ns.Print(reason) end
        return false, reason
    end
    if type(ResetInstances) == "function" then
        local ran = pcall(ResetInstances)
        if ran then
            InstanceCap.MarkReset()
            return true
        end
    end
    return false
end

local function isEnabled()
    return not (ns.db and ns.db.instanceCapBadge == false)
end

local function showTooltip(owner)
    if not GameTooltip or not owner then return end
    local sum = InstanceCap.Summary()
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(L("CAP_TOOLTIP_TITLE", "Hourly Entry Limit (5 per dungeon / 60 min)"), 0.98, 0.85, 0.55, 1, true)
    if sum.used == 0 then
        GameTooltip:AddLine(L("CAP_EMPTY", "No 5-player dungeon entries in the last 60 minutes."), 0.72, 0.78, 0.84, true)
    else
        local now = nowSec()
        for i = 1, #sum.groups do
            local g = sum.groups[i]
            local times = {}
            for j = 1, g.used do
                times[j] = InstanceCap.FormatDuration((g.entries[j].ts + WINDOW_SEC) - now)
            end
            local r, gr, b = 0.92, 0.95, 0.98
            if g.locked then r, gr, b = 1.0, 0.42, 0.38 end
            GameTooltip:AddDoubleLine(
                format("%s %d/%d", tostring(g.name or "?"), g.used, g.cap),
                concat(times, " · "),
                r, gr, b, 0.72, 0.80, 0.86
            )
        end
    end
    GameTooltip:AddLine(" ", 1, 1, 1)
    local canReset, why = InstanceCap.CanReset()
    if canReset then
        GameTooltip:AddLine(L("CAP_RESET_TIP", "Click [Reset] to reset all instances · Drag to move · Right-click to hide"), 0.52, 0.88, 0.74, true)
    else
        GameTooltip:AddLine(why or L("CAP_RESET_ERR_INST", "Leave the instance before resetting."), 0.92, 0.52, 0.48, true)
        GameTooltip:AddLine(L("CAP_TOOLTIP_HINT", "Drag to move · Right-click to hide"), 0.65, 0.72, 0.78, true)
    end
    GameTooltip:Show()
end

local function ensureBadge()
    if badgeFrame or type(CreateFrame) ~= "function" or not UIParent then return badgeFrame end
    local f = CreateFrame("Frame", "BayzUI_DungeonGuideInstanceCap", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(236, 28)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetFrameStrata("MEDIUM")

    local saved = ns.db and ns.db.frames and ns.db.frames.instanceCap
    if type(saved) == "table" and saved[1] then
        f:SetPoint(saved[1], UIParent, saved[2] or saved[1], saved[3] or 0, saved[4] or 0)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -148)
    end

    local look = rawget(_G, "BayzUILook")
    if type(look) == "table" and type(look.Panel) == "function" then
        look.Panel(f, "window")
        if type(look.WindowRim) == "function" then look.WindowRim(f, ACCENT) end
    elseif f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(0.06, 0.08, 0.11, 0.92)
        f:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.85)
    end

    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", f, "LEFT", 10, 0)
    label:SetPoint("RIGHT", f, "RIGHT", -64, 0)
    label:SetJustifyH("LEFT")
    if label.SetWordWrap then label:SetWordWrap(false) end
    f.label = label

    local btn = CreateFrame("Button", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    btn:SetSize(54, 20)
    btn:SetPoint("RIGHT", f, "RIGHT", -5, 0)
    if btn.SetBackdrop then
        btn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        btn:SetBackdropColor(0.16, 0.22, 0.28, 0.96)
        btn:SetBackdropBorderColor(0.32, 0.44, 0.54, 0.90)
    end
    local bt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bt:SetAllPoints()
    bt:SetJustifyH("CENTER")
    bt:SetText(L("CAP_RESET_BTN", "Reset"))
    btn.label = bt
    btn:SetScript("OnClick", function()
        InstanceCap.TryReset()
        InstanceCap.RefreshUI()
    end)
    btn:SetScript("OnEnter", function(self) showTooltip(self) end)
    btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.resetBtn = btn

    f:SetScript("OnDragStart", function(self)
        if not (InCombatLockdown and InCombatLockdown()) then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint()
        if ns.db then
            ns.db.frames = type(ns.db.frames) == "table" and ns.db.frames or {}
            ns.db.frames.instanceCap = { p, rp, floor((x or 0) + 0.5), floor((y or 0) + 0.5) }
        end
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            InstanceCap.HideBadge()
        end
    end)
    f:SetScript("OnEnter", function(self) showTooltip(self) end)
    f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    f:Hide()
    badgeFrame = f
    return f
end

function InstanceCap.StopTicker()
    if refreshTicker and refreshTicker.Cancel then
        pcall(refreshTicker.Cancel, refreshTicker)
    end
    refreshTicker = nil
end

local function startTicker()
    if refreshTicker or not (C_Timer and C_Timer.NewTicker) then return end
    refreshTicker = C_Timer.NewTicker(5, function()
        if not badgeFrame or not badgeFrame:IsShown() then
            InstanceCap.StopTicker()
            return
        end
        InstanceCap.RefreshUI()
    end)
end

function InstanceCap.ResetPosition()
    if ns.db and type(ns.db.frames) == "table" then ns.db.frames.instanceCap = nil end
    if badgeFrame and UIParent then
        badgeFrame:ClearAllPoints()
        badgeFrame:SetPoint("TOP", UIParent, "TOP", 0, -148)
    end
    if ns.db and ns.db.firstLayout then
        ns.FirstLayout(ns.db, "instanceCap")
        ns.PlaceFirst(badgeFrame, "instanceCap")
    end
end

-- Put away by the player: stays away, also after a reload, until the next dungeon is entered.
function InstanceCap.HideBadge()
    forceVisible = false
    if ns.db then ns.db.instanceCapHidden = true end
    InstanceCap.RefreshUI()
end

function InstanceCap.ToggleBadge()
    if InstanceCap.DailyLockout() then
        if ns.Print then ns.Print(L("CAP_HARDCORE", "Hardcore below level 60: each dungeon locks for at least 24 hours, so the hourly counter is off.")) end
        InstanceCap.RefreshUI()
        return
    end
    if badgeFrame and badgeFrame:IsShown() then return InstanceCap.HideBadge() end
    forceVisible = true
    if ns.db then ns.db.instanceCapHidden = nil end
    InstanceCap.RefreshUI()
end

function InstanceCap.RefreshUI(now)
    if not isEnabled() or InstanceCap.DailyLockout() or (ns.db and ns.db.instanceCapHidden) then
        if badgeFrame then badgeFrame:Hide() end
        InstanceCap.StopTicker()
        return
    end
    local sum = InstanceCap.Summary(now)
    if sum.used == 0 and not forceVisible then
        if badgeFrame then badgeFrame:Hide() end
        InstanceCap.StopTicker()
        return
    end
    local f = ensureBadge()
    if not f then return end

    local txt
    if sum.locked then
        txt = format(L("CAP_FULL_FMT", "%s %d/%d · Next %s"), tostring(sum.name or "?"), sum.used, sum.cap, InstanceCap.FormatDuration(sum.nextFreeIn))
        f.label:SetTextColor(1.0, 0.42, 0.38)
    elseif sum.used > 0 then
        txt = format(L("CAP_BADGE_FMT", "%s %d/%d · %s"), tostring(sum.name or "?"), sum.used, sum.cap, InstanceCap.FormatDuration(sum.nextFreeIn))
        if sum.used >= sum.cap - 1 then
            f.label:SetTextColor(1.0, 0.80, 0.36)
        else
            f.label:SetTextColor(0.88, 0.94, 0.98)
        end
    else
        txt = format(L("CAP_NEXT_FMT", "Instances 0/%d · Ready"), sum.cap)
        f.label:SetTextColor(0.55, 0.88, 0.68)
    end
    f.label:SetText(txt)
    if f.resetBtn and f.resetBtn.label then
        f.resetBtn.label:SetText(L("CAP_RESET_BTN", "Reset"))
        local canReset = InstanceCap.CanReset()
        f.resetBtn:SetAlpha(canReset and 1.0 or 0.45)
    end
    local wantW = max(210, floor((f.label.GetStringWidth and f.label:GetStringWidth() or 140) + 84))
    f:SetWidth(wantW)
    f:Show()
    startTicker()
end

-- The id of this run, told by an enemy of this map. Anything else (a pet, a target from outside) says nothing.
local function runID(instID)
    if type(UnitGUID) ~= "function" or not ns.InstanceUIDFromGUID then return nil end
    for _, unit in ipairs({ "target", "mouseover" }) do
        local guid = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitGUID, unit))
        local map = guid and tonumber(guid:match("^%a+%-%d+%-%d+%-(%d+)%-%d+%-"))
        if map and map == instID and ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitCanAttack, "player", unit)) then
            local uid = ns.InstanceUIDFromGUID(guid)
            if uid then return uid end
        end
    end
end

local function whereAmI()
    local instName, instID = "", 0
    if type(GetInstanceInfo) == "function" then
        local okI, n, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if okI then
            instName = ns.CoerceSafeString and ns.CoerceSafeString(n) or (type(n) == "string" and n or "")
            instID = ns.CoerceSafeNumber and ns.CoerceSafeNumber(id) or tonumber(id) or 0
        end
    end
    return instName, instID
end

-- The first enemy settles it: a new id means the leader had reset the dungeon and this is another run after all.
local function learnRun()
    if not currentDungeon then return end
    local instName, instID = whereAmI()
    if dungeonKey(instID, instName) ~= currentDungeon then return end
    local uid = runID(instID)
    if uid then InstanceCap.RecordEntry(instName, instID, uid, nil, enteredAt) end
end

local function checkCurrentZone()
    stillInside()
    if type(IsInInstance) ~= "function" then return end
    local ok, inInst, instType = pcall(IsInInstance)
    if not ok or not inInst or instType ~= "party" then
        lastInsideKey = nil
        currentDungeon = nil
        InstanceCap.RefreshUI()
        return
    end
    local instName, instID = whereAmI()
    if currentDungeon ~= dungeonKey(instID, instName) then enteredAt = nowSec() end
    currentDungeon = dungeonKey(instID, instName)
    if not InstanceCap.RecordEntry(instName, instID, runID(instID)) then InstanceCap.RefreshUI() end
end

local ef = type(CreateFrame) == "function" and CreateFrame("Frame") or nil
if ef then
    pcall(ef.RegisterEvent, ef, "PLAYER_ENTERING_WORLD")
    pcall(ef.RegisterEvent, ef, "ZONE_CHANGED_NEW_AREA")
    pcall(ef.RegisterEvent, ef, "GROUP_ROSTER_UPDATE")
    pcall(ef.RegisterEvent, ef, "PLAYER_REGEN_DISABLED")
    pcall(ef.RegisterEvent, ef, "PLAYER_REGEN_ENABLED")
    pcall(ef.RegisterEvent, ef, "PLAYER_TARGET_CHANGED")
    pcall(ef.RegisterEvent, ef, "PLAYER_LOGOUT")
    ef:SetScript("OnEvent", function(_, ev)
        if ev == "PLAYER_ENTERING_WORLD" or ev == "ZONE_CHANGED_NEW_AREA" then
            checkCurrentZone()
            InstanceCap.CheckReady()
        elseif ev == "PLAYER_TARGET_CHANGED" then
            learnRun()
        elseif ev == "PLAYER_LOGOUT" then
            stillInside()
        else
            stillInside()
            InstanceCap.RefreshUI()
            if ev == "PLAYER_REGEN_ENABLED" then InstanceCap.CheckReady() end
        end
    end)
end

ns.ToggleInstanceCapBadge = InstanceCap.ToggleBadge
ns.RefreshInstanceCap = InstanceCap.RefreshUI
