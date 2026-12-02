-- The fill of the player and target health and mana bars: our own texture
-- (media/Bar.tga, drawn by tools/make-bar-texture.py: grayscale, light on the
-- left and dark on the right) tinted with a saturated colour, in the spirit
-- of the TBC bars. Health is green, mana a light blue, other power bars
-- take Blizzard's colour for their type.
-- Blizzard sets texture and colour again whenever health, power type or
-- frame change, so both are put back right after each of those calls (hooks,
-- no keys written into Blizzard's tables), but only when they differ from
-- ours. Blizzard also calls the texture itself (SetAtlas, SetDesaturated,
-- ...), which passes no hook of the bar, so the texture is hooked too. No
-- values are read: only the unit's power type, which is plain text.
local _, ns = ...

local TEXTURE = "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga"
local HEALTH = { 0, 1, 0 } -- TBC green; the texture is dark enough for white numbers
-- Blizzard's mana blue (0, 0, 1) is too dark on our ramp; the TBC bars were
-- this lighter blue (the ramp tops out at gray 156, so blue reaches 156).
local MANA = { 0.1, 0.8, 1 }
local FALLBACK_POWER = { 0, 0, 1 }
local EPSILON = 0.001

-- The colour of the unit's power type: ours for mana, Blizzard's
-- (PowerBarColor) for the others.
local function powerColor(unit)
    local ok, _, token = pcall(UnitPowerType, unit)
    if not (ok and type(token) == "string" and not BoCore.isSecret(token)) then return MANA end
    if token == "MANA" then return MANA end
    local info = PowerBarColor and PowerBarColor[token]
    if info and type(info.r) == "number" then return { info.r, info.g, info.b } end
    return FALLBACK_POWER
end

local function wanted(entry)
    return entry.kind == "health" and HEALTH or powerColor(entry.unit)
end

local function plain(value) return value ~= nil and not BoCore.isSecret(value) end

-- Already ours? The texture is our file, no atlas, not desaturated, tinted as
-- wanted. Only plain values are compared; anything else counts as
-- different, so it is set again.
local function isOurs(texture, color)
    local path = texture:GetTexture()
    if not (plain(path) and type(path) == "string" and path:lower() == TEXTURE:lower()) then return false end
    local atlas = texture:GetAtlas()
    if atlas ~= nil and not (plain(atlas) and atlas == "") then return false end
    if texture:IsDesaturated() ~= false then return false end
    local r, g, b = texture:GetVertexColor()
    if not (plain(r) and plain(g) and plain(b)) then return false end
    return math.abs(r - color[1]) < EPSILON and math.abs(g - color[2]) < EPSILON and math.abs(b - color[3]) < EPSILON
end

local reported = false
local function checkLoaded(texture)
    local path = texture:GetTexture()
    local empty = path == nil or (not BoCore.isSecret(path) and path == "")
    if empty and not reported then
        reported = true
        ns.report("unit bars", "the bar texture " .. TEXTURE .. " did not load")
    end
end

-- What this file did, for the probe "unit bars" (Bo_Probe): plain counters
-- and the last error, nothing else.
BoGlamUnitBars = { built = false, hooked = 0, applied = 0, already = 0, errors = 0, calls = {} }
local state = BoGlamUnitBars

-- Our own calls trigger the hooks below; they must not start over.
local applying = false

local function apply(entry)
    if applying then return end
    applying = true
    local ok, err = pcall(function()
        local bar, color = entry.bar, wanted(entry)
        local texture = bar:GetStatusBarTexture()
        if isOurs(texture, color) then
            state.already = state.already + 1
            return
        end
        state.applied = state.applied + 1
        bar:SetStatusBarTexture(TEXTURE)
        bar:SetStatusBarColor(color[1], color[2], color[3])
        texture = bar:GetStatusBarTexture()
        texture:SetDesaturated(false)
        checkLoaded(texture)
    end)
    applying = false
    if not ok then
        state.errors = state.errors + 1
        state.lastError = tostring(err)
        ns.report("unit bars", err)
    end
end

-- Calls on the texture itself: Blizzard sets an atlas on the target's health
-- texture directly, and desaturates mana textures of a dead player.
local TEXTURE_CALLS = { "SetAtlas", "SetTexture", "SetDesaturated", "SetVertexColor" }

-- A changed power type (shapeshift, vehicle) makes Blizzard set its own art
-- and colour on the mana bar; the hooks then put ours for the new type in
-- their place.
local function build()
    state.built = true
    for _, entry in ipairs(ns.unitBars()) do
        apply(entry)
        local key = entry.unit .. "." .. entry.kind
        local function hooked(call)
            state.hooked = state.hooked + 1
            return function()
                state.calls[key .. ":" .. call] = (state.calls[key .. ":" .. call] or 0) + 1
                apply(entry)
            end
        end
        hooksecurefunc(entry.bar, "SetStatusBarTexture", hooked("SetStatusBarTexture"))
        hooksecurefunc(entry.bar, "SetStatusBarColor", hooked("SetStatusBarColor"))
        local texture = entry.bar:GetStatusBarTexture()
        for _, call in ipairs(TEXTURE_CALLS) do
            -- not every client has every call
            if texture and texture[call] then hooksecurefunc(texture, call, hooked("texture." .. call)) end
        end
    end
end

ns.atLogin(build)
