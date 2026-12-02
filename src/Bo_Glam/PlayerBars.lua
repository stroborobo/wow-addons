-- The health and power bars of the PlayerFrame, drawn by Glam instead of
-- patched on Blizzard's. Our own status bars sit exactly over Blizzard's
-- (same rect, same masks, so the corners match) and fill with our texture;
-- Blizzard's fills and everything that belongs to them are made invisible with
-- SetAlpha(0), never hidden (no taint) and never replaced. Portrait, name,
-- frame art, clicks and menus stay Blizzard's: our frames take no mouse, so
-- clicks reach the secure frame below.
--
-- Health, absorbs and power are secret values in Forever: never compared,
-- computed with or concatenated here, only handed to the bars
-- (SetMinMaxValues, SetValue) and to the numbers (SetText, SetFormattedText,
-- AbbreviateLargeNumbers), which accept them. The percentage comes from the
-- percent functions (UnitHealthPercent, UnitPowerPercent), which return a
-- secret 0..100 for exactly this.
--
-- The shield is a bar over the health bar that fills from its right end
-- leftwards, so its size shows while health is full (Blizzard's own absorb
-- bar only fills past the health).
local _, ns = ...

local UNIT = "player"
local SHIELD_FILL = "Interface\\AddOns\\Bo_Glam\\media\\Shield.tga"
local SHIELD_TINT = { 0.7, 0.85, 1 }
local OVERLAY = "Interface\\RaidFrame\\Shield-Overlay" -- Blizzard's tiled pattern (raid frames, nameplates)
local PLAIN = "Interface\\Buttons\\WHITE8X8"
-- The health bar is 20 px tall and its container's mask leaves about two
-- thirds of that visible, centred (measured in the game); the shield is as
-- tall as that band, which is what Shield.tga is drawn for.
local SHIELD_INSET = 3
local FONT_SIZE = 12
local TEXT_MARGIN = 2 -- Blizzard anchors its numbers 2 px in from the sides

-- Does the client know this file? A client without the lookup can't tell;
-- then Blizzard's own files are trusted.
local function hasFile(path)
    if type(GetFileIDFromPath) ~= "function" then return true end
    local ok, id = pcall(GetFileIDFromPath, path)
    return not ok or (type(id) == "number" and id > 0)
end

local function plain(value) return value ~= nil and not BoCore.isSecret(value) end

-- Runs fn; the first failure goes to ns.report, later ones don't, so a
-- broken update doesn't flood chat on every health event.
local function guarded(what, fn)
    local failed = false
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok and not failed then
            failed = true
            ns.report(what, err)
        end
    end
end

-- A status bar over `rect`, filled with `path` tinted `tint`. Our file that
-- doesn't load gives a plain fill in the same tint, and says so.
local function newBar(name, parent, rect, level, path, tint, mask)
    local bar = CreateFrame("StatusBar", name, parent)
    bar:SetAllPoints(rect)
    bar:SetFrameLevel(level)
    bar:EnableMouse(false)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:SetStatusBarTexture(path)
    bar:SetStatusBarColor(tint[1], tint[2], tint[3])
    local loaded = bar:GetStatusBarTexture():GetTexture()
    if loaded == nil or (plain(loaded) and loaded == "") then
        ns.report("player bars", path .. " did not load, plain fill instead")
        bar:SetStatusBarTexture(PLAIN)
        bar:SetStatusBarColor(tint[1], tint[2], tint[3])
    end
    -- the texture object is the same after SetStatusBarTexture, so the mask stays
    if mask then bar:GetStatusBarTexture():AddMaskTexture(mask) end
    return bar
end

-- Left and right number of a bar, white, our font, above everything else of
-- ours on the bar.
local function newNumbers(parent, rect, level)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints(rect)
    frame:SetFrameLevel(level)
    frame:EnableMouse(false)
    local function text(point, x)
        local fs = frame:CreateFontString(nil, "OVERLAY")
        ns.styleFont(fs, FONT_SIZE, { shadow = false, outline = "OUTLINE" })
        fs:SetTextColor(1, 1, 1)
        fs:SetPoint(point, frame, point, x, 0)
        return fs
    end
    return { left = text("LEFT", TEXT_MARGIN), right = text("RIGHT", -TEXT_MARGIN) }
end

-- Blizzard's own fill of a bar and what hangs on it. SetAlpha(0) is
-- never reset by Blizzard (it only calls Show, Hide, SetValue, SetText and
-- the like); a child frame or region is as invisible as its parent.
local function invisible(object)
    if object and object.SetAlpha then object:SetAlpha(0) end
end

-- The shortened current value: 1.2M, 85K. AbbreviateLargeNumbers accepts
-- secret values and returns a string that is secret too.
local function short(value)
    if AbbreviateLargeNumbers then return AbbreviateLargeNumbers(value) end
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(value) end
    return value
end

-- The percentage as a number the text accepts, or nil when this client can't
-- give one. Only a plain computation is allowed as a fallback.
local function percentOf(secretPercent, value, max)
    if secretPercent ~= nil then return secretPercent end
    if plain(value) and plain(max) and max > 0 then return value / max * 100 end
end

local function healthPercent()
    if UnitHealthPercent and CurveConstants and CurveConstants.ScaleTo100 then
        return UnitHealthPercent(UNIT, true, CurveConstants.ScaleTo100)
    end
end

local function powerPercent(powerType)
    if UnitPowerPercent and CurveConstants and CurveConstants.ScaleTo100 then
        return UnitPowerPercent(UNIT, powerType, false, CurveConstants.ScaleTo100)
    end
end

local function setPercent(text, percent)
    if percent == nil then
        text:SetText("")
    else
        text:SetFormattedText("%.0f%%", percent)
    end
end

