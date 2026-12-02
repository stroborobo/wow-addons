-- Glam: Blizzard's UI made up where it is hard to read. This file is the
-- shared base, loaded first: the font, the portrait mask and the PlayerFrame
-- anchors the other files use, and the saved variables. The profession skill
-- bars (Professions.lua), the bag bar (Bags.lua), the buff displays that work
-- in combat (Widgets.lua, the class files, Auren.lua) and the rest build on it.
local _, ns = ...

-- Blizzard's narrow number font is hard to read on bright fills and busy
-- backgrounds; the standard face with a thick outline holds up.
ns.FONT, ns.OUTLINE = "Fonts\\FRIZQT__.TTF", "THICKOUTLINE"
-- the round cut-out Blizzard's portraits use
ns.MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Sizes of the buff displays are the WeakAuras values, but the Forever
-- PlayerFrame is smaller next to them than the TBC one was: everything on the
-- PlayerFrame shrinks by this (measured against the health bar's width),
-- offsets stay put.
ns.SCALE = 0.8

function ns.healthBars()
    local content = PlayerFrame.PlayerFrameContent
    local main = content and content.PlayerFrameContentMain
    return main and main.HealthBarsContainer
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, addon)
    if addon ~= "Bo_Glam" then return end
    BoGlamDB = BoGlamDB or {}
    self:UnregisterAllEvents()
end)
