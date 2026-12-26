local _, ns = ...
local type, pairs, ipairs, next, tonumber, tostring = type, pairs, ipairs, next, tonumber, tostring
local table_concat = table.concat
local math_sqrt, math_max, math_min, math_abs, math_exp, math_floor, math_cos, math_sin, math_deg, math_rad =
    math.sqrt, math.max, math.min, math.abs, math.exp, math.floor, math.cos, math.sin, math.deg, math.rad

local hotCache = {
    startSpec = {},
    traversedLegs = {},
    seenPrereq = {},
    seenGate = {},
    pow2 = {},
    defaultPull = ns.IndoorGPS and ns.IndoorGPS.ApplySoftCorridorPull or nil,
}
for _b = 0, 25 do hotCache.pow2[_b + 1] = 2 ^ _b end

local Location = ns.PlayerLocation or {}
ns.PlayerLocation = Location

local ADDON_PREFIX = "BayzUIDGLoc"
local MAX_DT = 0.50
local MAX_SPEED = 50.0
local LOOT_TTL = 8.0
local MOUSEOVER_TTL = 3.5
local PARTY_TARGET_TTL = 3.0
local PEER_TTL = 15.0
local BROADCAST_MIN_INTERVAL = 2.0
local BROADCAST_FLAG_MIN_INTERVAL = 1.0
local BROADCAST_HEARTBEAT = 8.0
local BROADCAST_MOVE_THRESHOLD = 6.0
local SLIDE_ANGLES = {
    { math_cos(math_rad(30)),  math_sin(math_rad(30)) },
    { math_cos(math_rad(-30)), math_sin(math_rad(-30)) },
    { math_cos(math_rad(55)),  math_sin(math_rad(55)) },
    { math_cos(math_rad(-55)), math_sin(math_rad(-55)) },
}
local ODOMETER_SCALE = 0.85
local BACKPEDAL_MIN_SPD = 4.30
local BACKPEDAL_MAX_SPD = 4.70
local PACK_PAD_LOOT = 10.0
local PACK_PAD_NEAR = 16.0
local PACK_PAD_FAR = 42.0
local PACK_OVERLAP_PAD = 30.0
local UNKILLED_BOSS_PENALTY_YD = 550.0

local W_LOOT = 5.0
local W_TARGET_NEAR = 3.2
local W_PLATE_NEAR = 2.8
local W_MOUSE_NEAR = 2.4
local W_TARGET_FAR = 1.4
local W_PLATE_FAR = 1.2
local W_MOUSE_FAR = 0.9
local W_PARTY_TARGET = 0.5

local state = {
    key = nil,
    dungeon = nil,
    active = false,
    dead = false,
    leg = 1,
    distYd = 0,
    odometerYd = 0,
    bossHoldYd = 0,
    baseConfidence = 1.0,
    baseRadiusYd = 10.0,
    confidence = 1.0,
    radiusYd = 10.0,
    source = "start",
    lastAnchorSource = "start",
    lastStepAt = 0,
    lastSnapAt = 0,
    lastBroadcastAt = 0,
    lastBroadcastLeg = 0,
    lastBroadcastDist = -999,
    lastBroadcastX = nil,
    lastBroadcastY = nil,
    lastBroadcastFlags = nil,
    manualLockUntil = 0,
    dirtyVisual = false,
    freeActive = false,
    freeX = nil,
    freeY = nil,
    freeZ = nil,
    freePage = nil,
    freeR3Reg = nil,
    freeU = nil,
    freeV = nil,
    liveFacing = nil,
}

local plates = {}
local lootObs = {}
local targetNpc = nil
local mouseNpc = nil
local mouseExpires = 0
local partyTargetObs = {}
local partyPeers = {}

local evalOut = {
    active = false,
    key = nil,
    leg = 1,
    to = nil,
    page = nil,
    r2 = nil,
    r3 = nil,
    r3reg = nil,
    distYd = 0,
    lenYd = 1,
    pxPerYd = 1.5,
    u = 0, v = 0, dirU = 1, dirV = 0,
    x = 0, y = 0, z = 0, dirX = 1, dirY = 0, dirZ = 0,
    confidence = 0,
    radiusYd = 12,
    source = "start",
    anchorSource = "start",
    close = false,
}

local GPS_DROPOUT_BRIDGE_SEC = 1.2
local SMOOTH_POS_IDLE_RATE = 1.6
local SMOOTH_POS_MID_RATE = 5.5
local SMOOTH_POS_FAST_RATE = 10.5
local SMOOTH_DIR_IDLE_RATE = 1.5
local SMOOTH_DIR_MID_RATE = 7.5
local SMOOTH_DIR_FAST_RATE = 14.0
local SMOOTH_RAD_RATE = 2.5
local SMOOTH_SNAP_YD = 65.0
local SMOOTH_SNAP_DT = 0.45

local smoothPose = { active = false }
local lastGpsHold = { active = false }

function Location.ResetSmoothing()
    smoothPose.active = false
    smoothPose.key = nil
    smoothPose.page = nil
    smoothPose.r3reg = nil
    smoothPose.t = nil
    lastGpsHold.active = false
    lastGpsHold.key = nil
end

local function lerpDir2(ax, ay, bx, by, t)
    local dot = ax * bx + ay * by
    if dot < -0.96 then
        local px, py = -ay, ax
        local nx = ax * (1 - t) + px * t
        local ny = ay * (1 - t) + py * t
        local nl = math_sqrt(nx * nx + ny * ny)
        if nl > 1e-6 then return nx / nl, ny / nl end
        return bx, by
    end
    local nx = ax + (bx - ax) * t
    local ny = ay + (by - ay) * t
    local nl = math_sqrt(nx * nx + ny * ny)
    if nl > 1e-6 then return nx / nl, ny / nl end
    return bx, by
end

local function lerpDir3(ax, ay, az, bx, by, bz, t)
    local nx = ax + (bx - ax) * t
    local ny = ay + (by - ay) * t
    local nz = az + (bz - az) * t
    local nl = math_sqrt(nx * nx + ny * ny + nz * nz)
    if nl > 1e-6 then return nx / nl, ny / nl, nz / nl end
    return bx, by, bz
end

local function applyDisplaySmoothing(out, now)
    local ru, rv = out.u or 0, out.v or 0
    local rx, ry, rz = out.x or 0, out.y or 0, out.z or 0
    local rdu, rdv = out.dirU or 1, out.dirV or 0
    local rdx, rdy, rdz = out.dirX or 1, out.dirY or 0, out.dirZ or 0
    local rRad = out.radiusYd or 12
    out.rawU, out.rawV = ru, rv
    out.rawX, out.rawY, out.rawZ = rx, ry, rz

    local sameCtx = smoothPose.active
        and smoothPose.key == out.key
        and smoothPose.page == out.page
        and smoothPose.r3reg == out.r3reg
    local dt = sameCtx and smoothPose.t and (now - smoothPose.t) or 999

    if sameCtx and dt <= 0 then
        local sameTarget = math_abs((smoothPose.lastRawU or ru) - ru) < 0.001
            and math_abs((smoothPose.lastRawV or rv) - rv) < 0.001
            and math_abs((smoothPose.lastRawX or rx) - rx) < 0.001
            and math_abs((smoothPose.lastRawY or ry) - ry) < 0.001
            and math_abs((smoothPose.lastRawDirU or rdu) - rdu) < 0.001
            and math_abs((smoothPose.lastRawDirV or rdv) - rdv) < 0.001
        if sameTarget then
            out.u, out.v = smoothPose.u, smoothPose.v
            out.dirU, out.dirV = smoothPose.dirU, smoothPose.dirV
            out.x, out.y, out.z = smoothPose.x, smoothPose.y, smoothPose.z
            out.dirX, out.dirY, out.dirZ = smoothPose.dirX, smoothPose.dirY, smoothPose.dirZ
            if smoothPose.radiusYd then out.radiusYd = smoothPose.radiusYd end
            return out
        end
        sameCtx = false
    end

    local snap = (not sameCtx) or (out.source == "manual") or (dt >= SMOOTH_SNAP_DT)
    local d3 = 0
    if not snap then
        local dx3, dy3, dz3 = rx - smoothPose.x, ry - smoothPose.y, rz - smoothPose.z
        d3 = math_sqrt(dx3 * dx3 + dy3 * dy3 + dz3 * dz3)
        if d3 > SMOOTH_SNAP_YD then snap = true end
    end

    if snap then
        smoothPose.active = true
        smoothPose.key = out.key
        smoothPose.page = out.page
        smoothPose.r3reg = out.r3reg
        smoothPose.u, smoothPose.v = ru, rv
        smoothPose.dirU, smoothPose.dirV = rdu, rdv
        smoothPose.x, smoothPose.y, smoothPose.z = rx, ry, rz
        smoothPose.dirX, smoothPose.dirY, smoothPose.dirZ = rdx, rdy, rdz
        smoothPose.radiusYd = rRad
    else
        -- Velocity-adaptive One-Euro style smoothing: ultra-calm on sub-2yd idle noise, crisp on real movement!
        local errDu, errDv = ru - smoothPose.u, rv - smoothPose.v
        local errPx = math_sqrt(errDu * errDu + errDv * errDv)
        local moveSpd
        if state._lastMotionAt == now and state._lastMotionSpeed ~= nil then
            moveSpd = state._lastMotionSpeed
        else
            moveSpd = (ns.IndoorGPS and ns.IndoorGPS.ReadPlayerMotion) and ns.IndoorGPS.ReadPlayerMotion() or 0
        end
        local posRate
        if moveSpd <= 0.15 and d3 < 1.8 and errPx < 3.0 then
            posRate = SMOOTH_POS_IDLE_RATE
        elseif d3 < 4.5 then
            posRate = SMOOTH_POS_MID_RATE
        else
            posRate = SMOOTH_POS_FAST_RATE
        end
        local dirDot = smoothPose.dirU * rdu + smoothPose.dirV * rdv
        local dirRate
        if dirDot > 0.9992 then
            dirRate = SMOOTH_DIR_IDLE_RATE
        elseif dirDot > 0.985 then
            dirRate = SMOOTH_DIR_MID_RATE
        else
            dirRate = SMOOTH_DIR_FAST_RATE
        end
        local aPos = 1 - math_exp(-dt * posRate)
        local aDir = 1 - math_exp(-dt * dirRate)
        local aRad = 1 - math_exp(-dt * SMOOTH_RAD_RATE)
        smoothPose.u = smoothPose.u + (ru - smoothPose.u) * aPos
        smoothPose.v = smoothPose.v + (rv - smoothPose.v) * aPos
        smoothPose.x = smoothPose.x + (rx - smoothPose.x) * aPos
        smoothPose.y = smoothPose.y + (ry - smoothPose.y) * aPos
        smoothPose.z = smoothPose.z + (rz - smoothPose.z) * aPos
        smoothPose.dirU, smoothPose.dirV = lerpDir2(smoothPose.dirU, smoothPose.dirV, rdu, rdv, aDir)
        smoothPose.dirX, smoothPose.dirY, smoothPose.dirZ = lerpDir3(
            smoothPose.dirX, smoothPose.dirY, smoothPose.dirZ, rdx, rdy, rdz, aDir
        )
        smoothPose.radiusYd = (smoothPose.radiusYd or rRad) + (rRad - (smoothPose.radiusYd or rRad)) * aRad
    end
    smoothPose.t = now
    smoothPose.lastRawU, smoothPose.lastRawV = ru, rv
    smoothPose.lastRawX, smoothPose.lastRawY = rx, ry
    smoothPose.lastRawDirU, smoothPose.lastRawDirV = rdu, rdv

    out.u, out.v = smoothPose.u, smoothPose.v
    out.dirU, out.dirV = smoothPose.dirU, smoothPose.dirV
    out.x, out.y, out.z = smoothPose.x, smoothPose.y, smoothPose.z
    out.dirX, out.dirY, out.dirZ = smoothPose.dirX, smoothPose.dirY, smoothPose.dirZ
    out.radiusYd = smoothPose.radiusYd or rRad
    return out
end

local partyOut = {}
local partyOutCount = 0

local obsPool = {}
local obsCount = 0
local function pushObs(cumYd, leg, distYd, rad, weight, kind, isStrong)
    obsCount = obsCount + 1
    local rec = obsPool[obsCount]
    if not rec then
        rec = {}
        obsPool[obsCount] = rec
    end
    rec.cumYd = cumYd
    rec.leg = leg
    rec.distYd = distYd
    rec.rad = rad
    rec.weight = weight
    rec.kind = kind
    rec.strong = isStrong
end

local packPool = {}
local packCount = 0
local function pushPackObs(nid, segs, weight, kind, isStrong)
    for i = 1, packCount do
        local rec = packPool[i]
        if rec.nid == nid then
            if weight > rec.weight then rec.weight = weight end
            if isStrong then rec.strong = true end
            if kind == "loot" then rec.kind = "loot" end
            return
        end
    end
    packCount = packCount + 1
    local rec = packPool[packCount]
    if not rec then
        rec = {}
        packPool[packCount] = rec
    end
    rec.nid = nid
    rec.segs = segs
    rec.weight = weight
    rec.kind = kind
    rec.strong = isStrong
end

local function safeNow()
    return ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime)) or 0
end

local function safePlayerSpeed()
    local curRaw, runRaw = ns.UnwrapSafeValue(GetUnitSpeed, "player")
    local spd = ns.CoerceSafeNumber(curRaw)
    if not spd or spd < 0 or spd > MAX_SPEED then return 0, nil end
    local runSpd = ns.CoerceSafeNumber(runRaw)
    if runSpd and (runSpd <= 0 or runSpd > MAX_SPEED) then runSpd = nil end
    return spd, runSpd
end

local function isBackpedalSpeed(spd, runSpd)
    if spd < 2.8 then return false end
    if runSpd and runSpd > 0.1 then
        local ratio = spd / runSpd
        if ratio >= 0.88 then return false end
        return (ratio >= 0.55 and ratio <= 0.75)
            or (spd >= BACKPEDAL_MIN_SPD and spd <= BACKPEDAL_MAX_SPD and runSpd > 5.5)
    end
    return spd >= BACKPEDAL_MIN_SPD and spd <= BACKPEDAL_MAX_SPD
end

local function safePlayerAlive()
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDeadOrGhost, "player")) then
        return false
    end
    return true
end

local function safeUnitNear(unit)
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(CheckInteractDistance, unit, 3)) then
        return true
    end
    if not ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitCanAttack, "player", unit)) then
        if ns.IsTruthySafeValue(ns.UnwrapSafeValue(CheckInteractDistance, unit, 2)) then
            return true
        end
    end
    return false
end

local function safeUnitDead(unit)
    return ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDead, unit))
end

local function safeUnitNonHostile(unit)
    return not ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitCanAttack, "player", unit))
end

local function safeUnitVisible(unit)
    if type(UnitIsVisible) ~= "function" then return true end
    local v = ns.UnwrapSafeValue(UnitIsVisible, unit)
    if not ns.IsReadableValue(v) then return true end
    return v == true
end

local function safePlayerInCombat()
    if type(UnitAffectingCombat) == "function" then
        return ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitAffectingCombat, "player"))
    end
    return (ns.state and ns.state.inCombat == true) or false
end

local function readFreeMotion()
    if ns.IndoorGPS and type(ns.IndoorGPS.ReadPlayerMotion) == "function" then
        return ns.IndoorGPS.ReadPlayerMotion()
    end
    local spd, runSpd = safePlayerSpeed()
    return spd, nil, 0, 0, runSpd
end

local NAMEPLATE_UNITS = {}
for i = 1, 40 do NAMEPLATE_UNITS[i] = "nameplate" .. i end

local function resolveSubzonePageHint(d)
    local area = ns.state and ns.state.area
    if not (area and area ~= "" and d and d.bliz and d.bliz.pages) then return nil end
    if d == hotCache.szDungeon and area == hotCache.szArea then
        return hotCache.szPage
    end
    local pages = d.bliz.pages
    for i = 1, #pages do
        local pg = pages[i]
        if pg.key ~= "all" then
            local set = pg.areaSet
            if set == nil and type(pg.areas) == "table" then
                set = {}
                for j = 1, #pg.areas do
                    local a = ns.Normalize and ns.Normalize(pg.areas[j]) or tostring(pg.areas[j]):lower()
                    if a ~= "" then set[a] = true end
                end
                pg.areaSet = set
            end
            if set and set[area] then
                hotCache.szDungeon, hotCache.szArea, hotCache.szPage = d, area, pg.key
                return pg.key
            end
        end
    end
    hotCache.szDungeon, hotCache.szArea, hotCache.szPage = d, area, nil
    return nil
end

local function resolveFacingVectors(d, pageKey, facing)
    local dKey = d and d.key
    local FH = ns.FloorHeights
    if dKey == hotCache.faceKey and pageKey == hotCache.facePage
        and facing == hotCache.faceAngle and FH == hotCache.faceFH then
        return hotCache.faceDU, hotCache.faceDV, hotCache.faceDX, hotCache.faceDY, hotCache.faceDZ
    end
    -- World forward = (cos h, sin h, 0); FloorHeights WorldToScene is (-wx, -wy, wz) + offset -> scene dir = (-cos h, -sin h, 0)
    local dirX, dirY, dirZ = -math_cos(facing), -math_sin(facing), 0
    local dirU, dirV = -math_sin(facing), -math_cos(facing)
    local fd = dKey and FH and FH.Get and FH.Get(dKey)
    local pm = fd and pageKey and fd.pageMeta and fd.pageMeta[pageKey]
    if pm and pm.proj then
        local pr = pm.proj
        local du = pr[1] * dirX + pr[2] * dirY
        local dv = pr[4] * dirX + pr[5] * dirY
        local dlen = math_sqrt(du * du + dv * dv)
        if dlen > 1e-6 then
            dirU, dirV = du / dlen, dv / dlen
        end
    end
    hotCache.faceKey, hotCache.facePage, hotCache.faceAngle, hotCache.faceFH = dKey, pageKey, facing, FH
    hotCache.faceDU, hotCache.faceDV, hotCache.faceDX, hotCache.faceDY, hotCache.faceDZ = dirU, dirV, dirX, dirY, dirZ
    return dirU, dirV, dirX, dirY, dirZ
end

local freeBroadcastOut = {}

local function hasNpcOrPack(anchors, nid)
    if not anchors or not nid then return false end
    if anchors.npcs and anchors.npcs[nid] then return true end
    if anchors.packs and anchors.packs[nid] then return true end
    return false
end

local function getStepMatchers(d, anchors)
    if not d or not anchors or not anchors.steps then return nil end
    if anchors._stepMatch then return anchors._stepMatch end
    local byName, byQuest, byLoot, isBoss = {}, {}, {}, {}
    local questCount, lootCount = {}, {}

    for _, st in ipairs(d.steps or {}) do
        if st.id and anchors.steps[st.id] then
            if st.quests then
                for _, qid in ipairs(st.quests) do
                    questCount[qid] = (questCount[qid] or 0) + 1
                end
            end
            if st.loot then
                for _, itemId in ipairs(st.loot) do
                    lootCount[itemId] = (lootCount[itemId] or 0) + 1
                end
            end
        end
    end

    local function registerName(raw, sid)
        local norm = ns.Normalize and ns.Normalize(raw)
        if not norm or #norm < 2 then return end
        if byName[norm] == nil then
            byName[norm] = sid
        elseif byName[norm] ~= sid then
            byName[norm] = false
        end
    end

    for _, st in ipairs(d.steps or {}) do
        local sid = st.id
        if sid and anchors.steps[sid] and st.kind ~= "fork" then
            if st.kind == "boss" then
                isBoss[sid] = true
            end
            if type(st.name) == "table" then
                for _, txt in pairs(st.name) do
                    if type(txt) == "string" then
                        registerName(txt, sid)

                        if txt:find("\194\183", 1, true) then
                            for part in txt:gmatch("[^\194\183]+") do
                                local pn = ns.Normalize and ns.Normalize(part)
                                if pn and #pn >= 3 then registerName(part, sid) end
                            end
                        end

                        if st.kind == "object" then
                            local strippedKo = txt:gsub("%s*의%s*시체$", "")
                            if strippedKo ~= txt then registerName(strippedKo, sid) end
                            local strippedEn = txt:gsub("'[sS]%s+[cC]orpse$", "")
                            if strippedEn ~= txt then registerName(strippedEn, sid) end
                        end
                    end
                end
            end
            if st.aliases then
                for _, alias in ipairs(st.aliases) do
                    if type(alias) == "string" then registerName(alias, sid) end
                end
            end
            if st.quests then
                for _, qid in ipairs(st.quests) do
                    if questCount[qid] == 1 then byQuest[qid] = sid end
                end
            end
            if st.loot then
                for _, itemId in ipairs(st.loot) do
                    if lootCount[itemId] == 1 then byLoot[itemId] = sid end
                end
            end
        end
    end

    local m = { byName = byName, byQuest = byQuest, byLoot = byLoot, isBoss = isBoss }
    anchors._stepMatch = m
    return m
end

local function resolveStepByName(d, anchors, rawName)
    if not rawName then return nil end
    local norm = ns.Normalize and ns.Normalize(rawName)
    if not norm or norm == "" then return nil end
    local m = getStepMatchers(d, anchors)
    local sid = m and m.byName[norm]
    if sid and sid ~= false then
        return sid, anchors.steps[sid], (m.isBoss and m.isBoss[sid] == true) or false
    end
    return nil
