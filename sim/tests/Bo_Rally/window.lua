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
    -- Two stand-in rows, as the list places them (y down from the top): a
    -- scroll of 30 puts the first one's middle (10) above the top.
    local scroll, rows = f.scroll, f.scroll.boEntries
    local above, below = CreateFrame("Frame", nil, scroll), CreateFrame("Frame", nil, scroll)
    scroll.boEntries = function() return { { widget = above, y = 0, h = 20 }, { widget = below, y = 40, h = 20 } } end
    -- the scroll stops at the content's end, so make room to scroll
    local content = scroll:GetScrollChild()
    local height = content:GetHeight()
    content:SetHeight(scroll:GetHeight() + 100)
    scroll:SetVerticalScroll(30)
    local aboveShown, belowShown = above:IsShown(), below:IsShown()
    scroll.boEntries = rows
    scroll:SetVerticalScroll(0)
    content:SetHeight(height)
    BoRally_Toggle()
    assertTrue(not aboveShown)
    assertTrue(belowShown)
end)
