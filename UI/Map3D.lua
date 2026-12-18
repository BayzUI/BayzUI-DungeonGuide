local _, ns = ...
local L = ns.L

local M = {}
ns.Map3D = M

local VIEW_PATH = "Interface\\AddOns\\BayzUI-DungeonGuide\\Views3D\\"
local STEP_PX = 14
local STEP_TILT_PX = 28
local ZOOM_MIN, ZOOM_MAX = 1, 5
local MIN_SEG_PX = 3
local QUEST_ATLAS = "QuestNormal"
local PREVIOUS_TILTS = { 0, 40, 65, 90 }
local ORIGINAL_TILTS = { 40, 65, 85 }
local ORIGINAL_RAGEFIRE_TILTS = { 15, 40, 65 }

local canvas, frame, pic, ink, toggleBtn, modeList, fitBtn, zoomReset
local detailPictures = {}
local lines, nLines = {}, 0
local pathDots, pathFlow, pathFlowDriver = {}, nil, nil
local markBtns, questBtns, entryMark = {}, {}, nil
local playerRing3D, playerMark3D, locDriver3D
local partyDots3D = {}
local last3DLocLeg, last3DLocDist
local st = { key = nil, k = 0, t = 1, zoom = 1, px = 0, py = 0 }
local drag
local cameraPositions = {}
local lastNext

local function dungeonViews(d)
    local v = d and ns.Views3D and ns.Views3D[d.key]
    if v and (v.source == "wmo" or v.source == "terrain") then return v end
end

local function views(d)
    local v = dungeonViews(d)
    local page = ns.state and ns.state.shownPage
    return v and ((v.regions and v.regions[page]) or v)
end

function M.HasRegions(d)
    local v = dungeonViews(d)
    return v and v.regions ~= nil
end

function M.Active(d)
    return ns.db and ns.db.view3d and views(d) ~= nil or false
end

local function basis(v, k, t)
    local az = 2 * math.pi * k / v.n
    local el = math.rad(v.els[(t or 0) + 1])
    local ce, se, ca, sa = math.cos(el), math.sin(el), math.cos(az), math.sin(az)
    local fx, fy, fz = -ce * ca, -ce * sa, -se
    local rx, ry = -sa, ca
    return rx, ry, ry * fz, -rx * fz, rx * fy - ry * fx
end

local function placePicture(texture, image, side, left, top)
    texture:ClearAllPoints()
    texture:SetTexture(VIEW_PATH .. image[1])
    texture:SetTexCoord(image[2], image[3], image[4], image[5])
    texture:SetPoint("TOPLEFT", frame, "TOPLEFT", left + image[6] * side, -(top + image[7] * side))
    texture:SetSize((image[8] - image[6]) * side, (image[9] - image[7]) * side)
end

local function layout()
    local w, h = frame:GetWidth() or 0, frame:GetHeight() or 0
    local side = math.min(w, h) * st.zoom
    return w, h, side, w / 2 - side / 2 + st.px, h / 2 - side / 2 + st.py
end

local function line(n)
    local ln = lines[n]
    if not ln then ln = ink:CreateLine(nil, "ARTWORK"); lines[n] = ln end
    return ln
end

local function put(x0, y0, x1, y1, w, r, g, b, a, layer)
    nLines = nLines + 1
    local ln = line(nLines)
    ln:SetDrawLayer("ARTWORK", layer)
    ln:SetThickness(w); ln:SetColorTexture(r, g, b, a)
    ln:SetStartPoint("TOPLEFT", ink, x0, -y0); ln:SetEndPoint("TOPLEFT", ink, x1, -y1)
    ln:Show()
end

local function seg(x0, y0, x1, y1, w, col, a)
    local dx, dy = x1 - x0, y1 - y0
    if dx * dx + dy * dy < 0.0001 then return end
    put(x0, y0, x1, y1, w + 2, 0, 0, 0, a * 0.55, 1)
    put(x0, y0, x1, y1, w, col[1], col[2], col[3], a, 2)
end

local function estimateLine(x0, y0, x1, y1, width, col, alpha, layer)
    put(x0, y0, x1, y1, width, col[1], col[2], col[3], alpha, layer)
end

local function markButton(i)
    local b = markBtns[i]
    if b then return b end
    b = CreateFrame("Button", nil, ink)
    local W = ns.DungeonRouteWindow
    local size = W.MAP_MARK_SIZE
    b:SetSize(size, size)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.ring = W.applyCircularMask(b, "BACKGROUND", size + 4)
    b.ring:SetVertexColor(1, 0.82, 0.25, 0.95)
    b.ring:Hide()
    b.back = W.applyCircularMask(b, "BORDER", size + 1)
    b.back:SetVertexColor(0, 0, 0, 0.7)
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetPoint("CENTER")

    b.num = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.num:SetPoint("CENTER", b, "BOTTOMRIGHT", 2, -1)
    do local face = b.num:GetFont(); if face then b.num:SetFont(face, 9, "OUTLINE") end end
    b.num:SetTextColor(1, 0.9, 0.35)
    b.quest = b:CreateTexture(nil, "OVERLAY", nil, 2)
    b.quest:SetSize(7.5, 9); b.quest:SetPoint("CENTER", b, "TOPRIGHT", 0, 0)
    b.quest:Hide()
    b:SetScript("OnEnter", function(self)
        local W = ns.DungeonRouteWindow
        if W and W.stepTooltip and self.d then W.stepTooltip(self, self.d, self.index) end
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", function(self, button)
        local W = ns.DungeonRouteWindow
        if W and W.stepClick and self.d then W.stepClick(self.d, self.index, button) end
    end)
    markBtns[i] = b
    return b
