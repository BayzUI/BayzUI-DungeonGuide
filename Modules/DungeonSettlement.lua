local _, ns = ...
local L = ns.L
local frame = CreateFrame("Frame")
local segmentStart, inWorld, lateStart
local waiting = {}

local function patternFor(format)
    local order, parts, at = {}, {}, 1
    local function literal(s)
        return (s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
    end
    while true do
        local first, last, index, kind = format:find("%%(%d*)%$?([sd])", at)
        if not first then
            parts[#parts + 1] = literal(format:sub(at))
            break
        end
        parts[#parts + 1] = literal(format:sub(at, first - 1))
        parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
        order[#order + 1] = tonumber(index) or (#order + 1)
        at = last + 1
    end
    return table.concat(parts), order
end

local function formats(keys)
    local list = {}
    local function add(format)

        local first, last, a, b = format:find("|[123]([^;]*);([^;]*);")
        if first then
            local prefix, suffix = format:sub(1, first - 1), format:sub(last + 1)
            add(prefix .. a .. suffix)
            add(prefix .. b .. suffix)
            return
        end
        local pattern, order = patternFor(format)
        list[#list + 1] = { pattern = "^" .. pattern .. "$", first = order[1] }
    end
    for _, key in ipairs(keys) do
        if type(_G[key]) == "string" then add(_G[key]) end
    end
    return list
end

local itemFormats, moneyFormats, coins
local function prepareFormats()
    itemFormats = formats({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE",
        "LOOT_ITEM_SELF", "LOOT_ITEM_BONUS_ROLL_SELF" })
    moneyFormats = formats({ "YOU_LOOT_MONEY_GUILD", "LOOT_MONEY_SPLIT_GUILD", "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT" })
    coins = {}
    for key, value in pairs({ GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }) do
        local patterns = {}
        local format = _G[key]
        if format then
            local forms = format:match("|4([^;]+);")
            if forms then
                for word in forms:gmatch("[^:]+") do
                    patterns[#patterns + 1] = patternFor((format:gsub("|4[^;]+;", function() return word end)))
                end
            else
                patterns[#patterns + 1] = patternFor(format)
            end
        end
        if _G[key .. "_TEXTURE"] then patterns[#patterns + 1] = patternFor(_G[key .. "_TEXTURE"]) end
        coins[#coins + 1] = { patterns = patterns, value = value }
    end
end

local function fields(list, message)
    for _, entry in ipairs(list) do
        local a, b = message:match(entry.pattern)
        if a then
            if entry.first == 2 then return b, a end
            return a, b
        end
    end
end

local function lootMoney(run, message)
    local personal = fields(moneyFormats, message)
    if not personal then return end
    for _, coin in ipairs(coins) do
        for _, pattern in ipairs(coin.patterns) do
            local digits = personal:match(pattern)
            local amount = tonumber(digits)
            if amount then
                run.cash = run.cash + amount * coin.value
                break
            end
        end
    end
end

local function lootItem(run, message)
    local link, count = fields(itemFormats, message)
    if not link then return end
    local item = link:match("|H(item:[^|]+)|h")
    if not item then
        local name = link:match("^%[(.-)%]$")
        local id = name and ns.UnwrapSafeValue(C_Item and C_Item.GetItemInfoInstant, name)
        if not ns.CoerceSafeNumber(id) then return end
        item = "item:" .. id
    end
    run.items[item] = (run.items[item] or 0) + (tonumber(count) or 1)
    ns.RequestItem(tonumber(item:match("^item:(%d+)")))
end

local function auctionValue(id)
    local recipes = _G.BayzUI_Professions
    local prices = recipes and recipes.Leveling and recipes.Leveling.Prices
    local value = ns.CoerceSafeNumber(ns.UnwrapSafeValue(prices and prices.Auction, id, true))
    if value and value > 0 then return value end
    local bags = _G.BayzUI_Bags
    local row = ns.UnwrapSafeValue(bags and bags.Price, id)
    local bagPrice = row and tonumber(row.unit)
    if bagPrice and bagPrice > 0 then return bagPrice end
    local tip = _G.BayzUI_TooltipDB
    if not (tip and tip.auctionPrices) then return end
    local unit = tonumber(tip.auctionPrices[id] or tip.auctionPrices[tostring(id)])
    if not unit or unit <= 0 then return end
    local scope = tip.BayzUIBagsPriceScopes and tip.BayzUIBagsPriceScopes[id]
    if scope then
        local realm = ns.CoerceSafeString(ns.UnwrapSafeValue(GetRealmName)) or ""
        local faction = ns.CoerceSafeString(ns.UnwrapSafeValue(UnitFactionGroup, "player")) or "Unknown"
        local market = ns.CoerceSafeString(bags and bags.market) or (realm .. ":" .. faction)
        local stamp = tip.auctionTimes and (tip.auctionTimes[id] or tip.auctionTimes[tostring(id)])
        if scope.market ~= market and scope.unit == unit and scope.time == stamp then return end
    end
    return unit
end

local function readDetail(item, count)
    local name, _, quality, _, _, _, _, _, _, _, sell, _, _, bind =
        ns.UnwrapSafeValue((C_Item and C_Item.GetItemInfo) or GetItemInfo, item)
    quality, sell, bind = ns.CoerceSafeNumber(quality), ns.CoerceSafeNumber(sell), ns.CoerceSafeNumber(bind)
    local detail = { item = item, count = count, name = ns.CoerceSafeString(name) }
    if not quality or (quality >= 2 and (not sell or (quality >= 3 and not bind))) then return detail end
    if quality == 2 or quality == 3 or (quality > 3 and bind == 2) then
        detail.vendor = sell
        detail.boe = quality >= 3 and bind == 2
        return detail
    end
end

local function countInventory()
    local size = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local info = (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
    if not size or not info then return end
    local counts = {}
    local function add(id, n)
        id, n = ns.CoerceSafeNumber(id), ns.CoerceSafeNumber(n)
        if not id or id <= 0 or not n or n <= 0 then return false end
        counts[id] = (counts[id] or 0) + n
        return true
    end
    local function scan(bag)
        local slots = ns.CoerceSafeNumber(ns.UnwrapSafeValue(size, bag))
        if not slots or slots < 0 or (bag == 0 and slots == 0) then return false end
        for slot = 1, slots do
            local item, count, _, _, _, _, _, _, _, id = ns.UnwrapSafeValue(info, bag, slot)
            if item ~= nil then
                if type(item) == "table" then id, count = item.itemID, item.stackCount end
                if not add(id, count) then return false end
            end
        end
        return true
    end
    local last = NUM_BAG_SLOTS or 4
    for bag = 0, last do if not scan(bag) then return end end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagent and reagent > last and not scan(reagent) then return end
    if type(GetInventoryItemID) == "function" then
        for slot = 1, 19 do
            local rawID = ns.UnwrapSafeValue(GetInventoryItemID, "player", slot)
            if rawID ~= nil then
                local id = ns.CoerceSafeNumber(rawID)
                if not id then return end
                if id ~= 0 and not add(id, 1) then return end
            end
        end
    end
    return counts
end

local function wallet()
    local value = ns.CoerceSafeNumber(ns.UnwrapSafeValue(GetMoney))
    if value and value >= 0 then return value end
end

local function closeAudit(run)
    if not run.tracking then return end
    local audit = { startGold = run.startGold, endGold = wallet(), mixed = run.mixed, rows = {} }
    run.audit = audit
    if audit.startGold and audit.endGold then audit.delta = audit.endGold - audit.startGold end
    local start = run.bags
    local finish = start and ns.UnwrapSafeValue(countInventory)
    run.bags = nil
    if not finish then run.casts = nil; return end
    audit.hasBags = true
    local loot = {}
    for item, count in pairs(run.items) do
        local id = tonumber(item:match("^item:(%d+)"))
        if id then loot[id] = (loot[id] or 0) + count end
    end
    for id in pairs(finish) do start[id] = start[id] or 0 end
    for id in pairs(loot) do start[id] = start[id] or 0 end

    for id, before in pairs(start) do
        local after, found = finish[id] or 0, loot[id] or 0
        if before ~= after or found > 0 then
            local row = { id = id, before = before, after = after, found = found }
            if before + found > after then
                local _, spell = ns.UnwrapSafeValue((C_Item and C_Item.GetItemSpell) or GetItemSpell, id)
                spell = ns.CoerceSafeNumber(spell)
                if spell and run.casts then
                    row.casts = math.min(before + found - after, run.casts[spell] or 0)
                    run.casts[spell] = (run.casts[spell] or 0) - row.casts
                end
            end
            audit.rows[#audit.rows + 1] = row
        end
    end
    run.casts = nil
    table.sort(audit.rows, function(a, b) return a.id < b.id end)
end

local function priceRow(row, audit, useAuction)
    local name, _, quality, _, _, _, _, _, _, _, sell, class, _, bind =
        ns.UnwrapSafeValue((C_Item and C_Item.GetItemInfo) or GetItemInfo, "item:" .. row.id)
    sell, class = ns.CoerceSafeNumber(sell), ns.CoerceSafeNumber(class)
    quality, bind = ns.CoerceSafeNumber(quality), ns.CoerceSafeNumber(bind)
    local diff = row.after - row.before
    if not quality or not sell or (diff < row.found and not class)
        or (diff > 0 and useAuction and quality >= 3 and not bind) then return end
    row.name = ns.CoerceSafeString(name)
    row.gain = math.max(0, diff) * (useAuction and quality >= 3 and bind == 2 and row.quote or sell)
    local gone = math.max(0, row.found - diff)
    local supply = class == 0 or class == 5 or class == 6
    local confirmed = (class ~= 2 and class ~= 4) and (row.casts or 0) or 0
    row.used = supply and not audit.mixed and gone or math.min(gone, confirmed)
    row.unclear = gone - row.used
    row.unit = row.quote or sell

    row.spent = math.min(row.used, math.max(0, -diff)) * row.unit
    row.ready = true
end

local function priceAudit(run, pendingIDs, changedID)
    local a = run.audit
    if not a then return end
    a.gain, a.used, a.cost, a.spent, a.unclear, a.unknown = 0, 0, 0, 0, 0, 0
    a.pending = false
    for _, row in ipairs(a.rows) do
        if not row.ready and (not changedID or changedID == row.id) then
            local id = row.id
            if row.quote == nil and run.exitQuotes then
                if run.exitQuotes[id] == nil then run.exitQuotes[id] = auctionValue(id) or false end
                row.quote = run.exitQuotes[id]
            end
            priceRow(row, a, run.useAuction)
        end
        if row.ready then
            a.gain, a.used = a.gain + row.gain, a.used + row.used
            a.cost, a.spent = a.cost + row.used * row.unit, a.spent + row.spent
            a.unclear = a.unclear + row.unclear
            if row.unit <= 0 then a.unknown = a.unknown + row.used end
        else
            a.pending = true
            a.unknown = a.unknown + math.max(row.found, math.abs(row.after - row.before))
            if pendingIDs and not pendingIDs[row.id] then
                pendingIDs[row.id] = true
                ns.RequestItem(row.id)
            end
        end
    end
end

local function updateNet(entry)
    local a = entry.audit
    if not a then return end
    local items = a.hasBags and a.gain or (entry.total - entry.cash)
    entry.net = (a.delta or entry.cash) + items - a.spent
    entry.netHourly = entry.net * 3600 / math.max(1, entry.seconds)
    entry.partial = not a.delta or not a.hasBags or a.mixed or a.unknown > 0 or a.unclear > 0
end

local function appraise(run, pendingIDs)
    local t = { vendor = 0, quotedVendor = 0, auction = 0, quoted = 0, fallback = 0, fallbackVendor = 0, unknown = 0, details = {} }
    run.exitQuotes = run.exitQuotes or {}
    for item, count in pairs(run.items) do
        local id = tonumber(item:match("^item:(%d+)"))
        local detail = readDetail(item, count)
        if detail then t.details[#t.details + 1] = detail end
        if detail and (not detail.vendor or detail.boe) and run.exitQuotes[id] == nil then
            run.exitQuotes[id] = auctionValue(id) or false
        end
        if detail and not detail.vendor then
            if pendingIDs and id then pendingIDs[id] = true end
            ns.RequestItem(id)
            t.unknown = t.unknown + count
            detail.exitQuote = run.exitQuotes[id] or nil
        elseif detail then
            local vendor = detail.vendor * count
            t.vendor = t.vendor + vendor
            if detail.boe then
                local unit = run.exitQuotes[id] or nil
                detail.auction = unit
                if unit then
                    t.quoted = t.quoted + count
                    t.auction = t.auction + unit * count
                    t.quotedVendor = t.quotedVendor + vendor
                else
                    t.fallback = t.fallback + count
                    t.fallbackVendor = t.fallbackVendor + vendor
                end
            end
        end
    end
    priceAudit(run, pendingIDs)
    return t
end

local function money(copper)
    if copper < 0 then return "-" .. money(-copper) end
    local value = math.floor(copper + 0.5)
    return ns.UnwrapSafeValue((C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString, value)
        or ("%dg %ds %dc"):format(math.floor(value / 10000), math.floor(value / 100) % 100, value % 100)
end

ns.EarningsMoney = money

function ns.EarningsLines(entry, lines, expanded)
    local a = entry.audit
    if not a then return end
    if a.delta then
        if expanded then
            lines[#lines + 1] = L.EARN_WALLET:format(money(a.startGold), money(a.endGold))
        end
        lines[#lines + 1] = L.EARN_DELTA .. " " .. money(a.delta)
            .. (a.hasBags and ("  ·  " .. L.EARN_GAIN .. " " .. money(a.gain)) or "")
    elseif a.hasBags then
        lines[#lines + 1] = L.EARN_GAIN .. " " .. money(a.gain)
    end
    if a.hasBags then
        lines[#lines + 1] = L.EARN_USED:format(a.used, money(a.cost), money(a.spent))
    end
    local mark = entry.partial and "≈" or ""
    local color = entry.net < 0 and "|cffff8579" or "|cff86dfab"
    lines[#lines + 1] = color .. L.EARN_NET .. " " .. mark .. money(entry.net) .. "|r  ·  "
        .. L.EARN_RATE .. " " .. mark .. money(entry.netHourly)
    if not a.hasBags or not a.delta then lines[#lines + 1] = L.EARN_PARTIAL end
    if a.mixed then lines[#lines + 1] = L.EARN_MIXED end
    if a.unknown > 0 then lines[#lines + 1] = L.EARN_UNKNOWN:format(a.unknown) end
    if a.unclear > 0 then lines[#lines + 1] = L.EARN_UNCLEAR:format(a.unclear) end
    if expanded then
        if a.used > 0 then lines[#lines + 1] = L.EARN_COST_TIP end
        for _, row in ipairs(a.rows) do
            if not row.ready or row.used > 0 or row.unclear > 0 then
                local line = (row.name or ("item:" .. row.id)) .. ("  %d → %d"):format(row.before, row.after)
                if not row.ready then
                    line = line .. "  ·  ?"
                else
                    if row.used > 0 then
                        line = line .. "  ·  " .. L.EARN_SUPPLY .. " ×" .. row.used .. "  "
                            .. (row.unit > 0 and money(row.unit * row.used) or "?")
                    end
                    if row.unclear > 0 then line = line .. "  ·  " .. L.EARN_UNCLEAR:format(row.unclear) end
                end
                lines[#lines + 1] = line
            end
        end
    end
end

local function detailOrder(a, b)
    local na, nb = a.name or "", b.name or ""
    if na ~= nb then return na < nb end
    return (a.item or "") < (b.item or "")
end

local missingIDs = {}
local function indexMissing()
    wipe(missingIDs)
    for _, entry in ipairs(ns.char.earningsHistory or {}) do
        if (entry.unknown or 0) > 0 then
            for _, detail in ipairs(entry.details) do
                if not detail.vendor then
                    local id = tonumber(detail.item:match("^item:(%d+)"))
                    if id then missingIDs[id] = true end
                end
            end
        end
        if entry.audit and entry.audit.pending then
            for _, row in ipairs(entry.audit.rows) do
                if not row.ready then missingIDs[row.id] = true end
            end
        end
    end
end

local function restorePrices(id)
    if not missingIDs[id] then return end
    missingIDs[id] = nil
    local changed = false
    for _, entry in ipairs(ns.char.earningsHistory or {}) do
        local updated = false
        if (entry.unknown or 0) > 0 then
            for i = #entry.details, 1, -1 do
                local old = entry.details[i]
                if not old.vendor and tonumber(old.item:match("^item:(%d+)")) == id then
                    local detail = readDetail(old.item, old.count)
                    if detail and not detail.vendor then
                        missingIDs[id] = true
                    else
                        if detail then
                            detail.auction = detail.boe and old.exitQuote or nil
                            entry.details[i] = detail
                            entry.vendor = entry.vendor + detail.vendor * detail.count
                            entry.auction = (entry.auction or 0) + (detail.auction or 0) * detail.count
                            entry.total = entry.total + (entry.useAuction and detail.auction or detail.vendor) * detail.count
                        else table.remove(entry.details, i) end
                        entry.unknown = entry.unknown - old.count
                        updated = true
                    end
                end
            end
            if updated then
                entry.hourly = entry.total * 3600 / math.max(1, entry.seconds)
                table.sort(entry.details, detailOrder)
                changed = true
            end
        end
        if entry.audit and entry.audit.pending then
            for _, row in ipairs(entry.audit.rows) do
                if row.id == id and not row.ready then
                    priceAudit(entry, nil, id)
                    if not row.ready then missingIDs[id] = true end
                    changed, updated = true, true
                    break
                end
            end
        end
        if entry.audit and updated then updateNet(entry) end
    end
    if changed and ns.RefreshEarningsHistory then ns.RefreshEarningsHistory() end
    if changed and ns.RefreshEarningsToast then ns.RefreshEarningsToast() end
end

local function resumeMissing()
    indexMissing()

    local ids = {}
    for id in pairs(missingIDs) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        restorePrices(id)
        if missingIDs[id] then ns.RequestItem(id) end
    end
end

local function clock(seconds)
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end
ns.RunClock = clock

-- Called for every kill the game confirms. The first time counts: looking at the body again reports it once more.
function ns.NoteRunKill(dungeon, step)
    local run = ns.char and ns.char.earningsRun
    if not run or not dungeon or not step then return end
    local at = run.elapsed + (segmentStart and math.max(0, GetTime() - segmentStart) or 0)
    at = math.floor(at)
    local kills = run.kills or {}
    run.kills = kills
    for _, kill in ipairs(kills) do
        if kill.key == dungeon.key and kill.id == step.id then return end
    end
    kills[#kills + 1] = { key = dungeon.key, id = step.id, name = ns.GetLocalizedText(step.name), at = at }

    -- A record needs every required boss in this one visit, watched from the entrance on.
    if run.late or not ns.IsBossEncounterStep(step) then return end
    local killed = {}
    for _, kill in ipairs(kills) do
        if kill.key ~= dungeon.key then return end
        killed[kill.id] = true
    end
    for _, other in ipairs(dungeon.steps) do
        if ns.IsBossEncounterStep(other) and not killed[other.id] then return end
    end
    run.clear = { key = dungeon.key, seconds = math.max(1, at) }
end

local function noteRecord(run, entry)
    entry.kills, entry.deaths = run.kills, run.deaths
    local clear, first = run.clear, run.kills and run.kills[1]
    local key = clear and clear.key or (first and first.key)
    if not key then return end
    -- Kept apart from the list of recent runs, which drops its oldest entries.
    if type(ns.char.dungeonBest) ~= "table" then ns.char.dungeonBest = {} end
    local best = ns.char.dungeonBest[key]
    local old = type(best) == "table" and tonumber(best.seconds) or nil
    if clear then
        entry.clear = clear.seconds
        if not old or clear.seconds < old then
            ns.char.dungeonBest[key] = { seconds = clear.seconds, ended = run.ended, deaths = run.deaths }
            entry.record, entry.previous = old and "new" or "first", old
        end
    end
    entry.best = entry.record and clear.seconds or old
end

function ns.RunRecordText(entry)
    local parts = {}
    if entry.record == "new" then
        parts[1] = "|cffffd24a" .. L.EARN_BEST_NEW:format(clock(entry.best), clock(entry.previous)) .. "|r"
    elseif entry.record == "first" then
        parts[1] = "|cffffd24a" .. L.EARN_BEST_FIRST:format(clock(entry.best)) .. "|r"
    else
        if entry.clear then parts[#parts + 1] = L.EARN_CLEAR:format(clock(entry.clear)) end
        if entry.best then parts[#parts + 1] = L.EARN_BEST:format(clock(entry.best)) end
    end
    if entry.deaths then parts[#parts + 1] = L.EARN_DEATHS:format(entry.deaths) end
    return table.concat(parts, "  ·  ")
end

function ns.RunKillName(kill)
    for _, dungeon in ipairs(ns.Dungeons or {}) do
        if dungeon.key == kill.key then
            for _, step in ipairs(dungeon.steps) do
                if step.id == kill.id then return ns.GetLocalizedText(step.name) end
            end
        end
    end
    return kill.name or "?"
end

local function report(run, t)
    local seconds = math.max(1, math.floor(run.elapsed))
    local total = run.cash + t.vendor
    if run.useAuction then total = total + t.auction - t.quotedVendor end
    local lines = {
        L.SETTLEMENT_TITLE:format(run.name, math.floor(seconds / 60), seconds % 60),
        L.SETTLEMENT_LOOT:format(money(run.cash), money(t.vendor)),
    }
    if t.quoted > 0 then lines[#lines + 1] = L.SETTLEMENT_QUOTES:format(money(t.auction), money(t.quotedVendor)) end
    if t.fallback > 0 then lines[#lines + 1] = L.SETTLEMENT_FALLBACK:format(t.fallback, money(t.fallbackVendor)) end
    if t.unknown > 0 then lines[#lines + 1] = L.SETTLEMENT_UNKNOWN:format(t.unknown) end
    lines[#lines + 1] = L.SETTLEMENT_TOTAL:format(money(total), money(total * 3600 / seconds),
        run.useAuction and L.SETTLEMENT_AUCTION or L.SETTLEMENT_VENDOR)

    table.sort(t.details, detailOrder)
    local history = ns.char.earningsHistory or {}
    ns.char.earningsHistory = history
    local entry = { number = run.number or 0, ended = run.ended, name = run.name, mapID = run.mapID, seconds = seconds,
        cash = run.cash, vendor = t.vendor, auction = t.auction, total = total, hourly = total * 3600 / seconds,
        useAuction = run.useAuction, details = t.details, unknown = t.unknown, kind = run.kind, audit = run.audit }
    updateNet(entry)
    ns.EarningsLines(entry, lines, false)
    noteRecord(run, entry)
    local record = ns.RunRecordText(entry)
    if record ~= "" then lines[#lines + 1] = record end
    local index = 1
    while history[index] and history[index].number > entry.number do index = index + 1 end
    table.insert(history, index, entry)
    while #history > 150 do table.remove(history) end
    indexMissing()
    if ns.RefreshEarningsHistory then ns.RefreshEarningsHistory() end
    ns.Print(table.concat(lines, "\n"))
    if ns.ShowEarningsToast then ns.ShowEarningsToast(entry) end
end

local function publish(run, t)
    local pending = ns.char.earningsPending
    if pending then
        for i, other in ipairs(pending) do
            if other == run then table.remove(pending, i); break end
        end
        if #pending == 0 then ns.char.earningsPending = nil end
    end
    waiting[run] = nil
    report(run, t)
end

local function finish(run)
    if waiting[run] then return end
    local pendingIDs = {}
    local t = appraise(run, pendingIDs)
    if (t.unknown == 0 and not (run.audit and run.audit.pending)) or not (C_Timer and C_Timer.After) then publish(run, t); return end
    waiting[run] = pendingIDs
    C_Timer.After(5, function()
        if waiting[run] then publish(run, appraise(run)) end
    end)
end

local transfers = { TRADE_SHOW = true, MERCHANT_SHOW = true, BANKFRAME_OPENED = true,
    MAIL_SHOW = true, GUILDBANKFRAME_OPENED = true, AUCTION_HOUSE_SHOW = true }

local function trackUse(enabled)
    if enabled then
        if frame.RegisterUnitEvent then
            pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player")
        else
            pcall(frame.RegisterEvent, frame, "UNIT_SPELLCAST_SUCCEEDED")
        end
        for key in pairs(transfers) do pcall(frame.RegisterEvent, frame, key) end
    elseif frame.UnregisterEvent then
        frame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        for key in pairs(transfers) do pcall(frame.UnregisterEvent, frame, key) end
    end
end

local function pause()
    if segmentStart and ns.char and ns.char.earningsRun then
        local run = ns.char.earningsRun
        run.elapsed = run.elapsed + math.max(0, GetTime() - segmentStart)
    end
    if segmentStart then trackUse(false) end
    segmentStart = nil
end

local function location()
    if not inWorld or not ns.db or not ns.db.dungeonSettlement then return end
    local name, kind, mapID = ns.InstanceInfo()
    local inside = kind == "party" or kind == "raid"
    if not kind or (inside and (not name or not mapID)) then return end
    local run = ns.char.earningsRun
    if run and run.dead and not ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDeadOrGhost, "player")) then run.dead = nil end
    if run and (not inside or mapID ~= run.mapID or (run.kind and run.kind ~= kind)) then
        pause()

        if not inside and ns.IsTruthySafeValue(ns.UnwrapSafeValue(UnitIsDeadOrGhost, "player")) then return end
        ns.char.earningsRun = nil
        run.useAuction = ns.db.settlementAuction
        closeAudit(run)
        ns.char.earningsSequence = (ns.char.earningsSequence or 0) + 1
        run.number, run.ended = ns.char.earningsSequence, time and time()
        local pending = ns.char.earningsPending or {}
        ns.char.earningsPending = pending
        pending[#pending + 1] = run
        finish(run)
        run = nil
    end
    if inside then
        if not run then
            ns.char.earningsRun = { name = name, mapID = mapID, kind = kind, elapsed = 0, cash = 0, items = {},
                deaths = 0, late = lateStart or nil,
                tracking = true, startGold = wallet(), bags = ns.UnwrapSafeValue(countInventory), casts = {} }
        end
        if not segmentStart then trackUse(true) end
        segmentStart = segmentStart or GetTime()
    end
end

function ns.SetDungeonSettlementEnabled(enabled)
    ns.db.dungeonSettlement = enabled
    if enabled then lateStart = true; resumeMissing(); location() else
        ns.char.earningsRun, ns.char.earningsPending = nil, nil
        pause()
        if ns.HideEarningsToast then ns.HideEarningsToast() end
        wipe(waiting)
        wipe(missingIDs)
    end
end

for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_UNGHOST", "PLAYER_ALIVE", "PLAYER_DEAD", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, message, castGUID, spellID)
    if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
        pause()
        inWorld = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        inWorld = true
        -- The first two arguments: just logged in, just reloaded. A run that starts there has no known beginning.
        lateStart = message == true or castGUID == true
        if not itemFormats then prepareFormats() end
        if ns.db then
            if ns.db.dungeonSettlement then
                resumeMissing()
                local pending = ns.char.earningsPending
                if pending then
                    for i = #pending, 1, -1 do finish(pending[i]) end
                end
            else
                ns.char.earningsRun, ns.char.earningsPending = nil, nil
            end
        end
        location()
        if C_Timer and C_Timer.After then C_Timer.After(0.5, location) end
    elseif event == "PLAYER_DEAD" then
        local run = ns.char and ns.char.earningsRun
        if segmentStart and run and not run.dead then
            run.dead, run.deaths = true, (run.deaths or 0) + 1
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or transfers[event] then
        local run = ns.char and ns.char.earningsRun
        if segmentStart and run then
            if transfers[event] then
                run.mixed = true
            elseif run.casts and ns.CoerceSafeString(message) == "player" then
                local spell = ns.CoerceSafeNumber(spellID)
                if spell then run.casts[spell] = (run.casts[spell] or 0) + 1 end
            end
        end
    elseif event == "CHAT_MSG_LOOT" or event == "CHAT_MSG_MONEY" then
        local run = ns.char and ns.char.earningsRun
        message = ns.CoerceSafeString(message)
        if segmentStart and run and message then
            if event == "CHAT_MSG_LOOT" then lootItem(run, message) else lootMoney(run, message) end
        end
    elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
        if not (ns.db and ns.db.dungeonSettlement) then return end
        local id = ns.CoerceSafeNumber(message)
        if not id then return end
        restorePrices(id)

        for run, pendingIDs in pairs(waiting) do
            if pendingIDs[id] then
                pendingIDs[id] = nil
                if not next(pendingIDs) then
                    local t = appraise(run, pendingIDs)
                    if t.unknown == 0 and not (run.audit and run.audit.pending) then publish(run, t) end
                end
            end
        end
    else
        location()
    end
end)
