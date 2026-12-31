--===========================================================================
-- BayzUI - Dungeon Guide
-- UI/RaidTacticsView.lua : Interactive vector Raid Tactic Diagram & Phase
--   Tank/Healer/DPS Role Summary Board + Embedded Boss Card View
--   Zero extra texture assets: drawn purely with WoW Texture/Line/Mask/Text.
--===========================================================================
local _, ns = ...
local L = ns.L

local RTV = {}
ns.RaidTacticsView = RTV

local BOARD_W, BOARD_H = 604, 474
local CANVAS_SZ = 296
local PAD = 12
local RIGHT_X = PAD + CANVAS_SZ + 14
local RIGHT_W = BOARD_W - RIGHT_X - PAD
local SHARE_MAX_BYTES = 250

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

local ARROW_COLORS = {
    cyan   = { 0.20, 0.90, 0.92, 0.94 },
    red    = { 0.96, 0.28, 0.24, 0.92 },
    amber  = { 1.00, 0.72, 0.20, 0.94 },
    green  = { 0.30, 0.92, 0.56, 0.94 },
    violet = { 0.78, 0.48, 1.00, 0.94 },
}

local MARKER_STYLE = {
    boss   = { bg = { 0.86, 0.16, 0.16, 0.96 }, rim = { 1.00, 0.82, 0.28, 1.00 }, sz = 24 },
    boss2  = { bg = { 0.88, 0.38, 0.14, 0.96 }, rim = { 1.00, 0.82, 0.28, 1.00 }, sz = 22 },
    tank   = { bg = { 0.16, 0.48, 0.84, 0.96 }, rim = { 0.62, 0.86, 1.00, 1.00 }, sz = 20 },
    healer = { bg = { 0.14, 0.66, 0.38, 0.96 }, rim = { 0.68, 1.00, 0.80, 1.00 }, sz = 20 },
    raid   = { bg = { 0.12, 0.62, 0.58, 0.94 }, rim = { 0.56, 0.98, 0.92, 1.00 }, sz = 20 },
    add    = { bg = { 0.54, 0.24, 0.84, 0.94 }, rim = { 0.86, 0.66, 1.00, 1.00 }, sz = 19 },
    soak   = { bg = { 0.10, 0.58, 0.72, 0.94 }, rim = { 0.44, 0.96, 1.00, 1.00 }, sz = 20 },
    portal = { bg = { 0.64, 0.22, 0.86, 0.96 }, rim = { 0.94, 0.72, 1.00, 1.00 }, sz = 21 },
}

local ROLE_ACCENTS = {
    tank   = { 0.31, 0.64, 0.97 },
    healer = { 0.22, 0.85, 0.49 },
    dps    = { 0.95, 0.42, 0.30 },
}

local board
local state = { key = nil, stepId = nil, phaseIdx = 1, lastShareAt = 0, animPlaying = true, animPhase = 0, scene = false, sceneTime = 0, scenePlaying = true }
local cardPhaseIdx = {}

local function tText(v)
    if type(v) == "table" then
        return (ns.GetLocalizedText and ns.GetLocalizedText(v)) or v.ko or v.en or ""
    end
    return tostring(v or "")
end

local function makeCircleTex(parent, layer, size, sub)
    local W = ns.DungeonRouteWindow
    if W and W.applyCircularMask then
        return W.applyCircularMask(parent, layer, size, sub)
    end
    local tex = parent:CreateTexture(nil, layer, nil, sub)
    tex:SetSize(size, size)
    tex:SetColorTexture(1, 1, 1, 1)
    return tex
end

local function ensurePool(canvas)
    local p = rawget(canvas, "_rtPool")
    if type(p) == "table" then return p end
    local pool = {
        rects = {}, nRects = 0,
        circles = {}, nCircles = 0,
        lines = {}, nLines = 0,
        pins = {}, nPins = 0,
        animDots = {}, nAnimDots = 0,
    }
    canvas._rtPool = pool
    return pool
end

local function acquireRect(canvas, pool, layer, sub)
    pool.nRects = pool.nRects + 1
    local t = pool.rects[pool.nRects]
    if not t then
        t = canvas:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
        pool.rects[pool.nRects] = t
    elseif t.SetDrawLayer then
        t:SetDrawLayer(layer or "BACKGROUND", sub or 0)
    end
    return t
end

local function acquireCircle(canvas, pool, layer, sub)
    pool.nCircles = pool.nCircles + 1
    local t = pool.circles[pool.nCircles]
    if not t then
        t = makeCircleTex(canvas, layer or "ARTWORK", 16, sub or 0)
        pool.circles[pool.nCircles] = t
    elseif t.SetDrawLayer then
        t:SetDrawLayer(layer or "ARTWORK", sub or 0)
    end
    return t
end

local function acquireLine(canvas, pool, layer, sub)
    pool.nLines = pool.nLines + 1
    local ln = pool.lines[pool.nLines]
    if not ln then
        ln = canvas:CreateLine(nil, layer or "ARTWORK")
        pool.lines[pool.nLines] = ln
    end
    if ln.SetDrawLayer then ln:SetDrawLayer(layer or "ARTWORK", sub or 2) end
    return ln
end

local function putLine(canvas, pool, x0, y0, x1, y1, width, col, alpha, sub)
    local ln = acquireLine(canvas, pool, "ARTWORK", sub or 2)
    ln:SetThickness(width)
    ln:SetColorTexture(col[1], col[2], col[3], alpha or col[4] or 0.9)
    ln:SetStartPoint("TOPLEFT", canvas, x0, -y0)
    ln:SetEndPoint("TOPLEFT", canvas, x1, -y1)
    ln:Show()
end

local function putDashed(canvas, pool, x0, y0, x1, y1, width, col, alpha, sub)
    local dx, dy = x1 - x0, y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then return end
    local ux, uy = dx / len, dy / len
    local pos = 0
    while pos < len do
        local se = math.min(len, pos + 6)
        putLine(canvas, pool, x0 + ux * pos, y0 + uy * pos, x0 + ux * se, y0 + uy * se, width, col, alpha, sub)
        pos = pos + 10
    end
end

local function putArrow(canvas, pool, x0, y0, x1, y1, col, dashed, scale)
    local dx, dy = x1 - x0, y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 4 then return end
    local w = math.max(1.6, 2.3 * scale)
    if dashed then
        putDashed(canvas, pool, x0, y0, x1, y1, w, col, col[4] or 0.92, 4)
    else
        putLine(canvas, pool, x0, y0, x1, y1, w, col, col[4] or 0.94, 4)
    end
    -- Arrowhead wings at (x1, y1)
    local ux, uy = dx / len, dy / len
    local head = math.max(6, 9 * scale)
    local wing = head * 0.55
    local bx, by = x1 - ux * head, y1 - uy * head
    local px, py = -uy * wing, ux * wing
    putLine(canvas, pool, x1, y1, bx + px, by + py, w, col, 0.98, 5)
    putLine(canvas, pool, x1, y1, bx - px, by - py, w, col, 0.98, 5)
