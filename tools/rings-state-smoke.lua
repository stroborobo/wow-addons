-- State.lua outside the game: which state action the state ring offers (first
-- match wins), that the Kindred conditionals follow the game's events, and
-- that a missing or refusing OPie is reported, not ignored.
-- Usage: direnv exec . lua tools/rings-state-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local function load()
    local fire = stubs.frames()
    local ns = {}
    assert(loadfile("src/Bo_Rings/State.lua"))("Bo_Rings", ns)
    return ns, fire
end

-- the pure part
local ns = load()
local function state(s) return ns.menuState(s) end
check("nothing applies", state({}), "")
check("a vehicle", state({ canExitVehicle = true }), "leave")
check("a taxi", state({ onTaxi = true }), "leave")
check("a taxi beats a party", state({ onTaxi = true, inGroup = true }), "leave")
check("in a dungeon", state({ inLFGDungeon = true, inGroup = true }), "dungeonout")
check("a finished dungeon leaves the party", state({ inLFGDungeon = true, lfgComplete = true, inGroup = true }), "party")
check("a queued dungeon party", state({ partyLFG = true, inGroup = true }), "dungeonin")
check("a plain party", state({ inGroup = true }), "party")

-- the game part, against a fake Kindred
local printed = {}
_G.print = function(s) printed[#printed + 1] = s end
local set = {}
local function fakeOpie()
    _G.OPie = { ActionBook = { compatible = function(_, name, major, rev)
        set.asked = { name, major, rev }
        return { SetStateConditionalValue = function(_, k, v)
            set[#set + 1] = k .. "=" .. tostring(v)
            set[k] = v
        end }
    end } }
end
local game = { IsInGroup = true, IsInGuild = false }
for _, name in ipairs({ "UnitOnTaxi", "CanExitVehicle", "IsInLFGDungeon", "IsPartyLFG", "IsLFGComplete", "IsInGroup", "IsInGuild" }) do
    _G[name] = function() return game[name] end
end

fakeOpie()
local _, fire = load()
check("asks for Kindred 1.33 or newer", table.concat(set.asked, " "), "Kindred 1 33")
check("both conditionals are set at load", set.bostate .. "|" .. tostring(set.boguild), "party|false")
check("a quiet load", #printed, 0)
game.IsInGroup, game.IsInGuild = false, true
fire("PLAYER_GUILD_UPDATE")
check("the guild follows its event", set.boguild, true)
check("the state follows the group", set.bostate, "")
local n = #set
fire("GROUP_ROSTER_UPDATE")
check("an event with nothing new sets nothing", #set, n)
game.CanExitVehicle = true
fire("UNIT_ENTERED_VEHICLE")
check("a vehicle sets leave", set.bostate, "leave")
_G.IsPartyLFG = nil
fire("LFG_UPDATE")
check("a function this client lacks counts as false", set.bostate, "leave")

-- reported, not ignored
printed = {}
_G.OPie = { CustomRings = {} }
_, fire = load()
fire("PLAYER_LOGIN")
check("no ActionBook is reported", printed[1] and printed[1]:find("OPie has no ActionBook", 1, true) ~= nil, true)
printed = {}
_G.OPie = { ActionBook = { compatible = function() error("incompatible") end } }
_, fire = load()
fire("PLAYER_LOGIN")
check("an old Kindred is reported", printed[1] and printed[1]:find("Kindred is missing or too old", 1, true) ~= nil, true)

finish()
