local _, ns = ...
local ipairs, pcall, rawget, tonumber, tostring, type =
    ipairs, pcall, rawget, tonumber, tostring, type
local floor = math.floor

local SettingsDialog = ns.SettingsDialog or {}
ns.SettingsDialog = SettingsDialog
local L = ns.L
local state = ns.state
local applyPanelBackdrop = ns.ApplyFrameBackdrop
local createStyledButtonEntry = ns.CreateStyledButton

local ACCENT = { 0.918, 0.514, 0.494 }
local ROUTE_GUIDE_ICON = "Interface\\AddOns\\BayzUI-DungeonGuide\\Media\\icon"

local function tr(ko, en)
    return (ns.locale == "ko" or ns.locale == "koKR") and ko or en
end

local function locText(key, fallback)
    local tbl = ns.L or L
    if type(tbl) == "table" then
        local raw = rawget(tbl, key)
        if type(raw) == "string" and raw ~= "" and raw ~= key then return raw end
        local val = tbl[key]
        if type(val) == "string" and val ~= "" and val ~= key then return val end
    end
    return fallback
end

function SettingsDialog.cleanColonVal(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("%s*:.*$", ""):gsub("%s*：.*$", ""):gsub("%s*%%.*$", ""))
end

local function makeFlatExportBtn(parent, text, w, h, onClick, isClose)
    local b = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    b:SetSize(w, h)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        if isClose then
            b:SetBackdropColor(0.24, 0.11, 0.12, 0.96)
            b:SetBackdropBorderColor(0.88, 0.39, 0.36, 0.95)
        else
            b:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
            b:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        end
    end
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER")
    fs:SetText(text or "")
    fs:SetTextColor(0.93, 0.96, 0.97, 1)
    b.label = fs
    b:SetScript("OnEnter", function(self)
        if not self.SetBackdropColor then return end
        if isClose then
            self:SetBackdropColor(0.36, 0.15, 0.16, 1)
            self:SetBackdropBorderColor(0.98, 0.48, 0.44, 1)
        else
            self:SetBackdropColor(0.18, 0.24, 0.30, 1)
            self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        end
    end)
    b:SetScript("OnLeave", function(self)
        if not self.SetBackdropColor then return end
        if isClose then
            self:SetBackdropColor(0.24, 0.11, 0.12, 0.96)
            self:SetBackdropBorderColor(0.88, 0.39, 0.36, 0.95)
        else
            self:SetBackdropColor(0.114, 0.157, 0.192, 0.96)
            self:SetBackdropBorderColor(0.204, 0.298, 0.357, 1.00)
        end
    end)
    b:SetScript("OnMouseDown", function() fs:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function() fs:SetPoint("CENTER", 0, 0) end)
    b:SetScript("OnClick", onClick)
    return b
end