end

local function drawPolygonOutline(canvas, pool, cx, cy, rx, ry, segs, col, width)
    local prevX, prevY
    for i = 0, segs do
        local a = (i / segs) * math.pi * 2
        local x = cx + math.cos(a) * rx
        local y = cy + math.sin(a) * ry
        if prevX then
            putLine(canvas, pool, prevX, prevY, x, y, width, col, col[4] or 0.75, 1)
        end
        prevX, prevY = x, y
    end
end

local function acquirePin(canvas, pool)
    pool.nPins = pool.nPins + 1
    local b = pool.pins[pool.nPins]
    if b then return b end
    b = CreateFrame("Button", nil, canvas)
    b:SetFrameLevel((canvas:GetFrameLevel() or 1) + 5)
    b.rim = makeCircleTex(b, "BACKGROUND", 22, 0)
    b.rim:SetPoint("CENTER")
    b.bg = makeCircleTex(b, "BORDER", 18, 1)
    b.bg:SetPoint("CENTER")
    b.tag = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.tag:SetPoint("CENTER", 0, 0)
    local face = b.tag.GetFont and b.tag:GetFont()
    if face then pcall(b.tag.SetFont, b.tag, face, 9, "OUTLINE") end
    b:SetScript("OnEnter", function(self)
        if not self._tip or self._tip == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self._tip, 1, 0.92, 0.55, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    pool.pins[pool.nPins] = b
    return b
end

function RTV.RenderDiagram(canvas, diagram, w, h, interactive)
    if not (canvas and diagram) then return end
    w = (w and w > 10) and w or (canvas.GetWidth and canvas:GetWidth()) or CANVAS_SZ
    h = (h and h > 10) and h or (canvas.GetHeight and canvas:GetHeight()) or CANVAS_SZ
    local pool = ensurePool(canvas)
    pool.nRects, pool.nCircles, pool.nLines, pool.nPins = 0, 0, 0, 0

    local sc = math.min(w, h) / 296
    local pad = 12 * sc
    local aw, ah = w - pad * 2, h - pad * 2
    local function px(nx) return pad + nx * aw end
    local function py(ny) return pad + ny * ah end
    local radBase = math.min(aw, ah)

    -- 1. Arena floor silhouette
    local arena = diagram.arena or "circle"
    local floorCol = { 0.13, 0.16, 0.20, 0.90 }
    local rimCol = { 0.36, 0.44, 0.54, 0.82 }
    if arena == "rect" then
        local r = acquireRect(canvas, pool, "BACKGROUND", 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", canvas, "TOPLEFT", px(0.08), -py(0.08))
        r:SetSize(aw * 0.84, ah * 0.84)
        r:SetColorTexture(floorCol[1], floorCol[2], floorCol[3], floorCol[4])
        r:Show()
        local x0, y0, x1, y1 = px(0.08), py(0.08), px(0.92), py(0.92)
        putLine(canvas, pool, x0, y0, x1, y0, 1.8, rimCol, 0.85, 1)
        putLine(canvas, pool, x1, y0, x1, y1, 1.8, rimCol, 0.85, 1)
        putLine(canvas, pool, x1, y1, x0, y1, 1.8, rimCol, 0.85, 1)
        putLine(canvas, pool, x0, y1, x0, y0, 1.8, rimCol, 0.85, 1)
    elseif arena == "cave_oval" then
        local c = acquireCircle(canvas, pool, "BACKGROUND", 1)
        c:ClearAllPoints()
        c:SetPoint("CENTER", canvas, "TOPLEFT", px(0.50), -py(0.50))
        c:SetSize(aw * 0.90, ah * 0.86)
        c:SetVertexColor(0.16, 0.13, 0.12, 0.92)
        c:Show()
        drawPolygonOutline(canvas, pool, px(0.50), py(0.50), aw * 0.45, ah * 0.43, 28, { 0.52, 0.38, 0.30, 0.85 }, 1.8)
    elseif arena == "cavern" then
        local c = acquireCircle(canvas, pool, "BACKGROUND", 1)
        c:ClearAllPoints()
        c:SetPoint("CENTER", canvas, "TOPLEFT", px(0.50), -py(0.50))
        c:SetSize(aw * 0.88, ah * 0.84)
        c:SetVertexColor(0.11, 0.16, 0.22, 0.92)
        c:Show()
        drawPolygonOutline(canvas, pool, px(0.50), py(0.50), aw * 0.44, ah * 0.42, 24, { 0.34, 0.52, 0.68, 0.85 }, 1.8)
    elseif arena == "bridge" then
        local r = acquireRect(canvas, pool, "BACKGROUND", 1)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", canvas, "TOPLEFT", px(0.06), -py(0.14))
        r:SetSize(aw * 0.88, ah * 0.72)
        r:SetColorTexture(0.12, 0.17, 0.15, 0.90)
        r:Show()
        local x0, y0, x1, y1 = px(0.06), py(0.14), px(0.94), py(0.86)
        putLine(canvas, pool, x0, y0, x1, y0, 1.8, { 0.34, 0.54, 0.42, 0.85 }, 0.85, 1)
        putLine(canvas, pool, x0, y1, x1, y1, 1.8, { 0.34, 0.54, 0.42, 0.85 }, 0.85, 1)
    else -- "circle"
        local c = acquireCircle(canvas, pool, "BACKGROUND", 1)
        c:ClearAllPoints()
        c:SetPoint("CENTER", canvas, "TOPLEFT", px(0.50), -py(0.50))
        c:SetSize(radBase * 0.88, radBase * 0.88)
        c:SetVertexColor(floorCol[1], floorCol[2], floorCol[3], floorCol[4])
        c:Show()
        drawPolygonOutline(canvas, pool, px(0.50), py(0.50), radBase * 0.44, radBase * 0.44, 30, rimCol, 1.8)
    end

    -- 2. Tactical zones (water, walls, safe zones, danger circles, lanes, frontal cones)
    for _, zn in ipairs(diagram.zones or {}) do
        if zn.kind == "wall" then
            local r = acquireRect(canvas, pool, "BORDER", 2)
            r:ClearAllPoints()
            r:SetPoint("CENTER", canvas, "TOPLEFT", px(zn.x), -py(zn.y))
            r:SetSize(math.max(4, (zn.w or 0.5) * aw), math.max(4, (zn.h or 0.06) * ah))
            r:SetColorTexture(0.46, 0.42, 0.36, 0.94)
            r:Show()
        elseif zn.kind == "water" then
            local c = acquireCircle(canvas, pool, "BORDER", 1)
            local d = (zn.r or 0.14) * radBase * 2
            c:ClearAllPoints()
            c:SetPoint("CENTER", canvas, "TOPLEFT", px(zn.x), -py(zn.y))
            c:SetSize(d, d)
            c:SetVertexColor(0.10, 0.36, 0.58, 0.52)
            c:Show()
        elseif zn.kind == "safe" then
            local c = acquireCircle(canvas, pool, "BORDER", 2)
            local d = (zn.r or 0.10) * radBase * 2
            c:ClearAllPoints()
            c:SetPoint("CENTER", canvas, "TOPLEFT", px(zn.x), -py(zn.y))
            c:SetSize(d, d)
            c:SetVertexColor(0.16, 0.78, 0.46, 0.24)
            c:Show()
            drawPolygonOutline(canvas, pool, px(zn.x), py(zn.y), d * 0.5, d * 0.5, 18, { 0.24, 0.90, 0.56, 0.78 }, 1.4)
        elseif zn.kind == "danger" then
            local c = acquireCircle(canvas, pool, "BORDER", 3)
            local d = (zn.r or 0.10) * radBase * 2
            c:ClearAllPoints()
            c:SetPoint("CENTER", canvas, "TOPLEFT", px(zn.x), -py(zn.y))
            c:SetSize(d, d)
            c:SetVertexColor(0.94, 0.22, 0.18, 0.28)
            c:Show()
            drawPolygonOutline(canvas, pool, px(zn.x), py(zn.y), d * 0.5, d * 0.5, 18, { 0.98, 0.32, 0.26, 0.82 }, 1.5)
        elseif zn.kind == "lane" then
            local x0, y0, x1, y1 = px(zn.x0), py(zn.y0), px(zn.x1), py(zn.y1)
            local lw = math.max(8, (zn.w or 0.14) * radBase)
            putLine(canvas, pool, x0, y0, x1, y1, lw, { 0.94, 0.24, 0.18 }, 0.26, 2)
            local dx, dy = x1 - x0, y1 - y0
            local len = math.sqrt(dx * dx + dy * dy)
            if len > 2 then
                local nx, ny = -dy / len * (lw * 0.5), dx / len * (lw * 0.5)
                putDashed(canvas, pool, x0 + nx, y0 + ny, x1 + nx, y1 + ny, 1.5, { 1.0, 0.42, 0.30 }, 0.85, 3)
                putDashed(canvas, pool, x0 - nx, y0 - ny, x1 - nx, y1 - ny, 1.5, { 1.0, 0.42, 0.30 }, 0.85, 3)
            end
        elseif zn.kind == "cone" then
            local ox, oy = px(zn.x), py(zn.y)
            local ang = math.rad(zn.angle or -90)
            local half = math.rad((zn.spread or 50) * 0.5)
            local clen = (zn.len or 0.22) * radBase
            local rays = 7
            local prevX, prevY
            for i = 0, rays do
                local a = ang - half + (i / rays) * (half * 2)
                local ex, ey = ox + math.cos(a) * clen, oy + math.sin(a) * clen
                putLine(canvas, pool, ox, oy, ex, ey, (i == 0 or i == rays) and 1.8 or 1.2,
                    { 0.98, 0.36, 0.20 }, (i == 0 or i == rays) and 0.88 or 0.28, 3)
                if prevX then
                    putLine(canvas, pool, prevX, prevY, ex, ey, 1.6, { 0.98, 0.36, 0.20 }, 0.85, 3)
                end
                prevX, prevY = ex, ey
            end
        end
    end

    -- 3. Movement / rotation / swap arrows
    for _, ar in ipairs(diagram.arrows or {}) do
        local col = ARROW_COLORS[ar.color or "cyan"] or ARROW_COLORS.cyan
        putArrow(canvas, pool, px(ar.x0), py(ar.y0), px(ar.x1), py(ar.y1), col, ar.dashed, sc)
    end

    -- 4. Tactical markers (hoverable when interactive)
    for _, mk in ipairs(diagram.markers or {}) do
        local pin = acquirePin(canvas, pool)
        local st = MARKER_STYLE[mk.kind] or MARKER_STYLE.raid
        local sz = math.max(14, math.floor(st.sz * math.max(0.76, sc) + 0.5))
        pin:SetSize(sz, sz)
        pin.rim:SetSize(sz, sz)
        pin.bg:SetSize(math.max(10, sz - 3), math.max(10, sz - 3))
        pin.rim:SetVertexColor(st.rim[1], st.rim[2], st.rim[3], st.rim[4])
        pin.bg:SetVertexColor(st.bg[1], st.bg[2], st.bg[3], st.bg[4])
        pin.tag:SetText(mk.tag or "")
        pin._tip = tText(mk.tip)
        pin:EnableMouse(interactive and true or false)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", canvas, "TOPLEFT", px(mk.x), -py(mk.y))
        pin:Show()
    end

    -- Hide unused pooled elements
    for i = pool.nRects + 1, #pool.rects do pool.rects[i]:Hide() end
    for i = pool.nCircles + 1, #pool.circles do pool.circles[i]:Hide() end
    for i = pool.nLines + 1, #pool.lines do pool.lines[i]:Hide() end
    for i = pool.nPins + 1, #pool.pins do pool.pins[i]:Hide() end
    pool.lastDiagram = diagram
    pool.lastW, pool.lastH = w, h
end

local function acquireAnimDot(canvas, pool)
    pool.nAnimDots = (pool.nAnimDots or 0) + 1
    local d = pool.animDots[pool.nAnimDots]
    if not d then
        d = makeCircleTex(canvas, "OVERLAY", 8, 5)
        pool.animDots[pool.nAnimDots] = d
    end
    return d
end

-- The moving tactic of the boss on the board while its tab is open.
local function activeScene()
    return state.scene and ns.TacticScene and ns.TacticScene.Get(state.key, state.stepId) or nil
end

local function isPlaying()
    if activeScene() then return state.scenePlaying end
    return state.animPlaying
end

local function hideAnimDots(canvas)
    local pool = canvas and rawget(canvas, "_rtPool")
    if type(pool) ~= "table" or type(pool.animDots) ~= "table" then return end
    for i = 1, #pool.animDots do pool.animDots[i]:Hide() end
    pool.nAnimDots = 0
end

local function viewChanged(reason)
    if ns.TacticDraw then ns.TacticDraw.ViewChanged(reason) end
end

-- What the board shows now, for drawing on it (UI/TacticDraw.lua).
function RTV.CurrentView()
    if not (board and state.key and state.stepId) then return nil end
    local scene = activeScene()
    return {
        key = state.key, stepId = state.stepId, film = scene ~= nil, open = board:IsShown(),
        index = scene and ns.TacticScene.ChapterAt(scene, state.sceneTime) or state.phaseIdx,
        time = scene and state.sceneTime or 0, playing = isPlaying() and true or false,
    }
end

-- The words beside the stage change only when a new chapter begins.
local function fillSceneText(scene, index)
    local chapter = scene.chapters[index]
    state.sceneChapter = index
    board.summary:SetText("|cffffd866" .. ns.TacticScene.Text(chapter.title) .. "|r\n" .. ns.TacticScene.Text(chapter.text))
    RTV.LayoutRoles({
        tank = ns.TacticScene.Text(chapter.tank), healer = ns.TacticScene.Text(chapter.healer), dps = ns.TacticScene.Text(chapter.dps),
    })
end

function RTV.StepScene(dt)
    local scene = board and activeScene()
    if not scene or board.timeline.scene ~= scene then return 0 end -- the board is not filled yet
    if state.scenePlaying then
        state.sceneTime = math.min(scene.dur, state.sceneTime + (dt or 0))
        if state.sceneTime >= scene.dur then RTV.SetAnimPlaying(false) end
    end
    local index = ns.TacticScene.ChapterAt(scene, state.sceneTime)
    if index ~= state.sceneChapter then
        fillSceneText(scene, index)
        viewChanged("step")
    end
    board.timeline:SetTime(state.sceneTime)
    return ns.TacticScene.Render(board.canvas, scene, state.sceneTime)
end

function RTV.SeekScene(t)
    state.sceneTime = t
    -- with the drawing tools open a chapter is entered to draw on it, so it stands still
    RTV.SetAnimPlaying(not (ns.TacticDraw and ns.TacticDraw.IsEditing()))
    RTV.StepScene(0)
    viewChanged("play")
end

function RTV.StepAnimation(dt)
    if not (board and board.canvas) then return 0 end
    if activeScene() then
        hideAnimDots(board.canvas)
        return RTV.StepScene(dt)
    end
    local pool = rawget(board.canvas, "_rtPool")
    local diagram = type(pool) == "table" and pool.lastDiagram or nil
    if not diagram then
        hideAnimDots(board.canvas)
        return 0
    end
    if not state.animPlaying then
        hideAnimDots(board.canvas)
        return 0
    end
    state.animPhase = ((state.animPhase or 0) + (dt or 0) * 0.42) % 1.0
    local ph = state.animPhase
    local cw = pool.lastW or CANVAS_SZ
    local ch = pool.lastH or CANVAS_SZ
    local sc = math.min(cw, ch) / 296
    local pad = 12 * sc
    local aw, ah = cw - pad * 2, ch - pad * 2
    local radBase = math.min(aw, ah)

    pool.nAnimDots = 0
    -- 1. Flowing movement dots along tactical arrows
    for _, ar in ipairs(diagram.arrows or {}) do
        local col = ARROW_COLORS[ar.color or "cyan"] or ARROW_COLORS.cyan
        local x0, y0 = pad + ar.x0 * aw, pad + ar.y0 * ah
        local x1, y1 = pad + ar.x1 * aw, pad + ar.y1 * ah
        for k = 0, 1 do
            local t = (ph + k * 0.5) % 1.0
            local fade = math.min(1, t * 4.5, (1 - t) * 4.5)
            local dot = acquireAnimDot(board.canvas, pool)
            dot:SetSize(7, 7)
            dot:SetVertexColor(
                math.min(1, col[1] + 0.25),
                math.min(1, col[2] + 0.25),
                math.min(1, col[3] + 0.25),
                fade * 0.96
            )
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", board.canvas, "TOPLEFT", x0 + (x1 - x0) * t, -(y0 + (y1 - y0) * t))
            dot:Show()
        end
    end

    -- 2. Pulsing danger / safe / lane / cone hazard animations
    for _, zn in ipairs(diagram.zones or {}) do
        if zn.kind == "danger" or zn.kind == "safe" then
            local baseD = (zn.r or 0.10) * radBase * 2
            local dsz = math.max(8, baseD * (0.35 + ph * 0.70))
            local dot = acquireAnimDot(board.canvas, pool)
            dot:SetSize(dsz, dsz)
            if zn.kind == "danger" then
                dot:SetVertexColor(1.0, 0.34, 0.24, (1 - ph) * 0.42)
            else
                dot:SetVertexColor(0.24, 0.96, 0.58, (1 - ph) * 0.32)
            end
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", board.canvas, "TOPLEFT", pad + zn.x * aw, -(pad + zn.y * ah))
            dot:Show()
        elseif zn.kind == "lane" then
            local x0, y0 = pad + zn.x0 * aw, pad + zn.y0 * ah
            local x1, y1 = pad + zn.x1 * aw, pad + zn.y1 * ah
            local lw = math.max(10, (zn.w or 0.14) * radBase * 0.85)
            local fade = math.min(1, ph * 4, (1 - ph) * 4)
            local dot = acquireAnimDot(board.canvas, pool)
            dot:SetSize(lw, lw)
            dot:SetVertexColor(1.0, 0.48, 0.18, fade * 0.52)
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", board.canvas, "TOPLEFT", x0 + (x1 - x0) * ph, -(y0 + (y1 - y0) * ph))
            dot:Show()
        elseif zn.kind == "cone" then
            local ox, oy = pad + zn.x * aw, pad + zn.y * ah
            local ang = math.rad(zn.angle or -90)
            local clen = (zn.len or 0.22) * radBase
            local dist = clen * (0.2 + ph * 0.8)
            local dsz = math.max(10, clen * (0.24 + ph * 0.36))
            local dot = acquireAnimDot(board.canvas, pool)
            dot:SetSize(dsz, dsz)
            dot:SetVertexColor(1.0, 0.44, 0.16, (1 - ph) * 0.46)
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", board.canvas, "TOPLEFT", ox + math.cos(ang) * dist, -(oy + math.sin(ang) * dist))
            dot:Show()
        end
    end

    for i = pool.nAnimDots + 1, #pool.animDots do pool.animDots[i]:Hide() end
    return pool.nAnimDots
end

local function paintAnimButton()
    if board and board.animBtn then
        board.animBtn:SetText(isPlaying() and (L.TACTIC_ANIM_PAUSE or "⏸ Pause") or (L.TACTIC_ANIM_PLAY or "▶ Play"))
    end
    if board and board.animDriver then
        board.animDriver:SetShown(isPlaying() and board:IsShown())
    end
end

function RTV.SetAnimPlaying(playing)
    playing = playing and true or false
    local scene = activeScene()
    if scene then
        if playing and state.sceneTime >= scene.dur then state.sceneTime = 0 end
        state.scenePlaying = playing
        paintAnimButton()
        if playing then RTV.StepScene(0) end
        return
    end
    state.animPlaying = playing
    paintAnimButton()
    if state.animPlaying then
        RTV.StepAnimation(0)
    elseif board and board.canvas then
        hideAnimDots(board.canvas)
    end
end

function RTV.ToggleAnimation()
    RTV.SetAnimPlaying(not isPlaying())
    viewChanged("play")
end

local function raidBossSteps(d)
    local out = {}
    if not (d and d.steps and ns.GetRaidTactic) then return out end
    for idx, st in ipairs(d.steps) do
        if ns.GetRaidTactic(d.key, st.id) then
            out[#out + 1] = { index = idx, id = st.id, step = st }
        end
    end
    return out
end

function RTV.SharePhase(dungeonKey, stepId, phaseIdx)
    local phases = ns.GetRaidTactic and ns.GetRaidTactic(dungeonKey, stepId)
    if not (phases and #phases > 0) then return false end
    local idx = math.max(1, math.min(#phases, phaseIdx or 1))
    local ph = phases[idx]
    return RTV.ShareText(tText(ph.callout))
end

function RTV.ShareText(msg)
    if not msg or msg == "" then return false end
    if #msg > SHARE_MAX_BYTES then
        msg = utf8TruncateBytes(msg, SHARE_MAX_BYTES - 3) .. "..."
    end
    local now = (type(GetTime) == "function" and GetTime()) or 0
    if now > 0 and now - (state.lastShareAt or 0) < 2.0 then return false end
    state.lastShareAt = now

    local inInstanceGroup = LE_PARTY_CATEGORY_INSTANCE and type(IsInGroup) == "function"
        and ns.IsTruthySafeValue and ns.UnwrapSafeValue
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup, LE_PARTY_CATEGORY_INSTANCE))
    local inRaid = type(IsInRaid) == "function"
        and ns.IsTruthySafeValue and ns.UnwrapSafeValue
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInRaid))
    local inGroup = type(IsInGroup) == "function"
        and ns.IsTruthySafeValue and ns.UnwrapSafeValue
        and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup))
    local ch = inInstanceGroup and "INSTANCE_CHAT" or (inRaid and "RAID") or (inGroup and "PARTY") or nil
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if ch and type(send) == "function" then
        local ok = pcall(send, msg, ch)
        if ok then return ch, msg end
    end
    if ns.Print then ns.Print(msg) end
    return "LOCAL", msg
