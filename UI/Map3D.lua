local _, ns = ...
local L = ns.L

local M = {}
ns.Map3D = M

local VIEW_PATH = "Interface\\AddOns\\BayzUI-DungeonGuide\\Views3D\\"
local STEP_PX = 24
local STEP_TILT_PX = 42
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
local last3DPanAt, last3DRedrawAt, last3DSensorAt
local last3DPx, last3DPy, last3DRot, last3DDiam, last3DClose
local CHECK_TEX = "Interface\\RaidFrame\\ReadyCheck-Ready"
local COL_DONE_3D   = { 0.55, 0.55, 0.55 }
local COL_NAV_EDGE  = { 0.01, 0.14, 0.18 }
local COL_NAV_BODY  = { 0.08, 0.96, 0.88 }
local COL_NAV_CORE  = { 0.90, 1.00, 1.00 }
local COL_NAV_DROP  = { 1.00, 0.66, 0.14 }
local COL_NAV_PORTAL = { 0.78, 0.42, 1.00 }
local COL_NAV_FLOOR = { 0.36, 0.82, 1.00 }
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

local function isPlayerLocEnabled()
    if ns.IsPlayerLocEnabled then return ns.IsPlayerLocEnabled() end
    return (ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false) and true or false
end

function M.Active(d)
    if ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d) then
        return false
    end
    if ns.db and ns.db.viewOfficial == true then
        return false
    end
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
    local ln = lines[nLines]
    if not ln then ln = ink:CreateLine(nil, "ARTWORK"); lines[nLines] = ln end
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

