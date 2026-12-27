--===========================================================================
-- BayzUI - Dungeon Guide
-- UI/TacticScene.lua : moving boss tactics on the Raid Tactical Board.
--   Everything on the stage follows from the scene data and one time value, so the
--   film can be paused and entered at any chapter. No image files: circles, lines, text.
--===========================================================================
local _, ns = ...
local L = ns.L

local Scene = {}
ns.TacticScene = Scene

local YARDS = 100 -- yards across the canvas between its paddings, unless the scene says otherwise

local FX = {
    safe   = { 0.22, 0.86, 0.52 },
    danger = { 0.98, 0.30, 0.22 },
    web    = { 0.86, 0.88, 0.92 },
    poison = { 0.62, 0.80, 0.20 },
    shadow = { 0.66, 0.36, 0.94 },
    storm  = { 0.45, 0.80, 1.00 },
    dream  = { 0.34, 0.92, 0.62 },
    ghost  = { 0.62, 0.52, 1.00 },
    shot   = { 1.00, 0.86, 0.36 },
    pool   = { 0.36, 0.86, 0.20 },
    heal   = { 0.36, 0.96, 0.30 },
    fire   = { 1.00, 0.46, 0.12 },
    frost  = { 0.52, 0.86, 1.00 },
    floor  = { 0.56, 0.68, 0.76 },
}
local UNIT = {
    B = { size = 24, fill = { 0.86, 0.16, 0.16 }, rim = { 1.00, 0.82, 0.28 } },
    T = { size = 15, fill = { 0.18, 0.50, 0.88 }, rim = { 0.80, 0.92, 1.00 } },
    H = { size = 11, fill = { 0.20, 0.78, 0.44 }, rim = { 0.04, 0.12, 0.08 } },
    M = { size = 11, fill = { 0.95, 0.46, 0.24 }, rim = { 0.16, 0.06, 0.02 } },
    R = { size = 11, fill = { 0.96, 0.80, 0.32 }, rim = { 0.16, 0.12, 0.02 } },
    G = { size = 14, fill = { 0.50, 0.38, 0.96 }, rim = { 0.88, 0.82, 1.00 } },
    A = { size = 12, fill = { 0.72, 0.22, 0.30 }, rim = { 1.00, 0.70, 0.60 } }, -- small enemies
    C = { size = 20, fill = { 0.46, 0.32, 0.18 }, rim = { 0.46, 0.96, 0.56 } }, -- a companion of the raid
    W = { size = 16, fill = { 0.62, 0.86, 0.96 }, rim = { 1.00, 1.00, 1.00 } }, -- a whirlwind
}
-- colour of the boss in each form
local FORM = {
    [1268815] = { 0.46, 0.50, 0.58 },
    [1268774] = { 0.42, 0.22, 0.62 },
    [1268826] = { 0.16, 0.48, 0.74 },
    [1269150] = { 0.26, 0.56, 0.18 },
}
-- bosses that stand side by side: B, B2, B3, B4
local BOSS = { B2 = { 0.24, 0.46, 0.82 }, B3 = { 0.56, 0.28, 0.80 }, B4 = { 0.80, 0.52, 0.10 } }

function Scene.Get(dungeonKey, stepId)
    local raid = dungeonKey and ns.TacticScenes and ns.TacticScenes.raids[dungeonKey]
    return raid and stepId and raid[stepId] or nil
end

local function localized(v)
    return (ns.GetLocalizedText and ns.GetLocalizedText(v)) or (type(v) == "table" and (v.en or v.ko)) or ""
end

-- The client's own name of a spell, else the built-in one.
function Scene.SpellName(id)
    local name
    if C_Spell and type(C_Spell.GetSpellName) == "function" then
        local ok, value = pcall(C_Spell.GetSpellName, id)
        if ok and (not ns.IsReadableValue or ns.IsReadableValue(value)) and type(value) == "string" and value ~= "" then
            name = value
        end
    end
    return name or localized(ns.TacticScenes.spells[id])
