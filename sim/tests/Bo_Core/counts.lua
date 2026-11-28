-- BoCore.countText in wow-ui-sim: the dark plate shows only behind a
-- number, and both settings restyle counts that already exist.
-- Run: tools/sim.sh --test Bo_Core

local function setting(variable) return Settings.GetSetting(variable) end

test("the plate shows behind a number, not behind an empty count", function()
    local c = BoCore.countText(CreateFrame("Frame", nil, UIParent))
    c:SetPoint("CENTER")
    c:SetText("5")
    assertTrue(c.plate:IsShown())
    c:SetText("")
    assertTrue(not c.plate:IsShown())
end)

test("the settings restyle existing counts and save only what differs", function()
    local c = BoCore.countText(CreateFrame("Frame", nil, UIParent), 14)
    c:SetText("12")
    local _, before = c.text:GetFont()
    setting("BoCore_countsLarger"):SetValue(true)
    local _, after = c.text:GetFont()
    assertTrue(after > before)
    assertEquals(true, BoCoreDB.countsLarger)
    setting("BoCore_countsBacking"):SetValue(false)
    assertTrue(not c.plate:IsShown())
    assertEquals(false, BoCoreDB.countsBacking)
    setting("BoCore_countsLarger"):SetValue(false)
    setting("BoCore_countsBacking"):SetValue(true)
    assertTrue(c.plate:IsShown())
    assertEquals(nil, BoCoreDB.countsLarger)
    assertEquals(nil, BoCoreDB.countsBacking)
end)
