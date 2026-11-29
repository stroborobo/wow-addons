-- Rings outside the game: at login the two spike rings go to OPie, the inner
-- one first, the outer one nesting it and OPie's RaidSymbols and carrying
-- `[known:...]` conditions, with a binding and tokens OPie accepts; the
-- minimap menu entry and /rings set them again;
-- an OPie without the API, or one that refuses, is reported, not ignored.
-- Usage: direnv exec . lua tools/rings-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local fire = stubs.frames()
_G.SlashCmdList = {}
local combat = false
_G.InCombatLockdown = function() return combat end
local printed = {}
_G.print = function(s) printed[#printed + 1] = s end

local calls, refuse = {}, nil
_G.OPie = { CustomRings = {
    SetExternalRing = function(self, name, desc)
        if refuse then error(refuse) end
        calls[#calls + 1] = { self = self, name = name, desc = desc }
    end,
} }

local ns = {}
assert(loadfile("src/Bo_Rings/Rings.lua"))("Bo_Rings", ns)
check("nothing is set before login", #calls, 0)
fire("PLAYER_LOGIN")
check("login sets two rings", #calls, 2)
check("through OPie's keeper", calls[1].self, OPie.CustomRings)
check("the inner ring first", calls[1].name, "BoRingsSpikeInner")
check("then the outer one", calls[2].name, "BoRingsSpike")
local inner, outer = calls[1].desc, calls[2].desc
check("the inner ring has no binding", inner.hotkey, nil)
check("the outer one is on the free shoulder binding", outer.hotkey, "CTRL-SHIFT-PADRSHOULDER")
check("inner: two entries", #inner, 2)
check("inner: a Blizzard panel through OPie", inner[1][1] .. " " .. inner[1][2], "uipanel spellbook")
check("inner: the emote", inner[2].id, "/cheer")
check("inner: labelled", inner[2].label, "Cheer")
check("outer: eight entries", #outer, 8)
check("outer: nests the inner ring", outer[3][1] .. " " .. outer[3][2], "ring BoRingsSpikeInner")
check("outer: nests OPie's Target Markers", outer[4][1] .. " " .. outer[4][2], "ring RaidSymbols")
check("outer: known spell shows", outer[5].show, "[known:6603]")
check("outer: unknown spell hides", outer[6].show, "[known:999999]")
check("outer: known placeholder", outer[7].id, "/cast {{spell:6603}}")
check("outer: unknown placeholder, hidden by OPie itself", outer[8].id .. tostring(outer[8].show), "/cast {{spell:999999}}nil")
check("a quiet login", #printed, 0)

-- OPie's rule for a token: ring prefix plus entry part, letters first; unique
-- across both rings.
local seen, good = {}, true
for _, ring in ipairs(ns.describe()) do
    for _, e in ipairs(ring.desc) do
        local token = ring.desc._u .. e._u
        good = good and token:match("^[A-Za-z][A-Za-z0-9_=/]*$") ~= nil and not seen[token]
        seen[token] = true
    end
end
check("every entry has its own valid token", good, true)
check("each call gets fresh tables", ns.describe()[1].desc ~= ns.describe()[1].desc, true)

check("one entry in the Bo's stuff menu", #BoStuffMenu, 1)
check("named after the addon", BoStuffMenu[1].text, "Rings: set the spike ring again")
BoStuffMenu[1].func()
check("the menu entry sets both rings again", #calls, 4)
check("inner first again", calls[3].name, "BoRingsSpikeInner")
check("and says so", printed[#printed], "Rings: spike rings set again")

combat = true
SlashCmdList.BORINGS()
check("not in combat", #calls, 4)
combat = false
SlashCmdList.BORINGS()
check("/rings does the same", #calls, 6)

refuse = "A ring with this name already exists and cannot be modified"
SlashCmdList.BORINGS()
check("a refusal is reported", printed[#printed]:find("OPie did not take the ring", 1, true) ~= nil, true)
check("with OPie's reason", printed[#printed]:find("cannot be modified", 1, true) ~= nil, true)
check("and the ring's name", printed[#printed]:find("BoRingsSpikeInner", 1, true) ~= nil, true)

OPie.CustomRings = {}
local ok, why = ns.apply()
check("an OPie without the API is reported", tostring(ok) .. " " .. tostring(why), "false this OPie has no SetExternalRing")

finish()