end

-- A text of the scene; {1269632} in it becomes the name of that spell.
function Scene.Text(v)
    return (localized(v):gsub("{(%d+)}", function(id) return Scene.SpellName(tonumber(id)) end))
end

function Scene.ChapterAt(scene, t)
    local found = 1
    for i, chapter in ipairs(scene.chapters) do
        if chapter.at <= t then found = i end
    end
    return found
end

function Scene.ChapterEnd(scene, index)
    local following = scene.chapters[index + 1]
    return following and following.at or scene.dur
end

function Scene.Health(scene, t)
    local index = Scene.ChapterAt(scene, t)
    local chapter = scene.chapters[index]
    if not chapter.hp0 then return nil end
    local stop = Scene.ChapterEnd(scene, index)
    -- the last chapter ends with the boss: his bar is empty when he falls
    if not scene.chapters[index + 1] and scene.life.B then stop = scene.life.B[2] end
    local part = math.min(1, (t - chapter.at) / math.max(0.1, stop - chapter.at))
    return chapter.hp0 + (chapter.hp1 - chapter.hp0) * part
end

-- Where a figure is, in yards from the middle of the room; nil while it is not there.
function Scene.Place(scene, unit, t)
    local way, life = scene.ways[unit], scene.life[unit]
    if not way or (life and (t < life[1] or t >= life[2])) then return nil end
    local n = #way
    if t >= way[n - 2] then return way[n - 1], way[n] end
    for i = 1, n - 3, 3 do
        local t0, t1 = way[i], way[i + 3]
        if t < t1 then
            local part = math.max(0, (t - t0) / (t1 - t0))
            part = part * part * (3 - 2 * part)
            return way[i + 1] + (way[i + 4] - way[i + 1]) * part, way[i + 2] + (way[i + 5] - way[i + 2]) * part
        end
    end
end

-- Stage -------------------------------------------------------------------------------

local function newCircle(parent, layer, sub)
    local W = ns.DungeonRouteWindow
    if W and W.applyCircularMask then return W.applyCircularMask(parent, layer, 16, sub) end
    local tex = parent:CreateTexture(nil, layer, nil, sub)
    tex:SetColorTexture(1, 1, 1, 1)
    return tex
end

local function stageOf(canvas)
    local stage = rawget(canvas, "_scene")
    if type(stage) == "table" then return stage end
    stage = CreateFrame("Frame", nil, canvas)
    stage:SetAllPoints(canvas)
    stage:SetFrameLevel((canvas:GetFrameLevel() or 1) + 3)
    stage.units, stage.circles, stage.lines = {}, {}, {}

    local function bar(y, height, r, g, b)
        local back = stage:CreateTexture(nil, "ARTWORK", nil, 1)
        back:SetPoint("TOPLEFT", 28, y)
        back:SetPoint("TOPRIGHT", -28, y)
        back:SetHeight(height)
        back:SetColorTexture(0.05, 0.06, 0.08, 0.92)
        local fill = stage:CreateTexture(nil, "ARTWORK", nil, 2)
        fill:SetPoint("TOPLEFT", back, "TOPLEFT", 0, 0)
        fill:SetHeight(height)
        fill:SetColorTexture(r, g, b, 0.95)
        local text = stage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("CENTER", back, "CENTER", 0, 0)
        return back, fill, text
    end
    stage.hpBack, stage.hpFill, stage.hpText = bar(-4, 14, 0.66, 0.15, 0.15)
    stage.castBack, stage.castFill, stage.castText = bar(-20, 13, 0.72, 0.50, 0.12)
    stage.marks = {}
    canvas._scene = stage
    return stage
end

