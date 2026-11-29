-- Rings' spike in wow-ui-sim, against the real OPie: OPie knows the inner
-- ring after login.
-- The outer ring is not tested here: its macro entries (and the inner ring's
-- /cheer) fail in the simulator, so OPie throws at the inner ring and
-- Rings.apply stops before it sets the outer one. This used to be tested
-- with one ring; with the nested shape the sim cannot reach it. The outer
-- ring's shape is checked in tools/rings-smoke.lua, the rest in the game.
-- Setting it again after login is not tested either: once logged in, OPie
-- builds the entries at once, and its macro entries fail in the simulator
-- (any "/..." entry, also in a ring of OPie's own form; panel and spell
-- entries work). /rings in the game shows it.
-- Run: tools/sim.sh --test Bo_Rings

test("OPie knows the inner spike ring after login", function()
    assertTrue(OPie:IsKnownRingName("BoRingsSpikeInner"))
end)
