--===========================================================================
-- BayzUI - Dungeon Guide
-- UI/OfficialMap.lua : Built-in WoW client illustrated dungeon map view mode
--   Renders native 4x3 FileDataID dungeon artwork (0 added addon textures)
--   with live route polylines, Dijkstra nav path (walk/drop/portal/floor),
--   clickable boss pins, 3D GPS player arrow, and party member dots.
--===========================================================================
local _, ns = ...

local O = {}
ns.OfficialMapView = O

local ART_W, ART_H = 1002, 668
local TILE_COLS, TILE_ROWS = 4, 3
local TILE_PX = 256
local ZOOM_MIN, ZOOM_MAX = 1.0, 4.0

local canvas, frame, tileLayer, ink, floorBar, floorPrev, floorNext, floorText
local tiles = {}
local lines, nLines = {}, 0
local markBtns = {}
local playerRing, playerMark, locDriver
local partyDots = {}
local st = { key = nil, floorIdx = 1, zoom = 1.0, px = 0, py = 0, manualFloor = false }
local drag

local NAV_COLORS = {
    walk   = { 0.08, 0.96, 0.88 },
    drop   = { 1.00, 0.66, 0.14 },
    portal = { 0.78, 0.42, 1.00 },
    floor  = { 0.36, 0.82, 1.00 },
}
local COL_DONE     = { 0.52, 0.52, 0.52 }
local COL_ROUTE    = { 0.92, 0.72, 0.25 }
local COL_OUTLINE  = { 0, 0, 0 }
local COL_NAV_EDGE = { 0.01, 0.14, 0.18 }
local COL_NAV_CORE = { 0.92, 1, 1 }
local CHECK_TEX = "Interface\\RaidFrame\\ReadyCheck-Ready"

local function recOf(d)
    return d and ns.OfficialMaps and ns.OfficialMaps.Get and ns.OfficialMaps.Get(d.key) or nil
end

function O.Available(d)
    return recOf(d) ~= nil
end

function O.Active(d)
    return ns.db and ns.db.viewOfficial == true and O.Available(d) or false
end

local function layout()
    local w = (frame and frame:GetWidth()) or 380
    local h = (frame and frame:GetHeight()) or 380
    if w <= 1 then w = 380 end
    if h <= 1 then h = 380 end
    local fitScale = math.min(w / ART_W, h / ART_H)
    local sc = fitScale * st.zoom
    local rw, rh = ART_W * sc, ART_H * sc
    local left = (w - rw) * 0.5 + st.px
    local top = (h - rh) * 0.5 + st.py
    return w, h, sc, rw, rh, left, top
end

local function getLine(idx)
    local ln = lines[idx]
    if not ln then
        ln = ink:CreateLine(nil, "ARTWORK")
        lines[idx] = ln
    end
    return ln
end

local function putLine(x0, y0, x1, y1, w, col, a, sub)
    nLines = nLines + 1
    local ln = getLine(nLines)
    if ln.SetDrawLayer then ln:SetDrawLayer("ARTWORK", sub or 2) end
    ln:SetThickness(w)
    ln:SetColorTexture(col[1], col[2], col[3], a)
    ln:SetStartPoint("TOPLEFT", ink, x0, -y0)
    ln:SetEndPoint("TOPLEFT", ink, x1, -y1)
    ln:Show()
end

local function putDashed(x0, y0, x1, y1, w, col, a, sub)
    local dx, dy = x1 - x0, y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.8 then return end
    local ux, uy = dx / len, dy / len
    local pos = 0
    while pos < len do
        local se = math.min(len, pos + 6)
        putLine(x0 + ux * pos, y0 + uy * pos, x0 + ux * se, y0 + uy * se, w, col, a, sub)
        pos = pos + 11
    end
end

local function getSubWidget(b, key)
    if not b then return nil end
    local v = (type(b) == "table") and rawget(b, key) or b[key]
    if type(v) == "table" or type(v) == "userdata" then return v end
    return nil
end

local function hideMarkerMedallion(b)
    local bg = getSubWidget(b, "medallionBg")
    if bg then bg:Hide() end
    local p = getSubWidget(b, "portrait")
    if p then p:Hide() end
    local fr = getSubWidget(b, "medallionFrame")
    if fr then fr:Hide() end
    local tr = getSubWidget(b, "tierRing")
    if tr then tr:Hide() end
end

local function applyMarkerPortrait(W, b, d, index, step, baseSize, done, selected)
    if W and W.applyPortraitToMarker then
        local ok, applied, actualSize = pcall(W.applyPortraitToMarker, b, d, index, step, baseSize, done, selected)
        if ok then
            local drawSize = tonumber(actualSize) or baseSize
            if applied then
                b._isPortrait = true
                local tr = getSubWidget(b, "tierRing")
                if tr then tr:Hide() end
                return true, drawSize
            end
            b._isPortrait = false
            hideMarkerMedallion(b)
            return false, drawSize
        end
    end
    b._isPortrait = false
    hideMarkerMedallion(b)
    return false, baseSize
end

