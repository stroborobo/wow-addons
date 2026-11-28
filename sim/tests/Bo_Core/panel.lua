-- BoCore.panel in wow-ui-sim, on Blizzard's real templates and panel
-- manager: built once on first show, toggled, a secure window kept shut in
-- combat, a failed build never shown.
-- Run: tools/sim.sh --test Bo_Core

test("builds once on the first show and toggles", function()
    local builds = 0
    local panel = BoCore.panel({ name = "BoCoreTestPanel", title = "Test", width = 300, height = 200,
        build = function(f) builds = builds + 1; f.built = true end })
    assertTrue(panel.frame == nil)
    panel:toggle()
    local f = _G.BoCoreTestPanel
    assertTrue(f and f:IsShown() and f.built)
    assertEquals(f, panel.frame)
    assertEquals(true, f:GetAttribute("UIPanelLayout-defined"))
    panel:toggle()
    assertTrue(not f:IsShown())
    panel:toggle()
    assertTrue(f:IsShown())
    panel:hide()
    assertEquals(1, builds)
end)

test("a secure window doesn't open in combat", function()
    local printed
    local realPrint, realLockdown = print, InCombatLockdown
    print = function(s) printed = s end
    InCombatLockdown = function() return true end
    local panel = BoCore.panel({ name = "BoCoreTestSecure", width = 300, height = 200, secure = true,
        combatText = "not in combat", build = function() end })
    panel:show()
    print, InCombatLockdown = realPrint, realLockdown
    assertTrue(panel.frame == nil)
    assertEquals("not in combat", printed)
    panel:show()
    assertTrue(panel.frame and panel.frame:IsShown())
    panel:hide()
end)

test("a failed build stays loud and is never shown", function()
    local builds = 0
    local panel = BoCore.panel({ name = "BoCoreTestBroken", width = 300, height = 200,
        build = function() builds = builds + 1; error("broken build") end })
    local ok, err = pcall(panel.show, panel)
    assertTrue(not ok and tostring(err):find("broken build", 1, true) ~= nil)
    assertTrue(panel.frame == nil)
    ok, err = pcall(panel.toggle, panel)
    assertTrue(not ok and tostring(err):find("failed to build earlier", 1, true) ~= nil)
    assertEquals(1, builds)
    assertTrue(not _G.BoCoreTestBroken:IsShown())
end)

-- In combat a window answers the key with one chat line and stays as it is.
test("in combat a toggle only prints, shown or hidden", function()
    local panel = BoCore.panel({ name = "BoCoreTestCombat", title = "Combat test", width = 300, height = 200,
        build = function() end })
    panel:show()
    local f = panel.frame
    local lines = {}
    local realPrint, realLockdown = print, InCombatLockdown
    print = function(s) lines[#lines + 1] = s end
    InCombatLockdown = function() return true end
    local ok, err = pcall(function()
        panel:toggle()
        assertTrue(f:IsShown())
        panel:hide()
        assertTrue(f:IsShown())
        assertEquals(2, #lines)
        assertEquals("Combat test: not in combat", lines[1])
        InCombatLockdown = realLockdown
        panel:hide()
        InCombatLockdown = function() return true end
        panel:hide() -- already hidden: nothing to say
        assertEquals(2, #lines)
        panel:toggle()
        assertTrue(not f:IsShown())
        assertEquals(3, #lines)
    end)
    print, InCombatLockdown = realPrint, realLockdown
    if not ok then error(err, 0) end
end)

test("combat closes a secure window and leaves the others open", function()
    local secure = BoCore.panel({ name = "BoCoreTestSecureOpen", width = 300, height = 200, secure = true,
        build = function() end })
    local plain = BoCore.panel({ name = "BoCoreTestPlainOpen", width = 300, height = 200, build = function() end })
    secure:show()
    plain:show()
    assertTrue(secure.frame:IsShown() and plain.frame:IsShown())
    A_Admin.FireEvent("PLAYER_REGEN_DISABLED")
    assertTrue(not secure.frame:IsShown())
    assertTrue(plain.frame:IsShown())
    plain:hide()
    A_Admin.FireEvent("PLAYER_REGEN_DISABLED") -- closed by hand before: no longer tracked
    secure:show()
    assertTrue(secure.frame:IsShown())
    secure:hide()
end)