local function markButton(i)
    local b = markBtns[i]
    if b then return b end
    b = CreateFrame("Button", nil, ink)
    local W = ns.DungeonRouteWindow
    local size = W.MAP_MARK_SIZE
    b:SetSize(size, size)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.medallionBg = false
    b.portrait = false
    b.medallionFrame = false
    b.tierRing = false
    b._isPortrait = false
    b._savedLevel = false
    b._savedAlpha = false
    b._ax = false
    b._ay = false
    b.ring = W.applyCircularMask(b, "BACKGROUND", size + 4)
    b.ring:SetVertexColor(1, 0.82, 0.25, 0.95)
    b.ring:Hide()
    b.hoverRing = W.applyCircularMask(b, "BACKGROUND", size + 6, 1)
    b.hoverRing:SetVertexColor(0.48, 0.90, 1.0, 0.72)
    b.hoverRing:Hide()
    b.back = W.applyCircularMask(b, "BORDER", size + 1, 1)
    b.back:SetVertexColor(0, 0, 0, 0.7)
    b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetPoint("CENTER")

    b.numBg = b:CreateTexture(nil, "OVERLAY", nil, 4)
    b.numBg:SetTexture((W and W.MEDALLION_TEX and W.MEDALLION_TEX.numBg) or "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\MedallionNumBg")
    b.numBg:SetSize(14, 14)
    b.numBg:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 1)
    b.numBg:Hide()
    b.num = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if b.num.SetDrawLayer then b.num:SetDrawLayer("OVERLAY", 5) end
    b.num:SetPoint("CENTER", b.numBg, "CENTER", 0, 0)
    do local face = b.num:GetFont(); if face then b.num:SetFont(face, 9, "OUTLINE") end end
    b.num:SetTextColor(1, 0.94, 0.55)
    b.quest = b:CreateTexture(nil, "OVERLAY", nil, 5)
    b.quest:SetSize(7.5, 9); b.quest:SetPoint("CENTER", b, "TOPRIGHT", 1, 1)
    b.quest:Hide()
    b.checkBg = W.applyCircularMask(b, "OVERLAY", 15, 4)
    b.checkBg:ClearAllPoints()
    b.checkBg:SetPoint("CENTER", b, "BOTTOMRIGHT", -1, 1)
    b.checkBg:SetVertexColor(0.05, 0.14, 0.08, 0.94)
    b.checkBg:Hide()
    b.check = b:CreateTexture(nil, "OVERLAY", nil, 5)
    b.check:SetTexture(CHECK_TEX)
    b.check:SetSize(13, 13)
    b.check:SetPoint("CENTER", b.checkBg, "CENTER", 0, 0)
    b.check:Hide()
    b.doneX = b:CreateTexture(nil, "OVERLAY", nil, 4)
    b.doneX:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    b.doneX:SetSize(12, 12); b.doneX:SetPoint("CENTER")
    b.doneX:SetVertexColor(1.0, 0.25, 0.22, 0.94)
    b.doneX:Hide()
    b:SetScript("OnEnter", function(self)
        if self.hoverRing and not (self.ring and self.ring:IsShown()) then self.hoverRing:Show() end
        if rawget(self, "_isPortrait") == true then
            if self.SetScale then pcall(self.SetScale, self, 1.18) end
            local ax, ay = rawget(self, "_ax"), rawget(self, "_ay")
            if type(ax) == "number" and type(ay) == "number" then
                self:ClearAllPoints()
                self:SetPoint("CENTER", ink, "TOPLEFT", ax / 1.18, ay / 1.18)
            end
            local curLvl = self.GetFrameLevel and self:GetFrameLevel() or nil
            if type(curLvl) == "number" and self.SetFrameLevel then
                if type(rawget(self, "_savedLevel")) ~= "number" then self._savedLevel = curLvl end
                self:SetFrameLevel(self._savedLevel + 12)
            end
        end
        self._savedAlpha = (self.GetAlpha and self:GetAlpha()) or 1
        self:SetAlpha(1)
        local W = ns.DungeonRouteWindow
        if W and W.stepTooltip and self.d then W.stepTooltip(self, self.d, self.index) end
    end)
    b:SetScript("OnLeave", function(self)
        if self.hoverRing then self.hoverRing:Hide() end
        if self.SetScale then pcall(self.SetScale, self, 1.0) end
        local ax, ay = rawget(self, "_ax"), rawget(self, "_ay")
        if type(ax) == "number" and type(ay) == "number" then
            self:ClearAllPoints()
            self:SetPoint("CENTER", ink, "TOPLEFT", ax, ay)
        end
        local savedLvl = rawget(self, "_savedLevel")
        if type(savedLvl) == "number" and self.SetFrameLevel then
            self:SetFrameLevel(savedLvl)
            self._savedLevel = false
        end
        local savedAlpha = rawget(self, "_savedAlpha")
        if type(savedAlpha) == "number" then self:SetAlpha(savedAlpha); self._savedAlpha = false end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)
    b:SetScript("OnClick", function(self, button)
        local W = ns.DungeonRouteWindow
        if W and W.stepClick and self.d then W.stepClick(self.d, self.index, button) end
    end)
    b:SetScript("OnHide", function(self)
        if self.hoverRing then self.hoverRing:Hide() end
        if self.SetScale then pcall(self.SetScale, self, 1.0) end
        local savedLvl = rawget(self, "_savedLevel")
        if type(savedLvl) == "number" and self.SetFrameLevel then
            self:SetFrameLevel(savedLvl)
            self._savedLevel = false
        end
        local savedAlpha = rawget(self, "_savedAlpha")
        if type(savedAlpha) == "number" then
            self:SetAlpha(savedAlpha)
            self._savedAlpha = false
        end
        if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == self and GameTooltip_Hide then
            GameTooltip_Hide()
        end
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
    if ns.RoomGuide then ns.RoomGuide.Hide("map3d") end
    if playerRing3D then playerRing3D:Hide() end
    if playerMark3D then playerMark3D:Hide() end
    last3DPx, last3DPy, last3DRot, last3DDiam, last3DClose = nil, nil, nil, nil, nil
    for i = 1, #partyDots3D do partyDots3D[i]:Hide() end
end

local function project3D(v, side, left, top, rx, ry, ux, uy, uz, x, y, z)
    local cx, cy, cz, half = v.center[1], v.center[2], v.center[3], v.half
    local dx, dy, dz = x - cx, y - cy, ((z or cz) - cz) * (v.zScale or 1)
    local sx = (dx * rx + dy * ry) / half
    local sy = (dx * ux + dy * uy + dz * uz) / half
    return left + (sx + 1) / 2 * side, top + (1 - sy) / 2 * side
end

local tryManualPin3D

local function drawPlayerLoc3D(d, v, fromTick)
    local W = ns.DungeonRouteWindow
    local now = (type(GetTime) == "function" and GetTime()) or 0
    if W and W.syncFindMeSensorDot and ((not fromTick) or (not last3DSensorAt) or (now - last3DSensorAt) >= 0.40 or now < last3DSensorAt) then
        last3DSensorAt = now
        W.syncFindMeSensorDot()
    end
    local loc = ns and ns.PlayerLocation
    if not (frame and ink and v and frame:IsShown() and W and W.stylePlayerLocWidgets
        and loc and loc.GetEstimate and isPlayerLocEnabled()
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

    local roomShown = false
    if ns.RoomGuide then
        roomShown = ns.RoomGuide.Paint("map3d", ink, "BORDER", est, function(run, _, _, x, y, z)
            if hasReg and run.r3reg ~= shown and (run.r3reg or run.page ~= shown) then return nil end
            return project3D(v, side, left, top, rx, ry, ux, uy, uz, x, y, z)
        end, shown, left, top, side * 65536 + st.k * 256 + st.t)
        if not fromTick or st.room ~= est.room then
            st.room = est.room
            ns.RoomGuide.Sync()
        end
    end

    if roomShown then
        if playerRing3D then playerRing3D:Hide() end
        if playerMark3D then playerMark3D:Hide() end
    elseif regionOk then
        local px, py = project3D(v, side, left, top, rx, ry, ux, uy, uz, est.x, est.y, est.z)
        if fromTick and ns.db and ns.db.followPlayer == true and not drag and w > 0 and h > 0 then
            local ex, ey = w * 0.5 - px, h * 0.5 - py
            if ex * ex + ey * ey >= 100.0 then
                if not last3DPanAt or (now - last3DPanAt) >= 0.066 or now < last3DPanAt then
                    last3DPanAt = now
                    st.px = st.px + ex * 0.15
                    st.py = st.py + ey * 0.15
                    M.Draw()
                    return
                end
            end
        end
        if px >= -24 and px <= w + 24 and py >= -24 and py <= h + 24 then
            if not playerMark3D and W.createPlayerLocWidgets then
                playerRing3D, playerMark3D = W.createPlayerLocWidgets(ink, ink:GetFrameLevel() + 7)
                if playerMark3D and playerMark3D.SetScript then
                    playerMark3D:SetScript("OnMouseUp", function(_, button)
                        if (button == "RightButton" or (button == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown()))
                            and tryManualPin3D then
                            tryManualPin3D()
                        end
                    end)
                end
            end
            if playerMark3D then
                local useLiveDir = (est.source == "gps3d" or est.liveFacing == true)
                local nav = nil
                if not (useLiveDir and est.dirX and est.dirY and est.dirZ) and loc.GetNavPath then
                    nav = loc.GetNavPath(d)
                end
                local dx = (useLiveDir and est.dirX) or (nav and nav.dirX) or est.dirX or 0
                local dy = (useLiveDir and est.dirY) or (nav and nav.dirY) or est.dirY or 0
                local dz = (useLiveDir and est.dirZ) or (nav and nav.dirZ) or est.dirZ or 0
                local hx, hy = project3D(v, side, left, top, rx, ry, ux, uy, uz,
                    est.x + dx * 12, est.y + dy * 12, est.z + dz * 12)
                local rot = math.atan2(-(hx - px), -(hy - py))
                local pxPerYd = side / (2 * v.half)
                local diam = (est.radiusYd or 12) * pxPerYd * 2
                local isClose = est.close == true
                local changed = (not fromTick) or (not playerMark3D:IsShown())
                    or (not last3DPx) or math.abs(px - last3DPx) >= 0.35 or math.abs(py - last3DPy) >= 0.35
                    or math.abs(rot - (last3DRot or 0)) >= 0.015 or math.abs(diam - (last3DDiam or 0)) >= 0.5
                    or (last3DClose ~= isClose)
                if changed then
                    last3DPx, last3DPy, last3DRot, last3DDiam, last3DClose = px, py, rot, diam, isClose
                    W.stylePlayerLocWidgets(playerRing3D, playerMark3D, ink, px, -py, diam, rot, est)
                end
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
        for i = 1, (pCount or 0) do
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
                    local rot = nil
                    local pdx, pdy, pdz = peer.dirX, peer.dirY, peer.dirZ or 0
                    if (pdx == nil or pdy == nil) and peer.heading ~= nil then
                        pdx, pdy, pdz = -math.cos(peer.heading), -math.sin(peer.heading), 0
                    end
                    if pdx ~= nil and pdy ~= nil then
                        local hx, hy = project3D(v, side, left, top, rx, ry, ux, uy, uz,
                            peer.x + pdx * 12, peer.y + pdy * 12, peer.z + pdz * 12)
                        rot = math.atan2(-(hx - px), -(hy - py))
                    elseif peer.dirU ~= nil and peer.dirV ~= nil then
                        rot = math.atan2(-peer.dirU, -peer.dirV)
                    end
                    W.stylePartyLocDot(dot, ink, px, -py, peer, rot)
                end
            end
        end
    end
    for i = shownPeers + 1, #partyDots3D do partyDots3D[i]:Hide() end

    local distYd = est.distYd or 0
    if last3DLocLeg ~= est.leg or not last3DLocDist or math.abs(distYd - last3DLocDist) >= 10 then
        if fromTick then
            if not last3DRedrawAt or (now - last3DRedrawAt) >= 0.22 or now < last3DRedrawAt then
                last3DLocLeg, last3DLocDist = est.leg, distYd
                last3DRedrawAt = now
                M.Draw()
            end
        else
            last3DLocLeg, last3DLocDist = est.leg, distYd
            last3DRedrawAt = now
        end
    elseif not fromTick then
        last3DRedrawAt = now
    end
end

local drawCtx = {
    cx = 0, cy = 0, cz = 0, half = 1, zScale = 1,
    rx = 1, ry = 0, ux = 0, uy = 1, uz = 0,
    side = 1, left = 0, top = 0,
    pieces = {}, piecePool = {}, prevPieceN = 0,
    stylePool = {},
    flowSegs = {}, flowPool = {}, prevFlowN = 0,
    flowObj = nil, flowN = 0, flowTotal = 0, flowCol = nil,
    W = nil,
}
drawCtx.flowObj = { segs = drawCtx.flowSegs, total = 0, col = { 0, 0, 0 } }

local function P(x, y, z)
    local c = drawCtx
    local dx, dy, dz = x - c.cx, y - c.cy, ((z or c.cz) - c.cz) * c.zScale
    local sx = (dx * c.rx + dy * c.ry) / c.half
    local sy = (dx * c.ux + dy * c.uy + dz * c.uz) / c.half
    return c.left + (sx + 1) * 0.5 * c.side, c.top + (1 - sy) * 0.5 * c.side
end

local function draw3DSeparatedSeg(p, x0, y0, x1, y1)
    local c = drawCtx
    local style = p.style
    if not p.skipLanes then
        seg(x0, y0, x1, y1, style.width, style.col, style.alpha)
        if style.trail and not p.fixed then c.W.collectEstimate(style.trail, x0, y0, x1, y1) end
    end

    local dx, dy = x1 - x0, y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if style.current and len >= 0.01 then
        local fn = c.flowN + 1
        c.flowN = fn
        local fslot = c.flowPool[fn]
        if not fslot then fslot = {}; c.flowPool[fn] = fslot end
        fslot.x0, fslot.y0 = x0, -y0
        fslot.ux, fslot.uy = dx / len, -dy / len
        fslot.len, fslot.cum = len, c.flowTotal
        c.flowSegs[fn] = fslot
        c.flowTotal = c.flowTotal + len
        c.flowCol = style.col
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
    local ctx = drawCtx
    ctx.cx, ctx.cy, ctx.cz, ctx.half, ctx.zScale = v.center[1], v.center[2], v.center[3], v.half, v.zScale or 1
    ctx.rx, ctx.ry, ctx.ux, ctx.uy, ctx.uz = rx, ry, ux, uy, uz
    ctx.side, ctx.left, ctx.top = side, left, top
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
            local margin = markSize + 12
            if x < margin or x > w - margin or y < margin or y > h - margin then
                local dx, dy = w / 2 - x, h / 2 - y
                st.px, st.py = st.px + dx, st.py + dy
                left, top = left + dx, top + dy
                ctx.left, ctx.top = left, top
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
                        ctx.left, ctx.top = left, top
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
        for i = 1, #tiles do
            local tile = tiles[i]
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
    ctx.flowN, ctx.flowTotal, ctx.flowCol = 0, 0, nil
    local byId = d.stepIndexById
    if not byId then
        byId = {}
        for i, s in ipairs(d.steps) do byId[s.id] = i end
        d.stepIndexById = byId
    end
    local routeMode = ns.GetRouteMode and ns.GetRouteMode() or (ns.db.showPath == false and "off" or "all")
    local showPath = routeMode ~= "off" and W and W.pathCurrentTo
    if showPath then
        local loc = ns and ns.PlayerLocation
        local navPath = (d == ns.state.current and not ns.state.edit and isPlayerLocEnabled()
            and loc and loc.GetNavPath) and loc.GetNavPath(d, selectedIndex or lastNext) or nil
        local bossOnly = (routeMode == "boss")
        local trail = (not navPath) and W.routeEstimate and W.routeEstimate(d, v.route, nil, v) or nil
        if trail then
            trail.x, trail.y = P(trail.x, trail.y, trail.z)
            if trail.x < 0 or trail.x > w or trail.y < 0 or trail.y > h then trail = nil end
        end
        local currentTo, picked, also = W.pathCurrentTo(d, v.route, lastNext, byId)
        local drawPieces, drawPiecePool, drawStylePool = ctx.pieces, ctx.piecePool, ctx.stylePool
        local pieceN, styleN = 0, 0
        local previousTo, previousX, previousY
        if not (bossOnly and navPath) then
            local route = v.route
            local steps = d.steps
            local minSegSq = MIN_SEG_PX * MIN_SEG_PX
            local tracked = v.routeFromTrackedPath
            local cx, cy, cz, half, zScale = ctx.cx, ctx.cy, ctx.cz, ctx.half, ctx.zScale
            local halfSide = 0.5 * side
            for li = 1, #route do
                local leg = route[li]
                local to = leg.to
                local skipBossFilter = bossOnly and (to ~= currentTo and not (also ~= nil and also[to] == true))
                local gapFromX, gapFromY
                if previousTo == to and leg.gap and not leg.noGapConnector and previousX then
                    gapFromX, gapFromY = previousX, previousY
                end
                if previousTo ~= to or leg.gap then previousX, previousY = nil, nil end
                previousTo = to
                local i = byId[to]
                local step = i and steps[i]
                if not skipBossFilter and step and ns.IsRouteStepVisibleOnFloor(step) then
                    local done = ns.IsRouteStepCompleted(d, i)
                    local current = (not navPath) and (to == currentTo or (also ~= nil and also[to] == true)) and (picked or not done)
                    if current then done = false end
                    local col = done and COL_DONE_3D or W.pathColor(i)
                    local a = navPath and (done and 0.18 or 0.36) or (done and 0.3 or (current and 0.95 or 0.6))
                    local width = current and 3.5 or 2
                    styleN = styleN + 1
                    local style = drawStylePool[styleN]
                    if not style then style = {}; drawStylePool[styleN] = style end
                    style.current = current
                    style.col = col
                    style.alpha = a
                    style.width = width
                    style.trail = (trail and trail.leg == leg) and trail or nil

                    local p = leg.p
                    local first, px, py = 4
                    if previousX then
                        first, px, py = 1, previousX, previousY
                    else
                        local dx0, dy0, dz0 = p[1] - cx, p[2] - cy, ((p[3] or cz) - cz) * zScale
                        px = left + ((dx0 * rx + dy0 * ry) / half + 1) * halfSide
                        py = top + (1 - (dx0 * ux + dy0 * uy + dz0 * uz) / half) * halfSide
                    end
                    if gapFromX then
                        local gdx, gdy = px - gapFromX, py - gapFromY
                        local glen = math.sqrt(gdx * gdx + gdy * gdy)
                        local gOutside = (gapFromX < 0 and px < 0) or (gapFromX > w and px > w)
                            or (gapFromY < 0 and py < 0) or (gapFromY > h and py > h)
                        if glen >= 6 and not gOutside then
                            local dash, skip, pos = 6, 5, 0
                            local ux, uy = gdx / glen, gdy / glen
                            local dw = width - 0.5
                            if dw < 1.5 then dw = 1.5 end
                            local da = a * 0.78
                            while pos < glen do
                                local segEnd = pos + dash
                                if segEnd > glen then segEnd = glen end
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
                        local dx3, dy3, dz3 = p[j] - cx, p[j + 1] - cy, ((p[j + 2] or cz) - cz) * zScale
                        local qx = left + ((dx3 * rx + dy3 * ry) / half + 1) * halfSide
                        local qy = top + (1 - (dx3 * ux + dy3 * uy + dz3 * uz) / half) * halfSide
                        local broken = false
                        if tracked and j > 3 then
                            local bdz = p[j + 2] - p[j - 1]
                            if bdz > 25 or bdz < -25 then
                                local bdx, bdy = p[j] - p[j - 3], p[j + 1] - p[j - 2]
                                if bdx * bdx + bdy * bdy < 25 then broken = true end
                            end
                        end
                        local dx, dy = qx - px, qy - py
                        local lengthSq = dx * dx + dy * dy
                        if broken then
                            px, py = qx, qy
                        elseif j == last or lengthSq >= minSegSq then
                            local outside = (px < 0 and qx < 0) or (px > w and qx > w) or (py < 0 and qy < 0) or (py > h and qy > h)
                            pieceN = pieceN + 1
                            local slot = drawPiecePool[pieceN]
                            if not slot then slot = {}; drawPiecePool[pieceN] = slot end
                            slot.x0, slot.y0 = px, py
                            slot.x1, slot.y1 = qx, qy
                            slot.step = i
                            slot.style = style
                            slot.skipLanes = outside
                            slot.fixed = (j == 1)
                            slot.dashed = nil
                            slot.dashPhase = nil
                            drawPieces[pieceN] = slot
                            px, py = qx, qy
                        end
                    end
                    previousX, previousY = px, py
                end
            end
        end
        for i = pieceN + 1, ctx.prevPieceN do drawPieces[i] = nil end
        ctx.prevPieceN = pieceN
        ctx.W = W
        W.drawSeparatedRoutes(drawPieces, draw3DSeparatedSeg)
        if navPath and navPath.n >= 2 then
            local hasReg = M.HasRegions(d)
            local shown = ns.state and ns.state.shownPage
            local pts = navPath.pts
            local flowPool, flowSegs = ctx.flowPool, ctx.flowSegs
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
                        local ek = b.edgeKind or (b.jump and 2 or 0)
                        if ek ~= 0 or b.jump then
                            if not outside then
                                local col = (ek == 1 and COL_NAV_DROP) or (ek == 2 and COL_NAV_PORTAL) or (ek == 3 and COL_NAV_FLOOR) or COL_NAV_BODY
                                local ux, uy = dx / len, dy / len
                                local pos = 0
                                while pos < len do
                                    local se = pos + 6
                                    if se > len then se = len end
                                    estimateLine(x0 + ux * pos, y0 + uy * pos, x0 + ux * se, y0 + uy * se, 3.0, col, 0.92, 4)
                                    pos = pos + 11
                                end
                            end
                        else
                            if not outside then
                                estimateLine(x0, y0, x1, y1, 7.0, COL_NAV_EDGE, 0.92, 3)
                                estimateLine(x0, y0, x1, y1, 4.5, COL_NAV_BODY, 0.98, 4)
                                estimateLine(x0, y0, x1, y1, 1.6, COL_NAV_CORE, 0.95, 5)
                            end
                            local fn = ctx.flowN + 1
                            ctx.flowN = fn
                            local fslot = flowPool[fn]
                            if not fslot then fslot = {}; flowPool[fn] = fslot end
                            fslot.x0, fslot.y0 = x0, -y0
                            fslot.ux, fslot.uy = dx / len, -dy / len
                            fslot.len, fslot.cum = len, ctx.flowTotal
                            flowSegs[fn] = fslot
                            ctx.flowTotal = ctx.flowTotal + len
                            ctx.flowCol = COL_NAV_BODY
                        end
                    end
                end
            end
        elseif trail then
            W.paintEstimate(trail, estimateLine)
        end
    end
    for n = nLines + 1, #lines do lines[n]:Hide() end
    local flowSegs = ctx.flowSegs
    for i = ctx.flowN + 1, ctx.prevFlowN do flowSegs[i] = nil end
    ctx.prevFlowN = ctx.flowN
    if ctx.flowCol then
        local fObj = ctx.flowObj
        local fc = ctx.flowCol
        fObj.total = ctx.flowTotal
        fObj.col[1] = (fc[1] + 1) * 0.5
        fObj.col[2] = (fc[2] + 1) * 0.5
        fObj.col[3] = (fc[3] + 1) * 0.5
        pathFlow = fObj
    else
        pathFlow = nil
    end
    W.renderPathFlow(pathFlow, pathDots, ink, ink, "ARTWORK")
    pathFlowDriver:SetShown(pathFlow ~= nil)

    local used = 0
    for i, step in ipairs(d.steps) do
        local p = v.marks[step.id]
        if p and ns.IsRouteStepVisibleOnFloor(step) then
            used = used + 1
            local b = markButton(used)
            local x, y = P(p[1], p[2], p[3])
            local done = ns.IsRouteStepCompleted(d, i)
            local selected = i == selectedIndex
            local atlas = W.markAtlasFor(step)
            local baseSize = ns.SKULL_COLOR[atlas] and W.MAP_SKULL_SIZE or markSize
            local usedPortrait, size = applyMarkerPortrait(W, b, d, i, step, baseSize, done, selected)
            local baseLevel = ink:GetFrameLevel() + (selected and 3 or 1)
            b._ax, b._ay = x, -y
            if b.SetSize then b:SetSize(math.max(markSize, size), math.max(markSize, size)) end
            if b.SetScale then pcall(b.SetScale, b, 1.0) end
            b:ClearAllPoints(); b:SetPoint("CENTER", ink, "TOPLEFT", x, -y)
            b.ring:SetShown(selected)
            local isHover = (not b.IsShown or b:IsShown()) and b.IsMouseOver and b:IsMouseOver() and true or false
            if b.hoverRing and (selected or not isHover) then b.hoverRing:Hide() end
            local hoverScale = (isHover and usedPortrait) and 1.18 or 1.0
            b._savedLevel = (isHover and usedPortrait) and baseLevel or false
            b:SetFrameLevel(baseLevel + ((isHover and usedPortrait) and 12 or 0))
            if hoverScale ~= 1.0 then
                if b.SetScale then pcall(b.SetScale, b, hoverScale) end
                b:ClearAllPoints(); b:SetPoint("CENTER", ink, "TOPLEFT", x / hoverScale, -y / hoverScale)
            end
            local ringSize = usedPortrait and math.max(size + 8, math.floor(size * 1.24 + 0.5)) or (size + 4)
            if b.back then
                b.back:SetSize(size + 1, size + 1)
                if b.back.SetShown then
                    b.back:SetShown(not usedPortrait)
                elseif usedPortrait then
                    if b.back.Hide then b.back:Hide() end
                else
                    if b.back.Show then b.back:Show() end
                end
            end
            b.ring:SetSize(ringSize, ringSize)
            if b.hoverRing then b.hoverRing:SetSize(ringSize + 2, ringSize + 2) end
            if usedPortrait then
                if b.icon and b.icon.Hide then b.icon:Hide() end
            else
                b.icon:SetSize(size, size)
                if b.icon.Show then b.icon:Show() end
                if not W.setMarkAtlas(b.icon, atlas) then b.icon:SetColorTexture(0.8, 0.2, 0.1, 1) end
                b.icon:SetDesaturated(done and true or false)
            end
            b._savedAlpha = false
            b:SetAlpha((not usedPortrait and done and not selected) and 0.65 or 1)
            if b.doneX then
                local dxSz = math.max(12, math.floor(size * 0.64 + 0.5))
                if b.doneX.SetSize then b.doneX:SetSize(dxSz, dxSz) end
                b.doneX:SetShown((not usedPortrait) and done and step.kind == "boss")
            end
            local showCheck = usedPortrait and done and true or false
            if b.checkBg then b.checkBg:SetShown(showCheck) end
            if b.check then b.check:SetShown(showCheck) end

            local bn = ns.ResolveBossEncounterOrderIndex and ns.ResolveBossEncounterOrderIndex(d, i)
            local members = not done and ns.BossMembers(d, i)
            local numText = (usedPortrait and done) and "" or (members or (bn and tostring(bn)) or "")
            b.num:SetText(numText)
            if b.numBg then
                local showNumBg = usedPortrait and (numText ~= "")
                b.numBg:SetShown(showNumBg)
                if showNumBg then
                    local pillSz = (#numText >= 2) and 16 or 14
                    b.numBg:SetSize(pillSz, pillSz)
                end
            end
            local quest = step.quest and not done and step.kind ~= "object" and step.kind ~= "task"
            b.quest:SetShown(quest and W and W.setMarkAtlas(b.quest, QUEST_ATLAS) and true or false)
            ns.QuestColors.Dots(b, d, step, done)
            b.d, b.index = d, i
            local pad = math.max(markSize, size)
            b:SetShown(x > -pad and x < w + pad and y > -pad and y < h + pad)
        end
    end
    for n = used + 1, #markBtns do
        local mb = markBtns[n]
        if mb.SetScale then pcall(mb.SetScale, mb, 1.0) end
        mb._savedLevel = false
        mb:Hide()
    end

    local qUsed = 0
    for _, entry in ipairs(ns.QuestColors.Spots(d)) do
        local spot = entry.spot
        if spot.p3 and (not M.HasRegions(d) or spot.page == ns.state.shownPage) then
            qUsed = qUsed + 1
            local qb = questButton(qUsed)
            ns.QuestColors.PaintPin(qb, entry)
            local x, y = P(spot.p3[1], spot.p3[2], spot.p3[3])
            x = x + entry.shift
            local scale = qb:GetScale()
            qb:ClearAllPoints(); qb:SetPoint("CENTER", ink, "TOPLEFT", x / scale, -y / scale)
            qb:SetFrameLevel(ink:GetFrameLevel() + 6)
            local atlas = spot.kind == "npc" and (ns.MARK_ATLAS and ns.MARK_ATLAS.npc) or QUEST_ATLAS
            if not W.setMarkAtlas(qb.icon, atlas) then qb.icon:SetColorTexture(1, 0.85, 0.15, 1) end
            qb.d, qb.qid, qb.spot = d, entry.q.id, spot
            qb:SetShown(x > -markSize and x < w + markSize and y > -markSize and y < h + markSize)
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
    local s = frame and frame.GetEffectiveScale and frame:GetEffectiveScale() or nil
    if type(s) ~= "number" or s <= 0 then s = 1 end
    local x, y = 0, 0
    if type(GetCursorPosition) == "function" then
        local cx, cy = GetCursorPosition()
        if type(cx) == "number" and type(cy) == "number" then x, y = cx, cy end
    end
    return x / s, y / s
end

tryManualPin3D = function()
    if (ns.state and ns.state.edit) or not isPlayerLocEnabled() then return false end
    if not (ns.PlayerLocation and ns.PlayerLocation.SetManualPoint3D) then return false end
    local d = ns.state and ns.state.viewed
    local v = views(d)
    if not (d and v and frame and d == ns.state.current) then return false end
    local _, _, side, left, top = layout()
    if type(side) ~= "number" or side <= 0 then return false end
    local scale = frame.GetEffectiveScale and frame:GetEffectiveScale() or nil
    local fl = frame.GetLeft and frame:GetLeft() or nil
    local ft = frame.GetTop and frame:GetTop() or nil
    if type(scale) ~= "number" or scale <= 0 or type(fl) ~= "number" or type(ft) ~= "number" then return false end
    local rx, ry, ux, uy, uz = basis(v, st.k, st.t)
    local cx, cy = cursor()
    local cxp, cyp = cx - fl, ft - cy
    local regionKey = M.HasRegions(d) and (ns.state and ns.state.shownPage) or nil
    if ns.PlayerLocation.SetManualPoint3D(d, cxp, cyp, function(px, py, pz)
        return project3D(v, side, left, top, rx, ry, ux, uy, uz, px, py, pz)
    end, regionKey) then
        if ns.RoomGuide then ns.RoomGuide.SetPicking(false) end
        M.Draw()
        if ns.DungeonRouteWindow and ns.DungeonRouteWindow.syncFindMeSensorDot then
            ns.DungeonRouteWindow.syncFindMeSensorDot()
        end
        return true
    end
    return false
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
        if drag.moved and ns.db and ns.db.followPlayer and ns.SetFollowPlayer then
            ns.SetFollowPlayer(false, true)
        end
        local px, py = drag.px + dx, drag.py - dy
        if math.abs(px - st.px) >= 1 or math.abs(py - st.py) >= 1 then st.px, st.py = px, py; M.Draw() end
    end
end

local function zoomAt(delta)
    local w, h, side, left, top = layout()
    if type(side) ~= "number" or side <= 0 then return end
    local fl = frame and frame.GetLeft and frame:GetLeft() or nil
    local ft = frame and frame.GetTop and frame:GetTop() or nil
    if type(fl) ~= "number" or type(ft) ~= "number" then return end
    local x, y = cursor()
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
        self.wait = 0.033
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
        if ns.DungeonRouteWindow and ns.DungeonRouteWindow.refreshCardNavInfo then
            ns.DungeonRouteWindow.refreshCardNavInfo(d)
        end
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
        local wantManual = prev and not prev.moved and (
            prev.button == "RightButton"
            or (prev.button == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown())
            or (ns.RoomGuide and ns.RoomGuide.WantsClick(prev.button))
        )
        if wantManual and tryManualPin3D() then
            return
        end
        saveAngle()
    end)
    frame:SetScript("OnHide", function() drag = nil; frame:SetScript("OnUpdate", nil) end)
    frame:SetScript("OnMouseWheel", function(_, delta) zoomAt(delta) end)
    frame:SetScript("OnSizeChanged", function() M.Draw() end)
    frame:Hide()

    fitBtn = CreateFrame("Button", nil, canvas, "BackdropTemplate")
    fitBtn:SetSize(64, 20)
    fitBtn:SetFrameLevel(frame:GetFrameLevel() + 6)
    local style = ns.DungeonRouteWindow and ns.DungeonRouteWindow.resolveDarkBackdrop
    if style then style(fitBtn, 0.94) end
    local fitLight = fitBtn:CreateTexture(nil, "HIGHLIGHT"); fitLight:SetAllPoints(); fitLight:SetColorTexture(1, 1, 1, 0.08)
    fitBtn.text = fitBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fitBtn.text:SetPoint("CENTER"); fitBtn.text:SetText(L.VIEW_RESET)
    if fitBtn.text.SetWordWrap then fitBtn.text:SetWordWrap(false) end
    fitBtn:SetScript("OnClick", function()
        local v = views(ns.state and ns.state.viewed)
        if not v then return end
        st.k, st.t = 0, defaultTilt(v)
        st.zoom, st.px, st.py = 1, 0, 0
        if ns.db.view3dAngle then ns.db.view3dAngle[st.key] = nil end
        M.Draw()
    end)
    fitBtn:SetScript("OnEnter", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.18, 0.23, 0.29, 1.00, 0.918, 0.514, 0.494, 1.00)
        elseif self.SetBackdropColor then
            self:SetBackdropColor(0.18, 0.23, 0.29, 1.00)
            if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00) end
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.VIEW_RESET_TIP, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    fitBtn:SetScript("OnLeave", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.114, 0.157, 0.192, 0.94, 0.204, 0.298, 0.357, 0.90)
        elseif self.SetBackdropColor then
            self:SetBackdropColor(0.114, 0.157, 0.192, 0.94)
            if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.90) end
        end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)
    fitBtn:Hide()

    local W = ns.DungeonRouteWindow
    toggleBtn = CreateFrame("Button", nil, canvas, "BackdropTemplate")
    toggleBtn:SetSize(48, 20)
    toggleBtn:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", -5, -5)
    toggleBtn:SetFrameLevel(frame:GetFrameLevel() + 6)
    fitBtn:SetPoint("RIGHT", toggleBtn, "LEFT", -5, 0)
    if W and W.resolveDarkBackdrop then W.resolveDarkBackdrop(toggleBtn, 0.94) end
    local arrow = toggleBtn:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    arrow:SetSize(12, 12); arrow:SetPoint("RIGHT", -3, 0)
    toggleBtn.text = toggleBtn:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    toggleBtn.text:SetPoint("LEFT", 6, 0)
    if toggleBtn.text.SetWordWrap then toggleBtn.text:SetWordWrap(false) end
    local boxLight = toggleBtn:CreateTexture(nil, "HIGHLIGHT"); boxLight:SetAllPoints(); boxLight:SetColorTexture(1, 1, 1, 0.08)

    modeList = CreateFrame("Frame", nil, canvas, "BackdropTemplate")
    if W and W.applyPanelBackdrop then W.applyPanelBackdrop(modeList, 0.97) end
    modeList:SetFrameStrata("FULLSCREEN_DIALOG")
    if modeList.SetClampedToScreen then modeList:SetClampedToScreen(true) end
    modeList:SetPoint("TOPRIGHT", toggleBtn, "BOTTOMRIGHT", 0, -2)
    modeList:SetSize(64, 2 * 20 + 8)
    modeList:EnableMouse(true)
    modeList.rows = {}
    local modeDefs = {
        { mode = "2d", is3d = false },
        { mode = "3d", is3d = true },
        { mode = "official", is3d = false },
    }
    for index, def in ipairs(modeDefs) do
        local row = CreateFrame("Button", nil, modeList)
        row:SetSize(52, 20)
        row:SetPoint("TOPLEFT", 6, -4 - (index - 1) * 20)
        local rowLight = row:CreateTexture(nil, "HIGHLIGHT"); rowLight:SetAllPoints(); rowLight:SetColorTexture(1, 1, 1, 0.1)
        row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 4, 0)
        if row.text.SetWordWrap then row.text:SetWordWrap(false) end
        row.mode = def.mode
        row.is3d = def.is3d
        row:SetScript("OnClick", function(self)
            modeList:Hide()
            if self.mode == "official" then
                local d = ns.state and ns.state.viewed
                local canOff = (ns.OfficialMapView and ns.OfficialMapView.Available and ns.OfficialMapView.Available(d))
                    or (ns.OfficialMaps and ns.OfficialMaps.Get and d and ns.OfficialMaps.Get(d.key) ~= nil)
                    or (ns.OfficialMaps and ns.OfficialMaps.dungeons and d and ns.OfficialMaps.dungeons[d.key] ~= nil)
                if not canOff then return end
                if ns.db.viewOfficial ~= true then
                    ns.db.viewOfficial = true
                    ns.RefreshMap(true)
                end
                return
            end
            local wasOff = ns.db.viewOfficial == true
            if wasOff then ns.db.viewOfficial = false end
            if wasOff or (ns.db.view3d and true or false) ~= self.is3d then
                ns.db.view3d = self.is3d
                if not self.is3d and ns.state and ns.DungeonRouteWindow and ns.DungeonRouteWindow.allKey then
                    local d = ns.state.viewed
                    local ak = d and ns.DungeonRouteWindow.allKey(d)
                    if ak and not (ns.db and ns.db.autoFloor) then
                        ns.state.page, ns.state.pageManual = ak, false
                    end
                end
                ns.RefreshMap(true)
            end
        end)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            local tip = self.mode == "official"
                and ((L and L.VIEW_OFFICIAL_TIP) or "Official illustrated dungeon map")
                or (self.is3d and L.VIEW_3D_TIP or L.VIEW_2D_TIP)
            GameTooltip:SetText(tip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        modeList.rows[index] = row
    end
    modeList:Hide()
    toggleBtn:SetScript("OnClick", function()
        local willShow = not modeList:IsShown()
        local W2 = ns.DungeonRouteWindow
        if willShow and W2 and W2.closeAllPopups then
            W2.closeAllPopups(modeList)
        end
        M.SyncModeBox()
        modeList:SetShown(willShow)
    end)
    toggleBtn:SetScript("OnEnter", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.18, 0.23, 0.29, 1.00, 0.918, 0.514, 0.494, 1.00)
        elseif self.SetBackdropColor then
            self:SetBackdropColor(0.18, 0.23, 0.29, 1.00)
            if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.918, 0.514, 0.494, 1.00) end
        end
        local d = ns.state and ns.state.viewed
        local isOff = ns.OfficialMapView and ns.OfficialMapView.Active and ns.OfficialMapView.Active(d)
        local is3D = (not isOff) and M.Active and M.Active(d)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if isOff then
            GameTooltip:SetText((L and L.VIEW_OFFICIAL_TIP) or "Official illustrated dungeon map", 1, 1, 1, 1, true)
        elseif is3D then
            GameTooltip:SetText((L and L.VIEW_3D_TIP) or "3D View", 1, 1, 1, 1, true)
        else
            GameTooltip:SetText((L and L.VIEW_2D_TIP) or "Flat 2D map view (click to switch)", 1, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    toggleBtn:SetScript("OnLeave", function(self)
        if ns.UIKit and ns.UIKit.SetButtonStateColors then
            ns.UIKit:SetButtonStateColors(self, 0.114, 0.157, 0.192, 0.94, 0.204, 0.298, 0.357, 0.90)
        elseif self.SetBackdropColor then
            self:SetBackdropColor(0.114, 0.157, 0.192, 0.94)
            if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.90) end
        end
        if GameTooltip_Hide then GameTooltip_Hide() end
    end)
    toggleBtn:SetScript("OnHide", function() modeList:Hide() end)
    toggleBtn:Hide()