end

local function resolveStepByUnit(d, anchors, unit)
    local nm = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, unit))
    if not nm then return nil end
    return resolveStepByName(d, anchors, nm)
end

local function getAnchors(d)
    if not d or not ns.LocationAnchors then return nil end
    return ns.LocationAnchors[d.key]
end

local function ensureLegOffsets(anchors)
    if anchors._legCum then return anchors._legCum end
    local cum = {}
    local acc = 0
    for i, lg in ipairs(anchors.legs or {}) do
        cum[i] = acc
        acc = acc + (lg.lenYd or 1)
    end
    anchors._legCum = cum
    anchors._totalCum = acc
    return cum
end

local function cumToLegDist(anchors, cumYd)
    local legs = anchors.legs
    local n = legs and #legs or 0
    if n == 0 then return 1, 0 end
    local legCum = ensureLegOffsets(anchors)
    if cumYd <= 0 then return 1, 0 end
    if cumYd >= anchors._totalCum then
        return n, legs[n].lenYd or 0
    end
    for i = 1, n do
        local startC = legCum[i]
        local len = legs[i].lenYd or 0
        if cumYd <= startC + len or i == n then
            local d = cumYd - startC
            if d < 0 then d = 0 elseif d > len then d = len end
            return i, d
        end
    end
    return n, legs[n].lenYd or 0
end

local function evalLegPose(legObj, distYd)
    local pts = legObj and legObj.pts
    local count = pts and #pts or 0
    if count < 6 then
        return 0, 0, 1, 0, 0, 0, 0, 1, 0, 0
    end
    if count < 12 then
        return pts[2], pts[3], 1, 0, pts[4], pts[5], pts[6], 1, 0, 0
    end
    local lastIdx = count - 5
    local i0, i1
    if distYd <= pts[1] then
        i0, i1 = 1, 7
    elseif distYd >= pts[lastIdx] then
        i0, i1 = lastIdx - 6, lastIdx
    else
        i0, i1 = 1, 7
        for j = 1, lastIdx - 6, 6 do
            if distYd >= pts[j] and distYd <= pts[j + 6] then
                i0, i1 = j, j + 6
                break
            end
        end
    end
    local d0, d1 = pts[i0], pts[i1]
    local span = d1 - d0
    local t = span > 0.0001 and ((distYd - d0) / span) or 0
    if t < 0 then t = 0 elseif t > 1 then t = 1 end

    local u0, v0, x0, y0, z0 = pts[i0 + 1], pts[i0 + 2], pts[i0 + 3], pts[i0 + 4], pts[i0 + 5]
    local u1, v1, x1, y1, z1 = pts[i1 + 1], pts[i1 + 2], pts[i1 + 3], pts[i1 + 4], pts[i1 + 5]

    local u = u0 + (u1 - u0) * t
    local v = v0 + (v1 - v0) * t
    local x = x0 + (x1 - x0) * t
    local y = y0 + (y1 - y0) * t
    local z = z0 + (z1 - z0) * t

    local du, dv = u1 - u0, v1 - v0
    local len2 = math_sqrt(du * du + dv * dv)
    local dirU, dirV = 1, 0
    if len2 > 0.001 then
        dirU, dirV = du / len2, dv / len2
    end

    local dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
    local len3 = math_sqrt(dx * dx + dy * dy + dz * dz)
    local dirX, dirY, dirZ = 1, 0, 0
    if len3 > 0.001 then
        dirX, dirY, dirZ = dx / len3, dy / len3, dz / len3
    end

    return u, v, dirU, dirV, x, y, z, dirX, dirY, dirZ
end

local function syncFreeFromLeg(anchors, legIdx, distYd)
    local lg = anchors and anchors.legs and anchors.legs[legIdx]
    if not lg then
        state.freeActive = false
        state.freeX, state.freeY, state.freeZ = nil, nil, nil
        state.freePage, state.freeR3Reg, state.freeU, state.freeV = nil, nil, nil, nil
        return
    end
    local u, v, _, _, x, y, z = evalLegPose(lg, distYd or 0)
    state.freeActive = false
    state.freeX, state.freeY, state.freeZ = x, y, z
    state.freePage = lg.page
    state.freeR3Reg = lg.r3reg
    state.freeU, state.freeV = u, v
end

local function setFreeScenePose(d, sx, sy, sz, pageHint)
    local FH = ns.FloorHeights
    if not (d and d.key and FH and FH.Has and FH.Has(d.key)) then return false end
    local snapZ, snapPg, found = FH.Snap(d.key, sx, sy, sz or 0, state.freeZ, pageHint or state.freePage, resolveSubzonePageHint(d))
    local useZ = found and snapZ or (sz or 0)
    local pg, u, v, r3reg = FH.SceneToPage(d.key, sx, sy, useZ, snapPg or pageHint or state.freePage)
    if not (pg and u and v) then return false end
    state.freeActive = true
    state.freeX, state.freeY, state.freeZ = sx, sy, useZ
    state.freePage, state.freeR3Reg = pg, r3reg
    state.freeU, state.freeV = u, v
    return true
end

local function seedIndoorGps(d, sx, sy, sz, page)
    if d and d.key and sx and sy and sz and ns.IndoorGPS and ns.IndoorGPS.SeedFromAnchor then
        ns.IndoorGPS.SeedFromAnchor(d.key, sx, sy, sz, page)
    end
end

local function inSubZone(anchors, area, legIdx, distYd, margin)
    if not area or not anchors or not anchors.subzones then return false end
    local zidx = anchors.subzones[area]
    local segs = zidx and anchors.zones and anchors.zones[zidx]
    if not segs then return false end
    margin = margin or 20
    for i = 1, #segs do
        local s = segs[i]
        if s.leg == legIdx and distYd >= (s.startYd - margin) and distYd <= (s.endYd + margin) then
            return true
        end
    end
    return false
end

local function isStepDoneOrPassable(d, stepId)
    if not d or not stepId then return true end
    local byId = d.stepIndexById
    if not byId then
        byId = {}
        for i, s in ipairs(d.steps or {}) do byId[s.id] = i end
        d.stepIndexById = byId
    end
    local idx = byId[stepId]
    if not idx then return true end
    local step = d.steps[idx]
    if not step then return true end
    if step.kind ~= "boss" or step.optional then return true end
    if ns.IsRouteStepCompleted and ns.IsRouteStepCompleted(d, idx) then return true end
    return false
end

local function firstUnkilledBossLeg(d, anchors)
    local legs = anchors and anchors.legs
    if not legs then return 1 end
    local n = #legs
    for i = 1, n do
        local lg = legs[i]
        local nextLg = legs[i + 1]
        local sameTarget = nextLg and nextLg.to == lg.to
        if not sameTarget and not isStepDoneOrPassable(d, lg.to) then
            return i
        end
    end
    return n + 1
end

-- The place to light up while the exact spot is unknown: the room whose name the
-- game shows, or the stretch between the last beaten boss and the next one.
local ROOM_MAX_SHARE = 0.60
local KNOWN_SPOT_YD = 15
local GPS_GAP_SEC = 10
local roomCache = {}

local function roomRun(lg, startYd, endYd)
    local out, pts = {}, lg.pts
    local function add(yd)
        local u, v, _, _, x, y, z = evalLegPose(lg, yd)
        local n = #out
        out[n + 1], out[n + 2], out[n + 3], out[n + 4], out[n + 5] = u, v, x, y, z
    end
    add(startYd)
    for j = 1, #pts, 6 do
        if pts[j] > startYd + 0.5 and pts[j] < endYd - 0.5 then add(pts[j]) end
    end
    add(endYd)
    return { page = lg.page, r3reg = lg.r3reg, pts = out }
end

local function buildRoom(anchors, segs, kind, label)
    local room, share = { kind = kind, label = label, runs = {} }, 0
    for i = 1, #segs do
        local s = segs[i]
        local lg = anchors.legs[s.leg]
        if lg and lg.pts and #lg.pts >= 12 then
            room.runs[#room.runs + 1] = roomRun(lg, s.startYd, s.endYd)
            share = share + (s.endYd - s.startYd)
            if room.page == nil then room.page = lg.page elseif room.page ~= lg.page then room.page = false end
        end
    end
    if #room.runs == 0 then return nil end
    room.page = room.page or nil
    room.share = share / math_max(1, anchors.totalYd or 1)
    return room
end

local function resolveRoom(d, anchors)
    local area = ns.state and ns.state.area or nil
    local label = ns.state and ns.state.areaRaw or area
    local legs = anchors.legs
    local last = math_min(#legs, firstUnkilledBossLeg(d, anchors))
    if roomCache.dungeon == d and roomCache.area == area and roomCache.label == label and roomCache.last == last then
        return roomCache.room
    end
    local room
    local zone = area and anchors.subzones and anchors.subzones[area]
    local segs = zone and anchors.zones and anchors.zones[zone]
    if segs then
        room = buildRoom(anchors, segs, "room", label)
        -- A name that covers most of the dungeon says nothing about where you are.
        if room and room.share > ROOM_MAX_SHARE then room = nil end
    end
    if not room then
        local first = last
        while first > 1 do
            local to = legs[first - 1].to
            local index = to and d.stepIndexById and d.stepIndexById[to]
            local step = index and d.steps[index]
            if to ~= legs[last].to and step and step.kind == "boss" and not step.optional then break end
            first = first - 1
        end
        local list = {}
        for i = first, last do list[#list + 1] = { leg = i, startYd = 0, endYd = legs[i].lenYd or 0 } end
        room = buildRoom(anchors, list, "section", nil)
    end
    roomCache.dungeon, roomCache.area, roomCache.label, roomCache.last, roomCache.room = d, area, label, last, room
    return room
end

-- Without GPS only the player's own "I'm here" is a spot, and only until they walk on. Counting steps
-- cannot tell which way they turned, so it never draws an arrow. A short GPS gap is bridged.
local function gpsBlocked()
    local st = ns.IndoorGPS and ns.IndoorGPS.GetStatus and ns.IndoorGPS.GetStatus()
    return not st or st.apiBlocked == true
end

local pin = { yd = 0 }
local function knowsSpot(now)
    if state.lastAnchorSource == "manual" then
        -- The step counter rests in a fight, so the yards since the click are counted here.
        if pin.at ~= state.lastSnapAt then pin.at, pin.yd, pin.seen = state.lastSnapAt, 0, now end
        pin.yd = pin.yd + (readFreeMotion() or 0) * math_max(0, math_min(1, now - pin.seen))
        pin.seen = now
        return math_max(pin.yd, state.odometerYd or 0) <= KNOWN_SPOT_YD
    end
    return state.freeActive == true and state.confidence >= 0.65
        and lastGpsHold.key == state.key and now - (lastGpsHold.at or 0) <= GPS_GAP_SEC and not gpsBlocked()
end

local function isAnchoredPastBoss(unkilledLeg)
    if not unkilledLeg or state.leg <= unkilledLeg then return false end
    if state.source == "odometer" then return false end
    local src = state.lastAnchorSource
    return src == "boss" or src == "subzone" or src == "loot" or src == "npc"
end

local function chooseBestCandidate(anchors, cands, area, unkilledLeg)
    local n = #cands
    if n == 1 then return cands[1] end
    local legCum = ensureLegOffsets(anchors)
    local anchoredPast = isAnchoredPastBoss(unkilledLeg)
    local recovering = (unkilledLeg ~= nil) and (state.leg > unkilledLeg) and (not anchoredPast)
    local curCum = recovering and 0 or ((legCum[state.leg] or 0) + state.distYd)
    local curLegObj = anchors.legs and anchors.legs[recovering and 1 or state.leg]
    local _, _, _, _, cx, cy, cz = evalLegPose(curLegObj, recovering and 0 or state.distYd)

    local best, bestScore = cands[1], 1e18
    for i = 1, n do
        local c = cands[i]
        local cCum = (legCum[c.leg] or 0) + (c.distYd or 0)
        local routeDist = math_abs(cCum - curCum)
        local dx, dy, dz = (c.x or 0) - cx, (c.y or 0) - cy, (c.z or 0) - cz
        local euclid = math_sqrt(dx * dx + dy * dy + dz * dz)
        local score = math_min(routeDist, euclid * 1.15)
        if area and inSubZone(anchors, area, c.leg, c.distYd or 0, 25) then
            score = score * 0.35
        end
        if unkilledLeg and c.leg > unkilledLeg then
            score = score + (anchoredPast and 160 or (UNKILLED_BOSS_PENALTY_YD * (c.leg - unkilledLeg)))
        end
        if score < bestScore then
            best, bestScore = c, score
        end
    end
    return best
end

local queuedRedraw = false
local function flushRedraw()
    queuedRedraw = false
    if ns.RefreshMap and ns.state and ns.state.current and ns.state.current == ns.state.viewed then
        pcall(ns.RefreshMap, true)
    end
    if ns.RefreshFieldMap and ns.db and ns.db.fieldMap and ns.state and ns.state.current then
        pcall(ns.RefreshFieldMap, true)
    end
end

local function scheduleRedraw()
    state.dirtyVisual = true
    if queuedRedraw then return end
    if C_Timer and C_Timer.After then
        queuedRedraw = true
        C_Timer.After(0.08, flushRedraw)
    end
end

local prefixRegistered = false
local function ensurePrefix()
    if prefixRegistered then return true end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        local ok = pcall(C_ChatInfo.RegisterAddonMessagePrefix, ADDON_PREFIX)
        if ok then prefixRegistered = true end
    end
    return prefixRegistered
end

local function resolveGroupChannel()
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return nil end
    local inInst = LE_PARTY_CATEGORY_INSTANCE and ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup, LE_PARTY_CATEGORY_INSTANCE))
    if inInst then return "INSTANCE_CHAT" end
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInRaid)) then return "RAID" end
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInGroup)) then return "PARTY" end
    return nil
end

local function ensureLegBoxes(anchors)
    local legs = anchors.legs
    if legs then
        for li = 1, #legs do
            local lg = legs[li]
            local pts = lg and lg.pts
            local count = pts and #pts or 0
            if count >= 6 then
                local minX, maxX = pts[4], pts[4]
                local minY, maxY = pts[5], pts[5]
                local minZ, maxZ = pts[6], pts[6]
                for j = 7, count - 5, 6 do
                    local x, y, z = pts[j + 3], pts[j + 4], pts[j + 5]
                    if x < minX then minX = x elseif x > maxX then maxX = x end
                    if y < minY then minY = y elseif y > maxY then maxY = y end
                    if z < minZ then minZ = z elseif z > maxZ then maxZ = z end
                end
                lg._minX, lg._maxX = minX, maxX
                lg._minY, lg._maxY = minY, maxY
                lg._minZ, lg._maxZ = minZ, maxZ
            end
        end
    end
    anchors._legBoxesBuilt = true
end

local function projectSceneToNearestLeg(anchors, sx, sy, sz, page)
    local legs = anchors and anchors.legs
    local nLegs = legs and #legs or 0
    if nLegs == 0 then return 1, 0, 999 end
    if not anchors._legBoxesBuilt then
        ensureLegBoxes(anchors)
    end
    local bestLeg, bestDist, bestScore = 1, 0, 1e18
    -- Seed tight upper bound immediately from current leg and immediate neighbors
    local hint = state.leg
    local h0 = (hint and hint >= 1 and hint <= nLegs) and hint or 0
    local h1 = (h0 > 1) and (h0 - 1) or 0
    local h2 = (h0 > 0 and h0 < nLegs) and (h0 + 1) or 0

    for idx = -2, nLegs do
        local li
        if idx == -2 then li = h0
        elseif idx == -1 then li = h1
        elseif idx == 0 then li = h2
        elseif idx ~= h0 and idx ~= h1 and idx ~= h2 then li = idx
        end
        if li and li > 0 then
            local lg = legs[li]
            local pageBias = (page and lg.page ~= page) and 45.0 or 0.0
            local maxDist = bestScore - pageBias
            if maxDist >= -1e-7 then
                local gd = maxDist + 1e-7
                local maxD2 = gd * gd
                local minX = lg._minX
                local pass = true
                if minX ~= nil then
                    if sx < minX - gd or sx > lg._maxX + gd or sy < lg._minY - gd or sy > lg._maxY + gd then
                        pass = false
                    else
                        local bx = sx < minX and (minX - sx) or (sx > lg._maxX and (sx - lg._maxX) or 0)
                        local by = sy < lg._minY and (lg._minY - sy) or (sy > lg._maxY and (sy - lg._maxY) or 0)
                        local bz = sz < lg._minZ and (lg._minZ - sz) or (sz > lg._maxZ and (sz - lg._maxZ) or 0)
                        local bzs = bz * 2.2
                        if bx * bx + by * by + bzs * bzs > maxD2 then
                            pass = false
                        end
                    end
                end
                if pass then
                    local pts = lg and lg.pts
                    local count = pts and #pts or 0
                    if count >= 12 then
                        local ax, ay, az = pts[4], pts[5], pts[6]
                        for j = 1, count - 6, 6 do
                            local bx, by, bz = pts[j + 9], pts[j + 10], pts[j + 11]
                            local dx, dy, dz = bx - ax, by - ay, bz - az
                            local sq = dx * dx + dy * dy + dz * dz
                            local t = sq > 1e-4 and ((sx - ax) * dx + (sy - ay) * dy + (sz - az) * dz) / sq or 0
                            if t < 0 then t = 0 elseif t > 1 then t = 1 end
                            local ex = sx - (ax + dx * t)
                            local ey = sy - (ay + dy * t)
                            local ez = (sz - (az + dz * t)) * 2.2
                            local d2 = ex * ex + ey * ey + ez * ez
                            if d2 <= maxD2 then
                                local score = math_sqrt(d2) + pageBias
                                if score < bestScore or (score == bestScore and li < bestLeg) then
                                    bestScore = score
                                    bestLeg = li
                                    bestDist = pts[j] + (pts[j + 6] - pts[j]) * t
                                    gd = bestScore - pageBias + 1e-7
                                    maxD2 = gd > 0 and (gd * gd) or 0
                                end
                            end
                            ax, ay, az = bx, by, bz
                        end
                    elseif count >= 6 then
                        local ex, ey, ez = sx - pts[4], sy - pts[5], (sz - pts[6]) * 2.2
                        local d2 = ex * ex + ey * ey + ez * ez
                        if d2 <= maxD2 then
                            local score = math_sqrt(d2) + pageBias
                            if score < bestScore or (score == bestScore and li < bestLeg) then
                                bestScore = score
                                bestLeg = li
                                bestDist = pts[1] or 0
                            end
                        end
                    end
                end
            end
        end
    end
    return bestLeg, bestDist, bestScore
end

local function applySoftCorridorPullFast(anchors, key, sx, sy, sz, page, strength)
    local legs = anchors and anchors.legs
    local nLegs = legs and #legs or 0
    if nLegs == 0 or strength <= 0 then return sx, sy end
    if not anchors._legBoxesBuilt then
        ensureLegBoxes(anchors)
    end
    -- Global optimum only applies in [6, 26] yd: cap search at 26^2 and early-exit if any segment < 6 yd
    local bestQx, bestQy, bestD2, bestLeg = nil, nil, 676.0001, 1e9
    local hint = state.leg
    local h0 = (hint and hint >= 1 and hint <= nLegs) and hint or 0
    local h1 = (h0 > 1) and (h0 - 1) or 0
    local h2 = (h0 > 0 and h0 < nLegs) and (h0 + 1) or 0

    for idx = -2, nLegs do
        local li
        if idx == -2 then li = h0
        elseif idx == -1 then li = h1
        elseif idx == 0 then li = h2
        elseif idx ~= h0 and idx ~= h1 and idx ~= h2 then li = idx
        end
        if li and li > 0 then
            local lg = legs[li]
            local pts = lg and lg.pts
            local count = pts and #pts or 0
            if count >= 12 and (not page or lg.page == page) then
                local minX = lg._minX
                local pass = true
                if minX ~= nil then
                    if sz < lg._minZ - 9.0001 or sz > lg._maxZ + 9.0001
                        or sx < minX - 26.01 or sx > lg._maxX + 26.01
                        or sy < lg._minY - 26.01 or sy > lg._maxY + 26.01 then
                        pass = false
                    else
                        local bx = sx < minX and (minX - sx) or (sx > lg._maxX and (sx - lg._maxX) or 0)
                        local by = sy < lg._minY and (lg._minY - sy) or (sy > lg._maxY and (sy - lg._maxY) or 0)
                        if bx * bx + by * by > bestD2 + 1e-6 then
                            pass = false
                        end
                    end
                end
                if pass then
                    local ax, ay, az = pts[4], pts[5], pts[6]
                    for j = 1, count - 6, 6 do
                        local bx, by, bz = pts[j + 9], pts[j + 10], pts[j + 11]
                        local dx, dy = bx - ax, by - ay
                        local sq = dx * dx + dy * dy
                        local t = sq > 1e-4 and ((sx - ax) * dx + (sy - ay) * dy) / sq or 0
                        if t < 0 then t = 0 elseif t > 1 then t = 1 end
                        local qz = az + (bz - az) * t
                        if math_abs(sz - qz) <= 9.0 then
                            local qx, qy = ax + dx * t, ay + dy * t
                            local ex, ey = sx - qx, sy - qy
                            local d2 = ex * ex + ey * ey
                            if d2 < 35.9999 then
                                return sx, sy
                            end
                            if d2 < bestD2 or (d2 == bestD2 and li < bestLeg) then
                                bestD2, bestLeg, bestQx, bestQy = d2, li, qx, qy
                            end
                        end
                        ax, ay, az = bx, by, bz
                    end
                end
            end
        end
    end

    if not bestQx then return sx, sy end
    local lat = math_sqrt(bestD2)
    if lat < 6.0 or lat > 26.0 then return sx, sy end
    local pull = math_min(0.06, strength)
    local nx = sx + (bestQx - sx) * pull
    local ny = sy + (bestQy - sy) * pull
    local FH = ns.FloorHeights
    if FH and FH.ClampToWalkable then
        local _, _, _, _, ok, cdist = FH.ClampToWalkable(key, nx, ny, sz, sz, page, nil, 1.0)
        if not ok or (cdist or 99) > 0.25 then return sx, sy end
    end
    return nx, ny
