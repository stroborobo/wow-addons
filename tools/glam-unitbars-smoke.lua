-- Glam's unit bars against fake status bars: Retail's atlases on the player
-- and target health and mana bars (by power type on the mana bar), the
-- horizontal gradient on the health bars, both applied again after Blizzard
-- sets texture or colour, and a loud plain fallback if the client lacks the
-- atlases.
-- Usage: direnv exec . lua tools/glam-unitbars-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local function statusBar()
    local b = { texture = "none", color = "none", gradients = 0, textureCalls = 0 }
    local fill = { gradient = nil }
    function fill:SetGradient(orientation, from, to) self.gradient = { orientation, from, to }; b.gradients = b.gradients + 1 end
    function b:SetStatusBarTexture(t) self.texture = t; self.textureCalls = self.textureCalls + 1 end
    function b:SetStatusBarColor(...) self.color = table.concat({ ... }, ",") end
    function b:GetStatusBarTexture() return fill end
    b.fill = fill
    return b
end

local playerHealth, playerMana, targetHealth, targetMana = statusBar(), statusBar(), statusBar(), statusBar()
_G.PlayerFrame = { PlayerFrameContent = { PlayerFrameContentMain = {
    HealthBarsContainer = { HealthBar = playerHealth }, ManaBarArea = { ManaBar = playerMana } } } }
_G.TargetFrame = { TargetFrameContent = { TargetFrameContentMain = {
    HealthBarsContainer = { HealthBar = targetHealth }, ManaBar = targetMana } } }

_G.InCombatLockdown = function() return false end
_G.hooksecurefunc = function(object, name, after)
    local original = object[name]
    object[name] = function(...) original(...); after(...) end
end
_G.CreateColor = function(r, g, b) return table.concat({ r, g, b }, ",") end
local atlases = true
_G.C_Texture = { GetAtlasInfo = function() return atlases and {} or nil end }
local token = "MANA"
_G.UnitPowerType = function() return 0, token end
local secret = setmetatable({}, { __eq = function() error("compared a secret") end })
_G.issecretvalue = function(v) return rawequal(v, secret) end
local handled = {}
_G.geterrorhandler = function() return function(e) handled[#handled + 1] = e end end
local printed = {}
_G.print = function(line) printed[#printed + 1] = line end

local fire = stubs.frames()
local plainFrame = _G.CreateFrame
_G.CreateFrame = function(...)
    local f = plainFrame(...)
    function f:UnregisterAllEvents() self.ev = {} end
    return f
end

assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
local ns = {}
for _, file in ipairs({ "Glam.lua", "UnitBars.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns)
end
fire("PLAYER_LOGIN")

local function gradient(bar) local g = bar.fill.gradient return g and table.concat({ g[1], g[2], g[3] }, " ") end
local HEALTH = "UI-HUD-UnitFrame-%s-PortraitOn-Bar-Health"
check("player health: Retail atlas", playerHealth.texture, HEALTH:format("Player"))
check("player health: untinted", playerHealth.color, "1,1,1")
check("player health: light left, darker right", gradient(playerHealth), "HORIZONTAL 1,1,1 0.55,0.62,0.55")
check("target health: Retail atlas", targetHealth.texture, HEALTH:format("Target"))
check("target health: gradient too", gradient(targetHealth), "HORIZONTAL 1,1,1 0.55,0.62,0.55")
check("player mana: Retail atlas", playerMana.texture, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana")
check("target mana: Retail atlas", targetMana.texture, "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Mana")
check("mana bar: no gradient", gradient(playerMana), nil)
check("nothing reported", #handled + #printed, 0)

-- Blizzard sets the colour again (health changed): the gradient comes back
local before = playerHealth.gradients
playerHealth:SetStatusBarColor(0, 1, 0)
check("health colour reset: gradient applied again", playerHealth.gradients > before, true)
check("health colour reset: ours stays", playerHealth.color, "1,1,1")
local calls = playerHealth.textureCalls
playerHealth:SetStatusBarColor(0, 1, 0)
check("our own calls don't start over (no loop)", playerHealth.textureCalls - calls, 1)

-- the power type changes: Blizzard sets its own art, ours for the new type replaces it
token = "RAGE"
playerMana:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
check("mana bar on rage: ours for rage", playerMana.texture, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Rage")
token = secret
playerMana:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
check("a secret power token: plain mana art, nothing compared", playerMana.texture, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana")
token = "NO_SUCH_POWER"
playerMana:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
check("an unknown power type: mana art", playerMana.texture, "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana")

-- a client without the atlases: loud once, plain texture, same look
atlases = false
token = "MANA"
local ns2 = {}
playerHealth, playerMana, targetHealth, targetMana = statusBar(), statusBar(), statusBar(), statusBar() -- the first load's hooks stay on the old ones
_G.PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar = playerHealth
_G.PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.ManaBarArea.ManaBar = playerMana
_G.TargetFrame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar = targetHealth
_G.TargetFrame.TargetFrameContent.TargetFrameContentMain.ManaBar = targetMana
for _, file in ipairs({ "Glam.lua", "UnitBars.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns2)
end
fire("PLAYER_LOGIN")
check("no atlas: plain texture on health", playerHealth.texture, "Interface\\Buttons\\WHITE8X8")
check("no atlas: plain health keeps the gradient", gradient(playerHealth), "HORIZONTAL 0.35,0.85,0.25 0.1,0.5,0.15")
check("no atlas: saturated blue on mana", targetMana.color, "0.1,0.25,0.9")
check("no atlas: said so in the error handler, once", #handled, 1)
check("no atlas: and in chat, once", #printed, 1)

finish()
