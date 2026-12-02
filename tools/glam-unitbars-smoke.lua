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
    local b = { textureCalls = 0, colorCalls = 0 }
    local fill = { texture = nil, atlas = nil, desaturated = false, r = 1, g = 1, b = 1 }
    function fill:GetTexture() return self.texture end
    function fill:GetAtlas() return self.atlas end
    function fill:IsDesaturated() return self.desaturated end
    function fill:GetVertexColor() return self.r, self.g, self.b end
    function fill:SetAtlas(a) self.atlas, self.texture = a, 123456 end -- an atlas shows as a file id
    function fill:SetTexture(t) self.atlas, self.texture = nil, t end
    function fill:SetDesaturated(d) self.desaturated = d end
    function fill:SetVertexColor(r, g, bl) self.r, self.g, self.b = r, g, bl end
    function b:SetStatusBarTexture(t)
        self.textureCalls = self.textureCalls + 1
        if t == PATH and not loads then fill.atlas, fill.texture = nil, nil else fill.atlas, fill.texture = nil, t end
    end
    function b:SetStatusBarColor(r, g, bl) self.colorCalls = self.colorCalls + 1; fill.r, fill.g, fill.b = r, g, bl end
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

local HEALTH = table.concat({ 0, 156 / 255, 0 }, ",")
local MANA = table.concat({ 0.06, 0.47, 1 }, ",")
local function color(b) return table.concat({ b.fill.r, b.fill.g, b.fill.b }, ",") end
check("player health: our texture", playerHealth.fill.texture, PATH)
check("player health: green", color(playerHealth), HEALTH)
check("target health: our texture", targetHealth.fill.texture, PATH)
check("target health: green", color(targetHealth), HEALTH)
check("player mana: our texture", playerMana.fill.texture, PATH)
check("player mana: light blue", color(playerMana), MANA)
check("target mana: light blue", color(targetMana), MANA)
check("nothing reported", #handled + #printed, 0)

-- Blizzard sets texture or colour again: ours comes back
playerHealth:SetStatusBarColor(1, 1, 1)
check("health colour reset: ours stays", color(playerHealth), HEALTH)
playerHealth:SetStatusBarTexture("UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health")
check("health texture reset: ours stays", playerHealth.fill.texture, PATH)

-- only when it differs
local textureCalls, colorCalls = playerHealth.fill.textureCalls, playerHealth.colorCalls
playerHealth:SetStatusBarColor(0, 156 / 255, 0) -- Blizzard sets what we already have
check("same colour: no texture call from us", playerHealth.fill.textureCalls, textureCalls)
check("same colour: only Blizzard's own colour call", playerHealth.colorCalls, colorCalls + 1)
playerHealth:SetStatusBarTexture(PATH)
check("same texture: no colour call from us", playerHealth.colorCalls, colorCalls + 1)
playerHealth:SetStatusBarColor(1, 1, 1)
check("a different colour is put back (one pass, no loop)", playerHealth.colorCalls - colorCalls, 3)

-- Blizzard calls the texture itself: ours comes back
playerHealth.fill:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health")
check("an atlas set on the texture: ours again", playerHealth.fill.texture, PATH)
check("an atlas set on the texture: the atlas is gone", playerHealth.fill.atlas, nil)
playerMana.fill:SetDesaturated(true)
check("desaturated by Blizzard: colour again", playerMana.fill.desaturated, false)
playerHealth.fill:SetVertexColor(0.6, 0.9, 0.3)
check("a vertex colour set on the texture: ours again", color(playerHealth), HEALTH)
local calls = playerHealth.textureCalls
playerHealth.fill:SetVertexColor(0, 156 / 255, 0)
check("nothing to do when it is ours already", playerHealth.textureCalls, calls)

-- the power type changes
token = "RAGE"
playerMana:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
playerMana:SetStatusBarColor(1, 1, 1)
check("mana bar on rage: red", color(playerMana), "1,0,0")
check("mana bar on rage: still our texture", playerMana.fill.texture, PATH)
token = secret
playerMana:SetStatusBarColor(1, 1, 1)
check("a secret power token: mana colour, nothing compared", color(playerMana), MANA)
token = "NO_SUCH_POWER"
playerMana:SetStatusBarColor(1, 1, 1)
check("an unknown power type: Blizzard has no colour for it, blue", color(playerMana), "0,0,1")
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

-- the shield's fill: white, alpha high at the top and bottom row and low in
-- the middle, the same along the bar (TGA rows run bottom to top, which the
-- profile doesn't care about)
do
    local sf = assert(io.open("src/Bo_Glam/media/Shield.tga", "rb"))
    local shead, sdata = sf:read(18), sf:read("*a")
    sf:close()
    local sw, sh = shead:byte(13) + shead:byte(14) * 256, shead:byte(15) + shead:byte(16) * 256
    check("Shield.tga: uncompressed 32 bit true colour", shead:byte(3) * 100 + shead:byte(17), 232)
    check("Shield.tga: power-of-two size", pow2(sw) and pow2(sh), true)
    local function pixel(column, row) local i = (row * sw + column) * 4 return sdata:byte(i + 1, i + 4) end
    local b1, g1, r1, alphaEdge = pixel(3, 0)
    local _, _, _, alphaMiddle = pixel(3, math.floor(sh / 2))
    local _, _, _, alphaOtherEdge = pixel(3, sh - 1)
    check("Shield.tga: white", b1 + g1 + r1, 765)
    check("Shield.tga: nearly opaque at the edges", alphaEdge >= 0.85 * 255 and alphaOtherEdge >= 0.85 * 255, true)
    check("Shield.tga: see-through in the middle", alphaMiddle <= 0.25 * 255, true)
    -- the visible band: the middle 0.67 of the height (SHIELD_VISIBLE in the generator)
    local half = (sh - 1) / 2
    local _, _, _, alphaVisibleEdge = pixel(3, math.floor(half - 0.67 * half + 0.5))
    check("Shield.tga: opaque at the edge of the visible band", alphaVisibleEdge >= 0.85 * 255, true)
    local _, _, _, farAlpha = pixel(sw - 1, 0)
    check("Shield.tga: the same along the bar", farAlpha, alphaEdge)
end

finish()
