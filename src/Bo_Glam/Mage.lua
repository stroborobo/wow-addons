-- The Mage's missing-buff reminders: Intellect, an armor, conjured mana gems.
local _, ns = ...

local idsOf, concat = ns.idsOf, ns.concat

ns.addRanks({
    ["Frost Armor"] = { 168, 1200, 7300, 7301, 12544, 12556, 15784, 18100, 1283419 },
    ["Ice Armor"] = { 506, 7302, 7320, 10219, 10220 },
    ["Mage Armor"] = { 6117, 22782, 22783 },
    ["Molten Armor"] = { 428741, 428743, 429307, 456403 },
})

-- ranks of other mages' buffs (see Priest.lua)
local RANKS = {
    intellect = { 1459, 1460, 1461, 10156, 10157, 27126, 23028, 27127 },
}

-- item IDs, from the WeakAuras and from memory
local MANA_GEMS = { 5514, 5513, 8007, 8008, 22044 }

ns.classes.MAGE = { missing = function(m)
    if m.knowsAny("Arcane Intellect") then
        m.buff(concat(idsOf(m.known, "Arcane Intellect", "Arcane Brilliance"), RANKS.intellect))
    end
    m.buff(idsOf(m.known, "Frost Armor", "Ice Armor", "Mage Armor", "Molten Armor"))
    if m.knowsAny("Conjure Mana Agate", "Conjure Mana Jade", "Conjure Mana Citrine",
            "Conjure Mana Ruby", "Conjure Mana Emerald") then
        m.check(ns.noneInBags(MANA_GEMS))
    end
end }
