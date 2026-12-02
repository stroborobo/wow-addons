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
-- What Blizzard's PlayerFrame shows on these bars, mirrored without ever
-- looking at a secret value (see build): incoming heals (mine, others')
-- after the health fill, heal absorbs over its end, the shield after those
-- while it fits and at the right end of the bar (filling leftwards) once it
-- doesn't, the power cost of the spell being cast, the numbers per the
-- status text settings, and the vehicle's bars while the frame shows it.
local _, ns = ...

-- The unit the PlayerFrame shows: "vehicle" while Blizzard has swapped to
-- the vehicle art, else the player. (PlayerFrame.unit is a plain string.)
local function unit()
    return PlayerFrame.unit == "vehicle" and "vehicle" or "player"
end
local HEAL_TINT = { 0, 0.827, 0.765 }        -- Blizzard's HEALTHBAR_MY_HEAL_PREDICTION_COLOR
local OTHER_HEAL_TINT = { 0, 0.631, 0.557 }  -- ... OTHER_HEAL_PREDICTION_COLOR
local HEAL_ABSORB_TINT = { 0.6, 0, 0.1 }     -- ... HEAL_ABSORB_COLOR
local COST_TINT = { 0.2, 0.4, 1 }            -- MANAPREDICTIONBLUE
-- Blizzard's own colour when the client defines it (CreateColor objects).
local function tintOf(name, fallback)
    local ok, r, g, b = pcall(function() local c = _G[name]; if c then return c:GetRGB() end end)
    if ok and type(r) == "number" and not BoCore.isSecret(r) then return { r, g, b } end
    return fallback
end
local SHIELD_FILL = "Interface\\AddOns\\Bo_Glam\\media\\Shield.tga"
local SHIELD_TINT = { 0.7, 0.85, 1 }
-- The look that can be tuned live (Tuning.lua); the defaults are the values
-- above, Blizzard's own colours where it defines them.
local function registerDefaults()
    local cost = tintOf("MANAPREDICTIONBLUE", COST_TINT)
    for i, channel in ipairs({ "R", "G", "B" }) do
        ns.tuneDefault("cost" .. channel, cost[i])
        ns.tuneDefault("shield" .. channel, SHIELD_TINT[i])
    end
    ns.tuneDefault("costA", 1)
    ns.tuneDefault("shieldAlpha", 1)
    ns.tuneDefault("healAlpha", 1)
    ns.tuneDefault("otherHealAlpha", 1)
    ns.tuneDefault("healAbsorbAlpha", 1)
end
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

-- Each file that doesn't load is said once, however many bars use it.
local reportedFiles = {}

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
        if not reportedFiles[path] then
            reportedFiles[path] = true
            ns.report("player bars", path .. " did not load, plain fill instead")
        end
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
    local centre = text("CENTER", 0)
    return { left = text("LEFT", TEXT_MARGIN), right = text("RIGHT", -TEXT_MARGIN), centre = centre }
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

local function healthPercent(u)
    if UnitHealthPercent and CurveConstants and CurveConstants.ScaleTo100 then
        return UnitHealthPercent(u, true, CurveConstants.ScaleTo100)
    end
end

local function powerPercent(u, powerType)
    if UnitPowerPercent and CurveConstants and CurveConstants.ScaleTo100 then
        return UnitPowerPercent(u, powerType, false, CurveConstants.ScaleTo100)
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
local function powerKind(u)
    local ok, powerType, token = pcall(UnitPowerType, u)
    if not (ok and plain(powerType) and type(powerType) == "number") then return 0, true end
    return powerType, not (plain(token) and token ~= "MANA")
end

-- The numbers like Blizzard's TextStatusBar shows them: only while the
-- "statusText" setting is on or the mouse is over the bar, and as the
-- "statusTextDisplay" setting says: NUMERIC (and NONE) "current / max" in the
-- middle, PERCENT the percentage in the middle, BOTH the percentage on the
-- left (mana only) and the current value on the right.
local function cvar(name)
    local ok, value = pcall(GetCVar, name)
    if ok and plain(value) then return value end
end

local function writeNumbers(numbers, shown, parts)
    numbers.left:SetText("")
    numbers.centre:SetText("")
    numbers.right:SetText("")
    if not shown then return end
    local mode = cvar("statusTextDisplay")
    if mode == "PERCENT" then
        setPercent(numbers.centre, parts.percent)
    elseif mode == "BOTH" then
        if parts.withPercent then setPercent(numbers.left, parts.percent) end
        numbers.right:SetText(short(parts.current))
    else
        numbers.centre:SetFormattedText("%s / %s", short(parts.current), short(parts.max))
    end
end

-- The calculator that tells how much of the incoming heals, heal absorbs and
-- shield fits where. Blizzard's clamping: heals up to the maximum health,
-- the shield into the health that is still missing after the heals, heal
-- absorbs reduced by incoming heals and up to the current health. A client
-- without the calculator keeps the shield at the right end only, said once
-- in chat.
local function predictionCalculator(frame)
    local missing = not (CreateUnitHealPredictionCalculator and UnitGetDetailedHealPrediction
        and Enum and Enum.UnitDamageAbsorbClampMode and frame.SetAlphaFromBoolean)
    if missing then
        ns.report("player shield bar", "this client lacks the heal prediction calculator, the shield stays at the right end")
        return nil
    end
    local calculator = CreateUnitHealPredictionCalculator()
    calculator:SetDamageAbsorbClampMode(Enum.UnitDamageAbsorbClampMode.MissingHealth)
    if Enum.UnitIncomingHealClampMode and calculator.SetIncomingHealClampMode then
        calculator:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MissingHealth)
        calculator:SetIncomingHealOverflowPercent(1.0)
    end
    if Enum.UnitHealAbsorbMode and calculator.SetHealAbsorbMode then
        calculator:SetHealAbsorbMode(Enum.UnitHealAbsorbMode.ReducedByIncomingHeals)
        calculator:SetHealAbsorbClampMode(Enum.UnitHealAbsorbClampMode.CurrentHealth)
    end
    return calculator
