local _, ns = ...
local type, pairs, ipairs, tonumber, tostring = type, pairs, ipairs, tonumber, tostring
local math_sqrt, math_max, math_min, math_abs, math_exp, math_floor =
    math.sqrt, math.max, math.min, math.abs, math.exp, math.floor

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
local BROADCAST_HEARTBEAT = 8.0
local BROADCAST_MOVE_THRESHOLD = 6.0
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
    manualLockUntil = 0,
    dirtyVisual = false,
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

local function safePlayerInCombat()
    if type(UnitAffectingCombat) == "function" then
        return ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitAffectingCombat, "player"))
    end
    return (ns.state and ns.state.inCombat == true) or false
end

local function hasNpcOrPack(anchors, nid)
    if not anchors or not nid then return false end
    if anchors.npcs and anchors.npcs[nid] then return true end
    if anchors.packs and anchors.packs[nid] then return true end
    return false
end

local function getStepMatchers(d, anchors)
    if not d or not anchors or not anchors.steps then return nil end
    if anchors._stepMatch then return anchors._stepMatch end
    local byName, byQuest, byLoot = {}, {}, {}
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

    local m = { byName = byName, byQuest = byQuest, byLoot = byLoot }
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
        return sid, anchors.steps[sid]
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

local function maybeBroadcast(now, force)
    if not state.active or state.dead or not state.key then return end
    if not ns.db or ns.db.showPlayerLoc == false or ns.db.sharePlayerLoc == false then return end
    local ch = resolveGroupChannel()
    if not ch then return end
    local dt = now - (state.lastBroadcastAt or 0)
    if not force and dt < BROADCAST_MIN_INTERVAL then return end
    local moved = (state.leg ~= state.lastBroadcastLeg)
        or (math_abs(state.distYd - state.lastBroadcastDist) >= BROADCAST_MOVE_THRESHOLD)
    if not force and not moved and dt < BROADCAST_HEARTBEAT then return end
    if not ensurePrefix() then return end

    local dist10 = math_floor(math_max(0, math_min(999999, (state.distYd or 0) * 10 + 0.5)))
    local confPct = math_floor(math_max(0, math_min(100, (state.confidence or 0) * 100 + 0.5)))
    local payload = "1|" .. state.key .. "|" .. state.leg .. "|" .. dist10 .. "|" .. confPct
    pcall(C_ChatInfo.SendAddonMessage, ADDON_PREFIX, payload, ch)
    state.lastBroadcastAt = now
    state.lastBroadcastLeg = state.leg
    state.lastBroadcastDist = state.distYd
end

local function lookupPeerClass(senderName)
    if not senderName then return nil end
    local shortSender = senderName:match("^([^%-]+)") or senderName
    local count = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetNumGroupMembers)) or 0
    if count <= 1 then return nil end
    local isRaid = ns.IsTruthySafeValue(ns.UnwrapSafeValue(IsInRaid))
    local prefix = isRaid and "raid" or "party"
    local limit = isRaid and math_min(40, count) or math_min(4, count)
    for i = 1, limit do
        local u = prefix .. i
        local nm = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, u))
        if nm and (nm == senderName or nm == shortSender) then
            local _, classFile = ns.UnwrapSafeValue(UnitClass, u)
            return ns.CoerceSafeString(classFile)
        end
    end
    return nil
end

