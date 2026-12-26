--===========================================================================
-- BayzUI - Dungeon Guide
-- UI/RoomGuide.lua : when the exact spot is unknown, light up the room the
--   game names (or the stretch to the next boss) instead of a guessed arrow,
--   and let the player press "I'm here" to put the arrow back. Also shows the
--   game's own minimap, which does know the exact spot, in place of the map.
--===========================================================================
local ADDON_NAME, ns = ...
local L = ns.L

local RG = {}
ns.RoomGuide = RG

local GLOW = { 1.0, 0.84, 0.30 }
local slots = {}
local bar

local function putLine(slot, layer, sub, x0, y0, x1, y1, width, alpha)
    local n = slot.n + 1
    slot.n = n
    local ln = slot.lines[n]
    if not ln then
        ln = slot.parent:CreateLine(nil, layer, nil, sub)
        slot.lines[n] = ln
    end
    if ln.SetDrawLayer then ln:SetDrawLayer(layer, sub) end
    ln:SetThickness(width)
    ln:SetColorTexture(GLOW[1], GLOW[2], GLOW[3], alpha)
    ln:SetStartPoint("TOPLEFT", slot.parent, x0, -y0)
    ln:SetEndPoint("TOPLEFT", slot.parent, x1, -y1)
    ln:Show()
end

function RG.Hide(name)
    local slot = slots[name]
    if not slot or slot.n == 0 then
        if slot then slot.room = nil end
        return
    end
    for i = 1, slot.n do slot.lines[i]:Hide() end
    slot.n, slot.room = 0, nil
end

-- project(run, u, v, x, y, z) returns screen x, y (down is positive) or nil.
-- s1..s4 describe the view; the lines are redrawn only when they or the room change.
function RG.Paint(name, parent, layer, est, project, s1, s2, s3, s4)
    local room = est and est.roomOnly and est.room or nil
    if not (room and parent and parent.CreateLine) then
        RG.Hide(name)
        return false
    end
    local slot = slots[name]
    if not slot then
        slot = { parent = parent, lines = {}, n = 0 }
        slots[name] = slot
    end
    if slot.room == room and slot.s1 == s1 and slot.s2 == s2 and slot.s3 == s3 and slot.s4 == s4 then return true end
    local before = slot.n
    slot.n, slot.room, slot.s1, slot.s2, slot.s3, slot.s4 = 0, room, s1, s2, s3, s4
    for _, run in ipairs(room.runs) do
        local pts, px, py = run.pts, nil, nil
        local count = #pts
        for i = 1, count, 5 do
            local x, y = project(run, pts[i], pts[i + 1], pts[i + 2], pts[i + 3], pts[i + 4])
            if x and y then
                if px then
                    local dx, dy = x - px, y - py
                    if dx * dx + dy * dy >= 9 or i + 5 > count then
                        putLine(slot, layer, -7, px, py, x, y, 20, 0.20)
                        putLine(slot, layer, -6, px, py, x, y, 9, 0.42)
                        px, py = x, y
                    end
                else
                    px, py = x, y
                end
            else
                px, py = nil, nil
            end
        end
    end
    for i = slot.n + 1, before do slot.lines[i]:Hide() end
    return true
end

function RG.RoomText(est)
    local room = est and est.roomOnly and est.room
    if not room then return nil end
    if room.kind == "room" and room.label then return L.ROOM_NOW:format(room.label) end
    return L.ROOM_SECTION
end

local function nextBossText(d)
    local index = ns.ResolveNextIncompleteStep and ns.ResolveNextIncompleteStep(d)
    local step = index and d.steps and d.steps[index]
    if not step then return nil end
    local name = (ns.ResolveRouteStepDisplayTitle and ns.ResolveRouteStepDisplayTitle(d, index)) or ns.GetLocalizedText(step.name)
    return name and name ~= "" and L.ROOM_NEXT:format(name) or nil
end

--------------------------------------------------------------------- "I'm here"
function RG.IsPicking() return RG.picking == true end

function RG.SetPicking(on)
    RG.picking = on and true or nil
    RG.Sync()
end

-- True when this click should set the player's spot. `button` is a mouse button name.
function RG.WantsClick(button)
    return button == "LeftButton" and RG.picking == true
end