local function getMarkBtn(idx)
    local b = markBtns[idx]
    if b then return b end
    local W = ns.DungeonRouteWindow
    local mTex = W and W.MEDALLION_TEX
    local sz = (W and W.MAP_MARK_SIZE) or 18
    b = CreateFrame("Button", nil, ink)
    b:SetSize(sz, sz)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.medallionBg = false
    b.portrait = false
    b.medallionFrame = false
    b.tierRing = false
    b._isPortrait = false
    b._savedLevel = false
    b._ax = false
    b._ay = false
    if W and W.applyCircularMask then
        b.ring = W.applyCircularMask(b, "BACKGROUND", sz + 4)
        b.ring:SetVertexColor(1, 0.82, 0.25, 0.95)
        b.ring:Hide()
        b.hoverRing = W.applyCircularMask(b, "BACKGROUND", sz + 6, 1)
        b.hoverRing:SetVertexColor(0.48, 0.90, 1.0, 0.72)
        b.hoverRing:Hide()
        b.back = W.applyCircularMask(b, "BORDER", sz + 1, 1)
        b.back:SetVertexColor(0, 0, 0, 0.78)
        b.checkBg = W.applyCircularMask(b, "OVERLAY", 15, 4)
        b.checkBg:ClearAllPoints()
        b.checkBg:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 1)
        b.checkBg:SetVertexColor(0.05, 0.14, 0.08, 0.94)
        b.checkBg:Hide()
    else
        b.checkBg = b:CreateTexture(nil, "OVERLAY", nil, 4)
        if mTex and mTex.bg then b.checkBg:SetTexture(mTex.bg) end
        b.checkBg:SetSize(15, 15)
        b.checkBg:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 1)
        b.checkBg:SetVertexColor(0.20, 0.55, 0.30, 0.95)
        b.checkBg:Hide()
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("CENTER")
    b.icon:SetSize(sz, sz)
    b.numBg = b:CreateTexture(nil, "OVERLAY", nil, 4)
    if mTex and mTex.numBg then b.numBg:SetTexture(mTex.numBg) end
    b.numBg:SetSize(14, 14)
    b.numBg:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 1)
    b.numBg:Hide()
    b.num = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if b.num.SetDrawLayer then b.num:SetDrawLayer("OVERLAY", 5) end
    b.num:SetPoint("CENTER", b.numBg, "CENTER", 0, 0)
    local face = b.num.GetFont and b.num:GetFont()
    if face then b.num:SetFont(face, 9, "OUTLINE") end
    b.num:SetTextColor(1, 0.94, 0.55)
    b.check = b:CreateTexture(nil, "OVERLAY", nil, 5)
    b.check:SetTexture(CHECK_TEX)
    b.check:SetSize(13, 13)
    b.check:SetPoint("CENTER", b.checkBg, "CENTER", 0, 0)
    b.check:Hide()
    b.doneX = b:CreateTexture(nil, "OVERLAY", nil, 4)
    b.doneX:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    b.doneX:SetSize(12, 12)
    b.doneX:SetPoint("CENTER")
    b.doneX:SetVertexColor(1.0, 0.25, 0.22, 0.94)
    b.doneX:Hide()
    b:SetScript("OnEnter", function(self)
        if self.hoverRing and not (self.ring and self.ring:IsShown()) then self.hoverRing:Show() end
        if self._isPortrait == true then
            if self.SetScale then pcall(self.SetScale, self, 1.18) end
            if type(self._ax) == "number" and type(self._ay) == "number" then
                self:ClearAllPoints()
                self:SetPoint("CENTER", ink, "TOPLEFT", self._ax / 1.18, self._ay / 1.18)
            end
            local curLvl = self.GetFrameLevel and self:GetFrameLevel() or nil
            if type(curLvl) == "number" and self.SetFrameLevel then
                if type(self._savedLevel) ~= "number" then self._savedLevel = curLvl end
                self:SetFrameLevel(self._savedLevel + 12)
            end
        end
        local W2 = ns.DungeonRouteWindow
        if W2 and W2.stepTooltip and self.d and self.index then
            W2.stepTooltip(self, self.d, self.index)
        end
    end)
    b:SetScript("OnLeave", function(self)
        if self.hoverRing then self.hoverRing:Hide() end
        if self.SetScale then pcall(self.SetScale, self, 1.0) end
        if type(self._ax) == "number" and type(self._ay) == "number" then
            self:ClearAllPoints()
            self:SetPoint("CENTER", ink, "TOPLEFT", self._ax, self._ay)
        end
        if type(self._savedLevel) == "number" and self.SetFrameLevel then
            self:SetFrameLevel(self._savedLevel)
            self._savedLevel = false
        end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)
    b:SetScript("OnClick", function(self, button)
        local W2 = ns.DungeonRouteWindow
        if W2 and W2.stepClick and self.d and self.index then
            W2.stepClick(self.d, self.index, button)
        end
    end)
    b:SetScript("OnHide", function(self)
        if self.hoverRing then self.hoverRing:Hide() end
        if self.SetScale then pcall(self.SetScale, self, 1.0) end
        if type(self._savedLevel) == "number" and self.SetFrameLevel then
            self:SetFrameLevel(self._savedLevel)
            self._savedLevel = false
        end
        if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == self and GameTooltip_Hide then
            GameTooltip_Hide()
        end
    end)
    markBtns[idx] = b
    return b