end

local function buildBroadcastEst(allowLegFallback)
    if state.freeActive and state.freePage and state.freeU and state.freeV
        and state.freeX and state.freeY and state.freeZ then
        freeBroadcastOut.page = state.freePage
        freeBroadcastOut.u, freeBroadcastOut.v = state.freeU, state.freeV
        freeBroadcastOut.x, freeBroadcastOut.y, freeBroadcastOut.z = state.freeX, state.freeY, state.freeZ
        freeBroadcastOut.conf = state.confidence
        freeBroadcastOut.heading = state.liveFacing
        return freeBroadcastOut
    end
    if allowLegFallback and state.dungeon then
        local anchors = getAnchors(state.dungeon)
        local lg = anchors and anchors.legs and anchors.legs[state.leg]
        if lg and lg.page then
            local u, v, _, _, x, y, z = evalLegPose(lg, state.distYd or 0)
            freeBroadcastOut.page = lg.page
            freeBroadcastOut.u, freeBroadcastOut.v = u, v
            freeBroadcastOut.x, freeBroadcastOut.y, freeBroadcastOut.z = x, y, z
            freeBroadcastOut.conf = state.confidence
            freeBroadcastOut.heading = state.liveFacing
            return freeBroadcastOut
        end
    end
    return nil
end

local function maybeBroadcast(now, force, gpsEst)
    if not state.active or not state.key then return end
    if not ns.db or ns.db.showPlayerLoc == false or ns.db.indoorGps == false or ns.db.sharePlayerLoc == false then return end
    local dt = now - (state.lastBroadcastAt or 0)
    if not force and dt < BROADCAST_FLAG_MIN_INTERVAL then return end
    local flags = (safePlayerInCombat() and 1 or 0) + (state.dead and 2 or 0)
    local prevFlags = state.lastBroadcastFlags
    local flagsChanged = (prevFlags ~= nil) and (flags ~= prevFlags)
    if state.dead then
        local alreadyBroadcastDead = prevFlags ~= nil and (math_floor(prevFlags / 2) % 2) == 1
        if alreadyBroadcastDead or (not force and not flagsChanged) then return end
    end
    if not force then
        local minInterval = flagsChanged and BROADCAST_FLAG_MIN_INTERVAL or BROADCAST_MIN_INTERVAL
        if dt < minInterval then return end
    end
    local ch = resolveGroupChannel()
    if not ch then return end
    -- A room is no spot to tell the group.
    if not gpsEst and not state.dead and not knowsSpot(now) then return end
    if not gpsEst and (state.freeActive or flagsChanged or flags ~= 0) then
        gpsEst = buildBroadcastEst(flagsChanged or flags ~= 0)
    end
    local moved
    if gpsEst and gpsEst.x and gpsEst.y then
        if not state.lastBroadcastX then
            moved = true
        else
            local dx = gpsEst.x - state.lastBroadcastX
            local dy = gpsEst.y - state.lastBroadcastY
            moved = (dx * dx + dy * dy) >= (BROADCAST_MOVE_THRESHOLD * BROADCAST_MOVE_THRESHOLD)
                or (state.leg ~= state.lastBroadcastLeg)
        end
    else
        moved = (state.leg ~= state.lastBroadcastLeg)
            or (math_abs(state.distYd - state.lastBroadcastDist) >= BROADCAST_MOVE_THRESHOLD)
    end
    if not force and not flagsChanged and not moved and dt < BROADCAST_HEARTBEAT then return end
    if not ensurePrefix() then return end

    local dist10 = math_floor(math_max(0, math_min(999999, (state.distYd or 0) * 10 + 0.5)))
    local confVal = (gpsEst and gpsEst.conf) or state.confidence or 0
    local confPct = math_floor(math_max(0, math_min(100, confVal * 100 + 0.5)))
    local payload
    if gpsEst and gpsEst.page and gpsEst.u and gpsEst.v and gpsEst.x and gpsEst.y and gpsEst.z then
        local u10 = math_floor(gpsEst.u * 10 + 0.5)
        local v10 = math_floor(gpsEst.v * 10 + 0.5)
        local x10 = math_floor(gpsEst.x * 10 + 0.5)
        local y10 = math_floor(gpsEst.y * 10 + 0.5)
        local z10 = math_floor(gpsEst.z * 10 + 0.5)
        local hdg = gpsEst.heading
        if hdg == nil then hdg = state.liveFacing end
        local hdgDeg = -1
        if type(hdg) == "number" and hdg == hdg then
            hdgDeg = math_floor((math_deg(hdg) % 360) + 0.5) % 360
        end
        payload = "2|" .. state.key .. "|" .. state.leg .. "|" .. dist10 .. "|" .. confPct
            .. "|" .. tostring(gpsEst.page) .. "|" .. u10 .. "|" .. v10
            .. "|" .. x10 .. "|" .. y10 .. "|" .. z10
            .. "|" .. hdgDeg .. "|" .. flags
        state.lastBroadcastX = gpsEst.x
        state.lastBroadcastY = gpsEst.y
    else
        payload = "1|" .. state.key .. "|" .. state.leg .. "|" .. dist10 .. "|" .. confPct
        state.lastBroadcastX = nil
        state.lastBroadcastY = nil
    end
    pcall(C_ChatInfo.SendAddonMessage, ADDON_PREFIX, payload, ch)
    state.lastBroadcastAt = now
    state.lastBroadcastLeg = state.leg
    state.lastBroadcastDist = state.distYd
    state.lastBroadcastFlags = flags
end

local function normalizeRealmName(r)
    r = ns.CoerceSafeString(r)
    if not r or r == "" then return nil end
    local norm = r:gsub("[%s%-']", "")
    if norm == "" then return nil end
    return norm:lower()
end

local function getSelfNameRealm()
    local myName, myRealm
    if type(UnitFullName) == "function" then
        local n, r = ns.UnwrapSafeValue(UnitFullName, "player")
        myName = ns.CoerceSafeString(n)
        myRealm = normalizeRealmName(r)
    end
    if not myName then
        myName = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, "player"))
    end
    if not myRealm and type(GetNormalizedRealmName) == "function" then
        myRealm = normalizeRealmName(ns.UnwrapSafeValue(GetNormalizedRealmName))
    end
    if not myRealm and type(GetRealmName) == "function" then
        myRealm = normalizeRealmName(ns.UnwrapSafeValue(GetRealmName))
    end
    return myName, myRealm
end

local function lookupPeerClass(senderName)
    if not senderName then return nil end
    local shortSender, rawSenderRealm = senderName:match("^([^%-]+)%-(.+)$")
    shortSender = shortSender or senderName
    local senderRealm = normalizeRealmName(rawSenderRealm)
    local _, myRealm = getSelfNameRealm()
    local count = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetNumGroupMembers)) or 0
    if count <= 1 then return nil end
    local isRaid = ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInRaid))
    local prefix = isRaid and "raid" or "party"
    local limit = isRaid and math_min(40, count) or math_min(4, count)
    for i = 1, limit do
        local u = prefix .. i
        local rawName, rawRealm
        if type(UnitFullName) == "function" then
            rawName, rawRealm = ns.UnwrapSafeValue(UnitFullName, u)
        end
        local nm = ns.CoerceSafeString(rawName)
        if not nm then
            rawName, rawRealm = ns.UnwrapSafeValue(UnitName, u)
            nm = ns.CoerceSafeString(rawName)
        end
        if nm and (nm == senderName or nm == shortSender) then
            local unitRealm = normalizeRealmName(rawRealm) or myRealm
            if not (senderRealm and unitRealm and senderRealm ~= unitRealm) then
                local _, classFile = ns.UnwrapSafeValue(UnitClass, u)
                return ns.CoerceSafeString(classFile)
            end
        end
    end
    return nil
end

local function isSelfSender(sender)
    if not sender then return true end
    local myName, myRealm = getSelfNameRealm()
    if not myName then return false end
    local shortSender, rawSenderRealm = sender:match("^([^%-]+)%-(.+)$")
    if not shortSender then
        return sender == myName
    end
    if shortSender ~= myName then
        return false
    end
    local senderRealm = normalizeRealmName(rawSenderRealm)
    if senderRealm and myRealm then
        return senderRealm == myRealm
    end
    return true
end

local function packTotalSpan(segs)
    local total = 0
    for i = 1, #segs do
        total = total + math_max(1, (segs[i].endYd or 0) - (segs[i].startYd or 0))
    end
    return total
end

local function applyPackFusion(now, d, anchors, legCum, area, unkilledLeg)
    if packCount == 0 then return false end

    local seedIdx = 1
    local seedW = packPool[1].weight
    local seedSpan = packTotalSpan(packPool[1].segs)
    for i = 2, packCount do
        local p = packPool[i]
        local sp = packTotalSpan(p.segs)
        if p.weight > seedW + 0.01 or (math_abs(p.weight - seedW) <= 0.01 and sp < seedSpan) then
            seedIdx, seedW, seedSpan = i, p.weight, sp
        end
    end
    local seed = packPool[seedIdx]

    if packCount == 1 and not seed.strong and seed.weight < 0.7 and state.confidence > 0.7 then
        return false
    end

    local anchoredPast = isAnchoredPastBoss(unkilledLeg)
    local recovering = (unkilledLeg ~= nil) and (state.leg > unkilledLeg) and (not anchoredPast)
    local refLeg = recovering and 1 or state.leg
    local refDist = recovering and 0 or state.distYd
    local refCum = (legCum[refLeg] or 0) + refDist
    local refLegObj = anchors.legs and anchors.legs[refLeg]
    local _, _, _, _, cx, cy, cz = evalLegPose(refLegObj, refDist)

    local bestMatched, bestScore = 0, 1e18
    local bestLeg, bestLo, bestHi, bestTargetYd = nil, 0, 0, 0
    local bestKind, bestStrong = seed.kind, seed.strong

    local seedSegs = seed.segs
    for i = 1, #seedSegs do
        local s = seedSegs[i]
        local sLeg = s.leg
        local lo, hi = s.startYd or 0, s.endYd or 0
        local matched = 1
        local anyStrong = seed.strong
        local kind = seed.kind

        for j = 1, packCount do
            if j ~= seedIdx then
                local other = packPool[j]
                local oSegs = other.segs
                local bestOlo, bestOhi, bestODist = nil, nil, 1e18
                for k = 1, #oSegs do
                    local ms = oSegs[k]
                    if ms.leg == sLeg then
                        local mLo, mHi = ms.startYd or 0, ms.endYd or 0
                        if mHi >= (lo - PACK_OVERLAP_PAD) and mLo <= (hi + PACK_OVERLAP_PAD) then
                            local ilo, ihi
                            if mLo <= hi and mHi >= lo then
                                ilo = math_max(lo, mLo)
                                ihi = math_min(hi, mHi)
                            else
                                local mid = (math_max(lo, mLo) + math_min(hi, mHi)) * 0.5
                                ilo, ihi = mid, mid
                            end
                            local iloCum = (legCum[sLeg] or 0) + ilo
                            local ihiCum = (legCum[sLeg] or 0) + ihi
                            local od = 0
                            if refCum < iloCum then od = iloCum - refCum
                            elseif refCum > ihiCum then od = refCum - ihiCum end
                            if od < bestODist then
                                bestOlo, bestOhi, bestODist = ilo, ihi, od
                            end
                        end
                    end
                end
                if bestOlo then
                    lo, hi = bestOlo, bestOhi
                    matched = matched + 1
                    if other.strong then anyStrong = true end
                    if other.kind == "loot" then kind = "loot" end
                end
            end
        end

        local loCum = (legCum[sLeg] or 0) + lo
        local hiCum = (legCum[sLeg] or 0) + hi
        local targetYd, routeDist
        if refCum < loCum then
            targetYd, routeDist = lo, loCum - refCum
        elseif refCum > hiCum then
            targetYd, routeDist = hi, refCum - hiCum
        else
            targetYd, routeDist = refDist, 0
        end

        local sLegObj = anchors.legs and anchors.legs[sLeg]
        local _, _, _, _, tx, ty, tz = evalLegPose(sLegObj, targetYd)
        local dx, dy, dz = tx - cx, ty - cy, tz - cz
        local euclid = math_sqrt(dx * dx + dy * dy + dz * dz)
        local score = math_min(routeDist, euclid * 1.15)
        if area and inSubZone(anchors, area, sLeg, targetYd, 25) then
            score = score * 0.35
        end
        if unkilledLeg and sLeg > unkilledLeg then
            score = score + (anchoredPast and 160 or (UNKILLED_BOSS_PENALTY_YD * (sLeg - unkilledLeg)))
        end

        if matched > bestMatched or (matched == bestMatched and score < bestScore) then
            bestMatched = matched
            bestScore = score
            bestLeg = sLeg
            bestLo = lo
            bestHi = hi
            bestTargetYd = targetYd
            bestKind = kind
            bestStrong = anyStrong
        end
    end

    if not bestLeg then return false end

    local curCum = (legCum[state.leg] or 0) + state.distYd
    local bestLoCum = (legCum[bestLeg] or 0) + bestLo
    local bestHiCum = (legCum[bestLeg] or 0) + bestHi
    local actualDist = 0
    if state.leg ~= bestLeg or state.distYd < bestLo or state.distYd > bestHi then
        if curCum < bestLoCum then
            actualDist = bestLoCum - curCum
        elseif curCum > bestHiCum then
            actualDist = curCum - bestHiCum
        else
            actualDist = math_min(math_abs(curCum - bestLoCum), math_abs(curCum - bestHiCum))
        end
    end

    local pad = (bestKind == "loot" and PACK_PAD_LOOT)
        or (bestStrong and PACK_PAD_NEAR)
        or PACK_PAD_FAR

    if state.leg == bestLeg and actualDist <= pad and not recovering then
        local prevRad = state.radiusYd
        local nextRad = math_min(state.radiusYd, bestStrong and 18 or 26)
        local nextConf = math_max(state.confidence, bestStrong and 0.80 or 0.72)
        state.odometerYd = 0
        state.baseRadiusYd = nextRad
        state.radiusYd = nextRad
        state.baseConfidence = nextConf
        state.confidence = nextConf
        state.lastAnchorSource = bestKind
        state.lastSnapAt = now
        state.lastStepAt = now
        Location.plate = bestLeg
        if bestStrong or bestKind == "loot" then Location.near = bestLeg end
        if math_abs(prevRad - nextRad) >= 2.0 then
            state.dirtyVisual = true
            return true
        end
        return false
    end

    local snapYd = bestTargetYd
    if state.leg == bestLeg and not bestStrong and bestKind ~= "loot" and not recovering then
        if state.distYd < bestLo then
            snapYd = math_max(state.distYd, bestLo - 18)
        elseif state.distYd > bestHi then
            snapYd = math_min(state.distYd, bestHi + 18)
        end
    end
    local lg = anchors.legs and anchors.legs[bestLeg]
    local lenYd = (lg and lg.lenYd) or snapYd
    if snapYd < 0 then snapYd = 0 elseif snapYd > lenYd then snapYd = lenYd end

    local span = math_max(0, bestHi - bestLo)
    local effRad = math_max(12, math_min(28, 12 + span * 0.12))
    local effConf
    if bestKind == "loot" then
        effConf = 0.90
        effRad = math_min(effRad, 14)
    elseif bestStrong then
        effConf = 0.84
        effRad = math_min(effRad, 18)
    elseif bestMatched >= 2 then
        effConf = 0.80
        effRad = math_min(effRad, 20)
    else
        effConf = 0.74
    end

    state.leg = bestLeg
    state.distYd = snapYd
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = effConf
    state.baseRadiusYd = effRad
    state.confidence = effConf
    state.radiusYd = effRad
    state.source = bestKind
    state.lastAnchorSource = bestKind
    state.lastSnapAt = now
    state.lastStepAt = now
    state.dirtyVisual = true

    local snappedFar = (not state.freeActive) or (not state.freeX) or (not state.freeY)
    if state.freeActive and state.freeX and state.freeY and lg then
        local _, _, _, _, ax, ay, az = evalLegPose(lg, snapYd)
        local dFree = math_sqrt((state.freeX - ax) ^ 2 + (state.freeY - ay) ^ 2 + ((state.freeZ or az) - az) ^ 2)
        if bestKind == "loot" or dFree > 45 then
            snappedFar = true
            syncFreeFromLeg(anchors, bestLeg, snapYd)
        elseif dFree > 26 then
            local b = bestStrong and 0.35 or 0.20
            setFreeScenePose(d, state.freeX + (ax - state.freeX) * b, state.freeY + (ay - state.freeY) * b,
                (state.freeZ or az) + (az - (state.freeZ or az)) * b, lg.page)
        end
    else
        syncFreeFromLeg(anchors, bestLeg, snapYd)
    end

    if bestKind == "loot" or bestStrong or snappedFar then
        lastGpsHold.active = false
        seedIndoorGps(d, state.freeX, state.freeY, state.freeZ, state.freePage)
    end

    Location.near = (bestKind == "loot" or bestStrong) and bestLeg or nil
    Location.plate = bestLeg

    maybeBroadcast(now, true)
    return true
end

