--===========================================================================
-- BayzUI - Dungeon Guide
-- Modules/IndoorGPS.lua : 3D indoor triangulation GPS engine
--   Combines distant flight-node super-tracking, C_Navigation screen-ray
--   projection (cameraFov + aspect), range trilateration, movement-vector
--   dead-reckoning, and CASC floor-height snapping with safe coexistence.
--===========================================================================
local ADDON_NAME, ns = ...

local abs, sqrt, sin, cos, tan, rad, atan2 = math.abs, math.sqrt, math.sin, math.cos, math.tan, math.rad, math.atan2
local floor, min, max, huge, log = math.floor, math.min, math.max, math.huge, math.log
local pairs, ipairs, type, tonumber, pcall = pairs, ipairs, type, tonumber, pcall
local table_sort, table_remove = table.sort, table.remove

local GPS = {}
ns.IndoorGPS = GPS

local REF_ASPECT = 16 / 9
local EYE_HEIGHT = 1.8
local OBS_WINDOW_SEC = 1.60
local MAX_OBS = 24
local FIX_STALE_SEC = 3.5
local ACTIVE_TICK_MOVING = 0.030
local ACTIVE_TICK_IDLE = 0.050
local PASSIVE_STALE_SEC = 0.65
local JUMP_CONFIRM_YD = 42.0
local MAX_REJECT_FAILS = 3
local PROBE_TIMEOUT_TICKS = 14
local API_RETRY_SEC = 10.0
local API_QUIET_RETRY_SEC = 60.0
local ARM_GRACE_SEC = 0.18

local SUPER_TYPE_NONE = (Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.None) or 0
local SUPER_TYPE_QUEST = (Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.Quest) or 1
local SUPER_TYPE_WAYPOINT = (Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.UserWaypoint) or 2
local SUPER_TYPE_CORPSE = (Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.Corpse) or 3
local SUPER_TYPE_CONTENT = (Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.Content) or 4
local SUPER_TYPE_MAP_PIN = (Enum and Enum.SuperTrackingType and Enum.SuperTrackingType.MapPin) or 6
local PIN_TYPE_TAXI = (Enum and Enum.SuperTrackingMapPinType and Enum.SuperTrackingMapPinType.TaxiNode) or 1

local function isReadable(v)
    if v == nil then return false end
    if ns.IsReadableValue then return ns.IsReadableValue(v) end
    if issecretvalue then
        local ok, sec = pcall(issecretvalue, v)
        if not ok or sec then return false end
    end
    if canaccessvalue then
        local ok, can = pcall(canaccessvalue, v)
        if not ok or not can then return false end
    end
    return true
end

local function safeNow()
    if type(GetTime) == "function" then
        if ns.CoerceSafeNumber and ns.UnwrapSafeValue then
            local t = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetTime))
            if t then return t end
        else
            local ok, raw = pcall(GetTime)
            if ok and isReadable(raw) and type(raw) == "number" and raw == raw then return raw end
        end
    end
    return 0
end

local function safeNum(fn, ...)
    if type(fn) ~= "function" then return nil end
    if ns.UnwrapSafeValue and ns.CoerceSafeNumber then
        return ns.CoerceSafeNumber(ns.UnwrapSafeValue(fn, ...))
    end
    local ok, v = pcall(fn, ...)
    if not ok or not isReadable(v) or type(v) ~= "number" or v ~= v then return nil end
    return v
end