local exportFrame
function ns.ShowExport()
    local outputList = { "-- BayzUI_DungeonGuide native-70338-v1; manual edits are reference positions" }
    for _, dataEntry in ipairs(ns.Dungeons) do
        local rowEntry = ns.db.routes[dataEntry.key .. (dataEntry.editSpace or "")]
        if rowEntry then
            for _, step in ipairs(dataEntry.steps) do
                local recordEntry = rowEntry[step.id]
                if recordEntry then
                    local parts = {}
                    if recordEntry.pos then parts[#parts + 1] = ("pos = { %d, %d }"):format(recordEntry.pos[1], recordEntry.pos[2]) end
                    if recordEntry.bpos then parts[#parts + 1] = ("bliz = { %d, %d }"):format(recordEntry.bpos[1], recordEntry.bpos[2]) end
                    if recordEntry.path then
                        local pts = {}
                        for _, anchorTarget in ipairs(recordEntry.path) do pts[#pts + 1] = ("{ %d, %d }"):format(anchorTarget[1], anchorTarget[2]) end
                        parts[#parts + 1] = "path = { " .. table.concat(pts, ", ") .. " }"
                    end
                    outputList[#outputList + 1] = ("-- %s / %s\n%s"):format(dataEntry.key, step.id, table.concat(parts, ",\n"))
                end
            end
        end
    end
    local exportText = #outputList > 0 and table.concat(outputList, "\n\n") or "-- no edits"
    if not exportFrame then
        exportFrame = CreateFrame("Frame", "BayzUI_DungeonGuideExport", UIParent, "BackdropTemplate")
        applyPanelBackdrop(exportFrame, 0.97)
        exportFrame:SetSize(480, 310)
        exportFrame:SetPoint("CENTER")
        ns.UIKit:ElevateModal(exportFrame, 260)
        exportFrame:EnableMouse(true)
        exportFrame:SetMovable(true)
        exportFrame:RegisterForDrag("LeftButton")
        exportFrame:SetScript("OnDragStart", exportFrame.StartMoving)
        exportFrame:SetScript("OnDragStop", exportFrame.StopMovingOrSizing)
        local band = exportFrame:CreateTexture(nil, "BACKGROUND", nil, 1)
        band:SetPoint("TOPLEFT", 1, -1)
        band:SetPoint("TOPRIGHT", -1, -1)
        band:SetHeight(28)
        band:SetColorTexture(0.090, 0.129, 0.165, 0.98)
        local rule = exportFrame:CreateTexture(nil, "BORDER")
        rule:SetPoint("TOPLEFT", 1, -29)
        rule:SetPoint("TOPRIGHT", -1, -29)
        rule:SetHeight(1)
        rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.90)
        local hint = exportFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        hint:SetPoint("LEFT", band, "LEFT", 10, 0)
        hint:SetPoint("RIGHT", band, "RIGHT", -96, 0)
        hint:SetJustifyH("LEFT")
        if hint.SetWordWrap then hint:SetWordWrap(false) end
        ns.GetLocalizedEntryField(hint, "EXPORT_HINT")
        local close = makeFlatExportBtn(exportFrame, "X", 22, 20, function() exportFrame:Hide() end, true)
        close:SetPoint("TOPRIGHT", -6, -4)
        local selBtn = makeFlatExportBtn(exportFrame, tr("전체 선택", "Select All"), 64, 20, function()
            if exportFrame.edit then
                exportFrame.edit:SetFocus()
                exportFrame.edit:HighlightText()
            end
        end, false)
        selBtn:SetPoint("RIGHT", close, "LEFT", -4, 0)
        local box = CreateFrame("Frame", nil, exportFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
        box:SetPoint("TOPLEFT", 10, -36)
        box:SetPoint("BOTTOMRIGHT", -10, 10)
        if box.SetBackdrop then
            box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
            box:SetBackdropColor(0.043, 0.059, 0.078, 0.98)
            box:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.85)
        end
        local scrollFrame = CreateFrame("ScrollFrame", nil, box)
        scrollFrame:SetPoint("TOPLEFT", 8, -8)
        scrollFrame:SetPoint("BOTTOMRIGHT", -18, 8)
        scrollFrame:EnableMouseWheel(true)
        local track = CreateFrame("Frame", nil, box)
        track:SetPoint("TOPRIGHT", -4, -6)
        track:SetPoint("BOTTOMRIGHT", -4, 6)
        track:SetWidth(6)
        local trackBg = track:CreateTexture(nil, "BACKGROUND")
        trackBg:SetAllPoints()
        trackBg:SetColorTexture(0.047, 0.067, 0.086, 0.96)
        local thumb = track:CreateTexture(nil, "ARTWORK")
        thumb:SetWidth(6)
        thumb:SetHeight(24)
        thumb:SetPoint("TOP", track, "TOP", 0, 0)
        thumb:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.82)
        local function syncExportScroll()
            local maxScroll = scrollFrame.GetVerticalScrollRange and (scrollFrame:GetVerticalScrollRange() or 0) or 0
            if maxScroll <= 1 then
                track:Hide()
                return
            end
            track:Show()
            local th = math.max(18, (track:GetHeight() or 200) * 0.35)
            thumb:SetHeight(th)
            local cur = scrollFrame.GetVerticalScroll and (scrollFrame:GetVerticalScroll() or 0) or 0
            local ratio = math.max(0, math.min(1, cur / maxScroll))
            thumb:SetPoint("TOP", track, "TOP", 0, -ratio * math.max(0, (track:GetHeight() or 200) - th))
        end
        scrollFrame:SetScript("OnMouseWheel", function(self, delta)
            local maxScroll = self.GetVerticalScrollRange and (self:GetVerticalScrollRange() or 0) or 0
            local cur = self.GetVerticalScroll and (self:GetVerticalScroll() or 0) or 0
            self:SetVerticalScroll(math.max(0, math.min(maxScroll, cur - delta * 28)))
            syncExportScroll()
        end)
        local edit = CreateFrame("EditBox", nil, scrollFrame)
        edit:SetMultiLine(true)
        edit:SetFontObject(ChatFontNormal)
        edit:SetWidth(426)
        edit:SetAutoFocus(false)
        edit:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
        edit:SetScript("OnTextChanged", function()
            if scrollFrame.UpdateScrollChildRect then pcall(scrollFrame.UpdateScrollChildRect, scrollFrame) end
            syncExportScroll()
        end)
        scrollFrame:SetScrollChild(edit)
        exportFrame.edit = edit
        exportFrame.scroll = scrollFrame
        exportFrame.syncScroll = syncExportScroll
        if UISpecialFrames then tinsert(UISpecialFrames, "BayzUI_DungeonGuideExport") end
    end
    ns.UIKit:ElevateModal(exportFrame, 260)
    exportFrame.edit:SetText(exportText)
    exportFrame:Show()
    if exportFrame.Raise then exportFrame:Raise() end
    if exportFrame.syncScroll then exportFrame.syncScroll() end
    exportFrame.edit:SetFocus()
    exportFrame.edit:HighlightText()
end

function ns.ShowDonate()
    if ns.DONATE_URL == "" then return end
    local lib = rawget(_G, "BayzUISettings")
    if type(lib) == "table" and type(lib.OpenDonate) == "function" then
        lib.OpenDonate({
            url = ns.DONATE_URL,
            icon = ROUTE_GUIDE_ICON,
            text = tr,
        })
    end
end

local settingsWin, canvasHandle

local function ensureWindow()
    if settingsWin then return settingsWin end
    local lib = rawget(_G, "BayzUISettings")
    if type(lib) ~= "table" or type(lib.New) ~= "function" then return nil end

    local langOptions = function()
        local out = {}
        for i, code in ipairs({ "auto", "ko", "en", "de", "fr", "es", "ru", "zhCN", "zhTW" }) do
            out[i] = { value = code, text = L["LANG_" .. code] or code }
        end
        return out
    end

    local fieldStyleOptions = function()
        return {
            { value = "default", text = L.FIELD_STYLE_DEFAULT or "Default" },
            { value = "outline", text = L.FIELD_STYLE_OUTLINE or "Outline" },
            { value = "dark", text = L.FIELD_STYLE_DARK or "Dark" },
            { value = "blueprint", text = L.FIELD_STYLE_BLUEPRINT or "Blueprint" },
        }
    end

    local arrowStyleOptions = function()
        return {
            { value = "cyan", text = L.ARROW_CYAN or "Cyan" },
            { value = "orange", text = L.ARROW_ORANGE or "Orange" },
            { value = "red", text = L.ARROW_RED or "Red" },
            { value = "green", text = L.ARROW_GREEN or "Green" },
            { value = "gold", text = L.ARROW_GOLD or "Gold" },
            { value = "blizzard", text = L.ARROW_BLIZZARD or "Default Arrow" },
        }
    end

    local routeModeOptions = function()
        return {
            { value = "all", text = L.ROUTE_MODE_ALL or "Whole + Shortest" },
            { value = "boss", text = L.ROUTE_MODE_BOSS or "Selected Boss Only" },
            { value = "off", text = L.ROUTE_MODE_OFF or "Hidden" },
        }
    end

    local FIELD_KEY_PRESETS = { "", "ALT-M", "SHIFT-M", "CTRL-M", "TAB", "SHIFT-TAB", "CTRL-TAB", "N", "F9", "F10" }
    local fieldKeyOptions = function()
        local out, seen = {}, {}
        local cur = ns.NormalizeFieldMapKey and ns.NormalizeFieldMapKey(ns.db and ns.db.fieldMapKey) or ""
        for _, key in ipairs(FIELD_KEY_PRESETS) do
            seen[key] = true
            local label = key == "" and (L.FIELD_KEY_NONE or "None") or key
            if key ~= "" and ns.DescribeFieldMapKeyConflict and ns.DescribeFieldMapKeyConflict(key) then
                label = label .. " (!)"
            end
            out[#out + 1] = { value = key, text = label }
        end
        if cur ~= "" and not seen[cur] then
            local label = cur
            if ns.DescribeFieldMapKeyConflict and ns.DescribeFieldMapKeyConflict(cur) then
                label = label .. " (!)"
            end
            out[#out + 1] = { value = cur, text = label }
        end
        return out
    end

    local function toggleRow(key, labelFn, getFn, setFn, tipFn, enabledFn)
        return {
            kind = "toggle",
            key = key,
            text = labelFn,
            tip = tipFn,
            enabled = enabledFn,
            get = getFn,
            set = function(v)
                setFn(v and true or false)
                if ns.RefreshAll then ns.RefreshAll() end
            end,
        }
    end

    local function playerLocOn()
        return ns.IsPlayerLocEnabled and ns.IsPlayerLocEnabled()
            or (ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false)
    end
    local function combatFadeOn() return ns.db.combatFade ~= false end
    local function worldPinsOn() return ns.db.worldMapPins ~= false end
    local function fieldMapOn() return ns.db.fieldMap == true end
    local function fieldEditOn() return ns.db.fieldMap == true or ns.fieldMapEdit == true end
    local function settlementOn() return ns.db.dungeonSettlement ~= false end

    settingsWin = lib.New({
        name = "BayzUI_DungeonGuideConfig",
        title = "BayzUI - Dungeon Guide",
        subtitle = function() return L.TAB_ROUTE .. " · " .. L.TAB_QUEST .. " · " .. L.TAB_NOTES end,
        icon = ROUTE_GUIDE_ICON,
        accent = ACCENT,
        text = tr,
        place = function() return ns.db and ns.db.frames and ns.db.frames.config end,
        onMove = function(p, rp, x, y)
            if ns.db and type(ns.db.frames) == "table" then ns.db.frames.config = { p, rp, x, y } end
        end,
        onShow = function(w)
            local f = w:Frame()
            if f then
                f.RefreshCfg = function()
                    w:Refresh()
                    if canvasHandle and canvasHandle.Refresh then canvasHandle.Refresh() end
                end
            end
        end,
        onHide = function()
            ns.fieldMapEdit = nil
            if ns.RefreshFieldMap then ns.RefreshFieldMap() end
        end,
        tabs = {
            {
                key = "guide",
                text = { "일반·지도", "Guide & Map" },
                sections = {
                    {
                        column = 1,
                        text = function() return L.BTN_MENU end,
                        rows = {
                            { kind = "choice", key = "lang", list = true,
                                text = { "언어", "Language" },
                                options = langOptions,
                                get = function() return ns.db.lang or "auto" end,
                                set = function(code)
                                    ns.ChangeLanguage(code)
                                    if canvasHandle and canvasHandle.Refresh then canvasHandle.Refresh() end
                                end },
                            toggleRow("autoOpen", function() return SettingsDialog.cleanColonVal(L.OPT_AUTO) end,
                                function() return ns.db.autoOpen end, function(v) ns.db.autoOpen = v end,
                                function() return L.TIP_OPT_AUTO end),
                            toggleRow("hud", function() return SettingsDialog.cleanColonVal(L.OPT_HUD) end,
                                function() return ns.db.hud end, function(v) ns.db.hud = v; ns.RefreshHUD() end,
                                function() return L.TIP_OPT_HUD end),
                            toggleRow("hideHudWhenMapOpen", function() return L.OPT_HIDE_HUD_MAP or "Hide Mini HUD When Map Open" end,
                                function() return ns.db.hideHudWhenMapOpen ~= false end, function(v)
                                    ns.db.hideHudWhenMapOpen = v
                                    if ns.RefreshHUD then ns.RefreshHUD() end
                                end,
                                function() return L.TIP_OPT_HIDE_HUD_MAP end),
                            toggleRow("rareAlert", function() return SettingsDialog.cleanColonVal(L.OPT_RARE) end,
                                function() return ns.db.rareAlert end, function(v) ns.db.rareAlert = v end,
                                function() return L.TIP_OPT_RARE end),
                            toggleRow("combatFade", function() return SettingsDialog.cleanColonVal(L.OPT_FADE) end,
                                function() return ns.db.combatFade end, function(v) ns.db.combatFade = v; ns.ApplyAlpha() end,
                                function() return L.TIP_OPT_FADE end),
                            toggleRow("locked", function() return SettingsDialog.cleanColonVal(L.OPT_LOCK) end,
                                function() return ns.db.locked end, function(v) ns.db.locked = v end,
                                function() return L.TIP_OPT_LOCK end),
                            toggleRow("showIcon", function() return SettingsDialog.cleanColonVal(L.OPT_ICON) end,
                                function() return ns.db.showIcon end, function(v) ns.SetIconShown(v) end,
                                function() return L.TIP_OPT_ICON end),
                            toggleRow("autoFloor", function() return SettingsDialog.cleanColonVal(L.OPT_AUTOFLOOR) end,
                                function() return ns.db.autoFloor end, function(v) ns.db.autoFloor = v end,
                                function() return L.TIP_OPT_AUTOFLOOR end),
                            toggleRow("showPlayerLoc", function() return SettingsDialog.cleanColonVal(L.OPT_PLAYER_LOC) end,
                                function() return ns.IsPlayerLocEnabled and ns.IsPlayerLocEnabled() or (ns.db.showPlayerLoc ~= false and ns.db.indoorGps ~= false) end,
                                function(v)
                                    if ns.SetPlayerLocEnabled then
                                        ns.SetPlayerLocEnabled(v)
                                    else
                                        ns.db.showPlayerLoc = v
                                        ns.db.indoorGps = v
                                        if ns.IndoorGPS and ns.IndoorGPS.SyncActive then ns.IndoorGPS.SyncActive() end
                                        if ns.RefreshMap then ns.RefreshMap(true) end
                                    end
                                end,
                                function() return L.TIP_OPT_PLAYER_LOC end),
                            toggleRow("sharePlayerLoc", function() return SettingsDialog.cleanColonVal(L.OPT_SHARE_LOC) end,
                                function() return ns.db.sharePlayerLoc ~= false end, function(v)
                                    ns.db.sharePlayerLoc = v
                                    if ns.RefreshMap then ns.RefreshMap(true) end
                                end,
                                function() return L.TIP_OPT_SHARE_LOC end, playerLocOn),
                            toggleRow("followPlayer", function() return L.OPT_FOLLOW_PLAYER or "Auto-Follow Player" end,
                                function() return ns.db.followPlayer == true end, function(v)
                                    if ns.SetFollowPlayer then ns.SetFollowPlayer(v) else ns.db.followPlayer = v end
                                end,
                                function() return L.TIP_FOLLOW_PLAYER end, playerLocOn),
                            { kind = "choice", key = "playerArrowStyle", list = true,
                                enabled = playerLocOn,
                                text = function() return L.OPT_ARROW_STYLE or "Arrow Color" end,
                                tip = function() return L.TIP_ARROW_STYLE or "Choose player arrow color across 2D, 3D, Official, and Overlay maps." end,
                                options = arrowStyleOptions,
                                get = function() return ns.NormalizePlayerArrowStyle and ns.NormalizePlayerArrowStyle(ns.db.playerArrowStyle) or (ns.db.playerArrowStyle or "cyan") end,
                                set = function(v)
                                    ns.db.playerArrowStyle = ns.NormalizePlayerArrowStyle and ns.NormalizePlayerArrowStyle(v) or v
                                    if ns.RefreshMap then ns.RefreshMap(true) end
                                    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                end },
                            { kind = "choice", key = "routeMode", list = false,
                                text = function() return L.OPT_ROUTE_MODE or "Route Display" end,
                                tip = function() return L.TIP_ROUTE_MODE or "Choose whether to draw the whole route, only the shortest path to the selected boss, or hide route lines." end,
                                options = routeModeOptions,
                                get = function() return ns.GetRouteMode and ns.GetRouteMode() or (ns.db.showPath == false and "off" or (ns.db.routeMode or "all")) end,
                                set = function(v)
                                    if ns.SetRouteMode then ns.SetRouteMode(v) else ns.db.routeMode = v; ns.db.showPath = (v ~= "off") end
                                    if ns.RefreshMap then ns.RefreshMap(true) end
                                    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                end },
                        },
                    },
                    {
                        column = 2,
                        text = { "세계지도·야외 지도", "World & Field Map" },
                        rows = {
                            toggleRow("worldMapPins", function() return L.WORLD_SHOW or SettingsDialog.cleanColonVal(L.OPT_WORLD_PINS) end,
                                function() return ns.db.worldMapPins end, function(v) ns.db.worldMapPins = v end,
                                function() return L.TIP_WORLD_SHOW end),
                            toggleRow("worldMapLabels", function() return L.WORLD_LABELS end,
                                function() return ns.db.worldMapLabels end, function(v) ns.db.worldMapLabels = v end,
                                function() return L.TIP_WORLD_LABELS end, worldPinsOn),
                            toggleRow("worldMapLevels", function() return L.WORLD_LEVELS end,
                                function() return ns.db.worldMapLevels end, function(v) ns.db.worldMapLevels = v end,
                                function() return L.TIP_WORLD_LEVELS end, worldPinsOn),
                            toggleRow("worldMapAutoAlign", function() return L.WORLD_AUTO_ALIGN end,
                                function() return ns.db.worldMapAutoAlign ~= false end, function(v)
                                    ns.db.worldMapAutoAlign = v
                                    if _G.BayzUIWorldMapDock then _G.BayzUIWorldMapDock:Layout() end
                                end,
                                function() return L.TIP_WORLD_AUTO_ALIGN end),
                            toggleRow("mapKeyInDungeon", function() return L.MAP_KEY_DUNGEON end,
                                function() return ns.db.mapKeyInDungeon ~= false end, function(v)
                                    ns.db.mapKeyInDungeon = v
                                    if ns.UpdateDungeonMapKey then ns.UpdateDungeonMapKey() end
                                    if ns.UpdateFieldMapKey then ns.UpdateFieldMapKey(true) end
                                end,
                                function() return L.TIP_MAP_KEY_DUNGEON end),
                            toggleRow("fieldMap", function() return L.FIELD_MAP end,
                                function() return ns.db.fieldMap end, function(v) ns.db.fieldMap = v end,
                                function() return L.FIELD_MAP_TIP end),
                            { kind = "choice", key = "fieldStyle", list = false,
                                enabled = fieldMapOn,
                                text = function() return L.FIELD_STYLE end,
                                tip = function() return L.FIELD_STYLE_TIP end,
                                options = fieldStyleOptions,
                                get = function() return ns.NormalizeFieldStyle and ns.NormalizeFieldStyle(ns.db.fieldStyle) or (ns.db.fieldStyle or "default") end,
                                set = function(v)
                                    ns.db.fieldStyle = ns.NormalizeFieldStyle and ns.NormalizeFieldStyle(v) or v
                                    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                end },
                            { kind = "choice", key = "fieldMapKey", list = true,
                                enabled = fieldMapOn,
                                text = function() return L.FIELD_KEY end,
                                tip = function() return ns.GetFieldMapKeyTooltip and ns.GetFieldMapKeyTooltip() or L.FIELD_KEY_TIP end,
                                options = fieldKeyOptions,
                                get = function() return ns.NormalizeFieldMapKey and ns.NormalizeFieldMapKey(ns.db.fieldMapKey) or "" end,
                                set = function(v)
                                    if ns.SetFieldMapKey then ns.SetFieldMapKey(v) else ns.db.fieldMapKey = v end
                                end },
                            toggleRow("fieldMapEdit", function() return L.FIELD_UNLOCK end,
                                function() return ns.fieldMapEdit == true end, function(v) ns.fieldMapEdit = v end,
                                function()
                                    return locText("FIELD_UNLOCK_TIP", tr(
                                        "오버레이 지도의 편집·미리보기 모드를 켭니다. Alt를 누르지 않아도 이동·크기·확대·투명도를 바로 조정할 수 있으며 던전 밖에서도 미리보기가 표시됩니다.",
                                        "Toggles overlay map preview/edit mode. Move, resize, zoom, and adjust opacity without holding Alt, and preview the overlay outside dungeons."))
                                end, fieldEditOn),
                            { kind = "number", key = "fieldOpacity",
                                enabled = fieldMapOn,
                                text = function() return L.OPT_FIELD_OPACITY or "Overlay Opacity" end,
                                min = 20, max = 100, step = 5, bigStep = 15,
                                get = function() return floor((ns.db.fieldOpacity or 0.65) * 100 + 0.5) end,
                                format = function(v) return tostring(v) .. "%" end,
                                set = function(v)
                                    ns.db.fieldOpacity = ns.ClampFieldOpacity and ns.ClampFieldOpacity(v / 100) or (v / 100)
                                    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                end },
                            { kind = "number", key = "fieldSize",
                                enabled = fieldMapOn,
                                text = function() return L.OPT_FIELD_SIZE or "Overlay Size" end,
                                min = ns.FIELD_SIZE_MIN or 140, max = ns.FIELD_SIZE_MAX or 460, step = 20, bigStep = 40,
                                get = function() return ns.db.fieldSize or 240 end,
                                format = function(v) return tostring(v) .. "px" end,
                                set = function(v)
                                    ns.db.fieldSize = ns.ClampFieldSize and ns.ClampFieldSize(v) or v
                                    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                end },
                        },
                    },
                    {
                        column = 2,
                        text = function() return locText("OPT_MAIN_WINDOW_SEC", tr("메인 창", "Main Window")) end,
                        rows = {
                            { kind = "number", key = "alpha",
                                text = function() return SettingsDialog.cleanColonVal(L.OPT_ALPHA) end,
                                min = 30, max = 100, step = 10, bigStep = 20,
                                get = function() return floor((ns.db.alpha or 0.9) * 100 + 0.5) end,
                                format = function(v) return tostring(v) .. "%" end,
                                set = function(v)
                                    ns.db.alpha = ns.ClampAlpha(v / 100)
                                    ns.ApplyAlpha()
                                end },
                            { kind = "number", key = "combatAlpha",
                                enabled = combatFadeOn,
                                text = function() return L.OPT_COMBAT_ALPHA or "Combat Opacity" end,
                                min = 10, max = 90, step = 5, bigStep = 15,
                                get = function() return floor((ns.db.combatAlpha or 0.35) * 100 + 0.5) end,
                                format = function(v) return tostring(v) .. "%" end,
                                set = function(v)
                                    ns.db.combatAlpha = ns.ClampCombatAlpha and ns.ClampCombatAlpha(v / 100) or (v / 100)
                                    ns.ApplyAlpha()
                                end },
                            { kind = "number", key = "mapSize",
                                text = function() return SettingsDialog.cleanColonVal(L.OPT_SIZE) end,
                                min = ns.MAP_SIZE_MIN or 260, max = ns.MAP_SIZE_MAX or 620, step = 40, bigStep = 80,
                                get = function() return ns.db.mapSize or 380 end,
                                format = function(v) return tostring(v) .. "px" end,
                                set = function(v)
                                    ns.db.mapSize = ns.ClampMapSize(v)
                                    ns.RebuildMap()
                                end },
                        },
                    },
                },
            },
            {
                key = "tools",
                text = { "결산·도구·지원", "Settlement, Tools & Support" },
                sections = {
                    {
                        column = 1,
                        text = { "던전 결산과 편집", "Settlement & Route Edit" },
                        rows = {
                            toggleRow("dungeonSettlement", function() return L.SETTLEMENT_ENABLE end,
                                function() return ns.db.dungeonSettlement end, ns.SetDungeonSettlementEnabled,
                                function() return L.SETTLEMENT_ENABLE_TIP end),
                            toggleRow("settlementAuction", function() return L.SETTLEMENT_USE_AH end,
                                function() return ns.db.settlementAuction end, function(v) ns.db.settlementAuction = v end,
                                function() return L.SETTLEMENT_AH_TIP end, settlementOn),
                            toggleRow("tacticTalks", function() return L.DRAW_NOTIFY end,
                                function() return ns.db.tacticTalks end, function(v) ns.db.tacticTalks = v end,
                                function() return L.DRAW_NOTIFY_TIP end),
                            { kind = "number", key = "settlementDuration",
                                enabled = settlementOn,
                                text = function() return L.SETTLEMENT_DURATION end,
                                tip = function() return L.SETTLEMENT_DURATION_TIP end,
                                min = ns.SETTLEMENT_DURATION_MIN or 0, max = ns.SETTLEMENT_DURATION_MAX or 60,
                                step = 1, bigStep = 5,
                                get = function()
                                    local raw = ns.db and ns.db.settlementDuration
                                    return ns.ClampSettlementDuration and ns.ClampSettlementDuration(raw) or (raw or 10)
                                end,
                                format = function(v)
                                    if v == 0 then return L.EARN_MANUAL or "Manual" end
                                    return L.EARN_SECONDS:format(v)
                                end,
                                set = function(v)
                                    ns.db.settlementDuration = ns.ClampSettlementDuration and ns.ClampSettlementDuration(v) or v
                                    if ns.ApplySettlementDuration then ns.ApplySettlementDuration() end
                                end },
                            { kind = "action", key = "history", text = function() return L.EARNINGS_HISTORY end,
                                run = function() if ns.ShowEarningsHistory then ns.ShowEarningsHistory() end end },
                            toggleRow("instanceCapBadge", function() return L.CAP_ENABLE end,
                                function() return ns.db.instanceCapBadge ~= false end,
                                function(v)
                                    ns.db.instanceCapBadge = v
                                    ns.db.instanceCapHidden = nil
                                    if ns.RefreshInstanceCap then ns.RefreshInstanceCap() end
                                end,
                                function() return L.CAP_ENABLE_TIP end),
                            toggleRow("instanceCapNotify", function() return L.CAP_NOTIFY end,
                                function() return ns.db.instanceCapNotify ~= false end,
                                function(v) ns.db.instanceCapNotify = v end,
                                function() return L.CAP_NOTIFY_TIP end),
                            toggleRow("editMode", function() return SettingsDialog.cleanColonVal(L.OPT_EDIT) end,
                                function() return state.edit end, function(v) ns.SetEditMode(v) end,
                                function() return L.TIP_OPT_EDIT end),
                            { kind = "action", key = "export", text = function() return L.OPT_EXPORT end,
                                run = function() ns.ShowExport() end },
                        },
                    },
                    {
                        column = 2,
                        text = function() return L.SEC_TOOLS or L.TAB_ROUTE end,
                        rows = {
                            { kind = "action", key = "openMap", text = { "던전 경로 지도 열기 (/bzdg)", "Open Dungeon Route Map (/bzdg)" },
                                run = function() ns.ToggleMap() end },
                            { kind = "action", key = "goEntrance", text = function() return L.OPT_GO end,
                                run = function() ns.StartEntrance(state.viewed or state.current or ns.Dungeons[1]) end },
                            { kind = "action", key = "resetProgress", tone = "red", text = function() return L.OPT_RESET end,
                                run = function() ns.ResetProgress(state.current or state.viewed) end },
                            { kind = "action", key = "resetPos", tone = "steel",
                                text = function() return L.OPT_RESET_POS or RESET or "Reset" end,
                                tip = function() return L.TIP_OPT_RESET_POS end,
                                run = function(w)
                                    if (ns.InCombat and ns.InCombat()) or (type(InCombatLockdown) == "function" and InCombatLockdown()) then
                                        if ns.Print then ns.Print(locText("COMBAT_LOCKED", tr("전투 중에는 할 수 없습니다.", "Not available in combat."))) end
                                        return
                                    end
                                    ns.db.frames = {}
                                    ns.db.frames.tacticBoard = nil
                                    ns.db.frames.earningsHistory = nil
                                    ns.db.worldMapAutoAlign = true
                                    ns.db.showIcon = true
                                    if ns.SetIconShown then ns.SetIconShown(true) end
                                    if ns.ResetMapWindowScale then ns.ResetMapWindowScale() end
                                    if ns.GetMapFrame and ns.GetMapFrame() then
                                        ns.GetMapFrame():ClearAllPoints()
                                        ns.GetMapFrame():SetPoint("CENTER", 200, 40)
                                    end
                                    if _G.BayzUI_DungeonGuideIcon then
                                        _G.BayzUI_DungeonGuideIcon:SetScale(1)
                                        local gp = _G.BayzUI_GamePad or ns.GamePad
                                        if gp and gp.PlaceLauncherDefault then
                                            gp.PlaceLauncherDefault(_G.BayzUI_DungeonGuideIcon)
                                        else
                                            _G.BayzUI_DungeonGuideIcon:ClearAllPoints()
                                            _G.BayzUI_DungeonGuideIcon:SetPoint("RIGHT", UIParent, "RIGHT", -260, 120)
                                        end
                                        _G.BayzUI_DungeonGuideIcon:Show()
                                    end
                                    if _G.BayzUI_DungeonGuideHUD then
                                        _G.BayzUI_DungeonGuideHUD:ClearAllPoints()
                                        _G.BayzUI_DungeonGuideHUD:SetPoint("TOP", 0, -110)
                                    end
                                    if _G.BayzUI_DungeonGuideArrow then
                                        _G.BayzUI_DungeonGuideArrow:ClearAllPoints()
                                        _G.BayzUI_DungeonGuideArrow:SetPoint("TOP", 0, -190)
                                    end
                                    local tacticBoard = (ns.RaidTacticsView and ns.RaidTacticsView.GetBoard and ns.RaidTacticsView.GetBoard())
                                        or rawget(_G, "BayzUI_DungeonGuideTacticBoard")
                                    if type(tacticBoard) == "table" and tacticBoard.ClearAllPoints then
                                        tacticBoard:ClearAllPoints()
                                        tacticBoard:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
                                    end
                                    local earningsHistory = rawget(_G, "BayzUIDungeonEarningsHistory")
                                    if type(earningsHistory) == "table" and earningsHistory.ClearAllPoints then
                                        earningsHistory:ClearAllPoints()
                                        earningsHistory:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
                                    end
                                    ns.db.fieldZoom = 1
                                    if ns.ResetFieldMapPosition then
                                        ns.ResetFieldMapPosition()
                                    elseif _G.BayzUI_DungeonGuideFieldMap then
                                        _G.BayzUI_DungeonGuideFieldMap:ClearAllPoints()
                                        _G.BayzUI_DungeonGuideFieldMap:SetPoint("RIGHT", UIParent, "RIGHT", -40, 65)
                                    end
                                    if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                    if ns.InstanceCap and ns.InstanceCap.ResetPosition then ns.InstanceCap.ResetPosition() end
                                    if ns.db.firstLayout then
                                        ns.FirstLayout(ns.db)
                                        local map = ns.GetMapFrame and ns.GetMapFrame()
                                        if map then map:SetScale(ns.db.scale) end
                                        ns.PlaceFirst(map, "map")
                                        ns.PlaceFirst(_G.BayzUI_DungeonGuideHUD, "hud")
                                        ns.PlaceFirst(_G.BayzUI_DungeonGuideArrow, "arrow")
                                        ns.PlaceFirst(tacticBoard, "tacticBoard")
                                        ns.PlaceFirst(_G.BayzUI_DungeonGuideFieldMap, "fieldMap")
                                        if ns.RefreshFieldMap then ns.RefreshFieldMap() end
                                    end
                                    if _G.BayzUIWorldMapDock then _G.BayzUIWorldMapDock:Layout() end
                                    if w then w:ResetPlace() end
                                    ns.Print(L.RESET_POS_DONE)
                                end },
                            { kind = "donate", key = "donate", run = function() ns.ShowDonate() end },
                        },
                    },
                },
            },
        },
    })
    return settingsWin
end

function SettingsDialog.buildConfigWindow()
    local w = ensureWindow()
    if not w then return nil end
    local f = w:Frame() or w:Open()
    if f then
        f.RefreshCfg = function()
            w:Refresh()
            if canvasHandle and canvasHandle.Refresh then canvasHandle.Refresh() end
        end
    end
    return f
end

function ns.ToggleConfig()
    if not ns.db then ns.InitDB() end
    local w = ensureWindow()
    if w then w:Toggle() end
end

local function attachCanvasStatusCard(panelFrame)
    if not panelFrame or panelFrame._dgStatusCard then return end
    local card = CreateFrame("Frame", nil, panelFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    card:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", 5, -220)
    card:SetSize(558, 72)
    if card.SetBackdrop then
        card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        card:SetBackdropColor(0.063, 0.086, 0.114, 0.94)
        card:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.85)
    end
    local bar = card:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:SetHeight(2)
    bar:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.90)

    local heading = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    heading:SetPoint("TOPLEFT", 12, -8)
    heading:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    heading:SetText(tr("실시간 상태", "LIVE STATUS"))

    local chipLabels = { "OPT_STATUS_DUNGEON", "OPT_STATUS_BOSSES", "OPT_STATUS_GPS", "OPT_STATUS_OVERLAY", "OPT_STATUS_SHARED" }
    local chipFallbacks = { "Dungeon", "Bosses", "GPS", "Overlay", "Data" }
    local chipW = { 164, 78, 96, 86, 102 }
    local chips = {}
    local cx = 12
    for i = 1, #chipLabels do
        local c = CreateFrame("Frame", nil, card, BackdropTemplateMixin and "BackdropTemplate" or nil)
        c:SetPoint("TOPLEFT", cx, -26)
        c:SetSize(chipW[i], 36)
        if c.SetBackdrop then
            c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
            c:SetBackdropColor(0.098, 0.133, 0.169, 0.96)
            c:SetBackdropBorderColor(0.204, 0.298, 0.357, 0.78)
        end
        c.k = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        c.k:SetPoint("TOPLEFT", 7, -5)
        c.k:SetPoint("TOPRIGHT", -5, -5)
        c.k:SetJustifyH("LEFT")
        if c.k.SetWordWrap then c.k:SetWordWrap(false) end
        c.v = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.v:SetPoint("BOTTOMLEFT", 7, 5)
        c.v:SetPoint("BOTTOMRIGHT", -5, 5)
        c.v:SetJustifyH("LEFT")
        if c.v.SetWordWrap then c.v:SetWordWrap(false) end
        chips[i] = c
        cx = cx + chipW[i] + 4
    end

    local function refreshStatusCard()
        local st = ns.state or state
        local cur = st and st.current or nil
        local active = cur or (st and st.viewed) or (ns.SuggestDungeon and ns.SuggestDungeon()) or nil
        local translate = ns.GetLocalizedText
        local dName = active and ((translate and translate(active.name)) or active.key) or locText("OPT_STATUS_NONE", "None")
        if active and not cur then
            dName = dName .. " [" .. locText("OPT_STATUS_SUG", "Sug") .. "]"
        end
        local done, total = 0, 0
        if active and ns.ComputeDungeonProgressCounts then
            done, total = ns.ComputeDungeonProgressCounts(active)
        end
        local gpsOn = not (ns.db and (ns.db.showPlayerLoc == false or ns.db.indoorGps == false))
        local gpsFollow = gpsOn and ns.db and ns.db.followPlayer == true
        local gpsTxt = not gpsOn and locText("OPT_STATUS_OFF", "OFF")
            or (gpsFollow and (locText("OPT_STATUS_ON", "ON") .. " · " .. locText("OPT_STATUS_FOLLOW", "Follow"))
            or (locText("OPT_STATUS_ON", "ON") .. " · " .. locText("OPT_STATUS_MANUAL", "Manual")))
        local ovOn = ns.db and ns.db.fieldMap ~= false
        local ovTxt = ovOn and locText("OPT_STATUS_ON", "ON") or locText("OPT_STATUS_OFF", "OFF")
        local dataLib = rawget(_G, "BayzUI_Data")
        local dataReady = type(dataLib) == "table"
        local dataTxt = dataReady and locText("OPT_STATUS_READY", "Ready") or locText("OPT_STATUS_NONE", "None")
        if dataReady and type(dataLib.IndexInfo) == "function" then
            local okInfo, info = pcall(dataLib.IndexInfo)
            if okInfo and type(info) == "table" and info.stale then
                dataTxt = dataTxt .. " !"
            end
        end

        local vals = {
            { dName, cur and { 0.34, 0.88, 0.56 } or { 0.93, 0.96, 0.97 } },
            { string.format("%d / %d", done or 0, total or 0), (total > 0 and done >= total) and { 0.34, 0.88, 0.56 } or { 1.0, 0.84, 0.42 } },
            { gpsTxt, gpsOn and { 0.34, 0.88, 0.82 } or { 0.56, 0.62, 0.68 } },
            { ovTxt, ovOn and { 0.34, 0.88, 0.56 } or { 0.56, 0.62, 0.68 } },
            { dataTxt, dataReady and { 0.34, 0.88, 0.56 } or { 0.88, 0.50, 0.42 } },
        }
        for i = 1, #chips do
            chips[i].k:SetText(locText(chipLabels[i], chipFallbacks[i]))
            chips[i].v:SetText(vals[i][1])
            chips[i].v:SetTextColor(vals[i][2][1], vals[i][2][2], vals[i][2][3])
        end
    end

    card.refresh = refreshStatusCard
    panelFrame._dgStatusCard = card
    if panelFrame.HookScript then
        panelFrame:HookScript("OnShow", refreshStatusCard)
    end
    refreshStatusCard()
end

function ns.RegisterOptionsPanel()
    if canvasHandle then return end
    local lib = rawget(_G, "BayzUISettings")
    if type(lib) == "table" and type(lib.RegisterCanvas) == "function" then
        canvasHandle = lib.RegisterCanvas({
            name = "BayzUI - Dungeon Guide",
            frameName = "BayzUI_DungeonGuideOptionsPanel",
            icon = ROUTE_GUIDE_ICON,
            accent = ACCENT,
            command = "/bzdg config",
            text = tr,
            desc = function()
                return locText("OPT_SETTINGS_MAIN_DESC",
                    tr("던전 공략 경로, 우두머리·희귀 몹 위치, 던전 퀘스트 및 세계지도 던전 입구를 안내합니다.",
                        "Displays dungeon routes, boss & rare locations, dungeon quests, and world map dungeon entrances."))
            end,
            openText = function()
                return locText("OPT_OPEN_BTN", tr("설정 (/bzdg config)", "Settings (/bzdg config)"))
            end,
            mainText = function()
                return locText("OPT_OPEN_MAP_BTN", tr("던전 지도 열기 (/bzdg)", "Open Dungeon Map (/bzdg)"))
            end,
            onOpen = function() ns.ToggleConfig() end,
            onMain = function() ns.ToggleMap() end,
            hint = function()
                return locText("OPT_SETTINGS_HINT",
                    tr("채팅창에 /bzdg (던전 지도) 또는 /bzdg config (설정)를 입력해도 열립니다.",
                        "Type /bzdg (dungeon map) or /bzdg config (settings) in chat."))
            end,
        })
        if canvasHandle and canvasHandle.Frame then
            local pFrame = canvasHandle.Frame()
            if pFrame then attachCanvasStatusCard(pFrame) end
            local origRefresh = canvasHandle.Refresh
            canvasHandle.Refresh = function()
                if origRefresh then origRefresh() end
                local pf = canvasHandle.Frame()
                if pf and pf._dgStatusCard and pf._dgStatusCard.refresh then
                    pf._dgStatusCard.refresh()
                end
            end
        end
    end
end

ns.GetConfigFrame = function()
    return settingsWin and settingsWin:Frame() or nil
end
