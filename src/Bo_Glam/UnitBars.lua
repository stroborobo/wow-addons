-- The fill of the player and target health and mana bars, made to look like
-- Retail and TBC: a saturated, textured colour instead of Forever's flat
-- one, and on the health bar a horizontal gradient, lighter on the left and
-- darker on the right, so the number on the right stands out on the dark end.
-- The bar art is Retail's status bar atlases, picked per power type for the
-- mana bar. Blizzard sets texture and colour again whenever health, power
-- type or frame change, so both are applied again right after each of those
-- calls (hooks, no keys written into Blizzard's tables). No values are read:
-- only the unit's power type, which is plain text.
local _, ns = ...

-- Texture colour is multiplied with the atlas art, which is already coloured:
-- white keeps it, the right end of the health bar darkens it.
local LEFT, RIGHT = { 1, 1, 1 }, { 0.55, 0.62, 0.55 }
-- The same look on a plain texture, if the client lacks the atlases: a
-- saturated colour, darker to the right on the health bar.
local PLAIN = "Interface\\Buttons\\WHITE8X8"
local PLAIN_HEALTH = { { 0.35, 0.85, 0.25 }, { 0.1, 0.5, 0.15 } }
local PLAIN_MANA = { 0.1, 0.25, 0.9 }

-- Blizzard's atlas names: UI-HUD-UnitFrame-<Player|Target>-PortraitOn-Bar-<part>
local PARTS = { MANA = "Mana", ENERGY = "Energy", RAGE = "Rage", FOCUS = "Focus", RUNIC_POWER = "RunicPower" }
local FRAMES = { player = "Player", target = "Target" }

local function atlasName(entry)
    local part = "Health"
    if entry.kind == "mana" then
        local ok, _, token = pcall(UnitPowerType, entry.unit)
        part = ok and type(token) == "string" and not BoCore.isSecret(token) and PARTS[token] or "Mana"
    end
    return "UI-HUD-UnitFrame-" .. FRAMES[entry.unit] .. "-PortraitOn-Bar-" .. part
end

local function atlasKnown(name)
    return type(C_Texture) == "table" and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(name) ~= nil
end

local reported = false
local function missing(name)
    if reported then return end
    reported = true
    ns.report("unit bars", "this client lacks the atlas " .. name .. "; plain colours instead")
end

local function gradient(texture, from, to)
    texture:SetGradient("HORIZONTAL", CreateColor(from[1], from[2], from[3], 1), CreateColor(to[1], to[2], to[3], 1))
end

-- Our own texture and colour calls trigger the hooks below; they must not
-- start over.
local applying = false

local function apply(entry)
    if applying then return end
    applying = true
    local ok, err = pcall(function()
        local bar, name = entry.bar, atlasName(entry)
        local health = entry.kind == "health"
        if atlasKnown(name) then
            bar:SetStatusBarTexture(name)
            bar:SetStatusBarColor(1, 1, 1)
            if health then gradient(bar:GetStatusBarTexture(), LEFT, RIGHT) end
        else
            missing(name)
            bar:SetStatusBarTexture(PLAIN)
            if health then
                gradient(bar:GetStatusBarTexture(), PLAIN_HEALTH[1], PLAIN_HEALTH[2])
            else
                bar:SetStatusBarColor(unpack(PLAIN_MANA))
            end
        end
    end)
    applying = false
    if not ok then ns.report("unit bars", err) end
end

-- A changed power type (shapeshift, vehicle) makes Blizzard set its own art
-- on the mana bar; the hook on SetStatusBarTexture then puts ours for the new
-- type in its place.
local function build()
    for _, entry in ipairs(ns.unitBars()) do
        apply(entry)
        local function again() apply(entry) end
        hooksecurefunc(entry.bar, "SetStatusBarTexture", again)
        hooksecurefunc(entry.bar, "SetStatusBarColor", again)
    end
end

ns.atLogin(build)