local function ensureBar()
    if bar then return bar end
    local W = ns.DungeonRouteWindow
    local canvas = W and W.getMapCanvas and W.getMapCanvas()
    if not (canvas and W.createStyledButton) then return nil end
    bar = CreateFrame("Frame", nil, canvas, BackdropTemplateMixin and "BackdropTemplate" or nil)
    bar:SetHeight(20)
    bar:SetFrameLevel(canvas:GetFrameLevel() + 34)
    bar:SetPoint("TOPLEFT", canvas, "TOPLEFT", 5, -25)
    if W.resolveDarkBackdrop then W.resolveDarkBackdrop(bar, 0.90) end
    bar.button = W.createStyledButton(bar, L.BTN_HERE, 64, function() return L.TIP_HERE end, function()
        RG.SetPicking(not RG.picking)
    end)
    bar.button:SetHeight(16)
    bar.button:SetPoint("RIGHT", bar, "RIGHT", -2, 0)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("LEFT", 6, 0)
    bar.text:SetPoint("RIGHT", bar.button, "LEFT", -6, 0)
    bar.text:SetJustifyH("LEFT")
    if bar.text.SetWordWrap then bar.text:SetWordWrap(false) end
    bar:Hide()
    return bar
end

---------------------------------------------------------------- the game's own minimap
-- Inside a dungeon the game still draws the minimap with the player's true spot,
-- but tells addons no numbers. So the one minimap is lent to the map window while
-- the button is on, and goes back exactly where it was afterwards.
local lent
local liveBtn
local cover
local ABOVE = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG", DIALOG = "FULLSCREEN" }
local waiter = CreateFrame("Frame")

local function minimapLocked()
    if not (InCombatLockdown and InCombatLockdown()) then return false end
    return Minimap.IsProtected and Minimap:IsProtected() and true or false
end

-- The minimap may be pinned to its layer; the pin is lifted for the loan and set again.
local function setPins(strata, level)
    if Minimap.SetFixedFrameStrata then Minimap:SetFixedFrameStrata(strata) end
    if Minimap.SetFixedFrameLevel then Minimap:SetFixedFrameLevel(level) end
end

function RG.IsMinimapLent() return lent ~= nil end

function RG.ReturnMinimap()
    if not lent then return true end
    if minimapLocked() then
        waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        return false
    end
    waiter:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local was = lent
    lent = nil
    setPins(false, false)
    if was.parent then Minimap:SetParent(was.parent) end
    Minimap:SetScale(was.scale)
    Minimap:SetFrameStrata(was.strata)
    Minimap:SetFrameLevel(was.level)
    setPins(was.pinStrata, was.pinLevel)
    Minimap:ClearAllPoints()
    for _, p in ipairs(was.points) do Minimap:SetPoint(p[1], p[2], p[3], p[4], p[5]) end
    if cover then cover:Hide() end
    if liveBtn then
        liveBtn:SetFrameStrata(liveBtn.homeStrata)
        liveBtn:SetFrameLevel(liveBtn.homeLevel)
    end
    return true
end

-- The game may take the minimap away from addons too: then the button has nothing to offer and hides.
local refused = false
function RG.MinimapUsable()
    if refused or type(Minimap) ~= "table" or type(Minimap.GetNumPoints) ~= "function" then return false end
    return not (Minimap.IsForbidden and Minimap:IsForbidden())
end

local lendNow
function RG.LendMinimap()
    if not RG.MinimapUsable() then return false end
    local ok, done = pcall(lendNow)
    if ok and done and Minimap:IsVisible() and select(2, Minimap:GetPoint(1)) == ns.DungeonRouteWindow.getMapCanvas() then return true end
    if ok and not done then return false end -- not now, for example in a fight
    refused = true
    pcall(RG.ReturnMinimap)
    return false
end

lendNow = function()
    local W = ns.DungeonRouteWindow
    local canvas = W and W.getMapCanvas and W.getMapCanvas()
    if lent or not (canvas and Minimap and Minimap.GetNumPoints) or minimapLocked() then return false end
    local size, width = math.min(canvas:GetWidth(), canvas:GetHeight()) - 64, Minimap:GetWidth() -- room for its ring and for the button below
    local parentScale = UIParent:GetEffectiveScale()
    local count = Minimap:GetNumPoints()
    if not (size > 0 and width > 0 and parentScale > 0 and count > 0) then return false end
    local was = { parent = Minimap:GetParent(), scale = Minimap:GetScale(), strata = Minimap:GetFrameStrata(), level = Minimap:GetFrameLevel(), points = {} }
    was.pinStrata = Minimap.HasFixedFrameStrata and Minimap:HasFixedFrameStrata() or false
    was.pinLevel = Minimap.HasFixedFrameLevel and Minimap:HasFixedFrameLevel() or false
    for i = 1, count do was.points[i] = { Minimap:GetPoint(i) } end
    lent = was
    -- Its usual parent may cut off whatever leaves its own area.
    setPins(false, false)
    Minimap:SetParent(UIParent)
    Minimap:SetScale(size * canvas:GetEffectiveScale() / (width * parentScale))
    -- A plain sheet hides the dungeon map; the minimap and the button sit on top of it.
    local strata = ABOVE[canvas:GetFrameStrata()] or "FULLSCREEN"
    if not cover then
        cover = CreateFrame("Frame", nil, canvas)
        cover:SetAllPoints(canvas)
        cover:EnableMouse(true)
        local sheet = cover:CreateTexture(nil, "BACKGROUND")
        sheet:SetAllPoints()
        sheet:SetColorTexture(0.055, 0.075, 0.095, 1)
        cover.keys = cover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cover.keys:SetPoint("BOTTOMLEFT", cover, "BOTTOMLEFT", 8, 8)
        cover.keys:SetTextColor(0.78, 0.84, 0.90)
        cover.keys:SetText(L.LIVE_MINIMAP_KEYS)
    end
    -- The sheet stays in the window's own strata: a click raises the window with all its
    -- children, and one strata up it could end over the minimap.
    cover:SetFrameLevel(canvas:GetFrameLevel() + 300)
    cover:Show()
    Minimap:SetFrameStrata(strata)
    Minimap:SetFrameLevel(20)
    if liveBtn then
        liveBtn:SetFrameStrata(strata)
        liveBtn:SetFrameLevel(200)
    end
    Minimap:ClearAllPoints()
    Minimap:SetPoint("CENTER", canvas, "CENTER", 0, 14)
    return true
