-- Glam's unit frame numbers against fake frames: the player's and the
-- target's health and mana texts get the standard font, two points bigger,
-- outline and shadow, once, and again when Blizzard sets a font object.
-- Usage: direnv exec . lua tools/glam-unittext-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

-- a secret value: comparing, computing with or printing it errors, and
-- issecretvalue knows it
local secret = setmetatable({}, {
    __eq = function() error("compared a secret") end, __lt = function() error("compared a secret") end,
    __le = function() error("compared a secret") end, __add = function() error("computed a secret") end,
    __concat = function() error("joined a secret") end, __tostring = function() error("printed a secret") end,
})
_G.issecretvalue = function(v) return rawequal(v, secret) end
local object = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 10, "OUTLINE" end }

local function text(size)
    local t = { font = { "Fonts\\ARIALN.TTF", size, "OUTLINE" }, sets = 0 }
    function t:GetFont() return unpack(self.font) end
    function t:GetFontObject() return object end
    function t:GetText() error("the text may be secret: never read it") end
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

assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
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
check("no shadow: it would cover the shield", table.concat(playerMana.TextString.shadow, ","), "0,0,0,0")
check("no shadow offset", table.concat(playerMana.TextString.offset, ","), "0,0")

playerHealth.TextString:SetFontObject()
check("Blizzard sets a font object: styled again", font(playerHealth.TextString), "Fonts\\FRIZQT__.TTF,12,THICKOUTLINE")
local sets = playerHealth.TextString.sets
playerHealth.TextString:SetFontObject()
check("and every time", playerHealth.TextString.sets, sets + 1)

-- Forever answers GetFont with secret values on these strings: nothing is
-- compared, the size comes from the font object, and it still works
local secretBar = bar()
for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do
    secretBar[key].GetFont = function() return secret, secret, secret end
end
_G.PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar = secretBar
local ns3 = {}
for _, file in ipairs({ "Glam.lua", "UnitText.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns3)
end
fire("PLAYER_LOGIN")
check("secret GetFont: size from the font object", font(secretBar.TextString), "Fonts\\FRIZQT__.TTF,12,THICKOUTLINE")
secretBar.TextString:SetFontObject()
check("secret GetFont: styled again after Blizzard sets a font object", secretBar.TextString.font[2], 12)
object.GetFont = function() return secret, secret, secret end
fire("PLAYER_LOGIN")
secretBar.LeftText:SetFontObject()
check("a secret font object too: the known size", secretBar.LeftText.font[2], 12)

-- a missing frame is no error
_G.TargetFrame = nil
local ns2 = {}
for _, file in ipairs({ "Glam.lua", "UnitText.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns2)
end
fire("PLAYER_LOGIN")
check("no target frame: still fine", true, true)
finish()