local function safeBool(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok then return nil end
    if not isReadable(v) then return nil end
    if type(v) == "boolean" then return v end
    return nil
end

local function safeTwoNums(fn, ...)
    if type(fn) ~= "function" then return nil, nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then return nil, nil end
    if ns.CoerceSafeNumber then
        a, b = ns.CoerceSafeNumber(a), ns.CoerceSafeNumber(b)
    elseif not isReadable(a) or not isReadable(b) or type(a) ~= "number" or type(b) ~= "number" or a ~= a or b ~= b then
        return nil, nil
    end
    if not a or not b then return nil, nil end
    return a, b
end

local function wrapAngle(a)
    local twoPi = 2 * math.pi
    a = (a + math.pi) % twoPi
    if a < 0 then a = a + twoPi end
    return a - math.pi
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

--===========================================================================
-- Movement key & dead-reckoning tracker (non-tainting hooksecurefunc)
--===========================================================================
local moveKeys = { fwd = false, back = false, left = false, right = false, autoRun = false }
local hooksInstalled = false

local function installMoveHooks()
    if hooksInstalled or type(hooksecurefunc) ~= "function" then return end
    hooksInstalled = true
    local function hookFn(name, cb)
        if type(_G[name]) == "function" then
            pcall(hooksecurefunc, name, cb)
        end
    end
    hookFn("MoveForwardStart",  function() moveKeys.fwd = true; moveKeys.autoRun = false end)
    hookFn("MoveForwardStop",   function() moveKeys.fwd = false end)
    hookFn("MoveBackwardStart", function() moveKeys.back = true; moveKeys.autoRun = false end)
    hookFn("MoveBackwardStop",  function() moveKeys.back = false end)
    hookFn("StrafeLeftStart",   function() moveKeys.left = true end)
    hookFn("StrafeLeftStop",    function() moveKeys.left = false end)
    hookFn("StrafeRightStart",  function() moveKeys.right = true end)
    hookFn("StrafeRightStop",   function() moveKeys.right = false end)
    hookFn("ToggleAutoRun",     function() moveKeys.autoRun = not moveKeys.autoRun end)
end

local state

local function safePlayerSpeedPair()
    if type(GetUnitSpeed) ~= "function" then return 0, nil, false end
    local ok, curRaw, runRaw = pcall(GetUnitSpeed, "player")
    if not ok then return 0, nil, false end
    local cur, runSpd
    if ns.CoerceSafeNumber then
        cur = ns.CoerceSafeNumber(curRaw)
        runSpd = ns.CoerceSafeNumber(runRaw)
    else
        cur = (isReadable(curRaw) and type(curRaw) == "number" and curRaw == curRaw) and curRaw or nil
        runSpd = (isReadable(runRaw) and type(runRaw) == "number" and runRaw == runRaw) and runRaw or nil
    end
    local isSecret = (curRaw ~= nil and cur == nil and not isReadable(curRaw))
    if not cur or cur < 0 or cur > 60 then return 0, nil, isSecret end
    if runSpd and (runSpd <= 0 or runSpd > 60) then runSpd = nil end
    if state then
        if runSpd and runSpd >= 2.0 and runSpd <= 30.0 then
            state.lastKnownRunSpd = runSpd
        elseif cur >= 4.8 and cur <= 20.0 then
            state.lastKnownRunSpd = cur
        end
    end
    return cur, runSpd, false
end

local function isDualMouseRun()
    if type(IsMouseButtonDown) ~= "function" then return false end
    return safeBool(IsMouseButtonDown, "LeftButton") == true
        and safeBool(IsMouseButtonDown, "RightButton") == true
end

local function readPlayerMotion()
    installMoveHooks()
    local spd, runSpd, isSecret = safePlayerSpeedPair()
    local now = safeNow()
    local facing = safeNum(GetPlayerFacing)
    if not facing and state then
        local freshCYaw = state.clampedYaw and (state.clampedYawAt or 0) > 0 and (now - state.clampedYawAt) <= 1.2
        local yawFresh = state.yaw and not state.reacquiring and (state.lastFixAt or 0) > 0 and (now - state.lastFixAt) <= 3.5
        if state.solveMode == "clamped2d" and freshCYaw
            and ((not yawFresh) or (state.clampedYawAt > (state.lastFixAt or 0))
                or abs(wrapAngle(state.clampedYaw - state.yaw)) > 0.12) then
            facing = state.clampedYaw
        elseif yawFresh then
            facing = state.yaw
        elseif state.clampedYaw and (state.clampedYawAt or 0) > 0 and (now - state.clampedYawAt) <= 1.8 then
            facing = state.clampedYaw
        elseif state.yaw and not state.reacquiring and (state.lastFixAt or 0) > 0 and (now - state.lastFixAt) <= 10.0 then
            facing = state.yaw
        end
    end
    -- Combat + secret GetUnitSpeed assist: when movement keys are actively held during combat,
    -- conservatively estimate speed from lastKnownRunSpd so steep-pitch free2D never freezes in combat;
    -- standing still / casting keeps spd == 0 (zero drift), and 3D PnP re-snaps whenever stars unclamp.
    if isSecret and spd <= 0.05 then
        local dualRun = isDualMouseRun()
        local anyKey = moveKeys.fwd or moveKeys.autoRun or moveKeys.back or moveKeys.left or moveKeys.right or dualRun
        if anyKey then
            local baseRun = (state and state.lastKnownRunSpd) or 7.0
            local backOnly = moveKeys.back and not (moveKeys.fwd or moveKeys.autoRun or moveKeys.left or moveKeys.right or dualRun)
            spd = baseRun * (backOnly and 0.60 or 0.85)
            runSpd = baseRun
        end
    end
    local vx, vy = 0, 0
    if spd > 0.05 and facing then
        local fwd = ((moveKeys.fwd or moveKeys.autoRun) and 1 or 0) - (moveKeys.back and 1 or 0)
        local left = (moveKeys.left and 1 or 0) - (moveKeys.right and 1 or 0)
        if fwd == 0 and left == 0 then
            if isDualMouseRun() then
                fwd = 1
            elseif spd >= 2.8 and ((runSpd and runSpd > 0.1 and (spd / runSpd) >= 0.55 and (spd / runSpd) <= 0.75)
                or (not runSpd and spd >= 4.30 and spd <= 4.70)) then
                fwd = -1
            else
                fwd = 1
            end
        end
        local mag = sqrt(fwd * fwd + left * left)
        if mag > 0 then
            local nf, nl = fwd / mag, left / mag
            local cf, sf = cos(facing), sin(facing)
            -- World frame: +X North (facing=0), +Y West (facing=pi/2)
            vx = spd * (nf * cf - nl * sf)
            vy = spd * (nf * sf + nl * cf)
        end
    end
    return spd, facing, vx, vy, runSpd, isSecret
end

GPS.ReadPlayerMotion = readPlayerMotion
function GPS.GetMoveKeys()
    return moveKeys
end
installMoveHooks()

--===========================================================================
-- Small linear system solver (n x n Gaussian elimination with partial pivot)
-- Pre-allocated 6x6 scratch buffers eliminate per-solve GC churn.
--===========================================================================
local lmScratch = {
    M = {
        { 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0 },
        { 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0, 0 },
    },
    H = {
        { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 },
        { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 },
    },
    Hn = {
        { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 },
        { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 },
    },
    Hcov = {
        { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 },
        { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 },
    },
    g = { 0, 0, 0, 0, 0, 0 },
    gn = { 0, 0, 0, 0, 0, 0 },
    ju = { 0, 0, 0, 0, 0, 0 },
    jv = { 0, 0, 0, 0, 0, 0 },
    diagScale = { 0, 0, 0, 0, 0, 0 },
    x = { 0, 0, 0, 0, 0, 0 },
    step = { 0, 0, 0, 0, 0, 0 },
    rhs = { 0, 0, 0, 0, 0, 0 },
    covDiag = { nil, nil, nil },
    distObs = {},
    rayObs = {},
}

local function solveLinear(A, b, n, out)
    local M = lmScratch.M
    for i = 1, n do
        local row = M[i]
        local ai = A[i]
        for j = 1, n do row[j] = ai[j] end
        row[n + 1] = b[i]
    end
    for col = 1, n do
        local pivRow, pivVal = col, abs(M[col][col])
        for r = col + 1, n do
            local v = abs(M[r][col])
            if v > pivVal then pivRow, pivVal = r, v end
        end
        if pivVal < 1e-12 then return nil end
        if pivRow ~= col then
            M[col], M[pivRow] = M[pivRow], M[col]
        end
        local mcol = M[col]
        local diag = mcol[col]
        for r = col + 1, n do
            local mr = M[r]
            local f = mr[col] / diag
            if f ~= 0 then
                for c = col + 1, n + 1 do
                    mr[c] = mr[c] - f * mcol[c]
                end
            end
        end
    end
    local x = out or lmScratch.x
    for i = n, 1, -1 do
        local mi = M[i]
        local s = mi[n + 1]
        for j = i + 1, n do
            s = s - mi[j] * x[j]
        end
        if abs(mi[i]) < 1e-12 then return nil end
        x[i] = s / mi[i]
    end
    return x
end

local camCache = {
    fovDeg = nil,
    fovAt = 0,
    w = 0,
    h = 0,
    aspect = REF_ASPECT,
    baseTanV = 0.5625,
    calSig = "",
    lastFov = -1,
}

local estOut = { active = true, locked = true, source = "gps3d" }
local statusOut = {}

local function cameraBasis(yaw, pitch)
    local cp, sp = cos(pitch), sin(pitch)
    local cy, sy = cos(yaw), sin(yaw)
    -- Forward, Right (zero roll), Up (R x F)
    local fx, fy, fz = cp * cy, cp * sy, sp
    local rx, ry, rz = sy, -cy, 0
    local ux, uy, uz = -sp * cy, -sp * sy, cp
    return fx, fy, fz, rx, ry, rz, ux, uy, uz
end

local function readCameraParams()
    local now = safeNow()
    local fovDeg = camCache.fovDeg
    if not fovDeg or (now - (camCache.fovAt or 0)) >= 1.0 then
        fovDeg = 90
        if type(GetCVar) == "function" then
            local ok, raw = pcall(GetCVar, "cameraFov")
            if ok and isReadable(raw) then
                local n = tonumber(raw)
                if n and n >= 40 and n <= 130 then fovDeg = n end
            end
        end
        camCache.fovDeg = fovDeg
        camCache.fovAt = now
    end
    local w, h
    local wf = rawget(_G, "WorldFrame")
    if wf then
        local sw, sh = nil, nil
        if wf.GetSize then sw, sh = safeTwoNums(wf.GetSize, wf) end
        if (not sw or not sh) and wf.GetWidth and wf.GetHeight then
            sw, sh = safeNum(wf.GetWidth, wf), safeNum(wf.GetHeight, wf)
        end
        if sw and sh and sw > 10 and sh > 10 then
            local sc = (wf.GetEffectiveScale and safeNum(wf.GetEffectiveScale, wf)) or 1
            w, h = sw * sc, sh * sc
        end
    end
    if (not w or not h) and UIParent and UIParent.GetSize then
        local sw, sh = safeTwoNums(UIParent.GetSize, UIParent)
        if sw and sh and sw > 10 and sh > 10 then
            local sc = (UIParent.GetEffectiveScale and safeNum(UIParent.GetEffectiveScale, UIParent)) or 1
            w, h = sw * sc, sh * sc
        end
    end
    if not w or not h then w, h = 1920, 1080 end
    local rw, rh = floor(w + 0.5), floor(h + 0.5)
    local aspect, tanHalfV, calSig
    if rw == camCache.w and rh == camCache.h and fovDeg == camCache.lastFov then
        aspect = camCache.aspect
        tanHalfV = camCache.baseTanV
        calSig = camCache.calSig
    else
        aspect = w / h
        tanHalfV = tan(rad(fovDeg * 0.5)) / REF_ASPECT
        calSig = ("%d:%d:%.1f"):format(rw, rh, fovDeg)
        camCache.w, camCache.h, camCache.lastFov = rw, rh, fovDeg
        camCache.aspect, camCache.baseTanV, camCache.calSig = aspect, tanHalfV, calSig
    end
    if state and (not state.calTanV or state.calSig ~= calSig) then
        local cached = ns.db and type(ns.db.gpsCalCache) == "table" and ns.db.gpsCalCache[calSig] or nil
        if type(cached) == "number" and cached == cached and cached > 0.15 and cached < 1.45 then
            state.calTanV = cached
            state.calSig = calSig
            state.calSamples = 3
        end
    end
    if state and state.calTanV and state.calSig == calSig then
        tanHalfV = state.calTanV
    end
    local tanHalfH = tanHalfV * aspect
    local camZoom = safeNum(GetCameraZoom) or 0
    if camZoom < 0 or camZoom > 60 then camZoom = 0 end
    return w, h, aspect, tanHalfH, tanHalfV, camZoom, calSig
end

--===========================================================================
-- Self-calibrating vertical tangent (tanHalfV) from pairwise star angles.
-- Recovers exact client camera FOV on any monitor aspect ratio (16:9, 21:9,
-- windowed, any cameraFov CVar) directly from 3+ on-screen beacons.
--===========================================================================
local function calibrateTanHalfV(obsList, refX, refY, refZ, aspect, minDist)
    if type(obsList) ~= "table" or #obsList < 3 or not aspect or aspect <= 0.2 then return nil end
    minDist = minDist or 1200
    local dirs = {}
    for i = 1, #obsList do
        local o = obsList[i]
        if o and o.validScreen and not o.clamped and type(o.u) == "number" and type(o.v) == "number" then
            local dx, dy, dz = o.tx - refX, o.ty - refY, o.tz - refZ
            local dn = sqrt(dx * dx + dy * dy + dz * dz)
            if dn >= minDist then
                dirs[#dirs + 1] = { dx / dn, dy / dn, dz / dn, o.u, o.v }
            end
        end
    end
    if #dirs < 3 and minDist > 200 then
        return calibrateTanHalfV(obsList, refX, refY, refZ, aspect, 200)
    end
    if #dirs < 3 then return nil end

    local pairList = {}
    for i = 1, #dirs do
        local a = dirs[i]
        for j = i + 1, #dirs do
            local b = dirs[j]
            local cr = a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
            if cr < 0.996 then
                pairList[#pairList + 1] = { a[4], a[5], b[4], b[5], cr }
            end
        end
    end
    if #pairList < 2 then return nil end

    local function loss(tV)
        local tH = tV * aspect
        local s = 0
        for i = 1, #pairList do
            local p = pairList[i]
            local xi, yi, xj, yj = p[1] * tH, p[2] * tV, p[3] * tH, p[4] * tV
            local c = (xi * xj + yi * yj + 1) / sqrt((xi * xi + yi * yi + 1) * (xj * xj + yj * yj + 1))
            local d = c - p[5]
            s = s + d * d
        end
        return s
    end

    local bestT, bestL = 0.5625, 1e18
    for k = 20, 126, 2 do
        local t = k * 0.01
        local l = loss(t)
        if l < bestL then bestL, bestT = l, t end
    end
    local lo, hi = max(0.15, bestT - 0.04), min(1.40, bestT + 0.04)
    local phi = 0.61803398875
    for _ = 1, 22 do
        local m1 = hi - phi * (hi - lo)
        local m2 = lo + phi * (hi - lo)
        if loss(m1) < loss(m2) then hi = m2 else lo = m1 end
    end
    local best = 0.5 * (lo + hi)
    local rmsCos = sqrt(loss(best) / #pairList)
    return best, rmsCos
end

GPS.CalibrateTanHalfV = calibrateTanHalfV

--===========================================================================
-- Core 3D Triangulation Solver (Pure math, zero side-effects, testable)
--   obsList: array of {
--       tx, ty, tz,           -- motion-compensated anchor world xyz
--       dist,                 -- optional 3D distance in yards (>0)
--       u, v,                 -- optional screen NDC in [-1, 1]
--       validScreen, clamped, -- screen validity flags
--       tanHalfH, tanHalfV,   -- camera FOV tangents
--       camZoom,              -- camera zoom distance (yd)
--   }
--   cfg: {
--       key, priorX, priorY, priorZ, priorYaw, priorPitch,
--       prevZ, prevPage, subzonePage,
--   }
--===========================================================================
function GPS.SolveObservations(obsList, cfg)
    if type(obsList) ~= "table" or #obsList == 0 then return nil end
    cfg = cfg or {}

    local distObs, rayObs = lmScratch.distObs, lmScratch.rayObs
    local nDist, nRay = 0, 0
    for i = 1, #obsList do
        local o = obsList[i]
        if o and type(o.tx) == "number" and type(o.ty) == "number" and type(o.tz) == "number" then
            if type(o.dist) == "number" and o.dist > 0.5 and o.dist < 100000 then
                nDist = nDist + 1
                distObs[nDist] = o
            end
            if o.validScreen and not o.clamped
                and type(o.u) == "number" and type(o.v) == "number"
                and abs(o.u) <= 0.99 and abs(o.v) <= 0.99
                and type(o.tanHalfH) == "number" and o.tanHalfH > 0.05
                and type(o.tanHalfV) == "number" and o.tanHalfV > 0.05 then
                nRay = nRay + 1
                rayObs[nRay] = o
            end
        end
    end

    if nDist < 3 and nRay < 3 and not (nDist >= 1 and nRay >= 1) then
        return nil
    end

    local px = cfg.priorX or 0
    local py = cfg.priorY or 0
    local pz = cfg.priorZ or 0
    local yaw = cfg.priorYaw or 0
    local pitch = cfg.priorPitch or -0.25
    local hasInit = false
    local mode = "joint"

    -- Stage A1: Closed-form 2D/3D range trilateration initialization
    if nDist >= 3 then
        local ref = distObs[1]
        local zRef = pz
        local a11, a12, a22 = 0, 0, 0
        local b1, b2 = 0, 0
        local refR2 = max(0, ref.dist * ref.dist - (ref.tz - zRef) * (ref.tz - zRef))
        local refK = ref.tx * ref.tx + ref.ty * ref.ty - refR2
        for i = 2, nDist do
            local o = distObs[i]
            local ri2 = max(0, o.dist * o.dist - (o.tz - zRef) * (o.tz - zRef))
            local ax = 2 * (o.tx - ref.tx)
            local ay = 2 * (o.ty - ref.ty)
            local bi = (o.tx * o.tx + o.ty * o.ty - ri2) - refK
            local w = 1 / max(400, o.dist)
            local ww = w * w
            a11 = a11 + ww * ax * ax
            a12 = a12 + ww * ax * ay
            a22 = a22 + ww * ay * ay
            b1 = b1 + ww * ax * bi
            b2 = b2 + ww * ay * bi
        end
        local det = a11 * a22 - a12 * a12
        if abs(det) > 1e-9 then
            px = (a22 * b1 - a12 * b2) / det
            py = (-a12 * b1 + a11 * b2) / det
            hasInit = true
        end
        if nRay == 0 then mode = "range" end
    elseif nDist >= 1 and nRay >= 1 then
        -- Stage A2: Single/dual anchor range + ray back-projection
        local o = rayObs[1]
        if not (o.dist and o.dist > 0.5) then o = distObs[1] end
        if o.validScreen and not o.clamped and o.dist and o.dist > 0.5 and o.tanHalfH and o.tanHalfV then
            local fx, fy, fz, rx, ry, rz, ux, uy, uz = cameraBasis(yaw, pitch)
            local xr = o.u * o.tanHalfH
            local yr = o.v * o.tanHalfV
            local dx = fx + xr * rx + yr * ux
            local dy = fy + xr * ry + yr * uy
            local dz = fz + xr * rz + yr * uz
            local dn = sqrt(dx * dx + dy * dy + dz * dz)
            if dn > 1e-6 then
                local zoom = o.camZoom or 0
                local cx = o.tx - o.dist * (dx / dn)
                local cy = o.ty - o.dist * (dy / dn)
                local cz = o.tz - o.dist * (dz / dn)
                px = cx + zoom * fx
                py = cy + zoom * fy
                pz = cz + zoom * fz - EYE_HEIGHT
                hasInit = true
            end
        end
    else
        mode = "visual"
    end

    -- Stage A3: Auto-orient & refine (yaw, pitch) from screen rays
    -- Works even when GetPlayerFacing() == nil and priorYaw is 180 degrees opposite!
    if nRay >= 1 then
        local sumX, sumY, sumZ = 0, 0, 0
        for i = 1, nRay do
            local o = rayObs[i]
            local dx, dy, dz = o.tx - px, o.ty - py, o.tz - (pz + EYE_HEIGHT)
            local dn = sqrt(dx * dx + dy * dy + dz * dz)
            if dn > 1.0 then
                sumX = sumX + dx / dn
                sumY = sumY + dy / dn
                sumZ = sumZ + dz / dn
            end
        end
        local hn = sqrt(sumX * sumX + sumY * sumY)
        if hn > 1e-4 then
            local fx0, fy0, fz0 = cameraBasis(yaw, pitch)
            local inFront = 0
            for i = 1, nRay do
                local o = rayObs[i]
                if (o.tx - px) * fx0 + (o.ty - py) * fy0 + (o.tz - (pz + EYE_HEIGHT)) * fz0 > 1.0 then
                    inFront = inFront + 1
                end
            end
            if inFront < nRay then
                yaw = atan2(sumY, sumX)
                pitch = clamp(atan2(sumZ, hn), -1.35, 1.35)
            end
        end
    end
    if nRay >= 2 then
        for _ = 1, 6 do
            local H11, H12, H22 = 1e-4, 0, 1e-4
            local g1, g2 = 0, 0
            local fx, fy, fz, rx, ry, rz, ux, uy, uz = cameraBasis(yaw, pitch)
            local cp, sp = cos(pitch), sin(pitch)
            local cy, sy = cos(yaw), sin(yaw)
            local used = 0
            for i = 1, nRay do
                local o = rayObs[i]
                local zoom = o.camZoom or 0
                local cx = px - zoom * fx
                local cyc = py - zoom * fy
                local cz = pz + EYE_HEIGHT - zoom * fz
                local qx, qy, qz = o.tx - cx, o.ty - cyc, o.tz - cz
                local xc = qx * rx + qy * ry
                local yc = qx * ux + qy * uy + qz * uz
                local zc = qx * fx + qy * fy + qz * fz
                if zc > 1.0 then
                    used = used + 1
                    local fxf = 1 / o.tanHalfH
                    local fyf = 1 / o.tanHalfV
                    local up = fxf * (xc / zc)
                    local vp = fyf * (yc / zc)
                    local eu = up - o.u
                    local ev = vp - o.v
                    local dx_dyaw = -zoom * cp + (qx * cy + qy * sy)
                    local dy_dyaw = sp * xc
                    local dz_dyaw = -cp * xc
                    local dy_dpitch = zoom - zc
                    local dz_dpitch = yc
                    local du_dyaw = (fxf / zc) * (dx_dyaw - (xc / zc) * dz_dyaw)
                    local dv_dyaw = (fyf / zc) * (dy_dyaw - (yc / zc) * dz_dyaw)
                    local du_dpitch = (fxf / zc) * (-(xc / zc) * dz_dpitch)
                    local dv_dpitch = (fyf / zc) * (dy_dpitch - (yc / zc) * dz_dpitch)
                    local w = 1 / (1 + abs(eu) + abs(ev))
                    H11 = H11 + w * (du_dyaw * du_dyaw + dv_dyaw * dv_dyaw)
                    H12 = H12 + w * (du_dyaw * du_dpitch + dv_dyaw * dv_dpitch)
                    H22 = H22 + w * (du_dpitch * du_dpitch + dv_dpitch * dv_dpitch)
                    g1 = g1 + w * (du_dyaw * eu + dv_dyaw * ev)
                    g2 = g2 + w * (du_dpitch * eu + dv_dpitch * ev)
                end
            end
            if used < 1 then break end
            local det = H11 * H22 - H12 * H12
            if abs(det) < 1e-12 then break end
            local dyaw = clamp(-(H22 * g1 - H12 * g2) / det, -0.5, 0.5)
            local dpitch = clamp(-(-H12 * g1 + H11 * g2) / det, -0.4, 0.4)
            yaw = wrapAngle(yaw + dyaw)
            pitch = clamp(pitch + dpitch, -1.45, 1.45)
            if abs(dyaw) < 1e-4 and abs(dpitch) < 1e-4 then break end
        end
    end

    -- Stage B: Joint Damped Gauss-Newton / Levenberg-Marquardt
    local solveCam = (nRay >= 2)
    local solveFov = solveCam and (nDist == 0) and (nRay >= 5) and (cfg.solveFov == true)
    local dim = solveFov and 6 or (solveCam and 5 or 3)
    local fovScale = 1.0
    local sigmaD = 1.5
    local sigmaUV = 0.008
    local lambda = 1e-3

    local function evalCost(cpx, cpy, cpz, cyaw, cpitch, cfov)
        cfov = cfov or 1.0
        local invFov = 1.0 / cfov
        local cost = 0
        local sqDist, cDist = 0, 0
        local sqUV, cUV = 0, 0
        for i = 1, nDist do
            local o = distObs[i]
            local ddx, ddy, ddz = cpx - o.tx, cpy - o.ty, cpz - o.tz
            local dp = sqrt(ddx * ddx + ddy * ddy + ddz * ddz)
            local err = dp - o.dist
            local r = err / sigmaD
            local ar = abs(r)
            local hub = ar <= 3.0 and (0.5 * r * r) or (3.0 * (ar - 1.5))
            cost = cost + hub
            sqDist = sqDist + err * err
            cDist = cDist + 1
        end
        if solveCam then
            local fx, fy, fz, rx, ry, rz, ux, uy, uz = cameraBasis(cyaw, cpitch)
            for i = 1, nRay do
                local o = rayObs[i]
                local zoom = o.camZoom or 0
                local cx = cpx - zoom * fx
                local cyc = cpy - zoom * fy
                local cz = cpz + EYE_HEIGHT - zoom * fz
                local qx, qy, qz = o.tx - cx, o.ty - cyc, o.tz - cz
                local xc = qx * rx + qy * ry
                local yc = qx * ux + qy * uy + qz * uz
                local zc = qx * fx + qy * fy + qz * fz
                if zc > 1.0 then
                    local eu = (invFov / o.tanHalfH) * (xc / zc) - o.u
                    local ev = (invFov / o.tanHalfV) * (yc / zc) - o.v
                    local ru, rv = eu / sigmaUV, ev / sigmaUV
                    local aru, arv = abs(ru), abs(rv)
                    cost = cost + (aru <= 3.0 and 0.5 * ru * ru or 3.0 * (aru - 1.5))
                    cost = cost + (arv <= 3.0 and 0.5 * rv * rv or 3.0 * (arv - 1.5))
                    sqUV = sqUV + eu * eu + ev * ev
                    cUV = cUV + 1
                end
            end
        end
        -- Mild Z regularization toward priorZ (especially helpful when all anchors are near-horizontal)
        local zSigma = (nDist == 0) and 12.0 or 35.0
        local rz = (cpz - (cfg.priorZ or 0)) / zSigma
        cost = cost + 0.5 * rz * rz
        return cost, sqDist, cDist, sqUV, cUV
    end

    local curCost = evalCost(px, py, pz, yaw, pitch, fovScale)
    local maxIters = (nDist == 0) and 24 or 12
    local H, Hn, g, gn = lmScratch.H, lmScratch.Hn, lmScratch.g, lmScratch.gn
    local ju, jv = lmScratch.ju, lmScratch.jv
    local diagScale, stepBuf = lmScratch.diagScale, lmScratch.step
    local hasLastH = false
    for _ = 1, maxIters do
        for i = 1, dim do
            local hi = H[i]
            for j = 1, dim do hi[j] = 0 end
            g[i] = 0
        end

        -- Accumulate range residuals
        for i = 1, nDist do
            local o = distObs[i]
            local ddx, ddy, ddz = px - o.tx, py - o.ty, pz - o.tz
            local dp = sqrt(ddx * ddx + ddy * ddy + ddz * ddz)
            if dp > 1e-4 then
                local r = (dp - o.dist) / sigmaD
                local ar = abs(r)
                local w = (ar <= 3.0) and 1.0 or (3.0 / ar)
                local inv = 1 / (dp * sigmaD)
                local j1, j2, j3 = ddx * inv, ddy * inv, ddz * inv
                H[1][1] = H[1][1] + w * j1 * j1
                H[1][2] = H[1][2] + w * j1 * j2
                H[1][3] = H[1][3] + w * j1 * j3
                H[2][2] = H[2][2] + w * j2 * j2
                H[2][3] = H[2][3] + w * j2 * j3
                H[3][3] = H[3][3] + w * j3 * j3
                g[1] = g[1] + w * j1 * r
                g[2] = g[2] + w * j2 * r
                g[3] = g[3] + w * j3 * r
            end
        end

        -- Accumulate screen-ray residuals
        if solveCam then
            local invFov = 1.0 / fovScale
            local fx, fy, fz, rx, ry, rz, ux, uy, uz = cameraBasis(yaw, pitch)
            local cp, sp = cos(pitch), sin(pitch)
            local cy, sy = cos(yaw), sin(yaw)
            for i = 1, nRay do
                local o = rayObs[i]
                local zoom = o.camZoom or 0
                local cx = px - zoom * fx
                local cyc = py - zoom * fy
                local cz = pz + EYE_HEIGHT - zoom * fz
                local qx, qy, qz = o.tx - cx, o.ty - cyc, o.tz - cz
                local xc = qx * rx + qy * ry
                local yc = qx * ux + qy * uy + qz * uz
                local zc = qx * fx + qy * fy + qz * fz
                if zc > 1.0 then
                    local fxf = invFov / (o.tanHalfH * sigmaUV)
                    local fyf = invFov / (o.tanHalfV * sigmaUV)
                    local uFrac = xc / zc
                    local vFrac = yc / zc
                    local up = (invFov / o.tanHalfH) * uFrac
                    local vp = (invFov / o.tanHalfV) * vFrac
                    local ru = (up - o.u) / sigmaUV
                    local rv = (vp - o.v) / sigmaUV
                    local wu = abs(ru) <= 3.0 and 1.0 or (3.0 / abs(ru))
                    local wv = abs(rv) <= 3.0 and 1.0 or (3.0 / abs(rv))
                    local iz = 1 / zc

                    -- d(u)/d(px,py,pz,yaw,pitch[,logFov])
                    ju[1] = fxf * iz * (-rx + uFrac * fx)
                    ju[2] = fxf * iz * (-ry + uFrac * fy)
                    ju[3] = fxf * iz * (uFrac * fz)
                    local dx_dyaw = -zoom * cp + (qx * cy + qy * sy)
                    local dz_dyaw = -cp * xc
                    ju[4] = fxf * iz * (dx_dyaw - uFrac * dz_dyaw)
                    ju[5] = fxf * iz * (-uFrac * yc)

                    -- d(v)/d(px,py,pz,yaw,pitch[,logFov])
                    jv[1] = fyf * iz * (-ux + vFrac * fx)
                    jv[2] = fyf * iz * (-uy + vFrac * fy)
                    jv[3] = fyf * iz * (-uz + vFrac * fz)
                    local dy_dyaw = sp * xc
                    jv[4] = fyf * iz * (dy_dyaw - vFrac * dz_dyaw)
                    jv[5] = fyf * iz * ((zoom - zc) - vFrac * yc)

                    if solveFov then
                        ju[6] = -up / sigmaUV
                        jv[6] = -vp / sigmaUV
                    end

                    for a = 1, dim do
                        local ha = H[a]
                        local jua, jva = ju[a], jv[a]
                        g[a] = g[a] + wu * jua * ru + wv * jva * rv
                        for b = a, dim do
                            ha[b] = ha[b] + wu * jua * ju[b] + wv * jva * jv[b]
                        end
                    end
                end
            end
        end

        -- Z prior term
        local zSigma = (nDist == 0) and 12.0 or 35.0
        local izs = 1 / zSigma
        H[3][3] = H[3][3] + izs * izs
        g[3] = g[3] + (pz - (cfg.priorZ or 0)) * izs * izs

        -- Mirror symmetric upper triangle + Jacobi-preconditioned LM step
        -- Equalizes position (~1e-4) and orientation (~1e4) Hessian scales for sharp visual PnP convergence
        for a = 1, dim do
            local ha = H[a]
            for b = 1, a - 1 do ha[b] = H[b][a] end
            local d = ha[a]
            diagScale[a] = (d > 1e-12) and sqrt(d) or 1e-6
        end
        hasLastH = true
        for a = 1, dim do
            local ha, hna = H[a], Hn[a]
            local sa = diagScale[a]
            for b = 1, dim do
                hna[b] = ha[b] / (sa * diagScale[b])
            end
            hna[a] = hna[a] + lambda + 1e-9
            gn[a] = -g[a] / sa
        end

        local rawStep = solveLinear(Hn, gn, dim, lmScratch.x)
        local step = nil
        if rawStep then
            step = stepBuf
            for a = 1, dim do step[a] = rawStep[a] / diagScale[a] end
        end
        if not step then
            lambda = lambda * 10
        else
            local npx = px + clamp(step[1], -500, 500)
            local npy = py + clamp(step[2], -500, 500)
            local npz = pz + clamp(step[3], -120, 120)
            local nyaw = solveCam and wrapAngle(yaw + clamp(step[4], -0.4, 0.4)) or yaw
            local npitch = solveCam and clamp(pitch + clamp(step[5], -0.35, 0.35), -1.45, 1.45) or pitch
            local nfov = solveFov and clamp(fovScale * math.exp(clamp(step[6], -0.25, 0.25)), 0.35, 2.40) or fovScale
            local nextCost = evalCost(npx, npy, npz, nyaw, npitch, nfov)
            if nextCost < curCost then
                local moveSq = (npx - px) ^ 2 + (npy - py) ^ 2 + (npz - pz) ^ 2
                px, py, pz, yaw, pitch, fovScale = npx, npy, npz, nyaw, npitch, nfov
                curCost = nextCost
                lambda = max(1e-5, lambda * 0.3)
                if moveSq < 1e-4 and (not solveCam or (abs(step[4]) < 1e-4 and abs(step[5]) < 1e-4))
                    and (not solveFov or abs(step[6]) < 1e-4) then
                    break
                end
            else
                lambda = min(1e6, lambda * 5.0)
            end
        end
    end

    -- Final residual diagnostics
    local _, sqDist, cDist, sqUV, cUV = evalCost(px, py, pz, yaw, pitch, fovScale)
    local rmsDist = cDist > 0 and sqrt(sqDist / cDist) or nil
    local rmsUV = cUV > 0 and sqrt(sqUV / cUV) or nil

    -- Reject physically inconsistent solutions
    if rmsDist and rmsDist > 18.0 and (not rmsUV or rmsUV > 0.04) then
        return nil
    end
    if not rmsDist and rmsUV and rmsUV > 0.016 then
        return nil
    end

    if nDist >= 3 and nRay >= 2 then
        mode = "joint"
    elseif nDist >= 3 then
        mode = "range"
    elseif nDist >= 1 and nRay >= 1 then
        mode = "hybrid"
    else
        mode = "visual"
    end

    -- Compute exact Cramer-Rao / GDOP position uncertainty from converged normal matrix H
    local sigmaXY, sigmaZ, gdop = nil, nil, 1.0
    if hasLastH then
        local Hcov = lmScratch.Hcov
        for a = 1, dim do
            local ha, hca = H[a], Hcov[a]
            for b = 1, dim do hca[b] = ha[b] end
            hca[a] = hca[a] + 1e-6
        end
        local covDiag = lmScratch.covDiag
        local rhs = lmScratch.rhs
        for k = 1, 3 do
            for a = 1, dim do rhs[a] = (a == k) and 1.0 or 0.0 end
            local col = solveLinear(Hcov, rhs, dim, lmScratch.x)
            covDiag[k] = (col and col[k] and col[k] > 0) and col[k] or nil
        end
        if covDiag[1] and covDiag[2] then
            local empScale
            if rmsDist then
                empScale = max(0.75, rmsDist) / sigmaD
            else
                empScale = max(0.0012, rmsUV or 0.003) / sigmaUV
            end
            local rawXY = sqrt(covDiag[1] + covDiag[2])
            sigmaXY = clamp(rawXY * empScale, 1.5, 45.0)
            sigmaZ = covDiag[3] and clamp(sqrt(covDiag[3]) * empScale, 2.0, 45.0) or 12.0
            gdop = clamp(rawXY / 4.0, 0.7, 4.5)
        end
    end

    -- Stage C: Convert world (px, py, pz) -> scene (sx, sy, sz) & 3D CASC walkable containment
    local FH = ns.FloorHeights
    local sx, sy, sz = -px, -py, pz
    local page, u, v, r3reg = nil, nil, nil, nil
    local floorSnapped, floorErr, clampDist = false, 999, 0
    if FH and cfg.key and FH.Has(cfg.key) then
        sx, sy, sz = FH.WorldToScene(cfg.key, px, py, pz)
        if not FH.IsInBounds(cfg.key, sx, sy, sz, 90) then
            return nil
        end
        local rawSz = sz
        local snapPg = nil
        if FH.ClampToWalkable then
            local maxClamp = (mode == "visual") and 28.0 or 24.0
            local csx, csy, csz, cpg, cfound, cdist = FH.ClampToWalkable(
                cfg.key, sx, sy, sz, cfg.prevZ, cfg.prevPage, cfg.subzonePage, maxClamp
            )
            if cfound then
                sx, sy, sz = csx, csy, csz
                snapPg = cpg
                floorSnapped = true
                floorErr = abs(sz - rawSz)
                clampDist = cdist or 0
                px, py, pz = FH.SceneToWorld(cfg.key, sx, sy, sz)
            elseif mode == "visual" then
                -- Never accept a pure-visual fix that lands far outside walkable CASC floor geometry!
                return nil
            else
                local snapZ, fpg, found, dz = FH.Snap(cfg.key, sx, sy, sz, cfg.prevZ, cfg.prevPage, cfg.subzonePage)
                if found then
                    sz = snapZ
                    snapPg = fpg
                    floorSnapped = true
                    floorErr = dz
                    local _, _, wzSnapped = FH.SceneToWorld(cfg.key, sx, sy, sz)
                    pz = wzSnapped
                end
            end
        else
            local snapZ, fpg, found, dz = FH.Snap(cfg.key, sx, sy, sz, cfg.prevZ, cfg.prevPage, cfg.subzonePage)
            if found then
                sz = snapZ
                snapPg = fpg
                floorSnapped = true
                floorErr = dz
                local _, _, wzSnapped = FH.SceneToWorld(cfg.key, sx, sy, sz)
                pz = wzSnapped
            elseif mode == "visual" then
                return nil
            end
        end
        page, u, v, r3reg = FH.SceneToPage(cfg.key, sx, sy, sz, snapPg)
    end

    -- Estimate confidence & uncertainty radius (incorporating GDOP & wall clamping)
    local anchorsUsed = max(cDist, cUV)
    local radYd
    if mode == "joint" then
        radYd = clamp(3.0 + (rmsDist or 0) * 0.6 + (floorSnapped and 0 or 3.5) + clampDist * 0.15, 3.0, 14.0)
    elseif mode == "range" then
        radYd = clamp(3.5 + (rmsDist or 0) * 0.8 + (floorSnapped and 0 or 5.0) + clampDist * 0.15, 3.5, 16.0)
    elseif mode == "hybrid" then
        radYd = clamp(5.0 + (rmsDist or 0) * 0.9 + (rmsUV or 0) * 200 + clampDist * 0.20, 5.0, 20.0)
    else
        local gTerm = sigmaXY and min(6.0, max(0, (sigmaXY - 4.0) * 0.35)) or 0
        radYd = clamp(6.0 + (rmsUV or 0) * 300 + gTerm + clampDist * 0.20 + (floorSnapped and 0 or 6.0), 6.0, 24.0)
    end
    local conf = clamp(0.96 - (radYd - 3.0) * 0.015, 0.72, 0.98)

    return {
        wx = px, wy = py, wz = pz,
        sx = sx, sy = sy, sz = sz,
        yaw = yaw, pitch = pitch,
        tanHalfV = (nRay >= 1 and rayObs[1].tanHalfV) and (rayObs[1].tanHalfV * fovScale) or nil,
        fovScale = fovScale,
        page = page, u = u, v = v, r3reg = r3reg,
        floorSnapped = floorSnapped, floorErr = floorErr,
        clampDist = clampDist,
        sigmaXY = sigmaXY, sigmaZ = sigmaZ, gdop = gdop,
        mode = mode,
        anchorsUsed = anchorsUsed,
        rmsDist = rmsDist,
        rmsUV = rmsUV,
        rmsErr = rmsDist or (rmsUV and rmsUV * 100) or 0,
        radiusYd = radYd,
        conf = conf,
    }
end

--===========================================================================
-- Leave-One-Out RANSAC Outlier Rejection Wrapper (pure math, unit-testable)
-- Ejects a single corrupt/stale star when residual is elevated or full fit fails.
--===========================================================================
local function evalStarResidual(sol, o)
    local score = 0
    if o.dist and o.dist > 0.5 then
        local dx, dy, dz = sol.wx - o.tx, sol.wy - o.ty, sol.wz - o.tz
        local err = (sqrt(dx * dx + dy * dy + dz * dz) - o.dist) / 1.5
        score = score + err * err
    end
    if o.validScreen and not o.clamped and o.u and o.v and o.tanHalfH and o.tanHalfV then
        local fx, fy, fz, rx, ry, rz, ux, uy, uz = cameraBasis(sol.yaw or 0, sol.pitch or -0.25)
        local zoom = o.camZoom or 0
        local cx = sol.wx - zoom * fx
        local cyc = sol.wy - zoom * fy
        local cz = sol.wz + EYE_HEIGHT - zoom * fz
        local qx, qy, qz = o.tx - cx, o.ty - cyc, o.tz - cz
        local zc = qx * fx + qy * fy + qz * fz
        if zc > 1.0 then
            local invFov = 1.0 / (sol.fovScale or 1.0)
            local eu = (invFov / o.tanHalfH) * ((qx * rx + qy * ry) / zc) - o.u
            local ev = (invFov / o.tanHalfV) * ((qx * ux + qy * uy + qz * uz) / zc) - o.v
            score = score + (eu * eu + ev * ev) / (0.008 * 0.008)
        else
            score = score + 1e6
        end
    end
    return score
end

local function cmpRankedErrDesc(a, b)
    return a.err > b.err
end

function GPS.SolveRobust(obsList, cfg)
    local sol = GPS.SolveObservations(obsList, cfg)
    local n = type(obsList) == "table" and #obsList or 0
    local wantRansac = (not sol and n >= 5 and n <= 12)
        or (sol and sol.mode == "visual" and n >= 6 and (sol.rmsUV or 0) > 0.0010)
        or (sol and sol.rmsDist and n >= 5 and sol.rmsDist > 3.5)
    if not wantRansac then return sol end

    local dropIdx = {}
    if sol then
        -- Rank observations by reprojection error at full solution; test dropping top-2 worst stars
        local ranked = {}
        for i = 1, n do
            ranked[i] = { idx = i, err = evalStarResidual(sol, obsList[i]) }
        end
        table_sort(ranked, cmpRankedErrDesc)
        dropIdx[1] = ranked[1] and ranked[1].idx
        if ranked[2] and ranked[2].err > 0.25 then dropIdx[2] = ranked[2].idx end
    else
        for i = 1, n do dropIdx[i] = i end
    end

    local best = sol
    local bestDropped = false
    for k = 1, #dropIdx do
        local skip = dropIdx[k]
        local sub = {}
        for i = 1, n do
            if i ~= skip then sub[#sub + 1] = obsList[i] end
        end
        local cand = GPS.SolveObservations(sub, cfg)
        if cand then
            local accept = false
            if not best then
                accept = true
            elseif cand.floorSnapped and not best.floorSnapped then
                accept = true
            elseif cand.floorSnapped == best.floorSnapped then
                if cand.rmsUV and best.rmsUV and not cand.rmsDist then
                    accept = cand.rmsUV < best.rmsUV * 0.72
                elseif cand.rmsDist and best.rmsDist then
                    accept = cand.rmsDist < best.rmsDist * 0.65
                end
            end
            if accept then
                best = cand
                bestDropped = true
            end
        end
    end
    if best and bestDropped then
        best.ransacDropped = true
    end
    return best
end

--===========================================================================
-- Steep-Pitch Top-Edge Clamped Bearing Triangulation Solver (mode="clamped2d")
-- When camera pitch < -30 deg, SuperTrackedFrame radially clamps front-cone
-- beacons to the top screen border (v > 0.85, |u| < 0.92). Because FOV tanV
-- cancels identically from u/v = (xc/aspect)/yc, 6+ top-edge beacons + FloorHeights
-- Z solve exact (wx, wy, yaw, pitch) with ~0.006 deg RMS and ZERO FOV calibration!
-- Zero-allocation scratch tables eliminate Lua 5.1 GC hitches while moving.
--===========================================================================
local cScratch = {
    r0 = {}, r1 = {}, r2 = {}, r3 = {}, r4 = {},
    H = { { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
    Hd = { { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
    JTJ = { { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, { 0, 0, 0, 0 } },
    M = { { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0 } },
    g = { 0, 0, 0, 0 },
    jv = { 0, 0, 0, 0 },
    step = { 0, 0, 0, 0 },
    rhs1 = { 1, 0, 0, 0 },
    rhs2 = { 0, 1, 0, 0 },
    col1 = { 0, 0, 0, 0 },
    col2 = { 0, 0, 0, 0 },
}

local function solveLinear4(A, b, out)
    local M = cScratch.M
    for i = 1, 4 do
        local mi, ai = M[i], A[i]
        mi[1], mi[2], mi[3], mi[4], mi[5] = ai[1], ai[2], ai[3], ai[4], b[i]
    end
    for col = 1, 4 do
        local pivRow, pivVal = col, abs(M[col][col])
        for r = col + 1, 4 do
            local v = abs(M[r][col])
            if v > pivVal then pivRow, pivVal = r, v end
        end
        if pivVal < 1e-12 then return nil end
        if pivRow ~= col then
            M[col], M[pivRow] = M[pivRow], M[col]
        end
        local mcol = M[col]
        local diag = mcol[col]
        for r = col + 1, 4 do
            local mr = M[r]
            local f = mr[col] / diag
            if f ~= 0 then
                for c = col + 1, 5 do
                    mr[c] = mr[c] - f * mcol[c]
                end
            end
        end
    end
    for i = 4, 1, -1 do
        local mi = M[i]
        local s = mi[5]
        for j = i + 1, 4 do
            s = s - mi[j] * out[j]
        end
        if abs(mi[i]) < 1e-12 then return nil end
        out[i] = s / mi[i]
    end
    return out
end

local function solveClamped2DCore(stars, cfg)
    local n = #stars
    if n < 6 then return nil, nil end
    local aspect = stars[1].aspect or REF_ASPECT
    if not aspect or aspect < 0.4 or aspect > 6.0 then aspect = REF_ASPECT end
    local zoom = stars[1].camZoom or 0

    local wx = cfg.priorX or 0
    local wy = cfg.priorY or 0
    local wz = cfg.priorZ or 0
    local yaw = cfg.priorYaw or 0
    local pitch = cfg.priorPitch or -0.65
    if pitch > -0.18 then pitch = -0.60 end
    if pitch < -1.45 then pitch = -1.20 end

    local FH = ns.FloorHeights
    local key = cfg.key
    local hasFH = key and FH and FH.Has and FH.Has(key)

    local r0Buf, r1Buf, r2Buf, r3Buf, r4Buf = cScratch.r0, cScratch.r1, cScratch.r2, cScratch.r3, cScratch.r4
    local H, Hd, JTJ = cScratch.H, cScratch.Hd, cScratch.JTJ
    local g, jv, stepBuf = cScratch.g, cScratch.jv, cScratch.step

    local function evalRes(x, y, z, yw, pt, outBuf)
        local cp, sp = cos(pt), sin(pt)
        local cy, sy = cos(yw), sin(yw)
        local fx, fy, fz = cp * cy, cp * sy, sp
        local rx, ry = sy, -cy
        local ux, uy, uz = -sp * cy, -sp * sy, cp
        local cx = x - zoom * fx
        local cyc = y - zoom * fy
        local cz = z + EYE_HEIGHT - zoom * fz
        local sumSq = 0
        for i = 1, n do
            local s = stars[i]
            local qx, qy, qz = s.tx - cx, s.ty - cyc, s.tz - cz
            local zc = qx * fx + qy * fy + qz * fz
            if zc <= 5.0 then return nil end
            local xc = qx * rx + qy * ry
            local yc = qx * ux + qy * uy + qz * uz
            if yc <= 1.0 then return nil end
            local angP = atan2(xc / aspect, yc)
            local d = wrapAngle(angP - s.angM)
            if outBuf then outBuf[i] = d end
            sumSq = sumSq + d * d
        end
        return outBuf or true, sumSq
    end

    -- Stage 0: Warm-up (yaw, pitch) at prior position so a 150-300 yd prior offset never diverges
    local lam = 1e-2
    for _ = 1, 8 do
        local r0, c0 = evalRes(wx, wy, wz, yaw, pitch, r0Buf)
        if not r0 then return nil, nil end
        local ry1 = evalRes(wx, wy, wz, yaw + 1e-4, pitch, r1Buf)
        local rp1 = evalRes(wx, wy, wz, yaw, pitch + 1e-4, r2Buf)
        if not ry1 or not rp1 then break end
        local h11, h12, h22, g1, g2 = lam, 0, lam, 0, 0
        for i = 1, n do
            local jy = (ry1[i] - r0[i]) * 1e4
            local jp = (rp1[i] - r0[i]) * 1e4
            h11 = h11 + jy * jy
            h12 = h12 + jy * jp
            h22 = h22 + jp * jp
            g1 = g1 - jy * r0[i]
            g2 = g2 - jp * r0[i]
        end
        local det = h11 * h22 - h12 * h12
        if abs(det) < 1e-12 then break end
        local dy = clamp((h22 * g1 - h12 * g2) / det, -0.35, 0.35)
        local dp = clamp((h11 * g2 - h12 * g1) / det, -0.25, 0.25)
        local ny = wrapAngle(yaw + dy)
        local np = clamp(pitch + dp, -1.45, -0.10)
        local _, c1 = evalRes(wx, wy, wz, ny, np, nil)
        if c1 and c1 < c0 then
            yaw, pitch = ny, np
            lam = max(1e-6, lam * 0.5)
            if abs(dy) < 1e-4 and abs(dp) < 1e-4 then break end
        else
            lam = min(1e3, lam * 4.0)
        end
    end

    -- Stage 1 (+ Stage 2 floor-Z refinement): Joint 4-DOF damped Gauss-Newton [wx, wy, yaw, pitch]
    local hasJTJ = false
    local function run4Dof(maxIters)
        local dLam = 1e-2
        for _ = 1, maxIters do
            local r0, c0 = evalRes(wx, wy, wz, yaw, pitch, r0Buf)
            if not r0 then return false end
            local rx1 = evalRes(wx + 0.5, wy, wz, yaw, pitch, r1Buf)
            local ry1 = evalRes(wx, wy + 0.5, wz, yaw, pitch, r2Buf)
            local rw1 = evalRes(wx, wy, wz, yaw + 1e-4, pitch, r3Buf)
            local rp1 = evalRes(wx, wy, wz, yaw, pitch + 1e-4, r4Buf)
            if not (rx1 and ry1 and rw1 and rp1) then break end
            for a = 1, 4 do
                g[a] = 0
                local ha = H[a]
                ha[1], ha[2], ha[3], ha[4] = 0, 0, 0, 0
            end
            for i = 1, n do
                local r0i = r0[i]
                jv[1] = (rx1[i] - r0i) * 2.0
                jv[2] = (ry1[i] - r0i) * 2.0
                jv[3] = (rw1[i] - r0i) * 1e4
                jv[4] = (rp1[i] - r0i) * 1e4
                for a = 1, 4 do
                    local jva = jv[a]
                    g[a] = g[a] - jva * r0i
                    local ha = H[a]
                    ha[1] = ha[1] + jva * jv[1]
                    ha[2] = ha[2] + jva * jv[2]
                    ha[3] = ha[3] + jva * jv[3]
                    ha[4] = ha[4] + jva * jv[4]
                end
            end
            for a = 1, 4 do
                local ha, ja, hda = H[a], JTJ[a], Hd[a]
                ja[1], ja[2], ja[3], ja[4] = ha[1], ha[2], ha[3], ha[4]
                hda[1], hda[2], hda[3], hda[4] = ha[1], ha[2], ha[3], ha[4]
            end
            hasJTJ = true
            Hd[1][1] = Hd[1][1] + dLam * 1e-4 + 1e-8
            Hd[2][2] = Hd[2][2] + dLam * 1e-4 + 1e-8
            Hd[3][3] = Hd[3][3] + dLam
            Hd[4][4] = Hd[4][4] + dLam
            local step = solveLinear4(Hd, g, stepBuf)
            if not step then
                dLam = min(1e4, dLam * 5.0)
            else
                local nx = wx + clamp(step[1], -120.0, 120.0)
                local ny = wy + clamp(step[2], -120.0, 120.0)
                local nyw = wrapAngle(yaw + clamp(step[3], -0.25, 0.25))
                local npt = clamp(pitch + clamp(step[4], -0.20, 0.20), -1.45, -0.08)
                local _, c1 = evalRes(nx, ny, wz, nyw, npt, nil)
                if c1 and c1 < c0 then
                    wx, wy, yaw, pitch = nx, ny, nyw, npt
                    dLam = max(1e-6, dLam * 0.5)
                    if (step[1] * step[1] + step[2] * step[2]) < 1e-3 and abs(step[3]) < 1e-5 then
                        break
                    end
                else
                    dLam = min(1e4, dLam * 5.0)
                end
            end
        end
        return true
    end

    if not run4Dof(14) then return nil, nil end

    -- Capture rough residual vector for fast O(n) LOO outlier identification if quality gates reject
    local function copyRoughRes()
        local _, _ = evalRes(wx, wy, wz, yaw, pitch, r0Buf)
        local out = {}
        for i = 1, n do out[i] = r0Buf[i] or 0 end
        return out
    end

    -- Refine floor Z at solved (wx, wy) and re-polish 4-DOF if Z shifted meaningfully
    local sx, sy, sz = -wx, -wy, wz
    local page, u, v, r3reg = nil, nil, nil, nil
    local floorSnapped, clampDist = false, 0
    if hasFH then
        local fd = FH.Get(key)
        sx, sy, sz = FH.WorldToScene(key, wx, wy, wz)
        if fd and fd.bbox then
            local b = fd.bbox
            if sx < b[1] - 90 or sx > b[4] + 90 or sy < b[2] - 90 or sy > b[5] + 90 then
                return nil, copyRoughRes()
            end
        end
        if FH.ClampToWalkable then
            local csx, csy, csz, cpg, ok, cdist = FH.ClampToWalkable(key, sx, sy, sz, cfg.prevZ, cfg.prevPage, cfg.subzonePage, 32.0)
            if ok then
                local _, _, newWz = FH.SceneToWorld(key, csx, csy, csz)
                if abs(newWz - wz) > 1.5 then
                    wz = newWz
                    run4Dof(6)
                    sx, sy, sz = FH.WorldToScene(key, wx, wy, wz)
                    csx, csy, csz, cpg, ok, cdist = FH.ClampToWalkable(key, sx, sy, sz, cfg.prevZ, cfg.prevPage, cfg.subzonePage, 32.0)
                end
                if ok then
                    sx, sy, sz, clampDist = csx, csy, csz, cdist or 0
                    wx, wy, wz = FH.SceneToWorld(key, sx, sy, sz)
                    floorSnapped = true
                    page, u, v, r3reg = FH.SceneToPage(key, sx, sy, sz, cpg)
                end
            end
        else
            local snapZ, snapPg, found = FH.Snap(key, sx, sy, sz, cfg.prevZ, cfg.prevPage, cfg.subzonePage)
            if found then
                sz = snapZ
                local _, _, newWz = FH.SceneToWorld(key, sx, sy, sz)
                wz = newWz
                floorSnapped = true
                page, u, v, r3reg = FH.SceneToPage(key, sx, sy, sz, snapPg)
            end
        end
        if not floorSnapped then return nil, copyRoughRes() end
    end

    local rFin, cFin = evalRes(wx, wy, wz, yaw, pitch, r0Buf)
    if not rFin then return nil, nil end
    local rmsRad = sqrt(cFin / n)
    local rmsDeg = rmsRad * (180 / math.pi)
    if rmsDeg > 0.09 then
        local out = {}
        for i = 1, n do out[i] = rFin[i] or 0 end
        return nil, out
    end

    -- Compute XY GDOP uncertainty from converged 4x4 normal matrix (J^T J)^-1
    local sigmaXY = 14.0
    if hasJTJ then
        for a = 1, 4 do
            local ja, hda = JTJ[a], Hd[a]
            hda[1], hda[2], hda[3], hda[4] = ja[1], ja[2], ja[3], ja[4]
            hda[a] = hda[a] + 1e-9
        end
        local c1 = solveLinear4(Hd, cScratch.rhs1, cScratch.col1)
        local c2 = solveLinear4(Hd, cScratch.rhs2, cScratch.col2)
        if c1 and c2 and c1[1] > 0 and c2[2] > 0 then
            local angSig = max(0.0005, sqrt(cFin / max(1, n - 4)))
            sigmaXY = angSig * sqrt(c1[1] + c2[2])
        end
    end
    if sigmaXY > 18.0 then
        local out = {}
        for i = 1, n do out[i] = rFin[i] or 0 end
        return nil, out
    end

    local resCopy = {}
    for i = 1, n do resCopy[i] = rFin[i] or 0 end
    local radYd = clamp(5.0 + sigmaXY * 0.70 + clampDist * 0.20, 5.0, 22.0)
    local conf = clamp(0.92 - (radYd - 5.0) * 0.012, 0.72, 0.93)
    return {
        wx = wx, wy = wy, wz = wz,
        sx = sx, sy = sy, sz = sz,
        yaw = yaw, pitch = pitch,
        page = page, u = u, v = v, r3reg = r3reg,
        floorSnapped = floorSnapped,
        clampDist = clampDist,
        sigmaXY = sigmaXY,
        sigmaZ = 4.0,
        mode = "clamped2d",
        anchorsUsed = n,
        rmsDeg = rmsDeg,
        rmsUV = rmsRad,
        rmsErr = rmsDeg * 10.0,
        radiusYd = radYd,
        conf = conf,
        _res = resCopy,
    }, resCopy
end

local function cmpStarU(a, b)
    return a.u < b.u
end

function GPS.SolveClamped2D(clampedList, cfg)
    if type(clampedList) ~= "table" or #clampedList < 6 then return nil end
    cfg = cfg or {}
    -- Filter strictly to top-edge interior beacons (v > 0.85, |u| < 0.92 -> immune to corner rounding)
    local stars = {}
    local minU, maxU = 1e9, -1e9
    local minD, maxD = 1e18, 0
    local rx0, ry0 = cfg.priorX or 0, cfg.priorY or 0
    for i = 1, #clampedList do
        local o = clampedList[i]
        if o and o.tx and o.ty and o.tz and o.u and o.v and o.v > 0.85 and abs(o.u) < 0.92 then
            local d = sqrt((o.tx - rx0) ^ 2 + (o.ty - ry0) ^ 2)
            if d >= 180 then
                stars[#stars + 1] = {
                    tx = o.tx, ty = o.ty, tz = o.tz,
                    u = o.u, v = o.v, d = d,
                    angM = atan2(o.u, o.v),
                    aspect = o.aspect or cfg.aspect or REF_ASPECT,
                    camZoom = o.camZoom or 0,
                }
                if o.u < minU then minU = o.u end
                if o.u > maxU then maxU = o.u end
                if d < minD then minD = d end
                if d > maxD then maxD = d end
            end
        end
    end
    if #stars < 6 then return nil end
    if (maxU - minU) < 0.22 or (minD > 0 and (maxD / minD) < 2.0) then return nil end

    -- Cap to <= 10 best-spread stars (extremes in u & distance + evenly spaced) to keep CPU O(1)
    if #stars > 10 then
        table_sort(stars, cmpStarU)
        local picked, used = {}, {}
        local function pickIdx(idx)
            if idx and stars[idx] and not used[idx] then
                used[idx] = true
                picked[#picked + 1] = stars[idx]
            end
        end
        pickIdx(1)
        pickIdx(#stars)
        local nearI, farI = 1, 1
        for i = 2, #stars do
            if stars[i].d < stars[nearI].d then nearI = i end
            if stars[i].d > stars[farI].d then farI = i end
        end
        pickIdx(nearI)
        pickIdx(farI)
        local step = (#stars - 1) / 7
        for k = 1, 7 do
            if #picked >= 10 then break end
            pickIdx(max(1, min(#stars, floor(1 + k * step + 0.5))))
        end
        for i = 1, #stars do
            if #picked >= 10 then break end
            pickIdx(i)
        end
        stars = picked
    end

    local sol, roughRes = solveClamped2DCore(stars, cfg)
    -- Fast residual-ranked Leave-One-Out outlier rejection: AT MOST 2 extra solves (never N-way loop!)
    if (#stars >= 7) and ((not sol) or (sol.rmsDeg or 0) > 0.05) then
        local dropIdx = {}
        local resVec = (sol and sol._res) or roughRes
        if resVec then
            local w1, e1, w2, e2 = nil, -1, nil, -1
            for i = 1, #stars do
                local ae = abs(resVec[i] or 0)
                if ae > e1 then
                    w2, e2 = w1, e1
                    w1, e1 = i, ae
                elseif ae > e2 then
                    w2, e2 = i, ae
                end
            end
            if w1 then dropIdx[1] = w1 end
            if (not sol) and w2 and e2 > 0.001 then dropIdx[2] = w2 end
        end
        for k = 1, #dropIdx do
            local skip = dropIdx[k]
            local sub = {}
            for i = 1, #stars do
                if i ~= skip then sub[#sub + 1] = stars[i] end
            end
            local cand = solveClamped2DCore(sub, cfg)
            if cand and ((not sol) or (cand.rmsDeg < sol.rmsDeg * 0.65 and cand.sigmaXY <= (sol.sigmaXY or 99) * 1.25)) then
                sol = cand
                sol.ransacDropped = true
                if (sol.rmsDeg or 99) <= 0.04 then break end
            end
        end
    end
    if sol then sol._res = nil end
    return sol
end

--===========================================================================
-- Runtime SuperTrack Coexistence & Adaptive Constellation Sweeper
--===========================================================================
state = {
    active = false,
    locked = false,
    yielded = false,
    yieldReason = nil,
    apiBlocked = false,
    apiBlockedPermanent = false,
    apiBlockCount = 0,
    apiBlockReason = nil,
    apiRetryAt = 0,
    armFailCount = 0,
    secretReadCount = 0,
    pinIgnoredCount = 0,
    combatSuperTrackBlocked = false,
    dungeonKey = nil,
    savedTrack = nil,
    savedFrameAlpha = nil,
    internalDepth = 0,
    armedNode = nil,
    prevArmedId = nil,
    armedAt = 0,
    armedTick = 0,
    sweepList = {},
    sweepIdx = 0,
    sweepExploratory = false,
    reacquiring = false,
    visAz = nil,
    visAzAt = 0,
    clampedYaw = nil,
    clampedYawAt = 0,
    clampedObs = {},
    clampedPosObs = {},
    lastPosNodeUV = {},
    lastCamTurnAt = 0,
    lastSolveAt = 0,
    lastClampedSolveAt = 0,
    lastCalTryAt = 0,
    clampedStreak = 0,
    rejected = {},
    failCounts = {},
    goodNodes = {},
    clampedAt = {},
    unclampedAt = {},
    lastNodeUV = {},
    probeTicks = 0,
    obs = {},
    lastReadNodeId = nil,
    lastReadDist = nil,
    lastReadU = nil,
    lastReadV = nil,
    lastValidScreen = nil,
    lastClamped = nil,
    staleSkips = 0,
    hasDistanceApi = false,
    hasScreenApi = false,
    calTanV = nil,
    calSig = nil,
    calSamples = 0,
    lastRmsUV = nil,
    lastKnownRunSpd = 7.0,
    -- Dead-reckoning running integral (world meters)
    drX = 0, drY = 0, drAt = 0,
    -- 3D Extended Kalman Filter (EKF) covariance & ZUPT stationary state
    kfVarXY = 64.0,
    kfVarZ = 36.0,
    stillSec = 0,
    lastClampDist = 0,
    lastSigmaXY = nil,
    -- Filtered state
    wx = nil, wy = nil, wz = nil,
    sx = nil, sy = nil, sz = nil,
    yaw = nil, pitch = -0.25,
    page = nil, u = nil, v = nil, r3reg = nil,
    heading = nil,
    floorSnapped = false,
    solveMode = nil,
    anchorsUsed = 0,
    rmsErr = 0,
    radiusYd = 8,
    conf = 0,
    lastFixAt = 0,
    seedAt = 0,
    pendingJump = nil,
    wingProbe = nil,
    probing = false,
    forceVisible = false, -- test hook
}

local driverFrame, eventFrame

-- Whether GPS works is decided by what the game really answers, not by its version. pcall does not stop
-- the popup of a blocked call, so a game build that once blocked our navigation call is remembered and
-- not asked again; the next build gets a new try.
local function buildName()
    if type(GetBuildInfo) ~= "function" then return nil end
    local ok, version, build = pcall(GetBuildInfo)
    return ok and version and (tostring(version) .. "." .. tostring(build)) or nil
end

local function navigationReserved()
    local blocked = ns.db and ns.db.gpsBlockedBuild
    return blocked ~= nil and blocked == buildName()
end

local function apiAvailable()
    if navigationReserved() then return false end
    if type(C_SuperTrack) ~= "table" or type(C_Navigation) ~= "table" then return false end
    if type(C_SuperTrack.SetSuperTrackedMapPin) ~= "function" then return false end
    if type(C_Navigation.GetDistance) ~= "function" and type(C_Navigation.GetFrame) ~= "function" then
        return false
    end
    return true
end

local function isAnyMapVisible()
    if state.forceVisible then return true end
    local mf = (ns.GetMapFrame and ns.GetMapFrame()) or (ns.DungeonRouteWindow and ns.DungeonRouteWindow.frame)
    if mf and mf.IsShown and mf:IsShown() then return true end
    local ff = (ns.GetFieldMapFrame and ns.GetFieldMapFrame()) or ns.FieldMapFrame
    if ff and ff.IsShown and ff:IsShown() then return true end
    return false
end

local function getSuperTrackFrame()
    if navigationReserved() then return nil end
    local f = rawget(_G, "SuperTrackedFrame")
    if type(f) == "table" and type(f.SetAlpha) == "function" then return f end
    if C_Navigation and type(C_Navigation.GetFrame) == "function" then
        local ok, nf = pcall(C_Navigation.GetFrame)
        if ok and type(nf) == "table" and type(nf.SetAlpha) == "function" then return nf end
    end
    return nil
end

local function isCombatLocked()
    return type(InCombatLockdown) == "function" and safeBool(InCombatLockdown) == true
end

local function isSuperTrackCombatBlocked()
    return state.combatSuperTrackBlocked == true and isCombatLocked()
end

local function markApiBlocked(now, reason)
    state.apiBlocked = true
    state.apiBlockReason = reason or "api_blocked"
    state.apiBlockCount = (state.apiBlockCount or 0) + 1
    -- The game shows a popup for a blocked call: never try that a second time.
    if reason == "action_blocked" then state.apiBlockCount = 2 end
    if state.apiBlockCount >= 2 then
        -- 2nd consecutive block: from now on the map counts as without GPS. A blocked call is not tried again
        -- here; missing values are looked for quietly once a minute, so GPS comes back by itself.
        state.apiBlockedPermanent = true
        state.apiRetryAt = reason == "action_blocked" and huge or (now or safeNow()) + API_QUIET_RETRY_SEC
    else
        state.apiRetryAt = (now or safeNow()) + API_RETRY_SEC
    end
    GPS.Deactivate(false)
    if ns.PlayerLocation and ns.PlayerLocation.OnGPSStateChanged then
        ns.PlayerLocation.OnGPSStateChanged()
    end
end

local function suppressVisualFrame()
    if isSuperTrackCombatBlocked() then return end
    local f = getSuperTrackFrame()
    if not f then return end
    if state.savedFrameAlpha == nil then
        local a = f.GetAlpha and safeNum(f.GetAlpha, f) or 1
        state.savedFrameAlpha = (a and a > 0.05) and a or 1
    end
    pcall(f.SetAlpha, f, 0)
end

local function restoreVisualFrame()
    if state.savedFrameAlpha == nil then return end
    if isSuperTrackCombatBlocked() then return end
    local f = getSuperTrackFrame()
    if f then pcall(f.SetAlpha, f, state.savedFrameAlpha) end
    state.savedFrameAlpha = nil
end

local function taxiNodeById(nodeId)
    if not nodeId then return nil end
    if not state.nodeMap then
        local FH = ns.FloorHeights
        local all = FH and FH.taxiNodes
        if all and #all > 0 then
            local m = {}
            for i = 1, #all do m[all[i].id] = all[i] end
            state.nodeMap = m
        end
    end
    return state.nodeMap and state.nodeMap[nodeId] or nil
end

local function readExternalTaxiNode()
    if type(C_SuperTrack) ~= "table" or type(C_SuperTrack.GetSuperTrackedMapPin) ~= "function" then
        return nil
    end
    local pType, pId = safeTwoNums(C_SuperTrack.GetSuperTrackedMapPin)
    if pType == PIN_TYPE_TAXI and pId then
        return taxiNodeById(pId)
    end
    return nil
end

local function snapshotSuperTrack()
    if type(C_SuperTrack) ~= "table" then return nil, "no_api" end
    local stType = safeNum(C_SuperTrack.GetHighestPrioritySuperTrackingType)
    if stType == nil then
        -- Fallback inspection if GetHighestPrioritySuperTrackingType is absent
        if safeBool(C_SuperTrack.IsSuperTrackingUserWaypoint) then
            stType = SUPER_TYPE_WAYPOINT
        elseif safeBool(C_SuperTrack.IsSuperTrackingCorpse) then
            stType = SUPER_TYPE_CORPSE
        else
            local qid = safeNum(C_SuperTrack.GetSuperTrackedQuestID)
            stType = (qid and qid > 0) and SUPER_TYPE_QUEST or SUPER_TYPE_NONE
        end
    end

    if stType == SUPER_TYPE_MAP_PIN then
        local extNode = readExternalTaxiNode()
        if extNode then
            return { kind = "passive", node = extNode }, nil
        end
        return nil, "external_active"
    end

    if stType == SUPER_TYPE_WAYPOINT or stType == SUPER_TYPE_CORPSE
        or stType == SUPER_TYPE_CONTENT then
        return nil, "external_active"
    end
    if C_Map and safeBool(C_Map.HasUserWaypoint) and stType ~= SUPER_TYPE_QUEST and stType ~= SUPER_TYPE_NONE then
        return nil, "external_waypoint"
    end

    if stType == SUPER_TYPE_QUEST then
        local qid = safeNum(C_SuperTrack.GetSuperTrackedQuestID)
        if qid and qid > 0 then
            return { kind = "quest", questID = qid }, nil
        end
    end
    return { kind = "none" }, nil
end

local function restoreSuperTrack()
    local saved = state.savedTrack
    if not saved or type(C_SuperTrack) ~= "table" then
        state.savedTrack = nil
        return
    end
    if isSuperTrackCombatBlocked() then
        -- Defer restoration cleanly until PLAYER_REGEN_ENABLED to prevent combat taint
        return
    end
    state.savedTrack = nil
    state.internalDepth = state.internalDepth + 1
    if saved.kind == "quest" and saved.questID and type(C_SuperTrack.SetSuperTrackedQuestID) == "function" then
        pcall(C_SuperTrack.SetSuperTrackedQuestID, saved.questID)
    elseif saved.kind == "user_waypoint" then
        local stType = safeNum(C_SuperTrack.GetHighestPrioritySuperTrackingType)
        local pType, pId = nil, nil
        if type(C_SuperTrack.GetSuperTrackedMapPin) == "function" then
            pType, pId = safeTwoNums(C_SuperTrack.GetSuperTrackedMapPin)
        end
        if pType == PIN_TYPE_TAXI and pId ~= nil and pId == saved.pinId
            and (stType == nil or stType == SUPER_TYPE_MAP_PIN) then
            if type(C_SuperTrack.ClearAllSuperTracked) == "function" then
                pcall(C_SuperTrack.ClearAllSuperTracked)
            end
            if C_Map and safeBool(C_Map.HasUserWaypoint) and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
        end
    elseif type(C_SuperTrack.ClearAllSuperTracked) == "function" then
        pcall(C_SuperTrack.ClearAllSuperTracked)
    end
    state.internalDepth = max(0, state.internalDepth - 1)
end

local function armNode(node)
    if not node or type(C_SuperTrack) ~= "table" or type(C_SuperTrack.SetSuperTrackedMapPin) ~= "function" then
        return false
    end
    if isSuperTrackCombatBlocked() then
        return false
    end
    state.prevArmedId = state.armedNode and state.armedNode.id or state.prevArmedId
    state.armedNode = node
    state.armedAt = safeNow()
    state.armedTick = state.armedTick + 1
    state.internalDepth = state.internalDepth + 1
    local ok = pcall(C_SuperTrack.SetSuperTrackedMapPin, PIN_TYPE_TAXI, node.id)
    state.internalDepth = max(0, state.internalDepth - 1)
    if ok then
        state.armFailCount = 0
        suppressVisualFrame()
    else
        state.armedNode = nil
        state.armFailCount = (state.armFailCount or 0) + 1
        if state.armFailCount >= 3 then
            markApiBlocked(safeNow(), "pin_blocked")
        end
    end
    return ok
end

local function getDungeonWorldCenter(key)
    local FH = ns.FloorHeights
    local d = FH and FH.Get(key)
    if d and d.bbox then
        local sx = 0.5 * (d.bbox[1] + d.bbox[4])
        local sy = 0.5 * (d.bbox[2] + d.bbox[5])
        local sz = 0.5 * (d.bbox[3] + d.bbox[6])
        return FH.SceneToWorld(key, sx, sy, sz)
    end
    return 0, 0, 0
end

local function scoreConeLowCenter(c) return c.it.elev * 220 + abs(c.da) * 12 end
local function scoreConeNearLow(c) return c.it.dist * 0.012 + max(0, c.it.elev) * 100 + abs(c.da) * 8 end
local function scoreConeLeft(c) return -c.da * 55 + max(0, c.it.elev) * 80 + c.it.dist * 0.002 end
local function scoreConeRight(c) return c.da * 55 + max(0, c.it.elev) * 80 + c.it.dist * 0.002 end
local function scoreConeFarLow(c) return -c.it.dist * 0.004 + max(0, c.it.elev) * 160 + abs(c.da) * 12 end
local function scoreConeHighElev(c) return -c.it.elev * 210 end
local function scoreConeNearLow2(c) return c.it.dist * 0.012 + max(0, c.it.elev) * 90 end

local function buildSweepConstellation(key, facing, forceExplore, explicitAz)
    local FH = ns.FloorHeights
    local all = FH and FH.taxiNodes
    if not all or #all == 0 then return {} end

    local cx, cy, cz = getDungeonWorldCenter(key)
    local avail = {}
    for i = 1, #all do
        local n = all[i]
        if not n.noSweep and not state.rejected[n.id] then
            local dx, dy, dz = n.x - cx, n.y - cy, n.z - cz
            local d = sqrt(dx * dx + dy * dy + dz * dz)
            if d > 25 then
                avail[#avail + 1] = {
                    node = n,
                    az = atan2(dy, dx),
                    dist = d,
                    elev = atan2(dz, max(1, sqrt(dx * dx + dy * dy))),
                }
            end
        end
    end
    if #avail == 0 then return {} end

    local picked, used = {}, {}
    local function addItem(item)
        if item and not used[item.node.id] then
            used[item.node.id] = true
            picked[#picked + 1] = item.node
        end
    end

    local now = safeNow()
    local freshVis = state.visAz and (state.visAzAt or 0) > (state.lastFixAt or 0)
    local freshClampYaw = state.clampedYaw and (state.clampedYawAt or 0) > 0 and (now - state.clampedYawAt) <= 2.0
    local refAz = (not forceExplore) and (explicitAz or (freshVis and state.visAz) or (freshClampYaw and state.clampedYaw) or state.yaw or state.visAz or facing) or nil
    state.sweepExploratory = false

    -- Helper: pick geometrically diverse anchors inside a target azimuth cone (near + left/right + high-Z)
    -- Actively skips recently clamped (off-screen) nodes so visual PnP discovers 10+ distinct visible stars!
    local function addConeDiverse(centerAz, maxCount, coneHalfRad)
        local inCone = {}
        for i = 1, #avail do
            local it = avail[i]
            if not used[it.node.id] then
                local da = wrapAngle(it.az - centerAz)
                if abs(da) <= coneHalfRad then
                    local cAt = state.clampedAt[it.node.id]
                    local uAt = state.unclampedAt[it.node.id]
                    local recentlyClamped = cAt and (now - cAt) < 2.5
                    local recentlyVisible = uAt and (now - uAt) < 3.5
                    inCone[#inCone + 1] = {
                        it = it, da = da,
                        clamped = recentlyClamped,
                        visible = recentlyVisible,
                    }
                end
            end
        end
        if #inCone == 0 then return 0 end
        local added = 0
        local pickedCone = {}
        local function takeBest(scoreFn)
            local best, bestSc, bestEntry = nil, 1e18, nil
            for i = 1, #inCone do
                local c = inCone[i]
                if not used[c.it.node.id] then
                    local sc = scoreFn(c)
                        + (c.clamped and 500 or 0)
                        + (c.visible and -25 or 0)
                    if sc < bestSc then bestSc, best, bestEntry = sc, c.it, c end
                end
            end
            if best then
                addItem(best)
                pickedCone[#pickedCone + 1] = bestEntry
                added = added + 1
                return true
            end
            return false
        end
        -- GDOP-optimal parallax constellation (ordered for instant unclamped lock + minimum GDOP):
        --   1) Lowest elevation near center (guaranteed unclamped even on ultrawide / downward pitch!)
        --   2) Closest low-elevation star (strongest translational parallax per yard)
        --   3-4) Leftmost & Rightmost azimuth inside vertical FOV (max horizontal baseline)
        --   5) Farthest low-elevation star (pins yaw/pitch independently of XYZ -> max near-far baseline!)
        --   6) Highest elevation (max vertical Z/pitch baseline)
        --   7+) Greedy max-min separation in (az, elev, logDist) space to minimize GDOP!
        takeBest(scoreConeLowCenter)
        if added < maxCount then takeBest(scoreConeNearLow) end
        if added < maxCount then takeBest(scoreConeLeft) end
        if added < maxCount then takeBest(scoreConeRight) end
        if added < maxCount then takeBest(scoreConeFarLow) end
        if added < maxCount then takeBest(scoreConeHighElev) end
        if added < maxCount then takeBest(scoreConeNearLow2) end
        while added < maxCount do
            local best, bestSc, bestEntry = nil, -1e18, nil
            for i = 1, #inCone do
                local c = inCone[i]
                if not used[c.it.node.id] then
                    local minSep = 1e18
                    local ldC = log(max(50, c.it.dist))
                    for j = 1, #pickedCone do
                        local p = pickedCone[j]
                        local dAz = c.da - p.da
                        local dEl = (c.it.elev - p.it.elev) * 2.5
                        local dLn = (ldC - log(max(50, p.it.dist))) * 0.35
                        local sep = sqrt(dAz * dAz + dEl * dEl + dLn * dLn)
                        if sep < minSep then minSep = sep end
                    end
                    local sc = minSep - (c.clamped and 50 or 0) + (c.visible and 0.35 or 0)
                    if sc > bestSc then bestSc, best, bestEntry = sc, c.it, c end
                end
            end
            if not best then break end
            addItem(best)
            pickedCone[#pickedCone + 1] = bestEntry
            added = added + 1
        end
        return added
    end

    -- When heading/camera yaw is unknown (e.g. GetPlayerFacing() == nil inside dungeon):
    -- run an 8-octant 360-degree discovery sweep so at least 2-3 octants hit inside any camera FOV!
    if refAz == nil then
        state.sweepExploratory = true
        for oct = 0, 7 do
            local targetAz = -math.pi + (oct + 0.5) * (math.pi * 0.25)
            local best, bestScore = nil, 1e18
            for i = 1, #avail do
                local it = avail[i]
                if not used[it.node.id] then
                    local da = abs(wrapAngle(it.az - targetAz))
                    local cAt = state.clampedAt[it.node.id]
                    local cPen = (cAt and (now - cAt) < 2.5) and 200 or 0
                    local score = da * 100 + it.dist * 0.001 + cPen
                    if score < bestScore then bestScore, best = score, it end
                end
            end
            addItem(best)
        end
        return picked
    end

    -- If screen API works without distance API:
    -- When reacquiring under steep downward camera pitch (all stars clamped), mix 8 low-elevation front-cone
    -- stars (to keep clampedYaw updated at ~6Hz & catch the first unclamped star!) with 6 wide 360-deg octants
    -- so turning 90/180 deg while still looking down detects the new direction in ~0.2s!
    if state.hasScreenApi and not state.hasDistanceApi then
        if (state.reacquiring or state.solveMode == "clamped2d") and #(state.obs or {}) == 0 then
            local nFront = (state.solveMode == "clamped2d") and 10 or 8
            local nOct = (state.solveMode == "clamped2d") and 4 or 6
            addConeDiverse(refAz, nFront, 1.25)
            local octStep = (math.pi * 1.35) / max(1, nOct - 1)
            for oct = 0, nOct - 1 do
                local targetAz = wrapAngle(refAz + math.pi * 0.35 + oct * octStep)
                local best, bestScore = nil, 1e18
                for i = 1, #avail do
                    local it = avail[i]
                    if not used[it.node.id] then
                        local da = abs(wrapAngle(it.az - targetAz))
                        local score = da * 100 + it.elev * 60 + it.dist * 0.0005
                        if score < bestScore then bestScore, best = score, it end
                    end
                end
                addItem(best)
            end
            return picked
        end
        addConeDiverse(refAz, 14, 1.20)
        while #picked < 14 do
            local best, bestScore = nil, 1e18
            for i = 1, #avail do
                local it = avail[i]
                if not used[it.node.id] then
                    local da = abs(wrapAngle(it.az - refAz))
                    local cAt = state.clampedAt[it.node.id]
                    local cPen = (cAt and (now - cAt) < 2.5) and 200 or 0
                    local score = da + cPen
                    if score < bestScore then bestScore, best = score, it end
                end
            end
            if not best then break end
            addItem(best)
        end
        return picked
    end

    -- Known heading/yaw (distance API active or still probing):
    -- interleave 4 compass quadrants + 4 diverse visible-cone anchors + 1 high-Z
    -- so both 360-deg range trilateration AND visual PnP lock fast with < 1 yd accuracy!
    local quadNodes, coneNodes = {}, {}
    local function pickInto(dst, item)
        if item and not used[item.node.id] then
            used[item.node.id] = true
            dst[#dst + 1] = item.node
        end
    end
    for q = 0, 3 do
        local targetAz = -math.pi + (q + 0.5) * (math.pi * 0.5)
        local best, bestScore = nil, 1e18
        for i = 1, #avail do
            local it = avail[i]
            if not used[it.node.id] then
                local da = abs(wrapAngle(it.az - targetAz))
                local score = da * 100 + (state.goodNodes[it.node.id] and -25 or 0)
                if score < bestScore then bestScore, best = score, it end
            end
        end
        pickInto(quadNodes, best)
    end
    -- Pick up to 4 diverse visible-cone nodes into coneNodes
    local prevPickedLen = #picked
    addConeDiverse(refAz, 4, 0.85)
    for i = prevPickedLen + 1, #picked do
        coneNodes[#coneNodes + 1] = picked[i]
        picked[i] = nil
    end
    for i = 1, 4 do
        if quadNodes[i] then picked[#picked + 1] = quadNodes[i] end
        if coneNodes[i] then picked[#picked + 1] = coneNodes[i] end
    end

    -- Highest vertical elevation node (strong Z geometry)
    local hiBest, hiVal = nil, -1e9
    for i = 1, #avail do
        local it = avail[i]
        if not used[it.node.id] then
            local sc = it.elev + (state.goodNodes[it.node.id] and 0.15 or 0)
            if sc > hiVal then hiVal, hiBest = sc, it end
        end
    end
    addItem(hiBest)

    return picked
end

local function resolveSubzonePageHint(d)
    if not (d and d.bliz and d.bliz.pages and type(GetSubZoneText) == "function") then return nil end
    local ok, raw = pcall(GetSubZoneText)
    if not ok or type(raw) ~= "string" or raw == "" then return nil end
    if ns.IsReadableValue and not ns.IsReadableValue(raw) then return nil end
    local norm = ns.Normalize and ns.Normalize(raw) or raw:lower()
    if norm == "" then return nil end
    for i = 1, #d.bliz.pages do
        local pg = d.bliz.pages[i]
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
            if set and set[norm] then return pg.key end
        end
    end
    return nil
end

-- Estimate live camera yaw from edge-clamped stars:
--   1) Top-edge clamped stars (steep downward pitch -30..-65 deg): zero-crossing u==0 aligns with camera yaw (~0.1 deg).
--   2) Bottom-edge ceiling fallback (steep upward pitch +30..+65 deg, #top==0): uses chirality check
--      (left star u<=0 has LARGER az than right star u>=0 -> daz > 0) to separate ceiling-front from behind-camera!
local function findBracketYaw(list)
    local bestYaw, bestSpan = nil, 1e18
    for i = 1, #list do
        local a = list[i]
        if a.u <= 0 then
            for j = 1, #list do
                local b = list[j]
                if b.u >= 0 and a.nodeId ~= b.nodeId then
                    -- Front-hemisphere chirality: left star (u<=0) has larger az than right star (u>=0)
                    local daz = wrapAngle(a.az - b.az)
                    if daz > 0.02 and daz < 1.90 then
                        local span = abs(a.u) + abs(b.u)
                        if span < bestSpan then
                            local du = b.u - a.u
                            local t = du > 1e-6 and (-a.u / du) or 0.5
                            bestSpan = span
                            bestYaw = wrapAngle(a.az - daz * t)
                        end
                    end
                end
            end
        end
    end
    return bestYaw
end

local function estimateClampedYaw(clampedObs, tanHalfH, now)
    if type(clampedObs) ~= "table" or #clampedObs == 0 then return nil end
    local top, bot, seen = {}, {}, {}
    for i = #clampedObs, 1, -1 do
        local o = clampedObs[i]
        if o and o.yawOk ~= false and (now - o.t) <= 0.90 and not seen[o.nodeId] then
            seen[o.nodeId] = true
            if o.v > 0.78 and abs(o.u) < 0.90 then
                top[#top + 1] = o
            elseif o.v < -0.78 and abs(o.u) < 0.90 then
                bot[#bot + 1] = o
            end
        end
    end

    if #top > 0 then
        local bYaw = findBracketYaw(top)
        if bYaw then return bYaw end
        -- Single-side top-edge fallback: weighted circular mean biased strongly toward smallest |u|
        local tH = tanHalfH or 1.0
        local sx, sy = 0, 0
        for i = 1, #top do
            local o = top[i]
            local w = 1.0 / (0.08 + o.u * o.u)
            local est = o.az + math.atan(o.u * tH)
            sx = sx + w * cos(est)
            sy = sy + w * sin(est)
        end
        if sx * sx + sy * sy >= 1e-9 then
            return atan2(sy, sx)
        end
    elseif #bot >= 2 then
        -- Steep upward ceiling pitch (+30..+65 deg): ONLY front-chirality pairs (daz > 0) match;
        -- behind-camera bottom-edge stars have opposite chirality (daz < 0) and are rejected!
        return findBracketYaw(bot)
    end
    return nil
end

GPS.EstimateClampedYaw = estimateClampedYaw

local function flushClampedPosObs(now)
    local keptP = {}
    local pobs = state.clampedPosObs
    if pobs then
        for i = 1, #pobs do
            if (now - pobs[i].t) <= 0.05 then
                keptP[#keptP + 1] = pobs[i]
            end
        end
    end
    state.clampedPosObs = keptP
    state.lastCamTurnAt = now
end

local function sampleArmedNode(now)
    local node = state.armedNode
    if not node then return nil end

    -- Detect Blizzard secret-value / blocked-API lockdown cleanly (zero Lua errors, fast fallback)
    local sawSecret = false
    local dist = nil
    if type(C_Navigation.GetDistance) == "function" then
        local okD, rawD = pcall(C_Navigation.GetDistance)
        if not okD or (rawD ~= nil and not isReadable(rawD)) then
            sawSecret = true
        elseif type(rawD) == "number" and rawD == rawD and rawD > 0.5 and rawD < 100000 then
            dist = rawD
        end
    end

    local validScreen = nil
    if type(C_Navigation.HasValidScreenPosition) == "function" then
        local okV, rawV0 = pcall(C_Navigation.HasValidScreenPosition)
        if not okV or (rawV0 ~= nil and not isReadable(rawV0)) then
            sawSecret = true
        elseif type(rawV0) == "boolean" then
            validScreen = rawV0
        end
    end
    local clamped = safeBool(C_Navigation.WasClampedToScreen)
    state.lastValidScreen = validScreen
    state.lastClamped = clamped
    local u, v = nil, nil
    local rawU, rawV = nil, nil
    local w, h, aspect, tanHalfH, tanHalfV, camZoom, calSig = readCameraParams()

    if validScreen and type(C_Navigation.GetFrame) == "function" then
        local ok, nf = pcall(C_Navigation.GetFrame)
        if not ok or (nf ~= nil and not isReadable(nf)) then
            sawSecret = true
        elseif ok and type(nf) == "table" and type(nf.GetCenter) == "function" then
            local okC, rcx, rcy = pcall(nf.GetCenter, nf)
            if not okC or (rcx ~= nil and not isReadable(rcx)) or (rcy ~= nil and not isReadable(rcy)) then
                sawSecret = true
            elseif type(rcx) == "number" and type(rcy) == "number" and rcx == rcx and rcy == rcy then
                local sc = (nf.GetEffectiveScale and safeNum(nf.GetEffectiveScale, nf)) or 1
                rawU = (2 * (rcx * sc) / w) - 1
                rawV = (2 * (rcy * sc) / h) - 1
                if not clamped then
                    u, v = rawU, rawV
                end
            end
        end
    end

    if sawSecret and dist == nil and u == nil and not (validScreen and clamped) then
        state.secretReadCount = (state.secretReadCount or 0) + 1
        if state.secretReadCount >= 4 then
            markApiBlocked(now, "secret_blocked")
            return "blocked"
        end
        return nil
    end

    if dist ~= nil then state.hasDistanceApi = true end
    if validScreen then state.hasScreenApi = true end
    if u ~= nil and v ~= nil and state.dungeonKey then
        local dcx, dcy = getDungeonWorldCenter(state.dungeonKey)
        state.visAz = atan2(node.y - dcy, node.x - dcx)
        state.visAzAt = now
        state.unclampedAt[node.id] = now
        state.clampedAt[node.id] = nil
        -- Detect camera rotation (> ~1 deg) on an already-observed star and prune stale pre-turn samples
        -- so pre-turn and post-turn rays never mix into a smeared 30-90yd false position jump!
        local prevUV = state.lastNodeUV and state.lastNodeUV[node.id]
        if prevUV and (now - prevUV.t) <= 1.2 and (abs(u - prevUV.u) > 0.016 or abs(v - prevUV.v) > 0.016) then
            local kept = {}
            for i = 1, #state.obs do
                if (now - state.obs[i].t) <= 0.05 then
                    kept[#kept + 1] = state.obs[i]
                end
            end
            state.obs = kept
            state.clampedPosObs = {}
            state.lastCamTurnAt = now
        end
        if state.lastNodeUV then
            state.lastNodeUV[node.id] = { u = u, v = v, t = now }
        end
    end

    local gotData = (dist ~= nil) or (u ~= nil and v ~= nil)
    if not gotData then
        -- Behind-camera or steep-pitch top-edge clamped anchor (validScreen=true, clamped=true)
        if validScreen and clamped then
            state.secretReadCount = 0
            state.pinIgnoredCount = 0
            state.goodNodes[node.id] = true
            state.clampedAt[node.id] = now
            state.unclampedAt[node.id] = nil
            state.failCounts[node.id] = 0
            if rawU ~= nil and rawV ~= nil and state.dungeonKey then
                local rx, ry = state.wx, state.wy
                if not rx then rx, ry = getDungeonWorldCenter(state.dungeonKey) end
                local dx, dy = node.x - rx, node.y - ry
                local dSq = dx * dx + dy * dy
                if dSq >= 200 * 200 then
                    local yawOk = dSq >= 400 * 400
                    local az = atan2(dy, dx)
                    -- Prune stale clamped readings if same node shifted sharply across the screen edge
                    local prevUV = state.lastNodeUV and state.lastNodeUV[node.id]
                    if prevUV and (now - prevUV.t) <= 1.2 and (abs(rawU - prevUV.u) > 0.12 or abs(rawV - prevUV.v) > 0.35) then
                        local kept = {}
                        for i = 1, #(state.clampedObs or {}) do
                            if (now - state.clampedObs[i].t) <= 0.14 then
                                kept[#kept + 1] = state.clampedObs[i]
                            end
                        end
                        state.clampedObs = kept
                    end
                    if state.lastNodeUV then
                        state.lastNodeUV[node.id] = { u = rawU, v = rawV, t = now }
                    end

                    -- Tight turn-smear guard for top-edge position triangulation buffer (separate from clampedYaw)
                    if rawV > 0.85 and abs(rawU) < 0.92 then
                        local prevP = state.lastPosNodeUV and state.lastPosNodeUV[node.id]
                        if prevP and (now - prevP.t) <= 1.2 and (abs(rawU - prevP.u) > 0.014 or abs(rawV - prevP.v) > 0.030) then
                            flushClampedPosObs(now)
                        end
                        if state.lastPosNodeUV then
                            state.lastPosNodeUV[node.id] = { u = rawU, v = rawV, t = now }
                        end
                    end

                    local cobs = state.clampedObs
                    if cobs then
                        -- If a star near our current clampedYaw suddenly hits the BOTTOM edge (behind camera),
                        -- the player just turned ~180 deg while looking down -> flush stale obs immediately!
                        if yawOk and rawV < -0.75 and state.clampedYaw and (now - (state.clampedYawAt or 0)) <= 2.0
                            and abs(wrapAngle(az - state.clampedYaw)) < 0.85 then
                            state.clampedObs = {}
                            cobs = state.clampedObs
                            state.clampedPosObs = {}
                            state.lastCamTurnAt = now
                            state.clampedYaw = wrapAngle(state.clampedYaw + math.pi)
                            state.clampedYawAt = 0
                            state.visAz = state.clampedYaw
                            state.visAzAt = now
                            if state.solveMode == "clamped2d" then
                                state.yaw = state.clampedYaw
                            end
                        end
                        local cRec = {
                            nodeId = node.id,
                            tx = node.x, ty = node.y, tz = node.z,
                            az = az, u = rawU, v = rawV,
                            yawOk = yawOk,
                            aspect = aspect, camZoom = camZoom,
                            drX = state.drX, drY = state.drY,
                            t = now,
                        }
                        cobs[#cobs + 1] = cRec
                        if #cobs > 32 then table_remove(cobs, 1) end
                        if rawV > 0.85 and abs(rawU) < 0.92 then
                            local pobs = state.clampedPosObs
                            if not pobs then pobs = {}; state.clampedPosObs = pobs end
                            pobs[#pobs + 1] = cRec
                            if #pobs > 24 then table_remove(pobs, 1) end
                        end
                        local prevCYaw = state.clampedYaw
                        local prevCYawAt = state.clampedYawAt or 0
                        local cYaw = estimateClampedYaw(cobs, tanHalfH, now)
                        if cYaw then
                            if prevCYaw and prevCYawAt > 0 and (now - prevCYawAt) <= 1.2 then
                                local dc = wrapAngle(cYaw - prevCYaw)
                                local ad = abs(dc)
                                local rmb = (type(IsMouseButtonDown) == "function") and (safeBool(IsMouseButtonDown, "RightButton") == true)
                                if ad > (rmb and 0.008 or 0.015) then
                                    flushClampedPosObs(now)
                                end
                                local cAlpha = ad < 0.045 and 0.14 or (ad < 0.35 and 0.38 or 0.80)
                                state.clampedYaw = wrapAngle(prevCYaw + dc * cAlpha)
                            else
                                state.clampedYaw = cYaw
                            end
                            state.clampedYawAt = now
                            if state.reacquiring then
                                state.visAz = state.clampedYaw
                                state.visAzAt = now
                            elseif state.solveMode == "clamped2d" then
                                -- Keep heading & sweep cone synced instantaneously when turning in clamped2d!
                                if (not state.yaw) or abs(wrapAngle(state.clampedYaw - state.yaw)) > 0.10 then
                                    state.yaw = state.clampedYaw
                                    state.visAz = state.clampedYaw
                                    state.visAzAt = now
                                end
                            end
                        end
                    end
                end
            end
            return "clamped"
        end
        if not state.passive and C_SuperTrack and type(C_SuperTrack.GetSuperTrackedMapPin) == "function" then
            local pType, pId = safeTwoNums(C_SuperTrack.GetSuperTrackedMapPin)
            if pType ~= PIN_TYPE_TAXI or pId ~= node.id then
                state.pinIgnoredCount = (state.pinIgnoredCount or 0) + 1
                if state.pinIgnoredCount >= 6 then
                    markApiBlocked(now, "pin_ignored")
                    return "blocked"
                end
            else
                state.pinIgnoredCount = 0
            end
        end
        local fails = (state.failCounts[node.id] or 0) + 1
        state.failCounts[node.id] = fails
        if fails >= MAX_REJECT_FAILS then
            state.rejected[node.id] = true
        end
        return nil
    end

    state.secretReadCount = 0
    state.pinIgnoredCount = 0
    state.apiBlockCount = 0
    state.apiBlockedPermanent = false

    -- Stale duplicate frame guard (when C_Navigation didn't refresh yet between ticks)
    if state.lastReadNodeId ~= node.id and state.staleSkips < 2 then
        local sameDist = (dist == nil and state.lastReadDist == nil)
            or (dist ~= nil and state.lastReadDist ~= nil and abs(dist - state.lastReadDist) < 1e-4)
        local sameUV = (u == nil and state.lastReadU == nil)
            or (u ~= nil and state.lastReadU ~= nil and abs(u - state.lastReadU) < 1e-4
                and v ~= nil and state.lastReadV ~= nil and abs(v - state.lastReadV) < 1e-4)
        if sameDist and sameUV then
            state.staleSkips = state.staleSkips + 1
            return "stale"
        end
    end
    state.staleSkips = 0
    state.lastReadNodeId = node.id
    state.lastReadDist, state.lastReadU, state.lastReadV = dist, u, v
    state.goodNodes[node.id] = true
    state.failCounts[node.id] = 0

    return {
        nodeId = node.id,
        tx = node.x, ty = node.y, tz = node.z,
        dist = dist,
        u = u, v = v,
        validScreen = (u ~= nil and v ~= nil),
        clamped = clamped == true,
        tanHalfH = tanHalfH,
        tanHalfV = tanHalfV,
        aspect = aspect,
        calSig = calSig,
        camZoom = camZoom,
        drX = state.drX,
        drY = state.drY,
        t = now,
    }
end

-- Weak-signal corridor soft map-matching (car-nav road pull with full free-2D room freedom):
-- Only nudges slightly toward same-floor corridor during prolonged weak-signal / un-fixed dead-reckoning;
-- ZERO pull during crisp 3D visual lock so free lateral room positioning stays 100% intact.
local function applySoftCorridorPull(key, sx, sy, sz, page, strength)
    local anc = ns.LocationAnchors and ns.LocationAnchors[key]
    local legs = anc and anc.legs
    if not legs or #legs == 0 or strength <= 0 then return sx, sy end
    local bestQx, bestQy, bestD2 = nil, nil, 1e18
    for li = 1, #legs do
        local lg = legs[li]
        local pts = lg and lg.pts
        if pts and #pts >= 12 and (not page or lg.page == page) then
            for j = 1, #pts - 6, 6 do
                local ax, ay, az = pts[j + 3], pts[j + 4], pts[j + 5]
                local bx, by, bz = pts[j + 9], pts[j + 10], pts[j + 11]
                local dx, dy = bx - ax, by - ay
                local sq = dx * dx + dy * dy
                local t = sq > 1e-4 and ((sx - ax) * dx + (sy - ay) * dy) / sq or 0
                if t < 0 then t = 0 elseif t > 1 then t = 1 end
                local qx, qy, qz = ax + dx * t, ay + dy * t, az + (bz - az) * t
                if abs(sz - qz) <= 9.0 then
                    local ex, ey = sx - qx, sy - qy
                    local d2 = ex * ex + ey * ey
                    if d2 < bestD2 then
                        bestD2, bestQx, bestQy = d2, qx, qy
                    end
                end
            end
        end
    end
    if not bestQx then return sx, sy end
    local lat = sqrt(bestD2)
    -- Only gently counter drift in the 6..26 yd corridor band; never snap onto a 1D rail!
    if lat < 6.0 or lat > 26.0 then return sx, sy end
    local pull = min(0.06, strength)
    local nx = sx + (bestQx - sx) * pull
    local ny = sy + (bestQy - sy) * pull
    local FH = ns.FloorHeights
    if FH and FH.ClampToWalkable then
        local _, _, _, _, ok, cdist = FH.ClampToWalkable(key, nx, ny, sz, sz, page, nil, 1.0)
        if not ok or (cdist or 99) > 0.25 then return sx, sy end
    end
    return nx, ny
end

GPS.ApplySoftCorridorPull = applySoftCorridorPull

local function pointToLegsMinDist(key, sx, sy, sz)
    local anc = ns.LocationAnchors and ns.LocationAnchors[key]
    local legs = anc and anc.legs
    if not legs or #legs == 0 then return huge end
    local bestD2 = huge
    for li = 1, #legs do
        local lg = legs[li]
        local pts = lg and lg.pts
        if pts and #pts >= 6 then
            if #pts == 6 then
                local ex = sx - pts[4]
                local ey = sy - pts[5]
                local ez = (sz - pts[6]) * 2.0
                local d2 = ex * ex + ey * ey + ez * ez
                if d2 < bestD2 then bestD2 = d2 end
            else
                for j = 1, #pts - 6, 6 do
                    local ax, ay, az = pts[j + 3], pts[j + 4], pts[j + 5]
                    local bx, by, bz = pts[j + 9], pts[j + 10], pts[j + 11]
                    local dx, dy, dz = bx - ax, by - ay, bz - az
                    local dzw = dz * 2.0
                    local sq = dx * dx + dy * dy + dzw * dzw
                    local t = sq > 1e-4 and ((sx - ax) * dx + (sy - ay) * dy + (sz - az) * 2.0 * dzw) / sq or 0
                    if t < 0 then t = 0 elseif t > 1 then t = 1 end
                    local ex = sx - (ax + dx * t)
                    local ey = sy - (ay + dy * t)
                    local ez = (sz - (az + dz * t)) * 2.0
                    local d2 = ex * ex + ey * ey + ez * ez
                    if d2 < bestD2 then bestD2 = d2 end
                end
            end
        end
    end
    return bestD2 < huge and sqrt(bestD2) or huge
end

local function getProbeWorldPrior(candidates)
    local FH = ns.FloorHeights
    local sumX, sumY, sumZ, cnt = 0, 0, 0, 0
    for i = 1, #candidates do
        local k = candidates[i]
        local wx, wy, wz
        local anc = ns.LocationAnchors and ns.LocationAnchors[k]
        if anc and anc.start and FH and FH.SceneToWorld then
            wx, wy, wz = FH.SceneToWorld(k, anc.start.x, anc.start.y, anc.start.z)
        elseif FH and FH.Has and FH.Has(k) then
            wx, wy, wz = getDungeonWorldCenter(k)
        end
        if wx and wy and wz then
            sumX, sumY, sumZ, cnt = sumX + wx, sumY + wy, sumZ + wz, cnt + 1
        end
    end
    if cnt > 0 then
        return sumX / cnt, sumY / cnt, sumZ / cnt
    end
    return getDungeonWorldCenter(candidates[1])
end

function GPS.DetectWingFromWorld(candidates, wx, wy, wz)
    if type(candidates) ~= "table" or #candidates == 0 then
        return nil, huge, 0
    end
    if type(wx) ~= "number" or type(wy) ~= "number" or type(wz) ~= "number"
        or wx ~= wx or wy ~= wy or wz ~= wz then
        return nil, huge, 0
    end
    local FH = ns.FloorHeights
    if not (FH and FH.WorldToScene) then
        return nil, huge, 0
    end

    local bestKey, bestScore, secondScore = nil, huge, huge
    local count = 0
    for i = 1, #candidates do
        local c = candidates[i]
        local k = type(c) == "table" and c.key or (type(c) == "string" and c or nil)
        if k then
            count = count + 1
            local sx, sy, sz = FH.WorldToScene(k, wx, wy, wz)
            local floorOk, floorDist, zErr = false, 500.0, 0.0
            if FH.Has and FH.Has(k) and FH.ClampToWalkable then
                local _, _, csz, _, ok, cdist = FH.ClampToWalkable(k, sx, sy, sz, nil, nil, nil, 120.0)
                if ok then
                    floorOk = true
                    floorDist = cdist or 0.0
                    zErr = abs(sz - (csz or sz))
                end
            end
            local legDist = pointToLegsMinDist(k, sx, sy, sz)
            local score = (floorOk and (floorDist + zErr * 0.8) or 500.0) + min(250.0, legDist * 0.7)
            if score < bestScore then
                secondScore = bestScore
                bestScore = score
                bestKey = k
            elseif score < secondScore then
                secondScore = score
            end
        end
    end

    if not bestKey or count == 0 then
        return nil, huge, 0
    end
    local margin = (count == 1 or secondScore >= 1e9) and 999.0 or (secondScore - bestScore)
    if bestScore <= 42.0 and (count == 1 or (secondScore - bestScore) >= 18.0) then
        return bestKey, bestScore, margin
    end
    return nil, bestScore, margin
end

local function updateDeadReckoning(now)
    local spd, facing, vx, vy, _, isSecret = readPlayerMotion()
    local anyKey = moveKeys.fwd or moveKeys.autoRun or moveKeys.back or moveKeys.left or moveKeys.right or isDualMouseRun()
    local isMoving = (spd > 0.15) or (isSecret == true and anyKey)
    if state.drAt > 0 and now > state.drAt then
        local dt = min(0.5, now - state.drAt)
        state.drX = state.drX + vx * dt
        state.drY = state.drY + vy * dt
        if not isMoving then
            -- Zero-Velocity Update (ZUPT): lock process noise Q == 0 while standing still!
            state.stillSec = (state.stillSec or 0) + dt
            -- Auto-clear stuck movement key hooks if GetUnitSpeed explicitly reports readable 0
            if not isSecret and spd <= 0.05 and state.stillSec >= 0.25 and anyKey then
                moveKeys.fwd, moveKeys.back, moveKeys.left, moveKeys.right, moveKeys.autoRun = false, false, false, false, false
            end
        else
            state.stillSec = 0
            -- EKF Predict: grow position covariance proportionally to motion speed & elapsed time
            local sEff = max(spd, 2.0)
            state.kfVarXY = min(400.0, (state.kfVarXY or 64.0) + (0.45 * sEff) * (0.45 * sEff) * dt + 0.8 * dt)
            state.kfVarZ = min(225.0, (state.kfVarZ or 36.0) + (0.25 * sEff) * (0.25 * sEff) * dt + 0.3 * dt)
        end
        -- Advance live filtered position smoothly between solves with 3D walkable wall containment
        if state.locked and state.wx and spd > 0.05 then
            local candWx = state.wx + vx * dt
            local candWy = state.wy + vy * dt
            local FH = ns.FloorHeights
            if FH and state.dungeonKey and FH.Has(state.dungeonKey) then
                local sx, sy, sz = FH.WorldToScene(state.dungeonKey, candWx, candWy, state.wz or 0)
                local cfound, snapPg = false, state.page
                if FH.ClampToWalkable then
                    local csx, csy, csz, cpg, ok = FH.ClampToWalkable(
                        state.dungeonKey, sx, sy, sz, state.sz, state.page, nil, 16.0
                    )
                    if ok then
                        sx, sy, sz, snapPg, cfound = csx, csy, csz, cpg, true
                    end
                else
                    local snapZ, fpg, ok = FH.Snap(state.dungeonKey, sx, sy, sz, state.sz, state.page, nil)
                    if ok then sz, snapPg, cfound = snapZ, fpg, true end
                end
                -- Weak-signal soft corridor pull ONLY during prolonged un-fixed travel (zero pull on fresh 3D lock!)
                local fixAge = (state.lastFixAt and state.lastFixAt > 0) and (now - state.lastFixAt) or 0
                if cfound and (fixAge > 1.5 or (state.kfVarXY or 0) > 49.0) then
                    sx, sy = applySoftCorridorPull(state.dungeonKey, sx, sy, sz, snapPg or state.page, dt * 0.35)
                end
                local pg, u, v, r3reg = FH.SceneToPage(state.dungeonKey, sx, sy, sz, snapPg or state.page)
                if pg and u and v then
                    state.wx, state.wy, state.wz = FH.SceneToWorld(state.dungeonKey, sx, sy, sz)
                    state.sx, state.sy, state.sz = sx, sy, sz
                    state.page, state.u, state.v, state.r3reg = pg, u, v, r3reg
                end
            else
                state.wx, state.wy = candWx, candWy
            end
        end
    end
    state.drAt = now
    if facing then state.heading = facing end
    return spd, facing, isMoving
end

local freshOutScratch = {}
local freshPool = {}
local freshByNodeScratch = {}

local function collectFreshObs(now, winSec)
    local obs = state.obs
    for k in pairs(freshByNodeScratch) do freshByNodeScratch[k] = nil end
    local prevN = #freshOutScratch
    local n = 0
    for i = #obs, 1, -1 do
        local o = obs[i]
        if now - o.t <= winSec then
            if not freshByNodeScratch[o.nodeId] then
                freshByNodeScratch[o.nodeId] = true
                local ddx = state.drX - o.drX
                local ddy = state.drY - o.drY
                n = n + 1
                local slot = freshPool[n]
                if not slot then
                    slot = {}
                    freshPool[n] = slot
                end
                slot.tx = o.tx + ddx
                slot.ty = o.ty + ddy
                slot.tz = o.tz
                slot.dist = o.dist
                slot.u = o.u
                slot.v = o.v
                slot.validScreen = o.validScreen
                slot.clamped = o.clamped
                slot.tanHalfH = o.tanHalfH
                slot.tanHalfV = o.tanHalfV
                slot.aspect = o.aspect
                slot.calSig = o.calSig
                slot.camZoom = o.camZoom
                freshOutScratch[n] = slot
            end
        end
    end
    for i = n + 1, prevN do
        freshOutScratch[i] = nil
    end
    return freshOutScratch
end

local solveCfgScratch = {}
local calCfgScratch = {}
local calFreshScratch = {}
local calFreshPool = {}

local commitSolution

local function runSolve(now, d)
    local staleFix = (not state.locked) or (state.lastFixAt or 0) <= 0 or (now - state.lastFixAt) > FIX_STALE_SEC
    local spd, _, _, _, _, isSecret = readPlayerMotion()
    local anyKey = moveKeys.fwd or moveKeys.autoRun or moveKeys.back or moveKeys.left or moveKeys.right or isDualMouseRun()
    local isMoving = (spd > 0.15) or (isSecret == true and anyKey)
    local calibrating = (not state.hasDistanceApi) and ((state.calSamples or 0) < 4)
    local minSolveDt = (staleFix or calibrating or state.solveMode == "clamped2d") and 0.04 or (isMoving and 0.09 or 0.22)
    if (state.lastSolveAt or 0) > 0 and (now - state.lastSolveAt) < minSolveDt then
        return
    end
    if state.locked and not staleFix and state.solveMode ~= "clamped2d"
        and (state.lastCamTurnAt or 0) > 0 and (now - state.lastCamTurnAt) < 0.16 then
        return
    end

    -- Prune stale observations & motion-compensate to current drX, drY.
    -- In visual-only mode, prefer a tight 0.65s window so camera turns stay razor sharp;
    -- fall back to full OBS_WINDOW_SEC only if fewer than 4 distinct stars landed in 0.65s.
    local fresh = collectFreshObs(now, state.hasDistanceApi and OBS_WINDOW_SEC or 0.65)
    if not state.hasDistanceApi and #fresh < 4 then
        fresh = collectFreshObs(now, OBS_WINDOW_SEC)
    end
    if #fresh < 2 then return end

    local px0, py0, pz0 = state.wx, state.wy, state.wz
    local FH = ns.FloorHeights
    local recentSeed = (state.seedAt and state.seedAt > 0 and (now - state.seedAt) <= 3.0 and px0 ~= nil)
    if staleFix and not recentSeed and FH and ns.PlayerLocation and ns.PlayerLocation._state then
        local ls = ns.PlayerLocation._state
        if ls.active and ls.key == d.key and ls.freeActive and ls.freeX and ls.freeY then
            px0, py0, pz0 = FH.SceneToWorld(d.key, ls.freeX, ls.freeY, ls.freeZ or 0)
        end
    end
    if not px0 then
        -- Seed prior from PlayerTracker's current estimate or dungeon entrance
        local anc = ns.LocationAnchors and ns.LocationAnchors[d.key]
        if anc and anc.start and FH then
            px0, py0, pz0 = FH.SceneToWorld(d.key, anc.start.x, anc.start.y, anc.start.z)
        else
            px0, py0, pz0 = getDungeonWorldCenter(d.key)
        end
    end

    local priorYaw = state.yaw or state.heading or 0
    if (state.reacquiring or (state.visAzAt or 0) > (state.lastFixAt or 0)) and state.visAz then
        priorYaw = state.visAz
    end
    local solveCfg = solveCfgScratch
    solveCfg.key = d.key
    solveCfg.priorX = px0
    solveCfg.priorY = py0
    solveCfg.priorZ = pz0
    solveCfg.priorYaw = priorYaw
    solveCfg.priorPitch = state.pitch or -0.25
    solveCfg.prevZ = state.sz
    solveCfg.prevPage = state.page
    solveCfg.subzonePage = resolveSubzonePageHint(d)
    solveCfg.solveFov = nil

    local minVisStars = (state.locked and not staleFix) and 5 or 4
    if not state.hasDistanceApi and #fresh < minVisStars then
        -- Visual-only mode requires >=4 stars for initial lock and >=5 overdetermined stars to update
        -- an already-locked position (prevents degenerate 3a/4a mid-turn fits from yanking position!).
        return
    end

    state.lastSolveAt = now

    -- Ensure all observations in fresh share the latest calibrated tanHalfV for this screen signature
    if not state.hasDistanceApi and state.calTanV and fresh[1] and fresh[1].calSig == state.calSig and fresh[1].aspect then
        local ctV = state.calTanV
        local ctH = ctV * fresh[1].aspect
        for i = 1, #fresh do
            fresh[i].tanHalfV = ctV
            fresh[i].tanHalfH = ctH
        end
    end

    local sol = GPS.SolveRobust(fresh, solveCfg)
    local calImproved = false

    -- Self-calibrate tanHalfV from pairwise star angles when in visual-only mode (navD==nil).
    -- Once converged (calSamples >= 4), only re-check when completely steady and rate-limited (eliminates ramp CPU spikes!).
    if not state.hasDistanceApi and #fresh >= 4 then
        local asp = fresh[1] and fresh[1].aspect
        local cSig = fresh[1] and fresh[1].calSig
        if asp and cSig then
            if state.calSig ~= cSig then
                state.calSig = cSig
                state.calTanV = nil
                state.calSamples = 0
                state.lastCalTryAt = 0
            end
            local calConverged = (state.calSamples or 0) >= 4
            local canRecal = (not calConverged)
                or ((state.stillSec or 0) >= 0.25
                    and ((state.lastCamTurnAt or 0) == 0 or (now - state.lastCamTurnAt) >= 0.40)
                    and ((state.lastCalTryAt or 0) == 0 or (now - state.lastCalTryAt) >= 1.5))
            local needCal = canRecal and ((not sol) or (not sol.floorSnapped)
                or ((sol.rmsUV or 1) > 0.0025) or (not calConverged))
            if needCal then
                state.lastCalTryAt = now
                local t1 = calibrateTanHalfV(fresh, px0, py0, pz0, asp, 2000)
                if t1 then
                    local calFresh = calFreshScratch
                    local prevCalN = #calFresh
                    local nFresh = #fresh
                    for i = 1, nFresh do
                        local o = fresh[i]
                        local slot = calFreshPool[i]
                        if not slot then
                            slot = {}
                            calFreshPool[i] = slot
                        end
                        slot.tx = o.tx
                        slot.ty = o.ty
                        slot.tz = o.tz
                        slot.dist = o.dist
                        slot.u = o.u
                        slot.v = o.v
                        slot.validScreen = o.validScreen
                        slot.clamped = o.clamped
                        slot.tanHalfH = t1 * asp
                        slot.tanHalfV = t1
                        slot.camZoom = o.camZoom
                        calFresh[i] = slot
                    end
                    for i = nFresh + 1, prevCalN do
                        calFresh[i] = nil
                    end
                    local calCfg = calCfgScratch
                    calCfg.key = d.key
                    calCfg.priorX = px0
                    calCfg.priorY = py0
                    calCfg.priorZ = pz0
                    calCfg.priorYaw = priorYaw
                    calCfg.priorPitch = state.pitch or -0.25
                    calCfg.prevZ = ((state.calSamples or 0) >= 2) and state.sz or nil
                    calCfg.prevPage = state.page
                    calCfg.subzonePage = solveCfg.subzonePage
                    calCfg.solveFov = (nFresh >= 5)
                    local cSol = calConverged and GPS.SolveObservations(calFresh, calCfg) or GPS.SolveRobust(calFresh, calCfg)
                    if cSol then
                        local solvedTV = cSol.tanHalfV or t1
                        local curRms = (sol and sol.rmsUV) or 1e9
                        local calRms = cSol.rmsUV or 1e9
                        if (not sol) or (cSol.floorSnapped and not sol.floorSnapped) or (calRms < curRms * 0.92) then
                            sol = cSol
                            local maxCalRms = (state.calSamples or 0) >= 4 and 0.0025 or ((state.calSamples or 0) >= 3 and 0.0045 or 0.008)
                            if calRms < maxCalRms and solvedTV > 0.15 and solvedTV < 1.45 then
                                if state.calTanV and (state.calSamples or 0) >= 4 then
                                    if abs(solvedTV - state.calTanV) > 0.003 then
                                        state.calTanV = state.calTanV + (solvedTV - state.calTanV) * 0.18
                                    end
                                elseif state.calTanV and (state.calSamples or 0) >= 3 then
                                    state.calTanV = state.calTanV + (solvedTV - state.calTanV) * 0.35
                                else
                                    state.calTanV = solvedTV
                                end
                                state.calSamples = (state.calSamples or 0) + 1
                                calImproved = true
                                if ns.db then
                                    if type(ns.db.gpsCalCache) ~= "table" then ns.db.gpsCalCache = {} end
                                    ns.db.gpsCalCache[cSig] = state.calTanV
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if not sol then return end
    return commitSolution(now, d, sol, calImproved, staleFix)
end

commitSolution = function(now, d, sol, calImproved, staleFix)
    -- Measurement variance R from Hessian GDOP & empirical residual (for 3D EKF update)
    local measSigXY
    if sol.mode == "visual" then
        local rmsFloor = max(2.2, (sol.rmsUV or 0.002) * 1400)
        local starMul = max(1.0, 6.0 / max(4, sol.anchorsUsed or 5))
        measSigXY = max(rmsFloor, sol.sigmaXY or rmsFloor) * starMul
    elseif sol.mode == "clamped2d" then
        measSigXY = max(6.0, (sol.sigmaXY or 8.0) * 1.4)
    else
        measSigXY = max(1.5, sol.sigmaXY or (sol.rmsDist or 1.5))
    end
    local rVarXY = clamp(measSigXY * measSigXY, 2.25, 400.0)
    local measSigZ = sol.floorSnapped and min(4.0, sol.sigmaZ or 4.0) or (sol.sigmaZ or 10.0)
    local rVarZ = clamp(measSigZ * measSigZ, 4.0, 400.0)

    -- 3D Extended Kalman Filter (EKF) + True ZUPT Stationary Lock + Mid-Turn Smear Guard:
    -- 1) When standing completely still (isMoving == false), FREEZE locked XYZ completely (0.00 yd drift
    --    during 360-deg camera rotation or steady star-subset rotation!), updating yaw/pitch/lastFixAt only;
    --    only crisp visual/range upgrades, initial calibration, or 2-hit steady >35 yd teleports may move XYZ.
    -- 2) Reject smeared mid-turn visual (rmsUV > 0.0040) & clamped2d (rmsDeg > 0.055) solves from pulling XYZ.
    -- 3) While walking, apply calm EKF gain & single-solve step caps so wall-collided camZoom never yanks dot.
    if state.locked and not staleFix and state.wx then
        local spd, _, _, _, _, isSecret = readPlayerMotion()
        local anyKey = moveKeys.fwd or moveKeys.autoRun or moveKeys.back or moveKeys.left or moveKeys.right or isDualMouseRun()
        local isMoving = (spd > 0.15) or (isSecret == true and anyKey)
        local noTurnSec = ((state.lastCamTurnAt or 0) == 0) and 99 or max(0, now - state.lastCamTurnAt)
        local upgrading = calImproved
            or (state.solveMode == "clamped2d" and sol.mode ~= "clamped2d")
            or (state.solveMode == "hybrid" and (sol.mode == "joint" or sol.mode == "range"))
            or (state.solveMode == "range" and sol.mode == "joint")
            or ((sol.anchorsUsed or 0) >= 6 and (state.anchorsUsed or 0) < 6 and (sol.radiusYd or 99) < (state.radiusYd or 99) * 0.8)
        local jump = sqrt((sol.wx - state.wx) ^ 2 + (sol.wy - state.wy) ^ 2 + (sol.wz - state.wz) ^ 2)

        if sol.mode == "visual" and not upgrading and (sol.rmsUV or 0) > 0.0040 then
            if state.yaw and sol.yaw and not state.reacquiring then
                local dy = wrapAngle(sol.yaw - state.yaw)
                state.yaw = wrapAngle(state.yaw + dy * 0.35)
            end
            state.lastRmsUV = sol.rmsUV
            return
        end
        if sol.mode == "clamped2d" and not upgrading and (sol.rmsDeg or 0) > 0.055 then
            if state.yaw and sol.yaw and not state.reacquiring then
                local dy = wrapAngle(sol.yaw - state.yaw)
                state.yaw = wrapAngle(state.yaw + dy * 0.35)
            end
            state.lastRmsUV = sol.rmsUV
            return
        end

        local isVisLike = (sol.mode == "visual" or sol.mode == "clamped2d")
        local upgradeFromClamped = (state.solveMode == "clamped2d" and sol.mode ~= "clamped2d")
            and (sol.mode ~= "visual" or ((sol.anchorsUsed or 0) >= 5 and (sol.rmsUV or 1) <= 0.0025))
            and (noTurnSec >= 0.18)

        -- True ZUPT Stationary Discipline: turning camera or idling in place MUST NOT drift or jump XYZ!
        if not isMoving then
            local allowInitialCal = calImproved and (state.calSamples or 0) <= 4
                and sol.mode == "visual" and (sol.rmsUV or 1) <= 0.0025 and noTurnSec >= 0.18
            local allowModeUpgrade = upgrading and (sol.mode ~= "clamped2d") and (noTurnSec >= 0.18)
                and (not isVisLike or ((sol.anchorsUsed or 0) >= 6 and (state.anchorsUsed or 0) < 6 and (sol.rmsUV or 1) <= 0.0020))
            if upgradeFromClamped or allowInitialCal or allowModeUpgrade then
                state.pendingJump = nil
                state.wx, state.wy, state.wz = sol.wx, sol.wy, sol.wz
                state.kfVarXY = rVarXY
                state.kfVarZ = rVarZ
            elseif jump > 35.0 and sol.mode ~= "clamped2d" and noTurnSec >= 0.18 then
                local needTele = (sol.mode ~= "visual" and (sol.rmsDist or 99) <= 3.5)
                    or ((sol.anchorsUsed or 0) >= 5 and (sol.rmsUV or 1) <= 0.0018)
                local pj = state.pendingJump
                if needTele and pj and (now - pj.t) >= 0.12 and (now - pj.t) < 1.5
                    and sqrt((sol.wx - pj.wx) ^ 2 + (sol.wy - pj.wy) ^ 2 + (sol.wz - pj.wz) ^ 2) < 5.0 then
                    state.pendingJump = nil
                    state.wx, state.wy, state.wz = sol.wx, sol.wy, sol.wz
                    state.kfVarXY = rVarXY
                    state.kfVarZ = rVarZ
                else
                    if needTele and (not pj or (now - pj.t) >= 1.5
                        or sqrt((sol.wx - pj.wx) ^ 2 + (sol.wy - pj.wy) ^ 2 + (sol.wz - pj.wz) ^ 2) >= 5.0) then
                        state.pendingJump = { wx = sol.wx, wy = sol.wy, wz = sol.wz, t = now }
                    end
                    if state.yaw and sol.yaw and not state.reacquiring then
                        local dy = wrapAngle(sol.yaw - state.yaw)
                        state.yaw = wrapAngle(state.yaw + dy * 0.45)
                        state.heading = state.yaw
                    elseif sol.yaw then
                        state.yaw = sol.yaw
                        state.heading = sol.yaw
                    end
                    if sol.pitch then state.pitch = sol.pitch end
                    state.lastFixAt = now
                    return
                end
            else
                -- Stationary locked ZUPT freeze: 0.00 yd XY/Z drift; smoothly track camera yaw & refresh lock!
                state.pendingJump = nil
                if state.yaw and sol.yaw and not state.reacquiring then
                    local dy = wrapAngle(sol.yaw - state.yaw)
                    local ady = abs(dy)
                    local yAlpha = ady < 0.028 and 0.10 or (ady < 0.20 and 0.42 or 0.85)
                    state.yaw = wrapAngle(state.yaw + dy * yAlpha)
                elseif sol.yaw then
                    state.yaw = sol.yaw
                end
                if state.yaw then state.heading = state.yaw end
                if sol.pitch then state.pitch = sol.pitch end
                state.reacquiring = false
                state.lastRmsUV = sol.rmsUV
                if sol.mode ~= "clamped2d" or state.solveMode == "clamped2d" then
                    state.anchorsUsed = sol.anchorsUsed
                end
                state.lastFixAt = now
                state.probeTicks = 0
                return
            end
        else
            local jumpLim = (sol.mode == "clamped2d" and not calImproved) and 22.0 or JUMP_CONFIRM_YD
            if upgradeFromClamped then
                state.pendingJump = nil
                state.wx, state.wy, state.wz = sol.wx, sol.wy, sol.wz
                state.kfVarXY = rVarXY
                state.kfVarZ = rVarZ
            elseif jump > jumpLim then
                local pj = state.pendingJump
                local needStrong, confirmDist
                if sol.mode == "clamped2d" then
                    needStrong = (sol.anchorsUsed or 0) >= 7 and (sol.rmsDeg or 99) <= 0.045 and (sol.sigmaXY or 99) <= 12.0
                    confirmDist = 6.0
                else
                    needStrong = (sol.mode ~= "visual")
                        or ((sol.anchorsUsed or 0) >= 6 and (sol.rmsUV or 1) <= 0.0020)
                    confirmDist = 8.0
                end
                if needStrong and pj and (now - pj.t) >= 0.12 and (now - pj.t) < 1.5
                    and sqrt((sol.wx - pj.wx) ^ 2 + (sol.wy - pj.wy) ^ 2 + (sol.wz - pj.wz) ^ 2) < confirmDist then
                    state.pendingJump = nil
                    state.wx, state.wy, state.wz = sol.wx, sol.wy, sol.wz
                    state.kfVarXY = rVarXY
                    state.kfVarZ = rVarZ
                else
                    if needStrong and (not pj or (now - pj.t) >= 1.5
                        or sqrt((sol.wx - pj.wx) ^ 2 + (sol.wy - pj.wy) ^ 2 + (sol.wz - pj.wz) ^ 2) >= confirmDist) then
                        state.pendingJump = { wx = sol.wx, wy = sol.wy, wz = sol.wz, t = now }
                    end
                    if state.yaw and sol.yaw and not state.reacquiring then
                        local dy = wrapAngle(sol.yaw - state.yaw)
                        state.yaw = wrapAngle(state.yaw + dy * 0.45)
                    end
                    return
                end
            else
                state.pendingJump = nil
                local pXY = state.kfVarXY or 36.0
                local pZ = state.kfVarZ or 25.0
                local kXY = pXY / (pXY + rVarXY)
                local kZ = pZ / (pZ + rVarZ)

                local rmsScale = 1.0
                if sol.mode == "visual" and (sol.rmsUV or 0) > 0.0015 then
                    rmsScale = 0.35
                elseif sol.mode == "clamped2d" and (sol.rmsDeg or 0) > 0.035 then
                    rmsScale = 0.45
                end
                if upgrading and (not isVisLike or calImproved or state.solveMode == "clamped2d") then
                    kXY = max(kXY, (not isVisLike or calImproved) and 0.85 or 0.68)
                    kZ = max(kZ, 0.85)
                elseif sol.mode == "clamped2d" then
                    -- Calm EKF gain for clamped2d while walking: dead-reckoning drives smooth motion,
                    -- while clamped2d gently trims drift without jumping on camZoom wall collisions!
                    local maxClampK = jump < 4.0 and 0.12 or 0.14
                    kXY = clamp(kXY, 0.04, maxClampK)
                else
                    local minMoveK = jump < 2.5 and 0.18 or (jump < 8.0 and 0.26 or 0.34)
                    kXY = clamp(max(kXY, minMoveK), 0.14, 0.55)
                end
                kXY = kXY * rmsScale
                if not (upgrading and (not isVisLike or calImproved)) then
                    kZ = sol.floorSnapped and clamp(max(kZ, kXY + 0.18), 0.15, 0.72) or clamp(kZ, 0.08, 0.60)
                end

                local stepX = (sol.wx - state.wx) * kXY
                local stepY = (sol.wy - state.wy) * kXY
                if not (upgrading or calImproved) then
                    local maxStep = sol.mode == "clamped2d" and 2.5 or (sol.mode == "visual" and 6.0 or nil)
                    if maxStep then
                        local stepLen = sqrt(stepX * stepX + stepY * stepY)
                        if stepLen > maxStep then
                            local sc = maxStep / stepLen
                            stepX, stepY = stepX * sc, stepY * sc
                        end
                    end
                end

                state.wx = state.wx + stepX
                state.wy = state.wy + stepY
                state.wz = state.wz + (sol.wz - state.wz) * kZ
                state.kfVarXY = max(1.5, (1.0 - kXY) * pXY)
                state.kfVarZ = max(2.0, (1.0 - kZ) * pZ)
            end
        end
    else
        state.pendingJump = nil
        state.wx, state.wy, state.wz = sol.wx, sol.wy, sol.wz
        state.kfVarXY = rVarXY
        state.kfVarZ = rVarZ
    end

    -- Re-clamp filtered world coords inside 3D CASC walkable floor & project for crisp 2D/3D display
    local FH = ns.FloorHeights
    local sx, sy, sz = sol.sx, sol.sy, sol.sz
    local pg, u, v, r3reg = sol.page, sol.u, sol.v, sol.r3reg
    local snapped = sol.floorSnapped
    local clampDist = sol.clampDist or 0
    if FH and FH.Has(d.key) then
        sx, sy, sz = FH.WorldToScene(d.key, state.wx, state.wy, state.wz)
        local szHint = resolveSubzonePageHint(d)
        local snapPrevZ = (calImproved
            or (state.solveMode == "hybrid" and (sol.mode == "joint" or sol.mode == "range"))
            or (state.solveMode == "range" and sol.mode == "joint")) and nil or state.sz
        local snapPg = nil
        if FH.ClampToWalkable then
            local csx, csy, csz, cpg, cfound, cdist = FH.ClampToWalkable(
                d.key, sx, sy, sz, snapPrevZ, state.page, szHint, 28.0
            )
            if cfound then
                sx, sy, sz, snapPg, snapped, clampDist = csx, csy, csz, cpg, true, cdist or 0
                state.wx, state.wy, state.wz = FH.SceneToWorld(d.key, sx, sy, sz)
            end
        else
            local snapZ, fpg, found = FH.Snap(d.key, sx, sy, sz, state.sz, state.page, szHint)
            if found then sz, snapPg, snapped = snapZ, fpg, true end
        end
        local spg, su, sv, sr3 = FH.SceneToPage(d.key, sx, sy, sz, snapPg or pg)
        if spg and su and sv then
            pg, u, v, r3reg = spg, su, sv, sr3
        end
    end

    state.sx, state.sy, state.sz = sx, sy, sz
    state.lastClampDist = clampDist
    state.lastSigmaXY = sol.sigmaXY
    if state.yaw and sol.yaw and not staleFix and not state.reacquiring then
        local dy = wrapAngle(sol.yaw - state.yaw)
        local ady = abs(dy)
        local yAlpha = ady < 0.028 and 0.10 or (ady < 0.20 and 0.42 or 0.85)
        state.yaw = wrapAngle(state.yaw + dy * yAlpha)
    else
        state.yaw = sol.yaw
    end
    state.pitch = sol.pitch
    state.reacquiring = false
    state.page, state.u, state.v, state.r3reg = pg, u, v, r3reg
    state.floorSnapped = snapped
    state.solveMode = sol.mode
    state.anchorsUsed = sol.anchorsUsed
    state.rmsErr = sol.rmsErr
    state.lastRmsUV = sol.rmsUV
    state.radiusYd = sol.radiusYd
    state.conf = sol.conf
    state.locked = (pg ~= nil and u ~= nil and v ~= nil)
    state.lastFixAt = now
    state.probeTicks = 0
end

local clampedTopScratch = {}
local clampedTopPool = {}
local clampedTopSeen = {}
local clampedCfgScratch = {}

local function collectTopClamped(pobs, now, winSec)
    for k in pairs(clampedTopSeen) do clampedTopSeen[k] = nil end
    local prevN = #clampedTopScratch
    local n = 0
    for i = #pobs, 1, -1 do
        local o = pobs[i]
        if o and o.tx and (now - o.t) <= winSec and o.v > 0.85 and abs(o.u) < 0.92 and not clampedTopSeen[o.nodeId] then
            clampedTopSeen[o.nodeId] = true
            local ddx = state.drX - (o.drX or state.drX)
            local ddy = state.drY - (o.drY or state.drY)
            n = n + 1
            local slot = clampedTopPool[n]
            if not slot then
                slot = {}
                clampedTopPool[n] = slot
            end
            slot.tx = o.tx + ddx
            slot.ty = o.ty + ddy
            slot.tz = o.tz
            slot.u = o.u
            slot.v = o.v
            slot.aspect = o.aspect
            slot.camZoom = o.camZoom
            clampedTopScratch[n] = slot
        end
    end
    for i = n + 1, prevN do
        clampedTopScratch[i] = nil
    end
    return clampedTopScratch
end

local function runClampedSolve(now, d)
    if not (d and d.key) or state.hasDistanceApi then return end
    local staleFix = (not state.locked) or (state.lastFixAt or 0) <= 0 or (now - state.lastFixAt) > FIX_STALE_SEC
    local spd, _, _, _, _, isSecret = readPlayerMotion()
    local anyKey = moveKeys.fwd or moveKeys.autoRun or moveKeys.back or moveKeys.left or moveKeys.right or isDualMouseRun()
    local isMoving = (spd > 0.15) or (isSecret == true and anyKey)
    -- Stationary & already locked: zero nonlinear solves needed (0.00 ms CPU, 0.00 yd drift)!
    if state.locked and not staleFix and not isMoving then return end
    local minDt = (state.locked and not staleFix) and 0.15 or 0.08
    if (state.lastClampedSolveAt or 0) > 0 and (now - state.lastClampedSolveAt) < minDt then return end
    -- Pause clamped2d XY solves while camera is actively rotating (prevents 20-50 yd turn-smear!)
    if (state.lastCamTurnAt or 0) > 0 and (now - state.lastCamTurnAt) < 0.25 then return end

    local pobs = state.clampedPosObs
    if not pobs or #pobs < 6 then return end
    -- Only use clamped2d when unclamped visual stars aren't actively locking
    local freshVis = collectFreshObs(now, 0.70)
    if #freshVis >= 4 then return end

    local minStars = (state.locked and not staleFix and state.solveMode == "clamped2d") and 7 or 6
    local top = collectTopClamped(pobs, now, 0.45)
    local steadyLong = (state.stillSec or 0) >= 0.30 and ((state.lastCamTurnAt or 0) == 0 or (now - state.lastCamTurnAt) >= 0.50)
    if #top < minStars and steadyLong then top = collectTopClamped(pobs, now, 0.75) end
    if #top < minStars then return end

    state.lastClampedSolveAt = now

    local px0, py0, pz0 = state.wx, state.wy, state.wz
    local FH = ns.FloorHeights
    if staleFix and FH and ns.PlayerLocation and ns.PlayerLocation._state then
        local ls = ns.PlayerLocation._state
        if ls.active and ls.key == d.key and ls.freeActive and ls.freeX and ls.freeY then
            px0, py0, pz0 = FH.SceneToWorld(d.key, ls.freeX, ls.freeY, ls.freeZ or 0)
        end
    end
    if not px0 then
        local anc = ns.LocationAnchors and ns.LocationAnchors[d.key]
        if anc and anc.start and FH then
            px0, py0, pz0 = FH.SceneToWorld(d.key, anc.start.x, anc.start.y, anc.start.z)
        else
            px0, py0, pz0 = getDungeonWorldCenter(d.key)
        end
    end

    local priorYaw = (state.clampedYaw and (now - (state.clampedYawAt or 0)) <= 2.0 and state.clampedYaw)
        or state.yaw or state.heading or 0
    local cCfg = clampedCfgScratch
    cCfg.key = d.key
    cCfg.priorX = px0
    cCfg.priorY = py0
    cCfg.priorZ = pz0
    cCfg.priorYaw = priorYaw
    cCfg.priorPitch = (state.pitch and state.pitch < -0.25) and state.pitch or -0.60
    cCfg.prevZ = state.sz
    cCfg.prevPage = state.page
    cCfg.subzonePage = resolveSubzonePageHint(d)
    local sol = GPS.SolveClamped2D(top, cCfg)
    if not sol then return end
    commitSolution(now, d, sol, false, staleFix)
end

local function runWingProbeSolve(now)
    local probe = state.wingProbe
    if not (probe and probe.candidates and #probe.candidates > 0) then return end

    local fresh = collectFreshObs(now, state.hasDistanceApi and OBS_WINDOW_SEC or 0.65)
    if not state.hasDistanceApi and #fresh < 4 then
        fresh = collectFreshObs(now, OBS_WINDOW_SEC)
    end
    local minObs = state.hasDistanceApi and 3 or 4
    if #fresh < minObs then return end

    if not state.hasDistanceApi and state.calTanV and fresh[1] and fresh[1].calSig == state.calSig and fresh[1].aspect then
        local ctV = state.calTanV
        local ctH = ctV * fresh[1].aspect
        for i = 1, #fresh do
            fresh[i].tanHalfV = ctV
            fresh[i].tanHalfH = ctH
        end
    end

    local cx, cy, cz = probe.wx, probe.wy, probe.wz
    if not cx then
        cx, cy, cz = getProbeWorldPrior(probe.candidates)
    end
    local priorYaw = state.yaw or state.heading or 0
    if (state.reacquiring or (state.visAzAt or 0) > (probe.lastSolveAt or 0)) and state.visAz then
        priorYaw = state.visAz
    end

    -- Solve raw world XYZ without clamping to any single wing's floor geometry
    local rawSol = GPS.SolveRobust(fresh, {
        key = nil,
        priorX = cx, priorY = cy, priorZ = cz,
        priorYaw = priorYaw,
        priorPitch = state.pitch or -0.25,
    })

    if not state.hasDistanceApi and #fresh >= 4 then
        local asp = fresh[1] and fresh[1].aspect
        local cSig = fresh[1] and fresh[1].calSig
        if asp and cSig then
            if state.calSig ~= cSig then
                state.calSig = cSig
                state.calTanV = nil
                state.calSamples = 0
            end
            local needCal = (not rawSol) or ((rawSol.rmsUV or 1) > 0.0025) or ((state.calSamples or 0) < 4)
            if needCal then
                local t1 = calibrateTanHalfV(fresh, cx, cy, cz, asp, 2000)
                if t1 then
                    local calFresh = {}
                    for i = 1, #fresh do
                        local o = fresh[i]
                        calFresh[i] = {
                            tx = o.tx, ty = o.ty, tz = o.tz,
                            dist = o.dist, u = o.u, v = o.v,
                            validScreen = o.validScreen, clamped = o.clamped,
                            tanHalfH = t1 * asp, tanHalfV = t1,
                            camZoom = o.camZoom,
                        }
                    end
                    local cSol = GPS.SolveRobust(calFresh, {
                        key = nil,
                        priorX = cx, priorY = cy, priorZ = cz,
                        priorYaw = priorYaw,
                        priorPitch = state.pitch or -0.25,
                        solveFov = (#calFresh >= 5),
                    })
                    if cSol then
                        local solvedTV = cSol.tanHalfV or t1
                        local curRms = (rawSol and rawSol.rmsUV) or 1e9
                        local calRms = cSol.rmsUV or 1e9
                        if (not rawSol) or (calRms < curRms * 0.92) then
                            rawSol = cSol
                            local maxCalRms = (state.calSamples or 0) >= 4 and 0.0025 or ((state.calSamples or 0) >= 3 and 0.0045 or 0.008)
                            if calRms < maxCalRms and solvedTV > 0.15 and solvedTV < 1.45 then
                                if state.calTanV and (state.calSamples or 0) >= 4 then
                                    if abs(solvedTV - state.calTanV) > 0.003 then
                                        state.calTanV = state.calTanV + (solvedTV - state.calTanV) * 0.18
                                    end
                                elseif state.calTanV and (state.calSamples or 0) >= 3 then
                                    state.calTanV = state.calTanV + (solvedTV - state.calTanV) * 0.35
                                else
                                    state.calTanV = solvedTV
                                end
                                state.calSamples = (state.calSamples or 0) + 1
                                if ns.db then
                                    if type(ns.db.gpsCalCache) ~= "table" then ns.db.gpsCalCache = {} end
                                    ns.db.gpsCalCache[cSig] = state.calTanV
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not rawSol and #probe.candidates > 1 then
        local bestFallback, bestErr = nil, huge
        for i = 1, #probe.candidates do
            local kx, ky, kz = getDungeonWorldCenter(probe.candidates[i])
            local candSol = GPS.SolveRobust(fresh, {
                key = nil,
                priorX = kx, priorY = ky, priorZ = kz,
                priorYaw = priorYaw,
                priorPitch = state.pitch or -0.25,
            })
            if candSol then
                local err = candSol.rmsDist or (candSol.rmsUV and candSol.rmsUV * 1000) or 999
                if err < bestErr then
                    bestErr = err
                    bestFallback = candSol
                end
            end
        end
        rawSol = bestFallback
    end

    if not rawSol then return end
    state.probeTicks = 0
    state.reacquiring = false
    if rawSol.yaw then state.yaw = rawSol.yaw end
    if rawSol.pitch then state.pitch = rawSol.pitch end
    probe.lastSolveAt = now

    if rawSol.mode == "visual" and (rawSol.rmsUV or 1) > 0.0040 then
        return
    end
    probe.wx, probe.wy, probe.wz = rawSol.wx, rawSol.wy, rawSol.wz

    local matchedKey, bestScore, margin = GPS.DetectWingFromWorld(
        probe.candidates, rawSol.wx, rawSol.wy, rawSol.wz
    )
    if not matchedKey then
        probe.lastKey = nil
        probe.hits = 0
        return
    end
    if probe.lastKey == matchedKey then
        probe.hits = (probe.hits or 0) + 1
    else
        probe.lastKey = matchedKey
        probe.hits = 1
    end
    local instant = (bestScore or 999) <= 18.0 and (margin or 0) >= 35.0
    if instant or probe.hits >= 2 then
        local cb = probe.onMatch
        GPS.StopWingProbe()
        if type(cb) == "function" then
            pcall(cb, matchedKey)
        end
    end
end

local function onTick(_, elapsed)
    if not state.active then
        if driverFrame then driverFrame:Hide() end
        return
    end
    local d = ns.state and ns.state.current
    local activeKey = state.dungeonKey
    if state.probing then
        local probe = state.wingProbe
        local enabled = ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false
        if not (probe and enabled and d == nil and activeKey) then
            GPS.StopWingProbe()
            return
        end
        if probe.hadPending and not (ns.state and ns.state.detectionPending) then
            GPS.StopWingProbe()
            return
        end
    elseif not (d and d.key == activeKey and isAnyMapVisible()) then
        GPS.Deactivate()
        return
    end

    local now = safeNow()
    local curAcc = type(rawget(driverFrame, "acc")) == "number" and driverFrame.acc or 0
    local curDrAcc = type(rawget(driverFrame, "drAcc")) == "number" and driverFrame.drAcc or 0
    driverFrame.acc = curAcc + (elapsed or 0.05)
    driverFrame.drAcc = curDrAcc + (elapsed or 0.05)
    local calibrating = (not state.hasDistanceApi) and (state.calSamples or 0) < 4
    local lastMoving = (state.lastSpeed or 0) > 0.05
    local interval = (lastMoving or not state.locked or state.reacquiring or calibrating or state.probing) and ACTIVE_TICK_MOVING or ACTIVE_TICK_IDLE
    if driverFrame.drAcc < 0.030 and driverFrame.acc < interval then return end
    driverFrame.drAcc = 0
    local spd, facing, isMoving = updateDeadReckoning(now)
    interval = (isMoving or not state.locked or state.reacquiring or calibrating or state.probing) and ACTIVE_TICK_MOVING or ACTIVE_TICK_IDLE
    if driverFrame.acc < interval then return end
    driverFrame.acc = 0

    -- Passive coexistence mode: another tracking addon owns C_SuperTrack TaxiNode sweeps.
    -- Observe its active TaxiNode read-only without ever calling SetSuperTrackedMapPin,
    -- UNLESS the pin stays frozen on the exact same node for >= PASSIVE_STALE_SEC (stale/idle leftover pin -> take over!).
    if state.passive then
        local extNode = readExternalTaxiNode()
        if extNode then
            if not state.armedNode or state.armedNode.id ~= extNode.id then
                state.armedNode = extNode
                state.passiveLastNodeAt = now
                state.passiveLastChangeAt = now
            end
            local rec = sampleArmedNode(now)
            if type(rec) == "table" then
                state.obs[#state.obs + 1] = rec
                if #state.obs > MAX_OBS then table_remove(state.obs, 1) end
                if state.probing then
                    runWingProbeSolve(now)
                    if not state.active then return end
                else
                    runSolve(now, d)
                end
            end
            if (now - (state.passiveLastChangeAt or now)) < PASSIVE_STALE_SEC then
                return
            end
            -- Pin stayed frozen on a single node without sweeping -> no active external sweeper; take over!
            state.passive = false
            state.savedTrack = { kind = "none" }
            suppressVisualFrame()
            state.sweepList = buildSweepConstellation(activeKey, facing)
            state.sweepIdx = 1
            if #state.sweepList > 0 then armNode(state.sweepList[1]) end
            return
        end
        -- External tracker stopped sweeping TaxiNodes: check if safe to resume active sweep
        if (now - (state.passiveLastNodeAt or 0)) >= 2.5 then
            local stType = safeNum(C_SuperTrack and C_SuperTrack.GetHighestPrioritySuperTrackingType)
            if stType == SUPER_TYPE_NONE or stType == SUPER_TYPE_QUEST or stType == nil then
                state.passive = false
                state.savedTrack = stType == SUPER_TYPE_QUEST
                    and { kind = "quest", questID = safeNum(C_SuperTrack.GetSuperTrackedQuestID) }
                    or { kind = "none" }
                suppressVisualFrame()
                state.sweepList = buildSweepConstellation(activeKey, facing)
                state.sweepIdx = 1
                if #state.sweepList > 0 then armNode(state.sweepList[1]) end
            end
        end
        return
    end

    -- If Blizzard ever restricts SetSuperTrackedMapPin during InCombatLockdown,
    -- keep dead-reckoning + 3D walkable clamping running smoothly without calling protected SuperTrack APIs!
    if not state.passive and isSuperTrackCombatBlocked() then
        return
    end

    -- 1) Read currently armed anchor
    local rec = sampleArmedNode(now)
    if rec == "blocked" then
        return
    elseif rec == "stale" then
        -- Wait one more tick for C_Navigation to refresh
        return
    elseif rec == "clamped" then
        -- Anchor is valid but currently off-screen (behind camera or above top edge when looking down).
        -- Under steep downward pitch, solve live 2D bearing triangulation directly from top-edge clamped beacons!
        state.probeTicks = 0
        if not state.probing and d then
            local stationaryLocked = state.locked and not isMoving
                and (state.lastFixAt or 0) > 0 and (now - state.lastFixAt) <= FIX_STALE_SEC
            if stationaryLocked then
                -- Standing completely still while looking down: freeze exact XYZ (0.00 yd drift, 0 solver CPU),
                -- smoothly track 360-deg camera heading arrow, and keep lock alive while live clamped stars stream!
                if state.clampedYaw and state.clampedYawAt == now then
                    state.yaw = state.clampedYaw
                    state.heading = state.clampedYaw
                    state.lastFixAt = now
                    state.reacquiring = false
                end
            else
                runClampedSolve(now, d)
            end
        end
        state.clampedStreak = (state.clampedStreak or 0) + 1
        local hasFreshCYaw = state.clampedYaw and (state.clampedYawAt or 0) > 0 and (now - state.clampedYawAt) <= 1.8
        local clampedLocked = state.locked and state.solveMode == "clamped2d"
            and state.lastFixAt and (now - state.lastFixAt) <= FIX_STALE_SEC
        local needExplore = (not clampedLocked) and (
            (not state.reacquiring and state.clampedStreak >= 4)
            or (state.reacquiring and not hasFreshCYaw and state.clampedStreak >= 10)
        )
        if needExplore and not state.sweepExploratory then
            state.clampedStreak = 0
            state.reacquiring = true
            state.visAz = nil
            state.visAzAt = 0
            state.obs = {}
            state.lastNodeUV = {}
            state.sweepList = buildSweepConstellation(activeKey, nil, true)
            state.sweepIdx = 0
        end
    elseif rec then
        state.clampedStreak = 0
        local firstUnclamped = state.reacquiring and #(state.obs or {}) == 0
        state.obs[#state.obs + 1] = rec
        if #state.obs > MAX_OBS then
            table_remove(state.obs, 1)
        end
        if state.probing then
            runWingProbeSolve(now)
            if not state.active then return end
        else
            runSolve(now, d)
        end
        if (state.sweepExploratory or firstUnclamped) and rec.validScreen and not rec.clamped and state.visAz then
            -- Found camera direction from discovery/hybrid sweep: immediately focus all 14 slots onto visible cone!
            state.sweepList = buildSweepConstellation(activeKey, facing, false, state.visAz)
            state.sweepIdx = 0
        end
    else
        state.probeTicks = state.probeTicks + 1
        if state.probeTicks >= PROBE_TIMEOUT_TICKS then
            -- Repeated consecutive TaxiNode probes returned zero data -> pause with session backoff & restore quest
            markApiBlocked(now, "probe_timeout")
            return
        end
    end

    -- 2) Arm next anchor in adaptive constellation
    state.sweepIdx = state.sweepIdx + 1
    if state.sweepIdx > #state.sweepList then
        state.sweepList = buildSweepConstellation(activeKey, facing)
        state.sweepIdx = 1
    end
    if #state.sweepList == 0 then
        markApiBlocked(now, "no_anchors")
        return
    end
    armNode(state.sweepList[state.sweepIdx])
end

function GPS.Deactivate(keepYielded)
    local wasActive = state.active
    local wasPassive = state.passive
    state.active = false
    state.passive = false
    state.probing = false
    state.locked = false
    state.armedNode = nil
    state.obs = {}
    state.pendingJump = nil
    state.yaw = nil
    state.reacquiring = false
    state.visAz = nil
    state.visAzAt = 0
    state.clampedYaw = nil
    state.clampedYawAt = 0
    state.clampedObs = {}
    state.clampedPosObs = {}
    state.lastNodeUV = {}
    state.lastPosNodeUV = {}
    state.lastCamTurnAt = 0
    state.lastSolveAt = 0
    state.lastClampedSolveAt = 0
    state.lastCalTryAt = 0
    state.clampedStreak = 0
    state.sweepExploratory = false
    if driverFrame then
        driverFrame:Hide()
        driverFrame.acc = 0
    end
    if wasActive and not wasPassive then
        if not keepYielded then
            restoreSuperTrack()
        else
            state.savedTrack = nil
        end
        restoreVisualFrame()
    end
end

function GPS.StopWingProbe()
    local had = state.wingProbe ~= nil
    state.wingProbe = nil
    if had and state.active and state.probing then
        state.probing = false
        GPS.Deactivate(false)
    else
        state.probing = false
    end
end

function GPS.StartWingProbe(candidates, onMatch)
    local keys, seen = {}, {}
    if type(candidates) == "table" then
        for i = 1, #candidates do
            local c = candidates[i]
            local k = type(c) == "table" and c.key or (type(c) == "string" and c or nil)
            if k and not seen[k] then
                seen[k] = true
                keys[#keys + 1] = k
            end
        end
    end
    if #keys == 0 then
        GPS.StopWingProbe()
        return false
    end
    local FH = ns.FloorHeights
    local primaryKey = nil
    for i = 1, #keys do
        if FH and FH.Has and FH.Has(keys[i]) then
            primaryKey = keys[i]
            break
        end
    end
    if not primaryKey then
        GPS.StopWingProbe()
        return false
    end

    local cur = state.wingProbe
    local same = cur and cur.candidates and (#cur.candidates == #keys)
    if same then
        for i = 1, #keys do
            if cur.candidates[i] ~= keys[i] then
                same = false
                break
            end
        end
    end
    local hasPending = (ns.state and ns.state.detectionPending ~= nil) and true or false
    if same then
        cur.onMatch = onMatch
        cur.hadPending = cur.hadPending or hasPending
    else
        state.wingProbe = {
            candidates = keys,
            primaryKey = primaryKey,
            onMatch = onMatch,
            startedAt = safeNow(),
            hadPending = hasPending,
            lastKey = nil,
            hits = 0,
            lastSolveAt = 0,
            wx = nil, wy = nil, wz = nil,
        }
    end
    return GPS.SyncActive()
end

function GPS.SyncActive()
    installMoveHooks()
    local d = ns.state and ns.state.current
    local enabled = ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false
    if state.wingProbe then
        local leftInstance = false
        if type(IsInInstance) == "function" and safeBool(IsInInstance) == false then
            leftInstance = true
        elseif type(ns.InstanceInfo) == "function" then
            local _, itype = ns.InstanceInfo()
            if itype == "none" then leftInstance = true end
        end
        if (not enabled) or d ~= nil or leftInstance
            or (state.wingProbe.hadPending and not (ns.state and ns.state.detectionPending)) then
            GPS.StopWingProbe()
        end
    end
    local probing = (state.wingProbe ~= nil) and (d == nil)
    local targetKey = d and d.key or (probing and state.wingProbe.primaryKey or nil)
    local supported = targetKey and ns.FloorHeights and ns.FloorHeights.Has(targetKey)
    if state.apiBlocked and (state.apiRetryAt or 0) > 0 and safeNow() >= state.apiRetryAt then
        state.apiBlocked = false
        state.apiRetryAt = 0
        state.probeTicks = 0
        state.secretReadCount = 0
        state.pinIgnoredCount = 0
        state.armFailCount = 0
    end
    local want = enabled and supported and (probing or isAnyMapVisible()) and apiAvailable()
        and (not state.yielded) and (not state.apiBlocked)

    if not want then
        if state.active then
            GPS.Deactivate(false)
        end
        if not supported then
            state.dungeonKey = nil
            state.wx, state.wy, state.wz = nil, nil, nil
            state.sx, state.sy, state.sz = nil, nil, nil
            state.page, state.u, state.v = nil, nil, nil
            state.yielded = false
            state.yieldReason = nil
        end
        return false
    end

    if state.active and state.dungeonKey == targetKey and state.probing == probing then
        return true
    end

    if state.active then
        GPS.Deactivate(false)
    end

    -- Snapshot existing SuperTrack & check for external conflict before acquiring
    local snap, conflict = snapshotSuperTrack()
    if conflict then
        state.yielded = true
        state.yieldReason = conflict
        return false
    end

    state.savedTrack = (snap and snap.kind ~= "passive") and snap or nil
    state.passive = (snap and snap.kind == "passive") and true or false
    local syncNow = safeNow()
    state.passiveLastNodeAt = syncNow
    state.passiveLastChangeAt = syncNow
    state.dungeonKey = targetKey
    state.probing = probing
    state.active = true
    state.locked = false
    state.obs = {}
    state.probeTicks = 0
    state.pendingJump = nil
    state.lastReadNodeId = nil
    state.lastReadDist, state.lastReadU, state.lastReadV = nil, nil, nil
    state.staleSkips = 0
    state.hasDistanceApi = false
    state.hasScreenApi = false
    state.visAz = nil
    state.visAzAt = 0
    state.clampedYaw = nil
    state.clampedYawAt = 0
    state.clampedObs = {}
    state.clampedPosObs = {}
    state.reacquiring = false
    state.lastNodeUV = {}
    state.lastPosNodeUV = {}
    state.lastCamTurnAt = 0
    state.lastSolveAt = 0
    state.lastClampedSolveAt = 0
    state.lastCalTryAt = 0
    state.sweepExploratory = false
    state.drX, state.drY, state.drAt = 0, 0, safeNow()
    state.wx, state.wy, state.wz = nil, nil, nil
    state.sx, state.sy, state.sz = nil, nil, nil
    state.page, state.u, state.v, state.r3reg = nil, nil, nil, nil

    if state.passive then
        state.armedNode = snap.node
        if driverFrame then
            driverFrame.acc = 0
            driverFrame:Show()
        end
        return true
    end

    local _, facing = readPlayerMotion()
    state.sweepList = buildSweepConstellation(targetKey, facing)
    state.sweepIdx = 1
    if #state.sweepList == 0 then
        GPS.Deactivate(false)
        return false
    end

    suppressVisualFrame()
    armNode(state.sweepList[1])
    if driverFrame then
        driverFrame.acc = 0
        driverFrame:Show()
    end
    return true
end

function GPS.Resume()
    state.yielded = false
    state.yieldReason = nil
    state.apiBlocked = false
    state.apiBlockedPermanent = false
    state.apiBlockCount = 0
    state.apiBlockReason = nil
    state.apiRetryAt = 0
    state.armFailCount = 0
    state.secretReadCount = 0
    state.pinIgnoredCount = 0
    state.kfVarXY = 64.0
    state.kfVarZ = 36.0
    state.rejected = {}
    state.failCounts = {}
    state.goodNodes = {}
    state.clampedAt = {}
    state.unclampedAt = {}
    state.lastNodeUV = {}
    state.lastPosNodeUV = {}
    state.clampedYaw = nil
    state.clampedYawAt = 0
    state.clampedObs = {}
    state.clampedPosObs = {}
    state.lastCamTurnAt = 0
    state.lastSolveAt = 0
    state.lastClampedSolveAt = 0
    state.lastCalTryAt = 0
    state.reacquiring = false
    state.visAz = nil
    state.visAzAt = 0
    state.hasDistanceApi = false
    state.hasScreenApi = false
    return GPS.SyncActive()
end

function GPS.SeedFromAnchor(key, sx, sy, sz, page)
    if not key or state.dungeonKey ~= key then return false end
    if type(sx) ~= "number" or type(sy) ~= "number" or sx ~= sx or sy ~= sy then return false end
    sz = (type(sz) == "number" and sz == sz) and sz or 0
    local FH = ns.FloorHeights
    if not (FH and FH.SceneToWorld) then return false end
    local wx, wy, wz = FH.SceneToWorld(key, sx, sy, sz)
    if not (wx and wy and wz) then return false end

    local now = safeNow()
    local fixAge = (state.lastFixAt and state.lastFixAt > 0) and max(0, now - state.lastFixAt) or huge
    local dist3 = huge
    if state.wx and state.wy and state.wz then
        local dx, dy, dz = wx - state.wx, wy - state.wy, wz - state.wz
        dist3 = sqrt(dx * dx + dy * dy + dz * dz)
    end

    local keepDist = (state.solveMode == "clamped2d") and 22.0 or 35.0
    if state.locked and fixAge <= 2.0 and dist3 <= keepDist then
        return false
    end

    local wasLocked = state.locked == true
    state.wx, state.wy, state.wz = wx, wy, wz
    state.sx, state.sy, state.sz = sx, sy, sz
    state.pendingJump = nil
    state.kfVarXY = max(state.kfVarXY or 64.0, 144.0)
    state.kfVarZ = max(state.kfVarZ or 36.0, 64.0)
    state.seedAt = now

    if FH.SceneToPage then
        local spg, su, sv, sr3 = FH.SceneToPage(key, sx, sy, sz, page or state.page)
        state.page = page or spg or state.page
        if su and sv then
            state.u, state.v, state.r3reg = su, sv, sr3
        end
    else
        state.page = page or state.page
    end

    local unlockDist = (state.solveMode == "clamped2d") and 25.0 or 45.0
    if wasLocked and (dist3 > unlockDist or fixAge > FIX_STALE_SEC) then
        state.lastFixAt = 0
        state.locked = false
        -- Flush pre-anchor star/clamped buffers so stale observations from a drifted fix
        -- cannot immediately re-lock IndoorGPS back to the wrong room.
        state.obs = {}
        state.clampedPosObs = {}
        state.lastReadNodeId = nil
        state.lastSolveAt = now
        state.lastClampedSolveAt = now
    end
    return true
end

function GPS.ResetForDungeon(key)
    if key ~= nil and state.wingProbe then
        GPS.StopWingProbe()
    end
    if state.dungeonKey ~= key then
        if state.active then GPS.Deactivate(false) end
        state.dungeonKey = key
        state.yielded = false
        state.yieldReason = nil
        state.apiBlocked = false
        state.apiBlockedPermanent = false
        state.apiBlockCount = 0
        state.apiBlockReason = nil
        state.apiRetryAt = 0
        state.armFailCount = 0
        state.secretReadCount = 0
        state.pinIgnoredCount = 0
        state.kfVarXY = 64.0
        state.kfVarZ = 36.0
        state.seedAt = 0
        state.wx, state.wy, state.wz = nil, nil, nil
        state.sx, state.sy, state.sz = nil, nil, nil
        state.page, state.u, state.v, state.r3reg = nil, nil, nil, nil
        state.locked = false
    end
end

function GPS.GetEstimate(d)
    if state.probing then return nil end
    if not (d and state.active and state.locked and state.dungeonKey == d.key) then
        return nil
    end
    local now = safeNow()
    if state.lastFixAt <= 0 or (now - state.lastFixAt) > FIX_STALE_SEC then
        return nil
    end
    if not (state.page and state.u and state.v and state.sx and state.sy and state.sz) then
        return nil
    end

    -- Compute 2D/3D facing unit vectors from player facing (or camera yaw)
    local hdg = state.heading or state.yaw or 0
    -- World forward = (cos hdg, sin hdg, 0); scene = (-wx, -wy, wz) -> scene dir = (-cos hdg, -sin hdg, 0)
    local dirX, dirY, dirZ = -cos(hdg), -sin(hdg), 0
    local dirU, dirV = 0, -1
    local FH = ns.FloorHeights
    local fd = FH and FH.Get(d.key)
    local pm = fd and fd.pageMeta and fd.pageMeta[state.page]
    if pm and pm.proj then
        local pr = pm.proj
        local du = pr[1] * dirX + pr[2] * dirY
        local dv = pr[4] * dirX + pr[5] * dirY
        local dlen = sqrt(du * du + dv * dv)
        if dlen > 1e-6 then
            dirU, dirV = du / dlen, dv / dlen
        end
    end

    estOut.active = true
    estOut.locked = true
    estOut.source = "gps3d"
    estOut.page = state.page
    estOut.r3reg = state.r3reg
    estOut.u = state.u
    estOut.v = state.v
    estOut.x = state.sx
    estOut.y = state.sy
    estOut.z = state.sz
    estOut.wx = state.wx
    estOut.wy = state.wy
    estOut.wz = state.wz
    estOut.dirU = dirU
    estOut.dirV = dirV
    estOut.dirX = dirX
    estOut.dirY = dirY
    estOut.dirZ = dirZ
    estOut.heading = hdg
    estOut.conf = state.conf
    estOut.radiusYd = state.radiusYd
    estOut.floorSnapped = state.floorSnapped
    estOut.mode = state.solveMode
    estOut.anchorsUsed = state.anchorsUsed
    estOut.rmsErr = state.rmsErr
    estOut.updatedAt = state.lastFixAt
    return estOut
end

function GPS.GetStatus()
    local goodCnt, rejCnt = 0, 0
    for _ in pairs(state.goodNodes) do goodCnt = goodCnt + 1 end
    for _ in pairs(state.rejected) do rejCnt = rejCnt + 1 end
    local now = safeNow()
    local fixAge = (state.lastFixAt and state.lastFixAt > 0) and max(0, now - state.lastFixAt) or 999
    local freshLock = state.locked == true and fixAge <= FIX_STALE_SEC
    statusOut.enabled = not (ns.db and ns.db.indoorGps == false)
    statusOut.active = state.active
    statusOut.probing = state.probing == true
    statusOut.passive = state.passive == true
    statusOut.locked = freshLock
    statusOut.reacquiring = state.reacquiring == true
    statusOut.fixAge = fixAge
    statusOut.yielded = state.yielded
    statusOut.yieldReason = state.yieldReason
    local missing = not apiAvailable()
    statusOut.apiBlocked = state.apiBlocked or state.apiBlockedPermanent == true or missing
    statusOut.apiBlockedPermanent = state.apiBlockedPermanent == true or missing
    statusOut.apiBlockReason = missing and "no_api" or state.apiBlockReason
    statusOut.combatProtected = state.combatSuperTrackBlocked == true
    statusOut.kfStdXY = sqrt(max(0, state.kfVarXY or 0))
    statusOut.sigmaXY = state.lastSigmaXY
    statusOut.clampDist = state.lastClampDist or 0
    statusOut.dungeonKey = state.dungeonKey
    statusOut.mode = state.solveMode
    statusOut.anchorsUsed = state.anchorsUsed
    statusOut.goodNodes = goodCnt
    statusOut.rejectedNodes = rejCnt
    statusOut.hasDist = state.hasDistanceApi == true
    statusOut.hasScreen = state.hasScreenApi == true
    statusOut.lastDist = state.lastReadDist
    statusOut.lastValidScreen = state.lastValidScreen
    statusOut.lastClamped = state.lastClamped
    statusOut.obsCount = state.obs and #state.obs or 0
    statusOut.probeTicks = state.probeTicks or 0
    statusOut.rmsErr = state.rmsErr
    statusOut.wx, statusOut.wy, statusOut.wz = state.wx, state.wy, state.wz
    statusOut.sx, statusOut.sy, statusOut.sz = state.sx, state.sy, state.sz
    statusOut.page = state.page
    statusOut.floorSnapped = state.floorSnapped
    return statusOut
end

function GPS.DiagString()
    local stType = safeNum(C_SuperTrack and C_SuperTrack.GetHighestPrioritySuperTrackingType)
    local pType, pId = nil, nil
    if C_SuperTrack and type(C_SuperTrack.GetSuperTrackedMapPin) == "function" then
        pType, pId = safeTwoNums(C_SuperTrack.GetSuperTrackedMapPin)
    end
    local nav = not navigationReserved() and C_Navigation or nil
    local navD = safeNum(nav and nav.GetDistance)
    local vScr = safeBool(nav and nav.HasValidScreenPosition)
    local clmp = safeBool(nav and nav.WasClampedToScreen)
    local nfOk, nf = false, nil
    if nav and type(nav.GetFrame) == "function" then
        nfOk, nf = pcall(nav.GetFrame)
    end
    local ncx, ncy, nfSc = nil, nil, nil
    if nfOk and type(nf) == "table" and type(nf.GetCenter) == "function" then
        ncx, ncy = safeTwoNums(nf.GetCenter, nf)
        nfSc = nf.GetEffectiveScale and safeNum(nf.GetEffectiveScale, nf) or nil
    end
    local w, h, _, _, curTanV = readCameraParams()
    local st = GPS.GetStatus()
    return ("GPS diag: api=%s act=%s lock=%s(%s,%da,age=%.1fs) pass=%s reacq=%s yld=%s(%s) blk=%s(%s) | curPin=(%s,%s) navD=%s vScr=%s clmp=%s ctr=(%s,%s) nfSc=%s wh=(%.0f,%.0f) | tanV=%.4f(cal=%d) rmsUV=%s kf=%.1f clp=%.1f snap=%s xy=(%s,%s) z=%s yaw=%s cyaw=%s obs=%d good=%d"):format(
        tostring(apiAvailable()), tostring(st.active), tostring(st.locked), tostring(st.mode or "-"), st.anchorsUsed or 0, st.fixAge or 999,
        tostring(st.passive), tostring(st.reacquiring), tostring(st.yielded), tostring(st.yieldReason or "-"),
        tostring(st.apiBlocked), tostring(st.apiBlockReason or "-"),
        tostring(pType), tostring(pId),
        tostring(navD), tostring(vScr), tostring(clmp),
        ncx and ("%.1f"):format(ncx) or "nil", ncy and ("%.1f"):format(ncy) or "nil",
        nfSc and ("%.2f"):format(nfSc) or "nil", w or 0, h or 0,
        curTanV or 0, state.calSamples or 0,
        state.lastRmsUV and ("%.4f"):format(state.lastRmsUV) or "-",
        st.kfStdXY or 0, st.clampDist or 0,
        tostring(state.floorSnapped),
        state.sx and ("%.1f"):format(state.sx) or "-", state.sy and ("%.1f"):format(state.sy) or "-",
        state.sz and ("%.1f"):format(state.sz) or "-",
        state.yaw and ("%.2f"):format(state.yaw) or "nil",
        (state.clampedYaw and (safeNow() - (state.clampedYawAt or 0)) <= 2.5) and ("%.2f"):format(state.clampedYaw) or "nil",
        st.obsCount or 0, st.goodNodes or 0
    )
end

-- Test hooks (for offline Lua 5.1 regression tests)
function GPS._SetForceVisible(on)
    state.forceVisible = on == true
end

function GPS._ResetCalibrationCache()
    state.calTanV = nil
    state.calSig = nil
    state.calSamples = 0
    camCache.fovDeg = nil
    camCache.fovAt = 0
    camCache.lastFov = -1
end

function GPS._Tick(elapsed)
    onTick(driverFrame, elapsed or 0.05)
end

function GPS._HandleEvent(event, arg1, arg2)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local fnName = (type(arg2) == "string" and isReadable(arg2)) and arg2 or ((type(arg1) == "string" and isReadable(arg1)) and arg1 or "")
        -- The game often names only the addon and calls the function "UNKNOWN()".
        local ours = state.active and type(arg1) == "string" and isReadable(arg1) and arg1 == ADDON_NAME
            and fnName:find("UNKNOWN", 1, true) ~= nil
        if ours or fnName:find("SuperTrack", 1, true) or fnName:find("Navigation", 1, true) then
            if isCombatLocked() then
                state.combatSuperTrackBlocked = true
            elseif state.active then
                markApiBlocked(safeNow(), "action_blocked") -- puts the player's own marker back first
                if not ours and ns.db then ns.db.gpsBlockedBuild = buildName() end
            end
        end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        if not state.active and (state.savedTrack or state.savedFrameAlpha ~= nil) then
            restoreSuperTrack()
            restoreVisualFrame()
        elseif state.active and state.combatSuperTrackBlocked then
            if state.passive and state.savedFrameAlpha ~= nil then
                restoreVisualFrame()
            end
            GPS.SyncActive()
        elseif state.active and state.passive and state.savedFrameAlpha ~= nil then
            restoreVisualFrame()
        end
        return
    end
    if event == "SUPER_TRACKING_CHANGED" then
        if state.internalDepth > 0 then return end
        if state.active then
            local stType = safeNum(C_SuperTrack and C_SuperTrack.GetHighestPrioritySuperTrackingType)
            local pType, pId = nil, nil
            if C_SuperTrack and type(C_SuperTrack.GetSuperTrackedMapPin) == "function" then
                pType, pId = safeTwoNums(C_SuperTrack.GetSuperTrackedMapPin)
            end
            local isOurs = state.armedNode and pType == PIN_TYPE_TAXI
                and (pId == state.armedNode.id or pId == state.prevArmedId)
                and (stType == nil or stType == SUPER_TYPE_MAP_PIN)
            if not isOurs and state.armedNode and (safeNow() - (state.armedAt or 0)) <= ARM_GRACE_SEC
                and (stType == nil or stType == SUPER_TYPE_MAP_PIN)
                and (pType == nil or pType == PIN_TYPE_TAXI) then
                -- Grace window for asynchronous SUPER_TRACKING_CHANGED fired by our own SetSuperTrackedMapPin
                isOurs = true
            end
            if not isOurs then
                local extNode = (pType == PIN_TYPE_TAXI and pId) and taxiNodeById(pId) or nil
                if extNode and (stType == nil or stType == SUPER_TYPE_MAP_PIN) then
                    -- Another addon is sweeping TaxiNodes: switch cleanly to passive read-only coexistence!
                    if not state.passive then
                        state.passive = true
                        state.savedTrack = nil
                        restoreVisualFrame()
                    end
                    local now = safeNow()
                    if not state.armedNode or state.armedNode.id ~= extNode.id then
                        state.passiveLastChangeAt = now
                    end
                    state.armedNode = extNode
                    state.passiveLastNodeAt = now
                    if state.probing and state.wingProbe then
                        updateDeadReckoning(now)
                        local rec = sampleArmedNode(now)
                        if type(rec) == "table" then
                            state.obs[#state.obs + 1] = rec
                            if #state.obs > MAX_OBS then table_remove(state.obs, 1) end
                            runWingProbeSolve(now)
                        end
                    else
                        local d = ns.state and ns.state.current
                        if d and d.key == state.dungeonKey then
                            updateDeadReckoning(now)
                            local rec = sampleArmedNode(now)
                            if type(rec) == "table" then
                                state.obs[#state.obs + 1] = rec
                                if #state.obs > MAX_OBS then table_remove(state.obs, 1) end
                                runSolve(now, d)
                            end
                        end
                    end
                elseif state.passive and (stType == SUPER_TYPE_NONE or stType == SUPER_TYPE_QUEST) then
                    -- External tracker released SuperTrack: stay active & let onTick/SyncActive resume
                    state.armedNode = nil
                else
                    state.yielded = true
                    state.yieldReason = "external_change"
                    GPS.Deactivate(true)
                    if ns.PlayerLocation and ns.PlayerLocation.OnGPSStateChanged then
                        ns.PlayerLocation.OnGPSStateChanged()
                    end
                end
            end
        elseif state.yielded then
            -- If user cleared external waypoint/pin (or returned to normal quest / another tracker's TaxiNode), resume!
            local stType = safeNum(C_SuperTrack and C_SuperTrack.GetHighestPrioritySuperTrackingType)
            local extNode = readExternalTaxiNode()
            local hasWp = C_Map and safeBool(C_Map.HasUserWaypoint)
            if (stType == SUPER_TYPE_NONE or stType == nil or (stType == SUPER_TYPE_QUEST and not hasWp))
                or (stType == SUPER_TYPE_MAP_PIN and extNode) then
                state.yielded = false
                state.yieldReason = nil
                GPS.SyncActive()
            end
        end
    elseif event == "USER_WAYPOINT_UPDATED" then
        if state.active and C_Map and safeBool(C_Map.HasUserWaypoint) then
            local deferredPinId = nil
            if not state.passive and type(C_SuperTrack) == "table" then
                local stType = safeNum(C_SuperTrack.GetHighestPrioritySuperTrackingType)
                local pType, pId = nil, nil
                if type(C_SuperTrack.GetSuperTrackedMapPin) == "function" then
                    pType, pId = safeTwoNums(C_SuperTrack.GetSuperTrackedMapPin)
                end
                local armedId = state.armedNode and state.armedNode.id or nil
                if pType == PIN_TYPE_TAXI and pId ~= nil
                    and (pId == armedId or pId == state.prevArmedId)
                    and (stType == nil or stType == SUPER_TYPE_MAP_PIN) then
                    if isSuperTrackCombatBlocked() then
                        deferredPinId = pId
                    else
                        state.internalDepth = state.internalDepth + 1
                        if type(C_SuperTrack.ClearAllSuperTracked) == "function" then
                            pcall(C_SuperTrack.ClearAllSuperTracked)
                        end
                        if type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
                            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
                        end
                        state.internalDepth = max(0, state.internalDepth - 1)
                    end
                end
            end
            state.yielded = true
            state.yieldReason = "user_waypoint"
            GPS.Deactivate(true)
            if deferredPinId ~= nil then
                state.savedTrack = { kind = "user_waypoint", pinId = deferredPinId }
            end
            if ns.PlayerLocation and ns.PlayerLocation.OnGPSStateChanged then
                ns.PlayerLocation.OnGPSStateChanged()
            end
        elseif state.yielded and state.yieldReason == "user_waypoint"
            and C_Map and safeBool(C_Map.HasUserWaypoint) == false then
            state.yielded = false
            state.yieldReason = nil
            GPS.SyncActive()
        end
    elseif event == "CVAR_UPDATE" then
        if arg1 == "cameraFov" then
            camCache.fovDeg = nil
            camCache.fovAt = 0
        end
        return
    elseif event == "PLAYER_LOGOUT" then
        if state.active then
            GPS.Deactivate(false)
        end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        GPS.SyncActive()
    end
end

-- Initialize frames safely
if type(CreateFrame) == "function" then
    driverFrame = CreateFrame("Frame")
    driverFrame.acc = 0
    driverFrame.drAcc = 0
    driverFrame:Hide()
    driverFrame:SetScript("OnUpdate", onTick)

    eventFrame = CreateFrame("Frame")
    eventFrame:SetScript("OnEvent", function(_, event, a1, a2)
        pcall(GPS._HandleEvent, event, a1, a2)
    end)
    for _, ev in ipairs({
        "SUPER_TRACKING_CHANGED",
        "USER_WAYPOINT_UPDATED",
        "ADDON_ACTION_BLOCKED",
        "ADDON_ACTION_FORBIDDEN",
        "PLAYER_REGEN_ENABLED",
        "CVAR_UPDATE",
        "PLAYER_LOGOUT",
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED_NEW_AREA",
    }) do
        pcall(eventFrame.RegisterEvent, eventFrame, ev)
    end
end