end

local function questButton(i)
    local b = questBtns[i]
    if b then return b end
    b = CreateFrame("Button", nil, ink)
    local W = ns.DungeonRouteWindow
    local size = W.MAP_MARK_SIZE
    b:SetSize(size + 6, size + 6)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.ring = W.applyCircularMask(b, "BACKGROUND", size + 6)
    b.ring:SetVertexColor(1, 0.85, 0.15, 0.95)
    b.back = W.applyCircularMask(b, "BORDER", size + 2)
    b.back:SetVertexColor(0.08, 0.06, 0.02, 0.92)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(size + 1, size + 1)
    b.icon:SetPoint("CENTER")
    b:SetScript("OnEnter", function(self)
        local W = ns.DungeonRouteWindow
        if W and W.questSpotTooltip and self.d then W.questSpotTooltip(self, self.d, self.qid, self.spot) end
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", W.clickQuestSpot)
    questBtns[i] = b
    return b
end

local function hidePlayerLoc3D()
    if playerRing3D then playerRing3D:Hide() end
    if playerMark3D then playerMark3D:Hide() end
    for i = 1, #partyDots3D do partyDots3D[i]:Hide() end
end

local function project3D(v, side, left, top, rx, ry, ux, uy, uz, x, y, z)
    local cx, cy, cz, half = v.center[1], v.center[2], v.center[3], v.half
    local dx, dy, dz = x - cx, y - cy, z - cz
    local sx = (dx * rx + dy * ry) / half
    local sy = (dx * ux + dy * uy + dz * uz) / half
    return left + (sx + 1) / 2 * side, top + (1 - sy) / 2 * side
end

local function drawPlayerLoc3D(d, v, fromTick)
    local W = ns.DungeonRouteWindow
    local loc = ns and ns.PlayerLocation
    if not (frame and ink and v and frame:IsShown() and W and W.stylePlayerLocWidgets
        and loc and loc.GetEstimate and ns.db and ns.db.showPlayerLoc ~= false
        and not (ns.state and ns.state.edit)) then
        hidePlayerLoc3D()
        if locDriver3D then locDriver3D:Hide() end
        return
    end
    local est = loc.GetEstimate(d)
    if not (est and est.active) then
        hidePlayerLoc3D()
        if locDriver3D then locDriver3D:Hide() end
        return
    end
    if locDriver3D then locDriver3D:Show() end
    local w, h, side, left, top = layout()
    local rx, ry, ux, uy, uz = basis(v, st.k, st.t)
    local hasReg = M.HasRegions(d)
    local shown = ns.state and ns.state.shownPage
    local regionOk = (not hasReg) or (est.r3reg and est.r3reg == shown) or (not est.r3reg and est.page == shown)

    if regionOk then
        local px, py = project3D(v, side, left, top, rx, ry, ux, uy, uz, est.x, est.y, est.z)
        if px >= -24 and px <= w + 24 and py >= -24 and py <= h + 24 then
            if not playerMark3D and W.createPlayerLocWidgets then
                playerRing3D, playerMark3D = W.createPlayerLocWidgets(ink, ink:GetFrameLevel() + 7)
            end
            if playerMark3D then
                local nav = loc.GetNavPath and loc.GetNavPath(d)
                local dx = (nav and nav.dirX) or est.dirX or 0
                local dy = (nav and nav.dirY) or est.dirY or 0
                local dz = (nav and nav.dirZ) or est.dirZ or 0
                local hx, hy = project3D(v, side, left, top, rx, ry, ux, uy, uz,
                    est.x + dx * 12, est.y + dy * 12, est.z + dz * 12)
                local rot = math.atan2(-(hx - px), -(hy - py))
                local pxPerYd = side / (2 * v.half)
                local diam = (est.radiusYd or 12) * pxPerYd * 2
                W.stylePlayerLocWidgets(playerRing3D, playerMark3D, ink, px, -py, diam, rot, est)
            end
        else
            if playerRing3D then playerRing3D:Hide() end
            if playerMark3D then playerMark3D:Hide() end
        end
    else
        if playerRing3D then playerRing3D:Hide() end
        if playerMark3D then playerMark3D:Hide() end
    end

    local shownPeers = 0
    if loc.GetPartyEstimates and ns.db.sharePlayerLoc ~= false and W.createPartyLocDot and W.stylePartyLocDot then
        local peers, pCount = loc.GetPartyEstimates(d)
        for i = 1, pCount do
            local peer = peers[i]
            local peerRegOk = (not hasReg) or (peer.r3reg and peer.r3reg == shown) or (not peer.r3reg and peer.page == shown)
            if peerRegOk then
                local px, py = project3D(v, side, left, top, rx, ry, ux, uy, uz, peer.x, peer.y, peer.z)
                if px >= -16 and px <= w + 16 and py >= -16 and py <= h + 16 then
                    shownPeers = shownPeers + 1
                    local dot = partyDots3D[shownPeers]
                    if not dot then
                        dot = W.createPartyLocDot(ink, ink:GetFrameLevel() + 7)
                        partyDots3D[shownPeers] = dot
                    end
                    W.stylePartyLocDot(dot, ink, px, -py, peer)
                end
            end
        end
    end
    for i = shownPeers + 1, #partyDots3D do partyDots3D[i]:Hide() end

    if last3DLocLeg ~= est.leg or not last3DLocDist or math.abs(est.distYd - last3DLocDist) >= 8 then
        last3DLocLeg, last3DLocDist = est.leg, est.distYd
        if fromTick then M.Draw() end
    end
end

function M.Draw()
    local d = ns.state and ns.state.viewed
    local v = views(d)
    if not (frame and v and frame:IsShown()) then return end
    local W = ns.DungeonRouteWindow
    local markSize = W.MAP_MARK_SIZE
    local w, h, side, left, top = layout()
    local rx, ry, ux, uy, uz = basis(v, st.k, st.t)
    local cx, cy, cz, half = v.center[1], v.center[2], v.center[3], v.half
    local function P(x, y, z)
        local dx, dy, dz = x - cx, y - cy, z - cz
        local sx = (dx * rx + dy * ry) / half
        local sy = (dx * ux + dy * uy + dz * uz) / half
        return left + (sx + 1) / 2 * side, top + (1 - sy) / 2 * side
    end
    local selectedIndex = ns.state.selected
    local selectedQuest = ns.state.selectedQuest
    local questSpot = W and W.focusedQuestSpot and W.focusedQuestSpot(d, selectedQuest)
    local qSpots = selectedQuest and W and W.questSpotsFor and W.questSpotsFor(d, selectedQuest)
    if selectedIndex ~= st.selected and w > 0 and h > 0 then
        st.selected = selectedIndex
        local step = selectedIndex and d.steps[selectedIndex]
        local target = step and v.marks[step.id]
        if target then
            local x, y = P(target[1], target[2], target[3])
            if x < markSize or x > w - markSize or y < markSize or y > h - markSize then
                local dx, dy = w / 2 - x, h / 2 - y
                st.px, st.py = st.px + dx, st.py + dy
                left, top = left + dx, top + dy
            end
        end
    end
    if (selectedQuest ~= st.selectedQuest or questSpot ~= st.questSpot) and w > 0 and h > 0 then
        st.selectedQuest, st.questSpot = selectedQuest, questSpot
        if not selectedIndex and qSpots then
            for _, spot in ipairs(qSpots) do
                if spot.p3 and (not questSpot or spot == questSpot) and W.showQuestSpot(spot, selectedQuest)
                    and (not M.HasRegions(d) or spot.page == ns.state.shownPage) then
                    local x, y = P(spot.p3[1], spot.p3[2], spot.p3[3])
                    if x < markSize or x > w - markSize or y < markSize or y > h - markSize then
                        local dx, dy = w / 2 - x, h / 2 - y
                        st.px, st.py = st.px + dx, st.py + dy
                        left, top = left + dx, top + dy
                    end
                    break
                end
            end
        end
    end
    local index = st.t * v.n + st.k + 1
    local frames = v.pictures and v.pictures.all
    local image = frames and frames[index]
    local tiles = v.detail and v.detail[index]
    local useDetail = tiles ~= nil
    pic:SetShown(not useDetail)
    if useDetail then
        for i, tile in ipairs(tiles) do
            local texture = detailPictures[i]
            if not texture then
                texture = frame:CreateTexture(nil, "BACKGROUND")
                if texture.SetSnapToPixelGrid then texture:SetSnapToPixelGrid(false) end
                if texture.SetTexelSnappingBias then texture:SetTexelSnappingBias(0) end
                detailPictures[i] = texture
            end
            placePicture(texture, tile, side, left, top)
            texture:Show()
        end
    elseif image then
        placePicture(pic, image, side, left, top)
    else
        pic:ClearAllPoints()
        local file = v.file .. st.t .. "_" .. ("%02d"):format(st.k)
        pic:SetTexture(VIEW_PATH .. file)
        pic:SetTexCoord(0, 1, 0, 1)
        pic:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -top)
        pic:SetSize(side, side)
    end
    for i = (useDetail and #tiles or 0) + 1, #detailPictures do detailPictures[i]:Hide() end

    nLines = 0
    local flowSegs, flowTotal, flowCol = {}, 0, nil
    local byId = d.stepIndexById
    if not byId then
        byId = {}
        for i, s in ipairs(d.steps) do byId[s.id] = i end
        d.stepIndexById = byId
    end
    local showPath = ns.db.showPath ~= false and W and W.pathCurrentTo
    if showPath then
        local loc = ns and ns.PlayerLocation
        local navPath = (d == ns.state.current and not ns.state.edit and ns.db.showPlayerLoc ~= false
            and loc and loc.GetNavPath) and loc.GetNavPath(d, selectedIndex or lastNext) or nil
        local trail = (not navPath) and W.routeEstimate and W.routeEstimate(d, v.route, nil, v) or nil
        if trail then
            trail.x, trail.y = P(trail.x, trail.y, trail.z)
            if trail.x < 0 or trail.x > w or trail.y < 0 or trail.y > h then trail = nil end
        end
        local currentTo, picked, also = W.pathCurrentTo(d, v.route, lastNext, byId)
        local pieces = {}
        local previousTo, previousX, previousY
        for _, leg in ipairs(v.route) do

            local gapFromX, gapFromY
            if previousTo == leg.to and leg.gap and not leg.noGapConnector and previousX then
                gapFromX, gapFromY = previousX, previousY
            end
            if previousTo ~= leg.to or leg.gap then previousX, previousY = nil, nil end
            previousTo = leg.to
            local i = byId[leg.to]
            local step = i and d.steps[i]
            if step and ns.IsRouteStepVisibleOnFloor(step) then
                local done = ns.IsRouteStepCompleted(d, i)
                local current = (not navPath) and (leg.to == currentTo or (also ~= nil and also[leg.to] == true)) and (picked or not done)
                if current then done = false end
                local col = done and { 0.55, 0.55, 0.55 } or W.pathColor(i)
                local a = navPath and (done and 0.18 or 0.36) or (done and 0.3 or (current and 0.95 or 0.6))
                local width = current and 3.5 or 2
                local style = { current = current, col = col, alpha = a, width = width }
                if trail and trail.leg == leg then style.trail = trail end

                local p = leg.p
                local first, px, py = 4
                if previousX then

                    first, px, py = 1, previousX, previousY
                else
                    px, py = P(p[1], p[2], p[3])
                end
                if gapFromX then
                    local gdx, gdy = px - gapFromX, py - gapFromY
                    local glen = math.sqrt(gdx * gdx + gdy * gdy)
                    local gOutside = (gapFromX < 0 and px < 0) or (gapFromX > w and px > w)
                        or (gapFromY < 0 and py < 0) or (gapFromY > h and py > h)
                    if glen >= 6 and not gOutside then
                        local dash, skip, pos = 6, 5, 0
                        local ux, uy = gdx / glen, gdy / glen
                        local dw = math.max(1.5, width - 0.5)
                        local da = a * 0.78
                        while pos < glen do
                            local segEnd = math.min(glen, pos + dash)
                            local ax, ay = gapFromX + ux * pos, gapFromY + uy * pos
                            local bx, by = gapFromX + ux * segEnd, gapFromY + uy * segEnd
                            if not ((ax < 0 and bx < 0) or (ax > w and bx > w) or (ay < 0 and by < 0) or (ay > h and by > h)) then
                                seg(ax, ay, bx, by, dw, col, da)
                            end
                            pos = pos + dash + skip
                        end
                    end
                end
                local last = #p - 2
                for j = first, last, 3 do
                    local qx, qy = P(p[j], p[j + 1], p[j + 2])

                    local broken = v.routeFromTrackedPath and j > 3 and math.abs(p[j + 2] - p[j - 1]) > 25
                        and (p[j] - p[j - 3]) ^ 2 + (p[j + 1] - p[j - 2]) ^ 2 < 25
                    local dx, dy = qx - px, qy - py
                    local lengthSq = dx * dx + dy * dy
                    if broken then
                        px, py = qx, qy
                    elseif j == last or lengthSq >= MIN_SEG_PX * MIN_SEG_PX then
                        local outside = (px < 0 and qx < 0) or (px > w and qx > w) or (py < 0 and qy < 0) or (py > h and qy > h)
                        pieces[#pieces + 1] = { x0 = px, y0 = py, x1 = qx, y1 = qy, step = i, style = style,
                                                skipLanes = outside, fixed = j == 1 }
                        px, py = qx, qy
                    end
                end
                previousX, previousY = px, py
            end
        end
        W.drawSeparatedRoutes(pieces, function(p, x0, y0, x1, y1)
            local style = p.style
            if not p.skipLanes then
                seg(x0, y0, x1, y1, style.width, style.col, style.alpha)
                if style.trail and not p.fixed then W.collectEstimate(style.trail, x0, y0, x1, y1) end
            end

            local dx, dy = x1 - x0, y1 - y0
            local len = math.sqrt(dx * dx + dy * dy)
            if style.current and len >= 0.01 then
                flowSegs[#flowSegs + 1] = { x0 = x0, y0 = -y0, ux = dx / len, uy = -dy / len, len = len, cum = flowTotal }
                flowTotal = flowTotal + len
                flowCol = style.col
            end
        end)
        if navPath and navPath.n >= 2 then
            local navEdge = { 0.01, 0.14, 0.18 }
            local navBody = { 0.08, 0.96, 0.88 }
            local navCore = { 0.90, 1.00, 1.00 }
            local hasReg = M.HasRegions(d)
            local shown = ns.state and ns.state.shownPage
            local pts = navPath.pts
            for k = 1, navPath.n - 1 do
                local a, b = pts[k], pts[k + 1]
                local aOk = (not hasReg) or (a.r3reg and a.r3reg == shown) or (not a.r3reg and a.page == shown)
                local bOk = (not hasReg) or (b.r3reg and b.r3reg == shown) or (not b.r3reg and b.page == shown)
                if aOk and bOk then
                    local x0, y0 = P(a.x, a.y, a.z)
                    local x1, y1 = P(b.x, b.y, b.z)
                    local outside = (x0 < 0 and x1 < 0) or (x0 > w and x1 > w) or (y0 < 0 and y1 < 0) or (y0 > h and y1 > h)
                    local dx, dy = x1 - x0, y1 - y0
                    local len = math.sqrt(dx * dx + dy * dy)
                    if len >= 0.5 then
                        if b.jump then
                            if not outside then
                                local ux, uy = dx / len, dy / len
                                local pos = 0
                                while pos < len do
                                    local se = math.min(len, pos + 6)
                                    estimateLine(x0 + ux * pos, y0 + uy * pos, x0 + ux * se, y0 + uy * se, 2.5, navBody, 0.85, 4)
                                    pos = pos + 11
                                end
                            end
                        else
                            if not outside then
                                estimateLine(x0, y0, x1, y1, 7.0, navEdge, 0.92, 3)
                                estimateLine(x0, y0, x1, y1, 4.5, navBody, 0.98, 4)
                                estimateLine(x0, y0, x1, y1, 1.6, navCore, 0.95, 5)
                            end
                            flowSegs[#flowSegs + 1] = { x0 = x0, y0 = -y0, ux = dx / len, uy = -dy / len, len = len, cum = flowTotal }
                            flowTotal = flowTotal + len
                            flowCol = navBody
                        end
                    end
                end
            end
        elseif trail then
            W.paintEstimate(trail, estimateLine)
        end
    end
    for n = nLines + 1, #lines do lines[n]:Hide() end
    pathFlow = flowCol and { segs = flowSegs, total = flowTotal,
                            col = { (flowCol[1] + 1) / 2, (flowCol[2] + 1) / 2, (flowCol[3] + 1) / 2 } } or nil
    W.renderPathFlow(pathFlow, pathDots, ink, ink, "ARTWORK")
    pathFlowDriver:SetShown(pathFlow ~= nil)

    local used = 0
    for i, step in ipairs(d.steps) do
        local p = v.marks[step.id]
        if p and ns.IsRouteStepVisibleOnFloor(step) then
            used = used + 1
            local b = markButton(used)
            local x, y = P(p[1], p[2], p[3])
            b:ClearAllPoints(); b:SetPoint("CENTER", ink, "TOPLEFT", x, -y)
            local done = ns.IsRouteStepCompleted(d, i)
            local selected = i == selectedIndex
            b.ring:SetShown(selected)
            b:SetFrameLevel(ink:GetFrameLevel() + (selected and 3 or 1))
            local atlas = W.markAtlasFor(step)
            local size = ns.SKULL_COLOR[atlas] and W.MAP_SKULL_SIZE or markSize
            b.icon:SetSize(size, size)
            b.back:SetSize(size + 1, size + 1)
            b.ring:SetSize(size + 4, size + 4)
            if not W.setMarkAtlas(b.icon, atlas) then b.icon:SetColorTexture(0.8, 0.2, 0.1, 1) end
            b.icon:SetDesaturated(done and true or false)
            b:SetAlpha(done and not selected and 0.55 or 1)

            local bn = ns.ResolveBossEncounterOrderIndex and ns.ResolveBossEncounterOrderIndex(d, i)
            local members = not done and ns.BossMembers(d, i)
            b.num:SetText(members or (bn and tostring(bn)) or "")
            local quest = step.quest and not done and step.kind ~= "object" and step.kind ~= "task"
            b.quest:SetShown(quest and W and W.setMarkAtlas(b.quest, QUEST_ATLAS) and true or false)
            b.d, b.index = d, i
            b:SetShown(x > -markSize and x < w + markSize and y > -markSize and y < h + markSize)
        end
    end
    for n = used + 1, #markBtns do markBtns[n]:Hide() end

    local qUsed = 0
    if qSpots then
        for _, spot in ipairs(qSpots) do
            if spot.p3 and W.showQuestSpot(spot, selectedQuest)
                and (not M.HasRegions(d) or spot.page == ns.state.shownPage) then
                qUsed = qUsed + 1
                local qb = questButton(qUsed)
                local x, y = P(spot.p3[1], spot.p3[2], spot.p3[3])
                qb:ClearAllPoints(); qb:SetPoint("CENTER", ink, "TOPLEFT", x, -y)
                qb:SetFrameLevel(ink:GetFrameLevel() + 6)
                local atlas = spot.kind == "npc" and (ns.MARK_ATLAS and ns.MARK_ATLAS.npc) or QUEST_ATLAS
                if not W.setMarkAtlas(qb.icon, atlas) then qb.icon:SetColorTexture(1, 0.85, 0.15, 1) end
                qb.d, qb.qid, qb.spot = d, selectedQuest, spot
                qb:SetShown(x > -markSize and x < w + markSize and y > -markSize and y < h + markSize)
            end
        end
    end
    for n = qUsed + 1, #questBtns do questBtns[n]:Hide() end
    if v.start and W.markKindShown("entrance") then
        local x, y = P(v.start[1], v.start[2], v.start[3])
        entryMark:ClearAllPoints(); entryMark:SetPoint("CENTER", ink, "TOPLEFT", x, -y)
        entryMark:Show()
    else
        entryMark:Hide()
    end
    drawPlayerLoc3D(d, v, false)
end

local function cursor()
    local s = frame:GetEffectiveScale()
    local x, y = GetCursorPosition()
    return x / s, y / s
end

local function dragTick()
    if not drag then return end
    local v = views(ns.state and ns.state.viewed)
    if not v then return end
    local x, y = cursor()
    local dx, dy = x - drag.x, y - drag.y
    if math.abs(dx) > 4 or math.abs(dy) > 4 then drag.moved = true end
    if drag.button == "LeftButton" then
        local k = (drag.k - math.floor(dx / STEP_PX + 0.5)) % v.n
        local t = math.max(0, math.min(#v.els - 1, drag.t - math.floor(dy / STEP_TILT_PX + 0.5)))
        if k ~= st.k or t ~= st.t then st.k, st.t = k, t; M.Draw() end
    else
        local px, py = drag.px + dx, drag.py - dy
        if math.abs(px - st.px) >= 1 or math.abs(py - st.py) >= 1 then st.px, st.py = px, py; M.Draw() end
    end
end

local function zoomAt(delta)
    local w, h, side, left, top = layout()
    local x, y = cursor()
    local fl, ft = frame:GetLeft() or 0, frame:GetTop() or 0
    local cxp, cyp = x - fl, ft - y
    local qx, qy = (cxp - left) / side, (cyp - top) / side
    local z = math.max(ZOOM_MIN, math.min(ZOOM_MAX, st.zoom * (delta > 0 and 1.25 or 0.8)))
    if z == st.zoom then return end
    st.zoom = z
    local side2 = math.min(w, h) * z
    st.px = cxp - qx * side2 - w / 2 + side2 / 2
    st.py = cyp - qy * side2 - h / 2 + side2 / 2
    if z <= ZOOM_MIN + 0.001 then st.px, st.py = 0, 0 end
    M.Draw()
end

local function saveAngle()
    local v = views(ns.state and ns.state.viewed)
    if st.key and v then
        ns.db.view3dAngle = ns.db.view3dAngle or {}
        ns.db.view3dAngle[st.key] = { st.k, st.t, v.els[st.t + 1] }
    end
end

local function defaultTilt(v)
    return math.max(0, math.min(#v.els - 1, v.tilt or math.floor(#v.els / 2)))
end

local function restoreTilt(v, key, saved)
    if type(saved) ~= "table" then return defaultTilt(v) end
    local degrees = tonumber(saved[3])
    local index = tonumber(saved[2])
    if not degrees and index then
        local angles = saved[3] == true and PREVIOUS_TILTS
            or (key == "rfc" and ORIGINAL_RAGEFIRE_TILTS or ORIGINAL_TILTS)
        degrees = angles[index + 1]
    end
    if not degrees then return defaultTilt(v) end
    local closest, distance = 0, math.huge
    for i, angle in ipairs(v.els) do
        local difference = math.abs(degrees - angle)
        if difference < distance then closest, distance = i - 1, difference end
    end
    return closest
end

function M.Attach(canvasFrame, reset2D)
    canvas, zoomReset = canvasFrame, reset2D
    frame = CreateFrame("Frame", nil, canvas)
    frame:SetAllPoints()
    frame:SetFrameLevel(canvas:GetFrameLevel() + 20)
    if frame.SetClipsChildren then frame:SetClipsChildren(true) end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 1)
    pic = frame:CreateTexture(nil, "BACKGROUND")
    ink = CreateFrame("Frame", nil, frame)
    ink:SetAllPoints()
    ink:SetFrameLevel(frame:GetFrameLevel() + 2)
    pathFlowDriver = CreateFrame("Frame", nil, ink)
    pathFlowDriver:SetScript("OnUpdate", function(self, elapsed)
        self.wait = (self.wait or 0) - elapsed
        if self.wait > 0 then return end
        self.wait = 0.033
        ns.DungeonRouteWindow.renderPathFlow(pathFlow, pathDots, ink, ink, "ARTWORK")
    end)
    pathFlowDriver:Hide()
    locDriver3D = CreateFrame("Frame", nil, ink)
    locDriver3D.wait = 0
    locDriver3D:SetScript("OnUpdate", function(self, elapsed)
        self.wait = self.wait - elapsed
        if self.wait > 0 then return end
        self.wait = 0.08
        local d = ns.state and ns.state.viewed
        local v = views(d)
        if not (d and v and d == ns.state.current and frame:IsShown()) then
            self:Hide()
            return
        end
        if ns.PlayerLocation and ns.PlayerLocation.Step then
            ns.PlayerLocation.Step()
        end
        drawPlayerLoc3D(d, v, true)
    end)
    locDriver3D:Hide()
    entryMark = ns.DungeonRouteWindow.createEntranceMark(ink)
    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseDown", function(_, button)
        local x, y = cursor()
        drag = { button = button, x = x, y = y, k = st.k, t = st.t, px = st.px, py = st.py, moved = false }
        frame:SetScript("OnUpdate", dragTick)
    end)
    frame:SetScript("OnMouseUp", function()
        local prev = drag
        drag = nil
        frame:SetScript("OnUpdate", nil)
        if prev and prev.button == "LeftButton" and not prev.moved
            and IsShiftKeyDown and IsShiftKeyDown()
            and ns.db and ns.db.showPlayerLoc ~= false
            and ns.PlayerLocation and ns.PlayerLocation.SetManualPoint3D then
            local d = ns.state and ns.state.viewed
            local v = views(d)
            if d and v and d == ns.state.current then
                local _, _, side, left, top = layout()
                local rx, ry, ux, uy, uz = basis(v, st.k, st.t)
                local fl, ft = frame:GetLeft() or 0, frame:GetTop() or 0
                local cx, cy = cursor()
                local cxp, cyp = cx - fl, ft - cy
                local regionKey = M.HasRegions(d) and (ns.state and ns.state.shownPage) or nil
                if ns.PlayerLocation.SetManualPoint3D(d, cxp, cyp, function(px, py, pz)
                    return project3D(v, side, left, top, rx, ry, ux, uy, uz, px, py, pz)
                end, regionKey) then
                    M.Draw()
                    return
                end
            end
        end
        saveAngle()
    end)
    frame:SetScript("OnHide", function() drag = nil; frame:SetScript("OnUpdate", nil) end)
    frame:SetScript("OnMouseWheel", function(_, delta) zoomAt(delta) end)
    frame:SetScript("OnSizeChanged", function() M.Draw() end)
    frame:Hide()

    fitBtn = CreateFrame("Button", nil, canvas, "BackdropTemplate")
    fitBtn:SetSize(64, 16)
    fitBtn:SetFrameLevel(frame:GetFrameLevel() + 6)
    local style = ns.DungeonRouteWindow and ns.DungeonRouteWindow.resolveDarkBackdrop
    if style then style(fitBtn, 0.94) end
    fitBtn.text = fitBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fitBtn.text:SetPoint("CENTER"); fitBtn.text:SetText(L.VIEW_RESET)
    fitBtn:SetScript("OnClick", function()
        local v = views(ns.state and ns.state.viewed)
        if not v then return end
        st.k, st.t = 0, defaultTilt(v)
        st.zoom, st.px, st.py = 1, 0, 0
        if ns.db.view3dAngle then ns.db.view3dAngle[st.key] = nil end
        M.Draw()
    end)
    fitBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.VIEW_RESET_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    fitBtn:SetScript("OnLeave", GameTooltip_Hide)
    fitBtn:Hide()

    local W = ns.DungeonRouteWindow
    toggleBtn = CreateFrame("Button", nil, canvas, "BackdropTemplate")
    toggleBtn:SetSize(48, 16)
    toggleBtn:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -5, -5)
    toggleBtn:SetFrameLevel(frame:GetFrameLevel() + 6)
    fitBtn:SetPoint("RIGHT", toggleBtn, "LEFT", -5, 0)
    if W and W.resolveDarkBackdrop then W.resolveDarkBackdrop(toggleBtn, 0.94) end
    local arrow = toggleBtn:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    arrow:SetSize(12, 12); arrow:SetPoint("RIGHT", -3, 0)
    toggleBtn.text = toggleBtn:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    toggleBtn.text:SetPoint("LEFT", 6, 0)
    local boxLight = toggleBtn:CreateTexture(nil, "HIGHLIGHT"); boxLight:SetAllPoints(); boxLight:SetColorTexture(1, 1, 1, 0.08)

    modeList = CreateFrame("Frame", nil, canvas, "BackdropTemplate")
    if W and W.applyPanelBackdrop then W.applyPanelBackdrop(modeList, 0.97) end
    modeList:SetFrameStrata("FULLSCREEN_DIALOG")
    modeList:SetPoint("TOPRIGHT", toggleBtn, "BOTTOMRIGHT", 0, -2)
    modeList:SetSize(64, 2 * 20 + 8)
    modeList:EnableMouse(true)
    modeList.rows = {}
    for index, is3d in ipairs({ false, true }) do
        local row = CreateFrame("Button", nil, modeList)
        row:SetSize(52, 20)
        row:SetPoint("TOPLEFT", 6, -4 - (index - 1) * 20)
        local rowLight = row:CreateTexture(nil, "HIGHLIGHT"); rowLight:SetAllPoints(); rowLight:SetColorTexture(1, 1, 1, 0.1)
        row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 4, 0)
        row.is3d = is3d
        row:SetScript("OnClick", function(self)
            modeList:Hide()
            if (ns.db.view3d and true or false) ~= self.is3d then
                ns.db.view3d = self.is3d
                ns.RefreshMap(true)
            end
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.is3d and L.VIEW_3D_TIP or L.VIEW_2D_TIP, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        modeList.rows[index] = row
    end
    modeList:Hide()
    toggleBtn:SetScript("OnClick", function()
        M.SyncModeBox()
        modeList:SetShown(not modeList:IsShown())
    end)
    toggleBtn:SetScript("OnEnter", function(self)
        if not ns.db.view3d then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L.VIEW_3D_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    toggleBtn:SetScript("OnLeave", GameTooltip_Hide)
    toggleBtn:SetScript("OnHide", function() modeList:Hide() end)
    toggleBtn:Hide()
end

function M.SyncModeBox()
    if not toggleBtn then return end
    local is3d = ns.db.view3d and true or false
    toggleBtn.text:SetText(is3d and "3D" or "2D")
    for _, row in ipairs(modeList and modeList.rows or {}) do
        local name = row.is3d and "3D" or "2D"
        if row.is3d == is3d then
            row.text:SetText("|cff55ff55> |r" .. name); row.text:SetTextColor(1, 0.82, 0)
        else
            row.text:SetText(name); row.text:SetTextColor(1, 1, 1)
        end
    end
end

function M.Sync(d, nextIndex)
    if not frame then return end
    lastNext = nextIndex
    local v = views(d)
    local hasMode = v ~= nil
    if zoomReset and toggleBtn:IsShown() ~= hasMode then
        zoomReset:ClearAllPoints()
        if hasMode then
            zoomReset:SetPoint("RIGHT", toggleBtn, "LEFT", -5, 0)
        else
            zoomReset:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -5, -5)
        end
    end
    toggleBtn:SetShown(hasMode)
    local active = M.Active(d)
    local keepView = ns.state and ns.state.keep3DView == d
    if ns.state then ns.state.keep3DView = nil end
    fitBtn:SetShown(active)
    if not v then modeList:Hide() end
    M.SyncModeBox()
    if not active then
        frame:Hide()
        return
    end
    local cameraKey = d.key
    local base = dungeonViews(d)
    if base and v ~= base then cameraKey = d.key .. ":" .. ns.state.shownPage end
    local focusChanged = ns.state.mapFocusSerial ~= st.focusSerial
    st.focusSerial = ns.state.mapFocusSerial
    if st.key ~= cameraKey then
        if st.key then
            cameraPositions[st.key] = { k = st.k, t = st.t, zoom = st.zoom, px = st.px, py = st.py }
        end
        st.key = cameraKey
        local camera = cameraPositions[cameraKey]
        if camera then
            st.k, st.t = camera.k, camera.t
            st.zoom, st.px, st.py = camera.zoom, camera.px, camera.py
        else
            local saved = ns.db.view3dAngle and ns.db.view3dAngle[cameraKey]
            st.k = (type(saved) == "table" and tonumber(saved[1]) or 0) % v.n
            st.t = restoreTilt(v, d.key, saved)
            st.zoom, st.px, st.py = 1, 0, 0
        end
        st.selected, st.selectedQuest, st.questSpot = nil, nil, nil
        if camera and not focusChanged then
            local W = ns.DungeonRouteWindow
            st.selected, st.selectedQuest = ns.state.selected, ns.state.selectedQuest
            st.questSpot = W and W.focusedQuestSpot and W.focusedQuestSpot(d, st.selectedQuest)
        end
    elseif focusChanged then
        st.selected, st.selectedQuest, st.questSpot = nil, nil, nil
    elseif keepView then
        st.selected = ns.state.selected
    end
    frame:Show()
    M.Draw()
end
