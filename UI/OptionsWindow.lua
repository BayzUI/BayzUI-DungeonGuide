local _, ns = ...
local ipairs, pcall, rawget, tonumber, tostring, type =
    ipairs, pcall, rawget, tonumber, tostring, type
local floor = math.floor

local PANEL_LANG_INDEX = { deDE = 1, frFR = 2, esES = 3, esMX = 3, ruRU = 4, zhCN = 5, zhTW = 6, de = 1, fr = 2, es = 3, ru = 4 }
local function panelText(code, ko, en, others)
    if code == "koKR" or code == "ko" then return ko end
    local index = PANEL_LANG_INDEX[code or ""]
    return (index and others and others[index]) or en
end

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

function SettingsDialog.cleanColonVal(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("%s*:.*$", ""):gsub("%s*：.*$", ""):gsub("%s*%%.*$", ""))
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
        applyPanelBackdrop(exportFrame, 0.95)
        exportFrame:SetSize(440, 280)
        exportFrame:SetPoint("CENTER")
        ns.UIKit:ElevateModal(exportFrame, 260)
        exportFrame:EnableMouse(true)
        exportFrame:SetMovable(true)
        exportFrame:RegisterForDrag("LeftButton")
        exportFrame:SetScript("OnDragStart", exportFrame.StartMoving)
        exportFrame:SetScript("OnDragStop", exportFrame.StopMovingOrSizing)
        local hint = exportFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        hint:SetPoint("TOPLEFT", 8, -8)
        ns.GetLocalizedEntryField(hint, "EXPORT_HINT")
        local close = createStyledButtonEntry(exportFrame, "X", 22, nil, function() exportFrame:Hide() end)
        close:SetPoint("TOPRIGHT", -6, -4)
        local scrollFrame = CreateFrame("ScrollFrame", nil, exportFrame, "UIPanelScrollFrameTemplate")
        scrollFrame:SetPoint("TOPLEFT", 8, -28)
        scrollFrame:SetPoint("BOTTOMRIGHT", -28, 8)
        local edit = CreateFrame("EditBox", nil, scrollFrame)
        edit:SetMultiLine(true)
        edit:SetFontObject(ChatFontNormal)
        edit:SetWidth(390)
        edit:SetAutoFocus(false)
        edit:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
        scrollFrame:SetScrollChild(edit)
        exportFrame.edit = edit
        if UISpecialFrames then tinsert(UISpecialFrames, "BayzUI_DungeonGuideExport") end
    end
    ns.UIKit:ElevateModal(exportFrame, 260)
    exportFrame.edit:SetText(exportText)
    exportFrame:Show()
    if exportFrame.Raise then exportFrame:Raise() end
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

    local function toggleRow(key, labelFn, getFn, setFn, tipFn)
        return {
            kind = "toggle",
            key = key,
            text = labelFn,
            tip = tipFn,
            get = getFn,
            set = function(v)
                setFn(v and true or false)
                if ns.RefreshAll then ns.RefreshAll() end
            end,
        }
    end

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
                                function() return ns.db.showPlayerLoc ~= false end, function(v)
                                    ns.db.showPlayerLoc = v
                                    if ns.RefreshMap then ns.RefreshMap(true) end
                                end,
                                function() return L.TIP_OPT_PLAYER_LOC end),
                            toggleRow("sharePlayerLoc", function() return SettingsDialog.cleanColonVal(L.OPT_SHARE_LOC) end,
                                function() return ns.db.sharePlayerLoc ~= false end, function(v)
                                    ns.db.sharePlayerLoc = v
                                    if ns.RefreshMap then ns.RefreshMap(true) end
                                end,
                                function() return L.TIP_OPT_SHARE_LOC end),
                            toggleRow("rpgMode", function() return tr("도감 RPG 탐험 해금 모드", "RPG Discovery Unlock Mode") end,
                                function() return ns.db.rpgMode == true end, function(v) ns.db.rpgMode = v end,
                                function() return tr("던전 마지막 우두머리 처치 시 도감 페이지를 해금하는 탐험 모드를 켭니다.", "Unlock dungeon journal pages by defeating each dungeon's final boss.") end),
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
                                function() return L.TIP_WORLD_LABELS end),
                            toggleRow("worldMapLevels", function() return L.WORLD_LEVELS end,
                                function() return ns.db.worldMapLevels end, function(v) ns.db.worldMapLevels = v end,
                                function() return L.TIP_WORLD_LEVELS end),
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
                                end,
                                function() return L.TIP_MAP_KEY_DUNGEON end),
                            toggleRow("fieldMap", function() return L.FIELD_MAP end,
                                function() return ns.db.fieldMap end, function(v) ns.db.fieldMap = v end,
                                function() return L.FIELD_MAP_TIP end),
                            toggleRow("fieldMapEdit", function() return L.FIELD_UNLOCK end,
                                function() return ns.fieldMapEdit == true end, function(v) ns.fieldMapEdit = v end,
                                function() return L.FIELD_MAP_TIP end),
                            { kind = "number", key = "alpha",
                                text = function() return SettingsDialog.cleanColonVal(L.OPT_ALPHA) end,
                                min = 30, max = 100, step = 10, bigStep = 20,
                                get = function() return floor((ns.db.alpha or 0.9) * 100 + 0.5) end,
                                format = function(v) return tostring(v) .. "%" end,
                                set = function(v)
                                    ns.db.alpha = ns.ClampAlpha(v / 100)
                                    ns.ApplyAlpha()
                                end },
                            { kind = "number", key = "mapSize",
                                text = function() return SettingsDialog.cleanColonVal(L.OPT_SIZE) end,
                                min = 260, max = 660, step = 40, bigStep = 80,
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
                                function() return L.SETTLEMENT_AH_TIP end),
                            { kind = "action", key = "history", text = function() return L.EARNINGS_HISTORY end,
                                run = function() if ns.ShowEarningsHistory then ns.ShowEarningsHistory() end end },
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
                            { kind = "action", key = "resetProgress", text = function() return L.OPT_RESET end,
                                run = function() ns.ResetProgress(state.current or state.viewed) end },
                            { kind = "action", key = "resetPos", tone = "steel",
                                text = function() return L.OPT_RESET_POS or RESET or "Reset" end,
                                tip = function() return L.TIP_OPT_RESET_POS end,
                                run = function(w)
                                    ns.db.frames = {}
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
                return panelText(ns.locale,
                    "던전 공략 경로, 우두머리·희귀 몹 위치, 던전 퀘스트 및 세계지도 던전 입구를 안내합니다.",
                    "Displays dungeon routes, boss & rare locations, dungeon quests, and world map dungeon entrances.",
                    {
                        "Zeigt Dungeon-Routen, Bosse und seltene Gegner, Dungeon-Quests und Dungeon-Eingänge auf der Weltkarte.",
                        "Affiche les itinéraires de donjon, les boss et monstres rares, les quêtes de donjon et les entrées sur la carte du monde.",
                        "Muestra rutas de mazmorra, jefes y monstruos raros, misiones de mazmorra y entradas en el mapa del mundo.",
                        "Показывает маршруты подземелий, боссов и редких монстров, задания подземелий и входы на карте мира.",
                        "显示地下城路线、首领与稀有怪位置、地下城任务以及世界地图上的地下城入口。",
                        "顯示地城路線、首領與稀有怪位置、地城任務以及世界地圖上的地城入口。",
                    })
            end,
            openText = function()
                local code = ns.locale
                return ((code == "ko" or code == "koKR") and "설정" or (L.BTN_MENU or "Settings")) .. " (/bzdg config)"
            end,
            mainText = { "던전 지도 열기 (/bzdg)", "Open Dungeon Map (/bzdg)" },
            onOpen = function() ns.ToggleConfig() end,
            onMain = function() ns.ToggleMap() end,
            hint = function()
                return panelText(ns.locale,
                    "채팅창에 /bzdg (던전 지도) 또는 /bzdg config (설정)를 입력해도 열립니다.",
                    "Type /bzdg (dungeon map) or /bzdg config (settings) in chat.",
                    {
                        "Du kannst die Einstellungen auch mit /bzdg oder /bzdg config im Chat öffnen.",
                        "Vous pouvez aussi ouvrir les options en tapant /bzdg ou /bzdg config dans le chat.",
                        "También puedes abrir las opciones escribiendo /bzdg o /bzdg config en el chat.",
                        "Настройки также открываются командой /bzdg или /bzdg config в чате.",
                        "也可以在聊天框输入 /bzdg 或 /bzdg config 打开设置。",
                        "也可以在聊天框輸入 /bzdg 或 /bzdg config 開啟設定。",
                    })
            end,
        })
    end
end

ns.GetConfigFrame = function()
    return settingsWin and settingsWin:Frame() or nil
end
