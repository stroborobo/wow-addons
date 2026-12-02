-- The fill of the target's health and mana bars (the player's are drawn by
-- PlayerBars.lua): our own texture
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

local TEXTURE = ns.BAR_TEXTURE
local EPSILON = 0.001

local function wanted(entry)
    if entry.kind == "health" then return ns.healthTint() end
    if entry.kind == "alternate" then return ns.manaTint() end -- the druid's mana bar beside the power bar
    return ns.powerColor(entry.unit)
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

-- Our own calls trigger the hooks below; they must not start over.
local applying = false

local function apply(entry)
    if applying then return end
    applying = true
    local ok, err = pcall(function()
        local bar, color = entry.bar, wanted(entry)
        local texture = bar:GetStatusBarTexture()
        if isOurs(texture, color) then return end
        bar:SetStatusBarTexture(TEXTURE)
        bar:SetStatusBarColor(color[1], color[2], color[3])
        texture = bar:GetStatusBarTexture()
        texture:SetDesaturated(false)
        checkLoaded(texture)
    end)
    applying = false
    if not ok then ns.report("unit bars", err) end
end

-- Calls on the texture itself: Blizzard sets an atlas on the target's health
-- texture directly, and desaturates mana textures of a dead player.
local TEXTURE_CALLS = { "SetAtlas", "SetTexture", "SetDesaturated", "SetVertexColor" }

-- A changed power type (shapeshift, vehicle) makes Blizzard set its own art
-- and colour on the mana bar; the hooks then put ours for the new type in
-- their place.
local hooked = setmetatable({}, { __mode = "k" }) -- bars we hooked
local entries = {} -- and their entries, to tint again when the tint is tuned
ns.onTune(function() for _, entry in ipairs(entries) do apply(entry) end end)

-- Our texture and tint on a bar, and put back whenever Blizzard changes it.
function ns.restyleBar(entry)
    apply(entry)
    if hooked[entry.bar] then return end
    hooked[entry.bar] = true
    entries[#entries + 1] = entry
    local function again() apply(entry) end
    hooksecurefunc(entry.bar, "SetStatusBarTexture", again)
    hooksecurefunc(entry.bar, "SetStatusBarColor", again)
    local texture = entry.bar:GetStatusBarTexture()
    for _, call in ipairs(TEXTURE_CALLS) do
        -- not every client has every call
        if texture and texture[call] then hooksecurefunc(texture, call, again) end
    end
end

local function build()
    for _, entry in ipairs(ns.unitBars()) do ns.restyleBar(entry) end
end

ns.atLogin(build)
