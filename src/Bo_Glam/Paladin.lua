-- The Paladin's displays, rebuilt from the TBC WeakAuras: timer bars for
-- seals, Holy Shield, Redoubt and Reckoning with stack pips, the seal's icon
-- behind the PlayerFrame, missing-buff reminders, an orange glow at the stance
-- bar while no aura is on, and the stance bar itself only then.
local _, ns = ...

local SCALE, MASK, healthBars = ns.SCALE, ns.MASK, ns.healthBars
local BAR_H = ns.BAR_H
local knownSpells, idsOf, allIds = ns.knownSpells, ns.idsOf, ns.allIds
local slot, timerBar, fadeIn, pulse = ns.slot, ns.timerBar, ns.fadeIn, ns.pulse
local whenMissing, hideWhenQuiet = ns.whenMissing, ns.hideWhenQuiet

local REDOUBT = 20128 -- the buff; the talent is 20127
local RECKONING = 20182 -- the buff, as in the WeakAuras

ns.addRanks({
    ["Devotion Aura"] = { 465, 643, 1032, 1876, 8258, 10290, 10291, 10292, 10293, 17232, 1233344 },
    ["Retribution Aura"] = { 7294, 8990, 10298, 10299, 10300, 10301, 13008, 420998, 449669,
        463620, 463621, 1232703 },
    ["Shadow Resistance Aura"] = { 19876, 19895, 19896 },
    ["Frost Resistance Aura"] = { 19888, 19897, 19898 },
    ["Fire Resistance Aura"] = { 19891, 19899, 19900 },
    ["Blessing of Might"] = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 },
    ["Blessing of Wisdom"] = { 19742, 19850, 19852, 19853, 19854, 25290 },
    ["Blessing of Kings"] = { 20217, 1213408 },
    ["Greater Blessing of Might"] = { 25782, 25916 },
    ["Greater Blessing of Wisdom"] = { 25894, 25918 },
    ["Righteous Fury"] = { 25780, 407627, 407628 },
    ["Holy Shield"] = { 9800, 20925, 20927, 20928, 456544, 1239570 },
    ["Seal of Righteousness"] = { 864, 3093, 3094, 20154, 20287, 20288, 20289, 20290, 20291,
        20292, 20293, 21084, 25713, 25735, 25736, 25737, 25738, 25739, 25740, 25741, 25742 },
    ["Seal of the Crusader"] = { 20162, 20305, 20306, 20307, 20308, 21082 },
    ["Seal of Light"] = { 20165, 20167, 20333, 20334, 20340, 20347, 20348, 20349 },
    ["Seal of Wisdom"] = { 1105, 3713, 7327, 20166, 20168, 20350, 20351, 20356, 20357 },
    ["Seal of Command"] = { 20375, 20424, 20915, 20918, 20919, 20920 },
    ["Greater Blessing of Kings"] = { 25898 },
})

-- The WeakAuras bar texture "Clean" darkened its colours; it's not in
-- Forever, so the plain white texture gets muted colours instead.
local function muted(r, g, b)
    local k = 0.85
    return CreateColor(r * k, g * k, b * k, 1)
end

-- colours from the WeakAuras: top, bottom
local BLUE = { muted(0.29, 0.73, 1), muted(0, 0.51, 1) }
local YELLOW = { muted(1, 1, 0.51), muted(1, 0.91, 0) }
local ORANGE = { muted(1, 0.71, 0), muted(1, 0.32, 0) }
local PURPLE = { muted(0.93, 0, 1), muted(0.65, 0.07, 1) }

-- the glow behind the seal icon, per seal: r, g, b, a (WeakAuras values)
local SEAL_TINT = {
    ["Seal of Righteousness"] = { 0, 1, 0.82, 0.61 },
    ["Seal of the Crusader"] = { 1, 0.52, 0.04, 0.6 },
    ["Seal of Light"] = { 1, 1, 0, 0.63 },
    ["Seal of Wisdom"] = { 0, 0.43, 1, 1 },
}
local SEAL_TINT_OTHER = { 1, 1, 1, 0.6 }

-- Tracked buffs: the old group of bars, up right of the health bar.
-- Everything hangs on the PlayerFrame, so it follows its scale, place and
-- visibility. Offsets are measured on the health bar from a TBC screenshot.
local function trackedBuffs(seals, holyShield)
    local group = CreateFrame("Frame", "BoAurenTracked", PlayerFrame)
    group:SetScale(SCALE)
    group:SetSize(112, BAR_H)
    local bars = healthBars()
    if bars then
        group:SetPoint("BOTTOMLEFT", bars, "TOPRIGHT", 27 / SCALE, 96 / SCALE)
    else
        group:SetPoint("CENTER", PlayerFrame, "CENTER", 160 / SCALE, 110 / SCALE)
    end
    if #seals > 0 then timerBar(group, 0, seals, YELLOW) end
    if #holyShield > 0 then timerBar(group, 37, holyShield, ORANGE,
        { max = 8, w = 16, h = 18, tint = { 1, 0.71, 0.04, 1 } }) end
    timerBar(group, 69, { REDOUBT }, BLUE, { max = 5, w = 14, h = 16 })
    timerBar(group, 101, { RECKONING }, PURPLE,
        { max = 4, w = 18, h = 20, atlas = "Ammunition", tint = { 1, 0.07, 0.81, 1 } })