end

local function hideLoc()
    if ns.RoomGuide then ns.RoomGuide.Hide("official") end
    if playerRing then playerRing:Hide() end
    if playerMark then playerMark:Hide() end
    for i = 1, #partyDots do partyDots[i]:Hide() end
end

local function drawTiles(floorRec, sc, left, top)
    local fids = floorRec and floorRec.tiles
    if not fids then return end
    local idx = 0
    for r = 0, TILE_ROWS - 1 do
        for c = 0, TILE_COLS - 1 do
            idx = idx + 1
            local tex = tiles[idx]
            if not tex then
                tex = tileLayer:CreateTexture(nil, "BACKGROUND")
                if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false) end
                if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
                tiles[idx] = tex
            end
            local tw = math.min(TILE_PX, ART_W - c * TILE_PX)
            local th = math.min(TILE_PX, ART_H - r * TILE_PX)
            tex:ClearAllPoints()
            tex:SetTexture(fids[idx])
            tex:SetTexCoord(0, tw / TILE_PX, 0, th / TILE_PX)
            tex:SetPoint("TOPLEFT", tileLayer, "TOPLEFT", left + c * TILE_PX * sc, -(top + r * TILE_PX * sc))
            tex:SetSize(tw * sc, th * sc)
            tex:Show()
        end
    end
end

local function drawPlayerAndParty(d, floorRec, rw, rh, left, top, w, h)
    local W = ns.DungeonRouteWindow
    local loc = ns.PlayerLocation
    local OM = ns.OfficialMaps
    if not (d == (ns.state and ns.state.current) and loc and loc.GetEstimate and OM
        and ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false and not (ns.state and ns.state.edit)) then
        hideLoc()
        if locDriver then locDriver:Hide() end
        return
    end
    local est = loc.GetEstimate(d)
    if not (est and est.active) then
        hideLoc()
        if locDriver then locDriver:Hide() end
        return
    end
    if locDriver then locDriver:Show() end

    local roomShown = false
    if ns.RoomGuide then
        local pageMap = recOf(d) and recOf(d).pageMap
        roomShown = ns.RoomGuide.Paint("official", ink, "BORDER", est, function(run, _, _, x, y, z)
            local idx = pageMap and pageMap[run.page]
            if idx and idx ~= st.floorIdx then return nil end
            local ru, rv = OM.ProjectScene(d.key, floorRec, x, y, z)
            if not (ru and rv) or ru < 0 or ru > 1 or rv < 0 or rv > 1 then return nil end
            return left + ru * rw, top + rv * rh
        end, floorRec, left, top, rw)
        if st.room ~= est.room or st.roomFor ~= d then
            st.room, st.roomFor = est.room, d
            ns.RoomGuide.Sync()
        end
    end
    local u, v = OM.ProjectScene(d.key, floorRec, est.x, est.y, est.z)
    if not roomShown and u and v and u >= -0.05 and u <= 1.05 and v >= -0.05 and v <= 1.05 then
        local px, py = left + u * rw, top + v * rh
        if not playerMark and W and W.createPlayerLocWidgets then
            playerRing, playerMark = W.createPlayerLocWidgets(ink, ink:GetFrameLevel() + 7)
        end
        if playerMark and W and W.stylePlayerLocWidgets then
            local nav = loc.GetNavPath and loc.GetNavPath(d)
            local useLiveDir = (est.source == "gps3d" or est.liveFacing == true)
            local dx = (useLiveDir and est.dirX) or (nav and nav.dirX) or est.dirX or 0
            local dy = (useLiveDir and est.dirY) or (nav and nav.dirY) or est.dirY or 0
            local u2, v2 = OM.ProjectScene(d.key, floorRec, est.x + dx * 10, est.y + dy * 10, est.z)
            local rot = 0
            if u2 and v2 then
                rot = math.atan2(-((u2 - u) * rw), -((v2 - v) * rh))
            end
            local b = floorRec.bounds
            local ydW = math.max(1, (b[4] - b[3]))
            local diam = (est.radiusYd or 10) * (rw / ydW) * 2
            W.stylePlayerLocWidgets(playerRing, playerMark, ink, px, -py, diam, rot, est)
        end
    else
        if playerRing then playerRing:Hide() end
        if playerMark then playerMark:Hide() end
    end

    local shownPeers = 0
    if loc.GetPartyEstimates and ns.db.sharePlayerLoc ~= false and W and W.createPartyLocDot and W.stylePartyLocDot then
        local peers, pCount = loc.GetPartyEstimates(d)
        for i = 1, (pCount or 0) do
            local peer = peers[i]
            local pu, pv = OM.ProjectScene(d.key, floorRec, peer.x, peer.y, peer.z)
            if pu and pv and pu >= 0 and pu <= 1 and pv >= 0 and pv <= 1 then
                shownPeers = shownPeers + 1
                local dot = partyDots[shownPeers]
                if not dot then
                    dot = W.createPartyLocDot(ink, ink:GetFrameLevel() + 7)
                    partyDots[shownPeers] = dot
                end
                local rot = nil
                local pdx, pdy = peer.dirX, peer.dirY
                if (pdx == nil or pdy == nil) and peer.heading ~= nil then
                    pdx, pdy = -math.cos(peer.heading), -math.sin(peer.heading)
                end
                if pdx ~= nil and pdy ~= nil then
                    local pu2, pv2 = OM.ProjectScene(d.key, floorRec, peer.x + pdx * 10, peer.y + pdy * 10, peer.z)
                    if pu2 and pv2 then
                        rot = math.atan2(-((pu2 - pu) * rw), -((pv2 - pv) * rh))
                    end
                elseif peer.dirU ~= nil and peer.dirV ~= nil then
                    rot = math.atan2(-peer.dirU, -peer.dirV)
                end
                W.stylePartyLocDot(dot, ink, left + pu * rw, -(top + pv * rh), peer, rot)
            end
        end
    end
    for i = shownPeers + 1, #partyDots do partyDots[i]:Hide() end
