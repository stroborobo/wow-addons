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

-- Our font, outline and shadow on a font string, at this size.
function ns.styleFont(text, size)
    text:SetFont(ns.FONT, size, ns.OUTLINE)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
end

function ns.healthBars()
    local content = PlayerFrame.PlayerFrameContent
    local main = content and content.PlayerFrameContentMain
    return main and main.HealthBarsContainer
end

-- Displays that are built once, out of combat: ns.atLogin(fn) runs fn at
-- PLAYER_LOGIN, or at the end of the first fight when the login is in one.
-- A failing fn says so in chat and does not stop the others.
local startups = {}
function ns.atLogin(fn) startups[#startups + 1] = fn end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "Bo_Glam" then return end
        BoGlamDB = BoGlamDB or {}
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    self:UnregisterAllEvents()
    for _, fn in ipairs(startups) do
        local ok, err = pcall(fn)
        if not ok then print("|cff88ccffGlam:|r |cffff6666failed|r: " .. tostring(err)) end
    end
end)