end

local function buildBoard()
    if board then return board end
    local W = ns.DungeonRouteWindow
    local f = CreateFrame("Frame", "BayzUI_DungeonGuideTacticBoard", UIParent, "BackdropTemplate")
    board = f
    f:SetSize(BOARD_W, BOARD_H)
    local savedPos = ns.db and ns.db.frames and ns.db.frames.tacticBoard
    if type(savedPos) == "table" and savedPos[1] then
        f:SetPoint(savedPos[1], UIParent, savedPos[2] or savedPos[1], savedPos[3] or 0, savedPos[4] or 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        if p and ns.db then
            ns.db.frames = ns.db.frames or {}
            ns.db.frames.tacticBoard = { p, rp, x, y }
        end
    end)
    if W and W.applyPanelBackdrop then W.applyPanelBackdrop(f, 0.96) end
    if ns.Skin and ns.Skin.WindowAlpha then
        ns.Skin.WindowAlpha(f, tonumber(ns.db and ns.db.alpha) or 0.94)
    end
    if UISpecialFrames then
        UISpecialFrames[#UISpecialFrames + 1] = "BayzUI_DungeonGuideTacticBoard"
    end

    local mkBtn = (W and W.createStyledButton) or function(parent, text, width, _, onClick)
        local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
        b:SetSize(width or 60, 22)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("CENTER"); b.text:SetText(text or "")
        b.SetText = function(s, t) s.text:SetText(t or "") end
        b:SetScript("OnClick", onClick)
        return b
    end

    f.closeBtn = mkBtn(f, "X", 22, nil, function() f:Hide() end)
    if ns.Skin and ns.Skin.Button then ns.Skin.Button(f.closeBtn, "red") end
    f.closeBtn:SetPoint("TOPRIGHT", -8, -8)

    f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", PAD, -10)
    f.title:SetJustifyH("LEFT")
    if f.title.SetWordWrap then f.title:SetWordWrap(false) end

    f.prevBtn = mkBtn(f, "<", 24, nil, function() RTV.StepBoss(-1) end)
    f.prevBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -176, 0)
    f.title:SetPoint("RIGHT", f.prevBtn, "LEFT", -8, 0)
    f.nextBtn = mkBtn(f, ">", 24, nil, function() RTV.StepBoss(1) end)
    f.nextBtn:SetPoint("RIGHT", f.closeBtn, "LEFT", -6, 0)
    f.bossLabel = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    f.bossLabel:SetPoint("LEFT", f.prevBtn, "RIGHT", 4, 0)
    f.bossLabel:SetPoint("RIGHT", f.nextBtn, "LEFT", -4, 0)
    f.bossLabel:SetJustifyH("CENTER")
    if f.bossLabel.SetWordWrap then f.bossLabel:SetWordWrap(false) end

    -- Phase selector tabs (up to 4)
    f.phaseTabs = {}
    for i = 1, 4 do
        local tb = mkBtn(f, "P" .. i, 136, nil, function()
            state.phaseIdx = i
            state.scene = false
            RTV.RefreshBoard()
        end)
        tb:SetHeight(22)
        if i == 1 then
            tb:SetPoint("TOPLEFT", PAD, -38)
        else
            tb:SetPoint("LEFT", f.phaseTabs[i - 1], "RIGHT", 6, 0)
        end
        tb:Hide()
        f.phaseTabs[i] = tb
    end

    f.sceneTab = mkBtn(f, L.TACTIC_SCENE_TAB or "Moving tactic", 136, function()
        return L.TACTIC_SCENE_TIP or "Watch where tanks, healers and damage dealers stand and move."
    end, function()
        state.scene, state.sceneTime, state.scenePlaying = true, 0, true
        RTV.RefreshBoard()
    end)
    f.sceneTab:SetHeight(22)
    f.sceneTab:SetPoint("TOPLEFT", PAD, -38)
    f.sceneTab:Hide()

    -- Left vector tactical arena canvas
    local cFrame = CreateFrame("Frame", nil, f, "BackdropTemplate")
    cFrame:SetSize(CANVAS_SZ, CANVAS_SZ)
    cFrame:SetPoint("TOPLEFT", PAD, -68)
    if W and W.resolveDarkBackdrop then W.resolveDarkBackdrop(cFrame, 0.96) end
    f.canvas = cFrame

    f.compass = {}
    local compass = { { "N", "TOP", 0, -3 }, { "S", "BOTTOM", 0, 3 }, { "W", "LEFT", 4, 0 }, { "E", "RIGHT", -4, 0 } }
    for _, cp in ipairs(compass) do
        local fs = cFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint(cp[2], cFrame, cp[2], cp[3], cp[4])
        fs:SetText(cp[1])
        f.compass[#f.compass + 1] = fs
    end

    f.legend = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    f.legend:SetPoint("TOPLEFT", cFrame, "BOTTOMLEFT", 2, -6)
    f.legend:SetWidth(CANVAS_SZ)
    f.legend:SetJustifyH("LEFT")

    -- Right role summary panel
    local rightX = RIGHT_X
    local rightW = RIGHT_W
    f.summary = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    f.summary:SetPoint("TOPLEFT", f, "TOPLEFT", rightX, -70)
    f.summary:SetWidth(rightW)
    f.summary:SetJustifyH("LEFT")
    if f.summary.SetWordWrap then f.summary:SetWordWrap(true) end

    f.roleCards = {}
    local roleOrder = { "tank", "healer", "dps" }
    local roleHeights = { 76, 76, 86 }
    local topY = -112
    for i, rk in ipairs(roleOrder) do
        local rc = CreateFrame("Frame", nil, f, "BackdropTemplate")
        rc:SetPoint("TOPLEFT", f, "TOPLEFT", rightX, topY)
        rc:SetSize(rightW, roleHeights[i])
        if W and W.resolveDarkBackdrop then W.resolveDarkBackdrop(rc, 0.84) end
        local stripe = rc:CreateTexture(nil, "ARTWORK")
        stripe:SetPoint("TOPLEFT", 2, -2)
        stripe:SetPoint("BOTTOMLEFT", 2, 2)
        stripe:SetWidth(3)
        local ac = ROLE_ACCENTS[rk]
        stripe:SetColorTexture(ac[1], ac[2], ac[3], 0.95)
        rc.header = rc:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        rc.header:SetPoint("TOPLEFT", 10, -6)
        rc.header:SetTextColor(ac[1], ac[2], ac[3])
        rc.body = rc:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        rc.body:SetPoint("TOPLEFT", rc.header, "BOTTOMLEFT", 0, -4)
        rc.body:SetWidth(rightW - 18)
        rc.body:SetJustifyH("LEFT")
        if rc.body.SetWordWrap then rc.body:SetWordWrap(true) end
        f.roleCards[rk] = rc
        topY = topY - roleHeights[i] - 8
    end

    f.shareBtn = mkBtn(f, L.TACTIC_SHARE or "Share Callout", rightW, nil, function()
        local scene = activeScene()
        if scene then
            local chapter = scene.chapters[ns.TacticScene.ChapterAt(scene, state.sceneTime)]
            RTV.ShareText("[" .. (board.bossName or "") .. "] " .. ns.TacticScene.Text(chapter.title) .. " / " .. ns.TacticScene.Text(chapter.text))
            return
        end
        RTV.SharePhase(state.key, state.stepId, state.phaseIdx)
    end)
    f.shareBtn:SetHeight(26)
    f.shareBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 44)
    f.shareBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.TACTIC_SHARE_TIP or "Broadcast current phase callout to Raid/Party chat", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.shareBtn:SetScript("OnLeave", GameTooltip_Hide)

    f.animBtn = mkBtn(f, L.TACTIC_ANIM_PAUSE or "⏸ Pause", 78, nil, function()
        RTV.ToggleAnimation()
    end)
    f.animBtn:SetHeight(22)
    f.animBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", PAD, 12)
    f.animBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.TACTIC_ANIM_TIP or "Play or pause animated movement paths and hazard pulses", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.animBtn:SetScript("OnLeave", GameTooltip_Hide)

    if ns.TacticScene then
        f.timeline = ns.TacticScene.CreateTimeline(f, function(t) RTV.SeekScene(t) end)
        f.timeline:SetSize(CANVAS_SZ - 78 - 8, 22)
        f.timeline:SetPoint("LEFT", f.animBtn, "RIGHT", 8, 0)
        f.timeline:Hide()
    end

    f.animDriver = CreateFrame("Frame", nil, f)
    f.animDriver.wait = 0
    f.animDriver:SetScript("OnUpdate", function(self, elapsed)
        self.wait = (self.wait or 0) + (elapsed or 0.033)
        if self.wait < 0.033 then return end
        local dt = math.min(0.12, self.wait)
        self.wait = 0
        RTV.StepAnimation(dt)
    end)
    f.animDriver:Hide()
    f:SetScript("OnShow", function()
        if f.animDriver then f.animDriver:SetShown(isPlaying()) end
        if isPlaying() then RTV.StepAnimation(0) end
    end)
    f:SetScript("OnHide", function()
        if f.animDriver then f.animDriver:Hide() end
        hideAnimDots(f.canvas)
    end)

    f:Hide()
    if ns.TacticDraw then ns.TacticDraw.Attach(f, mkBtn) end
    return f