local function applyFusion(now)
    local d = state.dungeon
    if not d or not state.active or state.dead then return false end
    if now < (state.manualLockUntil or 0) then return false end
    local anchors = getAnchors(d)
    if not anchors or (not anchors.npcs and not anchors.packs) then return false end

    local legCum = ensureLegOffsets(anchors)
    local area = ns.state and ns.state.area
    local unkilledLeg = firstUnkilledBossLeg(d, anchors)
    local npcs = anchors.npcs
    local packs = anchors.packs
    obsCount = 0
    packCount = 0

    for nid, expAt in pairs(lootObs) do
        if now >= expAt then
            lootObs[nid] = nil
        else
            local cands = npcs and npcs[nid]
            if cands then
                local c = chooseBestCandidate(anchors, cands, area, unkilledLeg)
                local w = W_LOOT / (1 + (c.rad or 12) / 30)
                pushObs((legCum[c.leg] or 0) + (c.distYd or 0), c.leg, c.distYd or 0, c.rad or 12, w, "loot", true)
            elseif packs and packs[nid] then
                pushPackObs(nid, packs[nid], W_LOOT, "loot", true)
            end
        end
    end

    local liveTarget = ns.UnitNpcID and ns.UnitNpcID("target")
    if liveTarget then targetNpc = liveTarget end
    local targetHandled = false
    if targetNpc then
        local cands = npcs and npcs[targetNpc]
        local pSegs = (not cands) and packs and packs[targetNpc]
        if cands or pSegs then
            targetHandled = true
            local near = safeUnitNear("target")
            local dead = safeUnitDead("target")
            local bestCand = cands and chooseBestCandidate(anchors, cands, area, unkilledLeg) or nil
            -- CheckInteractDistance returns false on dead enemy corpses in WoW; allow explicitly
            -- targeted visible boss/unique corpses (e.g. clicking Zum'rah's corpse at your feet).
            local deadBossOrUnique = dead and bestCand ~= nil
                and (bestCand.boss or #cands == 1) and safeUnitVisible("target")

            if near or not dead or deadBossOrUnique or (cands and safeUnitNonHostile("target")) then
                local baseW = near and W_TARGET_NEAR or W_TARGET_FAR
                if bestCand then
                    if bestCand.boss then baseW = baseW * 1.25 end
                    local w = baseW / (1 + (bestCand.rad or 15) / 30)
                    pushObs((legCum[bestCand.leg] or 0) + (bestCand.distYd or 0), bestCand.leg, bestCand.distYd or 0,
                        bestCand.rad or 15, w, bestCand.boss and "boss" or "npc",
                        near or bestCand.boss or deadBossOrUnique)
                else
                    pushPackObs(targetNpc, pSegs, baseW, "npc", near)
                end
            end
        end
    end
    if not targetHandled then
        local _, sa, isBoss = resolveStepByUnit(d, anchors, "target")
        if sa then
            local near = safeUnitNear("target")
            local dead = safeUnitDead("target")
            local deadBoss = dead and isBoss and safeUnitVisible("target")
            if near or not dead or deadBoss or safeUnitNonHostile("target") then
                local baseW = near and W_TARGET_NEAR or W_TARGET_FAR
                if isBoss then baseW = baseW * 1.25 end
                pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 12, baseW, isBoss and "boss" or "npc", near or isBoss)
            end
        end
    end

    for unit, nid in pairs(plates) do
        local liveId = ns.UnitNpcID and ns.UnitNpcID(unit)
        local liveSid = (not liveId) and resolveStepByUnit(d, anchors, unit) or nil
        if not liveId and not liveSid then
            plates[unit] = nil
            nid = nil
        elseif liveId and liveId ~= nid then
            plates[unit] = liveId
            nid = liveId
        elseif liveSid and liveSid ~= nid then
            plates[unit] = liveSid
            nid = liveSid
        end
        local cands = (type(nid) == "number") and npcs and npcs[nid]
        local pSegs = (not cands) and (type(nid) == "number") and packs and packs[nid]
        if cands or pSegs then
            local dead = safeUnitDead(unit)
            if not dead then
                local near = safeUnitNear(unit)
                local baseW = near and W_PLATE_NEAR or W_PLATE_FAR
                if cands then
                    local c = chooseBestCandidate(anchors, cands, area, unkilledLeg)
                    if c.boss then baseW = baseW * 1.3 end
                    local w = baseW / (1 + (c.rad or 18) / 30)
                    pushObs((legCum[c.leg] or 0) + (c.distYd or 0), c.leg, c.distYd or 0, c.rad or 18, w, c.boss and "boss" or "npc", near or c.boss)
                else
                    pushPackObs(nid, pSegs, baseW, "npc", near)
                end
            end
        else
            local _, sa, isBoss = resolveStepByUnit(d, anchors, unit)
            if sa and not safeUnitDead(unit) then
                local near = safeUnitNear(unit)
                local baseW = near and W_PLATE_NEAR or W_PLATE_FAR
                if isBoss then baseW = baseW * 1.3 end
                pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 12, baseW, isBoss and "boss" or "npc", near or isBoss)
            end
        end
    end

    if mouseNpc and now < mouseExpires then
        local cands = (type(mouseNpc) == "number") and npcs and npcs[mouseNpc]
        local pSegs = (not cands) and (type(mouseNpc) == "number") and packs and packs[mouseNpc]
        if cands or pSegs then
            local near = safeUnitNear("mouseover")
            local baseW = near and W_MOUSE_NEAR or W_MOUSE_FAR
            if cands then
                local c = chooseBestCandidate(anchors, cands, area, unkilledLeg)
                local mBaseW = c.boss and (baseW * 1.25) or baseW
                local w = mBaseW / (1 + (c.rad or 18) / 30)
                pushObs((legCum[c.leg] or 0) + (c.distYd or 0), c.leg, c.distYd or 0, c.rad or 18, w, c.boss and "boss" or "npc", near or c.boss)
            else
                pushPackObs(mouseNpc, pSegs, baseW, "npc", near)
            end
        elseif type(mouseNpc) == "string" and anchors.steps and anchors.steps[mouseNpc] then
            local sa = anchors.steps[mouseNpc]
            local near = safeUnitNear("mouseover")
            local baseW = near and W_MOUSE_NEAR or W_MOUSE_FAR
            local m = getStepMatchers(d, anchors)
            local isBoss = m and m.isBoss and m.isBoss[mouseNpc] == true
            local mBaseW = isBoss and (baseW * 1.25) or baseW
            pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 12, mBaseW, isBoss and "boss" or "npc", near or isBoss)
        end
    elseif mouseNpc and now >= mouseExpires then
        mouseNpc = nil
    end

    for u, info in pairs(partyTargetObs) do
        if now >= info.expires then
            partyTargetObs[u] = nil
        else
            local cands = (type(info.npc) == "number") and npcs and npcs[info.npc]
            if cands then
                local c = chooseBestCandidate(anchors, cands, area, unkilledLeg)
                local w = W_PARTY_TARGET / (1 + (c.rad or 20) / 30)
                pushObs((legCum[c.leg] or 0) + (c.distYd or 0), c.leg, c.distYd or 0, c.rad or 20, w, "npc", false)
            elseif (type(info.npc) == "number") and packs and packs[info.npc] then
                pushPackObs(info.npc, packs[info.npc], W_PARTY_TARGET, "npc", false)
            elseif type(info.npc) == "string" and anchors.steps and anchors.steps[info.npc] then
                local sa = anchors.steps[info.npc]
                pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 14, W_PARTY_TARGET, "npc", false)
            end
        end
    end

    if obsCount == 0 then
        if packCount > 0 then
            return applyPackFusion(now, d, anchors, legCum, area, unkilledLeg)
        end
        return false
    end

    local seedIdx, seedW = 1, obsPool[1].weight
    for i = 2, obsCount do
        if obsPool[i].weight > seedW then
            seedIdx, seedW = i, obsPool[i].weight
        end
    end
    local seed = obsPool[seedIdx]

    local sumW, sumCum, sumRad, strongHits, totalHits = 0, 0, 0, 0, 0
    local bestKind = seed.kind
    for i = 1, obsCount do
        local o = obsPool[i]
        if math_abs(o.cumYd - seed.cumYd) <= 110 then
            sumW = sumW + o.weight
            sumCum = sumCum + o.cumYd * o.weight
            sumRad = sumRad + o.rad * o.weight
            totalHits = totalHits + 1
            if o.strong then strongHits = strongHits + 1 end
            if o.kind == "loot" then bestKind = "loot"
            elseif o.kind == "boss" and bestKind ~= "loot" then bestKind = "boss" end
        end
    end
    if sumW <= 0 then return false end

    local avgCum = sumCum / sumW
    local avgRad = sumRad / sumW
    local curCum = (legCum[state.leg] or 0) + state.distYd

    if strongHits == 0 and totalHits == 1 and seed.weight < 0.7 and state.confidence > 0.7 and math_abs(avgCum - curCum) > 120 then
        return false
    end

    local newLeg, newDist = cumToLegDist(anchors, avgCum)
    local effRad = math_max(10, math_min(28, avgRad / math_sqrt(math_max(1, totalHits))))
    local effConf
    if bestKind == "loot" then
        effConf = 0.98
        effRad = math_min(effRad, 10)
    elseif strongHits > 0 then
        effConf = math_min(0.95, 0.80 + 0.05 * totalHits)
        effRad = math_min(effRad, 14)
    else
        effConf = math_min(0.84, 0.68 + 0.05 * totalHits)
    end

    local jump = math_abs(avgCum - curCum)
    if jump < 25 and state.source ~= "start" and bestKind ~= "loot" then
        local blend = strongHits > 0 and 0.65 or 0.40
        local blendedCum = curCum + (avgCum - curCum) * blend
        newLeg, newDist = cumToLegDist(anchors, blendedCum)
    end

    state.leg = newLeg
    state.distYd = newDist
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = effConf
    state.baseRadiusYd = effRad
    state.confidence = effConf
    state.radiusYd = effRad
    state.source = bestKind
    state.lastAnchorSource = bestKind
    state.lastSnapAt = now
    state.lastStepAt = now
    state.dirtyVisual = true

    if state.freeActive and state.freeX and state.freeY and anchors.legs[newLeg] then
        local _, _, _, _, ax, ay, az = evalLegPose(anchors.legs[newLeg], newDist)
        local dFree = math_sqrt((state.freeX - ax) ^ 2 + (state.freeY - ay) ^ 2 + ((state.freeZ or az) - az) ^ 2)
        if bestKind == "loot" or dFree > 55 then
            syncFreeFromLeg(anchors, newLeg, newDist)
        elseif dFree > 24 then
            -- Gentle drift correction only when well away from observed room; preserve lateral room offset when nearby!
            local b = strongHits > 0 and 0.42 or 0.22
            setFreeScenePose(d, state.freeX + (ax - state.freeX) * b, state.freeY + (ay - state.freeY) * b,
                (state.freeZ or az) + (az - (state.freeZ or az)) * b, anchors.legs[newLeg].page)
        end
    else
        syncFreeFromLeg(anchors, newLeg, newDist)
    end

    if bestKind == "loot" or bestKind == "boss" or strongHits > 0 then
        lastGpsHold.active = false
        seedIndoorGps(d, state.freeX, state.freeY, state.freeZ, state.freePage)
    end

    Location.near = (bestKind == "loot" or strongHits > 0) and newLeg or nil
    Location.plate = newLeg

    maybeBroadcast(now, jump >= 15)
    return true
end

local function integrateOdometer(now)
    if not state.active or state.dead then return false end
    local d = state.dungeon
    local anchors = getAnchors(d)
    if not anchors or not anchors.legs or #anchors.legs == 0 then return false end

    if state.lastStepAt <= 0 then
        state.lastStepAt = now
        return false
    end
    local dt = now - state.lastStepAt
    if dt <= 0.001 then return false end
    if dt > MAX_DT then dt = MAX_DT end
    state.lastStepAt = now

    local speed, facing, vx, vy, runSpeed = readFreeMotion()
    state._lastMotionAt = now
    state._lastMotionSpeed = speed
    if facing ~= nil then
        if state.liveFacing == nil or math_abs(facing - state.liveFacing) >= 0.01 then
            state.dirtyVisual = true
        end
        state.liveFacing = facing
    else
        state.liveFacing = nil
    end

    if speed <= 0.05 then
        maybeBroadcast(now, false)
        return false
    end

    if state.odometerYd > 12 and next(lootObs) ~= nil then
        for nid in pairs(lootObs) do lootObs[nid] = nil end
    end

    -- Free 2D/3D vector dead-reckoning when live heading + FloorHeights are available:
    -- moves smoothly in full 2D (forward, back, left/right strafe, diagonal, and in combat)
    -- with CASC walkable floor-height snapping & corridor wall sliding.
    local FH = ns.FloorHeights
    if facing ~= nil and FH and FH.Has and FH.Has(d.key) then
        if not (state.freeX and state.freeY and state.freeZ) then
            syncFreeFromLeg(anchors, state.leg, state.distYd)
        end
        if state.freeX and state.freeY and state.freeZ then
            -- WorldToScene is (-wx, -wy, wz) + offset, so scene velocity is (-vx, -vy)
            local dsx = -vx * dt
            local dsy = -vy * dt
            local stepYd = math_sqrt(dsx * dsx + dsy * dsy)
            if stepYd < 0.0001 then
                maybeBroadcast(now, false)
                return false
            end

            local curX, curY, curZ = state.freeX, state.freeY, state.freeZ
            local nx, ny = curX + dsx, curY + dsy
            local szPage = resolveSubzonePageHint(d)

            local snapZ, snapPg, found, dz, ring = FH.Snap(d.key, nx, ny, curZ, curZ, state.freePage, szPage)
            local walkable = found and ring == 0 and (dz or 999) <= 22
            local outX, outY, outZ, outPg = nx, ny, snapZ, snapPg

            if not walkable then
                -- Corridor wall sliding: test X-only and Y-only motion strictly inside ring-0 walkable cells
                local xZ, xPg, xF, xDZ, xR = FH.Snap(d.key, nx, curY, curZ, curZ, state.freePage, szPage)
                local yZ, yPg, yF, yDZ, yR = FH.Snap(d.key, curX, ny, curZ, curZ, state.freePage, szPage)
                local xOk = xF and xR == 0 and (xDZ or 999) <= 22
                local yOk = yF and yR == 0 and (yDZ or 999) <= 22
                if xOk and (not yOk or math_abs(dsx) >= math_abs(dsy)) then
                    outX, outY, outZ, outPg = nx, curY, xZ, xPg
                    walkable = true
                elseif yOk then
                    outX, outY, outZ, outPg = curX, ny, yZ, yPg
                    walkable = true
                end
                -- Diagonal/tangential slide for narrow curved/angled bridges
                if not walkable then
                    for i = 1, #SLIDE_ANGLES do
                        local ca, sa = SLIDE_ANGLES[i][1], SLIDE_ANGLES[i][2]
                        local rx = curX + dsx * ca - dsy * sa
                        local ry = curY + dsx * sa + dsy * ca
                        local rZ, rPg, rF, rDZ, rR = FH.Snap(d.key, rx, ry, curZ, curZ, state.freePage, szPage)
                        if rF and rR == 0 and (rDZ or 999) <= 22 then
                            outX, outY, outZ, outPg = rx, ry, rZ, rPg
                            walkable = true
                            break
                        end
                    end
                end
                if not walkable then
                    if FH.ClampToWalkable then
                        local csx, csy, csz, cpg, cok, cdist = FH.ClampToWalkable(d.key, nx, ny, curZ, curZ, state.freePage, szPage, 16.0)
                        if cok and (cdist or 99) <= 16.0 and math_abs(csz - curZ) <= 22 then
                            outX, outY, outZ, outPg = csx, csy, csz, cpg
                            walkable = true
                        end
                    elseif found and (dz or 999) <= 26 then
                        local _, _, latDist = projectSceneToNearestLeg(anchors, nx, ny, snapZ, snapPg)
                        if latDist <= 38 then
                            outX, outY, outZ, outPg = nx, ny, snapZ, snapPg
                            walkable = true
                        end
                    end
                end
            end

            if not walkable then
                maybeBroadcast(now, false)
                return false
            end

            -- Weak-signal / prolonged dead-reckoning soft corridor pull (zero effect on short room strafing!)
            if state.odometerYd > 18.0 and ns.IndoorGPS and ns.IndoorGPS.ApplySoftCorridorPull then
                if hotCache.defaultPull and ns.IndoorGPS.ApplySoftCorridorPull == hotCache.defaultPull then
                    outX, outY = applySoftCorridorPullFast(anchors, d.key, outX, outY, outZ, outPg or state.freePage, dt * 0.30)
                else
                    outX, outY = ns.IndoorGPS.ApplySoftCorridorPull(d.key, outX, outY, outZ, outPg or state.freePage, dt * 0.30)
                end
            end

            local pg, u, v, r3reg = FH.SceneToPage(d.key, outX, outY, outZ, outPg or state.freePage)
            if pg and u and v then
                local mdx, mdy = outX - curX, outY - curY
                local movedSq = mdx * mdx + mdy * mdy
                if movedSq < 1e-6 then
                    maybeBroadcast(now, false)
                    return false
                end
                local movedYd = math_sqrt(movedSq)
                state.freeActive = true
                state.freeX, state.freeY, state.freeZ = outX, outY, outZ
                state.freePage, state.freeR3Reg = pg, r3reg
                state.freeU, state.freeV = u, v

                local nearLeg, nearDist = projectSceneToNearestLeg(anchors, outX, outY, outZ, pg)
                state.leg = nearLeg
                state.distYd = nearDist
                state.odometerYd = state.odometerYd + movedYd
                state.radiusYd = math_min(36, state.baseRadiusYd + state.odometerYd * 0.11)
                state.confidence = math_max(0.32, state.baseConfidence * math_exp(-state.odometerYd / 200))
                if state.odometerYd >= 4.0 then
                    state.source = "odometer"
                end
                state.dirtyVisual = true

                if (now - (state.lastBroadcastAt or 0)) >= BROADCAST_FLAG_MIN_INTERVAL then
                    freeBroadcastOut.page = pg
                    freeBroadcastOut.u, freeBroadcastOut.v = u, v
                    freeBroadcastOut.x, freeBroadcastOut.y, freeBroadcastOut.z = outX, outY, outZ
                    freeBroadcastOut.conf = state.confidence
                    freeBroadcastOut.heading = state.liveFacing
                    maybeBroadcast(now, false, freeBroadcastOut)
                end
                return true
            end
        end
    end

    -- While IndoorGPS is actively sweeping & healthy (e.g. briefly reacquiring after a 180-deg turn when
    -- live heading is unavailable), HOLD position instead of wiping free2D and advancing 1D odometer blindly forward!
    if ns.IndoorGPS and ns.IndoorGPS.GetStatus then
        local gs = ns.IndoorGPS.GetStatus()
        if gs and gs.active and not gs.yielded and not gs.apiBlocked
            and (gs.locked or gs.reacquiring or (gs.goodNodes or 0) >= 3 or lastGpsHold.active) then
            maybeBroadcast(now, false)
            return false
        end
    end

    state.freeActive = false
    if safePlayerInCombat() then
        maybeBroadcast(now, false)
        return false
    end

    local reversing = isBackpedalSpeed(speed, runSpeed)

    local deltaYd = speed * dt * ODOMETER_SCALE
    local legs = anchors.legs
    local nLegs = #legs
    local legIdx = state.leg
    local distYd

    if reversing then
        distYd = state.distYd - deltaYd
        while distYd < 0 and legIdx > 1 do
            legIdx = legIdx - 1
            distYd = (legs[legIdx].lenYd or 0) + distYd
        end
        if distYd < 0 then distYd = 0 end
        state.bossHoldYd = 0
    else
        distYd = state.distYd + deltaYd
        local rem = 0
        while legIdx <= nLegs do
            local lg = legs[legIdx]
            local len = lg.lenYd or 1
            if distYd <= len then
                state.bossHoldYd = 0
                break
            end
            rem = distYd - len
            if legIdx >= nLegs then
                distYd = len
                break
            end
            local nextLg = legs[legIdx + 1]
            local sameTarget = nextLg and nextLg.to == lg.to
            if sameTarget or isStepDoneOrPassable(d, lg.to) then
                legIdx = legIdx + 1
                distYd = rem
                state.bossHoldYd = 0
            else

                distYd = len
                break
            end
        end
    end

    if legIdx == state.leg and math_abs(distYd - state.distYd) < 0.0001 then
        maybeBroadcast(now, false)
        return false
    end

    state.leg = legIdx
    state.distYd = distYd
    state.odometerYd = state.odometerYd + deltaYd
    state.radiusYd = math_min(45, state.baseRadiusYd + state.odometerYd * 0.14)
    state.confidence = math_max(0.25, state.baseConfidence * math_exp(-state.odometerYd / 160))
    if state.odometerYd >= 4.0 then
        state.source = "odometer"
    end
    state.dirtyVisual = true

    maybeBroadcast(now, false)
    return true
end

function Location.enabled(d)
    local cur = ns.state and ns.state.current
    if not d or d ~= cur or (ns.state and ns.state.detectionPending) then return false end
    if ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false) then return false end
    if not safePlayerAlive() then return false end
    return getAnchors(d) ~= nil
end

function Location.clearObservations()
    for u in pairs(plates) do plates[u] = nil end
    for nid in pairs(lootObs) do lootObs[nid] = nil end
    for u in pairs(partyTargetObs) do partyTargetObs[u] = nil end
    targetNpc = nil
    mouseNpc = nil
    mouseExpires = 0
    Location.near = nil
    Location.plate = nil
end

function Location.reset(d)
    Location.clearObservations()
    Location.ResetSmoothing()
    d = d or (ns.state and ns.state.current)
    local anchors = getAnchors(d)
    local now = safeNow()
    state.dead = not safePlayerAlive()
    state.lastStepAt = now
    state.lastStepRunAt = nil
    state._lastMotionAt = nil
    state._lastMotionSpeed = nil
    hotCache.szDungeon, hotCache.szArea, hotCache.szPage = nil, nil, nil
    hotCache.faceKey = nil
    state.manualLockUntil = 0
    if d and anchors and anchors.legs and #anchors.legs > 0 then
        local st = anchors.start
        state.key = d.key
        state.dungeon = d
        state.active = true
        state.leg = (st and st.leg) or 1
        state.distYd = (st and st.distYd) or 0
        state.odometerYd = 0
        state.bossHoldYd = 0
        state.baseConfidence = 1.0
        state.baseRadiusYd = 10.0
        state.confidence = 1.0
        state.radiusYd = 10.0
        state.source = "start"
        state.lastAnchorSource = "start"
        state.lastSnapAt = now
        state.dirtyVisual = true
        syncFreeFromLeg(anchors, state.leg, state.distYd)
    else
        state.key = nil
        state.dungeon = nil
        state.active = false
        state.freeActive = false
        state.freeX, state.freeY, state.freeZ = nil, nil, nil
        state.freePage, state.freeR3Reg, state.freeU, state.freeV = nil, nil, nil, nil
        state.liveFacing = nil
    end
end

local pendingReload = false

function Location.setReloading(flag)
    pendingReload = flag == true
end

function Location.saveState()
    if not (state.active and state.key and ns.char and ns.char.progress) then return end
    if ns.char.progress.key == state.key then
        ns.char.progress.lastLoc = {
            key = state.key,
            leg = state.leg,
            distYd = state.distYd,
            fx = state.freeActive and state.freeX or nil,
            fy = state.freeActive and state.freeY or nil,
            fz = state.freeActive and state.freeZ or nil,
            fpg = state.freeActive and state.freePage or nil,
            t = time and time() or 0,
        }
    end
end

local function inspectPlateUnit(d, anchors, u)
    if type(u) ~= "string" then return false end
    local nid = ns.UnitNpcID and ns.UnitNpcID(u)
    if hasNpcOrPack(anchors, nid) then
        plates[u] = nid
        return true
    end
    local sid = resolveStepByUnit(d, anchors, u)
    if sid then
        plates[u] = sid
        return true
    end
    return false
end

local function scanInitialUnits(d)
    local anchors = getAnchors(d)
    if not anchors or not ns.UnitNpcID then return false end
    local found = false
    local tnid = ns.UnitNpcID("target")
    if hasNpcOrPack(anchors, tnid) then
        targetNpc = tnid
        found = true
    elseif resolveStepByUnit(d, anchors, "target") then
        found = true
    end
    if C_NamePlate and type(C_NamePlate.GetNamePlates) == "function" then
        local list = ns.UnwrapSafeValue(C_NamePlate.GetNamePlates)
        if type(list) == "table" then
            for i = 1, #list do
                local frame = list[i]
                local tok = frame and (frame.namePlateUnitToken or (frame.UnitFrame and frame.UnitFrame.unit))
                local u = ns.CoerceSafeString(tok)
                if u and inspectPlateUnit(d, anchors, u) then
                    found = true
                end
            end
        end
    end
    for i = 1, 40 do
        if inspectPlateUnit(d, anchors, NAMEPLATE_UNITS[i]) then
            found = true
        end
    end
    if found then
        return applyFusion(safeNow())
    end
    return false
