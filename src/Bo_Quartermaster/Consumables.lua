-- Consumable macros: one account macro per kind ("0C Food" ...), rewritten
-- by each character with the best items in its own bags, so the same macro
-- sits on the bar for every character. Item data from Connoisseur &
-- Restocker (Connoisseur/README.md). One button, one action: Bo plays with a
-- controller, so no modifier or mouse-button branches.
--
-- Choice, first difference wins:
--   Food, Water: buff food first while not Well Fed (with the buff it is
--     left out), then conjured, then the biggest restore.
--   Health: the best healthstone, then up to three potions, best first;
--     one press may use stone and potion together (separate cooldowns).
--   Mana: the best mana gem, then up to three potions, the same way.
--   Bandage: the biggest one the First Aid skill allows.
-- Ties: fewer copies first, to clear bag slots.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local ICON = 134400 -- question mark: #showtooltip then shows the item
local MAX_POTIONS = 3
local MACROS = {
    { name = "0C Food", kind = "food" },
    { name = "0C Water", kind = "water" },
    { name = "0C Health", kind = "health" },
    { name = "0C Mana", kind = "mana" },
    { name = "0C Bandage", kind = "bandage" },
}

-- Item id -> count over the backpack and the bags.
local function bagContents()
    local counts = {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
            end
        end
    end
    return counts
end

local function wellFed()
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then return false end
        if ns.WELL_FED_BUFF_IDS[aura.spellId] then return true end
    end
    return false
end

local function firstAidSkill()
    for i = 1, GetNumSkillLines() do
        local name, _, _, rank = GetSkillLineInfo(i)
        if name == PROFESSIONS_FIRST_AID then return rank end
    end
    return 0
end

-- Usable now: level allows it (unknown level while the item info loads
-- counts as not usable; GET_ITEM_INFO_RECEIVED triggers another pass).
-- Zone-locked items (battleground rations) are left out entirely.
local function usable(id, zones)
    if zones then return false end
    local _, _, _, _, minLevel = C_Item.GetItemInfo(id)
    return minLevel ~= nil and minLevel <= UnitLevel("player")
end

-- Candidates as { id, buff, conjured, amount, count }; percent restores
-- count as bigger than any flat one, as in Connoisseur.
local function foodOrWater(counts, water)
    local list = {}
    for id, count in pairs(counts) do
        local d = ns.FOOD_AND_WATER[id]
        if d then
            local percent, amount = d[2], d[3]
            if water then percent, amount = d[4], d[5] end
            if (percent > 0 or amount > 0) and usable(id, d[6]) then
                list[#list + 1] = { id = id, buff = d[1] == 1, conjured = d[7] == 2,
                    amount = percent > 0 and 99999 or amount, count = count }
            end
        end
    end
    return list
end

local function better(a, b)
    if a.buff ~= b.buff then return a.buff end
    if a.conjured ~= b.conjured then return a.conjured end
    if a.amount ~= b.amount then return a.amount > b.amount end
    if a.count ~= b.count then return a.count < b.count end
    return a.id < b.id
end

local function best(list, n)
    table.sort(list, better)
    local ids = {}
    for i = 1, math.min(n, #list) do ids[i] = list[i].id end
    return ids
end

local function pick(kind, counts, fed)
    if kind == "food" or kind == "water" then
        local list = {}
        for _, c in ipairs(foodOrWater(counts, kind == "water")) do
            if not (fed and c.buff) then list[#list + 1] = c end
        end
        return best(list, 1)
    elseif kind == "health" or kind == "mana" then
        local stones, potions = {}, {}
        local stoneTable = kind == "health" and ns.HEALTHSTONES or ns.MANA_GEMS
        local potionField = kind == "health" and 1 or 2
        for id, count in pairs(counts) do
            local s = stoneTable[id]
            -- healthstones carry their own level, gems have none
            if s and (s[2] or 0) <= UnitLevel("player") then
                stones[#stones + 1] = { id = id, amount = s[1], count = count }
            end
            local p = ns.POTIONS[id]
            if p and p[potionField] > 0 and not p[4] and usable(id, p[3]) then
                potions[#potions + 1] = { id = id, amount = p[potionField], count = count }
            end
        end
        local ids = best(stones, 1)
        for _, id in ipairs(best(potions, MAX_POTIONS)) do ids[#ids + 1] = id end
        return ids
    elseif kind == "bandage" then
        local skill, list = firstAidSkill(), {}
        for id, count in pairs(counts) do
            local b = ns.BANDAGES[id]
            if b and b[2] <= skill and not b[4] then
                list[#list + 1] = { id = id, amount = b[1], count = count }
            end
        end
        return best(list, 1)
    end
end

local NOTHING = { food = "food", water = "water", health = "healthstone or healing potion",
    mana = "mana gem or mana potion", bandage = "bandage" }

local function body(kind, ids)
    if #ids == 0 then
        return '#showtooltip\n/run print("Quartermaster: no ' .. NOTHING[kind] .. ' in the bags")'
    end
    local lines = { "#showtooltip" }
    for _, id in ipairs(ids) do lines[#lines + 1] = "/use item:" .. id end
    return table.concat(lines, "\n")
end

local function trim(s)
    return (s or ""):gsub("%s+$", "")
end

local pending, queued = false, false

local function update()
    if InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then
        pending = true
        return
    end
    pending = false
    local account = GetNumMacros()
    if account == 0 then return end -- macros not loaded yet
    local counts, fed = bagContents(), wellFed()
    for _, m in ipairs(MACROS) do
        local text = body(m.kind, pick(m.kind, counts, fed))
        local index = GetMacroIndexByName(m.name)
        if index and index > 0 then
            if trim(GetMacroBody(index)) ~= text then EditMacro(index, nil, nil, text) end
        elseif account < Constants.MacroConsts.MAX_ACCOUNT_MACROS then
            CreateMacro(m.name, ICON, text, false)
            account = account + 1
            print(PREFIX .. "created " .. m.name)
        else
            print(PREFIX .. "|cffff6666no room for|r " .. m.name)
        end
    end
end

-- Bag and aura events come in bursts; one pass a second later covers one.
local function queue()
    if queued then return end
    queued = true
    C_Timer.After(1, function()
        queued = false
        update()
    end)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
frame:RegisterEvent("SKILL_LINES_CHANGED")
frame:RegisterUnitEvent("UNIT_AURA", "player")
local fedBefore
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if pending then queue() end
    elseif event == "UNIT_AURA" then
        -- only the Well Fed buff changes a macro
        if InCombatLockdown() then return end
        local fed = wellFed()
        if fed ~= fedBefore then
            fedBefore = fed
            queue()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(2, queue)
    else
        queue()
    end
end)

-- Edits while the macro window is open get lost when it saves on close.
local function watchMacroFrame()
    if MacroFrame and not MacroFrame.boQuartermasterHooked then
        MacroFrame.boQuartermasterHooked = true
        MacroFrame:HookScript("OnHide", function()
            if pending then queue() end
        end)
    end
end
EventUtil.ContinueOnAddOnLoaded("Blizzard_MacroUI", watchMacroFrame)

ns.updateConsumables = update