end

function M.CloseMenus(except)
    if modeList and modeList ~= except and modeList.Hide then
        modeList:Hide()
    end
end

function M.SyncModeBox()
    if not toggleBtn then return end
    local d = ns.state and ns.state.viewed
    local hasOfficial = false
    if d then
        if ns.OfficialMapView and ns.OfficialMapView.Available then
            hasOfficial = ns.OfficialMapView.Available(d) and true or false
        elseif ns.OfficialMaps then
            if ns.OfficialMaps.Get then
                hasOfficial = ns.OfficialMaps.Get(d.key) ~= nil
            elseif ns.OfficialMaps.dungeons then
                hasOfficial = ns.OfficialMaps.dungeons[d.key] ~= nil
            end
        end
    end
    local has3d = (not d) or (views(d) ~= nil)
    local prefOfficial = (ns.db and ns.db.viewOfficial == true) and true or false
    local isOfficial = hasOfficial and prefOfficial or false
    local is3d = (not isOfficial) and (not prefOfficial) and has3d and (ns.db and ns.db.view3d and true or false) or false
    local curMode = isOfficial and "official" or (is3d and "3d" or "2d")
    local offName = (L and L.VIEW_OFFICIAL) or "Art"
    local btnLabel = isOfficial and offName or (is3d and "3D" or "2D")
    toggleBtn.text:SetText(btnLabel)
    local btnTW = (toggleBtn.text.GetStringWidth and toggleBtn.text:GetStringWidth()) or 0
    if type(btnTW) ~= "number" or btnTW <= 0 then btnTW = #btnLabel * 6 end
    toggleBtn:SetWidth(math.max(48, math.min(110, math.ceil(btnTW) + 22)))
    if fitBtn and fitBtn.text then
        local fitLabel = (L and L.VIEW_RESET) or "Reset view"
        fitBtn.text:SetText(fitLabel)
        local fitTW = (fitBtn.text.GetStringWidth and fitBtn.text:GetStringWidth()) or 0
        if type(fitTW) ~= "number" or fitTW <= 0 then fitTW = #fitLabel * 6 end
        fitBtn:SetWidth(math.max(52, math.min(120, math.ceil(fitTW) + 14)))
    end

    local shownRows = 0
    local maxW = 52
    for _, row in ipairs(modeList and modeList.rows or {}) do
        local showRow = (row.mode == "2d") or (row.mode == "3d" and has3d) or (row.mode == "official" and hasOfficial)
        row:SetShown(showRow)
        if showRow then
            shownRows = shownRows + 1
            if row.ClearAllPoints then row:ClearAllPoints() end
            row:SetPoint("TOPLEFT", 6, -4 - (shownRows - 1) * 20)
            local name = row.mode == "official" and offName or (row.is3d and "3D" or "2D")
            if row.mode == curMode then
                row.text:SetText("|cff55ff55> |r" .. name); row.text:SetTextColor(1, 0.82, 0)
            else
                row.text:SetText(name); row.text:SetTextColor(1, 1, 1)
            end
            local rw = (row.text.GetStringWidth and row.text:GetStringWidth()) or 0
            if rw <= 0 then rw = (#name + 2) * 6 end
            if rw + 10 > maxW then maxW = math.ceil(rw + 10) end
        end
    end
    if modeList then
        local listW = math.max(64, maxW + 12)
        modeList:SetSize(listW, math.max(1, shownRows) * 20 + 8)
        for _, row in ipairs(modeList.rows or {}) do
            row:SetWidth(listW - 12)
        end
    end
end

function M.GetModeControls()
    return toggleBtn, modeList
end

function M.CenterOnPlayer(d, est)
    local v = views(d)
    if not (frame and v and est and est.active) then return false end
    local w, h, side, left, top = layout()
    if w <= 0 or h <= 0 then return false end
    local rx, ry, ux, uy, uz = basis(v, st.k, st.t)
    local px, py = project3D(v, side, left, top, rx, ry, ux, uy, uz, est.x, est.y, est.z)
    st.px = st.px + (w * 0.5 - px)
    st.py = st.py + (h * 0.5 - py)
    M.Draw()
    return true
end

function M.Sync(d, nextIndex)
    if not frame then return end
    lastNext = nextIndex
    local v = views(d)
    local hasOff = (d and ns.OfficialMapView and ns.OfficialMapView.Available and ns.OfficialMapView.Available(d))
        or (d and ns.OfficialMaps and ns.OfficialMaps.Get and ns.OfficialMaps.Get(d.key) ~= nil)
        or false
    local hasMode = (v ~= nil) or (hasOff and true or false)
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
    if not hasMode then modeList:Hide() end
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
