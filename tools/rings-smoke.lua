-- Rings outside the game: at login the spike ring goes to OPie once, with a
-- binding and tokens OPie accepts; /rings sets it again with one entry more;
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
check("login sets one ring", #calls, 1)
local c = calls[1]
check("through OPie's keeper", c.self, OPie.CustomRings)
check("under its own name", c.name, "BoRingsSpike")
check("on the free shoulder binding", c.desc.hotkey, "CTRL-SHIFT-PADRSHOULDER")
check("with two entries", #c.desc, 2)
check("the first opens a Blizzard panel through OPie", c.desc[1][1] .. " " .. c.desc[1][2], "uipanel character")
check("a quiet login", #printed, 0)

-- OPie's rule for a token: ring prefix plus entry part, letters first.
local seen, good = {}, true
for _, e in ipairs(ns.describe(true)) do
    local token = "BoRS" .. e._u
    good = good and token:match("^[A-Za-z][A-Za-z0-9_=/]*$") ~= nil and not seen[token]
    seen[token] = true
end
check("every entry has its own valid token", good, true)
check("each call gets a fresh table", ns.describe() ~= ns.describe(), true)

SlashCmdList.BORINGS()
check("/rings sets the ring again", #calls, 2)
check("with one entry more", #calls[2].desc, 3)
check("and says so", printed[#printed], "Rings: ring set again with 3 entries")

combat = true
SlashCmdList.BORINGS()
check("not in combat", #calls, 2)
combat = false

refuse = "A ring with this name already exists and cannot be modified"
SlashCmdList.BORINGS()
check("a refusal is reported", printed[#printed]:find("OPie did not take the ring", 1, true) ~= nil, true)
check("with OPie's reason", printed[#printed]:find("cannot be modified", 1, true) ~= nil, true)

OPie.CustomRings = {}
local ok, why = ns.apply(false)
check("an OPie without the API is reported", tostring(ok) .. " " .. tostring(why), "false this OPie has no SetExternalRing")

finish()
