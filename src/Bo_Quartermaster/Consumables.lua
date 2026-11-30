-- Consumable macros: one account macro per kind ("0C Food" ...), rewritten
-- by each character with the best items in its own bags, so the same macro
-- sits on the bar for every character. Item data from Connoisseur &
-- Restocker (Connoisseur/README.md). One button, one action: meant for a
-- controller, so no modifier or mouse-button branches.
--
-- Choice, first difference wins:
--   Food, Water: buff food first while not Well Fed (with the buff it is
--     left out), then conjured, then the biggest restore. Fishing food
--     last: "0P Fishy Buff" wants it.
--   Health: the best healthstone, then up to three potions, best first;
--     one press may use stone and potion together (separate cooldowns).
--   Mana: the best mana gem, then up to three potions, the same way.
--   Bandage: the biggest one the First Aid skill allows.
--   Weapon: a stone or oil for the first weapon without a temporary
--     enchant (both have one: the one that runs out first); casters and
--     Paladins oil first, the others the stone that fits the weapon
--     first. Never confirms the "replace enchant" popup: the player decides.
--     Nothing fitting in the bags but a known Blacksmithing recipe with its
--     reagents: the stone shows greyed with count 0 (out-of-combat
--     preparation, no emergency), and presses craft it: the first opens
--     the profession window, the second crafts (crafting needs a key press
--     of its own: one line or a timer fails, tested), then the window
--     closes again.
--   Open ("0B Open": clams and boxes are no Consumables in the game's item
--     classes, and every character gets them): the first item in the bags
--     that holds loot (clams, opened lockboxes); a still locked box stays
--     out until it is picked.
--   Fishing ("0P Fishy", taken over from a hand-made macro): equips the pole with the
--     biggest fishing bonus the skill allows, opens the fishing trunks in
--     the bags and casts Fishing. Never a lure: that is "0P Fishy Buff",
--     as in the Retail macros, so a cast is always one press.
--   Fishing buffs ("0P Fishy Buff"): first fishing food while neither
--     Well Fed nor eating (it lasts longer and takes 10 s to eat), then
--     the best lure the skill allows, onto the main hand (the pole). The
--     lure shows with one already on too; a press then brings the game's
--     "replace enchant" popup, and the player decides.
--   Ranged ("0B Shootaz", every character): the shot that fits the weapon in
--     the ranged slot, if the character knows it (Forever has one spell
--     per kind, "Shoot" is the wand's); else melee auto attack. Written
--     out of combat, so a ranged swap in combat waits for its end.
--   Trinkets ("0B Trinkets", every character): only the worn trinkets with
--     a use effect, so the button shows the first of them; with none, both
--     slots. Trinkets can't be swapped in combat, so it never lags behind.
-- Conjurable kinds: when the bags hold nothing for the macro, a character
-- who knows the spell gets it instead of the greyed item (Mage water and
-- food). The healthstone is emergency preparation, so a Warlock without
-- one gets Create Healthstone (out of combat; potions in combat) under its
-- own icon, visible before the fight.
-- Ties: fewer copies first, to clear bag slots.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local issecret = issecretvalue or function() return false end
local MAX_POTIONS = 3
-- Only the question-mark icon lets #showtooltip show the item; any other
-- icon stays fixed. When no item fits, the macro names one that is not in
-- the bags: the button then shows it greyed out with count 0, like any empty
-- item button. That is the item this character last used the macro for,
-- else `default` (ids from wago.tools Item, Forever 70888).
local ICON = 134400
local MACROS = {
    { name = "0C Food", kind = "food", default = 4540 },        -- Tough Hunk of Bread
    { name = "0C Water", kind = "water", default = 159 },       -- Refreshing Spring Water
    { name = "0C Health", kind = "health", default = 118 },     -- Minor Healing Potion
    { name = "0C Mana", kind = "mana", default = 2455 },        -- Minor Mana Potion
    { name = "0C Bandage", kind = "bandage", default = 1251 },  -- Linen Bandage
    { name = "0C Weapon", kind = "weapon", default = 2862 },    -- Rough Sharpening Stone
    { name = "0B Open", kind = "open", default = 7973 },        -- Big-mouth Clam
    { name = "0P Fishy", kind = "fishing" },
    { name = "0P Fishy Buff", kind = "lure", default = 6529 },  -- Shiny Bauble
    { name = "0B Shootaz", kind = "ranged" },
    { name = "0B Trinkets", kind = "trinkets" },
}

-- Weapon subclass in the ranged slot -> its shot (Wowhead Forever spells
-- 2480, 7918, 7919, 2764, 5019)
local SHOTS = { [2] = "Shoot Bow", [3] = "Shoot Gun", [18] = "Shoot Crossbow",
    [16] = "Throw", [19] = "Shoot" }

-- kind -> spell that makes its item; a Warlock's healthstone counts as
-- missing even with potions in the bags (see the header)
local CONJURE = {
    water = { spell = "Conjure Water" },
    food = { spell = "Conjure Food" },
    health = { spell = "Create Healthstone", icon = 237477, always = true }, -- INV_Stone_WeightStone_08
}

-- Fishing poles: item id -> { bonus, required fishing skill }. Forever gives
-- the bonus as an item-level-scaled stat (wago ItemSparse stat 117), so the
-- values are the Classic ones from memory; only their order matters here.
-- Required skill from wago ItemSparse (70888).
local POLES = {
    [6256] = { 0, 0 },      -- Fishing Pole
    [12225] = { 3, 1 },     -- Blump Family Fishing Pole
    [6365] = { 5, 10 },     -- Strong Fishing Pole
    [6366] = { 15, 0 },     -- Darkwood Fishing Pole (not in Forever's data)
    [6367] = { 20, 100 },   -- Big Iron Fishing Pole
    [19022] = { 25, 100 },  -- Nat Pagle's Extreme Angler FC-5000
    [19970] = { 35, 300 },  -- Arcanite Fishing Pole
}
-- Lures: item id -> { bonus, required fishing skill } (wago ItemEffect,
-- SpellEffect, ItemSparse 70888).
local LURES = {
    [6529] = { 25, 0 }, [268880] = { 25, 0 },       -- Shiny Bauble, "Secret" Bait
    [6530] = { 50, 50 }, [6811] = { 50, 50 },       -- Nightcrawlers, Aquadynamic Fish Lens
    [6532] = { 75, 100 }, [7307] = { 75, 100 },     -- Bright Baubles, Flesh Eating Worm
    [6533] = { 100, 100 },                          -- Aquadynamic Fish Attractor
}
-- Trunks caught while fishing (wago ItemSparse 70888): Battered Chest,
-- Tightly Sealed, Watertight, Iron Bound, Mithril Bound Trunk
local TRUNKS = { 6356, 20708, 21113, 21150, 21228 }
-- The hand-made fishing macro this replaces cast like this; kept as it was
local FISHING_CASTS = "/cast [nochanneling] Fishing\n/cast [nochanneling] Fishing\n/cast Fishing"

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
-- Blacksmithing recipes for weapon stones (wago SpellEffect, SpellReagents
-- 70888): recipe spell, product, kind, tier, reagents { item, count }.
local BLACKSMITHING = 164 -- skill line id
local RECIPES = {
    { 2660, 2862, "sharp", 1, { { 2835, 1 } } },    -- Rough Sharpening Stone
    { 2665, 2863, "sharp", 2, { { 2836, 1 } } },    -- Coarse
    { 2674, 2871, "sharp", 3, { { 2838, 1 } } },    -- Heavy
    { 9918, 7964, "sharp", 4, { { 7912, 1 } } },    -- Solid
    { 16641, 12404, "sharp", 5, { { 12365, 1 } } }, -- Dense
    { 3115, 3239, "blunt", 1, { { 2835, 1 } } },    -- Rough Weightstone
    { 3116, 3240, "blunt", 2, { { 2836, 1 } } },    -- Coarse
    { 3117, 3241, "blunt", 3, { { 2838, 1 } } },    -- Heavy
    { 9921, 7965, "blunt", 4, { { 7912, 1 } } },    -- Solid
    { 16640, 12643, "blunt", 5, { { 12365, 1 } } }, -- Dense
    { 22757, 18262, "any", 6, { { 7067, 2 }, { 12365, 3 } } }, -- Elemental Sharpening Stone
}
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

-- Item id -> count over the backpack, the bags and the reagent bag, and the
-- first item that can be opened. Forever has a reagent bag after the bags
-- (NUM_TOTAL_EQUIPPED_BAG_SLOTS); stones' reagents land there, and a scan
-- up to NUM_BAG_SLOTS never saw them (found with a probe).
local function bagContents()
    local counts, openable = {}, nil
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS do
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

-- The eating aura: Forever's foods trigger it from their use spell (wago
-- SpellEffect 70888, Loch Frenzy Delight: 1249502 -> 433).
local EATING = 433

-- A secret aura or field raises: the answer is unknown, as for any failed
-- pcall below.
local function scanAuras()
    local fed, eating = false, false
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        if issecret(aura) or issecret(aura.spellId) or issecret(aura.icon) then
            error("aura is secret", 0)
        end
        -- Forever's reworked foods use new aura ids (e.g. 1249519) that
        -- only their icon gives away
        if ns.WELL_FED_BUFF_IDS[aura.spellId] or ns.WELL_FED_ICON_IDS[aura.icon] then fed = true end
        if aura.spellId == EATING then eating = true end
    end
    return fed, eating
end

-- Well Fed and eating, each true or false; nil while auras are secret.
-- They can be secret outside InCombatLockdown too (the call raised an error
-- there).
local function wellFed()
    local ok, fed, eating = pcall(scanAuras)
    if ok then return fed, eating end
end

local FIRST_AID, FISHING = 129, 356 -- skill line ids

local function skillRank(id)
    for i = 1, C_SkillInfo.GetNumSkillLines() do
        local skill = C_SkillInfo.GetSkillLineInfo(i)
        if skill and skill.skillID == id then return skill.rank end
    end
    return 0
end

-- Set by usable() when an item's info was not loaded yet; only then can
-- GET_ITEM_INFO_RECEIVED change the outcome of a pass.
local uncached = false

-- Usable now: level allows it (unknown level while the item info loads
-- counts as not usable; GET_ITEM_INFO_RECEIVED triggers another pass).
-- Zone-locked items (battleground rations) are left out entirely.
local function usable(id, zones)
    if zones then return false end
    local _, _, _, _, minLevel = C_Item.GetItemInfo(id)
    if minLevel == nil then uncached = true end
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

-- Buff food whose Well Fed gives a gathering skill, not a combat stat. From
-- the game data (wago, build 70888: the food's periodic trigger spell has
-- aura 30, skill modifier): Fishing (356) for the fish dishes, Herbalism
-- (2944) for Goldthorn Tea. Gathering food is eaten as plain food, so it
-- never wins for being buff food and isn't held back while Well Fed;
-- fishing food comes after every other food, since "0P Fishy Buff" wants
-- it and other food heals as much.
local FISHING_FOOD = {
    [4593] = true, [4594] = true, [5476] = true, [6316] = true,
    [8957] = true, [13930] = true,
}
local GATHERING_FOOD = setmetatable({ [10841] = true }, { __index = FISHING_FOOD })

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
                list[#list + 1] = { id = id, buff = d[1] == 1 and not GATHERING_FOOD[id], conjured = d[7] == 2,
                    amount = percent > 0 and 99999 or amount, count = count }
            end
        end
    end
    return list
end

local function better(a, b)
    if (a.last or false) ~= (b.last or false) then return not a.last end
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

-- The best stone recipe for the weapon kind that this character knows and
-- has the reagents for. TODO(fix): whether C_SpellBook.IsSpellKnown counts
-- profession recipes is unverified; if not, this never offers anything.
local function craftable(counts, stoneKind)
    local found
    for _, r in ipairs(RECIPES) do
        local fits = r[3] == "any" or r[3] == stoneKind
        local enough = true
        for _, reagent in ipairs(r[5]) do
            if (counts[reagent[1]] or 0) < reagent[2] then enough = false end
        end
        if fits and enough and (not found or r[4] > found[4])
            and C_SpellBook.IsSpellKnown(r[1]) then
            found = r
        end
    end
    return found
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
    if #ids == 0 then ids.craft = craftable(counts, stoneKind) end
    return ids
end

-- The best pole the skill allows, in the bags or in the main hand.
local function fishingPick(counts)
    local skill = skillRank(FISHING)
    local equipped = GetInventoryItemID("player", 16)
    local poles = {}
    for id, p in pairs(POLES) do
        local count = counts[id] or (id == equipped and 1 or 0)
        if count > 0 and p[2] <= skill then
            poles[#poles + 1] = { id = id, amount = p[1], count = count }
        end
    end
    return best(poles, 1)
end

-- Fishing food while neither Well Fed nor eating, else the best lure the
-- skill allows, used on the main hand.
local function lurePick(counts, fed, eating)
    if not (fed or eating) then
        local foods = {}
        for _, c in ipairs(foodOrWater(counts, false)) do
            if FISHING_FOOD[c.id] then foods[#foods + 1] = c end
        end
        local ids = best(foods, 1)
        if #ids > 0 then
            ids.food = true
            return ids
        end
    end
    local skill, lures = skillRank(FISHING), {}
    for id, count in pairs(counts) do
        local l = LURES[id]
        if l and l[2] <= skill then lures[#lures + 1] = { id = id, amount = l[1], count = count } end
    end
    local ids = best(lures, 1)
    ids.slot = 16
    return ids
end

local function pick(kind, counts, fed, openable, eating)
    if kind == "food" or kind == "water" then
        local list = {}
        for _, c in ipairs(foodOrWater(counts, kind == "water")) do
            if not (fed and c.buff) then
                c.last = FISHING_FOOD[c.id] or false
                list[#list + 1] = c
            end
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
        ids.stone = ids[1]
        for _, id in ipairs(best(potions, MAX_POTIONS)) do ids[#ids + 1] = id end
        return ids
    elseif kind == "bandage" then
        local skill, list = skillRank(FIRST_AID), {}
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
    elseif kind == "fishing" then
        return fishingPick(counts)
    elseif kind == "lure" then
        return lurePick(counts, fed, eating)
    end
end

-- kind -> item id this character's macro last used, kept across sessions
local function lastItems()
    return ns.characterStore("lastItem") or {}
end

-- The text for items: the chosen ones, else a greyed stand-in.
local function itemBody(m, ids, counts, last)
    if #ids > 0 then
        -- the stand-in is always a lure, not the fishing food
        if not ids.food then last[m.kind] = ids[1] end
    else
        for _, id in ipairs({ last[m.kind] or m.default, m.default }) do
            if not counts[id] then
                return "#showtooltip item:" .. id .. "\n/use item:" .. id
            end
        end
        return "#showtooltip" -- both in the bags but unfit: question mark
    end
    local lines = { "#showtooltip" }
    for _, id in ipairs(ids) do lines[#lines + 1] = "/use item:" .. id end
    if ids.slot then lines[#lines + 1] = "/use " .. ids.slot end
    return table.concat(lines, "\n")
end

local function rangedBody(known)
    local link = GetInventoryItemLink("player", INVSLOT_RANGED or 18)
    local shot = link and SHOTS[select(7, C_Item.GetItemInfoInstant(link))]
    if shot and known[shot] then
        return "#showtooltip\n/cast !" .. shot
    end
    return "#show 16\n#showtooltip\n/startattack" -- the main hand's icon
end

local function trinketsBody()
    local lines = { "#showtooltip" }
    for _, slot in ipairs({ 13, 14 }) do
        local link = GetInventoryItemLink("player", slot)
        if link then
            -- no item data yet: GetItemSpell would call it passive
            if C_Item.GetItemInfo(link) == nil then uncached = true end
            if C_Item.GetItemSpell(link) then lines[#lines + 1] = "/use " .. slot end
        end
    end
    if #lines == 1 then return "#showtooltip\n/use 13\n/use 14" end
    return table.concat(lines, "\n")
end

local function fishingBody(ids, counts)
    local lines = { "#showtooltip Fishing" }
    if ids[1] and ids[1] ~= GetInventoryItemID("player", 16) then
        lines[#lines + 1] = "/equip item:" .. ids[1]
    end
    for _, id in ipairs(TRUNKS) do
        if counts[id] then lines[#lines + 1] = "/use item:" .. id end
    end
    lines[#lines + 1] = FISHING_CASTS
    return table.concat(lines, "\n")
end

-- Macro text and icon for one macro; `known` holds the spellbook's names.
local function body(m, ids, counts, last, known)
    if m.kind == "fishing" then return fishingBody(ids, counts), ICON end
    if m.kind == "ranged" then return rangedBody(known), ICON end
    if m.kind == "trinkets" then return trinketsBody(), ICON end
    local conjure = CONJURE[m.kind]
    if conjure and known[conjure.spell] then
        if conjure.always and not ids.stone then
            -- a fixed icon, so no #showtooltip: it would freeze on it
            local lines = { "/cast [nocombat] " .. conjure.spell }
            for _, id in ipairs(ids) do lines[#lines + 1] = "/use [combat] item:" .. id end
            return table.concat(lines, "\n"), conjure.icon
        elseif #ids == 0 then
            return "#showtooltip " .. conjure.spell .. "\n/cast " .. conjure.spell, ICON
        end
    end
    if ids.craft then
        return "#showtooltip item:" .. ids.craft[2] .. "\n/run BoQuCraft(" .. ids.craft[1] .. ")", ICON
    end
    return itemBody(m, ids, counts, last), ICON
end

local pending, queued, retrying = false, false, false
local manual = false -- a by-hand run waits for the macro window: runs even when off
local iconSet = {} -- macro name -> icon written this session

local queue -- below

-- The macro window hid: the pass that waited goes ahead.
local function resume()
    if pending and (manual or ns.enabled()) then queue() end
end

local function update(byHand)
    if InCombatLockdown() then
        pending = true
        return
    end
    if ns.deferWhileMacroWindowOpen(resume) then
        pending = true
        manual = manual or byHand == true
        return
    end
    pending = false
    manual = false
    if not ns.macrosLoadedOrRetry(function() if ns.enabled() then update() end end) then
        pending = true
        return
    end
    uncached = false
    local fed, eating = wellFed()
    if fed == nil then -- auras secret: try again after combat
        pending = true
        -- Secret outside combat too, so no PLAYER_REGEN_ENABLED may come:
        -- a timer tries again until the auras read.
        if not retrying then
            retrying = true
            C_Timer.After(5, function()
                retrying = false
                if ns.enabled() then update() end
            end)
        end
        return
    end
    local counts, openable = bagContents()
    local last = lastItems()
    local known = ns.knownSpells and ns.knownSpells() or {}
    for _, m in ipairs(MACROS) do
        -- One kind failing must not stop the others; the error still
        -- reaches the error handler (BugGrabber).
        local ok, ids = xpcall(function() return pick(m.kind, counts, fed, openable, eating) end, geterrorhandler())
        local text, icon = body(m, ok and ids or {}, counts, last, known)
        -- A fixed icon from an earlier version would hide the item, so
        -- each session sets the icon once, and again when it changes.
        local status, reason = BoCore.ensureMacro({ name = m.name, body = text, icon = icon,
            rewrite = iconSet[m.name] ~= icon })
        if status == "created" or status == "updated" then iconSet[m.name] = icon end
        if status == "created" then
            print(PREFIX .. "created " .. m.name)
        elseif reason == "no free slot" and ns.firstNoRoom(m.name) then
            print(PREFIX .. "|cffff6666no room for|r " .. m.name)
        end
    end
end

-- Called by the weapon macro's /run, so it runs inside the player's key press,
-- which crafting needs. The window this opened closes after the craft.
local openedFor -- recipe whose window this opened
function BoQuCraft(recipe)
    if InCombatLockdown() then return end
    if ProfessionsFrame and ProfessionsFrame:IsShown() then
        C_TradeSkillUI.CraftRecipe(recipe)
    else
        openedFor = recipe
        -- Asks for the stone the way Blizzard's "new recipe learned" toast
        -- does (ProfessionsUtil.OpenProfessionFrameToRecipe, closed-window
        -- branch), so the window shows it and Stay keeps out.
        local skillLine = C_TradeSkillUI.GetTradeSkillLineForRecipe(recipe)
        if skillLine and ProfessionsFrame_LoadUI then
            ProfessionsFrame_LoadUI()
            ProfessionsFrame:SetOpenRecipeResponse(skillLine, recipe)
        end
        C_TradeSkillUI.OpenTradeSkill(BLACKSMITHING)
    end
end

local craftFrame = CreateFrame("Frame")
craftFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
craftFrame:RegisterEvent("TRADE_SKILL_CLOSE")
craftFrame:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "TRADE_SKILL_CLOSE" then
        openedFor = nil
    elseif openedFor and spellID == openedFor then
        openedFor = nil
        C_TradeSkillUI.CloseTradeSkill()
    end
end)

-- Bag and aura events come in bursts; one pass a second later covers one.
function queue()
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
frame:RegisterEvent("SPELLS_CHANGED") -- a conjure spell learned
frame:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player") -- temporary enchants
frame:RegisterUnitEvent("UNIT_AURA", "player")
local fedBefore

-- Only Well Fed and eating change a macro.
local function onAura()
    if InCombatLockdown() then return end
    local fed, eating = wellFed()
    local state = fed ~= nil and tostring(fed) .. tostring(eating)
    if not state then
        queue() -- secret: update() retries until the auras read
    elseif state ~= fedBefore then
        fedBefore = state
        queue()
    end
end

frame:SetScript("OnEvent", function(_, event)
    if not ns.enabled() then return end -- Quartermaster.lua
    if event == "PLAYER_REGEN_ENABLED" then
        if pending then queue() end
    elseif event == "UNIT_AURA" then
        onAura()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if uncached then queue() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(2, queue)
    else
        queue()
    end
end)

function ns.updateConsumables() update(true) end