local function unitOf(stage, name)
    local u = stage.units[name]
    if u then return u end
    local look = UNIT[name:sub(1, 1)]
    local sub = name == "B" and 3 or 5
    u = { rim = newCircle(stage, "ARTWORK", sub), fill = newCircle(stage, "ARTWORK", sub + 1), look = look }
    u.rim:SetSize(look.size, look.size)
    u.fill:SetSize(look.size - 3, look.size - 3)
    u.rim:SetVertexColor(look.rim[1], look.rim[2], look.rim[3], 1)
    u.fill:SetVertexColor(look.fill[1], look.fill[2], look.fill[3], 1)
    u.fill:ClearAllPoints()
    u.fill:SetPoint("CENTER", u.rim, "CENTER", 0, 0)
    local kind = name:sub(1, 1)
    if kind == "T" or kind == "B" then
        u.tag = stage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        u.tag:SetPoint("CENTER", u.rim, "CENTER", 0, 0)
        u.tag:SetText(kind == "T" and name:sub(2) or "")
    end
    stage.units[name] = u
    return u
end

local function showUnit(u, shown)
    if u.shown == shown then return end
    u.shown = shown
    u.rim:SetShown(shown)
    u.fill:SetShown(shown)
    if u.tag then u.tag:SetShown(shown) end
end

function Scene.Hide(canvas)
    local stage = canvas and rawget(canvas, "_scene")
    if type(stage) == "table" then stage:Hide() end
end

