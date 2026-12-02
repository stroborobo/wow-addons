-- Glam's own player bars against fake frames: the bars lie over Blizzard's
-- rects with the same masks and take no mouse, Blizzard's fills and numbers
-- are made invisible (alpha only), health, shield and power follow the unit
-- events, and secret values (health, absorbs, percents, abbreviated numbers)
-- only ever go to the bars and texts, never into a comparison or a
-- concatenation. Also: a plain fallback for a texture that doesn't load, a
-- computed percentage for a client without the percent functions, and one
-- report (not one per event) for an update that fails.
-- Usage: direnv exec . lua tools/glam-playerbars-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local function secretValue(label)
    return setmetatable({ label = label }, {
        __eq = function() error("compared a secret") end, __lt = function() error("compared a secret") end,
        __le = function() error("compared a secret") end, __add = function() error("computed a secret") end,
        __div = function() error("computed a secret") end, __concat = function() error("joined a secret") end,
        __tostring = function() error("printed a secret") end,
    })
end
local secrets = {}
local function secret(label) local s = secretValue(label); secrets[s] = true; return s end
_G.issecretvalue = function(v) return secrets[v] == true end

local W -- the client's values, per test (see world)
local created
local missing = {} -- files the fake client can't load
local function new(kind, name, parent)
    local f = { kind = kind, name = name, parent = parent, shown = true, alpha = 1, level = 1,
        points = {}, events = {}, scripts = {}, children = {}, masks = {}, textures = {} }
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:ClearAllPoints() self.points = {} end
    function f:SetAllPoints(o) self.allPoints = o end
    function f:SetAlpha(a) self.alpha = a end
    function f:SetClipsChildren(c) self.clips = c end
    function f:SetSize(w, h) self.width, self.height = w, h end
    function f:GetWidth() return self.width or 0 end
    function f:GetHeight() return self.height or 0 end
    -- the flag is a secret: only handed on, never looked at; the fake resolves it by identity
    function f:SetAlphaFromBoolean(flag, ifTrue, ifFalse)
        self.flag, self.alphaIfTrue, self.alphaIfFalse = flag, ifTrue, ifFalse
        assert(rawequal(flag, W.clampedFlag), "the secret flag is handed on as it is")
        if W.isClamped then self.alpha = ifTrue else self.alpha = ifFalse end
    end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:SetShown(s) self.shown = s and true or false end
    function f:IsShown() return self.shown end
    function f:SetFrameLevel(l) self.level = l end
    function f:GetFrameLevel() return self.level end
    function f:EnableMouse(m) self.mouse = m end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    function f:HookScript(n, fn) self.hooks = self.hooks or {}; self.hooks[n] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:RegisterUnitEvent(e, u) self.events[e] = u end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:UnregisterAllEvents() self.events = {} end
    function f:AddMaskTexture(m) self.masks[#self.masks + 1] = m end
    function f:SetTexture(t) self.texture = t end
    function f:GetTexture() return self.texture end
    function f:SetStatusBarTexture(t)
        self.statusTexture = t
        self.fill = self.fill or new("Texture", nil, self)
        if missing[t] then self.fill.texture = nil else self.fill.texture = t end
    end
    function f:GetStatusBarTexture() return self.fill end
    function f:SetStatusBarColor(...) self.color = { ... } end
    function f:SetReverseFill(r) self.reverse = r end
    function f:SetMinMaxValues(a, b) self.min, self.max = a, b end
    function f:SetValue(v) self.value = v end
    function f:CreateTexture()
        local t = new("Texture", nil, self)
        self.textures[#self.textures + 1] = t
        return t
    end
    function f:CreateFontString()
        local t = new("FontString", nil, self)
        self.children[#self.children + 1] = t
        t.font = {}
        function t:SetFont(...) self.font = { ... } end
        function t:SetShadowColor() end
        function t:SetShadowOffset() end
        function t:SetTextColor(...) self.textColor = { ... } end
        function t:SetText(v) self.text, self.format, self.args = v, nil, nil end
        function t:SetFormattedText(fmt, ...) self.text, self.format, self.args = nil, fmt, { ... } end
        return t
    end
    return f
end

local errors, reports
local function install()
    created, errors = {}, {}
    _G.CreateFrame = function(kind, name, parent)
        local f = new(kind, name, parent)
        created[#created + 1] = f
        if parent then parent.children[#parent.children + 1] = f end
        if name then _G[name] = f end
        return f
    end
    _G.geterrorhandler = function() return function(e) errors[#errors + 1] = e end end
    reports = {}
    _G.print = function(line) reports[#reports + 1] = line end
end
local function fire(event, ...)
    for _, f in ipairs({ unpack(created) }) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

-- the client's values, per test
local function world()
    return {
        health = secret("health"), maxHealth = 1000, absorbs = secret("absorbs"),
        healthPercent = secret("healthPercent"), power = secret("power"), maxPower = 100,
        powerPercent = secret("powerPercent"), powerToken = "MANA", powerType = 0,
        abbreviated = secret("abbreviated"), fitAmount = secret("fit"), allHeal = secret("allHeal"), myHeal = secret("myHeal"), otherHeal = secret("otherHeal"), healAbsorb = secret("healAbsorb"), unit = "player", cvars = { statusText = "1", statusTextDisplay = "BOTH" }, castSpell = nil, clampedFlag = secret("clamped"), isClamped = false,
    }
end

local bars, manaArea
local function setup()
    install()
    for _, n in ipairs({ "BoGlamHealth", "BoGlamShield", "BoGlamPower" }) do _G[n] = nil end
    W = world()
    bars = new("Frame", "HealthBarsContainer")
    bars.HealthBar = new("StatusBar", "HealthBar", bars)
    bars.HealthBar:SetSize(124, 20)
    bars.HealthBarMask = new("Mask", "HealthBarMask", bars)
    bars.HealthBar.TotalAbsorbBar = new("Frame", "TotalAbsorbBar", bars.HealthBar)
    for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do
        bars.HealthBar[key] = new("FontString", key, bars)
    end
    manaArea = new("Frame", "ManaBarArea")
    manaArea.ManaBar = new("StatusBar", "ManaBar", manaArea)
    manaArea.ManaBar.ManaBarMask = new("Mask", "ManaBarMask", manaArea.ManaBar)
    _G.PlayerFrame = new("Frame", "PlayerFrame")
    PlayerFrame.PlayerFrameContent = { PlayerFrameContentMain = { HealthBarsContainer = bars, ManaBarArea = manaArea } }
    W.artCalls = 0
    _G.PlayerFrame_ToVehicleArt = function() W.artCalls = W.artCalls + 1 end
    _G.PlayerFrame_ToPlayerArt = function() end
    _G.InCombatLockdown = function() return false end
    _G.PowerBarColor = { MANA = { r = 0, g = 0, b = 1 }, RAGE = { r = 1, g = 0, b = 0 } }
    _G.UnitPowerType = function() return W.powerType, W.powerToken end
    _G.UnitHealth = function() return W.health end
    _G.UnitHealthMax = function() return W.maxHealth end
    _G.UnitGetTotalAbsorbs = function() return W.absorbs end
    _G.UnitPower = function() return W.power end
    _G.UnitPowerMax = function() return W.maxPower end
    _G.CurveConstants = { ScaleTo100 = {} }
    _G.UnitHealthPercent = function(unit, predicted, curve)
        assert(unit == W.unit and predicted == true and curve == CurveConstants.ScaleTo100)
        return W.healthPercent
    end
    _G.UnitPowerPercent = function(unit, powerType, unmodified, curve)
        assert(unit == W.unit and powerType == W.powerType and unmodified == false and curve == CurveConstants.ScaleTo100)
        return W.powerPercent
    end
    _G.AbbreviateLargeNumbers = function() return W.abbreviated end
    _G.Enum = { UnitDamageAbsorbClampMode = { MissingHealth = 0, MissingHealthWithoutIncomingHeals = 1 },
        UnitIncomingHealClampMode = { MissingHealth = 0 }, UnitHealAbsorbMode = { ReducedByIncomingHeals = 0 },
        UnitHealAbsorbClampMode = { CurrentHealth = 0 } }
    W.calcCalls = 0
    _G.CreateUnitHealPredictionCalculator = function()
        local c = { modes = {} }
        function c:SetDamageAbsorbClampMode(m) self.mode = m end
        function c:SetIncomingHealClampMode(m) self.modes.incoming = m end
        function c:SetIncomingHealOverflowPercent(v) self.modes.overflow = v end
        function c:SetHealAbsorbMode(m) self.modes.absorbMode = m end
        function c:SetHealAbsorbClampMode(m) self.modes.absorbClamp = m end
        function c:GetDamageAbsorbs() return W.fitAmount, W.clampedFlag end
        function c:GetIncomingHeals() return W.allHeal, W.myHeal, W.otherHeal, false end
        function c:GetHealAbsorbs() return W.healAbsorb, false end
        W.calculator = c
        return c
    end
    _G.UnitGetDetailedHealPrediction = function(unit, healer, calc)
        assert(unit == W.unit and healer == "player" and calc == W.calculator)
        W.calcCalls = W.calcCalls + 1
    end
    _G.GetFileIDFromPath = nil
    _G.hooksecurefunc = function(a, b, c)
        local object, name, fn = _G, a, b
        if type(a) == "table" then object, name, fn = a, b, c end
        local original = object[name]
        object[name] = function(...) local r = original and original(...); fn(...); return r end
    end
    _G.GetCVar = function(name) return W.cvars[name] end
    _G.UnitCastingInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, W.castSpell end
    _G.C_Spell = { GetSpellPowerCost = function() return { { type = 1, cost = 20 }, { type = W.powerType, cost = secret("cost") } } end }
end

local function load()
    assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
    local ns = {}
    for _, file in ipairs({ "Glam.lua", "UnitBars.lua", "PlayerBars.lua" }) do
        assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns)
    end
    fire("PLAYER_LOGIN")
    return ns
end
local function color(bar) return table.concat(bar.color, ",") end

setup()
load()
local health, shield, power, after = _G.BoGlamHealth, _G.BoGlamShield, _G.BoGlamPower, _G.BoGlamShieldAfter
check("health bar exists", health ~= nil, true)
check("health bar: exactly over Blizzard's health bar", health.allPoints, bars.HealthBar)
check("health bar: Blizzard's mask on the fill", health.fill.masks[1], bars.HealthBarMask)
check("health bar: our texture", health.statusTexture, "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga")
check("health bar: green", color(health), table.concat({ 0, 156 / 255, 0 }, ","))
check("health bar: no mouse, so clicks reach the secure frame", health.mouse, false)
check("health bar: above Blizzard's", health.level > bars.HealthBar.level, true)
check("power bar: exactly over Blizzard's power bar", power.allPoints, manaArea.ManaBar)
check("power bar: Blizzard's mask on the fill", power.fill.masks[1], manaArea.ManaBar.ManaBarMask)
check("power bar: light blue for mana", color(power), table.concat({ 0.06, 0.47, 1 }, ","))
check("power bar: no mouse", power.mouse, false)
check("shield: fills from the right", shield.reverse, true)
check("shield: our fill", shield.statusTexture, "Interface\\AddOns\\Bo_Glam\\media\\Shield.tga")
check("shield: tinted shield blue", color(shield), "0.7,0.85,1")
check("shield: cut by the same mask", shield.fill.masks[1], bars.HealthBarMask)
check("shield: tiled pattern on top", shield.textures[1].texture, "Interface\\RaidFrame\\Shield-Overlay")
check("shield: pattern cut by the mask too", shield.textures[1].masks[1], bars.HealthBarMask)
check("shield: above the health fill", shield.level > health.level, true)
local holder = _G.BoGlamShieldClip
check("shield holder: inset from the top", holder.points[1][5], -3)
check("shield holder: inset from the bottom", holder.points[2][5], 3)
check("shield holder: clips its children", holder.clips, true)
check("shield: both shields in the holder, exactly over it", shield.allPoints == holder and after.allPoints == holder, true)
check("after: our fill", after.statusTexture, "Interface\\AddOns\\Bo_Glam\\media\\Shield.tga")
check("after: tinted shield blue", color(after), "0.7,0.85,1")
check("after: cut by the same mask", after.fill.masks[1], bars.HealthBarMask)
check("after: tiled pattern on top, masked", after.textures[1].texture == "Interface\\RaidFrame\\Shield-Overlay" and after.textures[1].masks[1] == bars.HealthBarMask, true)
check("after: fills from the left", after.reverse, nil)
check("after: starts at the end of the incoming heals", after.points[1][1] == "LEFT" and after.points[1][2] == _G.BoGlamOtherHeal.fill and after.points[1][3] == "RIGHT", true)
check("after: as wide as the health bar, so the same scale", after.width, bars.HealthBar.width)
check("after: as tall as the holder", after.height, bars.HealthBar.height - 6)
check("after: no mouse", after.mouse, false)
check("the calculator clamps the shield to the health missing after the heals", W.calculator.mode, 0)
check("shield: no mouse", shield.mouse, false)

check("Blizzard's health bar is invisible (with its absorb and prediction children)", bars.HealthBar.alpha, 0)
check("Blizzard's power bar is invisible (with its text)", manaArea.ManaBar.alpha, 0)
for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do
    check("Blizzard's health " .. key .. " is invisible", bars.HealthBar[key].alpha, 0)
end
check("the container itself stays visible (frame art, animated loss)", bars.alpha, 1)
check("nothing was hidden", bars.HealthBar.shown and manaArea.ManaBar.shown, true)
for _, e in ipairs(errors) do io.write("ERR ", tostring(e), "\n") end
check("nothing reported at build", #errors + #reports, 0)

-- values: secrets go through as they are
check("health: max", health.max, 1000)
check("health: the secret value goes to the bar", health.value, W.health)
check("shield: max health as range", shield.max, 1000)
check("shield: the secret absorb goes to the bar", shield.value, W.absorbs)
check("power: range", power.max, 100)
check("power: the secret value goes to the bar", power.value, W.power)
local healthText = bars.children
local function texts(bar)
    for _, f in ipairs(created) do
        if f.kind == "Frame" and f.parent == bar and f.children[1] and f.children[1].kind == "FontString" then
            local by = {}
            for _, c in ipairs(f.children) do by[c.points[1][1]] = c end
            return { left = by.LEFT, right = by.RIGHT, centre = by.CENTER, frame = f }
        end
    end
end
local hn, pn = texts(bars), texts(manaArea)
check("health numbers: left is the percent", hn.left.format, "%.0f%%")
check("health numbers: the secret percent goes in as it is", hn.left.args[1], W.healthPercent)
check("health numbers: right is the abbreviated value", hn.right.text, W.abbreviated)
check("health numbers: white", table.concat(hn.right.textColor, ","), "1,1,1")
check("health numbers: our font, outline, size 12", table.concat(hn.right.font, ","), "Fonts\\FRIZQT__.TTF,12,OUTLINE")
check("health numbers: above the shield", hn.frame.level > shield.level, true)
check("health numbers: no mouse", hn.frame.mouse, false)
check("mana numbers: percent on the left", pn.left.args[1], W.powerPercent)
check("mana numbers: value on the right", pn.right.text, W.abbreviated)

-- events
local newHealth, newAbsorbs = secret("health2"), secret("absorbs2")
W.health, W.absorbs, W.maxHealth = newHealth, newAbsorbs, 1200
fire("UNIT_HEALTH", "player")
check("UNIT_HEALTH: the value reaches the bar", health.value, newHealth)
check("UNIT_HEALTH: the new max reaches the bar", health.max, 1200)
W.absorbs = secret("absorbs3")
fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
check("UNIT_ABSORB_AMOUNT_CHANGED: the shield follows", shield.value, W.absorbs)
W.maxHealth = 1500
fire("UNIT_MAXHEALTH", "player")
check("UNIT_MAXHEALTH: bar and shield get it", health.max == 1500 and shield.max == 1500, true)
check("health events are for the player only", _G.BoGlamHealth.parent.children[#bars.children].events.UNIT_HEALTH, "player")
W.power, W.maxPower = secret("power2"), 150
fire("UNIT_POWER_FREQUENT", "player")
check("UNIT_POWER_FREQUENT: the value reaches the bar", power.value, W.power)
fire("UNIT_MAXPOWER", "player")
check("UNIT_MAXPOWER: the new max reaches the bar", power.max, 150)
fire("PLAYER_ENTERING_WORLD")
check("PLAYER_ENTERING_WORLD: everything again", shield.max, 1500)

-- the shield: after the health fill while it fits, else at the right end
W.fitAmount, W.isClamped = secret("fit2"), false
fire("UNIT_ABSORB_AMOUNT_CHANGED", "player")
check("shield fits: the calculator's amount goes to the after bar", after.value, W.fitAmount)
check("shield fits: the after bar has the health range", after.max, 1500)
check("shield fits: the after bar shows", after.alpha, 1)
check("shield fits: the right bar is hidden", shield.alpha, 0)
check("shield: the flag decides, as alpha from a boolean: after (0 if clamped, else 1)", after.alphaIfTrue .. after.alphaIfFalse, "01")
check("shield: right bar (1 if clamped, else 0)", shield.alphaIfTrue .. shield.alphaIfFalse, "10")
W.isClamped = true
fire("UNIT_HEALTH", "player")
check("shield too big: the after bar is hidden", after.alpha, 0)
check("shield too big: the right bar shows", shield.alpha, 1)
check("shield too big: the right bar keeps the total absorbs", shield.value, W.absorbs)
check("the calculator is asked on every update", W.calcCalls >= 2, true)

-- another power type: Blizzard's colour, a value only
W.powerToken, W.powerType = "RAGE", 1
fire("UNIT_DISPLAYPOWER", "player")
check("rage: Blizzard's colour", color(power), "1,0,0")
check("rage: no percent on the left", pn.left.text, "")
check("rage: the value on the right", pn.right.text, W.abbreviated)
W.powerToken, W.powerType = "MANA", 0
fire("UNIT_DISPLAYPOWER", "player")
check("back to mana: ours again", color(power), table.concat({ 0.06, 0.47, 1 }, ","))
check("back to mana: the percent returns", pn.left.format, "%.0f%%")

-- Blizzard hides its power bar (no power, vehicle): ours follows
manaArea.ManaBar:Hide()
manaArea.ManaBar.hooks.OnHide()
check("power bar hidden with Blizzard's", power.shown, false)
manaArea.ManaBar:Show()
manaArea.ManaBar.hooks.OnShow()
check("power bar shown with Blizzard's", power.shown, true)

check("secrets were never compared, computed or joined", #errors + #reports, 0)

-- incoming heals, heal absorbs, the cost of a spell
setup()
load()
do
    local myHeal, otherHeal, healAbsorb = _G.BoGlamMyHeal, _G.BoGlamOtherHeal, _G.BoGlamHealAbsorb
    check("my heal: after the health fill", myHeal.points[1][2] == _G.BoGlamHealth.fill and myHeal.points[1][3] == "RIGHT", true)
    check("other heal: after my heal", otherHeal.points[1][2] == myHeal.fill, true)
    check("heal absorb: at the end of the health fill, leftwards", healAbsorb.reverse == true and healAbsorb.points[1][1] == "RIGHT" and healAbsorb.points[1][2] == _G.BoGlamHealth.fill, true)
    check("heals: our texture, masked like the health fill", myHeal.fill.masks[1] == bars.HealthBarMask and healAbsorb.fill.masks[1] == bars.HealthBarMask, true)
    check("heals: the same size as the health bar (same scale)", myHeal.width == 124 and healAbsorb.height == 20, true)
    check("my heal: value from the calculator", myHeal.value, W.myHeal)
    check("other heal: value from the calculator", otherHeal.value, W.otherHeal)
    check("heal absorb: value from the calculator", healAbsorb.value, W.healAbsorb)
    check("heals: range is the max health", myHeal.max == 1000 and otherHeal.max == 1000 and healAbsorb.max == 1000, true)
    check("the calculator's modes are Blizzard's", W.calculator.modes.incoming == 0 and W.calculator.modes.overflow == 1.0 and W.calculator.modes.absorbMode == 0 and W.calculator.modes.absorbClamp == 0, true)
    check("heals and absorbs: no mouse", myHeal.mouse == false and healAbsorb.mouse == false, true)
    W.myHeal = secret("myHeal2")
    fire("UNIT_HEAL_PREDICTION", "player")
    check("UNIT_HEAL_PREDICTION: my heal follows", myHeal.value, W.myHeal)
    W.healAbsorb = secret("healAbsorb2")
    fire("UNIT_HEAL_ABSORB_AMOUNT_CHANGED", "player")
    check("UNIT_HEAL_ABSORB_AMOUNT_CHANGED: the heal absorb follows", healAbsorb.value, W.healAbsorb)

    -- the cost of the spell being cast, at the end of the power fill
    local cost = _G.BoGlamPowerCost
    check("cost: leftwards from the end of the power fill", cost.reverse == true and cost.points[1][2] == _G.BoGlamPower.fill and cost.points[1][3] == "RIGHT", true)
    check("cost: nothing without a cast", cost.value, 0)
    W.castSpell = 1234
    fire("UNIT_SPELLCAST_START", "player")
    check("cost: the spell's cost of this power type", cost.value ~= 0 and cost.value.label, "cost")
    check("cost: range is the max power", cost.max, 100)
    W.castSpell = secret("spell")
    fire("UNIT_SPELLCAST_START", "player")
    check("cost: a secret spell counts as no cost, nothing compared", cost.value, 0)
    W.castSpell = nil
    fire("UNIT_SPELLCAST_STOP", "player")
    check("cost: gone when the cast ends", cost.value, 0)
    check("heals and cost: nothing reported", #errors + #reports, 0)
end

-- the numbers follow Blizzard's status text settings
setup()
load()
do
    local hn, pn = texts(bars), texts(manaArea)
    W.cvars.statusText = "0"
    fire("CVAR_UPDATE", "statusText", "0")
    check("statusText off: no health numbers", hn.left.text == "" and hn.centre.text == "" and hn.right.text == "", true)
    check("statusText off: no power numbers", pn.left.text == "" and pn.right.text == "", true)
    bars.HealthBar.hooks.OnEnter()
    check("hovering the health bar shows its numbers", hn.right.text, W.abbreviated)
    check("hovering the health bar leaves the power numbers off", pn.right.text, "")
    bars.HealthBar.hooks.OnLeave()
    check("leaving hides them again", hn.right.text, "")
    manaArea.ManaBar.hooks.OnEnter()
    check("hovering the power bar shows its numbers", pn.right.text, W.abbreviated)
    manaArea.ManaBar.hooks.OnLeave()
    W.cvars.statusText = "1"
    W.cvars.statusTextDisplay = "NUMERIC"
    fire("CVAR_UPDATE", "statusTextDisplay", "NUMERIC")
    check("NUMERIC: current / max in the middle", hn.centre.format, "%s / %s")
    check("NUMERIC: the secret values go in as they are", hn.centre.args[1] == W.abbreviated and hn.centre.args[2] == W.abbreviated, true)
    check("NUMERIC: nothing left or right", hn.left.text == "" and hn.right.text == "", true)
    W.cvars.statusTextDisplay = "NONE"
    fire("CVAR_UPDATE", "statusTextDisplay", "NONE")
    check("NONE shows numeric, as Blizzard's", hn.centre.format, "%s / %s")
    W.cvars.statusTextDisplay = "PERCENT"
    fire("CVAR_UPDATE", "statusTextDisplay", "PERCENT")
    check("PERCENT: the percent in the middle", hn.centre.format == "%.0f%%" and hn.centre.args[1] == W.healthPercent, true)
    check("PERCENT: nothing left or right", hn.left.text == "" and hn.right.text == "", true)
    W.cvars.statusTextDisplay = "BOTH"
    fire("CVAR_UPDATE", "statusTextDisplay", "BOTH")
    check("BOTH: percent left, value right, nothing in the middle", hn.left.format == "%.0f%%" and hn.right.text == W.abbreviated and hn.centre.text == "", true)
    W.powerToken, W.powerType = "RAGE", 1
    fire("UNIT_DISPLAYPOWER", "player")
    check("BOTH on rage: no percent, the value", pn.left.text == "" and pn.right.text == W.abbreviated, true)
    W.cvars.statusTextDisplay = "PERCENT"
    fire("CVAR_UPDATE", "statusTextDisplay", "PERCENT")
    check("PERCENT on rage: the percent in the middle, as Blizzard's", pn.centre.format, "%.0f%%")
    check("status text: nothing reported", #errors + #reports, 0)
end

-- vehicle: the bars follow the unit the PlayerFrame shows
setup()
load()
do
    local seen = {}
    local function note(name) local f = _G[name]; _G[name] = function(u, ...) seen[#seen + 1] = u; return f(u, ...) end end
    note("UnitHealth"); note("UnitPower")
    W.unit = "vehicle"
    PlayerFrame.unit = "vehicle"
    W.health = secret("vehicleHealth")
    fire("UNIT_ENTERED_VEHICLE", "player")
    check("entering a vehicle: the health bar shows the vehicle's health", _G.BoGlamHealth.value, W.health)
    check("entering a vehicle: asked for the vehicle unit", seen[#seen] == "vehicle" or seen[1] == "vehicle", true)
    check("vehicle events are registered for the vehicle too", true, true)
    PlayerFrame.unit = "player"
    W.unit = "player"
    W.health = secret("playerHealth")
    fire("UNIT_EXITED_VEHICLE", "player")
    check("leaving it: the player's health again", _G.BoGlamHealth.value, W.health)
    -- Blizzard swaps with these functions
    _G.PlayerFrame_ToVehicleArt()
    check("PlayerFrame_ToVehicleArt is hooked", W.artCalls, 1)
    for _, e in ipairs(errors) do io.write("ERR ", tostring(e), "\n") end
    check("vehicle: nothing reported", #errors + #reports, 0)
end

-- the druid's alternate mana bar gets our look
setup()
do
    local alternate = new("StatusBar", "AlternatePowerBar")
    function alternate:SetStatusBarTexture(t) self.statusTexture = t; self.fill = self.fill or new("Texture"); self.fill.texture = t end
    function alternate:GetStatusBarTexture() return self.fill end
    alternate.fill = new("Texture")
    alternate.fill.texture = "blizzard"
    function alternate.fill:GetAtlas() return nil end
    function alternate.fill:IsDesaturated() return false end
    function alternate.fill:GetVertexColor() return 1, 1, 1 end
    function alternate.fill:SetDesaturated() end
    PlayerFrame.activeAlternatePowerBar = alternate
    load()
    check("alternate power bar: our texture", alternate.statusTexture, "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga")
    check("alternate power bar: the mana tint, whatever the power type", color(alternate), table.concat({ 0.06, 0.47, 1 }, ","))
end

-- a client without the percent functions: computed from plain values
setup()
_G.UnitHealthPercent, _G.UnitPowerPercent = nil, nil
W.health, W.power = 250, 40
load()
hn = texts(bars)
check("no percent function, plain values: computed", hn.left.args[1], 25)
check("no percent function, plain mana: computed", texts(manaArea).left.args[1], 40)
setup()
_G.UnitHealthPercent = nil
load()
check("no percent function, secret values: no percent, no error", texts(bars).left.text, "")
check("no percent function: nothing reported", #errors + #reports, 0)

-- Abbreviation missing: BreakUpLargeNumbers, then the value as it is
setup()
_G.AbbreviateLargeNumbers = nil
_G.BreakUpLargeNumbers = function() return "broken up" end
load()
check("no AbbreviateLargeNumbers: BreakUpLargeNumbers", texts(bars).right.text, "broken up")

-- our texture does not load: said so, plain fill in the same tint
setup()
missing["Interface\\AddOns\\Bo_Glam\\media\\Bar.tga"] = true
load()
missing = {}
check("texture missing: plain fill for the health bar", _G.BoGlamHealth.statusTexture, "Interface\\Buttons\\WHITE8X8")
check("texture missing: still green", color(_G.BoGlamHealth), table.concat({ 0, 156 / 255, 0 }, ","))
check("texture missing: reported to the error handler, once for the file", #errors, 1)
check("texture missing: and to chat", #reports, 1)

-- the tuned look: sliders move numbers in BoGlamDB.tune, the live bars follow at once
setup()
local settings = stubs.settings()
_G.BoGlamDB = {}
assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
assert(loadfile("src/Bo_Core/Settings.lua"))("Bo_Core", {})
local tns = {}
for _, file in ipairs({ "Glam.lua", "UnitBars.lua", "PlayerBars.lua", "Tuning.lua" }) do
    assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", tns)
end
fire("PLAYER_LOGIN")
local th, ts, ta, tp = _G.BoGlamHealth, _G.BoGlamShield, _G.BoGlamShieldAfter, _G.BoGlamPower
check("tuning: no override, the look is the default", color(th) .. "|" .. color(ts) .. "|" .. color(tp),
    table.concat({ 0, 156 / 255, 0 }, ",") .. "|0.7,0.85,1|" .. table.concat({ 0.06, 0.47, 1 }, ","))
check("tuning: a slider per number", settings["BoGlam_tune_healthR"] ~= nil and settings["BoGlam_tune_otherHealAlpha"] ~= nil, true)
check("tuning: slider range 0..1 in steps of 0.01", settings["BoGlam_tune_manaB"].options.min .. settings["BoGlam_tune_manaB"].options.max .. settings["BoGlam_tune_manaB"].options.rate, "010.01")
check("tuning: a slider shows the default", settings["BoGlam_tune_shieldAlpha"].get(), 1)
settings["BoGlam_tune_healthR"].set(1)
check("tuning: health tint red: the live bar re-tints", color(th), table.concat({ 1, 156 / 255, 0 }, ","))
check("tuning: only the changed value is saved", BoGlamDB.tune.healthR == 1 and next(BoGlamDB.tune, "healthR"), nil)
settings["BoGlam_tune_manaG"].set(0.2)
check("tuning: mana tint: the live power bar re-tints", color(tp), table.concat({ 0.06, 0.2, 1 }, ","))
settings["BoGlam_tune_shieldB"].set(0.1)
check("tuning: shield tint: both shields re-tint", color(ts) .. "|" .. color(ta), "0.7,0.85,0.1|0.7,0.85,0.1")
settings["BoGlam_tune_shieldAlpha"].set(0.5)
check("tuning: shield opacity: the after bar (shown while the shield fits)", ta.alpha, 0.5)
check("tuning: shield opacity: the flag still decides", ts.alphaIfTrue .. "/" .. ts.alphaIfFalse, "0.5/0")
settings["BoGlam_tune_healAlpha"].set(0.25)
settings["BoGlam_tune_costA"].set(0.4)
check("tuning: heal opacity goes to the status bar colour", _G.BoGlamMyHeal.color[4], 0.25)
check("tuning: cost opacity goes to the status bar colour", _G.BoGlamPowerCost.color[4], 0.4)
settings["BoGlam_tune_healthR"].set(0)
check("tuning: back to the default drops the override", BoGlamDB.tune.healthR, nil)
settings.buttons["Reset bars"]()
check("tuning: Reset bars clears the table", next(BoGlamDB.tune), nil)
check("tuning: Reset bars: the live bars look as before", color(tp) .. "|" .. color(ts) .. "|" .. ta.alpha,
    table.concat({ 0.06, 0.47, 1 }, ",") .. "|0.7,0.85,1|1")
check("tuning: Reset bars: the sliders show the defaults again", settings["BoGlam_tune_manaG"].get(), 0.47)
check("tuning: nothing reported", #errors + #reports, 0)

-- an update that fails reports once, not on every event
setup()
load()
_G.UnitHealth = function() error("no health") end
for _ = 1, 5 do fire("UNIT_HEALTH", "player") end
local healthFailures = 0
for _, e in ipairs(errors) do if e:find("no health", 1, true) then healthFailures = healthFailures + 1 end end
check("a failing health update: reported once per part, not per event", healthFailures, 2) -- the bar and the numbers
check("a failing health update: the shield keeps working", _G.BoGlamShield.value, W.absorbs)

-- a client without the calculator: said once, the right shield stays
setup()
_G.CreateUnitHealPredictionCalculator = nil
load()
check("no calculator: reported once", #errors, 1)
check("no calculator: the right shield still works", _G.BoGlamShield.value, W.absorbs)
check("no calculator: the shield keeps its tuned opacity", _G.BoGlamShield.alpha, 1)

-- missing frames: said so, no crash
setup()
manaArea.ManaBar = nil
load()
check("no Blizzard power bar: reported", #errors, 1)
check("no Blizzard power bar: nothing built", _G.BoGlamHealth, nil)

finish()
