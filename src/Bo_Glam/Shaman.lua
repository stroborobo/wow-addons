-- The Shaman's missing-buff reminder: a weapon imbue.
local _, ns = ...

ns.classes.SHAMAN = { missing = function(m)
    local imbue = m.knowsAny("Rockbiter Weapon", "Flametongue Weapon", "Frostbrand Weapon",
        "Windfury Weapon")
    if imbue then m.check(ns.noEnchant(m.texture(imbue), false)) end
end }
