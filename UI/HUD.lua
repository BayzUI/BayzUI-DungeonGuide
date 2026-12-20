local _, ns = ...
local type, pairs, ipairs, tonumber, tostring, select, pcall, rawget = type, pairs, ipairs, tonumber, tostring, select, pcall, rawget
local math_floor, math_max, math_ceil = math.floor, math.max, math.ceil
local table_concat, string_format = table.concat, string.format

local StepTrackerHUD = ns.StepTrackerHUD or {}
ns.StepTrackerHUD = StepTrackerHUD
local L, translationHelper = ns.L, ns.GetLocalizedText
local unitState = ns.state

local HUD_NAV_INTERVAL = 0.45
local HUD_ANNOUNCE_MAX_BYTES = 250

local hud

local function getUnitState()
    return ns.state or unitState
end

local function translate(v)
    local fn = ns.GetLocalizedText or translationHelper
    if type(fn) == "function" then
        return fn(v)
    end
    return type(v) == "string" and v or ""
end

local function locText(key, fallback)
    local tbl = ns.L or L
    if type(tbl) == "table" then
        local raw = rawget(tbl, key)
        if type(raw) == "string" and raw ~= "" and raw ~= key then
            return raw
        end
        local val = tbl[key]
        if type(val) == "string" and val ~= "" and val ~= key then
            return val
        end
    end
    return fallback
end

local function isPlayerLocEnabled()
    if type(ns.IsPlayerLocEnabled) == "function" then
        local ok, enabled = pcall(ns.IsPlayerLocEnabled)
        return ok and enabled and true or false
    end
    if ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false) then
        return false
    end
    return true
end

local function stripUiEscapes(s)
    if type(s) ~= "string" then return "" end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    return s
end

local function utf8TruncateBytes(str, maxBytes)
    if type(str) ~= "string" then return "" end
    if #str <= maxBytes then return str end
    if maxBytes <= 0 then return "" end
    local cut = maxBytes
    local nextByte = str:byte(cut + 1)
    if nextByte and nextByte >= 128 and nextByte < 192 then
        while cut > 0 do
            local b = str:byte(cut)
            cut = cut - 1
            if not b or b < 128 or b >= 192 then
                break
            end
        end
    end
    return str:sub(1, cut)
end

local function resolveHudNavSummary(dataEntry, step, stepIndex)
    if not (dataEntry and step and isPlayerLocEnabled()) then return nil end
    local loc = ns.PlayerLocation
    if type(loc) ~= "table" then return nil end
    local target = step.id or stepIndex
    if not target then return nil end
    if type(loc.GetNavSummary) == "function" then
        local ok, summary = pcall(loc.GetNavSummary, dataEntry, target)
        if ok and type(summary) == "table" then return summary end
    end
    if type(loc.GetBossNavInfo) == "function" then
        local ok, nav, summary = pcall(loc.GetBossNavInfo, dataEntry, target)
        if ok then
            if type(summary) == "table" then return summary end
            if type(nav) == "table" and type(nav.summary) == "table" then return nav.summary end
        end
    end
    if type(loc.GetNavPath) == "function" then
        local ok, nav = pcall(loc.GetNavPath, dataEntry, target)
        if ok and type(nav) == "table" and type(nav.summary) == "table" then
            return nav.summary
        end
    end
    return nil
end

