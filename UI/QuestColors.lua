local _, ns = ...

-- One colour per quest: the bar in the quest list, the dots beside a boss and the quest spots all share it.
-- Only quests in the log that still need something, and the quest picked in the list, are marked.
local Colors = {}
ns.QuestColors = Colors

local W = ns.DungeonRouteWindow
local PALETTE = {
    { 1.00, 0.82, 0.10 }, { 0.25, 0.72, 1.00 }, { 1.00, 0.42, 0.36 }, { 0.36, 0.90, 0.40 },
    { 0.80, 0.50, 1.00 }, { 1.00, 0.58, 0.12 }, { 0.20, 0.92, 0.86 }, { 1.00, 0.48, 0.80 },
    { 0.72, 0.92, 0.20 }, { 0.52, 0.58, 1.00 }, { 0.86, 0.66, 0.46 }, { 0.94, 0.94, 0.94 },
}
Colors.PALETTE = PALETTE
local DOT, DOT_PICKED, DOT_GAP, MAX_DOTS = 5, 7, 1, 5
local SPREAD = 9
local cache, NONE = {}, {}

function Colors.Reset() cache.d = nil end

local function ready(id)
    return ns.IsTruthySafeValue(ns.UnwrapSafeValue(C_QuestLog and C_QuestLog.IsComplete, id))
end

local function placed(d, q)
    local spots = W.questSpotsFor(d, q.id)
    return (spots and #spots > 0) or W.locateQuestSteps(d, q.id) ~= nil
end

-- colours of the dungeon's quests; quests in the log never share one while there are colours left
local function build(d)
    local picked = ns.state.selectedQuest
    if cache.d == d and cache.picked == picked then return cache end
    cache.d, cache.picked, cache.color, cache.marked = d, picked, {}, {}
    local taken, rest, n = {}, {}, 0
    for _, q in ipairs(d.quests or {}) do
        if ns.IsRouteStepVisibleOnFloor(q) and placed(d, q) then
            n = n + 1
            local want = (n - 1) % #PALETTE + 1
            local status = W.resolveQuestStatus(q.id)
            if (status == "active" and not ready(q.id)) or q.id == picked then
                for i = 0, #PALETTE - 1 do
                    local slot = (want + i - 1) % #PALETTE + 1
                    if not taken[slot] then want = slot; break end
                end
                taken[want] = true
                cache.color[q.id] = PALETTE[want]
                cache.marked[#cache.marked + 1] = { q = q, status = status, color = PALETTE[want], picked = q.id == picked }
            end
        end
    end
    return cache
end

-- quests marked on the map: { q, status, color, picked }
function Colors.Marked(d)
    if not (d and W) then return {} end
    return build(d).marked
end

-- the colour of a marked quest, nil for the others
function Colors.Of(d, id)
    if not (d and id and W) then return nil end
    return build(d).color[id]
end

function Colors.Hex(color)
    return ("|cff%02x%02x%02x"):format(color[1] * 255 + 0.5, color[2] * 255 + 0.5, color[3] * 255 + 0.5)
end

-- marked quests that a route step belongs to
function Colors.OfStep(d, step)
    local marked = step and step.quests and Colors.Marked(d) or NONE
    if #marked == 0 then return NONE end
    local out = {}
    for _, mark in ipairs(marked) do
        for _, id in ipairs(step.quests) do
            if id == mark.q.id then out[#out + 1] = mark; break end
        end
    end
    return out
end

-- quest spots to draw, the picked quest last so that it lies on top; spots on one place are spread sideways
function Colors.Spots(d)
    local out, at = {}, {}
    local function add(mark)
        local goals = W.questSpotsFor(d, mark.q.id)
        if not goals then return end
        if mark.picked then
            local focused = W.focusedQuestSpot(d, mark.q.id)
            for _, spot in ipairs(goals) do
                if W.showQuestSpot(spot, mark.q.id) then
                    out[#out + 1] = { q = mark.q, spot = spot, color = mark.color, picked = true,
                                      alpha = (not focused or focused == spot) and 1 or 0.5 }
                end
            end
        else
            for _, row in ipairs(W.questGoalRows(d, mark.q, mark.status)) do
                if row.state ~= "done" then
                    out[#out + 1] = { q = mark.q, spot = row.spot, color = mark.color, alpha = 0.85 }
                end
            end
        end
    end
    local marked = Colors.Marked(d)
    for _, mark in ipairs(marked) do if not mark.picked then add(mark) end end
    for _, mark in ipairs(marked) do if mark.picked then add(mark) end end
    for i = #out, 1, -1 do
        local spot = out[i].spot
        local key = spot.pos and ("%s:%d:%d"):format(tostring(spot.page), spot.pos[1] / 6, spot.pos[2] / 6) or i
        out[i].shift = (at[key] or 0) * SPREAD
        at[key] = (at[key] or 0) + 1
    end
    return out
end

-- colour, size and strength of one quest spot pin
function Colors.PaintPin(pin, entry)
    local c = entry.color
    pin.ring:SetVertexColor(c[1], c[2], c[3], 0.95)
    pin.ring:SetAlpha(entry.alpha)
    pin:SetScale(entry.picked and 1 or 0.8)
end

local function dot(owner, i)
    owner.questDots = owner.questDots or {}
    local pair = owner.questDots[i]
    if pair then return pair end
    pair = { back = W.applyCircularMask(owner, "OVERLAY", DOT + 2, 5), core = W.applyCircularMask(owner, "OVERLAY", DOT, 6) }
    pair.back:SetVertexColor(0, 0, 0, 0.85)
    owner.questDots[i] = pair
    return pair
end

-- a column of dots at the left of a boss marker, one for each marked quest that needs it
function Colors.Dots(owner, d, step, done)
    local marks = done and NONE or Colors.OfStep(d, step)
    local n = math.min(#marks, MAX_DOTS)
    local y = (n - 1) * (DOT + 2 + DOT_GAP) / 2
    for i = 1, n do
        local pair, mark = dot(owner, i), marks[i]
        local size = mark.picked and DOT_PICKED or DOT
        pair.back:SetSize(size + 2, size + 2)
        pair.core:SetSize(size, size)
        for _, texture in ipairs({ pair.back, pair.core }) do
            texture:ClearAllPoints()
            texture:SetPoint("CENTER", owner, "LEFT", -3, y - (i - 1) * (DOT + 2 + DOT_GAP))
            texture:Show()
        end
        pair.core:SetVertexColor(mark.color[1], mark.color[2], mark.color[3], 1)
    end
    for i = n + 1, #(owner.questDots or {}) do
        owner.questDots[i].back:Hide()
        owner.questDots[i].core:Hide()
    end
end

function Colors.TooltipLines(d, step)
    for _, mark in ipairs(Colors.OfStep(d, step)) do
        GameTooltip:AddLine("! " .. ns.QuestTitle(mark.q), mark.color[1], mark.color[2], mark.color[3])
    end
end

-- colour bar at the left edge of a quest row
function Colors.Bar(row, color)
    if not row.questBar then
        if not color then return end
        row.questBar = row:CreateTexture(nil, "ARTWORK")
        row.questBar:SetPoint("TOPLEFT", 0, 0)
        row.questBar:SetPoint("BOTTOMLEFT", 0, 4)
        row.questBar:SetWidth(3)
    end
    row.questBar:SetShown(color ~= nil)
    if color then row.questBar:SetColorTexture(color[1], color[2], color[3], 1) end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "PLAYER_ENTERING_WORLD" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", Colors.Reset)