end

-- A bar the size of `rect` for a segment of `value / max` of its width: it
-- fills from its left edge, or from its right edge when `leftwards`. The
-- caller anchors it to the texture it follows.
local function segment(name, parent, rect, level, tint, mask, leftwards)
    local bar = newBar(name, parent, rect, level, ns.BAR_TEXTURE, tint, mask)
    bar:ClearAllPoints()
    bar:SetSize(rect:GetWidth(), rect:GetHeight())
    bar:SetReverseFill(leftwards or false)
    return bar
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
    registerDefaults()
    local level = healthRect:GetFrameLevel()
    local mask = container.HealthBarMask

    -- health; incoming heals (mine, others') after its fill; heal absorbs
    -- over its end
    local health = newBar("BoGlamHealth", container, healthRect, level + 3, ns.BAR_TEXTURE, ns.healthTint(), mask)
    local myHeal = segment("BoGlamMyHeal", container, healthRect, level + 3, tintOf("HEALTHBAR_MY_HEAL_PREDICTION_COLOR", HEAL_TINT), mask)
    myHeal:SetPoint("LEFT", health:GetStatusBarTexture(), "RIGHT", 0, 0)
    local otherHeal = segment("BoGlamOtherHeal", container, healthRect, level + 3, tintOf("HEALTHBAR_OTHER_HEAL_PREDICTION_COLOR", OTHER_HEAL_TINT), mask)
    otherHeal:SetPoint("LEFT", myHeal:GetStatusBarTexture(), "RIGHT", 0, 0)
    local healAbsorb = segment("BoGlamHealAbsorb", container, healthRect, level + 4, tintOf("HEALTHBAR_HEAL_ABSORB_COLOR", HEAL_ABSORB_TINT), mask, true)
    healAbsorb:SetPoint("RIGHT", health:GetStatusBarTexture(), "RIGHT", 0, 0)

    -- Two shield bars in a holder that clips them to the visible band. While
    -- the shield fits into the missing health ("after") it starts at the end
    -- of the incoming heals; once it doesn't, it sits at the right end of the
    -- bar and fills leftwards ("right"), so a full bar still shows its size.
    -- Which one shows is the secret "clamped" flag of the heal prediction
    -- calculator, applied as alpha without any comparison.
    local holder = CreateFrame("Frame", "BoGlamShieldClip", container)
    holder:SetPoint("TOPLEFT", healthRect, "TOPLEFT", 0, -SHIELD_INSET)
    holder:SetPoint("BOTTOMRIGHT", healthRect, "BOTTOMRIGHT", 0, SHIELD_INSET)
    holder:SetFrameLevel(level + 5)
    holder:SetClipsChildren(true)
    holder:EnableMouse(false)
    local function newShield(name)
        local bar = newBar(name, holder, holder, level + 6, SHIELD_FILL, ns.rgb("shield"), mask)
        if hasFile(OVERLAY) then
            local overlay = bar:CreateTexture(nil, "ARTWORK", nil, 1)
            overlay:SetAllPoints(bar:GetStatusBarTexture())
            overlay:SetTexture(OVERLAY, true, true) -- tiled both ways, as Blizzard's
            if mask then overlay:AddMaskTexture(mask) end
        end
        return bar
    end
    local shield = newShield("BoGlamShield")
    shield:SetReverseFill(true)
    local after = newShield("BoGlamShieldAfter")
    after:ClearAllPoints()
    after:SetPoint("LEFT", otherHeal:GetStatusBarTexture(), "RIGHT", 0, 0)
    local calculator = predictionCalculator(holder)
    local healthNumbers = newNumbers(container, healthRect, level + 7)

    -- power, the cost of the spell being cast over its end, and numbers
    local powerTint = ns.powerColor(unit())
    local power = newBar("BoGlamPower", manaArea, manaRect, manaRect:GetFrameLevel() + 3, ns.BAR_TEXTURE, powerTint, manaRect.ManaBarMask)
    local cost = segment("BoGlamPowerCost", manaArea, manaRect, manaRect:GetFrameLevel() + 4, ns.rgb("cost"), manaRect.ManaBarMask, true)
    cost:SetPoint("RIGHT", power:GetStatusBarTexture(), "RIGHT", 0, 0)
    local powerNumbers = newNumbers(manaArea, manaRect, manaRect:GetFrameLevel() + 5)

    -- Blizzard's side: the fills, the absorb and heal-prediction children
    -- of the health bar (TotalAbsorbBar, MyHealPredictionBar, HealAbsorbBar,
    -- OverAbsorbGlow, ...), the numbers (font strings of the container) and
    -- the power bar with its text, cost prediction, feedback and full-power
    -- flash. The container stays: the frame art, the animated health loss
    -- (a sibling of the health bar that Blizzard fills as before) and the
    -- max-health loss.
    invisible(healthRect)
    for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do invisible(healthRect[key]) end
    invisible(manaRect)

    -- Is the mouse over Blizzard's bar? Its hover shows the numbers.
    local hover = { health = false, power = false }

    local updateHealth = guarded("player health bar", function()
        local u = unit()
        health:SetMinMaxValues(0, UnitHealthMax(u))
        health:SetValue(UnitHealth(u))
    end)
    local updatePrediction = guarded("player shield bar", function()
        local u = unit()
        local max = UnitHealthMax(u)
        shield:SetMinMaxValues(0, max)
        shield:SetValue(UnitGetTotalAbsorbs(u))
        if not calculator then return shield:SetAlpha(ns.tune("shieldAlpha")) end
        local width, height = healthRect:GetWidth(), healthRect:GetHeight()
        UnitGetDetailedHealPrediction(u, "player", calculator)
        -- incoming heals: after the health fill, mine then the others'
        local _, mine, others = calculator:GetIncomingHeals()
        for _, bar in ipairs({ myHeal, otherHeal }) do
            bar:SetSize(width, height)
            bar:SetMinMaxValues(0, max)
        end
        myHeal:SetValue(mine)
        otherHeal:SetValue(others)
        -- heal absorbs: over the end of the health fill, leftwards
        healAbsorb:SetSize(width, height)
        healAbsorb:SetMinMaxValues(0, max)
        healAbsorb:SetValue((calculator:GetHealAbsorbs()))
        -- the shield: as wide as the health bar, so the same scale
        after:SetSize(width, height - 2 * SHIELD_INSET)
        local amount, clamped = calculator:GetDamageAbsorbs()
        after:SetMinMaxValues(0, max)
        after:SetValue(amount)
        local alpha = ns.tune("shieldAlpha")
        after:SetAlphaFromBoolean(clamped, 0, alpha)
        shield:SetAlphaFromBoolean(clamped, alpha, 0)
    end)
    local updateHealthNumbers = guarded("player health numbers", function()
        local u = unit()
        local shown = cvar("statusText") == "1" or hover.health
        if not shown then return writeNumbers(healthNumbers, false) end
        writeNumbers(healthNumbers, true, {
            current = UnitHealth(u), max = UnitHealthMax(u), withPercent = true,
            percent = healthPercent(u) or percentOf(nil, UnitHealth(u), UnitHealthMax(u)),
        })
    end)
    local updatePower = guarded("player power bar", function()
        local u = unit()
        local powerType = powerKind(u)
        power:SetMinMaxValues(0, UnitPowerMax(u, powerType))
        power:SetValue(UnitPower(u, powerType))
    end)
    local updatePowerNumbers = guarded("player power numbers", function()
        local u = unit()
        local powerType, isMana = powerKind(u)
        local shown = cvar("statusText") == "1" or hover.power
        if not shown then return writeNumbers(powerNumbers, false) end
        local current, max = UnitPower(u, powerType), UnitPowerMax(u, powerType)
        writeNumbers(powerNumbers, true, {
            current = current, max = max, withPercent = isMana,
            percent = powerPercent(u, powerType) or percentOf(nil, current, max),
        })
    end)
    -- The power cost of the spell being cast, over the end of the power
    -- fill (Blizzard takes it off the fill and shows it in its own colour:
    -- the same picture). The cost is only looked up for a spell that is
    -- plain to us; a spell that isn't counts as no cost.
    local updateCost = guarded("player power cost", function()
        local u = unit()
        local powerType = powerKind(u)
        local amount = 0
        local _, _, _, _, _, _, _, _, spellID = UnitCastingInfo(u)
        if spellID ~= nil and plain(spellID) and C_Spell and C_Spell.GetSpellPowerCost then
            for _, info in pairs(C_Spell.GetSpellPowerCost(spellID) or {}) do
                if info.type == powerType then amount = info.cost break end
            end
        end
        cost:SetSize(manaRect:GetWidth(), manaRect:GetHeight())
        cost:SetMinMaxValues(0, UnitPowerMax(u, powerType))
        cost:SetValue(amount)
    end)
    -- a new power type (shapeshift, vehicle) brings its own colour
    local updatePowerColor = guarded("player power colour", function()
        local color = ns.powerColor(unit())
        power:SetStatusBarColor(color[1], color[2], color[3])
    end)
    -- Blizzard shows and hides its power bar (no power, vehicle): ours follows.
    local followPower = guarded("player power bar visibility", function()
        local shown = manaRect:IsShown()
        power:SetShown(shown)
        cost:SetShown(shown)
        powerNumbers.left:SetShown(shown)
        powerNumbers.centre:SetShown(shown)
        powerNumbers.right:SetShown(shown)
    end)

    local function allHealth()
        updateHealth(); updatePrediction(); updateHealthNumbers()
    end
    local function allPower()
        updatePowerColor(); updatePower(); updateCost(); updatePowerNumbers(); followPower()
    end
    local function everything() allHealth(); allPower() end
    local function numbers() updateHealthNumbers(); updatePowerNumbers() end

    local handlers = {
        UNIT_HEALTH = allHealth,
        UNIT_MAXHEALTH = allHealth,
        UNIT_ABSORB_AMOUNT_CHANGED = updatePrediction,
        UNIT_HEAL_PREDICTION = updatePrediction,
        UNIT_HEAL_ABSORB_AMOUNT_CHANGED = updatePrediction,
        UNIT_POWER_FREQUENT = function() updatePower(); updatePowerNumbers() end,
        UNIT_MAXPOWER = function() updatePower(); updateCost(); updatePowerNumbers() end,
        UNIT_DISPLAYPOWER = allPower,
        UNIT_SPELLCAST_START = updateCost,
        UNIT_SPELLCAST_STOP = updateCost,
        UNIT_SPELLCAST_FAILED = updateCost,
        UNIT_SPELLCAST_SUCCEEDED = updateCost,
        -- the dead player's power bar changes type, a vehicle brings its own
        PLAYER_DEAD = allPower, PLAYER_ALIVE = allPower, PLAYER_UNGHOST = allPower,
        PLAYER_GAINS_VEHICLE_DATA = everything, PLAYER_LOSES_VEHICLE_DATA = everything,
        UNIT_ENTERED_VEHICLE = everything, UNIT_EXITED_VEHICLE = everything,
        CVAR_UPDATE = numbers,
        PLAYER_ENTERING_WORLD = everything,
    }
    local plainEvents = { PLAYER_ENTERING_WORLD = true, PLAYER_DEAD = true, PLAYER_ALIVE = true,
        PLAYER_UNGHOST = true, CVAR_UPDATE = true, UNIT_ENTERED_VEHICLE = true, UNIT_EXITED_VEHICLE = true }
    local events = CreateFrame("Frame", nil, container)
    for event in pairs(handlers) do
        if plainEvents[event] then
            events:RegisterEvent(event)
        else
            events:RegisterUnitEvent(event, "player", "vehicle")
        end
    end
    events:SetScript("OnEvent", function(_, event) handlers[event]() end)
    manaRect:HookScript("OnShow", followPower)
    manaRect:HookScript("OnHide", followPower)
    -- hover shows the numbers (Blizzard's bars take the mouse, ours don't)
    local function track(rect, key, update)
        rect:HookScript("OnEnter", function() hover[key] = true; update() end)
        rect:HookScript("OnLeave", function() hover[key] = false; update() end)
    end
    track(healthRect, "health", updateHealthNumbers)
    track(manaRect, "power", updatePowerNumbers)
    -- Blizzard swaps the frame to the vehicle and back with these; the bars
    -- follow once PlayerFrame.unit has changed.
    for _, name in ipairs({ "PlayerFrame_ToVehicleArt", "PlayerFrame_ToPlayerArt" }) do
        if _G[name] then hooksecurefunc(name, everything) end
    end
    -- The druid's alternate mana bar is Blizzard's own frame beside ours;
    -- it gets the same texture and the mana tint.
    local function styleAlternate()
        local alternate = PlayerFrame.activeAlternatePowerBar
        if alternate and ns.restyleBar then ns.restyleBar({ unit = "player", kind = "alternate", bar = alternate }) end
    end
    if _G.PlayerFrame_OnAlternatePowerBarEnabled then hooksecurefunc("PlayerFrame_OnAlternatePowerBarEnabled", styleAlternate) end
    styleAlternate()

    -- The tuned look: colours and alphas only, applied to the live bars.
    local function tintAll()
        local function color(bar, rgb, alpha) bar:SetStatusBarColor(rgb[1], rgb[2], rgb[3], alpha) end
        health:SetStatusBarColor(unpack(ns.healthTint()))
        local shieldTint = ns.rgb("shield")
        color(shield, shieldTint); color(after, shieldTint)
        for bar, alpha in pairs({ [myHeal] = "healAlpha", [otherHeal] = "otherHealAlpha", [healAbsorb] = "healAbsorbAlpha" }) do
            color(bar, bar.tint, ns.tune(alpha))
        end
        color(cost, ns.rgb("cost"), ns.tune("costA"))
        updatePowerColor()
        updatePrediction()
    end
    -- Blizzard's own colours are the heal bars' tints: kept, only the alpha is tuned.
    myHeal.tint, otherHeal.tint, healAbsorb.tint = tintOf("HEALTHBAR_MY_HEAL_PREDICTION_COLOR", HEAL_TINT),
        tintOf("HEALTHBAR_OTHER_HEAL_PREDICTION_COLOR", OTHER_HEAL_TINT), tintOf("HEALTHBAR_HEAL_ABSORB_COLOR", HEAL_ABSORB_TINT)
    ns.onTune(tintAll)
    tintAll()
    everything()
end

ns.atLogin(build)