local function isSelfSender(sender)
    if not sender then return true end
    local myName = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitName, "player"))
    if not myName then return false end
    local shortSender = sender:match("^([^%-]+)") or sender
    return shortSender == myName or sender == myName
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

            if near or not dead or (cands and safeUnitNonHostile("target")) then
                local baseW = near and W_TARGET_NEAR or W_TARGET_FAR
                if cands then
                    local c = chooseBestCandidate(anchors, cands, area, unkilledLeg)
                    if c.boss then baseW = baseW * 1.25 end
                    local w = baseW / (1 + (c.rad or 15) / 30)
                    pushObs((legCum[c.leg] or 0) + (c.distYd or 0), c.leg, c.distYd or 0, c.rad or 15, w, c.boss and "boss" or "npc", near or c.boss)
                else
                    pushPackObs(targetNpc, pSegs, baseW, "npc", near)
                end
            end
        end
    end
    if not targetHandled then
        local _, sa = resolveStepByUnit(d, anchors, "target")
        if sa then
            local near = safeUnitNear("target")
            local dead = safeUnitDead("target")
            if near or not dead or safeUnitNonHostile("target") then
                local baseW = near and W_TARGET_NEAR or W_TARGET_FAR
                pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 12, baseW, "npc", near)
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
            local _, sa = resolveStepByUnit(d, anchors, unit)
            if sa and not safeUnitDead(unit) then
                local near = safeUnitNear(unit)
                local baseW = near and W_PLATE_NEAR or W_PLATE_FAR
                pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 12, baseW, "npc", near)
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
                local w = baseW / (1 + (c.rad or 18) / 30)
                pushObs((legCum[c.leg] or 0) + (c.distYd or 0), c.leg, c.distYd or 0, c.rad or 18, w, c.boss and "boss" or "npc", near)
            else
                pushPackObs(mouseNpc, pSegs, baseW, "npc", near)
            end
        elseif type(mouseNpc) == "string" and anchors.steps and anchors.steps[mouseNpc] then
            local sa = anchors.steps[mouseNpc]
            local near = safeUnitNear("mouseover")
            local baseW = near and W_MOUSE_NEAR or W_MOUSE_FAR
            pushObs((legCum[sa.leg] or 0) + (sa.distYd or 0), sa.leg, sa.distYd or 0, 12, baseW, "npc", near)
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

    local speed, runSpeed = safePlayerSpeed()
    if speed <= 0.05 then
        maybeBroadcast(now, false)
        return false
    end

    if safePlayerInCombat() then
        maybeBroadcast(now, false)
        return false
    end

    local reversing = isBackpedalSpeed(speed, runSpeed)

    if state.odometerYd > 12 then
        for nid in pairs(lootObs) do lootObs[nid] = nil end
    end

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
    if ns.db and ns.db.showPlayerLoc == false then return false end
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
    d = d or (ns.state and ns.state.current)
    local anchors = getAnchors(d)
    local now = safeNow()
    state.dead = not safePlayerAlive()
    state.lastStepAt = now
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
    else
        state.key = nil
        state.dungeon = nil
        state.active = false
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
        if inspectPlateUnit(d, anchors, "nameplate" .. i) then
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
    state.lastPlateScanAt = 0
    Location.reset(d)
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
    Location.clearObservations()
    for k in pairs(partyPeers) do partyPeers[k] = nil end
    state.key = nil
    state.dungeon = nil
    state.active = false
    state.dead = false
    state.dirtyVisual = true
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
        scheduleRedraw()
        return
    end

    state.dead = false
    state.lastStepAt = safeNow()
    if event == "PLAYER_UNGHOST" then
        Location.reset(d)
    end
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
    maybeBroadcast(now, true)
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
    maybeBroadcast(now, true)
    scheduleRedraw()
    return true
end

function Location.onAddonMessage(prefix, msg, channel, sender)
    prefix = ns.CoerceSafeString(prefix)
    if prefix ~= ADDON_PREFIX then return end
    if not ns.db or ns.db.showPlayerLoc == false or ns.db.sharePlayerLoc == false then return end
    local d = ns.state and ns.state.current
    if not d then return end
    msg = ns.CoerceSafeString(msg)
    sender = ns.CoerceSafeString(sender)
    if not msg or not sender or isSelfSender(sender) then return end

    local ver, key, legStr, distStr, confStr = msg:match("^(%d+)|([%w%-]+)|(%d+)|(%d+)|(%d+)$")
    if ver ~= "1" or key ~= d.key then return end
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
    peer.name = sender:match("^([^%-]+)") or sender
    peer.classFile = peer.classFile or lookupPeerClass(sender)
    peer.expires = now + PEER_TTL
end

