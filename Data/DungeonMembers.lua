local _, ns = ...

local allKills = {
    ["brd"] = { ["s11"] = true, ["s24"] = true },
    ["scholo"] = { ["s4"] = true },
    ["st"] = { ["s4"] = true, ["s6"] = true, ["s8"] = true },
    ["ulda"] = { ["s2"] = true },
}

local companions = {
    [643] = 642,
    [9019] = 8929,
    [11501] = 14324,
    [10812] = 10813,
    [10429] = 10339,
}

function ns.ApplyDungeonMemberRules(d)
    local steps = allKills[d.key]
    for _, step in ipairs(d.steps or {}) do
        if steps and steps[step.id] then step.requireAll = type(step.npc) == "table" and #step.npc > 1 end
        local ids = step.npc
        step.finishNpc = nil
        if type(ids) == "table" and #ids == 2 then
            if companions[ids[1]] == ids[2] then step.finishNpc = ids[1]
            elseif companions[ids[2]] == ids[1] then step.finishNpc = ids[2] end
        end
    end
end

function ns.IsFinishingActor(step, npc, name)
    if not step.finishNpc then return true end
    if npc then return npc == step.finishNpc end
    local reported = ns.Normalize(name)
    if not reported or reported == "" then return false end
    if type(step.name) ~= "table" then return ns.Normalize(step.name) == reported end
    for _, bossName in pairs(step.name) do
        if ns.Normalize(bossName) == reported then return true end
    end
    return false
end

for _, dungeon in ipairs(ns.Dungeons) do ns.ApplyDungeonMemberRules(dungeon) end

ns.DungeonMemberNames = {
    [5712] = { ko = "졸로", en = "Zolo" },
    [5713] = { ko = "게이셔", en = "Gasher" },
    [5714] = { ko = "로로", en = "Loro" },
    [5715] = { ko = "후쿠", en = "Hukku" },
    [5716] = { ko = "줄로", en = "Zul'Lor" },
    [5717] = { ko = "마이잔", en = "Mijan" },
    [5719] = { ko = "몰파즈", en = "Morphaz", de = "Morphaz", fr = "Morphaz", es = "Morphaz", ru = "Морфаз", zhCN = "摩弗拉斯", zhTW = "摩弗拉斯" },
    [5720] = { ko = "위버", en = "Weaver" },
    [5721] = { ko = "드림사이드", en = "Dreamscythe" },
    [5722] = { ko = "하자스", en = "Hazzas", de = "Hazzas", fr = "Hazzas", es = "Hazzas", ru = "Хаззас", zhCN = "哈札斯", zhTW = "哈札斯" },
    [6906] = { ko = "밸로그", en = "Baelog", de = "Baelog", fr = "Baelog", es = "Baelog", ru = "Бейлог", zhCN = "巴尔洛戈", zhTW = "巴爾洛戈" },
    [6907] = { ko = "날쌘돌이 에릭", en = "Eric \"The Swift\"", de = "Eric \"Der Flinke\"", fr = "Eric \"l'Agile\"", es = "Eric \"el Veloz\"", ru = "Эрик \"Быстрый\"", zhCN = "埃瑞克", zhTW = "『迅捷』艾利克" },
    [6908] = { ko = "올라프", en = "Olaf", de = "Olaf", fr = "Olaf", es = "Olaf", ru = "Олаф", zhCN = "奥拉夫", zhTW = "奧拉夫" },
    [9034] = { ko = "증오의 문지기", en = "Hate'rel", de = "Hass'rel", fr = "Haine'rel", es = "Odio'rel", ru = "Злоб'рел", zhCN = "黑特雷尔", zhTW = "黑特雷爾" },
    [9035] = { ko = "격노의 문지기", en = "Anger'rel", de = "Zorn'rel", fr = "Colé'rel", es = "Inquina'rel", ru = "Гнев'рел", zhCN = "安格雷尔", zhTW = "安格雷爾" },
    [9036] = { ko = "타락의 문지기", en = "Vile'rel", de = "Bös'rel", fr = "Ignobl'rel", es = "Vil'rel", ru = "Гнус'рел", zhCN = "瓦勒雷尔", zhTW = "瓦勒雷爾" },
    [9037] = { ko = "그늘의 문지기", en = "Gloom'rel", de = "Dunk'rel", fr = "Funéb'rel", es = "Penumbra'rel", ru = "Мрак'нел", zhCN = "格鲁雷尔", zhTW = "格魯雷爾" },
    [9038] = { ko = "불안의 문지기", en = "Seeth'rel", de = "Wut'rel", fr = "Fulmi'rel", es = "Furia'rel", ru = "Беше'рел", zhCN = "西斯雷尔", zhTW = "西斯雷爾" },
    [9039] = { ko = "운명의 문지기", en = "Doom'rel", de = "Un'rel", fr = "Tragi'rel", es = "Condena'rel", ru = "Рок'рел", zhCN = "杜姆雷尔", zhTW = "杜姆雷爾" },
    [9040] = { ko = "최면의 문지기", en = "Dope'rel", de = "Trott'rel", fr = "Demeu'rel", es = "Drog'rel", ru = "Праздн'рел", zhCN = "多普雷尔", zhTW = "多普雷爾" },
    [9041] = { ko = "문지기 스틸기스", en = "Warder Stilgiss", de = "Wärter Stilgiss", fr = "Gardien Stilgiss", es = "Depositario Stilgiss", ru = "Тюремщик Стилгисс", zhCN = "典狱官斯迪尔基斯", zhTW = "護衛斯迪爾基斯" },
    [9042] = { ko = "베레크", en = "Verek", de = "Verek", fr = "Verek", es = "Verek", ru = "Верек", zhCN = "维雷克", zhTW = "維雷克" },
    [10432] = { ko = "벡투스", en = "Vectus", de = "Vectus", fr = "Vectus", es = "Vectus", ru = "Вектус", zhCN = "维克图斯", zhTW = "維克圖斯" },
    [10433] = { ko = "마르두크 블랙풀", en = "Marduk Blackpool", de = "Marduk Schwarzborn", fr = "Marduk Noirétang", es = "Marduk Pozonegro", ru = "Мардук Блэкпул", zhCN = "马杜克·布莱克波尔", zhTW = "馬杜克·布萊克波爾" },
}
