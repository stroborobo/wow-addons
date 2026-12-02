-- The Druid's missing-buff reminder: Mark of the Wild.
local _, ns = ...

local idsOf, concat = ns.idsOf, ns.concat

-- ranks of other druids' buffs (see Priest.lua)
local RANKS = {
    wild = { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 26990, 21849, 21850, 26991 },
}

ns.classes.DRUID = { missing = function(m)
    if m.knowsAny("Mark of the Wild") then
        m.buff(concat(idsOf(m.known, "Mark of the Wild", "Gift of the Wild"), RANKS.wild))
    end
end }
