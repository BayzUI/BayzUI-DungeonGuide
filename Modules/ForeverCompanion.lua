local _, ns = ...
local type, pairs, ipairs, tonumber, tostring, pcall, math, table, string =
    type, pairs, ipairs, tonumber, tostring, pcall, math, table, string

local FC = {}
ns.ForeverCompanion = FC

local MAX_ROLL_HISTORY = 60

local function isKo()
    return ns.locale == "ko" or ns.locale == "koKR"
end

local function tr(ko, en)
    return isKo() and ko or en
end

local function safeStr(v)
    if ns.CoerceSafeString then
        local s = ns.CoerceSafeString(v)
        return (s and s ~= "") and s or nil
    end
    return (type(v) == "string" and v ~= "") and v or nil
end

local function safeNum(v)
    if ns.CoerceSafeNumber then
        return ns.CoerceSafeNumber(v)
    end
    return type(v) == "number" and v or nil
end

local function safeBool(v)
    if ns.IsTruthySafeValue then
        return ns.IsTruthySafeValue(v)
    end
    return v == true
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return end
    if ns.UnwrapSafeValue then
        return ns.UnwrapSafeValue(fn, ...)
    end
    local function pass(ok, ...)
        if ok then return ... end
    end
    return pass(pcall(fn, ...))
end

local function stripHyperlinks(s)
    if type(s) ~= "string" then return "" end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|cn[^:]+:", "")
    s = s:gsub("|H.-|h", "")
    s = s:gsub("|h", "")
    s = s:gsub("|r", "")
    return s
end

local function rollStore()
    if not ns.char then return nil end
    if type(ns.char.lootRollHistory) ~= "table" then ns.char.lootRollHistory = {} end
    return ns.char.lootRollHistory
end

local function stripLootTags(msg)
    if type(msg) ~= "string" then return "" end
    return (msg:gsub("|HlootHistory:[^|]*|h%[?[^|%]]*%]?|h", ""))
end

local function classifyRollAction(msg)
    local lower = string.lower(msg)
    if msg:find("입찰", 1, true) or lower:find("need", 1, true) then return "NEED", tr("입찰", "Need"), "|cff4ee885" end
    if msg:find("부특", 1, true) or lower:find("off%-?spec") then return "OS", tr("부특", "Off-Spec"), "|cff58c8ff" end
    if msg:find("형상", 1, true) or lower:find("transmog", 1, true) or lower:find("mog", 1, true) then return "MOG", tr("형상", "Transmog"), "|cffd48cff" end
    if msg:find("마력 추출", 1, true) or msg:find("마출", 1, true) or lower:find("disenchant", 1, true) then return "DE", tr("마출", "Disenchant"), "|cff9c80ff" end
    if msg:find("차비", 1, true) or lower:find("greed", 1, true) then return "GREED", tr("차비", "Greed"), "|cffffd258" end
    if msg:find("포기", 1, true) or lower:find("passed on", 1, true) or lower:find("pass", 1, true) then return "PASS", tr("포기", "Pass"), "|cff9aa8b4" end
    if msg:find("획득", 1, true) or lower:find("won:", 1, true) or lower:find("receives loot", 1, true) then return "WIN", tr("획득", "Won"), "|cffffa844" end
    return nil
end

function FC.RecordRollLine(rawMsg)
    local msg = safeStr(rawMsg)
    if not msg then return false end
    msg = stripLootTags(msg)
    local link = msg:match("(|c%x%x%x%x%x%x%x%x|Hitem:[^|]+|h%[[^%]]+%]|h|r)")
        or msg:match("(|cn[^:]+:|Hitem:[^|]+|h%[[^%]]+%]|h|r)")
        or msg:match("(|Hitem:[^|]+|h%[[^%]]+%]|h)")
    if not link then return false end
    local plain = stripHyperlinks(msg)
    local rollText = plain:gsub("%[[^%]]+%]", "")
    local rollVal = tonumber(rollText:match("(%d+)%s*%(1%-100%)"))
        or tonumber(rollText:match("Roll%s*%-%s*(%d+)"))
        or tonumber(rollText:match(":%s*(%d+)"))
        or tonumber(rollText:match("주사위.-(%d+)"))
    local action, actionLabel, color = classifyRollAction(rollText)
    if not action then return false end

    if action == "WIN" and not (rollText:find("주사위", 1, true) or rollText:lower():find("won:", 1, true)) then
        return false
    end
    local store = rollStore()
    if not store then return false end
    local itemID = tonumber(link:match("item:(%d+)"))
    local itemName = link:match("%[([^%]]+)%]") or ("Item #" .. tostring(itemID or 0))
    local entry = {
        ts = (type(time) == "function" and time()) or 0,
        action = action,
        actionLabel = actionLabel,
        color = color,
        roll = rollVal,
        itemID = itemID,
        itemName = itemName,
        link = link,
        text = msg,
    }
    table.insert(store, 1, entry)
    while #store > MAX_ROLL_HISTORY do table.remove(store) end
    if ns.RefreshEarningsHistory then pcall(ns.RefreshEarningsHistory) end
    return true