-- The unit's power type: its number for the API calls and whether it is mana,
-- which gets a percentage like Blizzard shows it (the other types show their
-- value only). Both plain.
local function powerKind()
    local ok, powerType, token = pcall(UnitPowerType, UNIT)
    if not (ok and plain(powerType) and type(powerType) == "number") then return 0, true end
    return powerType, not (plain(token) and token ~= "MANA")
end

local function build()
    local container = ns.healthBars()
    local main = PlayerFrame.PlayerFrameContent.PlayerFrameContentMain
    local manaArea = main and main.ManaBarArea
    local healthRect = container and container.HealthBar
    local manaRect = manaArea and manaArea.ManaBar
    if not (healthRect and manaRect) then
        ns.report("player bars", "no Blizzard health or power bar found, not built")
        return
    end
    local level = healthRect:GetFrameLevel()

    -- health, shield and numbers
    local health = newBar("BoGlamHealth", container, healthRect, level + 3, ns.BAR_TEXTURE, ns.HEALTH_TINT, container.HealthBarMask)
    local shield = newBar("BoGlamShield", container, healthRect, level + 4, SHIELD_FILL, SHIELD_TINT, container.HealthBarMask)
    shield:ClearAllPoints()
    shield:SetPoint("TOPLEFT", healthRect, "TOPLEFT", 0, -SHIELD_INSET)
    shield:SetPoint("BOTTOMRIGHT", healthRect, "BOTTOMRIGHT", 0, SHIELD_INSET)
    shield:SetReverseFill(true)
    if hasFile(OVERLAY) then
        local overlay = shield:CreateTexture(nil, "ARTWORK", nil, 1)
        overlay:SetAllPoints(shield:GetStatusBarTexture())
        overlay:SetTexture(OVERLAY, true, true) -- tiled both ways, as Blizzard's
        if container.HealthBarMask then overlay:AddMaskTexture(container.HealthBarMask) end
    end
    local healthNumbers = newNumbers(container, healthRect, level + 5)

    -- power and numbers
    local powerTint = ns.powerColor(UNIT)
    local power = newBar("BoGlamPower", manaArea, manaRect, manaRect:GetFrameLevel() + 3, ns.BAR_TEXTURE, powerTint, manaRect.ManaBarMask)
    local powerNumbers = newNumbers(manaArea, manaRect, manaRect:GetFrameLevel() + 4)

    -- Blizzard's side: the fills, the absorb and heal-prediction children
    -- of the health bar (TotalAbsorbBar, OverAbsorbGlow, ...), the numbers
    -- (font strings of the container) and the power bar with its text.
    invisible(healthRect)
    for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do invisible(healthRect[key]) end
    invisible(manaRect)

    local updateHealth = guarded("player health bar", function()
        health:SetMinMaxValues(0, UnitHealthMax(UNIT))
        health:SetValue(UnitHealth(UNIT))
    end)
    local updateShield = guarded("player shield bar", function()
        shield:SetMinMaxValues(0, UnitHealthMax(UNIT))
        shield:SetValue(UnitGetTotalAbsorbs(UNIT))
    end)
    local updateHealthNumbers = guarded("player health numbers", function()
        setPercent(healthNumbers.left, healthPercent() or percentOf(nil, UnitHealth(UNIT), UnitHealthMax(UNIT)))
        healthNumbers.right:SetText(short(UnitHealth(UNIT)))
    end)
    local updatePower = guarded("player power bar", function()
        local powerType = powerKind()
        power:SetMinMaxValues(0, UnitPowerMax(UNIT, powerType))
        power:SetValue(UnitPower(UNIT, powerType))
    end)
    local updatePowerNumbers = guarded("player power numbers", function()
        local powerType, isMana = powerKind()
        if isMana then
            setPercent(powerNumbers.left, powerPercent(powerType) or percentOf(nil, UnitPower(UNIT, powerType), UnitPowerMax(UNIT, powerType)))
        else
            powerNumbers.left:SetText("")
        end
        powerNumbers.right:SetText(short(UnitPower(UNIT, powerType)))
    end)
    -- a new power type (shapeshift, vehicle) brings its own colour
    local updatePowerColor = guarded("player power colour", function()
        local color = ns.powerColor(UNIT)
        power:SetStatusBarColor(color[1], color[2], color[3])
    end)
    -- Blizzard shows and hides its power bar (no power, vehicle): ours follows.
    local followPower = guarded("player power bar visibility", function()
        power:SetShown(manaRect:IsShown())
        powerNumbers.left:SetShown(manaRect:IsShown())
    end)

    local function allHealth()
        updateHealth(); updateShield(); updateHealthNumbers()
    end
    local function allPower()
        updatePowerColor(); updatePower(); updatePowerNumbers(); followPower()
    end

    local handlers = {
        UNIT_HEALTH = allHealth,
        UNIT_MAXHEALTH = allHealth,
        UNIT_ABSORB_AMOUNT_CHANGED = updateShield,
        UNIT_POWER_FREQUENT = function() updatePower(); updatePowerNumbers() end,
        UNIT_MAXPOWER = function() updatePower(); updatePowerNumbers() end,
        UNIT_DISPLAYPOWER = allPower,
        PLAYER_ENTERING_WORLD = function() allHealth(); allPower() end,
    }
    local events = CreateFrame("Frame", nil, container)
    for event in pairs(handlers) do
        if event == "PLAYER_ENTERING_WORLD" then
            events:RegisterEvent(event)
        else
            events:RegisterUnitEvent(event, UNIT)
        end
    end
    events:SetScript("OnEvent", function(_, event) handlers[event]() end)
    manaRect:HookScript("OnShow", followPower)
    manaRect:HookScript("OnHide", followPower)
    allHealth()
    allPower()
end

ns.atLogin(build)
