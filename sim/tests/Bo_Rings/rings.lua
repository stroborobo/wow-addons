-- Rings in wow-ui-sim, against the real OPie.
--
-- What the simulator can do: OPie takes the first ring of the real data at
-- login (so it accepts that ring's description and tokens), the menu has the
-- left-out entry and /rings left runs against the simulator's client
-- (interface 16001, only OPie loaded, so AllTheThings counts as
-- missing).
--
-- What it cannot: OPie's macro entries fail here ("/reload" in the innermost
-- ring, ActionBook's CreateAction), so OPie throws at the first ring and
-- Rings.apply stops before it sets the next one. Everything past that ring
-- (nesting, the root's binding, tokens of the other rings) is checked in
-- tools/rings-smoke.lua against a fake OPie, and in the game.
-- Run: tools/sim.sh --test Bo_Rings

-- The slash command with that argument, called with print captured.
local function runRings(arg)
    local lines, real = {}, print
    print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
    SlashCmdList.BORINGS(arg)
    print = real
    return lines
end

test("OPie knows the first ring after login", function()
    assertTrue(OPie:IsKnownRingName("BoRingsSystem"))
end)

test("the menu has the left-out entry", function()
    local texts = {}
    for _, item in ipairs(BoStuffMenu) do texts[item.text] = true end
    assertTrue(texts["Rings: what is left out"])
end)

test("/rings either works or names the ring OPie refused", function()
    local lines, real = {}, print
    print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
    SlashCmdList.BORINGS("")
    print = real
    assertEquals(#lines, 1)
    assertTrue(lines[1] == "Rings: rings set again" or lines[1]:find("BoRingsSystem", 1, true) ~= nil)
end)

test("the left-out report names the missing addons and checks the spells", function()
    local lines = runRings("left")
    -- the menu ring is left out too while the simulator's menu is empty
    local empty = #(BoStuffMenu or {}) == 0
    assertEquals(lines[1], "Rings: left out by the addon's own rules (" .. (empty and 6 or 5) .. ")")
    assertTrue(lines[2]:find("addon Bo_Fluffy is not loaded", 1, true) ~= nil)
    assertTrue(lines[3]:find("addon Bo_Zap is not loaded", 1, true) ~= nil)
    assertTrue(lines[4]:find("addon AllTheThings is not loaded", 1, true) ~= nil)
    assertTrue(lines[5]:find("addon ForeverDungeonJournal is not loaded", 1, true) ~= nil)
    assertTrue(lines[6]:find("addon RXPGuides is not loaded", 1, true) ~= nil)
    local last = lines[empty and 8 or 7]
    assertTrue(last:find("^Rings: spell IDs this client does not know: ") ~= nil
        or last == "Rings: this client knows every spell ID in the data")
end)