end

function O.Draw()
    local d = ns.state and ns.state.viewed
    local rec = recOf(d)
    if not (frame and rec and frame:IsShown()) then return end
    local floors = rec.floors
    if not floors or #floors == 0 then return end
    if st.floorIdx < 1 or st.floorIdx > #floors then st.floorIdx = 1 end
    local floorRec = floors[st.floorIdx]

    local w, h, sc, rw, rh, left, top = layout()
    drawTiles(floorRec, sc, left, top)

    local OM = ns.OfficialMaps
    local W = ns.DungeonRouteWindow
    local function P(sx, sy, sz)
        local u, v = OM.ProjectScene(d.key, floorRec, sx, sy, sz)
        if not u or not v then return nil, nil end
        return left + u * rw, top + v * rh, u, v
    end

    -- 1. Route lines from LocationAnchors 3D polylines
    nLines = 0
    local anc = ns.LocationAnchors and ns.LocationAnchors[d.key]
    local routeMode = ns.GetRouteMode and ns.GetRouteMode() or (ns.db and ns.db.showPath == false and "off" or "all")
    local showPath = routeMode ~= "off"
    local byId = d.stepIndexById
    if not byId then
        byId = {}
        for i, s in ipairs(d.steps or {}) do byId[s.id] = i end
        d.stepIndexById = byId
    end

    local loc = ns.PlayerLocation
    local targetIdx = (ns.state and ns.state.selected) or (ns.ResolveNextIncompleteStep and ns.ResolveNextIncompleteStep(d))
    local navPath = nil
    if showPath and loc and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false then
        if d == (ns.state and ns.state.current) and loc.GetNavPath then
            navPath = loc.GetNavPath(d, targetIdx)
        elseif targetIdx and loc.GetNavPathFromStart then
            navPath = loc.GetNavPathFromStart(d, targetIdx)
        end
    end

    if showPath and (routeMode ~= "boss" or not navPath) and anc and anc.legs then
        for _, lg in ipairs(anc.legs) do
            local pts = lg.pts
            local pCount = pts and #pts or 0
            local si = byId[lg.to]
            local done = si and ns.IsRouteStepCompleted and ns.IsRouteStepCompleted(d, si)
            local col = done and COL_DONE or (W and W.pathColor and si and W.pathColor(si)) or COL_ROUTE
            local alpha = navPath and (done and 0.20 or 0.36) or (done and 0.35 or 0.78)
            if pCount >= 12 then
                local px, py, pu, pv = P(pts[4], pts[5], pts[6])
                for j = 7, pCount - 5, 6 do
                    local qx, qy, qu, qv = P(pts[j + 3], pts[j + 4], pts[j + 5])
                    if px and qx and pu >= -0.05 and pu <= 1.05 and pv >= -0.05 and pv <= 1.05
                        and qu >= -0.05 and qu <= 1.05 and qv >= -0.05 and qv <= 1.05 then
                        local dx, dy = qx - px, qy - py
                        if dx * dx + dy * dy >= 4 then
                            putLine(px, py, qx, qy, 3.6, COL_OUTLINE, alpha * 0.5, 1)
                            putLine(px, py, qx, qy, 2.0, col, alpha, 2)
                            px, py, pu, pv = qx, qy, qu, qv
                        end
                    else
                        px, py, pu, pv = qx, qy, qu, qv
                    end
                end
            end
        end
    end

    -- 2. Live Dijkstra shortest path (distinguishing walk / drop / portal / floor!)
    if navPath and navPath.n and navPath.n >= 2 then
        local pts = navPath.pts
        for k = 1, navPath.n - 1 do
            local a, b = pts[k], pts[k + 1]
            local x0, y0, u0, v0 = P(a.x, a.y, a.z)
            local x1, y1, u1, v1 = P(b.x, b.y, b.z)
            if x0 and x1 and u0 >= -0.08 and u0 <= 1.08 and v0 >= -0.08 and v0 <= 1.08
                and u1 >= -0.08 and u1 <= 1.08 and v1 >= -0.08 and v1 <= 1.08 then
                local ek = b.edgeKind or (b.jump and 2 or 0)
                if ek == 1 then
                    putDashed(x0, y0, x1, y1, 3.2, NAV_COLORS.drop, 0.96, 4)
                elseif ek == 2 then
                    putDashed(x0, y0, x1, y1, 3.0, NAV_COLORS.portal, 0.94, 4)
                elseif ek == 3 then
                    putDashed(x0, y0, x1, y1, 2.8, NAV_COLORS.floor, 0.90, 4)
                else
                    putLine(x0, y0, x1, y1, 6.2, COL_NAV_EDGE, 0.90, 3)
                    putLine(x0, y0, x1, y1, 3.6, NAV_COLORS.walk, 0.98, 4)
                    putLine(x0, y0, x1, y1, 1.3, COL_NAV_CORE, 0.95, 5)
                end
            end
        end
    end
    for i = nLines + 1, #lines do lines[i]:Hide() end

    -- 3. Boss & Step pins
    local v3 = ns.Views3D and ns.Views3D[d.key]
    local used = 0
    local selIdx = ns.state and ns.state.selected
    for i, step in ipairs(d.steps or {}) do
        local stepVisible = (not ns.IsRouteStepVisibleOnFloor) or ns.IsRouteStepVisibleOnFloor(step)
        local m3 = stepVisible and v3 and v3.marks and v3.marks[step.id] or nil
        if stepVisible and not m3 and anc and anc.steps and anc.steps[step.id] then
            local sa = anc.steps[step.id]
            m3 = { sa.x, sa.y, sa.z }
        end
        if m3 then
            local px, py, u, v = P(m3[1], m3[2], m3[3])
            if px and u >= 0.01 and u <= 0.99 and v >= 0.01 and v <= 0.99 then
                used = used + 1
                local b = getMarkBtn(used)
                local done = ns.IsRouteStepCompleted and ns.IsRouteStepCompleted(d, i)
                local selected = (i == selIdx)
                local atlas = W and W.markAtlasFor and W.markAtlasFor(step) or "skull-gold"
                local baseSize = (ns.SKULL_COLOR and ns.SKULL_COLOR[atlas] and W and W.MAP_SKULL_SIZE) or (W and W.MAP_MARK_SIZE) or 14
                local usedPortrait, drawSize = applyMarkerPortrait(W, b, d, i, step, baseSize, done, selected)
                local baseLevel = ink:GetFrameLevel() + (selected and 5 or 2)
                b._ax, b._ay = px, -py
                b:SetSize(math.max(baseSize, drawSize), math.max(baseSize, drawSize))
                if b.SetScale then pcall(b.SetScale, b, 1.0) end
                b:ClearAllPoints()
                b:SetPoint("CENTER", ink, "TOPLEFT", px, -py)
                local isHover = b:IsShown() and b.IsMouseOver and b:IsMouseOver() and true or false
                if b.ring then b.ring:SetShown(selected) end
                if b.hoverRing and (selected or not isHover) then b.hoverRing:Hide() end
                local hoverScale = (isHover and usedPortrait) and 1.18 or 1.0
                b._savedLevel = (isHover and usedPortrait) and baseLevel or false
                b:SetFrameLevel(baseLevel + ((isHover and usedPortrait) and 12 or 0))
                if hoverScale ~= 1.0 then
                    if b.SetScale then pcall(b.SetScale, b, hoverScale) end
                    b:ClearAllPoints()
                    b:SetPoint("CENTER", ink, "TOPLEFT", px / hoverScale, -py / hoverScale)
                end
                local ringSize = usedPortrait and math.max(drawSize + 8, math.floor(drawSize * 1.24 + 0.5)) or (drawSize + 4)
                if b.back then
                    b.back:SetSize(drawSize + 1, drawSize + 1)
                    if b.back.SetShown then
                        b.back:SetShown(not usedPortrait)
                    elseif usedPortrait then
                        if b.back.Hide then b.back:Hide() end
                    else
                        if b.back.Show then b.back:Show() end
                    end
                end
                if b.ring then b.ring:SetSize(ringSize, ringSize) end
                if b.hoverRing then b.hoverRing:SetSize(ringSize + 2, ringSize + 2) end
                if usedPortrait then
                    if b.icon and b.icon.Hide then b.icon:Hide() end
                else
                    b.icon:SetSize(drawSize, drawSize)
                    if b.icon.Show then b.icon:Show() end
                    if not (W and W.setMarkAtlas and W.setMarkAtlas(b.icon, atlas)) then
                        b.icon:SetColorTexture(0.85, 0.25, 0.15, 1)
                    end
                    if b.icon.SetDesaturated then pcall(b.icon.SetDesaturated, b.icon, done and true or false) end
                end
                b:SetAlpha((not usedPortrait and done and not selected) and 0.65 or 1)
                if b.doneX then
                    local dxSz = math.max(12, math.floor(drawSize * 0.64 + 0.5))
                    if b.doneX.SetSize then b.doneX:SetSize(dxSz, dxSz) end
                    b.doneX:SetShown((not usedPortrait) and done and step.kind == "boss")
                end
                local showCheck = usedPortrait and done and true or false
                if b.checkBg then b.checkBg:SetShown(showCheck) end
                if b.check then b.check:SetShown(showCheck) end
                local bn = ns.ResolveBossEncounterOrderIndex and ns.ResolveBossEncounterOrderIndex(d, i)
                local numText = (usedPortrait and done) and "" or (bn and tostring(bn) or "")
                b.num:SetText(numText)
                if b.numBg then
                    local showNumBg = usedPortrait and (numText ~= "")
                    b.numBg:SetShown(showNumBg)
                    if showNumBg then
                        local pillSz = (#numText >= 2) and 16 or 14
                        b.numBg:SetSize(pillSz, pillSz)
                    end
                end
                b.d, b.index = d, i
                b:Show()
            end
        end
    end
    for i = used + 1, #markBtns do
        local mb = markBtns[i]
        if mb.SetScale then pcall(mb.SetScale, mb, 1.0) end
        mb._savedLevel = false
        mb:Hide()
    end

    -- 4. Player arrow & party dots
    drawPlayerAndParty(d, floorRec, rw, rh, left, top, w, h)

    -- 5. Floor switcher bar
    if floorBar then
        if #floors > 1 then
            local nm = (floorRec and floorRec.name and ns.GetLocalizedText and ns.GetLocalizedText(floorRec.name))
                or (floorRec and floorRec.name and floorRec.name.en) or ""
            local label = ("%s (%d/%d)"):format(nm, st.floorIdx, #floors)
            local ovBtn = W and W.getOverlayButton and W.getOverlayButton() or nil
            local ovW = 0
            if ovBtn and (not ovBtn.IsShown or ovBtn:IsShown()) then
                local ow = ovBtn.GetWidth and ovBtn:GetWidth() or nil
                ovW = (type(ow) == "number" and ow > 0) and ow or 64
            end
            local rightReserve = ovW > 0 and (ovW + 11) or 6
            local maxBarW = math.max(88, math.min(196, math.floor(w - 6 - rightReserve)))
            floorText:SetText(label)
            local textW = (floorText.GetStringWidth and floorText:GetStringWidth()) or 0
            if type(textW) ~= "number" or textW <= 0 then textW = #label * 6 end
            local wantW = math.ceil(textW) + 50
            if wantW > maxBarW and maxBarW < 132 then
                label = ("%d/%d"):format(st.floorIdx, #floors)
                floorText:SetText(label)
                textW = (floorText.GetStringWidth and floorText:GetStringWidth()) or 0
                if type(textW) ~= "number" or textW <= 0 then textW = #label * 6 end
                wantW = math.ceil(textW) + 50
            end
            local barW = math.max(88, math.min(maxBarW, wantW))
            floorBar:SetWidth(barW)
            floorBar:ClearAllPoints()
            floorBar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 6, 5)
            floorBar:Show()
        else
            floorBar:Hide()
        end
    end
end

function O.Attach(canvasFrame)
    if frame then return end
    canvas = canvasFrame
    local W = ns.DungeonRouteWindow

    frame = CreateFrame("Frame", nil, canvas)
    frame:SetAllPoints()
    frame:SetFrameLevel(canvas:GetFrameLevel() + 21)
    if frame.SetClipsChildren then frame:SetClipsChildren(true) end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.05, 0.04, 1)
    tileLayer = CreateFrame("Frame", nil, frame)
    tileLayer:SetAllPoints()
    ink = CreateFrame("Frame", nil, frame)
    ink:SetAllPoints()
    ink:SetFrameLevel(frame:GetFrameLevel() + 3)

    frame:EnableMouse(true)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        local z = math.max(ZOOM_MIN, math.min(ZOOM_MAX, st.zoom * (delta > 0 and 1.25 or 0.8)))
        if z ~= st.zoom then
            st.zoom = z
            if z <= ZOOM_MIN + 0.001 then st.px, st.py = 0, 0 end
            O.Draw()
        end
    end)
    -- "I'm here": the nearest route spot to the click on the floor that is shown.
    local function pinHere(x, y)
        local d = ns.state and ns.state.viewed
        local rec = recOf(d)
        local floorRec = rec and rec.floors and rec.floors[st.floorIdx]
        local fl, ft = frame:GetLeft(), frame:GetTop()
        if not (floorRec and fl and ft and ns.PlayerLocation and ns.PlayerLocation.SetManualPoint3D) then return end
        local _, _, _, rw, rh, left, top = layout()
        if ns.PlayerLocation.SetManualPoint3D(d, x - fl, ft - y, function(sx, sy, sz)
            local u, v = ns.OfficialMaps.ProjectScene(d.key, floorRec, sx, sy, sz)
            if not (u and v) or u < 0 or u > 1 or v < 0 or v > 1 then return nil end
            return left + u * rw, top + v * rh
        end) then
            ns.RoomGuide.SetPicking(false)
            O.Draw()
        end
    end
    local function dragTick()
        if not drag then return end
        local nx, ny = 0, 0
        if type(GetCursorPosition) == "function" then nx, ny = GetCursorPosition() end
        local s2 = frame:GetEffectiveScale() or 1
        if s2 <= 0 then s2 = 1 end
        local ddx, ddy = nx / s2 - drag.x, ny / s2 - drag.y
        if math.abs(ddx) > 4 or math.abs(ddy) > 4 then drag.moved = true end
        if (math.abs(ddx) > 4 or math.abs(ddy) > 4) and ns.db and ns.db.followPlayer and ns.SetFollowPlayer then
            ns.SetFollowPlayer(false, true)
        end
        st.px = drag.px + ddx
        st.py = drag.py - ddy
        O.Draw()
    end
    frame:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then
            st.zoom, st.px, st.py = 1.0, 0, 0
            O.Draw()
            return
        end
        local cx, cy = 0, 0
        if type(GetCursorPosition) == "function" then cx, cy = GetCursorPosition() end
        local sc = frame:GetEffectiveScale() or 1
        if sc <= 0 then sc = 1 end
        drag = { x = cx / sc, y = cy / sc, px = st.px, py = st.py, button = button }
        frame:SetScript("OnUpdate", dragTick)
    end)
    frame:SetScript("OnMouseUp", function()
        local prev = drag
        drag = nil
        frame:SetScript("OnUpdate", nil)
        if prev and not prev.moved and ns.RoomGuide and ns.RoomGuide.WantsClick(prev.button) then
            pinHere(prev.x, prev.y)
        end
    end)
    frame:SetScript("OnHide", function()
        drag = nil
        frame:SetScript("OnUpdate", nil)
        if locDriver then locDriver:Hide() end
    end)
    frame:SetScript("OnSizeChanged", function() O.Draw() end)
    frame:Hide()

    locDriver = CreateFrame("Frame", nil, ink)
    locDriver.wait = 0
    locDriver:SetScript("OnUpdate", function(self, elapsed)
        self.wait = self.wait - (elapsed or 0.05)
        if self.wait > 0 then return end
        self.wait = 0.033
        local d = ns.state and ns.state.viewed
        if not (d and d == (ns.state and ns.state.current) and frame:IsShown()) then
            self:Hide()
            return
        end
        if ns.PlayerLocation and ns.PlayerLocation.Step then ns.PlayerLocation.Step() end
        local est = ns.PlayerLocation and ns.PlayerLocation.GetEstimate and ns.PlayerLocation.GetEstimate(d)
        local needFullDraw = false
        local needPlayerOnly = false
        local prevFloor = st.floorIdx
        local rec = recOf(d)
        if not st.manualFloor and ns.db and ns.db.autoFloor and ns.OfficialMaps and ns.OfficialMaps.ResolveFloorIndex then
            if est and est.active and (est.source == "gps3d" or est.free2d) then
                local idx = ns.OfficialMaps.ResolveFloorIndex(d.key, est.page, est.x, est.y, est.z)
                if idx and idx ~= prevFloor then st.floorIdx = idx; needFullDraw = true end
            end
        end
        local floorRec = rec and rec.floors and (rec.floors[st.floorIdx] or rec.floors[1])
        local w, h, _, rw, rh, left, top = layout()
        if ns.db and ns.db.followPlayer == true and not drag and est and est.active and floorRec and ns.OfficialMaps and ns.OfficialMaps.ProjectScene then
            local nx, ny = ns.OfficialMaps.ProjectScene(d.key, floorRec, est.x, est.y, est.z)
            if nx and ny and w > 0 and h > 0 then
                local ex = w * 0.5 - (left + nx * rw)
                local ey = h * 0.5 - (top + ny * rh)
                if ex * ex + ey * ey >= 100.0 then
                    st.px = st.px + ex * 0.15
                    st.py = st.py + ey * 0.15
                    needFullDraw = true
                end
            end
        end
        if est and est.active and self._room ~= est.room then
            self._room = est.room
            needFullDraw = true
        end
        if est and est.active then
            local lx, ly, ldu, ldv = est.x or 0, est.y or 0, est.dirU or 0, est.dirV or -1
            if not self._lx or ((lx - self._lx) ^ 2 + (ly - self._ly) ^ 2) >= 0.09
                or ((ldu - (self._ldu or 0)) ^ 2 + (ldv - (self._ldv or -1)) ^ 2) >= 0.0008 then
                self._lx, self._ly, self._ldu, self._ldv = lx, ly, ldu, ldv
                needPlayerOnly = true
            end
            if not self._navX or ((lx - self._navX) ^ 2 + (ly - self._navY) ^ 2) >= 100.0 then
                self._navX, self._navY = lx, ly
                needFullDraw = true
            end
        elseif self._lx ~= nil then
            self._lx, self._ly, self._ldu, self._ldv = nil, nil, nil, nil
            self._navX, self._navY = nil, nil
            needFullDraw = true
        end
        if needFullDraw then
            O.Draw()
        elseif needPlayerOnly and floorRec then
            drawPlayerAndParty(d, floorRec, rw, rh, left, top, w, h)
        end
        self._cardWait = (self._cardWait or 0) - 0.033
        if self._cardWait <= 0 then
            self._cardWait = 0.25
            if ns.DungeonRouteWindow and ns.DungeonRouteWindow.refreshCardNavInfo then
                ns.DungeonRouteWindow.refreshCardNavInfo(d)
            end
        end
    end)
    locDriver:Hide()

    -- Floor switcher bar (bottom-left of official map)
    floorBar = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    floorBar:SetSize(196, 20)
    floorBar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 6, 5)
    floorBar:SetFrameLevel(ink:GetFrameLevel() + 8)
    if W and W.resolveDarkBackdrop then W.resolveDarkBackdrop(floorBar, 0.92) end
    floorPrev = CreateFrame("Button", nil, floorBar)
    floorPrev:SetSize(20, 18); floorPrev:SetPoint("LEFT", 2, 0)
    local pHl = floorPrev:CreateTexture(nil, "HIGHLIGHT"); pHl:SetAllPoints(); pHl:SetColorTexture(1, 1, 1, 0.12)
    floorPrev.t = floorPrev:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    floorPrev.t:SetPoint("CENTER"); floorPrev.t:SetText("<")
    floorPrev:SetScript("OnClick", function()
        local rec = recOf(ns.state and ns.state.viewed)
        if not rec then return end
        st.floorIdx = ((st.floorIdx - 2) % #rec.floors) + 1
        st.manualFloor = true
        O.Draw()
    end)
    floorNext = CreateFrame("Button", nil, floorBar)
    floorNext:SetSize(20, 18); floorNext:SetPoint("RIGHT", -2, 0)
    local nHl = floorNext:CreateTexture(nil, "HIGHLIGHT"); nHl:SetAllPoints(); nHl:SetColorTexture(1, 1, 1, 0.12)
    floorNext.t = floorNext:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    floorNext.t:SetPoint("CENTER"); floorNext.t:SetText(">")
    floorNext:SetScript("OnClick", function()
        local rec = recOf(ns.state and ns.state.viewed)
        if not rec then return end
        st.floorIdx = (st.floorIdx % #rec.floors) + 1
        st.manualFloor = true
        O.Draw()
    end)
    floorText = floorBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    floorText:SetPoint("LEFT", floorPrev, "RIGHT", 2, 0)
    floorText:SetPoint("RIGHT", floorNext, "LEFT", -2, 0)
    floorText:SetJustifyH("CENTER")
    if floorText.SetWordWrap then floorText:SetWordWrap(false) end
    floorBar:Hide()
end

function O.SetFloor(idx)
    local rec = recOf(ns.state and ns.state.viewed)
    if not (rec and rec.floors and idx >= 1 and idx <= #rec.floors) then return end
    st.floorIdx = idx
    st.manualFloor = true
    if frame and frame:IsShown() then O.Draw() end
end

function O.GetState()
    return st
end

function O.CenterOnPlayer(d, est)
    local rec = recOf(d)
    if not (frame and rec and est and est.active) then return false end
    st.manualFloor = false
    if ns.OfficialMaps and ns.OfficialMaps.ResolveFloorIndex then
        local idx = ns.OfficialMaps.ResolveFloorIndex(d.key, est.page, est.x, est.y, est.z)
        if idx then st.floorIdx = idx end
    end
    local floorRec = rec.floors and (rec.floors[st.floorIdx] or rec.floors[1])
    if floorRec and ns.OfficialMaps and ns.OfficialMaps.ProjectScene then
        local nx, ny = ns.OfficialMaps.ProjectScene(d.key, floorRec, est.x, est.y, est.z)
        if nx and ny then
            local w, h, _, rw, rh, left, top = layout()
            if w > 0 and h > 0 then
                local px, py = left + nx * rw, top + ny * rh
                st.px = st.px + (w * 0.5 - px)
                st.py = st.py + (h * 0.5 - py)
            end
        end
    end
    if frame:IsShown() then O.Draw() end
    return true
end

function O.Sync(d)
    if not frame then return end
    local active = O.Active(d)
    if not active then
        frame:Hide()
        return
    end
    if st.key ~= d.key then
        st.key = d.key
        st.zoom, st.px, st.py = 1.0, 0, 0
        st.manualFloor = false
        st.lastShownPage = nil
    end
    local shownPage = ns.state and ns.state.shownPage
    if shownPage ~= st.lastShownPage then
        st.lastShownPage = shownPage
        st.manualFloor = false
    end
    if not st.manualFloor and ns.OfficialMaps and ns.OfficialMaps.ResolveFloorIndex then
        local est = (d == (ns.state and ns.state.current) and ns.PlayerLocation and ns.PlayerLocation.GetEstimate)
            and ns.PlayerLocation.GetEstimate(d) or nil
        local idx = ns.OfficialMaps.ResolveFloorIndex(
            d.key,
            (est and est.page) or shownPage,
            est and est.x, est and est.y, est and est.z
        )
        if idx then st.floorIdx = idx end
    end
    frame:Show()
    O.Draw()
end