end

function Location.enter(d)
    for k in pairs(partyPeers) do partyPeers[k] = nil end
    state.lastBroadcastAt = 0
    state.lastBroadcastLeg = 0
    state.lastBroadcastDist = -999
    state.lastBroadcastX = nil
    state.lastBroadcastY = nil
    state.lastBroadcastFlags = nil
    state.lastPlateScanAt = 0
    Location.reset(d)
    if ns.IndoorGPS then
        if ns.IndoorGPS.ResetForDungeon then ns.IndoorGPS.ResetForDungeon(d and d.key or nil) end
        if ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
    end
    ensurePrefix()

    local isReload = pendingReload
    pendingReload = false

    if isReload and state.active and state.dungeon and ns.char and ns.char.progress then
        local anchors = getAnchors(state.dungeon)
        local p = ns.char.progress
        local saved = p.lastLoc
        local nowEpoch = time and time() or 0
        if saved and saved.key == state.key and saved.leg and anchors and anchors.legs and anchors.legs[saved.leg]
            and (nowEpoch == 0 or math_abs(nowEpoch - (saved.t or 0)) <= 30 * 60) then
            local maxLen = anchors.legs[saved.leg].lenYd or 0
            state.leg = saved.leg
            state.distYd = math_max(0, math_min(maxLen, saved.distYd or 0))
            state.source = "odometer"
            state.lastAnchorSource = "odometer"
            state.baseConfidence = 0.78
            state.confidence = 0.78
            state.baseRadiusYd = 18
            state.radiusYd = 18
            state.dirtyVisual = true
            if saved.fx and saved.fy and saved.fz then
                if not setFreeScenePose(state.dungeon, saved.fx, saved.fy, saved.fz, saved.fpg) then
                    syncFreeFromLeg(anchors, state.leg, state.distYd)
                end
            else
                syncFreeFromLeg(anchors, state.leg, state.distYd)
            end
        elseif p.key == state.key and p.history and #p.history > 0 and p.done and anchors and anchors.steps then
            local lastSid
            for hi = #p.history, 1, -1 do
                local cand = p.history[hi]
                if cand and p.done[cand] == true and anchors.steps[cand] then
                    lastSid = cand
                    break
                end
            end
            local sa = lastSid and anchors.steps[lastSid]
            if sa then
                state.leg = sa.leg
                state.distYd = sa.distYd or 0
                state.source = "boss"
                state.lastAnchorSource = "boss"
                state.baseConfidence = 0.80
                state.confidence = 0.80
                state.baseRadiusYd = 16
                state.radiusYd = 16
                state.dirtyVisual = true
                syncFreeFromLeg(anchors, state.leg, state.distYd)
            end
        end
    end

    if state.active and state.dungeon then
        scanInitialUnits(state.dungeon)
        if C_Timer and C_Timer.After then
            local captured = state.dungeon
            C_Timer.After(0.6, function()
                if state.active and state.dungeon == captured then
                    if scanInitialUnits(captured) then scheduleRedraw() end
                end
            end)
        end
    end
    maybeBroadcast(safeNow(), true)
end

function Location.leave()

    Location.saveState()
    if ns.IndoorGPS and ns.IndoorGPS.Deactivate then
        ns.IndoorGPS.Deactivate(false)
    end
    Location.clearObservations()
    Location.ResetSmoothing()
    for k in pairs(partyPeers) do partyPeers[k] = nil end
    state.key = nil
    state.dungeon = nil
    state.active = false
    state.dead = false
    state.freeActive = false
    state.freeX, state.freeY, state.freeZ = nil, nil, nil
    state.freePage, state.freeR3Reg, state.freeU, state.freeV = nil, nil, nil, nil
    state.liveFacing = nil
    state._lastMotionAt = nil
    state._lastMotionSpeed = nil
    hotCache.szDungeon, hotCache.szArea, hotCache.szPage = nil, nil, nil
    hotCache.faceKey = nil
    state.lastBroadcastFlags = nil
    state.dirtyVisual = true
end

function Location.OnGPSStateChanged()
    state.dirtyVisual = true
    scheduleRedraw()
end

function Location.boss(npc)
    local d = ns.state and ns.state.current
    if not (d and npc and ns.db) then return end
    local i, step = ns.StepByNpc and ns.StepByNpc(d, npc)
    if not step or step.kind ~= "boss" then return end
    local point = d.bliz and d.bliz.steps and d.bliz.steps[step.id]
    if point and point.pos and not point.alt then return i end
end

function Location.nameplate(unit, removed)
    local d = ns.state and ns.state.current
    if not d or type(unit) ~= "string" then return end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    if removed then
        if plates[unit] ~= nil then
            plates[unit] = nil
        end
        return
    end
    local nid = ns.UnitNpcID and ns.UnitNpcID(unit)
    local anchors = getAnchors(d)
    if hasNpcOrPack(anchors, nid) then
        plates[unit] = nid
        if applyFusion(safeNow()) then scheduleRedraw() end
    else
        local sid = resolveStepByUnit(d, anchors, unit)
        if sid then
            plates[unit] = sid
            if applyFusion(safeNow()) then scheduleRedraw() end
        else
            plates[unit] = nil
        end
    end
end

function Location.targetChanged()
    local d = ns.state and ns.state.current
    if not d then return end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local nid = ns.UnitNpcID and ns.UnitNpcID("target")
    local anchors = getAnchors(d)
    if hasNpcOrPack(anchors, nid) then
        targetNpc = nid
        if applyFusion(safeNow()) then scheduleRedraw() end
    elseif resolveStepByUnit(d, anchors, "target") then
        targetNpc = nil
        if applyFusion(safeNow()) then scheduleRedraw() end
    else
        targetNpc = nil
    end
end

function Location.mouseover()
    local d = ns.state and ns.state.current
    if not d then return end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local nid = ns.UnitNpcID and ns.UnitNpcID("mouseover")
    local anchors = getAnchors(d)
    if hasNpcOrPack(anchors, nid) then
        mouseNpc = nid
        mouseExpires = safeNow() + MOUSEOVER_TTL
        if applyFusion(safeNow()) then scheduleRedraw() end
    else
        local sid = resolveStepByUnit(d, anchors, "mouseover")
        if sid then
            mouseNpc = sid
            mouseExpires = safeNow() + MOUSEOVER_TTL
            if applyFusion(safeNow()) then scheduleRedraw() end
        end
    end
end

function Location.unitTarget(unit)
    local d = ns.state and ns.state.current
    if not d or type(unit) ~= "string" then return end
    if not state.active or state.dungeon ~= d then return end
    local nid = ns.UnitNpcID and ns.UnitNpcID(unit)
    local anchors = getAnchors(d)
    local key = hasNpcOrPack(anchors, nid) and nid or resolveStepByUnit(d, anchors, unit)
    if key then
        local slot = partyTargetObs[unit]
        if not slot then
            slot = {}
            partyTargetObs[unit] = slot
        end
        slot.npc = key
        slot.expires = safeNow() + PARTY_TARGET_TTL
        if applyFusion(safeNow()) then scheduleRedraw() end
    end
end

local function snapToStepAnchor(d, anchors, sid, src, conf, rad, now)
    if not d or not anchors or not sid then return false end
    if now < (state.manualLockUntil or 0) then return false end
    local sa = anchors.steps and anchors.steps[sid]
    if not sa then return false end
    state.leg = sa.leg
    state.distYd = sa.distYd or 0
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = conf
    state.baseRadiusYd = rad
    state.confidence = conf
    state.radiusYd = rad
    state.source = src
    state.lastAnchorSource = src
    state.lastSnapAt = now
    state.lastStepAt = now
    state.dirtyVisual = true
    syncFreeFromLeg(anchors, sa.leg, sa.distYd or 0)
    lastGpsHold.active = false
    seedIndoorGps(d, state.freeX or sa.x, state.freeY or sa.y, state.freeZ or sa.z, state.freePage or sa.page)
    Location.near = sa.leg
    Location.plate = sa.leg
    maybeBroadcast(now, true)
    scheduleRedraw()
    return true
end

function Location.looted(npcOrList, lootItems)
    local d = ns.state and ns.state.current
    if not d or not Location.enabled(d) then return end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local anchors = getAnchors(d)
    if not anchors then return end
    local now = safeNow()
    local added = false
    if type(npcOrList) == "table" then
        for _, nid in ipairs(npcOrList) do
            if hasNpcOrPack(anchors, nid) then
                lootObs[nid] = now + LOOT_TTL
                added = true
            end
        end
    elseif type(npcOrList) == "number" then
        if hasNpcOrPack(anchors, npcOrList) then
            lootObs[npcOrList] = now + LOOT_TTL
            added = true
        elseif d.steps and d.steps[npcOrList] and d.steps[npcOrList].npc then

            for _, nid in ipairs(d.steps[npcOrList].npc) do
                if hasNpcOrPack(anchors, nid) then
                    lootObs[nid] = now + LOOT_TTL
                    added = true
                end
            end
        end
    end
    if added and applyFusion(now) then
        scheduleRedraw()
        return
    end

    if type(lootItems) == "table" then
        local m = getStepMatchers(d, anchors)
        if m and m.byLoot then
            for _, itemId in ipairs(lootItems) do
                local sid = m.byLoot[itemId]
                if sid and snapToStepAnchor(d, anchors, sid, "loot", 0.98, 10, now) then
                    return
                end
            end
        end
    end
end

function Location.onInteract()
    local d = ns.state and ns.state.current
    if not d or not Location.enabled(d) then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local anchors = getAnchors(d)
    if not anchors then return false end
    local now = safeNow()

    local nid = ns.UnitNpcID and ns.UnitNpcID("npc")
    if hasNpcOrPack(anchors, nid) then
        lootObs[nid] = now + LOOT_TTL
        if applyFusion(now) then
            scheduleRedraw()
            return true
        end
    end

    local sid = resolveStepByUnit(d, anchors, "npc")
    if sid then
        return snapToStepAnchor(d, anchors, sid, "npc", 0.96, 10, now)
    end

    local qid = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetQuestID))
    if qid and qid > 0 then
        local m = getStepMatchers(d, anchors)
        local qsid = m and m.byQuest and m.byQuest[qid]
        if qsid then
            return snapToStepAnchor(d, anchors, qsid, "npc", 0.96, 10, now)
        end
    end
    return false
end

local lastTooltipSnapAt = 0
function Location.onWorldObjectTooltip(titleText)
    local d = ns.state and ns.state.current
    if not d or not state.active or state.dead or state.dungeon ~= d then return false end
    if not Location.enabled(d) then return false end
    titleText = ns.CoerceSafeString(titleText)
    if not titleText or titleText == "" then return false end
    local now = safeNow()
    if now - lastTooltipSnapAt < 0.25 then return false end
    local anchors = getAnchors(d)
    if not anchors then return false end
    local sid = resolveStepByName(d, anchors, titleText)
    if not sid then return false end
    if snapToStepAnchor(d, anchors, sid, "npc", 0.88, 14, now) then
        lastTooltipSnapAt = now
        return true
    end
    return false
end

local function isMouseOverWorldFrame()
    if type(GetMouseFoci) == "function" then
        local foci = ns.UnwrapSafeValue(GetMouseFoci)
        if type(foci) == "table" then
            local top = foci[1]
            return top == nil or top == WorldFrame
        end
    elseif type(GetMouseFocus) == "function" then
        local f = ns.UnwrapSafeValue(GetMouseFocus)
        return f == nil or f == WorldFrame
    end
    return false
end

local function inspectWorldObjectTooltip(tooltip)
    if not state.active or state.dead or not state.dungeon then return end
    if tooltip ~= GameTooltip then return end
    if ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitExists, "mouseover")) then return end
    local owner = ns.UnwrapSafeValue(tooltip.GetOwner, tooltip)
    if owner ~= UIParent then return end
    if not isMouseOverWorldFrame() then return end
    local numLines = ns.CoerceSafeNumber(ns.UnwrapSafeValue(tooltip.NumLines, tooltip))
    if not numLines or numLines < 1 or numLines > 3 then return end
    local left1 = GameTooltipTextLeft1
    if not (left1 and left1.GetText) then return end
    local title = ns.CoerceSafeString(ns.UnwrapSafeValue(left1.GetText, left1))
    if title then
        Location.onWorldObjectTooltip(title)
    end
end

if GameTooltip and type(GameTooltip.HookScript) == "function" then
    pcall(GameTooltip.HookScript, GameTooltip, "OnShow", inspectWorldObjectTooltip)
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
    and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Object, function(tooltip)
        inspectWorldObjectTooltip(tooltip)
    end)
end

function Location.onSubZoneChanged(d, normArea)
    hotCache.szDungeon, hotCache.szArea, hotCache.szPage = nil, nil, nil
    d = d or (ns.state and ns.state.current)
    if not d or not normArea or normArea == "" then return end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local anchors = getAnchors(d)
    if not anchors or not anchors.subzones then return end
    local zidx = anchors.subzones[normArea]
    local segs = zidx and anchors.zones and anchors.zones[zidx]
    if not segs or #segs == 0 then return end

    local now = safeNow()

    if inSubZone(anchors, normArea, state.leg, state.distYd, 18) then
        state.baseConfidence = math_max(state.confidence, 0.80)
        state.confidence = state.baseConfidence
        state.baseRadiusYd = math_min(state.radiusYd, 18)
        state.radiusYd = state.baseRadiusYd
        state.odometerYd = 0
        state.lastStepAt = now
        return
    end

    local legCum = ensureLegOffsets(anchors)
    local curCum = (legCum[state.leg] or 0) + state.distYd
    local bestSeg, bestEntryYd, bestDist = nil, 0, 1e18
    for i = 1, #segs do
        local s = segs[i]
        local sStartCum = (legCum[s.leg] or 0) + s.startYd
        local sEndCum = (legCum[s.leg] or 0) + s.endYd
        local dStart = math_abs(sStartCum - curCum)
        local dEnd = math_abs(sEndCum - curCum)
        local entryYd, dist
        if dStart <= dEnd then
            entryYd, dist = s.startYd, dStart
        else
            entryYd, dist = s.endYd, dEnd
        end

        if sStartCum >= curCum - 10 then dist = dist * 0.9 end
        if dist < bestDist then
            bestSeg, bestEntryYd, bestDist = s, entryYd, dist
        end
    end

    if bestSeg then
        local span = math_max(8, (bestSeg.endYd or 0) - (bestSeg.startYd or 0))
        state.leg = bestSeg.leg
        state.distYd = bestEntryYd
        state.odometerYd = 0
        state.bossHoldYd = 0
        state.baseConfidence = 0.82
        state.baseRadiusYd = math_max(12, math_min(28, span * 0.35))
        state.confidence = state.baseConfidence
        state.radiusYd = state.baseRadiusYd
        state.source = "subzone"
        state.lastAnchorSource = "subzone"
        state.lastSnapAt = now
        state.lastStepAt = now
        state.dirtyVisual = true
        syncFreeFromLeg(anchors, bestSeg.leg, bestEntryYd)
        maybeBroadcast(now, true)
        scheduleRedraw()
    end
end

function Location.onEncounterStart(encounterID, encounterName)
    local d = ns.state and ns.state.current
    if not d or not Location.enabled(d) then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local anchors = getAnchors(d)
    if not anchors or not anchors.steps then return false end

    local sid
    local eid = ns.CoerceSafeNumber(encounterID)
    if eid then
        for _, st in ipairs(d.steps or {}) do
            if st.encounterID == eid and anchors.steps[st.id] then
                sid = st.id
                break
            end
        end
    end
    if not sid then
        local nm = ns.CoerceSafeString(encounterName)
        if nm and nm ~= "" then
            sid = resolveStepByName(d, anchors, nm)
        end
    end
    if not sid then return false end
    return snapToStepAnchor(d, anchors, sid, "boss", 0.98, 10, safeNow())
end

function Location.onStepCompleted(d, stepIndex)
    if not d or d ~= (ns.state and ns.state.current) then return end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local step = d.steps and d.steps[stepIndex]
    if not step then return end
    local anchors = getAnchors(d)
    local sa = anchors and anchors.steps and anchors.steps[step.id]
    if not sa then return end

    local now = safeNow()
    local nextLeg = sa.leg
    local nextDist = sa.distYd or 0

    local legs = anchors.legs
    local unkilledLeg = firstUnkilledBossLeg(d, anchors)
    local canAdvanceLeg = (step.kind == "boss") or (unkilledLeg > nextLeg)
    if canAdvanceLeg and legs and nextLeg < #legs then
        local nextObj = legs[nextLeg + 1]
        if nextObj and nextObj.pts and #nextObj.pts >= 6 then
            local dx = (nextObj.pts[4] or 0) - (sa.x or 0)
            local dy = (nextObj.pts[5] or 0) - (sa.y or 0)
            local dz = (nextObj.pts[6] or 0) - (sa.z or 0)
            local d3 = math_sqrt(dx * dx + dy * dy + dz * dz)
            if d3 <= 35 or (sa.distYd >= (legs[nextLeg].lenYd or 0) - 5) then
                nextLeg = nextLeg + 1
                nextDist = 0
            end
        end
    end

    state.leg = nextLeg
    state.distYd = nextDist
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = 1.0
    state.baseRadiusYd = 10.0
    state.confidence = 1.0
    state.radiusYd = 10.0
    state.source = "boss"
    state.lastAnchorSource = "boss"
    state.lastSnapAt = now
    state.lastStepAt = now
    state.dirtyVisual = true
    syncFreeFromLeg(anchors, nextLeg, nextDist)
    lastGpsHold.active = false
    seedIndoorGps(d, state.freeX or sa.x, state.freeY or sa.y, state.freeZ or sa.z, state.freePage or sa.page)
    maybeBroadcast(now, true)
    scheduleRedraw()
end

function Location.moving()
    local now = safeNow()
    if state.active and not state.dead then
        state.lastStepAt = now
    end
end

function Location.stopped()
    local now = safeNow()
    if state.active and not state.dead then
        integrateOdometer(now)
        applyFusion(now)
    end
end

function Location.lifeChanged(event)
    local d = ns.state and ns.state.current
    if not d then return end
    local alive = safePlayerAlive()
    Location.clearObservations()
    if not alive or event == "PLAYER_DEAD" then
        state.dead = true
        state.dirtyVisual = true
        maybeBroadcast(safeNow(), true, buildBroadcastEst(true))
        scheduleRedraw()
        return
    end

    state.dead = false
    state.lastStepAt = safeNow()
    if event == "PLAYER_UNGHOST" then
        Location.reset(d)
    end
    maybeBroadcast(safeNow(), true, buildBroadcastEst(true))
    scheduleRedraw()
end

function Location.SetManualPoint(d, pageKey, mapU, mapV)
    if not d or not mapU or not mapV then return false end
    if d ~= (ns.state and ns.state.current) then return false end
    local anchors = getAnchors(d)
    if not anchors or not anchors.legs or #anchors.legs == 0 then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end

    local offsets = pageKey == "all" and d.bliz and d.bliz.all and d.bliz.all.offsets
    local bestLeg, bestDist, bestD2 = nil, 0, 1e18

    for li, lg in ipairs(anchors.legs) do
        local pu, pv = mapU, mapV
        local eligible = (lg.page == pageKey)
        if not eligible and pageKey == "all" and offsets then
            local off = offsets[lg.page]
            if off then
                local sc = off[3] or 1
                pu = (mapU - off[1]) / sc
                pv = (mapV - off[2]) / sc
                eligible = true
            end
        end
        if eligible and lg.pts and #lg.pts >= 12 then
            local pts = lg.pts
            for j = 1, #pts - 6, 6 do
                local u0, v0 = pts[j + 1], pts[j + 2]
                local u1, v1 = pts[j + 7], pts[j + 8]
                local du, dv = u1 - u0, v1 - v0
                local sq = du * du + dv * dv
                local t = sq > 0.0001 and ((pu - u0) * du + (pv - v0) * dv) / sq or 0
                if t < 0 then t = 0 elseif t > 1 then t = 1 end
                local qu, qv = u0 + du * t, v0 + dv * t
                local d2 = (pu - qu) * (pu - qu) + (pv - qv) * (pv - qv)

                local ppy = lg.pxPerYd or 1.5
                local yd2 = d2 / (ppy * ppy)
                if yd2 < bestD2 then
                    bestD2 = yd2
                    bestLeg = li
                    bestDist = pts[j] + (pts[j + 6] - pts[j]) * t
                end
            end
        end
    end

    if not bestLeg then return false end
    local now = safeNow()
    state.leg = bestLeg
    state.distYd = bestDist
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = 1.0
    state.baseRadiusYd = 8.0
    state.confidence = 1.0
    state.radiusYd = 8.0
    state.source = "manual"
    state.lastAnchorSource = "manual"
    state.lastSnapAt = now
    state.lastStepAt = now
    state.manualLockUntil = now + 2.5
    state.dirtyVisual = true
    syncFreeFromLeg(anchors, bestLeg, bestDist)
    local FH = ns.FloorHeights
    local bestLg = anchors.legs[bestLeg]
    if bestLg and FH and FH.Has and FH.Has(d.key) and FH.PageToScene then
        local clickU, clickV = mapU, mapV
        if pageKey == "all" and offsets and offsets[bestLg.page] then
            local off = offsets[bestLg.page]
            local sc = off[3] or 1
            clickU = (mapU - off[1]) / sc
            clickV = (mapV - off[2]) / sc
        end
        local csx, csy = FH.PageToScene(d.key, bestLg.page, clickU, clickV)
        if csx and csy and state.freeX and state.freeY then
            local offDist = math_sqrt((csx - state.freeX) ^ 2 + (csy - state.freeY) ^ 2)
            if offDist >= 1.5 and offDist <= 42 then
                local sz, spg, sf, _, sr = FH.Snap(d.key, csx, csy, state.freeZ or 0, state.freeZ, bestLg.page, nil)
                if sf and (sr == nil or sr <= 1) then
                    setFreeScenePose(d, csx, csy, sz, spg or bestLg.page)
                end
            end
        end
    end
    seedIndoorGps(d, state.freeX, state.freeY, state.freeZ, state.freePage)
    Location.ResetSmoothing()
    maybeBroadcast(now, true, buildBroadcastEst(false))
    scheduleRedraw()
    return true