local function formatCompactHudNav(summary)
    if type(summary) ~= "table" then return nil end
    local parts = {}
    if summary.arrived then
        parts[#parts + 1] = "|cff44ee88" .. locText("NAV_ARRIVED", "도착") .. "|r"
    else
        local dist = tonumber(summary.distYd)
        if dist and dist > 0 then
            local rounded = math_max(1, math_floor(dist + 0.5))
            local fmt = locText("HUD_DIST_FMT", "~%dm")
            local okFmt, distStr = pcall(string_format, fmt, rounded)
            if not okFmt or type(distStr) ~= "string" or distStr == "" then
                distStr = "~" .. tostring(rounded) .. "m"
            end
            parts[#parts + 1] = "|cff5ce6dc" .. distStr .. "|r"
        end
    end
    if summary.hasDrop then
        parts[#parts + 1] = "|cffffaa33" .. locText("HUD_TAG_DROP", "낙하↓") .. "|r"
    end
    if summary.hasPortal then
        parts[#parts + 1] = "|cffcc77ff" .. locText("HUD_TAG_PORTAL", "차원문") .. "|r"
    end
    if type(summary.lockedGates) == "table" and #summary.lockedGates > 0 then
        parts[#parts + 1] = "|cffff6655" .. locText("HUD_TAG_LOCKED", "잠김") .. "|r"
    end
    if type(summary.prereqBosses) == "table" and #summary.prereqBosses > 0 then
        parts[#parts + 1] = "|cffffcc55" .. locText("HUD_TAG_PREREQ", "선행") .. "|r"
    end
    if #parts == 0 then return nil end
    return table_concat(parts, " · ")
end
StepTrackerHUD.formatCompactNav = formatCompactHudNav

local function buildAnnounceWarning(summary)
    if type(summary) ~= "table" then return nil end
    local parts = {}
    if type(summary.lockedGates) == "table" and #summary.lockedGates > 0 then
        local lbl = stripUiEscapes(locText("HUD_TAG_LOCKED", "잠김"))
        local txt = stripUiEscapes(tostring(summary.lockedGates[1]))
        if #summary.lockedGates > 1 then
            txt = txt .. string_format(" (+%d)", #summary.lockedGates - 1)
        end
        parts[#parts + 1] = lbl .. ": " .. txt
    end
    if type(summary.prereqBosses) == "table" and #summary.prereqBosses > 0 then
        local lbl = stripUiEscapes(locText("HUD_TAG_PREREQ", "선행"))
        local txt = stripUiEscapes(tostring(summary.prereqBosses[1]))
        if #summary.prereqBosses > 1 then
            txt = txt .. string_format(" (+%d)", #summary.prereqBosses - 1)
        end
        parts[#parts + 1] = lbl .. ": " .. txt
    end
    if #parts == 0 then return nil end
    return table_concat(parts, " / ")
end

local function appendTooltipNavSummary(summary)
    if type(summary) ~= "table" or not (GameTooltip and GameTooltip.AddLine) then return end
    local loc = ns.PlayerLocation
    if type(loc) == "table" and type(loc.FormatNavSummary) == "function" then
        local ok, navHead, navWarns = pcall(loc.FormatNavSummary, summary)
        if ok then
            if type(navHead) == "string" and navHead ~= "" then
                GameTooltip:AddLine(navHead, 0.36, 0.90, 0.86, true)
            end
            if type(navWarns) == "table" then
                for _, wLine in ipairs(navWarns) do
                    if type(wLine) == "string" and wLine ~= "" then
                        GameTooltip:AddLine(wLine, 1, 0.75, 0.35, true)
                    end
                end
            end
            return
        end
    end
    local compact = formatCompactHudNav(summary)
    if compact and compact ~= "" then
        local estSec = tonumber(summary.estSec)
        if not summary.arrived and estSec and estSec > 0 then
            compact = compact .. string_format(" (~%ds)", math_max(1, math_floor(estSec + 0.5)))
        end
        GameTooltip:AddLine(compact, 0.36, 0.90, 0.86, true)
    end
    if type(summary.lockedGates) == "table" and #summary.lockedGates > 0 then
        local joined = table_concat(summary.lockedGates, ", ")
        local tmpl = locText("NAV_LOCKED_GATE", "잠긴 문: %s 필요")
        local okFmt, txt = pcall(string_format, tmpl, joined)
        GameTooltip:AddLine("|cffff6655" .. ((okFmt and txt) or joined) .. "|r", 1, 0.4, 0.33, true)
    end
    if type(summary.prereqBosses) == "table" and #summary.prereqBosses > 0 then
        local joined = table_concat(summary.prereqBosses, ", ")
        local tmpl = locText("NAV_PREREQ_BOSS", "선행 보스: %s")
        local okFmt, txt = pcall(string_format, tmpl, joined)
        GameTooltip:AddLine("|cffffcc55" .. ((okFmt and txt) or joined) .. "|r", 1, 0.8, 0.33, true)
    end
end

local function populateHudTooltip(self, skipQuery)
    if not (self and self._fullTitle and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self._fullTitle, 1, 0.82, 0)
    if self._fullTip and self._fullTip ~= "" then
        GameTooltip:AddLine(self._fullTip, 0.90, 0.92, 0.94, true)
    end
    local summary = self._navSummary
    if not skipQuery and self._dungeon and self._step then
        summary = resolveHudNavSummary(self._dungeon, self._step, self._stepIndex)
        self._navSummary = summary
    end
    if summary then
        appendTooltipNavSummary(summary)
    end
    GameTooltip:Show()
end

local function clampHudNavWidth()
    if not (hud and hud.nav and hud.nav.SetWidth) then return end
    local rawHudW = hud.GetWidth and hud:GetWidth()
    local hudW = (type(rawHudW) == "number" and rawHudW > 0) and rawHudW or 400
    local maxNavW = math_floor(hudW * 0.46)
    hud.nav:SetWidth(0)
    local rawStrW = hud.nav.GetStringWidth and hud.nav:GetStringWidth()
    local strW = (type(rawStrW) == "number" and rawStrW > 0) and math_ceil(rawStrW + 2) or 0
    if strW > maxNavW then
        hud.nav:SetWidth(maxNavW)
    elseif strW > 0 then
        hud.nav:SetWidth(strW)
    else
        hud.nav:SetWidth(maxNavW)
    end
end

local function attachHudTooltip(btn, getText)
    if not btn then return end
    btn:HookScript("OnEnter", function(self)
        local txt = type(getText) == "function" and getText() or getText
        if txt and txt ~= "" and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(txt, 0.93, 0.96, 0.97, 1, true)
            GameTooltip:Show()
        end
    end)
    btn:HookScript("OnLeave", GameTooltip_Hide or function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
end

local function makeChip(parent, bgR, bgG, bgB, bdR, bdG, bdB, txR, txG, txB)
    local chip = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    chip:SetHeight(16)
    if chip.SetBackdrop then
        chip:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        chip:SetBackdropColor(bgR, bgG, bgB, 0.94)
        chip:SetBackdropBorderColor(bdR, bdG, bdB, 0.90)
    end
    local fs = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetTextColor(txR, txG, txB, 1.00)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    chip.text = fs
    function chip:SetChip(text, nbgR, nbgG, nbgB, nbdR, nbdG, nbdB, ntxR, ntxG, ntxB)
        fs:SetText(text or "")
        if self.SetBackdropColor and nbgR then
            self:SetBackdropColor(nbgR, nbgG, nbgB, 0.94)
            self:SetBackdropBorderColor(nbdR, nbdG, nbdB, 0.90)
        end
        if ntxR then fs:SetTextColor(ntxR, ntxG, ntxB, 1.00) end
        local rawW = fs.GetStringWidth and fs:GetStringWidth() or 0
        local w = (type(rawW) == "number" and rawW > 0) and math_ceil(rawW) + 10 or math_max(28, #(text or "") * 6 + 10)
        self:SetWidth(w)
    end
    return chip
end

local function countDungeonQuests(dataEntry)
    local list = dataEntry and dataEntry.quests
    if type(list) ~= "table" or #list == 0 then return 0, 0 end
    local done, total = 0, 0
    for _, q in ipairs(list) do
        local show = (not ns.IsRouteStepVisibleOnFloor) or ns.IsRouteStepVisibleOnFloor(q)
        if show and q.id then
            total = total + 1
            if ns.QuestStatus and ns.QuestStatus(q.id) == "done" then
                done = done + 1
            end
        end
    end
    return done, total
end

local function isPlayerInsideInstance()
    if type(IsInInstance) == "function" then
        local ok, inInst = pcall(IsInInstance)
        if ok and inInst then return true end
    end
    return false
end

local function openHudLfg(dataEntry)
    local d = dataEntry or (hud and hud._dungeon) or (getUnitState() and getUnitState().current)
    if not d then return end
    if ns.ForeverCompanion and type(ns.ForeverCompanion.OpenDungeonLFG) == "function" then
        ns.ForeverCompanion.OpenDungeonLFG(d)
        return
    end
    local dName = translate(d.name) or d.key or ""
    local gfApi = rawget(_G, "BayzUI_GroupFinderAPI")
    if type(gfApi) == "table" and type(gfApi.OpenForDungeon) == "function" then
        local okApi, handled = pcall(gfApi.OpenForDungeon, d.key, dName)
        if okApi and handled ~= false then return end
    end
    local gf = rawget(_G, "BayzUI_GroupFinder")
    if type(gf) == "table" then
        if type(gf.OpenForDungeon) == "function" then
            pcall(gf.OpenForDungeon, d.key, dName)
        elseif type(gf.ToggleMainWindow) == "function" then
            pcall(gf.ToggleMainWindow, "browse")
        end
    end
end

local function stepHudDelta(delta)
    local st = getUnitState()
    local d = (hud and hud._dungeon) or (st and st.current)
    if not (d and type(d.steps) == "table" and #d.steps > 0) then return end
    local cur = (hud and hud._stepIndex) or (st and st.selected) or (ns.ResolveNextIncompleteStep and ns.ResolveNextIncompleteStep(d)) or 1
    local n = #d.steps
    local nextIdx = cur
    for _ = 1, n do
        nextIdx = ((nextIdx - 1 + delta) % n) + 1
        local s = d.steps[nextIdx]
        if s and s.kind ~= "fork" then break end
    end
    if st then
        if st.viewed == nil or st.viewed == d then
            st.selected = nextIdx
        end
        if st.current == d then
            st.targetStep = nextIdx
        end
    end
    if ns.RefreshMap then ns.RefreshMap() end
    if ns.RefreshHUD then ns.RefreshHUD() end
end

local function toggleHudStepDone()
    local st = getUnitState()
    local d = (hud and hud._dungeon) or (st and st.current)
    local idx = hud and hud._stepIndex
    if not (d and idx and ns.SetRouteStepCompleted and ns.IsRouteStepCompleted) then return end
    local wasDone = ns.IsRouteStepCompleted(d, idx)
    ns.SetRouteStepCompleted(d, idx, not wasDone)
    if st and not wasDone and st.selected == idx then st.selected = nil end
    if ns.RefreshMap then ns.RefreshMap() end
    if ns.RefreshHUD then ns.RefreshHUD() end
end

local function rightAnchorForTip()
    if not hud then return nil, -7 end
    local anchorBtn = (hud.entBtn and hud.entBtn:IsShown() and hud.entBtn)
        or (hud.prevBtn and hud.prevBtn:IsShown() and hud.prevBtn)
        or nil
    return anchorBtn, -6
end

local function layoutTipAnchor(navShown)
    if not (hud and hud.tip) then return end
    if hud.tip.ClearAllPoints then hud.tip:ClearAllPoints() end
    hud.tip:SetPoint("TOPLEFT", 7, -29)
    local btnAnchor, gap = rightAnchorForTip()
    if hud.nav then
        hud.nav:ClearAllPoints()
        if btnAnchor then
            hud.nav:SetPoint("RIGHT", btnAnchor, "LEFT", -6, 0)
        else
            hud.nav:SetPoint("TOPRIGHT", -7, -29)
        end
    end
    if navShown and hud.nav then
        clampHudNavWidth()
        hud.tip:SetPoint("RIGHT", hud.nav, "LEFT", -6, 0)
    elseif btnAnchor then
        hud.tip:SetPoint("RIGHT", btnAnchor, "LEFT", gap, 0)
    else
        hud.tip:SetPoint("TOPRIGHT", -7, -29)
    end
end

local function layoutHeadRow(hasQuest)
    if not (hud and hud.head and hud.progChip and hud.lfgBtn) then return end
    hud.head:ClearAllPoints()
    hud.head:SetPoint("LEFT", hud.progChip, "RIGHT", 5, 0)
    if hasQuest and hud.questChip and hud.questChip:IsShown() then
        hud.questChip:ClearAllPoints()
        hud.questChip:SetPoint("RIGHT", hud.lfgBtn, "LEFT", -4, 0)
        hud.head:SetPoint("RIGHT", hud.questChip, "LEFT", -4, 0)
    else
        hud.head:SetPoint("RIGHT", hud.lfgBtn, "LEFT", -5, 0)
    end
end

function StepTrackerHUD.applyNavSummary(summary)
    if not hud then return end
    hud._navSummary = summary
    local distR = (summary and not summary.arrived and tonumber(summary.distYd) and tonumber(summary.distYd) > 0)
        and math_max(1, math_floor(tonumber(summary.distYd) + 0.5)) or 0
    local arr = summary and summary.arrived == true or false
    local drp = summary and summary.hasDrop == true or false
    local prt = summary and summary.hasPortal == true or false
    local lck = (summary and type(summary.lockedGates) == "table" and #summary.lockedGates > 0) or false
    local pre = (summary and type(summary.prereqBosses) == "table" and #summary.prereqBosses > 0) or false
    local locCode = ns.locale or ""
    if summary and hud._navCacheDist == distR and hud._navCacheArr == arr and hud._navCacheDrp == drp
        and hud._navCachePrt == prt and hud._navCacheLck == lck and hud._navCachePre == pre
        and hud._navCacheLoc == locCode and hud._lastNavText ~= nil then
        return
    end
    if summary then
        hud._navCacheDist, hud._navCacheArr, hud._navCacheDrp = distR, arr, drp
        hud._navCachePrt, hud._navCacheLck, hud._navCachePre, hud._navCacheLoc = prt, lck, pre, locCode
    else
        hud._navCacheDist = nil
    end
    local text = formatCompactHudNav(summary) or ""
    local wantShown = text ~= ""
    if text ~= hud._lastNavText then
        hud._lastNavText = text
        if hud.nav then
            hud.nav:SetText(text)
            if wantShown then clampHudNavWidth() end
        end
        if GameTooltip and GameTooltip.IsOwned then
            local okOwn, owned = pcall(GameTooltip.IsOwned, GameTooltip, hud)
            if okOwn and owned then
                populateHudTooltip(hud, true)
            end
        end
    end
    if wantShown ~= (hud._navShown == true) then
        hud._navShown = wantShown
        if hud.nav then
            if wantShown then hud.nav:Show() else hud.nav:Hide() end
        end
        layoutTipAnchor(wantShown)
        local hasRow2 = hud._hasTip or wantShown
            or (hud.doneBar and hud.doneBar:IsShown())
            or (hud.nextBtn and hud.nextBtn:IsShown())
        hud:SetHeight(hasRow2 and 50 or 24)
    end
end

function StepTrackerHUD.refreshLiveNav()
    if not hud then return end
    local st = getUnitState()
    local cur = st and st.current
    if not (cur and cur == hud._dungeon and hud._step and isPlayerLocEnabled()) then
        StepTrackerHUD.applyNavSummary(nil)
        return
    end
    local loc = ns.PlayerLocation
    if type(loc) == "table" and type(loc.Step) == "function" then
        pcall(loc.Step)
    end
    StepTrackerHUD.applyNavSummary(resolveHudNavSummary(cur, hud._step, hud._stepIndex))
end

local function onHudUpdate(self, elapsed)
    local dt = tonumber(elapsed) or 0
    local acc = (self._navElapsed or 0) + dt
    if acc < HUD_NAV_INTERVAL then
        self._navElapsed = acc
        return
    end
    self._navElapsed = 0
    if self.IsShown and not self:IsShown() then return end
    local st = getUnitState()
    local cur = st and st.current
    if not (cur and cur == self._dungeon and self._step) then
        if self._navShown or self._navSummary then
            StepTrackerHUD.applyNavSummary(nil)
        end
        return
    end
    if not isPlayerLocEnabled() then
        if self._navShown or self._navSummary then
            StepTrackerHUD.applyNavSummary(nil)
        end
        return
    end
    StepTrackerHUD.refreshLiveNav()
end

function StepTrackerHUD.announceCurrentStep()
    local st = getUnitState()
    local dataEntry = (hud and hud._dungeon) or (st and st.current)
    local step = hud and hud._step
    local stepIndex = hud and hud._stepIndex
    local summary = nil
    if dataEntry and step and isPlayerLocEnabled() then
        summary = resolveHudNavSummary(dataEntry, step, stepIndex) or (hud and hud._navSummary)
    end
    local warnText = buildAnnounceWarning(summary)
    if not (warnText and dataEntry and step and stepIndex) then
        if ns.BroadcastCurrentStepToChat then ns.BroadcastCurrentStepToChat() end
        return
    end
    local title = stripUiEscapes(locText("TITLE", "BayzUI - Dungeon Guide"))
    local bossNum = ns.ResolveBossEncounterOrderIndex and ns.ResolveBossEncounterOrderIndex(dataEntry, stepIndex)
    local stepName = stripUiEscapes(translate(step.name) or step.id or "?")
    local rawTip = translate(step.tip) or ""
    local tipText = stripUiEscapes((ns.FirstSentence and ns.FirstSentence(rawTip)) or rawTip)
    local prefix = string_format("[%s] %s%s", title, bossNum and (bossNum .. " ") or "", stepName)
    local suffix = " (" .. warnText .. ")"
    local msg
    if tipText ~= "" then
        local budget = HUD_ANNOUNCE_MAX_BYTES - #prefix - 2 - #suffix
        if budget >= 12 then
            if #tipText > budget then
                tipText = utf8TruncateBytes(tipText, budget - 3) .. "..."
            end
            msg = prefix .. ": " .. tipText .. suffix
        else
            msg = prefix .. suffix
        end
    else
        msg = prefix .. suffix
    end
    if #msg > HUD_ANNOUNCE_MAX_BYTES then
        msg = utf8TruncateBytes(msg, HUD_ANNOUNCE_MAX_BYTES - 3) .. "..."
    end
    local inInstanceGroup = LE_PARTY_CATEGORY_INSTANCE and type(IsInGroup) == "function"
        and ns.IsTruthySafeValue and ns.UnwrapSafeValue
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup, LE_PARTY_CATEGORY_INSTANCE))
    local inRaid = type(IsInRaid) == "function"
        and ns.IsTruthySafeValue and ns.UnwrapSafeValue
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInRaid))
    local inGroup = type(IsInGroup) == "function"
        and ns.IsTruthySafeValue and ns.UnwrapSafeValue
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup))
    local channel = inInstanceGroup and "INSTANCE_CHAT" or (inRaid and "RAID") or (inGroup and "PARTY") or nil
    if not channel then
        if ns.Print then ns.Print(msg) end
        return
    end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(send) == "function" then
        local isCallOk = pcall(send, msg, channel)
        if not isCallOk and ns.Print then ns.Print(msg) end
    elseif ns.Print then
        ns.Print(msg)
    end
end

function StepTrackerHUD.createStepDeltaBtn(parent, text, w, onClick)
    local buttonWidget = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    buttonWidget:SetSize(w, 16)
    if buttonWidget.SetBackdrop then
        buttonWidget:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets   = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        buttonWidget:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
        buttonWidget:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
    end
    local labelRegion = buttonWidget:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    labelRegion:SetPoint("CENTER")
    labelRegion:SetTextColor(0.929, 0.957, 0.969, 1.00)
    labelRegion:SetText(text or "")
    buttonWidget.label = labelRegion

    function buttonWidget:SetText(txt)
        labelRegion:SetText(txt or "")
        if ns.UIKit and ns.UIKit.SizeButtonToText then
            ns.UIKit:SizeButtonToText(buttonWidget, labelRegion, w, buttonWidget.maxW or w, 8)
        end
    end
    function buttonWidget:GetText() return labelRegion:GetText() end
    function buttonWidget:GetFontString() return labelRegion end
    buttonWidget:SetScript("OnEnter", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.18, 0.23, 0.29, 1.00)
            self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00)
        end
    end)
    buttonWidget:SetScript("OnLeave", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
            self:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        end
    end)
    buttonWidget:SetScript("OnMouseDown", function() labelRegion:SetPoint("CENTER", 1, -1) end)
    buttonWidget:SetScript("OnMouseUp", function() labelRegion:SetPoint("CENTER", 0, 0) end)
    buttonWidget:SetScript("OnClick", onClick)
    return buttonWidget
end

function StepTrackerHUD.createPrimaryWidget()
    hud = CreateFrame("Frame", "BayzUI_DungeonGuideHUD", UIParent, "BackdropTemplate")
    hud:SetSize(446, 52)
    if hud.SetBackdrop then
        hud:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        hud:SetBackdropColor(0.071, 0.094, 0.122, 0.92)
        hud:SetBackdropBorderColor(0.918, 0.514, 0.494, 0.85)
    end
    hud:SetFrameStrata("MEDIUM")
    hud:SetClampedToScreen(true)
    hud:SetMovable(true)
    hud:EnableMouse(true)
    hud:RegisterForDrag("LeftButton")
    hud:SetScript("OnDragStart", function(self) if not (ns.db and ns.db.locked) then self:StartMoving() end end)
    hud:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local anchorTarget, _, relativePoint, coordX, coordY = self:GetPoint(1)
        if ns.db then
            ns.db.frames = ns.db.frames or {}
            ns.db.frames.hud = { anchorTarget, relativePoint, coordX, coordY }
        end
    end)
    hud:SetScript("OnEnter", function(self)
        populateHudTooltip(self, false)
    end)
    hud:SetScript("OnLeave", GameTooltip_Hide or function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    hud:SetScript("OnHide", function(self)
        self._navElapsed = 0
    end)
    local coordPos = ns.db and ns.db.frames and ns.db.frames.hud
    if coordPos then hud:SetPoint(coordPos[1], UIParent, coordPos[2], coordPos[3], coordPos[4]) else hud:SetPoint("TOP", 0, -110) end

    -- Top row right buttons: [LFG] [Tell] [Map]
    hud.mapBtn = StepTrackerHUD.createStepDeltaBtn(hud, locText("BTN_MAP", "Map"), 40, function() if ns.ToggleMap then ns.ToggleMap() end end)
    hud.mapBtn:SetPoint("TOPRIGHT", -5, -4)
    hud.tellBtn = StepTrackerHUD.createStepDeltaBtn(hud, locText("BTN_ANNOUNCE", "Tell party"), 56, function() StepTrackerHUD.announceCurrentStep() end)
    hud.tellBtn:SetPoint("RIGHT", hud.mapBtn, "LEFT", -2, 0)
    hud.lfgBtn = StepTrackerHUD.createStepDeltaBtn(hud, locText("HUD_PARTY_SHORT", "LFG"), 36, function() openHudLfg(hud._dungeon) end)
    hud.lfgBtn:SetPoint("RIGHT", hud.tellBtn, "LEFT", -2, 0)
    hud.mapBtn.maxW, hud.tellBtn.maxW, hud.lfgBtn.maxW = 64, 88, 52
    attachHudTooltip(hud.lfgBtn, function() return locText("HUD_PARTY_TIP", "Open Group Finder for this dungeon") end)
    if ns.GetLocalizedEntryField then
        ns.GetLocalizedEntryField(hud.mapBtn, "BTN_MAP")
        ns.GetLocalizedEntryField(hud.tellBtn, "BTN_ANNOUNCE")
    end

    -- Top row left: [d/N] chip + dungeon name + [Q x/y] chip
    hud.progChip = makeChip(hud, 0.14, 0.18, 0.23, 0.85, 0.62, 0.24, 1.0, 0.85, 0.40)
    hud.progChip:SetPoint("TOPLEFT", 5, -4)
    hud.progChip:SetChip("0/0")

    hud.questChip = makeChip(hud, 0.10, 0.17, 0.22, 0.30, 0.62, 0.84, 0.68, 0.88, 1.0)
    hud.questChip:Hide()

    hud.head = hud:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hud.head:SetPoint("LEFT", hud.progChip, "RIGHT", 5, 0)
    hud.head:SetPoint("RIGHT", hud.lfgBtn, "LEFT", -5, 0)
    hud.head:SetJustifyH("LEFT")
    if hud.head.SetWordWrap then hud.head:SetWordWrap(false) end
    hud.line = hud.head

    -- Thin 2px progress bar dividing header and active step row
    hud.progBarBg = hud:CreateTexture(nil, "BACKGROUND", nil, 2)
    hud.progBarBg:SetPoint("TOPLEFT", 4, -23)
    hud.progBarBg:SetPoint("TOPRIGHT", -4, -23)
    hud.progBarBg:SetHeight(2)
    hud.progBarBg:SetColorTexture(0.04, 0.06, 0.08, 0.95)
    hud.progBarFill = hud:CreateTexture(nil, "ARTWORK", nil, 1)
    hud.progBarFill:SetPoint("TOPLEFT", hud.progBarBg, "TOPLEFT", 0, 0)
    hud.progBarFill:SetHeight(2)
    hud.progBarFill:SetWidth(1)
    hud.progBarFill:SetColorTexture(0.918, 0.514, 0.494, 0.95)

    -- Row 2 right: compact 1-click step actions [◀] [✓] [▶] [Door]
    hud.nextBtn = StepTrackerHUD.createStepDeltaBtn(hud, "▶", 20, function() stepHudDelta(1) end)
    hud.nextBtn:SetPoint("TOPRIGHT", -5, -28)
    hud.doneBtn = StepTrackerHUD.createStepDeltaBtn(hud, "✓", 22, function() toggleHudStepDone() end)
    hud.doneBtn:SetPoint("RIGHT", hud.nextBtn, "LEFT", -2, 0)
    hud.prevBtn = StepTrackerHUD.createStepDeltaBtn(hud, "◀", 20, function() stepHudDelta(-1) end)
    hud.prevBtn:SetPoint("RIGHT", hud.doneBtn, "LEFT", -2, 0)
    hud.entBtn = StepTrackerHUD.createStepDeltaBtn(hud, locText("HUD_ENTRANCE_SHORT", "Door"), 36, function()
        if ns.EntranceActive and ns.EntranceActive() then
            if ns.StopEntrance then ns.StopEntrance() end
        elseif ns.StartEntrance then
            ns.StartEntrance(hud._dungeon)
        end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end)
    hud.entBtn:SetPoint("RIGHT", hud.prevBtn, "LEFT", -2, 0)
    hud.entBtn.maxW = 54
    hud.entBtn:Hide()
    attachHudTooltip(hud.prevBtn, function() return locText("HUD_PREV_TIP", "Previous step") end)
    attachHudTooltip(hud.nextBtn, function() return locText("HUD_NEXT_TIP", "Next step") end)
    attachHudTooltip(hud.doneBtn, function() return locText("HUD_DONE_TIP", "Toggle current step done") end)
    attachHudTooltip(hud.entBtn, function() return locText("HUD_ENTRANCE_TIP", "Start or stop entrance arrow") end)

    -- Row 2 DONE_ALL 1-click action strip
    hud.doneBar = CreateFrame("Frame", nil, hud)
    hud.doneBar:SetPoint("TOPLEFT", 5, -28)
    hud.doneBar:SetPoint("TOPRIGHT", -5, -28)
    hud.doneBar:SetHeight(18)
    hud.doneBadge = makeChip(hud.doneBar, 0.09, 0.24, 0.16, 0.30, 0.80, 0.50, 0.48, 0.96, 0.66)
    hud.doneBadge:SetPoint("LEFT", 0, 0)
    hud.doneBadge:SetChip("✓ " .. locText("DONE_ALL", "Complete!"))
    hud.doneLfgBtn = StepTrackerHUD.createStepDeltaBtn(hud.doneBar, locText("HUD_DONE_LFG", "Find Group"), 64, function() openHudLfg(hud._dungeon) end)
    hud.doneLfgBtn:SetPoint("RIGHT", 0, 0)
    hud.doneLfgBtn.maxW = 92
    hud.doneResetBtn = StepTrackerHUD.createStepDeltaBtn(hud.doneBar, locText("HUD_DONE_RESET", "Reset"), 50, function()
        if hud._dungeon and ns.ResetProgress then ns.ResetProgress(hud._dungeon) end
        if ns.RefreshMap then ns.RefreshMap() end
        if ns.RefreshHUD then ns.RefreshHUD() end
    end)
    hud.doneResetBtn:SetPoint("RIGHT", hud.doneLfgBtn, "LEFT", -3, 0)
    hud.doneResetBtn.maxW = 72
    hud.doneSettleBtn = StepTrackerHUD.createStepDeltaBtn(hud.doneBar, locText("HUD_DONE_SETTLE", "Loot"), 46, function()
        if ns.ShowEarningsHistory then ns.ShowEarningsHistory() end
    end)
    hud.doneSettleBtn:SetPoint("RIGHT", hud.doneResetBtn, "LEFT", -3, 0)
    hud.doneSettleBtn.maxW = 68
    attachHudTooltip(hud.doneSettleBtn, function() return locText("HUD_DONE_SETTLE_TIP", "Open recent earnings history") end)
    attachHudTooltip(hud.doneResetBtn, function() return locText("HUD_DONE_RESET_TIP", "Reset progress for this dungeon") end)
    attachHudTooltip(hud.doneLfgBtn, function() return locText("HUD_PARTY_TIP", "Open Group Finder for this dungeon") end)
    hud.doneBar:Hide()

    hud.nav = hud:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hud.nav:SetPoint("RIGHT", hud.prevBtn, "LEFT", -6, 0)
    hud.nav:SetJustifyH("RIGHT")
    hud.nav:SetTextColor(0.56, 0.64, 0.70)
    if hud.nav.SetWordWrap then hud.nav:SetWordWrap(false) end
    hud.nav:Hide()

    hud.tip = hud:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hud.tip:SetJustifyH("LEFT")
    hud.tip:SetTextColor(0.85, 0.89, 0.92)
    if hud.tip.SetWordWrap then hud.tip:SetWordWrap(false) end
    hud._navShown = false
    hud._lastNavText = ""
    hud._navElapsed = 0
    hud._hasTip = false
    layoutTipAnchor(false)
end

function ns.GetHudFrame()
    return hud
end

function ns.RefreshHUD()
    local st = getUnitState()
    local dataEntry = st and st.current
    local mapFrame = ns.GetMapFrame and ns.GetMapFrame()
    local hideForMap = (ns.db and ns.db.hideHudWhenMapOpen ~= false)
        and (mapFrame ~= nil and mapFrame.IsShown and mapFrame:IsShown() == true)
    local show = ns.db and ns.db.hud and dataEntry ~= nil and not hideForMap
    if not show then
        if hud then
            if hud.SetScript then hud:SetScript("OnUpdate", nil) end
            hud._navElapsed = 0
            hud:Hide()
        end
        return
    end
    if not hud then StepTrackerHUD.createPrimaryWidget() end
    local done, grandTotal = ns.ComputeDungeonProgressCounts(dataEntry)
    local qDone, qTotal = countDungeonQuests(dataEntry)
    local dungeonName = translate(dataEntry.name) or ""
    local ratio = (grandTotal and grandTotal > 0) and math.max(0, math.min(1, done / grandTotal)) or 0
    local allDone = (grandTotal and grandTotal > 0 and done >= grandTotal)
    local index, formatLocalizedLabel
    if st.selected and (st.viewed == nil or st.viewed == dataEntry)
        and dataEntry.steps and dataEntry.steps[st.selected] then
        index, formatLocalizedLabel = st.selected, locText("TARGET", "대상")
    elseif st.targetStep and dataEntry.steps and dataEntry.steps[st.targetStep]
        and not ns.IsRouteStepCompleted(dataEntry, st.targetStep) then
        index, formatLocalizedLabel = st.targetStep, locText("TARGET", "대상")
    else
        index, formatLocalizedLabel = ns.ResolveNextIncompleteStep(dataEntry), locText("NEXT", "다음")
    end
    hud._dungeon = dataEntry
    hud.lfgBtn:SetText(locText("HUD_PARTY_SHORT", "LFG"))
    if hud.progChip then
        if allDone then
            hud.progChip:SetChip(string_format("%d/%d", done, grandTotal), 0.09, 0.24, 0.16, 0.30, 0.80, 0.50, 0.48, 0.96, 0.66)
        elseif done > 0 then
            hud.progChip:SetChip(string_format("%d/%d", done, grandTotal), 0.22, 0.17, 0.09, 0.88, 0.66, 0.26, 1.00, 0.88, 0.48)
        else
            hud.progChip:SetChip(string_format("%d/%d", done, grandTotal), 0.12, 0.16, 0.21, 0.34, 0.44, 0.54, 0.82, 0.88, 0.92)
        end
    end
    if hud.questChip then
        if qTotal > 0 then
            local qFmt = locText("HUD_QUEST_SHORT", "Q %d/%d")
            local qTxt = string_format(qFmt, qDone, qTotal)
            if qDone >= qTotal then
                hud.questChip:SetChip(qTxt, 0.09, 0.24, 0.16, 0.30, 0.80, 0.50, 0.48, 0.96, 0.66)
            else
                hud.questChip:SetChip(qTxt, 0.10, 0.17, 0.24, 0.32, 0.60, 0.86, 0.72, 0.88, 1.00)
            end
            hud.questChip:Show()
            layoutHeadRow(true)
        else
            hud.questChip:Hide()
            layoutHeadRow(false)
        end
    end
    hud.head:SetText("|cffffffff" .. dungeonName .. "|r")
    if hud.progBarFill then
        local maxW = math_max(1, (hud.GetWidth and hud:GetWidth() or 446) - 8)
        hud.progBarFill:SetWidth(math_max(ratio > 0 and 4 or 0.01, maxW * ratio))
        if allDone then
            hud.progBarFill:SetColorTexture(0.32, 0.86, 0.56, 0.96)
        else
            hud.progBarFill:SetColorTexture(0.918, 0.514, 0.494, 0.96)
        end
    end
    local showEnt = (not isPlayerInsideInstance()) or (ns.EntranceActive and ns.EntranceActive() == true)
    if index and dataEntry.steps and dataEntry.steps[index] then
        local step = dataEntry.steps[index]
        local stepTitle = ns.ResolveRouteStepDisplayTitle(dataEntry, index)
        local fullTip = translate(step.tip) or ""
        local shortTip = (ns.FirstSentence and ns.FirstSentence(fullTip)) or fullTip
        local row2Text = ("|cffffd100%s|r %s"):format(formatLocalizedLabel, stepTitle)
        if shortTip ~= "" then row2Text = row2Text .. " |cff8fa4b4· " .. shortTip .. "|r" end
        hud.tip:SetText(row2Text)
        hud.tip:Show()
        if hud.doneBar then hud.doneBar:Hide() end
        if hud.prevBtn then hud.prevBtn:Show() end
        if hud.doneBtn then
            local stepDone = ns.IsRouteStepCompleted and ns.IsRouteStepCompleted(dataEntry, index)
            hud.doneBtn:SetText(stepDone and "↩" or "✓")
            hud.doneBtn:Show()
        end
        if hud.nextBtn then hud.nextBtn:Show() end
        if hud.entBtn then
            hud.entBtn:SetText(locText("HUD_ENTRANCE_SHORT", "Door"))
            if showEnt then hud.entBtn:Show() else hud.entBtn:Hide() end
            if hud.entBtn.SetBackdropBorderColor then
                if ns.EntranceActive and ns.EntranceActive() then
                    hud.entBtn:SetBackdropBorderColor(0.24, 0.88, 0.80, 1.0)
                else
                    hud.entBtn:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.0)
                end
            end
        end
        hud._fullTitle = ("%s (%d/%d) — %s: %s"):format(dungeonName, done, grandTotal, formatLocalizedLabel, stepTitle)
        hud._fullTip = fullTip
        hud._step = step
        hud._stepIndex = index
        hud._hasTip = true
        StepTrackerHUD.applyNavSummary(resolveHudNavSummary(dataEntry, step, index))
        layoutTipAnchor(hud._navShown == true)
        hud:SetHeight(50)
        hud._navElapsed = 0
        if hud.SetScript then
            hud:SetScript("OnUpdate", onHudUpdate)
        end
    else
        local doneAll = locText("DONE_ALL", "던전 완료! 수고하셨습니다.")
        hud.tip:SetText("")
        hud.tip:Hide()
        if hud.prevBtn then hud.prevBtn:Hide() end
        if hud.doneBtn then hud.doneBtn:Hide() end
        if hud.nextBtn then hud.nextBtn:Hide() end
        if hud.entBtn then hud.entBtn:Hide() end
        if hud.doneBar then
            hud.doneBadge:SetChip("✓ " .. string_format("%d/%d", done, grandTotal) .. " " .. locText("BOSS_ACT_DONE", "Done"))
            hud.doneSettleBtn:SetText(locText("HUD_DONE_SETTLE", "Loot"))
            hud.doneResetBtn:SetText(locText("HUD_DONE_RESET", "Reset"))
            hud.doneLfgBtn:SetText(locText("HUD_DONE_LFG", "Find Group"))
            hud.doneBar:Show()
        end
        hud._fullTitle = ("%s (%d/%d)"):format(dungeonName, done, grandTotal)
        hud._fullTip = doneAll
        hud._step = nil
        hud._stepIndex = nil
        hud._hasTip = false
        StepTrackerHUD.applyNavSummary(nil)
        hud:SetHeight(50)
        hud._navElapsed = 0
        if hud.SetScript then
            hud:SetScript("OnUpdate", nil)
        end
    end
    hud:Show()
end
