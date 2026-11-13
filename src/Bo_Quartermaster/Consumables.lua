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
--   Weapon: a stone or oil for the first weapon without a temporary
--     enchant (both have one: the one that runs out first); casters and
--     Paladins oil first, the others the stone that fits the weapon
--     first. Never confirms the "replace enchant" popup: Bo decides.
--   Open ("0B Open": clams and boxes are no Consumables in the game's item
--     classes, and every character gets them): the first item in the bags
--     that holds loot (clams, opened lockboxes); a still locked box stays
--     out until it is picked.
-- Ties: fewer copies first, to clear bag slots.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local MAX_POTIONS = 3
-- When no item fits, the macro names one that is not in the bags: the
-- button then shows it greyed out with count 0, like any empty item button.
-- That is the item this character last used the macro for, else `default`.
-- `icon` (the same item's icon) shows only if both are in the bags but don't
-- fit (e.g. buff food while Well Fed); ids from wago.tools Item, Forever 70888.
local MACROS = {
    { name = "0C Food", kind = "food", default = 4540, icon = 133964 },        -- Tough Hunk of Bread
    { name = "0C Water", kind = "water", default = 159, icon = 132794 },       -- Refreshing Spring Water
    { name = "0C Health", kind = "health", default = 5512, icon = 135230 },    -- Minor Healthstone
    { name = "0C Mana", kind = "mana", default = 5514, icon = 134104 },        -- Mana Agate
    { name = "0C Bandage", kind = "bandage", default = 1251, icon = 133685 },  -- Linen Bandage
    { name = "0C Weapon", kind = "weapon", default = 2862, icon = 135248 },    -- Rough Sharpening Stone
    { name = "0B Open", kind = "open", default = 7973, icon = 134433 },        -- Big-mouth Clam
}

-- Weapon stones and oils on Forever 1.60.1.70888 (wago.tools ItemSparse):
-- item id -> kind and tier (higher is better). Left out: Consecrated and
-- Blessed (undead only), Blackfathom (one dungeon). Elemental Sharpening
-- Stone fits blunt weapons too.
local ENHANCEMENTS = {
    [2862] = { "sharp", 1 }, [287978] = { "sharp", 1 }, [2863] = { "sharp", 2 },
    [2871] = { "sharp", 3 }, [7964] = { "sharp", 4 }, [12404] = { "sharp", 5 },
    [3239] = { "blunt", 1 }, [3240] = { "blunt", 2 }, [3241] = { "blunt", 3 },
    [7965] = { "blunt", 4 }, [12643] = { "blunt", 5 },
    [18262] = { "any", 6 }, [287980] = { "any", 6 },
    [20744] = { "oil", 1 }, [20745] = { "oil", 2 }, [20746] = { "oil", 3 },
    [287979] = { "oil", 3 }, [20747] = { "oil", 4 }, [20750] = { "oil", 4 },
    [20748] = { "oil", 5 }, [20749] = { "oil", 5 },
}
-- Weapon subclass ids: edged weapons take sharpening stones, the others
-- weightstones. TODO(fix): fist weapons counted as blunt from memory;
-- check in game when a character uses one.
local SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true }
local BLUNT = { [4] = true, [5] = true, [10] = true, [13] = true }
local OIL_FIRST = { MAGE = true, PRIEST = true, WARLOCK = true, PALADIN = true,
    DRUID = true, SHAMAN = true }

-- A locked box reports loot too (unverified); its tooltip says "Locked".
local function isLocked(bag, slot)
    local tip = C_TooltipInfo and C_TooltipInfo.GetBagItem(bag, slot)
    for _, l in ipairs(tip and tip.lines or {}) do
        if l.leftText == (LOCKED or "Locked") then return true end
    end
    return false
end

-- Item id -> count over the backpack and the bags, and the first item that
-- can be opened.
local function bagContents()
    local counts, openable = {}, nil
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1)
                if not openable and info.hasLoot and not isLocked(bag, slot) then
                    openable = info.itemID
                end
            end
        end
    end
    return counts, openable
end

local function wellFed()
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then return false end
        -- Forever's reworked foods use new aura ids (e.g. 1249519) that only
        -- their icon gives away
        if ns.WELL_FED_BUFF_IDS[aura.spellId] or ns.WELL_FED_ICON_IDS[aura.icon] then return true end
    end
    return false
end

local FIRST_AID = 129 -- skill line id

local function firstAidSkill()
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local skill = C_SkillInfo.GetSkillLineInfo(i)
        if skill and skill.skillID == FIRST_AID then return skill.rank end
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

-- Raw fish is edible but meant for cooking, so the macro never eats it: the
-- "Raw" fish of the food data (Raw Black Truffle is no fish and stays).
local RAW_FISH = {
    [6291] = true, [6308] = true, [13754] = true, [21153] = true, [6317] = true,
    [6289] = true, [8365] = true, [13759] = true, [6361] = true, [13758] = true,
    [6362] = true, [21071] = true, [6303] = true, [8959] = true, [4603] = true,
    [13756] = true, [13760] = true, [13889] = true, [13755] = true,
}