end

function Location.SetManualPoint3D(d, screenX, screenY, projectFn, regionKey)
    if not d or not screenX or not screenY or type(projectFn) ~= "function" then return false end
    if d ~= (ns.state and ns.state.current) then return false end
    local anchors = getAnchors(d)
    if not anchors or not anchors.legs or #anchors.legs == 0 then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end

    local bestLeg, bestDist, bestD2 = nil, 0, 1e18
    for li, lg in ipairs(anchors.legs) do
        local eligible = (regionKey == nil) or (lg.r3reg == regionKey) or (lg.r3reg == false and lg.page == regionKey)
        if eligible and lg.pts and #lg.pts >= 12 then
            local pts = lg.pts
            for j = 1, #pts - 6, 6 do
                local ax, ay = projectFn(pts[j + 3], pts[j + 4], pts[j + 5])
                local bx, by = projectFn(pts[j + 9], pts[j + 10], pts[j + 11])
                if ax and ay and bx and by then
                    local dx, dy = bx - ax, by - ay
                    local sq = dx * dx + dy * dy
                    local t = sq > 0.0001 and ((screenX - ax) * dx + (screenY - ay) * dy) / sq or 0
                    if t < 0 then t = 0 elseif t > 1 then t = 1 end
                    local qx, qy = ax + dx * t, ay + dy * t
                    local d2 = (screenX - qx) * (screenX - qx) + (screenY - qy) * (screenY - qy)
                    if d2 < bestD2 then
                        bestD2 = d2
                        bestLeg = li
                        bestDist = pts[j] + (pts[j + 6] - pts[j]) * t
                    end
                end
            end
        end
    end

    if not bestLeg or bestD2 > 48 * 48 then return false end
    local now = safeNow()
    state.leg = bestLeg
    state.distYd = bestDist
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = 1.0
    state.baseRadiusYd = 8.0
    state.confidence = 1.0
    state.radiusYd = 8.0
    state.source = "manual"
    state.lastAnchorSource = "manual"
    state.lastSnapAt = now
    state.lastStepAt = now
    state.manualLockUntil = now + 2.5
    state.dirtyVisual = true
    syncFreeFromLeg(anchors, bestLeg, bestDist)
    seedIndoorGps(d, state.freeX, state.freeY, state.freeZ, state.freePage)
    Location.ResetSmoothing()
    maybeBroadcast(now, true)
    scheduleRedraw()
    return true
end

function Location.SetManualStep(d, stepIndex)
    if not d or not stepIndex or d ~= (ns.state and ns.state.current) then return false end
    local step = d.steps and d.steps[stepIndex]
    if not step then return false end
    local anchors = getAnchors(d)
    local sa = anchors and anchors.steps and anchors.steps[step.id]
    if not sa then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end

    local now = safeNow()
    state.leg = sa.leg
    state.distYd = sa.distYd or 0
    state.odometerYd = 0
    state.bossHoldYd = 0
    state.baseConfidence = 1.0
    state.baseRadiusYd = 8.0
    state.confidence = 1.0
    state.radiusYd = 8.0
    state.source = "manual"
    state.lastAnchorSource = "manual"
    state.lastSnapAt = now
    state.lastStepAt = now
    state.manualLockUntil = now + 2.5
    state.dirtyVisual = true
    syncFreeFromLeg(anchors, sa.leg, sa.distYd or 0)
    lastGpsHold.active = false
    seedIndoorGps(d, state.freeX or sa.x, state.freeY or sa.y, state.freeZ or sa.z, state.freePage or sa.page)
    Location.ResetSmoothing()
    maybeBroadcast(now, true)
    scheduleRedraw()
    return true
end

