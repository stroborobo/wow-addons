-- Reflex's tracking restore after death, in wow-ui-sim: the real addon as
-- the client loads it, events through A_Admin.FireEvent, the manual clock
-- for C_Timer. The simulator has no tracking state of its own (only
-- defaults), so C_Minimap and UnitIsDeadOrGhost follow what Probe recorded
-- in the game (data/traces/reflex-tracking-login.txt): at login the
-- gathering types come a moment after the rest.
-- Run: tools/sim.sh --test Bo_Reflex

local types = {
    "Account Completed Quests", "Find Herbs", "Find Treasure",
    "Flight Master", "Innkeeper", "Track Quest POIs",
}
local on, dead, switched = {}, false, {}

C_Minimap.GetNumTrackingTypes = function() return #types end
C_Minimap.GetTrackingInfo = function(i)
    return { name = types[i], active = on[types[i]] == true }
end
-- Blizzard's tracking button answers every MINIMAP_UPDATE_TRACKING by
-- setting each type to what it already is, so only a real change may fire
-- the event again; otherwise the two call each other for good.
C_Minimap.SetTracking = function(i, value)
    value = value and true or nil
    if on[types[i]] == value then return end
    on[types[i]] = value
    if value then switched[#switched + 1] = types[i] end
    A_Admin.FireEvent("MINIMAP_UPDATE_TRACKING")
end
UnitIsDeadOrGhost = function() return dead end

local function set(list)
    on = {}
    for _, n in ipairs(list) do on[n] = true end
    A_Admin.FireEvent("MINIMAP_UPDATE_TRACKING")
end

local function remembered()
    local list = {}
    for n, v in pairs(BoReflexDB.tracking[UnitGUID("player")] or {}) do
        if v == true then list[#list + 1] = n end
    end
    table.sort(list)
    return table.concat(list, ", ")
end

A_Admin.SetManualClock(0)

test("login: remembers the gathering types that come late", function()
    -- as recorded on 26 Nov 01:07: PLAYER_ALIVE at login, gathering a
    -- second later
    set { "Account Completed Quests", "Flight Master", "Innkeeper", "Track Quest POIs" }
    A_Admin.FireEvent("PLAYER_ALIVE")
    A_Admin.AdvanceTime(1)
    set { "Account Completed Quests", "Find Herbs", "Find Treasure",
        "Flight Master", "Innkeeper", "Track Quest POIs" }
    A_Admin.AdvanceTime(4)
    assertEquals("Account Completed Quests, Find Herbs, Find Treasure, "
        .. "Flight Master, Innkeeper, Track Quest POIs", remembered())
end)

test("death: off before PLAYER_DEAD, restored one by one", function()
    -- the order Reflex's remember delay assumes: the tracking goes off less
    -- than 3 s before the death shows in PLAYER_DEAD and UnitIsDeadOrGhost
    set { "Account Completed Quests", "Flight Master", "Innkeeper", "Track Quest POIs" }
    A_Admin.AdvanceTime(0.5)
    dead = true
    A_Admin.FireEvent("PLAYER_DEAD")
    A_Admin.AdvanceTime(10)
    A_Admin.FireEvent("PLAYER_ALIVE") -- released: a ghost, nothing yet
    A_Admin.AdvanceTime(10)
    assertEquals(0, #switched)
    dead = false
    A_Admin.FireEvent("PLAYER_UNGHOST")
    A_Admin.AdvanceTime(10)
    assertEquals("Find Herbs, Find Treasure", table.concat(switched, ", "))
    assertTrue(on["Find Herbs"] and on["Find Treasure"])
end)
