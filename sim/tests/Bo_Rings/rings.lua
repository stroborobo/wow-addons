-- Rings in wow-ui-sim, against the real OPie.
--
-- What the simulator can do: OPie takes the first ring of the real data at
-- login (so it accepts that ring's description and tokens), the menu has the
-- left-out entry runs against the simulator's client
-- (interface 16001, only OPie loaded, so AllTheThings counts as
-- missing).
--
-- What it cannot: OPie's macro entries fail here ("/reload" in the innermost
-- ring, ActionBook's CreateAction), so OPie throws at the first ring and
-- Rings.apply stops before it sets the next one. Everything past that ring
-- (nesting, the root's binding, tokens of the other rings) is checked in
-- tools/rings-smoke.lua against a fake OPie, and in the game.
-- Run: tools/sim.sh --test Bo_Rings

-- The "Rings: what is left out" menu entry, called with print captured.
local function runLeftOut()
    local lines, real = {}, print
    print = function(...) lines[#lines + 1] = table.concat({ ... }, " ") end
    for _, item in ipairs(BoStuffMenu) do
        if item.text == "Rings: what is left out" then item.func() end
    end
    print = real
    return lines
end

test("OPie knows the first ring after login", function()
    assertTrue(OPie:IsKnownRingName("BoRingsSystem"))
end)

test("every Bo's stuff entry brings an icon", function()
    for _, item in ipairs(BoStuffMenu) do
        assertTrue(item.icon ~= nil and item.icon ~= "")
    end
end)

test("the menu has the left-out entry", function()
    local texts = {}
    for _, item in ipairs(BoStuffMenu) do texts[item.text] = true end
    assertTrue(texts["Rings: what is left out"])
end)

test("the left-out report names the missing addons and checks the spells", function()
    local lines = runLeftOut()
    -- the menu ring is left out too while the simulator's menu is empty
    local empty = #(BoStuffMenu or {}) == 0
    assertEquals(lines[1], "Rings: left out by the addon's own rules (" .. (empty and 10 or 9) .. ")")
    local function has(text)
        for _, l in ipairs(lines) do if l:find(text, 1, true) then return true end end
        return false
    end
    assertTrue(has("addon Bo_Fluffy is not loaded"))
    assertTrue(has("addon Bo_Zap is not loaded"))
    assertTrue(has("addon AllTheThings is not loaded"))
    assertTrue(has("Knowledge #1 macro /dj"))
    assertTrue(has("addon ForeverDungeonJournal is not loaded"))
    assertTrue(has("addon RXPGuides is not loaded"))
    -- no addon: the Knowledge slot is dropped from Panels, not set empty
    assertTrue(has("Panels #3 ring Knowledge: ring Knowledge has no entries left"))
    local last = lines[empty and 12 or 11]
    assertTrue(last:find("^Rings: spell IDs this client does not know: ") ~= nil
        or last == "Rings: this client knows every spell ID in the data")
    -- the icon check runs (the shim answers GetFileIDFromPath), it does not crash the report
    local icons = lines[(empty and 13 or 12)]
    assertTrue(icons ~= nil and icons:find("^Rings: .*icon") ~= nil)
    assertTrue(icons:find("not checked", 1, true) == nil)
end)
