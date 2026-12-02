-- Glam's unit bars against fake status bars: our own texture on the player
-- and target health and mana bars, health tinted green, power bars in
-- Blizzard's colour for their type, all put back after Blizzard sets texture
-- or colour (and only then), and a loud report if the texture doesn't load.
-- Also checks the committed texture file against its generator's rules.
-- Usage: direnv exec . lua tools/glam-unitbars-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local PATH = "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga"
local loads = true -- does the fake client find our file?

local function statusBar()
    local b = { texture = nil, r = 1, g = 1, b = 1, textureCalls = 0, colorCalls = 0 }
    local fill = {}
    function fill.GetTexture() return b.texture end
    function b:SetStatusBarTexture(t)
        self.textureCalls = self.textureCalls + 1
        if t == PATH and not loads then self.texture = nil else self.texture = t end
    end
    function b:SetStatusBarColor(r, g, bl) self.colorCalls = self.colorCalls + 1; self.r, self.g, self.b = r, g, bl end
    function b:GetStatusBarColor() return self.r, self.g, self.b end
    function b:GetStatusBarTexture() return fill end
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
_G.PowerBarColor = { MANA = { r = 0, g = 0, b = 1 }, RAGE = { r = 1, g = 0, b = 0 }, ENERGY = { r = 1, g = 1, b = 0 } }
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

local function load()
    assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
    local ns = {}
    for _, file in ipairs({ "Glam.lua", "UnitBars.lua" }) do
        assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns)
    end
    fire("PLAYER_LOGIN")
end
load()

local function color(b) return table.concat({ b.r, b.g, b.b }, ",") end
check("player health: our texture", playerHealth.texture, PATH)
check("player health: green", color(playerHealth), "0,0.8,0")
check("target health: our texture", targetHealth.texture, PATH)
check("target health: green", color(targetHealth), "0,0.8,0")
check("player mana: our texture", playerMana.texture, PATH)
check("player mana: Blizzard's mana colour", color(playerMana), "0,0,1")
check("target mana: Blizzard's mana colour", color(targetMana), "0,0,1")
check("nothing reported", #handled + #printed, 0)

-- Blizzard sets texture or colour again: ours comes back
playerHealth:SetStatusBarColor(0, 1, 0)
check("health colour reset: ours stays", color(playerHealth), "0,0.8,0")
playerHealth:SetStatusBarTexture("UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health")
check("health texture reset: ours stays", playerHealth.texture, PATH)

-- only when it differs
local textureCalls, colorCalls = playerHealth.textureCalls, playerHealth.colorCalls
playerHealth:SetStatusBarColor(0, 0.8, 0) -- Blizzard sets what we already have
check("same colour: no texture call from us", playerHealth.textureCalls, textureCalls)
check("same colour: only Blizzard's own colour call", playerHealth.colorCalls, colorCalls + 1)
playerHealth:SetStatusBarTexture(PATH)
check("same texture: no colour call from us", playerHealth.colorCalls, colorCalls + 1)
playerHealth:SetStatusBarColor(0, 1, 0)
check("a different colour is put back (one pass, no loop)", playerHealth.colorCalls - colorCalls, 3)

-- the power type changes
token = "RAGE"
playerMana:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
playerMana:SetStatusBarColor(1, 1, 1)
check("mana bar on rage: red", color(playerMana), "1,0,0")
check("mana bar on rage: still our texture", playerMana.texture, PATH)
token = secret
playerMana:SetStatusBarColor(1, 1, 1)
check("a secret power token: mana colour, nothing compared", color(playerMana), "0,0,1")
token = "NO_SUCH_POWER"
playerMana:SetStatusBarColor(1, 1, 1)
check("an unknown power type: mana colour", color(playerMana), "0,0,1")
check("still nothing reported", #handled + #printed, 0)

-- a texture the client can't load: loud, once
loads = false
playerHealth, playerMana, targetHealth, targetMana = statusBar(), statusBar(), statusBar(), statusBar()
_G.PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar = playerHealth
_G.PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.ManaBarArea.ManaBar = playerMana
_G.TargetFrame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar = targetHealth
_G.TargetFrame.TargetFrameContent.TargetFrameContentMain.ManaBar = targetMana
token = "MANA"
load()
check("no texture: said so in the error handler, once", #handled, 1)
check("no texture: and in chat, once", #printed, 1)

-- the committed file: uncompressed 32 bit TGA, power-of-two size, grayscale
local f = assert(io.open("src/Bo_Glam/media/Bar.tga", "rb"))
local head = f:read(18)
local pixels = f:read(4)
f:close()
local w, h = head:byte(13) + head:byte(14) * 256, head:byte(15) + head:byte(16) * 256
check("Bar.tga: uncompressed true colour", head:byte(3), 2)
check("Bar.tga: 32 bit", head:byte(17), 32)
local function pow2(n) local p = 1 while p < n do p = p * 2 end return p == n end
check("Bar.tga: power-of-two size", pow2(w) and pow2(h), true)
check("Bar.tga: grayscale", pixels:byte(1) == pixels:byte(2) and pixels:byte(2) == pixels:byte(3), true)

finish()