end

waiter:RegisterEvent("PLAYER_LOGOUT")
waiter:RegisterEvent("ADDON_ACTION_BLOCKED")
waiter:RegisterEvent("ADDON_ACTION_FORBIDDEN")
waiter:SetScript("OnEvent", function(_, event, addon, what)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        what = ns.CoerceSafeString(what) or ""
        if ns.CoerceSafeString(addon) == ADDON_NAME and what:find("Minimap", 1, true) and not refused then
            refused = true
            RG.ReturnMinimap()
            RG.Sync()
        end
        return
    end
    if event == "PLAYER_LOGOUT" or not (liveBtn and liveBtn:IsVisible() and RG.wantMinimap) then RG.ReturnMinimap() end
end)

local function syncLiveButton(show)
    if show and not liveBtn and Minimap then
        local W = ns.DungeonRouteWindow
        local canvas = W and W.getMapCanvas and W.getMapCanvas()
        if not (canvas and W.createStyledButton) then return end
        liveBtn = W.createStyledButton(canvas, L.BTN_LIVE_MINIMAP, 92, function() return L.TIP_LIVE_MINIMAP end, function()
            RG.wantMinimap = not lent
            if lent then RG.ReturnMinimap() else RG.LendMinimap() end
            RG.Sync()
        end)
        liveBtn:SetHeight(16)
        liveBtn:SetFrameLevel(canvas:GetFrameLevel() + 34)
        liveBtn.homeStrata, liveBtn.homeLevel = canvas:GetFrameStrata(), canvas:GetFrameLevel() + 34
        local beside = W.getOverlayButton and W.getOverlayButton()
        if beside then
            liveBtn:SetPoint("RIGHT", beside, "LEFT", -4, 0)
        else
            liveBtn:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -5, 5)
        end
        -- Closing the window, leaving the dungeon or opening another one ends the loan.
        liveBtn:HookScript("OnHide", function()
            RG.wantMinimap = nil
            RG.ReturnMinimap()
        end)
    end
    if not liveBtn then return end
    local caption = lent and L.BTN_LIVE_MINIMAP_BACK or L.BTN_LIVE_MINIMAP
    if liveBtn.caption ~= caption then
        liveBtn.caption = caption
        liveBtn:SetText(caption)
    end
    liveBtn:SetShown(show and true or false)
end

function RG.GetLiveButton() return liveBtn end

function RG.Sync()
    local W, st = ns.DungeonRouteWindow, ns.state
    local d = st and st.viewed
    local inside = d and d == st.current and not st.edit
    syncLiveButton(inside and RG.MinimapUsable())
    local on = inside and not lent
        and ns.db and ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false
    local est = on and ns.PlayerLocation and ns.PlayerLocation.GetEstimate and ns.PlayerLocation.GetEstimate(d) or nil
    local text = est and est.active and RG.RoomText(est) or nil
    if not text then
        RG.picking = nil
        if bar then bar:Hide() end
        return
    end
    local f = ensureBar()
    if not f then return end
    local nextText = nextBossText(d)
    if RG.picking then
        text = L.ROOM_PICK
    elseif nextText then
        text = text .. " · " .. nextText
    end
    if f.lastText ~= text then
        f.lastText = text
        f.text:SetText(text)
    end
    f.text:SetTextColor(1.0, RG.picking and 0.90 or 0.86, RG.picking and 0.40 or 0.62)
    local canvas = W.getMapCanvas()
    local room = (W.getSafeFrameWidth and W.getSafeFrameWidth(canvas, 380) or 380) - 10
    local need = (W.getSafeStringWidth and W.getSafeStringWidth(f.text, 160) or 160) + 64 + 18
    f:SetWidth(math.max(120, math.min(room, math.ceil(need))))
    f:Show()
end

function RG.GetBar() return bar end
