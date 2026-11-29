-- Rings in wow-ui-sim, against the real OPie.
--
-- What the simulator can do: OPie takes the first ring of the real data at
-- login (so it accepts that ring's description and tokens), the menu
-- entries exist and the left-out report runs against the simulator's client
-- (interface 16001, only OPie loaded, so Plumber and AllTheThings count as
-- missing).
--
-- What it cannot: OPie's macro entries fail here ("/reload" in the innermost
-- ring, ActionBook's CreateAction), so OPie throws at the first ring and
-- Rings.apply stops before it sets the next one. Everything past that ring
-- (nesting, the root's binding, tokens of the other rings) is checked in
-- tools/rings-smoke.lua against a fake OPie, and in the game.
-- Run: tools/sim.sh --test Bo_Rings

-- The menu entry with that text, called with print captured.
local function runMenu(text)
    local lines, real = {}, print
    print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
    for _, item in ipairs(BoStuffMenu) do
        if item.text == text then item.func() end
    end
    print = real
    return lines
end

test("OPie knows the first ring after login", function()
    assertTrue(OPie:IsKnownRingName("BoRingsSystem"))
end)

test("both menu entries are there", function()
    local texts = {}
    for _, item in ipairs(BoStuffMenu) do texts[item.text] = true end
    assertTrue(texts["Rings: set the rings again"])
    assertTrue(texts["Rings: what is left out"])
end)

test("setting again either works or names the ring OPie refused", function()
    local lines = runMenu("Rings: set the rings again")
    assertEquals(#lines, 1)
    assertTrue(lines[1] == "Rings: rings set again" or lines[1]:find("BoRingsSystem", 1, true) ~= nil)
end)

test("the left-out report names the missing addons and checks the spells", function()
    local lines = runMenu("Rings: what is left out")
    assertEquals(lines[1], "Rings: left out by the addon's own rules (2)")
    assertTrue(lines[2]:find("addon Plumber is not loaded", 1, true) ~= nil)
    assertTrue(lines[3]:find("addon AllTheThings is not loaded", 1, true) ~= nil)
    assertTrue(lines[4]:find("^Rings: spell IDs this client does not know: ") ~= nil
        or lines[4] == "Rings: this client knows every spell ID in the data")
end)