end

-- Seal BG: the active seal's icon behind the PlayerFrame, with a ring and
-- a glow tinted per seal. One slot per seal; only one seal is ever on.
local function sealBackground(sealsByName)
    -- a child of the PlayerFrame, so it follows its scale and visibility;
    -- centred over the health bar, just above it (from a TBC screenshot)
    local anchor = CreateFrame("Frame", "BoAurenSeal", PlayerFrame)
    anchor:SetFrameStrata("BACKGROUND")
    anchor:SetScale(SCALE)
    anchor:SetSize(50, 50)
    local bars = healthBars()
    if bars then
        anchor:SetPoint("CENTER", bars, "TOP", 0, 28 / SCALE)
    else
        anchor:SetPoint("CENTER", PlayerFrame, "CENTER", 50 / SCALE, 40 / SCALE)
    end
    for name, ids in pairs(sealsByName) do
        local tint = SEAL_TINT[name] or SEAL_TINT_OTHER
        slot(anchor, ids, function(button)
            local ring = button:CreateTexture(nil, "BACKGROUND", nil, 0)
            ring:SetAtlas("ChallengeMode-KeystoneSlotFrameGlow")
            ring:SetSize(120, 120)
            ring:SetPoint("CENTER")
            ring:SetDesaturated(true)
            ring:SetVertexColor(0.72, 0.72, 0.72, 1)
            local glow = button:CreateTexture(nil, "BACKGROUND", nil, 1)
            glow:SetAtlas("BossBanner-RedFlash")
            glow:SetSize(160, 160)
            glow:SetPoint("CENTER")
            glow:SetDesaturated(true)
            glow:SetBlendMode("ADD")
            glow:SetVertexColor(unpack(tint))
            local icon = button:CreateTexture(nil, "ARTWORK")
            icon:SetAllPoints(button)
            icon:SetTexCoord(0.125, 0.875, 0.125, 0.875)
            icon:SetBlendMode("ADD")
            local round = button:CreateMaskTexture()
            round:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            round:SetAllPoints(icon)
            icon:AddMaskTexture(round)
            button:SetIcon(icon)
            fadeIn(button)
        end)
    end
end

-- The stance bar only while no aura is on. The game evaluates [nostance] in
-- combat too and sets the driver frame's attribute; only the alpha follows
-- from it, since Edit Mode replaces the bar's Show/Hide (ActionBar.lua,
-- SetupVisibilityFunctionOverrides) and Blizzard's own SetShown calls would
-- undo a visibility driver. Returns the driver frame.
local function barOnlyWithoutAura(bar)
    local driver = CreateFrame("Frame")
    driver:SetScript("OnAttributeChanged", function(_, name, value)
        if name == "state-aura" then bar:SetAlpha(value == "none" and 1 or 0) end
    end)
    RegisterStateDriver(driver, "aura", "[nostance] none; on")
    return driver
end

-- No Paladin aura on: an orange glow pulsing at the stance bar.
local function auraMissing(auraIds)
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetSize(128, 244)
    f:SetPoint("CENTER", StanceBar, "CENTER")
    hideWhenQuiet(f, true)
    whenMissing(f, auraIds, function(clip, cell)
        local glow = clip:CreateTexture(nil, "ARTWORK")
        glow:SetAllPoints(cell)
        glow:SetAtlas("BonusChest-OrangeGlow-Wide")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(1, 0.91, 0.69, 1)
        pulse(glow)
    end)
end

local function build(run)
    local seals = knownSpells(function(n) return n:find("^Seal of") end)
    local auras = knownSpells(function(n) return n:find(" Aura$") end)
    local others = knownSpells(function(n)
        return n == "Righteous Fury" or n == "Holy Shield" or n:find("Blessing of")
    end)
    -- one blessing of mine at a time: any of them fills the slot
    local blessing = idsOf(others, "Blessing of Might", "Blessing of Wisdom",
        "Blessing of Kings", "Greater Blessing of Might",
        "Greater Blessing of Wisdom", "Greater Blessing of Kings")
    local sanctuary = idsOf(others, "Blessing of Sanctuary", "Greater Blessing of Sanctuary")
    local missing = {}
    for _, ids in ipairs({ idsOf(others, "Righteous Fury"), blessing, sanctuary }) do
        if #ids > 0 then missing[#missing + 1] = { ids = ids } end
    end
    run("tracked buffs", function() trackedBuffs(allIds(seals), idsOf(others, "Holy Shield")) end)
    run("seal background", function() sealBackground(seals) end)
    run("missing buffs", function() ns.missingBuffs(missing) end)
    run("aura missing", function() if next(auras) then auraMissing(allIds(auras)) end end)
    run("aura bar", function() if next(auras) then barOnlyWithoutAura(StanceBar) end end)
end

ns.barOnlyWithoutAura = barOnlyWithoutAura
ns.classes.PALADIN = { own = build }
