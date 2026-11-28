-- Fluffy outside the game: the saved entries move into their section once,
-- a pet the game took comes back on the next step, a dismissed one stays
-- away, and switching Fluffy off stops the summons.
-- Usage: direnv exec . lua tools/fluffy-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

stubs.settings()
local fire = stubs.frames()
local clock = stubs.clock()
clock.now = 100
_G.GetTime = function() return clock.now end
_G.SlashCmdList = {}
_G.hooksecurefunc = function(tbl, name, hook)
    local real = tbl[name]
    tbl[name] = function(...) real(...); hook(...) end
end
local busy = {} -- what the game reports: taxi, combat, ...
for _, name in ipairs({ "UnitOnTaxi", "UnitIsDeadOrGhost", "IsStealthed", "IsMounted", "UnitHasVehicleUI",
    "IsPossessBarVisible", "HasVehicleActionBar", "InCombatLockdown", "IsFlying", "IsFalling", "UnitCastingInfo",
    "UnitChannelInfo" }) do
    _G[name] = function() return busy[name] end
end
local out, summons = nil, {}
_G.C_PetJournal = {
    GetSummonedPetGUID = function() return out end,
    PetIsSummonable = function() return true end,
    SummonPetByGUID = function(guid) summons[#summons + 1] = guid end,
    DismissSummonedPet = function() end,
}
local GUID = "Player-1-000000AA"
_G.UnitGUID = function() return GUID end
_G.UnitName = function() return "Player" end
_G.GetRealmName = function() return "Realm" end

for _, f in ipairs({ "Core.lua", "Settings.lua", "Store.lua" }) do
    assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {})
end
-- As saved before the section existed: entries at the top level.
_G.BoFluffyDB = {
    enabled = true,
    ["Player-1-000000BB"] = { guid = "pet-other", dismissed = true },
    ["Player-Realm"] = { guid = "pet-1", dismissed = false },
}
assert(loadfile("src/Bo_Fluffy/Fluffy.lua"))("Bo_Fluffy", {})
fire("ADDON_LOADED", "Bo_Fluffy")

local db = BoFluffyDB
check("another character's entry moved into the section", db.characters["Player-1-000000BB"].guid, "pet-other")
check("nothing but settings left at the top", db["Player-1-000000BB"] == nil and db["Player-Realm"] == nil, true)
check("the old name key became this character's entry", db.characters[GUID].guid, "pet-1")
check("and is gone", db.characters["Player-Realm"], nil)
check("a setting equal to its default is not kept", db.enabled, nil)

local function companionUpdate() fire("COMPANION_UPDATE", "CRITTER"); clock.advance(1) end
fire("PLAYER_ENTERING_WORLD")
fire("PLAYER_STARTED_MOVING")
check("the remembered pet is summoned on the first step", summons[1], "pet-1")
out = "pet-2"; companionUpdate()
check("a pet summoned by hand is the one remembered", db.characters[GUID].guid, "pet-2")

-- The game took it: within the grace after a loading screen.
clock.advance(60)
fire("LOADING_SCREEN_DISABLED")
out = nil; companionUpdate()
check("a pet lost to a loading screen is not dismissed", db.characters[GUID].dismissed, false)
busy.IsMounted = true
fire("PLAYER_STARTED_MOVING")
check("no summon while mounted", #summons, 1)
busy.IsMounted = nil
clock.advance(5)
fire("PLAYER_STARTED_MOVING")
check("it comes back on the next step", summons[2], "pet-2")
fire("PLAYER_STARTED_MOVING")
check("one attempt per throttle", #summons, 2)

-- Dismissed by hand: stays away.
out = "pet-2"; companionUpdate()
clock.advance(60)
C_PetJournal.DismissSummonedPet()
out = nil; companionUpdate()
check("a dismissed pet is marked", db.characters[GUID].dismissed, true)
fire("PLAYER_STARTED_MOVING")
check("and stays away", #summons, 2)

-- Vanished long after any loading screen, nothing explains it: a dismiss.
out = "pet-2"; companionUpdate()
check("summoning again clears the mark", db.characters[GUID].dismissed, false)
clock.advance(60)
out = nil; companionUpdate()
check("an unexplained vanish counts as a dismiss", db.characters[GUID].dismissed, true)

-- Switched off: remembered, but not summoned.
db.characters[GUID].dismissed = false
db.enabled = false
clock.advance(60)
fire("PLAYER_STARTED_MOVING")
check("off on the options page: no summon", #summons, 2)

finish()
