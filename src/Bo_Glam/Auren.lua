-- Auren: TBC WeakAuras rebuilt for Forever: the Paladin's displays, the
-- missing-buff reminders of the other classes, a creature badge for all. In
-- combat Forever hides aura data from addons (secret values), so nothing
-- here reads a buff. Blizzard's CustomAuraContainer does: the addon names buffs
-- by spell ID and hands over its own widgets, Blizzard's secure code fills
-- them and shows the button only while the buff is there. Idea from Musca
-- Auras (GPL-2); no code taken from it.
--
-- Not possible this way: anything keyed to the time left (the old "under
-- 60 s", "last 7 s" glows). The container offers only Blizzard's own
-- pandemic window, no thresholds of ours.
--
-- Containers are built out of combat only, once at login.

local _, ns = ...

local PREFIX = "|cff88ccffAuren:|r "

-- Each part on its own: one that the client refuses must not take the
-- others down, and must say so.
local function run(name, fn)
    local ok, err = pcall(fn)
    if not ok then print(PREFIX .. "|cffff6666" .. name .. " failed|r: " .. tostring(err)) end
end

local function build()
    run("creature badge", ns.creatureBadge) -- every class
    local class = select(2, UnitClass("player"))
    local def = ns.classes[class]
    if not def then return end
    if def.own then
        def.own(run)
        return
    end
    if def.missing then
        run("missing buffs", function() ns.missingBuffs(ns.classMissing(class)) end)
    end
    if def.extras then def.extras(run) end
end

ns.atLogin(build)

-- the pure parts, for tools/auren-smoke.lua
ns.test = { classMissing = ns.classMissing, noEnchant = ns.noEnchant, whenTrue = ns.whenTrue,
    creatureKind = ns.creatureKind, barOnlyWithoutAura = ns.barOnlyWithoutAura }