-- Draws the moment t. Returns how many figures and effects are on the stage.
function Scene.Render(canvas, scene, t)
    local stage = stageOf(canvas)
    stage:Show()
    local width, height = canvas:GetWidth(), canvas:GetHeight()
    local pad = 12 * math.min(width, height) / 296
    local yard = (math.min(width, height) - pad * 2) / (scene.yards or YARDS)
    local midX, midY = width / 2, height / 2
    local nCircles, nLines, count = 0, 0, 0

    local function circle(x, y, radius, c, alpha)
        nCircles = nCircles + 1
        local tex = stage.circles[nCircles]
        if not tex then
            tex = newCircle(stage, "BORDER", 1)
            stage.circles[nCircles] = tex
        end
        local size = math.max(2, radius * 2 * yard)
        tex:SetSize(size, size)
        tex:SetVertexColor(c[1], c[2], c[3], alpha)
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", canvas, "TOPLEFT", midX + x * yard, -(midY + y * yard))
        tex:Show()
    end
    local function line(x0, y0, x1, y1, thick, c, alpha)
        if (x1 - x0) ^ 2 + (y1 - y0) ^ 2 < 0.01 then return end
        nLines = nLines + 1
        local ln = stage.lines[nLines]
        if not ln then
            ln = stage:CreateLine(nil, "ARTWORK")
            if ln.SetDrawLayer then ln:SetDrawLayer("ARTWORK", 2) end
            stage.lines[nLines] = ln
        end
        ln:SetThickness(thick)
        ln:SetColorTexture(c[1], c[2], c[3], alpha)
        ln:SetStartPoint("TOPLEFT", canvas, midX + x0 * yard, -(midY + y0 * yard))
        ln:SetEndPoint("TOPLEFT", canvas, midX + x1 * yard, -(midY + y1 * yard))
        ln:Show()
    end

    for _, e in ipairs(scene.fx) do
        if t >= e.a and t < e.b then
            count = count + 1
            local c = FX[e.c] or FX.danger
            local part = (t - e.a) / (e.b - e.a)
            local x, y = e.x, e.y
            if e.on then x, y = Scene.Place(scene, e.on, t) end
            if e.k == "beam" then
                local x0, y0 = Scene.Place(scene, e.src, t)
                local x1, y1 = Scene.Place(scene, e.dst, t)
                if x0 and x1 then line(x0, y0, x1, y1, 2, c, 0.92) end
            elseif e.k == "way" then
                local tipX, tipY = e.x + (e.x2 - e.x) * math.min(1, part * 1.6), e.y + (e.y2 - e.y) * math.min(1, part * 1.6)
                line(e.x, e.y, tipX, tipY, 3, c, 0.95)
                local length = math.sqrt((e.x2 - e.x) ^ 2 + (e.y2 - e.y) ^ 2)
                local ux, uy = (e.x2 - e.x) / length, (e.y2 - e.y) / length
                line(tipX, tipY, tipX - ux * 3 - uy * 2, tipY - uy * 3 + ux * 2, 3, c, 0.95)
                line(tipX, tipY, tipX - ux * 3 + uy * 2, tipY - uy * 3 - ux * 2, 3, c, 0.95)
            elseif e.k == "lane" then
                line(e.x, e.y, e.x2, e.y2, e.r * 2 * yard, c, 0.26)
            elseif e.k == "cone" and x then
                -- a fan of lines: the edges are strong, the inside is faint
                local n = math.max(6, math.floor(e.half / 3))
                for i = -n, n do
                    local a = math.rad(e.dir + e.half * i / n)
                    local edge = i == -n or i == n
                    line(x, y, x + math.cos(a) * e.r, y + math.sin(a) * e.r, edge and 2 or 4, c, edge and 0.9 or 0.2)
                end
            elseif e.k == "pulse" then
                local beat = ((t - e.a) % e.every) / e.every
                circle(x or 0, y or 0, e.r * (0.3 + 0.7 * beat), c, 0.13 * (1 - beat))
            elseif x and e.k == "burst" then
                circle(x, y, e.r * (0.25 + 0.75 * part), c, 0.55 * (1 - part))
            elseif x then
                local soft = math.min(1, (t - e.a) / 0.3, (e.b - t) / 0.3)
                circle(x, y, e.r, c, (e.r > 5 and 0.26 or 0.62) * soft)
                if e.r > 5 then circle(x, y, e.r * (0.85 + 0.1 * math.sin(t * 4)), c, 0.12 * soft) end
            end
        end
    end
    for i = nCircles + 1, #stage.circles do stage.circles[i]:Hide() end
    for i = nLines + 1, #stage.lines do stage.lines[i]:Hide() end

    for name, u in pairs(stage.units) do
        if not scene.ways[name] then showUnit(u, false) end
    end
    local newScene = stage.scene ~= scene
    stage.scene = scene
    for name in pairs(scene.ways) do
        local u = unitOf(stage, name)
        if newScene and name:sub(1, 1) == "B" then
            -- several bosses carry the numbers that the texts use
            local i = tonumber(name:sub(2)) or 1
            u.tag:SetText(scene.bosses and scene.bosses[i] or "")
            local own = BOSS["B" .. ((i - 1) % 3 + 1)]
            if i == 4 and #(scene.bosses or {}) == 4 then own = BOSS.B4 end
            own = own or UNIT.B.fill
            u.fill:SetVertexColor(own[1], own[2], own[3], 1)
        end
        local x, y = Scene.Place(scene, name, t)
        showUnit(u, x ~= nil)
        if x then
            count = count + 1
            if u.x ~= x or u.y ~= y or u.yard ~= yard then
                u.x, u.y, u.yard = x, y, yard
                u.rim:ClearAllPoints()
                u.rim:SetPoint("CENTER", canvas, "TOPLEFT", midX + x * yard, -(midY + y * yard))
            end
        end
    end

    local chapter = scene.chapters[Scene.ChapterAt(scene, t)]
    local boss = stage.units.B
    local c = FORM[chapter.form] or UNIT.B.fill
    boss.fill:SetVertexColor(c[1], c[2], c[3], 1)

    local barWidth = math.max(20, width - 56)
    local health = Scene.Health(scene, t)
    stage.hpBack:SetShown(health ~= nil)
    stage.hpText:SetShown(health ~= nil)
    stage.hpFill:SetShown(health ~= nil and health > 0)
    stage.hpFill:SetWidth(math.max(0.5, barWidth * (health or 0) / 100))
    local percentNow = math.ceil(health or 0)
    if stage.shownHealth ~= percentNow or stage.shownForm ~= chapter.form then
        stage.shownHealth, stage.shownForm = percentNow, chapter.form
        local label = ("%d%%"):format(percentNow)
        if chapter.form then label = Scene.SpellName(chapter.form) .. " · " .. label end
        stage.hpText:SetText(label)
    end
    for i, percent in ipairs(scene.marks) do
        local mark = stage.marks[i]
        if not mark then
            mark = stage:CreateTexture(nil, "ARTWORK", nil, 4)
            mark:SetColorTexture(1, 0.86, 0.40, 0.95)
            mark:SetSize(2, 4) -- low, so that it does not cut the text
            stage.marks[i] = mark
        end
        mark:ClearAllPoints()
        mark:SetPoint("BOTTOM", stage.hpBack, "BOTTOMLEFT", barWidth * percent / 100, 0)
        mark:SetShown(health ~= nil)
    end
    for i = #scene.marks + 1, #stage.marks do stage.marks[i]:Hide() end

    local cast
    for _, entry in ipairs(chapter.cast or {}) do
        if t >= entry[1] and t < entry[2] then cast = entry end
    end
    stage.castBack:SetShown(cast ~= nil)
    stage.castFill:SetShown(cast ~= nil)
    stage.castText:SetShown(cast ~= nil)
    if cast then
        stage.castFill:SetWidth(math.max(0.5, barWidth * (t - cast[1]) / (cast[2] - cast[1])))
        stage.castText:SetText(Scene.SpellName(cast[3]))
    end
    return count
