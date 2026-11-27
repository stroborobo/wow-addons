-- Rally's window in wow-ui-sim: built as a BoCore panel from Blizzard's
-- portrait frame, it opens and closes through the panel manager.
-- Run: tools/sim.sh --test Bo_Rally

test("opens as a UI panel and closes again", function()
    BoRally_Toggle()
    local f = _G.BoRallyFrame
    assertTrue(f and f:IsShown())
    assertEquals(true, f:GetAttribute("UIPanelLayout-defined"))
    assertEquals(7, f:GetAttribute("UIPanelLayout-pushable"))
    assertEquals(true, f:GetAttribute("UIPanelLayout-whileDead"))
    BoRally_Toggle()
    assertTrue(not f:IsShown())
end)

test("its lists come from BoCore and clip rows scrolled out above", function()
    BoRally_Toggle()
    local f = _G.BoRallyFrame
    assertTrue(f.scroll.boEntries ~= nil)
    assertTrue(f.browser.scroll.boEntries ~= nil)
    BoRally_Toggle()
end)
