-- Rings' spike in wow-ui-sim, against the real OPie: OPie knows the ring
-- after login.
-- Setting it again after login is not tested here: once logged in, OPie
-- builds the entries at once, and its macro entries fail in the simulator
-- (any "/..." entry, also in a ring of OPie's own form; panel and spell
-- entries work). /rings in the game shows it.
-- Run: tools/sim.sh --test Bo_Rings

test("OPie knows the spike ring after login", function()
    assertTrue(OPie:IsKnownRingName("BoRingsSpike"))
end)
