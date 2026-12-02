-- The Priest's missing-buff reminders: Fortitude, Inner Fire, Spirit.
local _, ns = ...

local idsOf, concat = ns.idsOf, ns.concat

ns.addRanks({
    ["Inner Fire"] = { 588, 602, 624, 1006, 1254, 7128, 10951, 10952 },
})

-- Group buffs come from other players too, in ranks I may not know: the
-- spellbook gives my own ranks, these add the rest (Classic and TBC spell
-- IDs, from memory; an ID Forever lacks only never matches).
local RANKS = {
    fortitude = { 1243, 1244, 1245, 2791, 10937, 10938, 25389, 21562, 21564, 25392 },
    spirit = { 14752, 14818, 14819, 27841, 25312, 27681, 32999 },
}

ns.classes.PRIEST = { missing = function(m)
    if m.knowsAny("Power Word: Fortitude") then
        m.buff(concat(idsOf(m.known, "Power Word: Fortitude", "Prayer of Fortitude"), RANKS.fortitude))
    end
    m.buff(idsOf(m.known, "Inner Fire"))
    if m.knowsAny("Divine Spirit") then
        m.buff(concat(idsOf(m.known, "Divine Spirit", "Prayer of Spirit"), RANKS.spirit))
    end
end }
