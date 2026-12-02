-- The Rogue's missing-buff reminder: poisons on the weapons.
local _, ns = ...

ns.classes.ROGUE = { missing = function(m)
    if m.knowsAny("Poisons") then m.check(ns.noEnchant(m.texture("Poisons"), true)) end
end }
