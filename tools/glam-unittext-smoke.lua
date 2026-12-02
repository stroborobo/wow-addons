-- Glam's unit frame numbers against fake frames: the player's and the
-- target's health and mana texts get the standard font, two points bigger,
-- outline and shadow, once, and again when Blizzard sets a font object.
-- Usage: direnv exec . lua tools/glam-unittext-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local function text(size)
    local t = { font = { "Fonts\\ARIALN.TTF", size, "OUTLINE" }, sets = 0 }
    function t:GetFont() return unpack(self.font) end
    function t:SetFont(f, s, o) self.font = { f, s, o }; self.sets = self.sets + 1 end
    function t:SetShadowColor(...) self.shadow = { ... } end
    function t:SetShadowOffset(...) self.offset = { ... } end
    function t:SetFontObject() self.font = { "Fonts\\ARIALN.TTF", 10, "OUTLINE" } end -- Blizzard's own
    return t
end
local function bar() return { TextString = text(10), LeftText = text(10), RightText = text(10) } end

local playerHealth, playerMana, targetHealth, targetMana = bar(), bar(), bar(), bar()
_G.PlayerFrame = { PlayerFrameContent = { PlayerFrameContentMain = {
    HealthBarsContainer = { HealthBar = playerHealth }, ManaBarArea = { ManaBar = playerMana } } } }
_G.TargetFrame = { TargetFrameContent = { TargetFrameContentMain = {
    HealthBarsContainer = { HealthBar = targetHealth }, ManaBar = targetMana } } }
_G.InCombatLockdown = function() return false end
_G.hooksecurefunc = function(object, name, after)
    local original = object[name]
    object[name] = function(...) original(...); after(...) end
end
local fire = stubs.frames()
local plainFrame = _G.CreateFrame
_G.CreateFrame = function(...)
    local f = plainFrame(...)
    function f:UnregisterAllEvents() self.ev = {} end
    return f
end

local ns = {}
for _, file in ipairs({ "Glam.lua", "UnitText.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns)
end
fire("PLAYER_LOGIN")

local function font(t) return table.concat(t.font, ",") end
check("player health text", font(playerHealth.TextString), "Fonts\\FRIZQT__.TTF,12,THICKOUTLINE")
check("player health left text", playerHealth.LeftText.font[2], 12)
check("player health right text", playerHealth.RightText.font[2], 12)
check("player mana text", font(playerMana.TextString), "Fonts\\FRIZQT__.TTF,12,THICKOUTLINE")
check("target health text", targetHealth.TextString.font[2], 12)
check("target mana right text", targetMana.RightText.font[2], 12)
check("a shadow too", table.concat(playerMana.TextString.shadow, ","), "0,0,0,1")
check("shadow offset", table.concat(playerMana.TextString.offset, ","), "1,-1")

playerHealth.TextString:SetFontObject()
check("Blizzard sets a font object: styled again", font(playerHealth.TextString), "Fonts\\FRIZQT__.TTF,12,THICKOUTLINE")
local sets = playerHealth.TextString.sets
playerHealth.TextString:SetFontObject()
check("and every time", playerHealth.TextString.sets, sets + 1)

-- a missing frame is no error
_G.TargetFrame = nil
local ns2 = {}
for _, file in ipairs({ "Glam.lua", "UnitText.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns2)
end
fire("PLAYER_LOGIN")
check("no target frame: still fine", true, true)
finish()
