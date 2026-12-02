-- Glam: Blizzard's UI made up where it is hard to read. This file is the
-- shared base, loaded first: the font, the portrait mask and the PlayerFrame
-- anchors the other files use, and the saved variables. The profession skill
-- bars (Professions.lua), the bag bar (Bags.lua), the buff displays that work
-- in combat (Widgets.lua, the class files, Auren.lua) and the rest build on it.
local _, ns = ...

-- Blizzard's narrow number font is hard to read on bright fills and busy
-- backgrounds; the standard face with a thick outline holds up.
ns.FONT, ns.OUTLINE = "Fonts\\FRIZQT__.TTF", "THICKOUTLINE"
-- the round cut-out Blizzard's portraits use
ns.MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Sizes of the buff displays are the WeakAuras values, but the Forever
-- PlayerFrame is smaller next to them than the TBC one was: everything on the
-- PlayerFrame shrinks by this (measured against the health bar's width),
-- offsets stay put.
ns.SCALE = 0.8

-- An error Glam caught goes to chat and to the error handler, so BugSack and
-- BugGrabber record it with the others. Never swallow one with a print alone.
function ns.report(what, err)
    pcall(function() print("|cff88ccffGlam:|r " .. what .. " failed: " .. tostring(err)) end)
    geterrorhandler()(err)
end

-- The size a font string starts from, to add to. Forever returns secret
-- values from GetFont on some of Blizzard's font strings, which can't be
-- compared or computed with, so a secret answer is skipped: the font object
-- the string inherits (TextStatusBarText and the like) is asked instead, and
-- at last `fallback`. objectFirst asks the font object before the string.
local function plainSize(...)
    local ok, _, size = pcall(...)
    if ok and type(size) == "number" and not BoCore.isSecret(size) then return size end
end
function ns.baseSize(text, fallback, objectFirst)
    local function fromObject()
        local ok, object = pcall(text.GetFontObject, text)
        return ok and object and plainSize(object.GetFont, object)
    end
    local function fromString() return plainSize(text.GetFont, text) end
    local first, second = fromString, fromObject
    if objectFirst then first, second = fromObject, fromString end
    return first() or second() or fallback
end

-- Our font, outline and shadow on a font string, at this size. Options:
-- { shadow = false } clears the shadow explicitly, so the one of Blizzard's
-- font object doesn't stay; { outline = "OUTLINE" } instead of the thick one.
function ns.styleFont(text, size, options)
    options = options or {}
    text:SetFont(ns.FONT, size, options.outline or ns.OUTLINE)
    if options.shadow == false then
        text:SetShadowColor(0, 0, 0, 0)
        text:SetShadowOffset(0, 0)
    else
        text:SetShadowColor(0, 0, 0, 1)
        text:SetShadowOffset(1, -1)
    end
end

-- The bar texture and the tints of the unit bars (UnitBars.lua draws them on
-- the target's bars, PlayerBars.lua on our own player bars). The texture is
-- as bright as it gets (gray 255 at the left) and a tint only darkens it, so
-- each tint is the brightness wanted at the left end.
ns.BAR_TEXTURE = "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga"

-- Live-tunable look: the defaults live in code (ns.tuneDefault, here and in
-- PlayerBars.lua), BoGlamDB.tune holds only the numbers Bo changed in the
-- settings (Tuning.lua), so a default changed later still reaches the rest.
-- ns.tune(key) is the override if there is one, else the default; a change
-- calls every ns.onTune listener, which re-tints the live bars.
local tuneDefaults, tuneListeners = {}, {}
function ns.tuneDefault(key, value) tuneDefaults[key] = value end
function ns.tuneDefaultOf(key) return tuneDefaults[key] end
function ns.tune(key)
    local tune = BoGlamDB and BoGlamDB.tune
    local value = tune and tune[key]
    if type(value) == "number" then return value end
    return tuneDefaults[key]
end
function ns.onTune(fn) tuneListeners[#tuneListeners + 1] = fn end
local function tuned()
    for _, fn in ipairs(tuneListeners) do
        local ok, err = pcall(fn)
        if not ok then ns.report("tuning", err) end
    end
end
function ns.setTune(key, value)
    BoGlamDB.tune = type(BoGlamDB.tune) == "table" and BoGlamDB.tune or {}
    if value == tuneDefaults[key] then BoGlamDB.tune[key] = nil else BoGlamDB.tune[key] = value end
    tuned()
end
function ns.resetTune()
    BoGlamDB.tune = {}
    tuned()
end
-- { r, g, b } of the keys prefixR, prefixG, prefixB
function ns.rgb(prefix) return { ns.tune(prefix .. "R"), ns.tune(prefix .. "G"), ns.tune(prefix .. "B") } end

for i, channel in ipairs({ "R", "G", "B" }) do
    ns.tuneDefault("health" .. channel, ({ 0, 156 / 255, 0 })[i]) -- TBC green
    -- Light blue like the TBC mana bars; Blizzard's mana blue (0, 0, 1) is too dark.
    ns.tuneDefault("mana" .. channel, ({ 0.06, 0.47, 1 })[i])
end
function ns.healthTint() return ns.rgb("health") end
function ns.manaTint() return ns.rgb("mana") end

-- The colour of the unit's power type: ours for mana, Blizzard's
-- (PowerBarColor) for the others.
function ns.powerColor(unit)
    local ok, _, token = pcall(UnitPowerType, unit)
    if not (ok and type(token) == "string" and not BoCore.isSecret(token)) then return ns.manaTint() end
    if token == "MANA" then return ns.manaTint() end
    local info = PowerBarColor and PowerBarColor[token]
    if info and type(info.r) == "number" then return { info.r, info.g, info.b } end
    return { 0, 0, 1 }
end

-- The status bars of the target frame, found without writing into Blizzard's
-- tables: a list of { unit, kind = "health" | "mana", bar }. The player's own
-- bars are drawn by PlayerBars.lua instead.
function ns.unitBars()
    local list = {}
    local function add(unit, kind, bar)
        if bar then list[#list + 1] = { unit = unit, kind = kind, bar = bar } end
    end
    local targetContent = TargetFrame and TargetFrame.TargetFrameContent
    local targetMain = targetContent and targetContent.TargetFrameContentMain
    add("target", "health", targetMain and targetMain.HealthBarsContainer and targetMain.HealthBarsContainer.HealthBar)
    add("target", "mana", targetMain and targetMain.ManaBar)
    return list
end

function ns.healthBars()
    local content = PlayerFrame.PlayerFrameContent
    local main = content and content.PlayerFrameContentMain
    return main and main.HealthBarsContainer
end

-- Displays that are built once, out of combat: ns.atLogin(fn) runs fn at
-- PLAYER_LOGIN, or at the end of the first fight when the login is in one.
-- A failing fn says so in chat and does not stop the others.
local startups = {}
function ns.atLogin(fn) startups[#startups + 1] = fn end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "Bo_Glam" then return end
        BoGlamDB = BoGlamDB or {}
        self:UnregisterEvent("ADDON_LOADED")
        return
    end
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    self:UnregisterAllEvents()
    for _, fn in ipairs(startups) do
        local ok, err = pcall(fn)
        if not ok then ns.report("start-up", err) end
    end
end)