function Location.onAddonMessage(prefix, msg, channel, sender)
    prefix = ns.CoerceSafeString(prefix)
    if prefix ~= ADDON_PREFIX then return end
    if not ns.db or ns.db.showPlayerLoc == false or ns.db.indoorGps == false or ns.db.sharePlayerLoc == false then return end
    local d = ns.state and ns.state.current
    if not d then return end
    msg = ns.CoerceSafeString(msg)
    sender = ns.CoerceSafeString(sender)
    if not msg or not sender or isSelfSender(sender) then return end

    local ver, key, legStr, distStr, confStr, pgStr, uStr, vStr, xStr, yStr, zStr, hdgStr, flagsStr =
        msg:match("^(2)|([%w%-]+)|(%d+)|(%d+)|(%d+)|([%w%-]+)|(-?%d+)|(-?%d+)|(-?%d+)|(-?%d+)|(-?%d+)|(-?%d+)|(%d+)$")
    if not ver then
        ver, key, legStr, distStr, confStr, pgStr, uStr, vStr, xStr, yStr, zStr =
            msg:match("^(2)|([%w%-]+)|(%d+)|(%d+)|(%d+)|([%w%-]+)|(-?%d+)|(-?%d+)|(-?%d+)|(-?%d+)|(-?%d+)$")
    end
    if not ver then
        ver, key, legStr, distStr, confStr = msg:match("^(1)|([%w%-]+)|(%d+)|(%d+)|(%d+)$")
    end
    if not ver or key ~= d.key then return end
    local legIdx = tonumber(legStr)
    local dist10 = tonumber(distStr)
    local confPct = tonumber(confStr)
    local anchors = getAnchors(d)
    if not (anchors and anchors.legs and legIdx and legIdx >= 1 and legIdx <= #anchors.legs and dist10 and confPct) then
        return
    end

    local now = safeNow()
    local distYd = math_min(anchors.legs[legIdx].lenYd or 0, dist10 / 10)
    local conf = math_max(0, math_min(1, confPct / 100))
    local peer = partyPeers[sender]
    if not peer then
        peer = {}
        partyPeers[sender] = peer
    end
    peer.key = key
    peer.leg = legIdx
    peer.distYd = distYd
    peer.confidence = conf
    if ver == "2" and pgStr and uStr and vStr and xStr and yStr and zStr then
        peer.free = true
        peer.page = pgStr
        peer.u = tonumber(uStr) / 10
        peer.v = tonumber(vStr) / 10
        peer.x = tonumber(xStr) / 10
        peer.y = tonumber(yStr) / 10
        peer.z = tonumber(zStr) / 10
        local FH = ns.FloorHeights
        local fd = FH and FH.Get and FH.Get(key)
        local pm = fd and fd.pageMeta and fd.pageMeta[pgStr]
        peer.r3reg = pm and pm.r3reg or nil
    else
        peer.free = false
        peer.page, peer.u, peer.v, peer.x, peer.y, peer.z, peer.r3reg = nil, nil, nil, nil, nil, nil, nil
    end
    local hdgDeg = hdgStr and tonumber(hdgStr) or nil
    if hdgDeg and hdgDeg >= 0 and hdgDeg < 360 then
        peer.heading = math_rad(hdgDeg)
    else
        peer.heading = nil
    end
    local flags = tonumber(flagsStr) or 0
    peer.inCombat = (flags % 2) == 1
    peer.dead = (math_floor(flags / 2) % 2) == 1
    peer.name = sender:match("^([^%-]+)") or sender
    peer.classFile = peer.classFile or lookupPeerClass(sender)
    peer.expires = now + PEER_TTL
end

local STEP_MIN_DT = 0.025
local lastProjKey, lastProjPage, lastProjX, lastProjY, lastProjZ, lastProjLeg, lastProjDist

function Location.Step(now)
    now = now or safeNow()
    local d = ns.state and ns.state.current
    if not d then return false end
    if state.active and state.dungeon == d then
        local prevRun = state.lastStepRunAt
        if prevRun and now >= prevRun and (now - prevRun) < STEP_MIN_DT then
            return false
        end
    end
    if not Location.enabled(d) then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local prevRun = state.lastStepRunAt
    if prevRun and now >= prevRun and (now - prevRun) < STEP_MIN_DT then
        return false
    end
    state.lastStepRunAt = now
    local gpsLive = not state.dead and now >= (state.manualLockUntil or 0)
        and ns.IndoorGPS and ns.IndoorGPS.GetEstimate and ns.IndoorGPS.GetEstimate(d)
    local moved = false
    if not (gpsLive and gpsLive.locked) then
        moved = integrateOdometer(now)
    else
        state.lastStepAt = now
        if gpsLive.heading ~= nil then
            state.liveFacing = gpsLive.heading
        end
        if gpsLive.page and gpsLive.u and gpsLive.v and gpsLive.x and gpsLive.y and gpsLive.z then
            maybeBroadcast(now, false, gpsLive)
        end
    end

    if now - (state.lastPlateScanAt or 0) >= 3.5 then
        state.lastPlateScanAt = now
        if scanInitialUnits(d) then
            moved = true
        end
    end
    return moved
end

-- The floor the map may switch to by itself, or nil when it is only a guess.
function Location.TrustedPage(est)
    if not est or est.active == false then return nil end
    local page
    if est.roomOnly then
        page = est.room and est.room.kind ~= "section" and est.room.page or nil
    elseif est.source == "gps3d" or est.free2d then
        page = est.page
    end
    return page ~= "all" and page or nil
end

function Location.GetEstimate(d, now)
    if not Location.enabled(d) then
        evalOut.active = false
        return nil
    end
    local anchors = getAnchors(d)
    if not anchors or not anchors.legs or #anchors.legs == 0 then
        evalOut.active = false
        return nil
    end
    if not state.active or state.dungeon ~= d then
        Location.enter(d)
    end
    now = now or safeNow()
    -- Priority #1 sensor: 3D Indoor Triangulation GPS (when locked & not overridden by recent manual pin)
    local gps = (not state.dead and now >= (state.manualLockUntil or 0)
        and ns.IndoorGPS and ns.IndoorGPS.GetEstimate) and ns.IndoorGPS.GetEstimate(d) or nil
    if gps and gps.locked and gps.page and gps.u and gps.v then
        local nearLeg, nearDist
        if lastProjKey == d.key and lastProjPage == gps.page
            and lastProjX == gps.x and lastProjY == gps.y and lastProjZ == gps.z
            and lastProjLeg then
            nearLeg, nearDist = lastProjLeg, lastProjDist
        else
            nearLeg, nearDist = projectSceneToNearestLeg(anchors, gps.x, gps.y, gps.z, gps.page)
            lastProjKey, lastProjPage = d.key, gps.page
            lastProjX, lastProjY, lastProjZ = gps.x, gps.y, gps.z
            lastProjLeg, lastProjDist = nearLeg, nearDist
        end
        local lg = anchors.legs[nearLeg] or anchors.legs[state.leg]
        -- Continuously sync fallback state so yielding/fallback transitions with zero jump
        local wasGps = (state.source == "gps3d")
        state.leg = nearLeg
        state.distYd = nearDist
        state.odometerYd = 0
        state.lastStepAt = now
        state.baseConfidence = gps.conf or 0.92
        state.confidence = gps.conf or 0.92
        state.baseRadiusYd = gps.radiusYd or 6
        state.radiusYd = gps.radiusYd or 6
        state.source = "gps3d"
        state.lastAnchorSource = gps.mode or "gps3d"
        state.freeActive = true
        state.freeX, state.freeY, state.freeZ = gps.x, gps.y, gps.z
        state.freePage, state.freeR3Reg = gps.page, gps.r3reg
        state.freeU, state.freeV = gps.u, gps.v
        local gpsHeading = gps.heading
        if gpsHeading == nil then
            local _, lf = readFreeMotion()
            if lf ~= nil then gpsHeading = lf end
        end
        state.liveFacing = gpsHeading or state.liveFacing

        evalOut.active = true
        evalOut.key = d.key
        evalOut.leg = nearLeg
        evalOut.to = lg and lg.to
        evalOut.page = gps.page
        evalOut.r2 = lg and lg.r2
        evalOut.r3 = lg and lg.r3
        evalOut.r3reg = gps.r3reg
        evalOut.distYd = nearDist
        evalOut.lenYd = (lg and lg.lenYd) or 1
        evalOut.pxPerYd = (lg and lg.pxPerYd) or 1.5
        evalOut.u, evalOut.v, evalOut.dirU, evalOut.dirV = gps.u, gps.v, gps.dirU, gps.dirV
        evalOut.x, evalOut.y, evalOut.z = gps.x, gps.y, gps.z
        evalOut.dirX, evalOut.dirY, evalOut.dirZ = gps.dirX, gps.dirY, gps.dirZ
        evalOut.confidence = gps.conf or 0.92
        evalOut.radiusYd = gps.radiusYd or 6
        evalOut.source = "gps3d"
        evalOut.anchorSource = gps.mode or "gps3d"
        evalOut.floorSnapped = gps.floorSnapped
        evalOut.gpsMode = gps.mode
        evalOut.bridged = nil
        evalOut.free2d = true
        evalOut.liveFacing = true
        evalOut.roomOnly, evalOut.room = nil, nil
        evalOut.close = true

        lastGpsHold.active = true
        lastGpsHold.key = d.key
        lastGpsHold.page = gps.page
        lastGpsHold.r3reg = gps.r3reg
        lastGpsHold.leg = nearLeg
        lastGpsHold.distYd = nearDist
        lastGpsHold.u, lastGpsHold.v = gps.u, gps.v
        lastGpsHold.dirU, lastGpsHold.dirV = gps.dirU or 1, gps.dirV or 0
        lastGpsHold.x, lastGpsHold.y, lastGpsHold.z = gps.x, gps.y, gps.z
        lastGpsHold.dirX, lastGpsHold.dirY, lastGpsHold.dirZ = gps.dirX or 1, gps.dirY or 0, gps.dirZ or 0
        lastGpsHold.conf = gps.conf or 0.92
        lastGpsHold.radiusYd = gps.radiusYd or 6
        lastGpsHold.pxPerYd = (lg and lg.pxPerYd) or 1.5
        lastGpsHold.at = now
        lastGpsHold.lastInt = now

        maybeBroadcast(now, not wasGps, gps)
        return applyDisplaySmoothing(evalOut, now)
    end

    if state.source == "gps3d" then
        local gpsSt = ns.IndoorGPS and ns.IndoorGPS.GetStatus and ns.IndoorGPS.GetStatus()
        local yielded = gpsSt and gpsSt.yielded == true
        local elapsed = lastGpsHold.active and lastGpsHold.key == d.key and (now - (lastGpsHold.at or 0)) or 999
        if not state.dead and now >= (state.manualLockUntil or 0) and not yielded
            and elapsed >= 0 and elapsed <= GPS_DROPOUT_BRIDGE_SEC and not (gpsSt and gpsSt.apiBlocked) then
            local stepDt = math_max(0, math_min(0.25, now - (lastGpsHold.lastInt or now)))
            lastGpsHold.lastInt = now
            if stepDt > 0 then
                local spd, facing, vx, vy, runSpd = readFreeMotion()
                if facing then
                    local du, dv, dx, dy, dz = resolveFacingVectors(d, lastGpsHold.page, facing)
                    lastGpsHold.dirU, lastGpsHold.dirV = du, dv
                    lastGpsHold.dirX, lastGpsHold.dirY, lastGpsHold.dirZ = dx, dy, dz
                end
                if spd > 0.2 then
                    if facing then
                        local nx = lastGpsHold.x - vx * stepDt
                        local ny = lastGpsHold.y - vy * stepDt
                        local FH = ns.FloorHeights
                        if FH and FH.Has and FH.Has(d.key) then
                            local ux, uy, uz, spg = nx, ny, lastGpsHold.z, lastGpsHold.page
                            if FH.ClampToWalkable then
                                local csx, csy, csz, cpg, cok = FH.ClampToWalkable(d.key, nx, ny, lastGpsHold.z, lastGpsHold.z, lastGpsHold.page, nil, 14.0)
                                if cok then ux, uy, uz, spg = csx, csy, csz, cpg end
                            else
                                local sz, fpg, sf = FH.Snap(d.key, nx, ny, lastGpsHold.z, lastGpsHold.z, lastGpsHold.page, nil)
                                if sf then uz, spg = sz, fpg end
                            end
                            local pg, pu, pv, pr3 = FH.SceneToPage(d.key, ux, uy, uz, spg or lastGpsHold.page)
                            if pg and pu and pv then
                                lastGpsHold.x, lastGpsHold.y, lastGpsHold.z = ux, uy, uz
                                lastGpsHold.page, lastGpsHold.u, lastGpsHold.v, lastGpsHold.r3reg = pg, pu, pv, pr3
                            end
                        else
                            lastGpsHold.x, lastGpsHold.y = nx, ny
                        end
                    else
                        local sign = isBackpedalSpeed(spd, runSpd) and -1 or 1
                        local stepYd = spd * stepDt * ODOMETER_SCALE * sign
                        local du, dv = lastGpsHold.dirU or 0, lastGpsHold.dirV or 0
                        local dx, dy = lastGpsHold.dirX or 0, lastGpsHold.dirY or 0
                        local ppy = lastGpsHold.pxPerYd or 1.5
                        lastGpsHold.u = lastGpsHold.u + du * stepYd * ppy
                        lastGpsHold.v = lastGpsHold.v + dv * stepYd * ppy
                        lastGpsHold.x = lastGpsHold.x + dx * stepYd
                        lastGpsHold.y = lastGpsHold.y + dy * stepYd
                    end
                end
            end
            local lg = anchors.legs[lastGpsHold.leg] or anchors.legs[state.leg]
            evalOut.active = true
            evalOut.key = d.key
            evalOut.leg = lastGpsHold.leg or state.leg
            evalOut.to = lg and lg.to
            evalOut.page = lastGpsHold.page
            evalOut.r2 = lg and lg.r2
            evalOut.r3 = lg and lg.r3
            evalOut.r3reg = lastGpsHold.r3reg
            evalOut.distYd = lastGpsHold.distYd or state.distYd
            evalOut.lenYd = (lg and lg.lenYd) or 1
            evalOut.pxPerYd = lastGpsHold.pxPerYd or 1.5
            evalOut.u, evalOut.v = lastGpsHold.u, lastGpsHold.v
            evalOut.dirU, evalOut.dirV = lastGpsHold.dirU, lastGpsHold.dirV
            evalOut.x, evalOut.y, evalOut.z = lastGpsHold.x, lastGpsHold.y, lastGpsHold.z
            evalOut.dirX, evalOut.dirY, evalOut.dirZ = lastGpsHold.dirX, lastGpsHold.dirY, lastGpsHold.dirZ
            evalOut.confidence = math_max(0.55, (lastGpsHold.conf or 0.9) - elapsed * 0.20)
            evalOut.radiusYd = (lastGpsHold.radiusYd or 6) + elapsed * 3.5
            evalOut.source = "gps3d"
            evalOut.anchorSource = "gps3d-bridge"
            evalOut.floorSnapped = nil
            evalOut.gpsMode = "bridge"
            evalOut.bridged = true
            evalOut.free2d = true
            evalOut.liveFacing = true
            evalOut.roomOnly, evalOut.room = nil, nil
            evalOut.close = true
            return applyDisplaySmoothing(evalOut, now)
        end
        if lastGpsHold.active and lastGpsHold.key == d.key and lastGpsHold.x and lastGpsHold.y then
            state.freeActive = true
            state.freeX, state.freeY, state.freeZ = lastGpsHold.x, lastGpsHold.y, lastGpsHold.z
            state.freePage, state.freeR3Reg = lastGpsHold.page, lastGpsHold.r3reg
            state.freeU, state.freeV = lastGpsHold.u, lastGpsHold.v
        end
        lastGpsHold.active = false
        -- Seamless handoff back to 5-way fusion + free-2D engine
        state.source = "odometer"
        state.lastAnchorSource = "odometer"
    end

    integrateOdometer(now)

    local lg = anchors.legs[state.leg]
    if not lg then
        evalOut.active = false
        return nil
    end
    local outPage, outR3Reg = lg.page, lg.r3reg
    local isFree = state.freeActive == true and state.freeU ~= nil and state.freeV ~= nil
        and state.freeX ~= nil and state.freeY ~= nil and state.freePage ~= nil
    if isFree then
        outPage = state.freePage
        outR3Reg = state.freeR3Reg ~= nil and state.freeR3Reg or lg.r3reg
    end

    -- Always reflect live heading direction when available (even standing still!)
    local liveFacing = state.liveFacing
    if liveFacing == nil then
        local _, lf = readFreeMotion()
        if lf ~= nil then
            liveFacing = lf
            state.liveFacing = lf
        end
    end
    local hasLiveFacing = liveFacing ~= nil

    local u, v, dirU, dirV, x, y, z, dirX, dirY, dirZ
    if isFree and state.freeZ ~= nil and hasLiveFacing then
        u, v = state.freeU, state.freeV
        x, y, z = state.freeX, state.freeY, state.freeZ
        dirU, dirV, dirX, dirY, dirZ = resolveFacingVectors(d, outPage, liveFacing)
    else
        u, v, dirU, dirV, x, y, z, dirX, dirY, dirZ = evalLegPose(lg, state.distYd)
        if isFree then
            u, v = state.freeU, state.freeV
            x, y, z = state.freeX, state.freeY, state.freeZ or z
        end
        if hasLiveFacing then
            dirU, dirV, dirX, dirY, dirZ = resolveFacingVectors(d, outPage, liveFacing)
        end
    end

    evalOut.active = true
    evalOut.key = d.key
    evalOut.leg = state.leg
    evalOut.to = lg.to
    evalOut.page = outPage
    evalOut.r2 = lg.r2
    evalOut.r3 = lg.r3
    evalOut.r3reg = outR3Reg
    evalOut.distYd = state.distYd
    evalOut.lenYd = lg.lenYd or 1
    evalOut.pxPerYd = lg.pxPerYd or 1.5
    evalOut.u, evalOut.v, evalOut.dirU, evalOut.dirV = u, v, dirU, dirV
    evalOut.x, evalOut.y, evalOut.z, evalOut.dirX, evalOut.dirY, evalOut.dirZ = x, y, z, dirX, dirY, dirZ
    evalOut.confidence = state.confidence
    evalOut.radiusYd = state.radiusYd
    evalOut.source = state.source
    evalOut.anchorSource = state.lastAnchorSource
    evalOut.floorSnapped = isFree or nil
    evalOut.gpsMode = isFree and "free2d" or nil
    evalOut.bridged = nil
    evalOut.free2d = isFree
    evalOut.liveFacing = hasLiveFacing
    evalOut.close = state.confidence >= 0.65
    evalOut.room = not knowsSpot(now) and resolveRoom(d, anchors) or nil
    evalOut.roomOnly = evalOut.room ~= nil or nil
    return applyDisplaySmoothing(evalOut, now)
end

function Location.GetPartyEstimates(d, now)
    partyOutCount = 0
    if not d or d ~= (ns.state and ns.state.current) then return partyOut, 0 end
    if not ns.db or ns.db.showPlayerLoc == false or ns.db.indoorGps == false or ns.db.sharePlayerLoc == false then return partyOut, 0 end
    local anchors = getAnchors(d)
    if not anchors or not anchors.legs then return partyOut, 0 end
    now = now or safeNow()

    for sender, peer in pairs(partyPeers) do
        if now >= (peer.expires or 0) or peer.key ~= d.key then
            partyPeers[sender] = nil
        else
            local lg = anchors.legs[peer.leg]
            local slot
            if peer.free and peer.page and peer.u and peer.v then
                partyOutCount = partyOutCount + 1
                slot = partyOut[partyOutCount]
                if not slot then
                    slot = {}
                    partyOut[partyOutCount] = slot
                end
                slot.name = peer.name
                slot.classFile = peer.classFile
                slot.page = peer.page
                slot.r3reg = peer.r3reg or (lg and lg.r3reg)
                slot.u, slot.v = peer.u, peer.v
                slot.x, slot.y, slot.z = peer.x or 0, peer.y or 0, peer.z or 0
                slot.confidence = peer.confidence
                slot.leg = peer.leg
                slot.distYd = peer.distYd
                slot.free = true
            elseif lg then
                local u, v, _, _, x, y, z = evalLegPose(lg, peer.distYd)
                partyOutCount = partyOutCount + 1
                slot = partyOut[partyOutCount]
                if not slot then
                    slot = {}
                    partyOut[partyOutCount] = slot
                end
                slot.name = peer.name
                slot.classFile = peer.classFile
                slot.page = lg.page
                slot.r3reg = lg.r3reg
                slot.u, slot.v = u, v
                slot.x, slot.y, slot.z = x, y, z
                slot.confidence = peer.confidence
                slot.leg = peer.leg
                slot.distYd = peer.distYd
                slot.free = false
            end
            if slot then
                slot.heading = peer.heading
                slot.inCombat = peer.inCombat == true
                slot.dead = peer.dead == true
                if peer.heading ~= nil then
                    slot.dirU, slot.dirV, slot.dirX, slot.dirY, slot.dirZ = resolveFacingVectors(d, slot.page, peer.heading)
                else
                    slot.dirU, slot.dirV, slot.dirX, slot.dirY, slot.dirZ = nil, nil, nil, nil, nil
                end
            end
        end
    end
    return partyOut, partyOutCount
end

function Location.ProjectToPage(d, targetPageKey, srcPageKey, u, v, dirU, dirV)
    if targetPageKey == srcPageKey then
        return u, v, dirU, dirV
    end
    if targetPageKey == "all" and d and d.bliz and d.bliz.all and d.bliz.all.offsets then
        local off = d.bliz.all.offsets[srcPageKey]
        if off then
            local sc = off[3] or 1
            return u * sc + off[1], v * sc + off[2], dirU, dirV
        end
    end
    return nil
end

local NAV_JUNC_XY = 7.5
local NAV_JUNC_XY2 = NAV_JUNC_XY * NAV_JUNC_XY
local NAV_JUNC_Z = 3.0
local NAV_SEAM_XY2 = 9.0
local NAV_SEAM_Z = 2.0
local NAV_CLIFF_DROP = -7.5
local NAV_CLIFF_RATIO = 0.65
local NAV_CLIFF_PENALTY = 800.0

local NAV_EDGE_WALK = 0
local NAV_EDGE_DROP = 1
local NAV_EDGE_PORTAL = 2
local NAV_EDGE_FLOOR = 3

-- Locked door / key / explicit boss prerequisite definitions per dungeon & step
local DUNGEON_GATES = {
    ["sfk"] = {
        s2 = { prereq = { "s1" } }, s3 = { prereq = { "s1" } }, s4 = { prereq = { "s1" } },
        s5 = { prereq = { "s1" } }, s6 = { prereq = { "s1" } }, s7 = { prereq = { "s1" } },
        s8 = { prereq = { "s1" } }, s9 = { prereq = { "s1" } }, s10 = { prereq = { "s1" } },
        s11 = { prereq = { "s1" } }, s12 = { prereq = { "s1", "s11" } },
    },
    ["smarm"] = {
        _all = { gate = "GATE_SCARLET_KEY" },
    },
    ["smcath"] = {
        _all = { gate = "GATE_SCARLET_KEY" },
        s3 = { prereq = { "s2" } },
    },
    ["gnomer"] = {
        s4 = { gate = "GATE_WORKSHOP_KEY" },
        s5 = { gate = "GATE_WORKSHOP_KEY" },
        s6 = { gate = "GATE_WORKSHOP_KEY" },
    },
    ["brd"] = {
        s21 = { gate = "GATE_SHADOWFORGE_KEY" },
        s22 = { gate = "GATE_SHADOWFORGE_KEY" },
        s23 = { gate = "GATE_SHADOWFORGE_KEY" },
        s24 = { gate = "GATE_SHADOWFORGE_KEY" },
        s25 = { gate = "GATE_SHADOWFORGE_KEY", prereq = { "s24" } },
        s26 = { gate = "GATE_SHADOWFORGE_KEY", prereq = { "s24" } },
        s27 = { gate = "GATE_SHADOWFORGE_KEY", prereq = { "s24" } },
        s28 = { gate = "GATE_SHADOWFORGE_KEY", prereq = { "s24" } },
        s29 = { gate = "GATE_SHADOWFORGE_KEY", prereq = { "s24" } },
        s30 = { gate = "GATE_SHADOWFORGE_KEY", prereq = { "s24", "s29" } },
    },
    ["scholo"] = {
        _all = { gate = "GATE_SKELETON_KEY" },
        s10 = { prereq = { "s4", "s5", "s6", "s7", "s8", "s9" } },
    },
    ["stratud"] = {
        _all = { gate = "GATE_CITY_KEY" },
        s6 = { prereq = { "s3", "s4", "s5" } },
        s7 = { prereq = { "s3", "s4", "s5", "s6" } },
    },
    ["dmwest"] = {
        _all = { gate = "GATE_CRESCENT_KEY" },
        s5 = { prereq = { "s1" } },
        s6 = { prereq = { "s5" } },
    },
    ["dmnorth"] = {
        _all = { gate = "GATE_CRESCENT_KEY" },
    },
    ["ubrs"] = {
        _all = { gate = "GATE_SEAL_ASCENSION" },
        s7 = { prereq = { "s5", "s6" } },
    },
    ["alcaz"] = {
        s2 = { gate = "GATE_ALCAZ_KEY", prereq = { "s1" } },
        s3 = { gate = "GATE_ALCAZ_KEY", prereq = { "s1" } },
    },
    ["barrow-deeps"] = {
        s6 = { gate = "GATE_WARDEN_BROOCH", prereq = { "s1", "s2", "s3", "s4", "s5" } },
        s7 = { gate = "GATE_WARDEN_BROOCH", prereq = { "s1", "s2", "s3", "s4", "s5" } },
        s8 = { gate = "GATE_WARDEN_BROOCH", prereq = { "s1", "s2", "s3", "s4", "s5" } },
        s9 = { gate = "GATE_WARDEN_BROOCH", prereq = { "s8" } },
    },
    ["hyjal-summit"] = {
        s2 = { prereq = { "s1" } }, s3 = { prereq = { "s1" } }, s4 = { prereq = { "s1" } },
        s5 = { prereq = { "s1" } },
        s6 = { prereq = { "s1" }, drop = true },
        s7 = { prereq = { "s1", "s6" }, drop = true },
        s8 = { prereq = { "s1" } }, s9 = { prereq = { "s1" } }, s10 = { prereq = { "s1" } },
        s11 = { prereq = { "s4", "s7", "s10" } },
        s12 = { prereq = { "s4", "s7", "s10", "s11" } },
        s13 = { prereq = { "s12" }, portal = true },
    },
}

local function addGraphEdge(adj, from, to, w, isJump, edgeKind)
    local a = adj[from]
    if not a then
        a = {}
        adj[from] = a
    end
    local n = #a
    a[n + 1] = to
    a[n + 2] = w
    a[n + 3] = isJump or 0
    a[n + 4] = edgeKind or NAV_EDGE_WALK
end

local function ensureNavGraph(anchors)
    if anchors._navGraph then return anchors._navGraph end
    local legs = anchors.legs
    if not legs or #legs == 0 then return nil end

    local nLeg, nDist, nPage, nReg = {}, {}, {}, {}
    local nU, nV, nX, nY, nZ = {}, {}, {}, {}, {}
    local legFirst, legLast = {}, {}
    local adj = {}
    local count = 0

    for li = 1, #legs do
        local lg = legs[li]
        local pts = lg.pts
        local pCount = pts and #pts or 0
        if pCount >= 6 then
            local firstIdx = count + 1
            for j = 1, pCount - 5, 6 do
                count = count + 1
                nLeg[count] = li
                nDist[count] = pts[j]
                nPage[count] = lg.page
                nReg[count] = lg.r3reg
                nU[count] = pts[j + 1]
                nV[count] = pts[j + 2]
                nX[count] = pts[j + 3]
                nY[count] = pts[j + 4]
                nZ[count] = pts[j + 5]
            end
            local lastIdx = count
            legFirst[li] = firstIdx
            legLast[li] = lastIdx
            for k = firstIdx, lastIdx - 1 do
                local dd = math_max(0.5, nDist[k + 1] - nDist[k])
                local dx = nX[k + 1] - nX[k]
                local dy = nY[k + 1] - nY[k]
                local dz = nZ[k + 1] - nZ[k]
                local dxy = math_sqrt(dx * dx + dy * dy)
                if dz < NAV_CLIFF_DROP and dxy < math_abs(dz) * NAV_CLIFF_RATIO then
                    addGraphEdge(adj, k, k + 1, dd, 0, NAV_EDGE_DROP)
                    addGraphEdge(adj, k + 1, k, dd + NAV_CLIFF_PENALTY, 1, NAV_EDGE_DROP)
                else
                    addGraphEdge(adj, k, k + 1, dd, 0, NAV_EDGE_WALK)
                    addGraphEdge(adj, k + 1, k, dd, 0, NAV_EDGE_WALK)
                end
            end
        end
    end

    local ufParent = {}
    for i = 1, count do ufParent[i] = i end
    local function ufFind(x)
        while ufParent[x] ~= x do
            ufParent[x] = ufParent[ufParent[x]]
            x = ufParent[x]
        end
        return x
    end
    local function ufUnion(a, b)
        local ra, rb = ufFind(a), ufFind(b)
        if ra ~= rb then ufParent[ra] = rb end
    end
    for li = 1, #legs do
        local f, l = legFirst[li], legLast[li]
        if f and l then
            for k = f, l - 1 do ufUnion(k, k + 1) end
        end
    end

    for li = 1, #legs - 1 do
        local u = legLast[li]
        local v = legFirst[li + 1]
        if u and v then
            local dx = nX[v] - nX[u]
            local dy = nY[v] - nY[u]
            local dz = nZ[v] - nZ[u]
            local dxy = math_sqrt(dx * dx + dy * dy)
            local d3 = math_sqrt(dxy * dxy + dz * dz)
            local sameReg = (nReg[u] == nReg[v])
            if sameReg and d3 <= 35.0 then
                local w = math_max(0.5, d3)
                local samePg = (nPage[u] == nPage[v])
                local ek = samePg and NAV_EDGE_WALK or NAV_EDGE_FLOOR
                if dz < NAV_CLIFF_DROP and dxy < math_abs(dz) * NAV_CLIFF_RATIO then
                    addGraphEdge(adj, u, v, w, 0, NAV_EDGE_DROP)
                    addGraphEdge(adj, v, u, w + NAV_CLIFF_PENALTY, 1, NAV_EDGE_DROP)
                else
                    addGraphEdge(adj, u, v, w, 0, ek)
                    addGraphEdge(adj, v, u, w, 0, ek)
                end
                ufUnion(u, v)
            end
        end
    end

    local GRID_CELL = 8.0
    local GRID_STRIDE = 100000
    local grid = {}
    for i = 1, count do
        local gx = math_floor(nX[i] / GRID_CELL)
        local gy = math_floor(nY[i] / GRID_CELL)
        local hk = gx * GRID_STRIDE + gy
        local bucket = grid[hk]
        if not bucket then
            bucket = {}
            grid[hk] = bucket
        end
        bucket[#bucket + 1] = i
    end
    for i = 1, count - 1 do
        local li, pgi, regi, xi, yi, zi = nLeg[i], nPage[i], nReg[i], nX[i], nY[i], nZ[i]
        local gx0 = math_floor(xi / GRID_CELL)
        local gy0 = math_floor(yi / GRID_CELL)
        for ox = -1, 1 do
            local baseK = (gx0 + ox) * GRID_STRIDE
            for oy = -1, 1 do
                local bucket = grid[baseK + gy0 + oy]
                if bucket then
                    for bi = 1, #bucket do
                        local j = bucket[bi]
                        if j > i and nLeg[j] ~= li and nReg[j] == regi then
                            local samePg = (nPage[j] == pgi)
                            local maxZ = samePg and NAV_JUNC_Z or NAV_SEAM_Z
                            local dz = math_abs(zi - nZ[j])
                            if dz <= maxZ then
                                local dx = xi - nX[j]
                                local dy = yi - nY[j]
                                local dxy2 = dx * dx + dy * dy
                                local maxXY2 = samePg and NAV_JUNC_XY2 or NAV_SEAM_XY2
                                if dxy2 <= maxXY2 then
                                    local w = math_max(0.5, math_sqrt(dxy2 + dz * dz))
                                    local ek = samePg and NAV_EDGE_WALK or NAV_EDGE_FLOOR
                                    addGraphEdge(adj, i, j, w, 0, ek)
                                    addGraphEdge(adj, j, i, w, 0, ek)
                                    ufUnion(i, j)
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    for li = 1, #legs - 1 do
        local u = legLast[li]
        local v = legFirst[li + 1]
        if u and v and ufFind(u) ~= ufFind(v) then
            local dz = nZ[v] - nZ[u]
            local ek = (nReg[u] ~= nReg[v]) and NAV_EDGE_PORTAL
                or (dz < -25.0 and NAV_EDGE_DROP)
                or (nPage[u] ~= nPage[v] and NAV_EDGE_FLOOR)
                or NAV_EDGE_PORTAL
            addGraphEdge(adj, u, v, 15.0, 1, ek)
            addGraphEdge(adj, v, u, 15.0, 1, ek)
            ufUnion(u, v)
        end
    end

    local g = {
        count = count,
        nLeg = nLeg, nDist = nDist, nPage = nPage, nReg = nReg,
        nU = nU, nV = nV, nX = nX, nY = nY, nZ = nZ,
        legFirst = legFirst, legLast = legLast,
        adj = adj,
    }
    anchors._navGraph = g
    return g
end

local function bracketLegNodes(g, li, distYd)
    local f = g.legFirst[li]
    local l = g.legLast[li]
    if not f or not l then return nil, nil end
    if f == l or distYd <= g.nDist[f] then return f, f end
    if distYd >= g.nDist[l] then return l, l end
    for k = f, l - 1 do
        if distYd >= g.nDist[k] and distYd <= g.nDist[k + 1] then
            return k, k + 1
        end
    end
    return l, l
end

local dDist, dPrev, dJump, dKind = {}, {}, {}, {}
local heapNode, heapKey = {}, {}
local navRev = {}
local navHeapSize = 0

local function navHeapPush(node, key)
    navHeapSize = navHeapSize + 1
    local idx = navHeapSize
    while idx > 1 do
        local p = math_floor(idx * 0.5)
        if heapKey[p] <= key then break end
        heapNode[idx] = heapNode[p]
        heapKey[idx] = heapKey[p]
        idx = p
    end
    heapNode[idx] = node
    heapKey[idx] = key
end

local function navHeapPop()
    local topNode, topKey = heapNode[1], heapKey[1]
    local lastNode, lastKey = heapNode[navHeapSize], heapKey[navHeapSize]
    navHeapSize = navHeapSize - 1
    if navHeapSize > 0 then
        local idx = 1
        while true do
            local l = idx + idx
            if l > navHeapSize then break end
            local r = l + 1
            local sm = (r <= navHeapSize and heapKey[r] < heapKey[l]) and r or l
            if lastKey <= heapKey[sm] then break end
            heapNode[idx] = heapNode[sm]
            heapKey[idx] = heapKey[sm]
            idx = sm
        end
        heapNode[idx] = lastNode
        heapKey[idx] = lastKey
    end
    return topNode, topKey
end

local function newNavCache()
    return {
        valid = false,
        key = nil,
        targetId = nil,
        doneLo = -1,
        doneHi = -1,
        doneExtra = nil,
        locale = nil,
        srcLeg = 0,
        srcDist = -1,
        totalYd = 0,
        walkYd = 0,
        n = 0,
        pts = {},
        summary = nil,
        dirU = nil, dirV = nil,
        dirX = nil, dirY = nil, dirZ = nil,
    }
end

local navCache = newNavCache()
local previewNavCache = newNavCache()

local function pushNavPt(cache, idx, page, r3reg, u, v, x, y, z, jump, edgeKind)
    local pt = cache.pts[idx]
    if not pt then
        pt = {}
        cache.pts[idx] = pt
    end
    pt.page = page
    pt.r3reg = r3reg
    pt.u, pt.v = u, v
    pt.x, pt.y, pt.z = x, y, z
    pt.jump = jump and true or false
    pt.edgeKind = edgeKind or (jump and NAV_EDGE_PORTAL or NAV_EDGE_WALK)
end

local function computeNavHeading(cache)
    cache.dirU, cache.dirV = nil, nil
    cache.dirX, cache.dirY, cache.dirZ = nil, nil, nil
    if cache.n < 2 then return end
    local p0 = cache.pts[1]
    for i = 2, cache.n do
        local p1 = cache.pts[i]
        if p1.jump or p1.page ~= p0.page then break end
        local du, dv = p1.u - p0.u, p1.v - p0.v
        local l2 = math_sqrt(du * du + dv * dv)
        local dx, dy, dz = p1.x - p0.x, p1.y - p0.y, p1.z - p0.z
        local l3 = math_sqrt(dx * dx + dy * dy + dz * dz)
        if l2 > 2.0 or i == cache.n then
            if l2 > 0.01 then cache.dirU, cache.dirV = du / l2, dv / l2 end
            if l3 > 0.01 then cache.dirX, cache.dirY, cache.dirZ = dx / l3, dy / l3, dz / l3 end
            return
        end
    end
end

local function collectNavHazards(d, anchors, targetId, traversedLegs, hasDrop, hasPortal, hasFloorChange)
    local prereqBosses, lockedGates = {}, {}
    local seenPrereq, seenGate = hotCache.seenPrereq, hotCache.seenGate
    for k in pairs(seenPrereq) do seenPrereq[k] = nil end
    for k in pairs(seenGate) do seenGate[k] = nil end
    local byId = d and d.stepIndexById
    if d and not byId then
        byId = {}
        for i, st in ipairs(d.steps or {}) do byId[st.id] = i end
        d.stepIndexById = byId
    end

    local function addPrereqById(sid)
        if not (sid and sid ~= targetId and byId and not seenPrereq[sid]) then return end
        local idx = byId[sid]
        local st = idx and d.steps[idx]
        if not st or st.kind ~= "boss" then return end
        if ns.IsRouteStepCompleted and ns.IsRouteStepCompleted(d, idx) then return end
        seenPrereq[sid] = true
        local nm = (ns.GetLocalizedText and ns.GetLocalizedText(st.name)) or (st.name and (st.name.ko or st.name.en)) or sid
        prereqBosses[#prereqBosses + 1] = nm
    end

    local function addGateKey(lKey)
        if not lKey or seenGate[lKey] then return end
        seenGate[lKey] = true
        local L = ns.L
        lockedGates[#lockedGates + 1] = (L and L[lKey]) or lKey
    end

    -- 1. Explicit step.afterClear + curated DUNGEON_GATES
    local tIdx = byId and byId[targetId]
    local tStep = tIdx and d.steps and d.steps[tIdx]
    if tStep and tStep.afterClear then
        addPrereqById(tStep.afterClear)
    end
    local dGate = d and DUNGEON_GATES[d.key]
    if dGate then
        if dGate._all then
            if dGate._all.gate then addGateKey(dGate._all.gate) end
        end
        local sg = dGate[targetId]
        if sg then
            if sg.gate then addGateKey(sg.gate) end
            if sg.prereq then
                for _, pid in ipairs(sg.prereq) do addPrereqById(pid) end
            end
            if sg.drop then hasDrop = true end
            if sg.portal then hasPortal = true end
        end
    end

    -- 2. Uncompleted required bosses located strictly on traversed legs en route
    if traversedLegs and anchors and anchors.steps then
        for _, st in ipairs(d.steps or {}) do
            if st.kind == "boss" and not st.optional and st.id ~= targetId then
                local sa = anchors.steps[st.id]
                if sa and sa.leg and traversedLegs[sa.leg] then
                    addPrereqById(st.id)
                end
            end
        end
    end

    return prereqBosses, lockedGates, hasDrop, hasPortal, hasFloorChange
end

local function resolveTargetId(d, targetStepOrId)
    if type(targetStepOrId) == "number" then
        local st = d.steps and d.steps[targetStepOrId]
        return st and st.id
    elseif type(targetStepOrId) == "string" then
        return targetStepOrId
    end
    local sel = ns.state and ns.state.selected
    if sel and d.steps and d.steps[sel] then
        return d.steps[sel].id
    elseif ns.ResolveNextIncompleteStep then
        local ni = ns.ResolveNextIncompleteStep(d)
        return ni and d.steps and d.steps[ni] and d.steps[ni].id
    end
    return nil
end

local function solveNavPath(d, anchors, src, targetId, cache, fromPlayer)
    local sa = (targetId == "start") and anchors.start or anchors.steps[targetId]
    if not sa or not sa.leg then return nil end

    local g = ensureNavGraph(anchors)
    if not g or g.count == 0 then return nil end

    local sA, sB = bracketLegNodes(g, src.leg, src.distYd)
    local tA, tB = bracketLegNodes(g, sa.leg, sa.distYd or 0)
    if not sA or not tA then return nil end

    local tgtLg = anchors.legs and anchors.legs[sa.leg]
    local tgtReg = tgtLg and tgtLg.r3reg or false

    cache.valid = true
    cache.key = d.key
    cache.targetId = targetId
    cache.srcLeg = src.leg
    cache.srcDist = src.distYd
    cache.srcU = src.u
    cache.srcV = src.v

    if src.leg == sa.leg and sA == tA and sB == tB then
        local span = math_abs((sa.distYd or 0) - src.distYd)
        cache.totalYd = span
        cache.walkYd = span
        local prereq, gates, hd, hp, hf = collectNavHazards(d, anchors, targetId, nil, false, false, false)
        cache.summary = {
            fromPlayer = fromPlayer,
            targetId = targetId,
            distYd = math_floor(span + 0.5),
            estSec = math_floor(span / 7.0 + 0.5),
            arrived = fromPlayer and span < 2.0 or false,
            hasDrop = hd,
            hasPortal = hp,
            hasFloorChange = hf,
            prereqBosses = prereq,
            lockedGates = gates,
        }
        if span < 2.0 then
            cache.n = 0
            computeNavHeading(cache)
            return nil
        end
        pushNavPt(cache, 1, src.page, src.r3reg, src.u, src.v, src.x, src.y, src.z, false, NAV_EDGE_WALK)
        pushNavPt(cache, 2, sa.page, tgtReg, sa.u, sa.v, sa.x, sa.y, sa.z, false, NAV_EDGE_WALK)
        cache.n = 2
        computeNavHeading(cache)
        return cache
    end

    local V = g.count
    local INF = 1e18
    for i = 1, V do
        dDist[i] = INF
        dPrev[i] = 0
        dJump[i] = 0
        dKind[i] = NAV_EDGE_WALK
    end

    navHeapSize = 0

    local cA = math_max(0, src.distYd - g.nDist[sA])
    dDist[sA] = cA
    navHeapPush(sA, cA)
    if sB ~= sA then
        local cB = math_max(0, g.nDist[sB] - src.distYd)
        if cB < dDist[sB] then
            dDist[sB] = cB
            navHeapPush(sB, cB)
        end
    end

    local adj = g.adj
    local settledTA, settledTB = false, (tB == tA)
    while navHeapSize > 0 do
        local u, du = navHeapPop()
        if du <= dDist[u] then
            if u == tA then settledTA = true end
            if u == tB then settledTB = true end
            if settledTA and settledTB then break end
            local edges = adj[u]
            if edges then
                for ei = 1, #edges, 4 do
                    local v = edges[ei]
                    local nd = du + edges[ei + 1]
                    if nd < dDist[v] then
                        dDist[v] = nd
                        dPrev[v] = u
                        dJump[v] = edges[ei + 2]
                        dKind[v] = edges[ei + 3]
                        navHeapPush(v, nd)
                    end
                end
            end
        end
    end

    local tgtD = sa.distYd or 0
    local costA = dDist[tA] + math_max(0, tgtD - g.nDist[tA])
    local costB = (tB ~= tA) and (dDist[tB] + math_max(0, g.nDist[tB] - tgtD)) or INF
    local endNode, bestCost
    if costA <= costB then
        endNode, bestCost = tA, costA
    else
        endNode, bestCost = tB, costB
    end
    if not endNode or bestCost >= INF * 0.5 then
        cache.n = 0
        cache.totalYd = 0
        cache.walkYd = 0
        cache.summary = nil
        computeNavHeading(cache)
        return nil
    end

    local rCount = 0
    local cur = endNode
    while cur and cur > 0 do
        rCount = rCount + 1
        navRev[rCount] = cur
        cur = dPrev[cur]
    end

    local outN = 1
    pushNavPt(cache, 1, src.page, src.r3reg, src.u, src.v, src.x, src.y, src.z, false, NAV_EDGE_WALK)
    local prevX, prevY, prevZ, prevPage = src.x, src.y, src.z, src.page
    local walkYd = 0
    local hasDrop, hasPortal, hasFloorChange = false, false, false
    local traversedLegs = hotCache.traversedLegs
    for k in pairs(traversedLegs) do traversedLegs[k] = nil end
    for i = rCount, 1, -1 do
        local ni = navRev[i]
        local nx, ny, nz, npg = g.nX[ni], g.nY[ni], g.nZ[ni], g.nPage[ni]
        local dx, dy, dz = nx - prevX, ny - prevY, nz - prevZ
        local seg3 = math_sqrt(dx * dx + dy * dy + dz * dz)
        local rawKind = (i < rCount) and dKind[ni] or NAV_EDGE_WALK
        local pageChanged = (npg ~= prevPage)
        local isJump = (i < rCount and dJump[ni] == 1) or pageChanged
        local ek = rawKind
        if ek == NAV_EDGE_WALK and pageChanged then
            ek = NAV_EDGE_FLOOR
        end
        if ek == NAV_EDGE_DROP then hasDrop = true
        elseif ek == NAV_EDGE_PORTAL then hasPortal = true
        elseif ek == NAV_EDGE_FLOOR then hasFloorChange = true end
        if pageChanged then hasFloorChange = true end
        local nli = g.nLeg[ni]
        if nli and nli ~= src.leg and nli ~= sa.leg then traversedLegs[nli] = true end
        if isJump or ek ~= NAV_EDGE_WALK or (dx * dx + dy * dy + dz * dz >= 0.5) then
            if ek ~= NAV_EDGE_PORTAL then walkYd = walkYd + seg3 else walkYd = walkYd + 10 end
            outN = outN + 1
            pushNavPt(cache, outN, npg, g.nReg[ni], g.nU[ni], g.nV[ni], nx, ny, nz, isJump, ek)
            prevX, prevY, prevZ, prevPage = nx, ny, nz, npg
        end
    end
    local fdx, fdy, fdz = (sa.x or 0) - prevX, (sa.y or 0) - prevY, (sa.z or 0) - prevZ
    local fSeg3 = math_sqrt(fdx * fdx + fdy * fdy + fdz * fdz)
    if (sa.page ~= prevPage) or (fdx * fdx + fdy * fdy + fdz * fdz >= 0.5) then
        local fek = (sa.page ~= prevPage) and NAV_EDGE_FLOOR or NAV_EDGE_WALK
        if fek == NAV_EDGE_FLOOR then hasFloorChange = true end
        walkYd = walkYd + fSeg3
        outN = outN + 1
        pushNavPt(cache, outN, sa.page, tgtReg, sa.u, sa.v, sa.x, sa.y, sa.z, sa.page ~= prevPage, fek)
    end

    local prereq, gates, hd, hp, hf = collectNavHazards(d, anchors, targetId, traversedLegs, hasDrop, hasPortal, hasFloorChange)
    cache.totalYd = bestCost
    cache.walkYd = walkYd
    cache.n = outN
    cache.summary = {
        fromPlayer = fromPlayer,
        targetId = targetId,
        distYd = math_floor(walkYd + 0.5),
        estSec = math_floor(walkYd / 7.0 + 0.5),
        arrived = fromPlayer and walkYd < 2.0 or false,
        hasDrop = hd,
        hasPortal = hp,
        hasFloorChange = hf,
        prereqBosses = prereq,
        lockedGates = gates,
    }
    computeNavHeading(cache)
    return (outN >= 2 and bestCost >= 2.0) and cache or nil
end

local doneSigBuf = {}

local function computeDoneSig(d)
    if not (d and d.steps and ns.IsRouteStepCompleted) then return 0, 0, "" end
    local steps = d.steps
    local count = #steps
    if count == 0 then return 0, 0, "" end
    local fn = ns.IsRouteStepCompleted
    local prog = ns.char and ns.char.progress
    local pow2 = hotCache.pow2
    local lo, hi, extraN = 0, 0, 0
    if prog and ns._defaultIsRouteStepCompleted and fn == ns._defaultIsRouteStepCompleted then
        local done = ns.StepDoneTable(d)
        if not done then return 0, 0, "" end
        local lim1 = count < 26 and count or 26
        for i = 1, lim1 do
            if done[steps[i].id] == true then lo = lo + pow2[i] end
        end
        if count > 26 then
            local lim2 = count < 52 and count or 52
            for i = 27, lim2 do
                if done[steps[i].id] == true then hi = hi + pow2[i - 26] end
            end
            if count > 52 then
                for i = 53, count do
                    if done[steps[i].id] == true then
                        extraN = extraN + 1
                        doneSigBuf[extraN] = i
                    end
                end
            end
        end
    else
        local lim1 = count < 26 and count or 26
        for i = 1, lim1 do
            if fn(d, i) then lo = lo + pow2[i] end
        end
        if count > 26 then
            local lim2 = count < 52 and count or 52
            for i = 27, lim2 do
                if fn(d, i) then hi = hi + pow2[i - 26] end
            end
            if count > 52 then
                for i = 53, count do
                    if fn(d, i) then
                        extraN = extraN + 1
                        doneSigBuf[extraN] = i
                    end
                end
            end
        end
    end
    return lo, hi, extraN > 0 and table_concat(doneSigBuf, ",", 1, extraN) or ""
end

function Location.GetNavPath(d, targetStepOrId)
    if not d or d ~= (ns.state and ns.state.current) then return nil end
    if ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false or ns.db.showPath == false) then return nil end
    local est = Location.GetEstimate(d)
    if not (est and est.active) then return nil end
    local anchors = getAnchors(d)
    if not anchors or not anchors.steps then return nil end

    local targetId = resolveTargetId(d, targetStepOrId)
    if not targetId then return nil end

    local doneLo, doneHi, doneExtra = computeDoneSig(d)
    local loc = ns.locale or ""
    if navCache.valid and navCache.key == d.key and navCache.targetId == targetId
        and navCache.doneLo == doneLo and navCache.doneHi == doneHi and navCache.doneExtra == doneExtra
        and navCache.locale == loc
        and navCache.srcLeg == est.leg and math_abs(navCache.srcDist - est.distYd) < 1.5
        and ((est.source ~= "gps3d" and not est.free2d) or (navCache.srcU and math_abs(navCache.srcU - est.u) < 3.0 and math_abs(navCache.srcV - est.v) < 3.0)) then
        return navCache.n >= 2 and navCache or nil
    end

    navCache.doneLo = doneLo
    navCache.doneHi = doneHi
    navCache.doneExtra = doneExtra
    navCache.locale = loc
    return solveNavPath(d, anchors, est, targetId, navCache, true)
end

function Location.GetNavPathFromStart(d, targetStepOrId)
    if not d then return nil end
    local anchors = getAnchors(d)
    if not anchors or not anchors.steps or not anchors.legs or #anchors.legs == 0 then return nil end
    local targetId = resolveTargetId(d, targetStepOrId)
    if not targetId then return nil end

    local doneLo, doneHi, doneExtra = computeDoneSig(d)
    local loc = ns.locale or ""
    if previewNavCache.valid and previewNavCache.key == d.key
        and previewNavCache.targetId == targetId
        and previewNavCache.doneLo == doneLo and previewNavCache.doneHi == doneHi and previewNavCache.doneExtra == doneExtra
        and previewNavCache.locale == loc then
        return previewNavCache.n >= 2 and previewNavCache or nil
    end

    local st = anchors.start
    local leg1 = anchors.legs[1]
    local startSpec = hotCache.startSpec
    if st and st.leg and anchors.legs[st.leg] then
        local slg = anchors.legs[st.leg]
        startSpec.leg = st.leg
        startSpec.distYd = st.distYd or 0
        startSpec.page = st.page or slg.page
        startSpec.r3reg = slg.r3reg
        startSpec.u = st.u or 0
        startSpec.v = st.v or 0
        startSpec.x = st.x or 0
        startSpec.y = st.y or 0
        startSpec.z = st.z or 0
    elseif leg1 and leg1.pts and #leg1.pts >= 6 then
        startSpec.leg = 1
        startSpec.distYd = leg1.pts[1] or 0
        startSpec.page = leg1.page
        startSpec.r3reg = leg1.r3reg
        startSpec.u = leg1.pts[2] or 0
        startSpec.v = leg1.pts[3] or 0
        startSpec.x = leg1.pts[4] or 0
        startSpec.y = leg1.pts[5] or 0
        startSpec.z = leg1.pts[6] or 0
    else
        return nil
    end

    previewNavCache.doneLo = doneLo
    previewNavCache.doneHi = doneHi
    previewNavCache.doneExtra = doneExtra
    previewNavCache.locale = loc
    return solveNavPath(d, anchors, startSpec, targetId, previewNavCache, false)
end

function Location.GetBossNavInfo(d, targetStepOrId)
    if not d then return nil, nil end
    local loc = ns.locale or ""
    if d == (ns.state and ns.state.current) then
        local nav = Location.GetNavPath(d, targetStepOrId)
        if nav and nav.summary then
            if evalOut.roomOnly then
                -- No exact yards from a spot that is not exact.
                local soft = {}
                for k, v in pairs(nav.summary) do soft[k] = v end
                soft.arrived, soft.distYd, soft.estSec = nil, nil, nil
                return nav, soft
            end
            return nav, nav.summary
        end
        if Location.enabled(d) and navCache.valid and navCache.key == d.key and navCache.locale == loc and navCache.summary then
            local tid = resolveTargetId(d, targetStepOrId)
            if tid and navCache.targetId == tid then
                return nil, navCache.summary
            end
        end
    end
    local pnav = Location.GetNavPathFromStart(d, targetStepOrId)
    if pnav and pnav.summary then return pnav, pnav.summary end
    if previewNavCache.valid and previewNavCache.key == d.key and previewNavCache.locale == loc and previewNavCache.summary then
        local tid = resolveTargetId(d, targetStepOrId)
        if tid and previewNavCache.targetId == tid then
            return nil, previewNavCache.summary
        end
    end
    return nil, nil
end

function Location.FormatNavSummary(summary)
    if not summary then return nil end
    local L = ns.L or {}
    local parts = {}
    if summary.arrived then
        parts[#parts + 1] = "|cff44ee88" .. (L.NAV_ARRIVED or "At destination") .. "|r"
    elseif (summary.distYd or 0) > 0 then
        local tmpl = summary.fromPlayer and (L.NAV_SHORTEST_DIST or "Shortest ~%dm (%ds)")
            or (L.NAV_FROM_ENTRANCE or "From entrance ~%dm (%ds)")
        parts[#parts + 1] = "|cff5ce6dc" .. tmpl:format(summary.distYd, math_max(1, summary.estSec or 1)) .. "|r"
    end
    if summary.hasDrop then
        parts[#parts + 1] = "|cffffaa33" .. (L.NAV_ONEWAY_DROP or "One-way drop") .. "|r"
    end
    if summary.hasPortal then
        parts[#parts + 1] = "|cffcc77ff" .. (L.NAV_PORTAL or "Portal") .. "|r"
    end
    if summary.hasFloorChange then
        parts[#parts + 1] = "|cff66ccff" .. (L.NAV_FLOOR_CHANGE or "Floor change") .. "|r"
    end
    local head = (#parts > 0) and table.concat(parts, " · ") or nil
    local warnings = {}
    if summary.lockedGates and #summary.lockedGates > 0 then
        local gt = (L.NAV_LOCKED_GATE or "Locked: %s"):format(table.concat(summary.lockedGates, ", "))
        warnings[#warnings + 1] = "|cffff6655" .. gt .. "|r"
    end
    if summary.prereqBosses and #summary.prereqBosses > 0 then
        local shown = {}
        local lim = math_min(3, #summary.prereqBosses)
        for i = 1, lim do shown[i] = summary.prereqBosses[i] end
        local txt = table.concat(shown, ", ")
        if #summary.prereqBosses > lim then
            txt = txt .. (" (+%d)"):format(#summary.prereqBosses - lim)
        end
        local pt = (L.NAV_PREREQ_BOSS or "Prereq: %s"):format(txt)
        warnings[#warnings + 1] = "|cffffcc55" .. pt .. "|r"
    end
    return head, warnings
end

function Location.DebugString()
    local pCount = 0
    for _ in pairs(plates) do pCount = pCount + 1 end
    local npRaw = C_NamePlate and C_NamePlate.GetNamePlates and ns.UnwrapSafeValue(C_NamePlate.GetNamePlates)
    local npTotal = type(npRaw) == "table" and #npRaw or -1
    local f1 = npRaw and npRaw[1]
    local g1 = f1 and (f1.namePlateUnitToken or (f1.UnitFrame and f1.UnitFrame.unit))
    local g1Id = g1 and ns.UnitNpcID and ns.UnitNpcID(g1)
    local gpsTag = ""
    if ns.IndoorGPS and ns.IndoorGPS.GetStatus then
        local st = ns.IndoorGPS.GetStatus()
        if st.locked then
            gpsTag = (" gps=locked(%s,%da,%.1fyd%s)"):format(
                tostring(st.mode or "?"), st.anchorsUsed or 0, st.rmsErr or 0, st.floorSnapped and ",snap" or "")
        elseif st.yielded then
            gpsTag = " gps=yielded(" .. tostring(st.yieldReason or "ext") .. ")"
        elseif st.apiBlocked then
            gpsTag = (" gps=unavail(d=%s,s=%s,p=%d)"):format(
                st.hasDist and "1" or "0", st.hasScreen and "1" or "0", st.probeTicks or 0)
        elseif st.active then
            gpsTag = (" gps=searching(good=%d,rej=%d,obs=%d,d=%s,s=%s)"):format(
                st.goodNodes or 0, st.rejectedNodes or 0, st.obsCount or 0,
                st.hasDist and "1" or "0", st.hasScreen and "1" or "0")
        else
            gpsTag = st.enabled and " gps=idle" or " gps=off"
        end
    end
    local f2Tag = state.freeActive and (" free2d=(%.1f,%.1f,%.1f)"):format(state.freeX or 0, state.freeY or 0, state.freeZ or 0) or ""
    local hdgTag = state.liveFacing and (" hdg=%.0f"):format(math.deg(state.liveFacing)) or ""
    return ("loc: active=%s key=%s leg=%d dist=%.1f src=%s conf=%.2f plates=%d/%d firstPlate=%s/%s%s%s%s"):format(
        tostring(state.active), tostring(state.key), state.leg or 0, state.distYd or 0,
        tostring(state.source), state.confidence or 0, pCount, npTotal, tostring(g1), tostring(g1Id), f2Tag, hdgTag, gpsTag)
end

Location._evalLegPose = evalLegPose
Location._state = state