function Location.Step(now)
    now = now or safeNow()
    local d = ns.state and ns.state.current
    if not d or not Location.enabled(d) then return false end
    if not state.active or state.dungeon ~= d then Location.enter(d) end
    local moved = integrateOdometer(now)

    if now - (state.lastPlateScanAt or 0) >= 1.0 then
        state.lastPlateScanAt = now
        if scanInitialUnits(d) then
            moved = true
        end
    end
    return moved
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
    integrateOdometer(now)

    local lg = anchors.legs[state.leg]
    if not lg then
        evalOut.active = false
        return nil
    end
    local u, v, dirU, dirV, x, y, z, dirX, dirY, dirZ = evalLegPose(lg, state.distYd)

    evalOut.active = true
    evalOut.key = d.key
    evalOut.leg = state.leg
    evalOut.to = lg.to
    evalOut.page = lg.page
    evalOut.r2 = lg.r2
    evalOut.r3 = lg.r3
    evalOut.r3reg = lg.r3reg
    evalOut.distYd = state.distYd
    evalOut.lenYd = lg.lenYd or 1
    evalOut.pxPerYd = lg.pxPerYd or 1.5
    evalOut.u, evalOut.v, evalOut.dirU, evalOut.dirV = u, v, dirU, dirV
    evalOut.x, evalOut.y, evalOut.z, evalOut.dirX, evalOut.dirY, evalOut.dirZ = x, y, z, dirX, dirY, dirZ
    evalOut.confidence = state.confidence
    evalOut.radiusYd = state.radiusYd
    evalOut.source = state.source
    evalOut.anchorSource = state.lastAnchorSource
    evalOut.close = state.confidence >= 0.65
    return evalOut
end

function Location.GetPartyEstimates(d, now)
    partyOutCount = 0
    if not d or d ~= (ns.state and ns.state.current) then return partyOut, 0 end
    if not ns.db or ns.db.showPlayerLoc == false or ns.db.sharePlayerLoc == false then return partyOut, 0 end
    local anchors = getAnchors(d)
    if not anchors or not anchors.legs then return partyOut, 0 end
    now = now or safeNow()

    for sender, peer in pairs(partyPeers) do
        if now >= (peer.expires or 0) or peer.key ~= d.key then
            partyPeers[sender] = nil
        else
            local lg = anchors.legs[peer.leg]
            if lg then
                local u, v, _, _, x, y, z = evalLegPose(lg, peer.distYd)
                partyOutCount = partyOutCount + 1
                local slot = partyOut[partyOutCount]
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

local function addGraphEdge(adj, from, to, w, isJump)
    local a = adj[from]
    if not a then
        a = {}
        adj[from] = a
    end
    local n = #a
    a[n + 1] = to
    a[n + 2] = w
    a[n + 3] = isJump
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
                addGraphEdge(adj, k, k + 1, dd, 0)
                if dz < NAV_CLIFF_DROP and dxy < math_abs(dz) * NAV_CLIFF_RATIO then
                    addGraphEdge(adj, k + 1, k, dd + NAV_CLIFF_PENALTY, 1)
                else
                    addGraphEdge(adj, k + 1, k, dd, 0)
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
                addGraphEdge(adj, u, v, w, 0)
                if dz < NAV_CLIFF_DROP and dxy < math_abs(dz) * NAV_CLIFF_RATIO then
                    addGraphEdge(adj, v, u, w + NAV_CLIFF_PENALTY, 1)
                else
                    addGraphEdge(adj, v, u, w, 0)
                end
                ufUnion(u, v)
            end
        end
    end

    for i = 1, count - 1 do
        local li, pgi, regi, xi, yi, zi = nLeg[i], nPage[i], nReg[i], nX[i], nY[i], nZ[i]
        for j = i + 1, count do
            if nLeg[j] ~= li and nReg[j] == regi then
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
                        addGraphEdge(adj, i, j, w, 0)
                        addGraphEdge(adj, j, i, w, 0)
                        ufUnion(i, j)
                    end
                end
            end
        end
    end

    for li = 1, #legs - 1 do
        local u = legLast[li]
        local v = legFirst[li + 1]
        if u and v and ufFind(u) ~= ufFind(v) then
            addGraphEdge(adj, u, v, 15.0, 1)
            addGraphEdge(adj, v, u, 15.0, 1)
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

local dDist, dPrev, dJump = {}, {}, {}
local heapNode, heapKey = {}, {}
local navRev = {}
local navCache = {
    valid = false,
    key = nil,
    targetId = nil,
    srcLeg = 0,
    srcDist = -1,
    totalYd = 0,
    n = 0,
    pts = {},
    dirU = nil, dirV = nil,
    dirX = nil, dirY = nil, dirZ = nil,
}