end

function FC.GetRollHistory()
    return rollStore() or {}
end

function FC.ClearRollHistory()
    if ns.char then ns.char.lootRollHistory = {} end
    if ns.RefreshEarningsHistory then pcall(ns.RefreshEarningsHistory) end
end

FC.SUMMON_ITEMS = {
    [275989] = {
        boss = { ko = "무시당한 린 (달라란 시가지 비밀 보스)", en = "Lyn the Ignored (City of Dalaran Secret Boss)" },
        steps = {
            ko = {
                "1. 그림자송곳니 성채 아루갈 뒤편에서 '검은 서적' 획득",
                "2. 은빛소나무 숲 호박빛 제분소(63.4, 64.3) 지맥 집중장치에서 '달라란의 서적' 제작",
                "3. 달라란 시가지 내부 숨겨진 서고 제단에서 사용해 무시당한 린 소환",
            },
            en = {
                "1. Loot the Black Tome behind Arugal in Shadowfang Keep",
                "2. Craft Tome of Dalaran at Ambermill Leyline Focus (Silverpine 63.4, 64.3)",
                "3. Use inside City of Dalaran's arcane library altar to summon Lyn the Ignored",
            },
        },
    },
    [9240] = {
        boss = { ko = "가즈릴라 (줄파락)", en = "Gahz'rilla (Zul'Farrak)" },
        steps = {
            ko = {
                "1. 동부 내륙지 줄란 제단에서 신성한 망치 획득 후 진타알로 정상 제단에서 충전",
                "2. 줄파락 중앙 연못 옆 징을 쳐서 가즈릴라 소환",
            },
            en = {
                "1. Loot Sacred Mallet in Hinterlands and empower it atop Jintha'Alor",
                "2. Strike the gong beside Zul'Farrak's pool to summon Gahz'rilla",
            },
        },
    },
    [277136] = {
        boss = { ko = "지하굴 감옥 구역 (델리나르·라부스·소냐)", en = "Barrow Deeps Prison Wing (Del'lynar, Ravus, Sonya)" },
        steps = {
            ko = {
                "1. 지하굴 전반 5보스 파편 합성 → 감시자 평판 우호적 재료 반납으로 획득",
                "2. 공대원 중 1명이 보유 시 한기포효 동쪽 감옥 문 개방 가능",
            },
            en = {
                "1. Combine 5 corrupted shards + Watchers Honored materials at Thera Duskwhisper",
                "2. One raid member carrying the brooch opens the prison gate east of Chillhowl",
            },
        },
    },
    [10663] = {
        boss = { ko = "학카르의 화신 (가라앉은 사원)", en = "Avatar of Hakkar (Sunken Temple)" },
        steps = {
            ko = { "가라앉은 사원 중앙 단상에서 학카르의 알을 사용해 소환 이벤트 시작" },
            en = { "Use Egg of Hakkar at Sunken Temple's central dais to start the summon event" },
        },
    },
    [22057] = {
        boss = { ko = "티어 0.5 소환 우두머리 (발탈라크·이사리엔 등)", en = "Tier 0.5 Summoned Bosses (Lord Valthalak, Isalien, etc.)" },
        steps = {
            ko = { "티어 0.5 퀘스트 단계 해당 방에서 소환 화로를 배치해 추가 우두머리 소환" },
            en = { "Place the Brazier of Beckoning in the designated Tier 0.5 boss room" },
        },
    },
}