-- Candidates as { id, buff, conjured, amount, count }; percent restores
-- count as bigger than any flat one, as in Connoisseur.
local function foodOrWater(counts, water)
    local list = {}
    for id, count in pairs(counts) do
        local d = ns.FOOD_AND_WATER[id]
        if d and not RAW_FISH[id] then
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

-- The weapon to treat: slot 16 or 17 holding a weapon, the first without a
-- temporary enchant, else the one whose enchant runs out first.
local function weaponTarget()
    local target, soonest
    for _, slot in ipairs({ 16, 17 }) do
        local link = GetInventoryItemLink("player", slot)
        local classID, subclassID
        if link then
            classID, subclassID = select(6, C_Item.GetItemInfoInstant(link))
        end
        -- a fishing pole (subclass 20) sits in the main hand but takes no stone or oil
        if classID == Enum.ItemClass.Weapon and subclassID ~= 20 then
            local enchant = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot)
            if not enchant then return slot, subclassID end
            if not soonest or enchant.remainingTimeMs < soonest then
                target, soonest = { slot, subclassID }, enchant.remainingTimeMs
            end
        end
    end
    if target then return target[1], target[2] end
end

local function weaponPick(counts)
    local slot, subclass = weaponTarget()
    if not slot then return {} end
    local _, class = UnitClass("player")
    local stoneKind = SHARP[subclass] and "sharp" or BLUNT[subclass] and "blunt"
    local list = {}
    for id, count in pairs(counts) do
        local e = ENHANCEMENTS[id]
        if e and usable(id) then
            local stone = e[1] == "any" or e[1] == stoneKind
            if stone or e[1] == "oil" then
                local preferred = (e[1] == "oil") == (OIL_FIRST[class] or false)
                -- "buff" ranks the preferred kind first, as buff food does
                list[#list + 1] = { id = id, buff = preferred, conjured = false,
                    amount = e[2], count = count }
            end
        end
    end
    local ids = best(list, 1)
    ids.slot = slot
    return ids
end

local function pick(kind, counts, fed, openable)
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
    elseif kind == "weapon" then
        return weaponPick(counts)
    elseif kind == "open" then
        return { openable }
    end
end

local NOTHING = { food = "food", water = "water", health = "healthstone or healing potion",
    mana = "mana gem or mana potion", bandage = "bandage",
    weapon = "stone or oil for the equipped weapons", open = "unlocked box or clam" }

-- kind -> item id this character's macro last used, kept across sessions
local function lastItems()
    BoQuartermasterDB = BoQuartermasterDB or {}
    BoQuartermasterDB.lastItem = BoQuartermasterDB.lastItem or {}
    local key = UnitName("player") .. "-" .. GetRealmName()
    BoQuartermasterDB.lastItem[key] = BoQuartermasterDB.lastItem[key] or {}
    return BoQuartermasterDB.lastItem[key]
end

local function body(m, ids, counts, last)
    if #ids > 0 then
        last[m.kind] = ids[1]
    else
        local message = '/run print("Quartermaster: no ' .. NOTHING[m.kind] .. ' in the bags")'
        for _, id in ipairs({ last[m.kind] or m.default, m.default }) do
            if not counts[id] then
                return "#showtooltip item:" .. id .. "\n/use item:" .. id .. "\n" .. message
            end
        end
        return "#showtooltip\n" .. message
    end
    local lines = { "#showtooltip" }
    for _, id in ipairs(ids) do lines[#lines + 1] = "/use item:" .. id end
    if ids.slot then lines[#lines + 1] = "/use " .. ids.slot end
    return table.concat(lines, "\n")
end

local function trim(s)
    return (s or ""):gsub("%s+$", "")
end

local pending, queued = false, false
local iconSet = {} -- macro name -> icon written this session

local function update()
    if InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then
        pending = true
        return
    end
    pending = false
    local account = GetNumMacros()
    if account == 0 then return end -- macros not loaded yet
    local counts, openable = bagContents()
    local fed, last = wellFed(), lastItems()
    for _, m in ipairs(MACROS) do
        -- One kind failing must not stop the others; the error still
        -- reaches the error handler (BugGrabber).
        local ok, ids = xpcall(function() return pick(m.kind, counts, fed, openable) end, geterrorhandler())
        local text = body(m, ok and ids or {}, counts, last)
        local index = GetMacroIndexByName(m.name)
        if index and index > 0 then
            -- Macros made before the icons existed keep the question mark,
            -- so each session sets the icon once.
            if trim(GetMacroBody(index)) ~= text or not iconSet[m.name] then
                EditMacro(index, nil, m.icon, text)
                iconSet[m.name] = true
            end
        elseif account < Constants.MacroConsts.MAX_ACCOUNT_MACROS then
            CreateMacro(m.name, m.icon, text, false)
            iconSet[m.name] = true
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
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player") -- temporary enchants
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