local function pushNavPt(idx, page, r3reg, u, v, x, y, z, jump)
    local pt = navCache.pts[idx]
    if not pt then
        pt = {}
        navCache.pts[idx] = pt
    end
    pt.page = page
    pt.r3reg = r3reg
    pt.u, pt.v = u, v
    pt.x, pt.y, pt.z = x, y, z
    pt.jump = jump and true or false
end

local function computeNavHeading()
    navCache.dirU, navCache.dirV = nil, nil
    navCache.dirX, navCache.dirY, navCache.dirZ = nil, nil, nil
    if navCache.n < 2 then return end
    local p0 = navCache.pts[1]
    for i = 2, navCache.n do
        local p1 = navCache.pts[i]
        if p1.jump or p1.page ~= p0.page then break end
        local du, dv = p1.u - p0.u, p1.v - p0.v
        local l2 = math_sqrt(du * du + dv * dv)
        local dx, dy, dz = p1.x - p0.x, p1.y - p0.y, p1.z - p0.z
        local l3 = math_sqrt(dx * dx + dy * dy + dz * dz)
        if l2 > 2.0 or i == navCache.n then
            if l2 > 0.01 then navCache.dirU, navCache.dirV = du / l2, dv / l2 end
            if l3 > 0.01 then navCache.dirX, navCache.dirY, navCache.dirZ = dx / l3, dy / l3, dz / l3 end
            return
        end
    end
end