end

-- Time bar: one piece for each chapter, a click enters it. ------------------------------

function Scene.CreateTimeline(parent, onSeek)
    local bar = CreateFrame("Frame", nil, parent)
    bar.pieces = {}
    function bar:Setup(scene)
        self.scene = scene
        local total = self:GetWidth() - (#scene.chapters - 1) * 2
        local x = 0
        for i, chapter in ipairs(scene.chapters) do
            local piece = self.pieces[i]
            if not piece then
                piece = CreateFrame("Button", nil, self)
                piece.back = piece:CreateTexture(nil, "BACKGROUND")
                piece.back:SetPoint("TOPLEFT", 0, -6)
                piece.back:SetPoint("BOTTOMRIGHT", 0, 6)
                piece.fill = piece:CreateTexture(nil, "ARTWORK")
                piece.fill:SetPoint("TOPLEFT", 0, -6)
                piece.fill:SetPoint("BOTTOMLEFT", 0, 6)
                piece.fill:SetColorTexture(1, 0.80, 0.30, 1)
                piece:SetScript("OnClick", function() onSeek(self.scene.chapters[i].at) end)
                piece:SetScript("OnEnter", function(button)
                    button.back:SetColorTexture(0.46, 0.56, 0.66, 1)
                    GameTooltip:SetOwner(button, "ANCHOR_TOP")
                    GameTooltip:SetText(Scene.Text(self.scene.chapters[i].title), 1, 0.92, 0.55, 1, true)
                    GameTooltip:AddLine(L.TACTIC_SCENE_SEEK or "Click: play from here", 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                piece:SetScript("OnLeave", function(button)
                    button.back:SetColorTexture(0.24, 0.31, 0.38, 1)
                    GameTooltip:Hide()
                end)
                piece.back:SetColorTexture(0.24, 0.31, 0.38, 1)
                self.pieces[i] = piece
            end
            local wide = total * (Scene.ChapterEnd(scene, i) - chapter.at) / scene.dur
            piece.wide = wide
            piece:SetSize(wide, self:GetHeight())
            piece:ClearAllPoints()
            piece:SetPoint("LEFT", self, "LEFT", x, 0)
            piece:Show()
            x = x + wide + 2
        end
        for i = #scene.chapters + 1, #self.pieces do self.pieces[i]:Hide() end
    end
    function bar:SetTime(t)
        for i, chapter in ipairs(self.scene.chapters) do
            local part = (t - chapter.at) / (Scene.ChapterEnd(self.scene, i) - chapter.at)
            local piece = self.pieces[i]
            piece.fill:SetShown(part > 0)
            if part > 0 then piece.fill:SetWidth(math.max(0.5, piece.wide * math.min(1, part))) end
        end
    end
    return bar
end
