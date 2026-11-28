-- Magpie's event wiring: turns what the game shows (finished Disenchants,
-- loot windows) into attempts for Magpie.lua, plus /magpie. All counting
-- lives there; this file only reads the game.
--
-- Mob drops count corpses with loot: a corpse without loot opens no window,
-- so the denominator is "corpses with loot", not "kills".
local _, ns = ...

local PREFIX = "|cff88ccffMagpie:|r "
local SPELL, ENCHANTING, WAIT = 13262, 333, 2
local secret = issecretvalue or function() return false end

local function enchantingRank()
    for i = 1, 5 do
        local index = select(i, GetProfessions())
        if index then
            local _, _, rank, _, _, _, skillLine = GetProfessionInfo(index)
            if skillLine == ENCHANTING then return rank end
        end
    end
end

-- Bag counts and one link per item.
local function bagCounts()
    local counts, links = {}, {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
                links[info.itemID] = info.hyperlink
            end
        end
    end
    return counts, links
end

-- Disenchant: Forever never locks the item, so the item is the one whose
-- bag count fell between the cast's start and the end of the wait; loot
-- and the skill-up come in that window too.
local loot, before, links, rankBefore -- set at the cast's start, nil outside a cast

local function finishDisenchant(was, wasLinks, rank, gave)
    local now = bagCounts()
    local id
    for itemID, n in pairs(was) do
        if (now[itemID] or 0) < n then id = itemID break end
    end
    if not id then return end
    local _, _, quality, itemLevel = C_Item.GetItemInfo(wasLinks[id] or id)
    if not (quality and itemLevel) then return end
    local isWeapon = select(6, C_Item.GetItemInfoInstant(id)) == 2
    ns.record(BoMagpie.disenchantKey(quality, isWeapon, itemLevel), "disenchant",
        ns.disenchantLabel(quality, isWeapon, itemLevel), nil, gave)
    local after = enchantingRank()
    if rank and after then ns.recordSkillup(rank, itemLevel, after > rank) end
end

-- The player's own loot line -> item ID, count; anything else -> nil.
local function lootLine(message)
    local link, count = BoCore.ownLoot(message)
    local id = link and link:match("|Hitem:(%d+)")
    if id then return tonumber(id), count end
end

-- Copper of a money slot: its text "1 Gold\n2 Silver" (the slot's quantity
-- is not documented to be copper). Nil when the text doesn't parse.
local function moneyText(text)
    if type(text) ~= "string" or secret(text) then return nil end
    local total, found = 0, false
    local parts = { { GOLD_AMOUNT, 10000 }, { SILVER_AMOUNT, 100 }, { COPPER_AMOUNT, 1 } }
    for _, part in ipairs(parts) do
        local pattern = (part[1] or ""):gsub("%%d", "(%%d+)")
        local n = text:match(pattern)
        if n then total, found = total + tonumber(n) * part[2], true end
    end
    return found and total or nil
end

local seen = {}
local lastTarget -- node name from the player's last cast

-- Items of one loot slot by source GUID: { [guid] = { [itemID|"money"] = n } }
local function addSlot(bySource, slot)
    local moneyType = Enum.LootSlotType and Enum.LootSlotType.Money or LOOT_SLOT_MONEY
    local isMoney = GetLootSlotType(slot) == moneyType
    local item
    if isMoney then
        item = "money"
    else
        local link = GetLootSlotLink(slot)
        item = link and C_Item.GetItemInfoInstant(link)
        if not item then return end -- currency, or an item not known yet
    end
    local sources = { GetLootSourceInfo(slot) }
    local text = isMoney and moneyText(select(2, GetLootSlotInfo(slot)))
    for i = 1, #sources - 1, 2 do
        local guid, quantity = sources[i], sources[i + 1]
        if not secret(guid) and type(guid) == "string" then
            -- one source: the text gives the whole amount; several: the
            -- shares the game reports
            local amount = (isMoney and text and #sources == 2) and text or quantity
            if amount and amount > 0 then
                bySource[guid] = bySource[guid] or {}
                local items = bySource[guid]
                items[item] = (items[item] or 0) + amount
            end
        end
    end
end

local function targetName(guid)
    for _, unit in ipairs({ "target", "mouseover" }) do
        local g = UnitGUID(unit)
        if g and not secret(g) and g == guid then
            local name = UnitName(unit)
            return not secret(name) and name or nil
        end
    end
end

local function onLootOpened()
    local bySource = {}
    for slot = 1, GetNumLootItems() do addSlot(bySource, slot) end

    if IsFishingLoot() then
        -- the bobber is a GameObject: the window as a whole is the attempt
        local items = {}
        for _, from in pairs(bySource) do
            for item, n in pairs(from) do items[item] = (items[item] or 0) + n end
        end
        local map = C_Map.GetBestMapForUnit("player") or 0
        local info = map ~= 0 and C_Map.GetMapInfo(map)
        ns.record("fishing:" .. map, "fishing", info and info.name or nil, "Fishing", items)
        return
    end

    local grouped = IsInGroup() -- in a group you see only your own share
    for guid, items in pairs(bySource) do
        local kind, id = ns.parseGUID(guid)
        if id and (kind == "Creature" or kind == "Vehicle") then
            if not grouped and ns.markSeen(seen, guid) then
                ns.record("npc:" .. id, "npc", targetName(guid), "NPC " .. id, items)
            end
        elseif id and kind == "GameObject" then
            if ns.markSeen(seen, guid) then
                ns.record("node:" .. id, "node", lastTarget, "Object " .. id, items)
            end
        end
        -- Item-: disenchant (counted at its cast) and opened containers
    end
end

local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
frame:RegisterEvent("CHAT_MSG_LOOT")
frame:RegisterEvent("LOOT_OPENED")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "UNIT_SPELLCAST_SENT" then
        local _, target = ...
        lastTarget = (not secret(target) and target ~= "" and target) or nil
    elseif event == "LOOT_OPENED" then
        onLootOpened()
    elseif event == "CHAT_MSG_LOOT" then
        local message = ...
        if not loot or secret(message) then return end
        local id, count = lootLine(message)
        if id then loot[id] = (loot[id] or 0) + count end
    else
        local _, _, spellID = ... -- unit, castGUID, spellID
        if secret(spellID) or spellID ~= SPELL then return end
        if event == "UNIT_SPELLCAST_START" then
            before, links = bagCounts()
            rankBefore, loot = enchantingRank(), {}
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            if not before then return end
            local was, wasLinks, rank, gave = before, links, rankBefore, loot
            before, links, rankBefore = nil, nil, nil
            C_Timer.After(WAIT, function()
                finishDisenchant(was, wasLinks, rank, gave)
                if loot == gave then loot = nil end
            end)
        else -- failed or interrupted: nothing counts
            before, links, rankBefore, loot = nil, nil, nil, nil
        end
    end
end)

local function percent(times, attempts)
    return ("%d%%"):format(times / attempts * 100 + 0.5)
end

local function itemName(item)
    if item == "money" then return "money" end
    return C_Item.GetItemNameByID(item) or ("item " .. item)
end

SLASH_BOMAGPIE1 = "/magpie"
SlashCmdList.BOMAGPIE = function(msg)
    local filter = (msg or ""):match("^%s*(.-)%s*$")
    local rows = ns.top(filter, filter == "" and 3 or 5)
    if #rows == 0 then print(PREFIX .. "nothing counted yet") return end
    for _, row in ipairs(rows) do
        local s, parts = row.source, {}
        for i = 1, math.min(#row.items, 4) do
            local it = row.items[i]
            parts[#parts + 1] = itemName(it.item) .. " " .. percent(it.times, s.attempts)
        end
        print(PREFIX .. s.label .. " (" .. s.attempts .. "): " .. table.concat(parts, ", "))
    end
end
