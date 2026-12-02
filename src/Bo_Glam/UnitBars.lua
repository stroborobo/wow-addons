-- The fill of the player and target health and mana bars: our own texture
-- (media/Bar.tga, drawn by tools/make-bar-texture.py: grayscale, light on the
-- left and dark on the right) tinted with a saturated colour, in the spirit of the TBC
-- bars. Health is green; power bars take Blizzard's colour for their type.
-- Blizzard sets texture and colour again whenever health, power type or
-- frame change, so both are put back right after each of those calls (hooks,
-- no keys written into Blizzard's tables), but only when they differ from
-- ours. No values are read: only the unit's power type, which is plain text.
local _, ns = ...

local TEXTURE = "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga"
local HEALTH = { 0, 1, 0 } -- TBC green; the texture is dark enough for white numbers
local FALLBACK_POWER = { 0, 0, 1 }
local EPSILON = 0.001

-- The colour of the unit's power type, as Blizzard has it (PowerBarColor).
local function powerColor(unit)
    local ok, _, token = pcall(UnitPowerType, unit)
    local info = ok and type(token) == "string" and not BoCore.isSecret(token)
        and PowerBarColor and PowerBarColor[token]
    if info and type(info.r) == "number" then return { info.r, info.g, info.b } end
    return FALLBACK_POWER
end

local function wanted(entry)
    return entry.kind == "health" and HEALTH or powerColor(entry.unit)
end

local function plain(value) return value ~= nil and not BoCore.isSecret(value) end

-- Already ours? Only plain values are compared; anything else counts as
-- different, so it is set again.
local function isOurs(bar, color)
    local texture = bar:GetStatusBarTexture()
    local path = texture and texture:GetTexture()
    if not (plain(path) and type(path) == "string" and path:lower() == TEXTURE:lower()) then return false end
    local r, g, b = bar:GetStatusBarColor()
    if not (plain(r) and plain(g) and plain(b)) then return false end
    return math.abs(r - color[1]) < EPSILON and math.abs(g - color[2]) < EPSILON and math.abs(b - color[3]) < EPSILON
end

local reported = false
local function checkLoaded(bar)
    local path = bar:GetStatusBarTexture():GetTexture()
    local empty = path == nil or (not BoCore.isSecret(path) and path == "")
    if empty and not reported then
        reported = true
        ns.report("unit bars", "the bar texture " .. TEXTURE .. " did not load")
    end
end

-- Our own texture and colour calls trigger the hooks below; they must not
-- start over.
local applying = false

local function apply(entry)
    if applying then return end
    applying = true
    local ok, err = pcall(function()
        local bar, color = entry.bar, wanted(entry)
        if isOurs(bar, color) then return end
        bar:SetStatusBarTexture(TEXTURE)
        bar:SetStatusBarColor(color[1], color[2], color[3])
        checkLoaded(bar)
    end)
    applying = false
    if not ok then ns.report("unit bars", err) end
end

-- A changed power type (shapeshift, vehicle) makes Blizzard set its own art
-- and colour on the mana bar; the hooks then put ours for the new type in
-- their place.
local function build()
    for _, entry in ipairs(ns.unitBars()) do
        apply(entry)
        local function again() apply(entry) end
        hooksecurefunc(entry.bar, "SetStatusBarTexture", again)
        hooksecurefunc(entry.bar, "SetStatusBarColor", again)
    end
end

ns.atLogin(build)