function Location.GetNavPath(d, targetStepOrId)
    if not d or d ~= (ns.state and ns.state.current) then return nil end
    if ns.db and (ns.db.showPlayerLoc == false or ns.db.showPath == false) then return nil end
    local est = Location.GetEstimate(d)
    if not (est and est.active) then return nil end
    local anchors = getAnchors(d)
    if not anchors or not anchors.steps then return nil end

    local targetId
    if type(targetStepOrId) == "number" then
        local st = d.steps and d.steps[targetStepOrId]
        targetId = st and st.id
    elseif type(targetStepOrId) == "string" then
        targetId = targetStepOrId
    else
        local sel = ns.state and ns.state.selected
        if sel and d.steps and d.steps[sel] then
            targetId = d.steps[sel].id
        elseif ns.ResolveNextIncompleteStep then
            local ni = ns.ResolveNextIncompleteStep(d)
            targetId = ni and d.steps and d.steps[ni] and d.steps[ni].id
        end
    end
    if not targetId then return nil end

    local sa = (targetId == "start") and anchors.start or anchors.steps[targetId]
    if not sa or not sa.leg then return nil end

    if navCache.valid and navCache.key == d.key and navCache.targetId == targetId
        and navCache.srcLeg == est.leg and math_abs(navCache.srcDist - est.distYd) < 1.5 then
        return navCache.n >= 2 and navCache or nil
    end

    local g = ensureNavGraph(anchors)
    if not g or g.count == 0 then return nil end

    local sA, sB = bracketLegNodes(g, est.leg, est.distYd)
    local tA, tB = bracketLegNodes(g, sa.leg, sa.distYd or 0)
    if not sA or not tA then return nil end

    local tgtLg = anchors.legs and anchors.legs[sa.leg]
    local tgtReg = tgtLg and tgtLg.r3reg or false

    navCache.valid = true
    navCache.key = d.key
    navCache.targetId = targetId
    navCache.srcLeg = est.leg
    navCache.srcDist = est.distYd

    if est.leg == sa.leg and sA == tA and sB == tB then
        local span = math_abs((sa.distYd or 0) - est.distYd)
        navCache.totalYd = span
        if span < 2.0 then
            navCache.n = 0
            computeNavHeading()
            return nil
        end
        pushNavPt(1, est.page, est.r3reg, est.u, est.v, est.x, est.y, est.z, false)
        pushNavPt(2, sa.page, tgtReg, sa.u, sa.v, sa.x, sa.y, sa.z, false)
        navCache.n = 2
        computeNavHeading()
        return navCache
    end

    local V = g.count
    local INF = 1e18
    for i = 1, V do
        dDist[i] = INF
        dPrev[i] = 0
        dJump[i] = 0
    end

    local heapSize = 0
    local function heapPush(node, key)
        heapSize = heapSize + 1
        local idx = heapSize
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

    local function heapPop()
        local topNode, topKey = heapNode[1], heapKey[1]
        local lastNode, lastKey = heapNode[heapSize], heapKey[heapSize]
        heapSize = heapSize - 1
        if heapSize > 0 then
            local idx = 1
            while true do
                local l = idx + idx
                if l > heapSize then break end
                local r = l + 1
                local sm = (r <= heapSize and heapKey[r] < heapKey[l]) and r or l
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

    local cA = math_max(0, est.distYd - g.nDist[sA])
    dDist[sA] = cA
    heapPush(sA, cA)
    if sB ~= sA then
        local cB = math_max(0, g.nDist[sB] - est.distYd)
        if cB < dDist[sB] then
            dDist[sB] = cB
            heapPush(sB, cB)
        end
    end

    local adj = g.adj
    local settledTA, settledTB = false, (tB == tA)
    while heapSize > 0 do
        local u, du = heapPop()
        if du <= dDist[u] then
            if u == tA then settledTA = true end
            if u == tB then settledTB = true end
            if settledTA and settledTB then break end
            local edges = adj[u]
            if edges then
                for ei = 1, #edges, 3 do
                    local v = edges[ei]
                    local nd = du + edges[ei + 1]
                    if nd < dDist[v] then
                        dDist[v] = nd
                        dPrev[v] = u
                        dJump[v] = edges[ei + 2]
                        heapPush(v, nd)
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
        navCache.n = 0
        navCache.totalYd = 0
        computeNavHeading()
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
    pushNavPt(1, est.page, est.r3reg, est.u, est.v, est.x, est.y, est.z, false)
    local prevX, prevY, prevZ, prevPage = est.x, est.y, est.z, est.page
    for i = rCount, 1, -1 do
        local ni = navRev[i]
        local nx, ny, nz, npg = g.nX[ni], g.nY[ni], g.nZ[ni], g.nPage[ni]
        local dx, dy, dz = nx - prevX, ny - prevY, nz - prevZ
        local isJump = (i < rCount and dJump[ni] == 1) or (npg ~= prevPage)
        if isJump or (dx * dx + dy * dy + dz * dz >= 0.5) then
            outN = outN + 1
            pushNavPt(outN, npg, g.nReg[ni], g.nU[ni], g.nV[ni], nx, ny, nz, isJump)
            prevX, prevY, prevZ, prevPage = nx, ny, nz, npg
        end
    end
    local fdx, fdy, fdz = (sa.x or 0) - prevX, (sa.y or 0) - prevY, (sa.z or 0) - prevZ
    if (sa.page ~= prevPage) or (fdx * fdx + fdy * fdy + fdz * fdz >= 0.5) then
        outN = outN + 1
        pushNavPt(outN, sa.page, tgtReg, sa.u, sa.v, sa.x, sa.y, sa.z, sa.page ~= prevPage)
    end

    navCache.totalYd = bestCost
    navCache.n = outN
    computeNavHeading()
    return (outN >= 2 and bestCost >= 2.0) and navCache or nil
end

function Location.DebugString()
    local pCount = 0
    for _ in pairs(plates) do pCount = pCount + 1 end
    local npRaw = C_NamePlate and C_NamePlate.GetNamePlates and ns.UnwrapSafeValue(C_NamePlate.GetNamePlates)
    local npTotal = type(npRaw) == "table" and #npRaw or -1
    local f1 = npRaw and npRaw[1]
    local g1 = f1 and (f1.namePlateUnitToken or (f1.UnitFrame and f1.UnitFrame.unit))
    local g1Id = g1 and ns.UnitNpcID and ns.UnitNpcID(g1)
    return ("loc: active=%s key=%s leg=%d dist=%.1f src=%s conf=%.2f plates=%d/%d firstPlate=%s/%s"):format(
        tostring(state.active), tostring(state.key), state.leg or 0, state.distYd or 0,
        tostring(state.source), state.confidence or 0, pCount, npTotal, tostring(g1), tostring(g1Id))
end

Location._evalLegPose = evalLegPose
Location._state = state