FC.SUMMON_BOSS_HINTS = {
    ["lyn"] = {
        ko = "소환 방법: 그림자송곳니 아루갈 뒤 검은 서적 + 은빛소나무 숲(63.4, 64.3) 지맥에서 '달라란의 서적' 제작 후 사용",
        en = "Summon: Combine Black Tome (behind Arugal) at Silverpine (63.4, 64.3) into Tome of Dalaran, then use inside",
        itemID = 275989,
    },
    ["umbrinoth"] = {
        ko = "소환 방법: 소냐 다크할로우 처치 후 시신을 부활시키고 대화해 북쪽 녹색 균열 통로(사슬의 금고) 개방",
        en = "Summon: Resurrect Sonya Darkhallow after defeating her and speak to open the Vault of Chains",
    },
    ["gharalis"] = {
        ko = "소환 방법: 섬 주변 수중 진주 3개를 모아 중앙 제단에 동시에 배치",
        en = "Summon: Gather 3 pearls around the water platform and place them on the altar stands together",
    },
    ["gahzrilla"] = {
        ko = "소환 방법: 줄파락의 망치(9240)로 연못 옆 징 타격",
        en = "Summon: Strike the gong by the pool with Mallet of Zul'Farrak (9240)",
        itemID = 9240,
    },
    ["valthalak"] = {
        ko = "소환 방법: 티어 0.5 소환 화로(22057)를 검은바위 첨탑 상층 야수 방/드라키사스 구역에서 사용",
        en = "Summon: Use Brazier of Beckoning (22057) during the Tier 0.5 quest chain",
        itemID = 22057,
    },
}

function FC.GetBossSummonHint(dungeonKey, step)
    if type(step) ~= "table" then return nil end
    local dKey = type(dungeonKey) == "table" and dungeonKey.key or dungeonKey
    local id = string.lower(tostring(step.id or ""))
    local en = string.lower(tostring((step.name and step.name.en) or ""))
    local ko = tostring((step.name and step.name.ko) or "")
    if dKey == "dala" and (en:find("lyn", 1, true) or ko:find("린", 1, true)) then
        return tr(FC.SUMMON_BOSS_HINTS.lyn.ko, FC.SUMMON_BOSS_HINTS.lyn.en)
    elseif en:find("umbrinoth", 1, true) or (id == "s9" and dKey == "barrow-deeps") then
        return tr(FC.SUMMON_BOSS_HINTS.umbrinoth.ko, FC.SUMMON_BOSS_HINTS.umbrinoth.en)
    elseif en:find("gharalis", 1, true) then
        return tr(FC.SUMMON_BOSS_HINTS.gharalis.ko, FC.SUMMON_BOSS_HINTS.gharalis.en)
    elseif en:find("gahz'rilla", 1, true) or ko:find("가즈릴라", 1, true) then
        return tr(FC.SUMMON_BOSS_HINTS.gahzrilla.ko, FC.SUMMON_BOSS_HINTS.gahzrilla.en)
    elseif en:find("valthalak", 1, true) or ko:find("발탈라크", 1, true) then
        return tr(FC.SUMMON_BOSS_HINTS.valthalak.ko, FC.SUMMON_BOSS_HINTS.valthalak.en)
    end
    return nil
end

function FC.InjectSummonItemTooltip(tooltip, itemID)
    itemID = safeNum(itemID)
    local info = itemID and FC.SUMMON_ITEMS[itemID]
    if not (info and tooltip and tooltip.AddLine) then return false end
    tooltip:AddLine(" ")
    tooltip:AddLine("|cffea837e" .. tr("보스 소환 안내", "Boss Summon Guide") .. ":|r " .. tr(info.boss.ko, info.boss.en), 1, 0.85, 0.45, true)
    local list = isKo() and info.steps.ko or info.steps.en
    for _, line in ipairs(list) do
        tooltip:AddLine("  " .. line, 0.88, 0.92, 0.96, true)
    end
    return true
end

if TooltipDataProcessor and type(TooltipDataProcessor.AddTooltipPostCall) == "function" and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip, data)
        if type(data) ~= "table" then return end
        local id = safeNum(data.id)
        if id and FC.SUMMON_ITEMS[id] then
            pcall(FC.InjectSummonItemTooltip, tooltip, id)
        end
    end)
end

FC.lootFilter = "all"
local FILTER_ORDER = { "all", "usable", "resist", "tier1", "wish" }

local CLASS_ARMOR = {
    WARRIOR = { [1]=true, [2]=true, [3]=true, [4]=true, [6]=true },
    PALADIN = { [1]=true, [2]=true, [3]=true, [4]=true, [6]=true, [7]=true },
    HUNTER  = { [1]=true, [2]=true, [3]=true },
    SHAMAN  = { [1]=true, [2]=true, [3]=true, [6]=true, [9]=true },
    ROGUE   = { [1]=true, [2]=true },
    DRUID   = { [1]=true, [2]=true, [8]=true },
    PRIEST  = { [1]=true },
    MAGE    = { [1]=true },
    WARLOCK = { [1]=true },
}