end

function RTV.StepBoss(delta)
    local d = state.key and ns.DungeonByKey and ns.DungeonByKey[state.key]
    local list = raidBossSteps(d)
    if #list == 0 then return end
    local cur = 1
    for i, item in ipairs(list) do
        if item.id == state.stepId then cur = i; break end
    end
    local nextI = ((cur - 1 + delta) % #list) + 1
    state.stepId = list[nextI].id
    state.phaseIdx = 1
    state.scene, state.sceneTime, state.scenePlaying = true, 0, true
    RTV.RefreshBoard()
end

-- The three role cards under the summary, as high as the space below it allows.
function RTV.LayoutRoles(roles)
    if board.summary.SetHeight then board.summary:SetHeight(0) end -- else the old height cuts a longer text
    local rawSumH = (board.summary.GetStringHeight and board.summary:GetStringHeight())
        or (board.summary.GetHeight and board.summary:GetHeight())
    local sumH = (type(rawSumH) == "number" and rawSumH > 0) and math.ceil(rawSumH) or 32
    if sumH < 20 then sumH = 20 end
    if board.summary.SetHeight then board.summary:SetHeight(sumH) end
    local roleNames = {
        tank   = L.TACTIC_ROLE_TANK or "Tank",
        healer = L.TACTIC_ROLE_HEALER or "Healer",
        dps    = L.TACTIC_ROLE_DPS or "DPS",
    }
    local startY = 70 + sumH + 8
    local bottomLimit = BOARD_H - 12 - 32 - 26 - 8
    local gap = 6
    local maxTotal = math.max(150, bottomLimit - startY - gap * 2)
    local baseH = { 76, 76, 86 }
    local baseSum = 238
    local scaleH = (maxTotal < baseSum) and (maxTotal / baseSum) or 1
    local topY = -startY
    for i, rk in ipairs({ "tank", "healer", "dps" }) do
        local rc = board.roleCards[rk]
        local hCard = math.max(48, math.floor(baseH[i] * scaleH))
        rc:ClearAllPoints()
        rc:SetPoint("TOPLEFT", board, "TOPLEFT", RIGHT_X, topY)
        rc:SetSize(RIGHT_W, hCard)
        rc.header:SetText(roleNames[rk])
        rc.body:SetText(tText(roles[rk]))
        topY = topY - hCard - gap
    end
end

function RTV.RefreshBoard()
    if not board then return end
    local d = state.key and ns.DungeonByKey and ns.DungeonByKey[state.key]
    local phases = ns.GetRaidTactic and ns.GetRaidTactic(state.key, state.stepId)
    if not (d and phases and #phases > 0) then
        board:Hide()
        return
    end
    if state.phaseIdx < 1 or state.phaseIdx > #phases then state.phaseIdx = 1 end
    local ph = phases[state.phaseIdx]

    local list = raidBossSteps(d)
    local bPos, bTitle = 1, state.stepId
    for i, item in ipairs(list) do
        if item.id == state.stepId then
            bPos = i
            bTitle = tText(item.step.name)
            break
        end
    end

    board.title:SetText(("%s · %s"):format(tText(d.name), L.TACTIC_BOARD_TITLE or "Tactical Board"))
    board.bossName = bTitle
    board.bossLabel:SetText(("%d/%d %s"):format(bPos, math.max(1, #list), bTitle))
    board.prevBtn:SetEnabled(#list > 1)
    board.nextBtn:SetEnabled(#list > 1)

    local hasScene = ns.TacticScene and ns.TacticScene.Get(state.key, state.stepId) and true or false
    local scene = activeScene()
    board.sceneTab:SetText(L.TACTIC_SCENE_TAB or "Moving tactic")
    board.sceneTab:SetAlpha(scene and 1 or 0.62)
    if ns.Skin and ns.Skin.Select then ns.Skin.Select(board.sceneTab, scene ~= nil) end
    board.sceneTab:SetShown(hasScene)
    board.phaseTabs[1]:ClearAllPoints()
    if hasScene then
        board.phaseTabs[1]:SetPoint("LEFT", board.sceneTab, "RIGHT", 6, 0)
    else
        board.phaseTabs[1]:SetPoint("TOPLEFT", PAD, -38)
    end
    -- beside the film tab the phases share the rest of the row
    local shownTabs = math.max(1, math.min(#phases, #board.phaseTabs))
    local tabWidth = hasScene and math.floor((BOARD_W - PAD * 2 - 142 - 6 * (shownTabs - 1)) / shownTabs) or 136
    for i = 1, #board.phaseTabs do
        local tb = board.phaseTabs[i]
        tb:SetWidth(math.min(216, tabWidth))
        local p = phases[i]
        if p then
            tb:SetText(tText(p.name))
            local chosen = not scene and i == state.phaseIdx
            tb:SetAlpha(chosen and 1 or 0.62)
            if ns.Skin and ns.Skin.Select then ns.Skin.Select(tb, chosen) end
            tb:Show()
        else
            tb:Hide()
        end
    end

    for _, fs in ipairs(board.compass) do fs:SetShown(not scene) end
    if ns.TacticScene then board.timeline:SetShown(scene ~= nil) end
    if scene then
        RTV.RenderDiagram(board.canvas, { arena = scene.arena or "circle" }, CANVAS_SZ, CANVAS_SZ, false)
        board.legend:SetText(L.TACTIC_SCENE_LEGEND or "")
        board.timeline:Setup(scene)
        state.sceneChapter = nil
    else
        if ns.TacticScene then ns.TacticScene.Hide(board.canvas) end
        RTV.RenderDiagram(board.canvas, ph.diagram, CANVAS_SZ, CANVAS_SZ, true)
        board.legend:SetText(L.TACTIC_LEGEND or "|cffe83838● Boss|r · |cff4fa3f7● Tank|r · |cff4de6b8● Raid|r · |cffb96eff● Add/Mech|r · |cffff6655○ Hazard|r")
        board.summary:SetText("|cffffd866" .. tText(ph.summary) .. "|r")
        RTV.LayoutRoles(type(ph.roles) == "table" and ph.roles or {})
    end
    board.shareBtn:SetText(L.TACTIC_SHARE or "Share Callout")
    paintAnimButton()
    RTV.StepAnimation(0)
    viewChanged("view")
end

-- The board as somebody else shows it (UI/TacticDraw.lua).
function RTV.ShowView(key, stepId, film, index, time, playing)
    if not (board and board:IsShown() and state.key == key and state.stepId == stepId
        and (activeScene() ~= nil) == film and (film or state.phaseIdx == index)) then
        RTV.Open(key, stepId, index)
        state.scene, state.sceneTime = film, time
        RTV.RefreshBoard()
    end
    local scene = activeScene()
    if scene then state.sceneTime = math.max(0, math.min(scene.dur, time)) end
    RTV.SetAnimPlaying(playing)
    RTV.StepAnimation(0)
end

function RTV.Open(dungeonKey, stepId, phaseIdx)
    local dk = dungeonKey
    if not (dk and ns.HasRaidTactics and ns.HasRaidTactics(dk)) then
        local cur = ns.state and (ns.state.viewed or ns.state.current)
        if cur and ns.HasRaidTactics and ns.HasRaidTactics(cur.key) then
            dk = cur.key
        else
            dk = "onyxia"
        end
    end
    local d = ns.DungeonByKey and ns.DungeonByKey[dk]
    local sid = stepId
    if not (sid and ns.GetRaidTactic and ns.GetRaidTactic(dk, sid)) then
        local sel = (ns.state and ns.state.viewed == d) and ns.state.selected or nil
        if d and sel and d.steps and d.steps[sel] and ns.GetRaidTactic(dk, d.steps[sel].id) then
            sid = d.steps[sel].id
        else
            local list = raidBossSteps(d)
            sid = list[1] and list[1].id or "s1"
        end
    end
    state.key = dk
    state.stepId = sid
    state.phaseIdx = phaseIdx or 1
    -- a boss with a moving tactic opens with it, unless a phase was asked for
    state.scene, state.sceneTime, state.scenePlaying = phaseIdx == nil, 0, true
    buildBoard()
    board:Show()
    RTV.RefreshBoard()
    return board
end

function RTV.Toggle(dungeonKey, stepId)
    if board and board:IsShown() and (not dungeonKey or (state.key == dungeonKey and (not stepId or state.stepId == stepId))) then
        board:Hide()
        return false
    end
    RTV.Open(dungeonKey, stepId)
    return true
end

function RTV.GetBoard()
    return board
end

function RTV.GetState()
    return state
end

-- Embedded compact panel inside Boss Detail Card (UI/DungeonMapWindow.lua "tactic" tab)
function RTV.RenderCardPanel(parentContent, dungeonKey, stepId, width, onPhaseChange)
    local phases = ns.GetRaidTactic and ns.GetRaidTactic(dungeonKey, stepId)
    if not (parentContent and phases and #phases > 0) then
        RTV.HideCardPanel(parentContent)
        return 0
    end
    local W = ns.DungeonRouteWindow
    local mkBtn = (W and W.createStyledButton) or function(parent, text, bw, _, onClick)
        local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
        b:SetSize(bw or 50, 18)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("CENTER"); b.text:SetText(text or "")
        b.SetText = function(s, t) s.text:SetText(t or "") end
        b:SetScript("OnClick", onClick)
        return b
    end

    local mini = rawget(parentContent, "_rtMini")
    if type(mini) ~= "table" then
        mini = CreateFrame("Frame", nil, parentContent)
        mini:SetPoint("TOPLEFT", parentContent, "TOPLEFT", 0, 0)
        mini.phaseBtns = {}
        for i = 1, 4 do
            local pb = mkBtn(mini, "P" .. i, 50, nil, function()
                local k = (mini._dk or "") .. ":" .. (mini._sid or "")
                cardPhaseIdx[k] = i
                if mini._onChange then mini._onChange() end
            end)
            pb:SetHeight(18)
            mini.phaseBtns[i] = pb
        end
        mini.canvas = CreateFrame("Frame", nil, mini, "BackdropTemplate")
        if W and W.resolveDarkBackdrop then W.resolveDarkBackdrop(mini.canvas, 0.94) end
        mini.summary = mini:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        mini.summary:SetJustifyH("LEFT")
        if mini.summary.SetWordWrap then mini.summary:SetWordWrap(true) end
        mini.roles = mini:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        mini.roles:SetJustifyH("LEFT")
        if mini.roles.SetWordWrap then mini.roles:SetWordWrap(true) end
        mini.expandBtn = mkBtn(mini, L.TACTIC_EXPAND or "Open Board", 104, nil, function()
            local k = (mini._dk or "") .. ":" .. (mini._sid or "")
            RTV.Open(mini._dk, mini._sid, not mini._scene and (cardPhaseIdx[k] or 1) or nil)
        end)
        mini.expandBtn:SetHeight(20)
        mini.shareBtn = mkBtn(mini, L.TACTIC_SHARE_SHORT or "Share", 96, nil, function()
            local k = (mini._dk or "") .. ":" .. (mini._sid or "")
            RTV.SharePhase(mini._dk, mini._sid, cardPhaseIdx[k] or 1)
        end)
        mini.shareBtn:SetHeight(20)
        parentContent._rtMini = mini
    end

    local key = dungeonKey .. ":" .. stepId
    local pIdx = cardPhaseIdx[key] or 1
    if pIdx < 1 or pIdx > #phases then pIdx = 1 end
    local ph = phases[pIdx]
    mini._dk, mini._sid, mini._onChange = dungeonKey, stepId, onPhaseChange

    local pw = width or 214
    mini:SetWidth(pw)
    local y = 2

    if #phases > 1 then
        local showCount = math.min(#phases, 4)
        local bw = math.floor((pw - (showCount - 1) * 4) / showCount)
        for i = 1, 4 do
            local pb = mini.phaseBtns[i]
            if i <= showCount then
                pb:SetWidth(bw)
                pb:ClearAllPoints()
                pb:SetPoint("TOPLEFT", mini, "TOPLEFT", (i - 1) * (bw + 4), -y)
                pb:SetText("P" .. i)
                pb:SetAlpha(i == pIdx and 1 or 0.58)
                if ns.Skin and ns.Skin.Select then ns.Skin.Select(pb, i == pIdx) end
                pb:Show()
            else
                pb:Hide()
            end
        end
        y = y + 22
    else
        for i = 1, 4 do mini.phaseBtns[i]:Hide() end
    end

    local ch = 148
    mini.canvas:ClearAllPoints()
    mini.canvas:SetPoint("TOPLEFT", mini, "TOPLEFT", 0, -y)
    mini.canvas:SetSize(pw, ch)
    RTV.RenderDiagram(mini.canvas, ph.diagram, pw, ch, true)
    y = y + ch + 6

    mini.summary:ClearAllPoints()
    mini.summary:SetPoint("TOPLEFT", mini, "TOPLEFT", 2, -y)
    mini.summary:SetWidth(pw - 4)
    local sumTxt = "|cffffd866" .. tText(ph.name) .. "|r\n" .. tText(ph.summary)
    mini.summary:SetText(sumTxt)
    local sh = (mini.summary.GetStringHeight and mini.summary:GetStringHeight()) or 0
    if sh < 20 then sh = 32 end
    y = y + sh + 6

    local roles = type(ph.roles) == "table" and ph.roles or {}
    local rTank = "|cff4fa3f7[" .. (L.TACTIC_ROLE_TANK or "Tank") .. "]|r " .. tText(roles.tank)
    local rHeal = "|cff38d97c[" .. (L.TACTIC_ROLE_HEALER or "Healer") .. "]|r " .. tText(roles.healer)
    local rDps  = "|cfff26b4b[" .. (L.TACTIC_ROLE_DPS or "DPS") .. "]|r " .. tText(roles.dps)
    local roleTxt = rTank .. "\n" .. rHeal .. "\n" .. rDps
    mini.roles:ClearAllPoints()
    mini.roles:SetPoint("TOPLEFT", mini, "TOPLEFT", 2, -y)
    mini.roles:SetWidth(pw - 4)
    mini.roles:SetText(roleTxt)
    local rh = (mini.roles.GetStringHeight and mini.roles:GetStringHeight()) or 0
    if rh < 40 then rh = 96 end
    y = y + rh + 8

    local btnW = math.floor((pw - 4) * 0.5)
    mini.expandBtn:ClearAllPoints()
    mini.expandBtn:SetSize(btnW, 20)
    mini.expandBtn:SetPoint("TOPLEFT", mini, "TOPLEFT", 0, -y)
    mini._scene = ns.TacticScene and ns.TacticScene.Get(dungeonKey, stepId) and true or false
    mini.expandBtn:SetText(mini._scene and (L.TACTIC_SCENE_OPEN or "▶ Moving") or (L.TACTIC_EXPAND or "Open Board"))
    mini.shareBtn:ClearAllPoints()
    mini.shareBtn:SetSize(btnW, 20)
    mini.shareBtn:SetPoint("LEFT", mini.expandBtn, "RIGHT", 4, 0)
    mini.shareBtn:SetText(L.TACTIC_SHARE_SHORT or "Share")
    y = y + 24

    mini:SetHeight(y)
    mini:Show()
    return y
end

function RTV.HideCardPanel(parentContent)
    local mini = parentContent and rawget(parentContent, "_rtMini")
    if type(mini) == "table" and mini.Hide then
        mini:Hide()
    end
end