local TIER1_TOKEN_IDS = {
    [279024] = "warden",    [279025] = "sentinel", [279026] = "harbinger",
    [279028] = "warden",    [279029] = "sentinel", [279030] = "harbinger",
    [279031] = "warden",    [279032] = "sentinel", [279033] = "harbinger",
    [279034] = "warden",    [279035] = "sentinel", [279036] = "harbinger",
    [279037] = "warden",    [279038] = "sentinel", [279039] = "harbinger",
    [279040] = "warden",    [279041] = "sentinel", [279042] = "harbinger",
}

local CLASS_T1_GROUP = {
    WARRIOR = "harbinger", SHAMAN = "harbinger", WARLOCK = "harbinger",
    PALADIN = "sentinel",  ROGUE = "sentinel",   PRIEST = "sentinel",
    HUNTER  = "warden",    MAGE = "warden",      DRUID = "warden",
}

function FC.SetLootFilter(mode)
    for _, m in ipairs(FILTER_ORDER) do
        if m == mode then FC.lootFilter = m; return m end
    end
    FC.lootFilter = "all"
    return "all"
end

function FC.CycleLootFilter()
    for i, m in ipairs(FILTER_ORDER) do
        if m == FC.lootFilter then
            FC.lootFilter = FILTER_ORDER[(i % #FILTER_ORDER) + 1]
            return FC.lootFilter
        end
    end
    FC.lootFilter = "all"
    return "all"
end

function FC.GetLootFilterLabel(mode)
    mode = mode or FC.lootFilter
    if mode == "usable" then return tr("착용가능", "Usable") end
    if mode == "resist" then return tr("저항력", "Resist") end
    if mode == "tier1"  then return tr("티어1", "Tier 1") end
    if mode == "wish"   then return tr("찜목록", "Wish") end
    return tr("전체", "All")
end

function FC.IsWishlisted(itemID)
    itemID = safeNum(itemID)
    if not itemID then return false end
    local bgf = rawget(_G, "BayzUI_BestGear")
    if type(bgf) == "table" then
        if type(bgf.Compare) == "table" and type(bgf.Compare.IsWish) == "function" then
            local w = safeCall(bgf.Compare.IsWish, itemID)
            if safeBool(w) then return true end
        end
        if type(bgf.Forever) == "table" and type(bgf.Forever.IsWishlisted) == "function" then
            local w = safeCall(bgf.Forever.IsWishlisted, itemID)
            if safeBool(w) then return true end
        end
        if type(bgf.IsReviewWish) == "function" then
            local w = safeCall(bgf.IsReviewWish, itemID)
            if safeBool(w) then return true end
        end
    end
    return ns.db and type(ns.db.lootWishlist) == "table" and ns.db.lootWishlist[itemID] == true
end

function FC.ToggleWishlist(itemID)
    itemID = safeNum(itemID)
    if not itemID then return false end
    local nextState = not FC.IsWishlisted(itemID)
    if ns.db then
        ns.db.lootWishlist = ns.db.lootWishlist or {}
        ns.db.lootWishlist[itemID] = nextState or nil
    end
    local bgf = rawget(_G, "BayzUI_BestGear")
    if type(bgf) == "table" and type(bgf.Compare) == "table" and type(bgf.Compare.SetWish) == "function" then
        pcall(bgf.Compare.SetWish, itemID, nextState)
    end
    return nextState
end

local function itemMatchesFilter(itemID, mode, cls)
    if mode == "all" then return true end
    itemID = safeNum(itemID)
    if not itemID then return false end
    if mode == "wish" then return FC.IsWishlisted(itemID) end
    if mode == "tier1" then
        local grp = TIER1_TOKEN_IDS[itemID]
        if not grp then return false end
        local myGrp = cls and CLASS_T1_GROUP[cls]
        return not myGrp or grp == myGrp
    end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local getStats = (C_Item and C_Item.GetItemStats) or GetItemStats
    if mode == "resist" and type(getStats) == "function" then
        local stats = safeCall(getStats, "item:" .. tostring(itemID))
        if (not ns.IsReadableValue or ns.IsReadableValue(stats)) and type(stats) == "table" then
            for k, v in pairs(stats) do
                local ks = safeStr(k)
                local vn = safeNum(v)
                if not vn then
                    local vs = safeStr(v)
                    if vs then vn = tonumber(vs) end
                end
                if ks and ks:find("RESISTANCE", 1, true) and vn and vn > 0 then
                    return true
                end
            end
        end
        return false
    end
    if mode == "usable" and type(getInfo) == "function" then
        local name, _, _, _, _, _, _, _, equipLoc, _, _, classID, subClassID = safeCall(getInfo, itemID)
        name = safeStr(name)
        classID = safeNum(classID)
        subClassID = safeNum(subClassID)
        if not name then return true end
        if classID == 4 and subClassID then
            if subClassID == 0 then return true end
            local allowed = cls and CLASS_ARMOR[cls]
            if allowed then return allowed[subClassID] == true end
        end
        return true
    end
    return true
end

function FC.FilterLoot(ids, modeOverride)
    local mode = modeOverride or FC.lootFilter
    if mode == "all" or type(ids) ~= "table" then return ids end
    local cls
    if type(UnitClass) == "function" then
        local _, c = safeCall(UnitClass, "player")
        cls = safeStr(c)
    end
    local out = {}
    for _, id in ipairs(ids) do
        if itemMatchesFilter(id, mode, cls) then
            out[#out + 1] = id
        end
    end
    return out
end

FC.LFG_ACTIVITY_IDS = {
    rfc       = 798,
    thanes    = 1984,
    wc        = 796,
    dm        = 799,
    rol       = 1982,
    sfk       = 800,
    bfd       = 801,
    stocks    = 802,
    excav     = 1981,
    dala      = 1983,
    gnomer    = 803,
    rfk       = 804,
    smgy      = 805,
    smlib     = 829,
    drowned   = 1985,
    smarm     = 827,
    rfd       = 806,
    smcath    = 828,
    kroldok   = 1986,
    ulda      = 807,
    zf        = 808,
    mara      = 809,
    alcaz     = 1980,
    st        = 810,
    brd       = 811,
    blackmaw  = 1979,
    scholo    = 797,
    stratlive = 816,
    stratud   = 1603,
    dmeast    = 813,
    dmwest    = 814,
    dmnorth   = 815,
    lbrs      = 812,
    ubrs      = 837,
    shaper    = 1978,
    onyxia    = 838,
}

local GF_KEY_MAP = {
    kroldok = "krol",
    dmeast  = "dme",
    dmwest  = "dmw",
    dmnorth = "dmn",
}

local function resolveBlizzardActivity(dungeon)
    if not (dungeon and C_LFGList) then return nil, nil, nil end
    local staticID = FC.LFG_ACTIVITY_IDS[dungeon.key]
    if staticID then
        local info
        if type(C_LFGList.GetActivityInfoTable) == "function" then
            local ok, res = pcall(C_LFGList.GetActivityInfoTable, staticID)
            if ok and type(res) == "table" then info = res end
        end
        local catID = (info and safeNum(info.categoryID)) or (dungeon.key == "onyxia" and 114 or 2)
        return staticID, catID, info
    end

    if type(C_LFGList.GetAvailableActivities) ~= "function" or type(C_LFGList.GetActivityInfoTable) ~= "function" then
        return nil, nil, nil
    end
    local okIds, ids = pcall(C_LFGList.GetAvailableActivities)
    if not (okIds and type(ids) == "table") then return nil, nil, nil end
    local wantMaps = {}
    for _, mid in ipairs(dungeon.instanceIDs or {}) do wantMaps[mid] = true end
    local norm = ns.Normalize
    local wantNames = {}
    if type(dungeon.name) == "table" and norm then
        for _, locName in pairs(dungeon.name) do
            local n = norm(locName)
            if n and n ~= "" then wantNames[n] = true end
        end
    end
    for _, aid in ipairs(ids) do
        local okInfo, info = pcall(C_LFGList.GetActivityInfoTable, aid)
        if okInfo and type(info) == "table" then
            local catID = safeNum(info.categoryID)
            if catID == 2 or catID == 114 then
                local mapID = safeNum(info.mapID)
                if mapID and wantMaps[mapID] then
                    return aid, catID, info
                end
                if norm then
                    local fn = norm(safeStr(info.fullName))
                    local sn = norm(safeStr(info.shortName))
                    if (fn and wantNames[fn]) or (sn and wantNames[sn]) then
                        return aid, catID, info
                    end
                end
            end
        end
    end
    return nil, nil, nil
end

local function ensureBlizzardLFGOpen()
    local parent = rawget(_G, "LFGParentFrame")
    if parent and type(parent.IsShown) == "function" and parent:IsShown() then
        return true
    end
    local toggleLFG = rawget(_G, "ToggleLFGParentFrame")
    if type(toggleLFG) == "function" then
        local ok = pcall(toggleLFG)
        parent = rawget(_G, "LFGParentFrame")
        if ok and parent and type(parent.IsShown) == "function" and parent:IsShown() then return true end
    end
    local showPanel = rawget(_G, "ShowUIPanel")
    if parent and type(showPanel) == "function" then
        pcall(showPanel, parent)
        if type(parent.IsShown) == "function" and parent:IsShown() then return true end
    end
    local togglePVE = rawget(_G, "PVEFrame_ToggleFrame")
    if type(togglePVE) == "function" then
        pcall(togglePVE)
        return true
    end
    local toggleLFD = rawget(_G, "ToggleLFDParentFrame")
    if type(toggleLFD) == "function" then
        pcall(toggleLFD)
        return true
    end
    return false
end

local function setDropdownDisplayLabel(dd, text)
    if not (dd and type(text) == "string" and text ~= "") then return end
    local fs = dd.Text
    if not fs and type(dd.GetName) == "function" and dd:GetName() then
        fs = rawget(_G, dd:GetName() .. "Text")
    end
    if fs and type(fs.SetText) == "function" then
        pcall(fs.SetText, fs, text)
    end
end

function FC.OpenDungeonLFG(dungeon)
    if not dungeon then return false end
    local name = ns.GetLocalizedText and ns.GetLocalizedText(dungeon.name) or dungeon.key
    local gfKey = GF_KEY_MAP[dungeon.key] or dungeon.key
    local gfApi = rawget(_G, "BayzUI_GroupFinderAPI")
    if type(gfApi) == "table" and type(gfApi.OpenForDungeon) == "function" then
        local okApi, handled = pcall(gfApi.OpenForDungeon, gfKey, name)
        if okApi and handled ~= false then return true end
    end
    local gf = rawget(_G, "BayzUI_GroupFinder")
    if type(gf) == "table" then
        if type(gf.OpenForDungeon) == "function" then
            pcall(gf.OpenForDungeon, gfKey, name)
            return true
        elseif type(gf.ToggleMainWindow) == "function" then
            if type(gf.db) == "table" then
                gf.db.tab = "browse"
                if type(gf.DungeonByKey) == "table" and gf.DungeonByKey[gfKey] then
                    gf.db.selected = gfKey
                end
            end
            pcall(gf.ToggleMainWindow, "browse")
            return true
        end
    end
    if ns.InCombat and ns.InCombat() then
        ns.Print(tr("전투 중에는 파티 찾기 창을 열 수 없습니다.", "Cannot open LFG during combat."))
        return false
    end
    local opened = ensureBlizzardLFGOpen()
    local actID, catID, actInfo = resolveBlizzardActivity(dungeon)
    if actID and C_LFGList and type(C_LFGList.Search) == "function" then
        local okSearch = pcall(C_LFGList.Search, catID or 2, 0, 0, nil, false, nil, { actID })
        if okSearch then
            local browse = rawget(_G, "LFGBrowseFrame")
            if browse then
                setDropdownDisplayLabel(browse.ActivityDropdown, (actInfo and (safeStr(actInfo.fullName) or safeStr(actInfo.shortName))) or name)
                if type(C_LFGList.GetLfgCategoryInfo) == "function" then
                    local okCat, catInfo = pcall(C_LFGList.GetLfgCategoryInfo, catID or 2)
                    if okCat and type(catInfo) == "table" and safeStr(catInfo.name) then
                        setDropdownDisplayLabel(browse.CategoryDropdown, catInfo.name)
                    end
                end
                if type(browse.IsVisible) == "function" and not browse:IsVisible() and ns.Print then
                    ns.Print(tr(
                        string.format("기본 파티 찾기에서 '%s'을(를) 검색했습니다. ('파티 찾아보기' 탭에서 확인)", name),
                        string.format("Searched '%s' in Group Finder (switch to the Browse tab to view).", name)
                    ))
                end
            end
            return true
        end
    end
    return opened
end

local SM_UIMAP_TO_KEY = {
    [302] = "smgy",
    [303] = "smlib",
    [304] = "smarm",
    [305] = "smcath",
}

local SM_DEFAULT_DOORS = {
    smgy   = { x = 0.848, y = 0.306 },
    smcath = { x = 0.854, y = 0.306 },
    smarm  = { x = 0.857, y = 0.314 },
    smlib  = { x = 0.854, y = 0.322 },
}

local lastTirisfalDoor = nil

function FC.SampleOutdoorSMDoor(mapID, x, y)
    mapID, x, y = safeNum(mapID), safeNum(x), safeNum(y)
    if mapID ~= 1420 or not x or not y then return false end
    if x >= 0.82 and x <= 0.89 and y >= 0.28 and y <= 0.35 then
        local now = (type(time) == "function" and time()) or 0
        if not lastTirisfalDoor then
            lastTirisfalDoor = { x = x, y = y, ts = now }
        else
            lastTirisfalDoor.x, lastTirisfalDoor.y, lastTirisfalDoor.ts = x, y, now
        end
        return true
    end
    return false
end

function FC.LearnSMDoor(wingKey)
    if not (wingKey and lastTirisfalDoor and ns.db) then return false end
    local now = (type(time) == "function" and time()) or lastTirisfalDoor.ts
    if (now - lastTirisfalDoor.ts) > 45 then return false end
    ns.db.smDoorHints = ns.db.smDoorHints or {}
    ns.db.smDoorHints[wingKey] = { x = lastTirisfalDoor.x, y = lastTirisfalDoor.y }
    return true
end

function FC.DetectScarletWing(candidates)

    local uiMap = C_Map and C_Map.GetBestMapForUnit and safeNum(ns.UnwrapSafeValue(C_Map.GetBestMapForUnit, "player"))
    local wantKey = uiMap and SM_UIMAP_TO_KEY[uiMap] or nil

    if not wantKey and lastTirisfalDoor then
        local now = (type(time) == "function" and time()) or lastTirisfalDoor.ts
        if (now - lastTirisfalDoor.ts) <= 45 then
            local doors = {}
            for k, v in pairs(SM_DEFAULT_DOORS) do doors[k] = v end
            if ns.db and type(ns.db.smDoorHints) == "table" then
                for k, v in pairs(ns.db.smDoorHints) do
                    if type(v) == "table" and v.x and v.y then doors[k] = v end
                end
            end
            local bestKey, bestDist = nil, 0.025
            for k, pt in pairs(doors) do
                local d = math.sqrt((lastTirisfalDoor.x - pt.x) ^ 2 + (lastTirisfalDoor.y - pt.y) ^ 2)
                if d < bestDist then bestKey, bestDist = k, d end
            end
            wantKey = bestKey
        end
    end
    if not wantKey then return nil end
    for _, d in ipairs(candidates or ns.Dungeons or {}) do
        if d.key == wantKey then return d end
    end
    return nil
end

local DROWNED_INSTANCE_ID = 2970
FC.DROWNED_TABLETS = {
    [1] = { object = 642943, item = 270308, encounter = 3474, npc = 258905,
        ko = "첫 번째 서판 안내: 줄알라이를 지나 물웅덩이 계단을 내려가면 왼쪽 벽에 있습니다.",
        en = "Tablet 1: Past Zul'Alai, down the stairs toward the pool on the left wall." },
    [2] = { object = 642944, item = 270309, encounter = 3475, npc = 258924,
        ko = "두 번째 서판 안내: 바르타카 바로 왼쪽 기둥 옆을 확인하세요.",
        en = "Tablet 2: Check directly to the left of Var'Taka." },
    [3] = { object = 642945, item = 270310, encounter = 3476, npc = 260042,
        ko = "세 번째 서판 안내: 뱀의 제단 대장 드레드라이즈 근처 해골 입 안을 확인하세요.",
        en = "Tablet 3: Altar of the Serpent, inside the skull mouth near Captain Dreadrise." },
    [4] = { object = 642946, item = 270311, encounter = 3479, npc = 260243,
        ko = "네 번째 서판 안내: 마지막 우두머리 독사 민로스 뒤편을 확인하세요.",
        en = "Tablet 4: Directly behind the final boss, Min'loth the Serpent." },
}

local announcedTablets = {}

local function hasItem(id)
    local cnt = C_Item and C_Item.GetItemCount and safeNum(ns.UnwrapSafeValue(C_Item.GetItemCount, id)) or 0
    return cnt > 0
end

function FC.NotifyDrownedTablet(idx)
    local tab = FC.DROWNED_TABLETS[idx]
    if not tab or announcedTablets[idx] or hasItem(tab.item) then return false end
    announcedTablets[idx] = true
    local msg = tr(tab.ko, tab.en)
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, msg, 1.0, 0.85, 0.30)
    end
    if ns.Print then ns.Print(msg) end
    return true
end

function FC.OnBossDefeatedForGimmicks(encounterID, npcID)
    local mapID
    if type(ns.InstanceInfo) == "function" then
        local _, _, id = ns.InstanceInfo()
        mapID = id
    end
    if mapID ~= DROWNED_INSTANCE_ID then return false end
    encounterID, npcID = safeNum(encounterID), safeNum(npcID)
    for idx, tab in ipairs(FC.DROWNED_TABLETS) do
        if (encounterID and tab.encounter == encounterID) or (npcID and tab.npc == npcID) then
            return FC.NotifyDrownedTablet(idx)
        end
    end
    return false
end

function FC.IsRPGMode()
    return ns.db and ns.db.rpgMode == true or false
end

function FC.IsDungeonUnlocked(key)
    if not FC.IsRPGMode() then return true end
    if not key then return true end
    return ns.db and type(ns.db.rpgUnlocked) == "table" and ns.db.rpgUnlocked[key] == true
end

function FC.UnlockDungeon(key, silent)
    if not (key and ns.db) then return false end
    ns.db.rpgUnlocked = ns.db.rpgUnlocked or {}
    if ns.db.rpgUnlocked[key] then return false end
    ns.db.rpgUnlocked[key] = true
    if not silent and FC.IsRPGMode() then
        local dName = key
        for _, d in ipairs(ns.Dungeons or {}) do
            if d.key == key then dName = ns.GetLocalizedText(d.name); break end
        end
        local msg = tr("도감 해금! ", "Journal Unlocked! ") .. dName
        if UIErrorsFrame and UIErrorsFrame.AddMessage then
            pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, msg, 0.45, 0.95, 0.65)
        end
        if ns.Print then ns.Print(msg) end
    end
    return true
end

function FC.CheckFinalBossUnlock(dungeon, stepIndex)
    if not (dungeon and dungeon.steps and stepIndex) then return false end
    local lastBossIdx = nil
    for i, s in ipairs(dungeon.steps) do
        if s.kind == "boss" and not s.optional then lastBossIdx = i end
    end
    if lastBossIdx and stepIndex == lastBossIdx then
        return FC.UnlockDungeon(dungeon.key, false)
    end
    return false
end

local evFrame = CreateFrame("Frame")
for _, ev in ipairs({
    "CHAT_MSG_LOOT", "BOSS_KILL", "ENCOUNTER_END", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
}) do
    pcall(evFrame.RegisterEvent, evFrame, ev)
end

local doorTicker
local function syncDoorTicker()
    local inInst = type(IsInInstance) == "function" and ns.UnwrapSafeValue(IsInInstance)
    local curMap = (not inInst) and C_Map and C_Map.GetBestMapForUnit
        and safeNum(ns.UnwrapSafeValue(C_Map.GetBestMapForUnit, "player")) or nil
    if curMap == 1420 then
        if not doorTicker and C_Timer and C_Timer.NewTicker then
            doorTicker = C_Timer.NewTicker(1.0, function()
                if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
                local mapID = safeNum(ns.UnwrapSafeValue(C_Map.GetBestMapForUnit, "player"))
                if mapID ~= 1420 then
                    if doorTicker and doorTicker.Cancel then doorTicker:Cancel() end
                    doorTicker = nil
                    return
                end
                local pos = ns.UnwrapSafeValue(C_Map.GetPlayerMapPosition, 1420, "player")
                if type(pos) == "table" and pos.GetXY then
                    local ok, x, y = pcall(pos.GetXY, pos)
                    if ok then FC.SampleOutdoorSMDoor(1420, x, y) end
                end
            end)
        end
    elseif doorTicker then
        if doorTicker.Cancel then doorTicker:Cancel() end
        doorTicker = nil
    end
end

evFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4, arg5)
    if event == "CHAT_MSG_LOOT" then
        pcall(FC.RecordRollLine, arg1)
    elseif event == "BOSS_KILL" then
        pcall(FC.OnBossDefeatedForGimmicks, arg1, nil)
    elseif event == "ENCOUNTER_END" then
        if safeNum(arg5) == 1 then
            pcall(FC.OnBossDefeatedForGimmicks, arg1, nil)
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then
        announcedTablets = {}

        local cur = ns.state and ns.state.current
        if cur and (cur.key == "smgy" or cur.key == "smlib" or cur.key == "smarm" or cur.key == "smcath") then
            pcall(FC.LearnSMDoor, cur.key)
        end
        pcall(syncDoorTicker)
    end
end)
