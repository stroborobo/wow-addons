-- Auren: TBC WeakAuras rebuilt for Forever: the Paladin's displays, the
-- missing-buff reminders of the other classes, a creature badge for all. In
-- combat Forever hides aura data from addons (secret values), so nothing
-- here reads a buff. Blizzard's CustomAuraContainer does: the addon names buffs
-- by spell ID and hands over its own widgets, Blizzard's secure code fills
-- them and shows the button only while the buff is there. Idea from Musca
-- Auras (GPL-2); no code taken from it.
--
-- Not possible this way: anything keyed to the time left (the old "under
-- 60 s", "last 7 s" glows). The container offers only Blizzard's own
-- pandemic window, no thresholds of ours.
--
-- Containers are built out of combat only, once at login.

local _, ns = ...

local PREFIX = "|cff88ccffAuren:|r "
local REDOUBT = 20128 -- the buff; the talent is 20127
local RECKONING = 20182 -- the buff, as in the WeakAuras
local PIP_ATLAS = "groupfinder-icon-role-micro-tank"
local BAR_W, BAR_H = 10, 125
local PIP_STEP = 12
-- the pip atlas draws smaller in Forever than in TBC; measured on screenshots
local PIP_ZOOM = 1.3
-- Sizes are the WeakAuras values, but the Forever PlayerFrame is smaller
-- next to them than the TBC one was: everything on the PlayerFrame shrinks
-- by this (measured against the health bar's width), offsets stay put.
local SCALE = 0.8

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

-- The spellbook lists only a spell's highest rank, and only the ranks known
-- at login: a lower rank cast, or one learned later, would count as
-- missing. So a known name matches every ID of that name in Forever's
-- SpellName table (wago.tools, build 1.60.1.70888). NPC variants are in
-- it too; they only match while on the player.
local ALL_RANKS = {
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
    ["Inner Fire"] = { 588, 602, 624, 1006, 1254, 7128, 10951, 10952 },
    ["Frost Armor"] = { 168, 1200, 7300, 7301, 12544, 12556, 15784, 18100, 1283419 },
    ["Ice Armor"] = { 506, 7302, 7320, 10219, 10220 },
    ["Mage Armor"] = { 6117, 22782, 22783 },
    ["Molten Armor"] = { 428741, 428743, 429307, 456403 },
    ["Demon Skin"] = { 687, 696, 20798 },
    ["Demon Armor"] = { 706, 1086, 11733, 11734, 11735, 12956, 13787 },
    ["Fel Armor"] = { 403619 },
    ["Aspect of the Monkey"] = { 13163 },
    ["Aspect of the Hawk"] = { 13165, 14318, 14319, 14320, 14321, 14322, 25296, 25406 },
    ["Aspect of the Cheetah"] = { 5118 },
    ["Aspect of the Beast"] = { 13161, 1299445, 1299446, 1299447 },
    ["Aspect of the Pack"] = { 13159 },
    ["Aspect of the Wild"] = { 20043, 20190 },
    ["Aspect of the Viper"] = { 34074, 415423, 415424, 415718 },
    ["Aspect of the Falcon"] = { 469145 },
}

-- Spell IDs of the spells this character knows, by name, widened to all
-- ranks (ALL_RANKS). Returns name -> list of IDs.
local function knownSpells(match)
    local found = {}
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if skill then
            for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(index, Enum.SpellBookSpellBank.Player)
                if info and info.spellID and info.name and match(info.name) then
                    found[info.name] = found[info.name] or {}
                    table.insert(found[info.name], info.spellID)
                end
            end
        end
    end
    for name, ids in pairs(found) do
        for _, id in ipairs(ALL_RANKS[name] or {}) do
            if not tContains(ids, id) then ids[#ids + 1] = id end
        end
    end
    return found
end

local function idsOf(byName, ...)
    local ids = {}
    for _, name in ipairs({ ... }) do
        for _, id in ipairs(byName[name] or {}) do ids[#ids + 1] = id end
    end
    return ids
end

local function allIds(byName)
    local ids = {}
    for _, list in pairs(byName) do
        for _, id in ipairs(list) do ids[#ids + 1] = id end
    end
    return ids
end

local function spellSet(ids)
    local set = {}
    for _, id in ipairs(ids) do set[id] = true end
    return set
end

-- A 2 px frame; the sides stop short of top and bottom, so the
-- translucent corners aren't drawn twice and don't show brighter.
local function border(frame, alpha)
    for _, side in ipairs({ { "TOPLEFT", 0, 0, "TOPRIGHT", 0, 0, nil, 2 },
        { "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0, nil, 2 },
        { "TOPLEFT", 0, -2, "BOTTOMLEFT", 0, 2, 2, nil },
        { "TOPRIGHT", 0, -2, "BOTTOMRIGHT", 0, 2, 2, nil } }) do
        local t = frame:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 1, 1, alpha)
        t:SetPoint(side[1], side[2], side[3])
        t:SetPoint(side[4], side[5], side[6])
        if side[7] then t:SetWidth(side[7]) else t:SetHeight(side[8]) end
    end
end

local function fadeIn(button)
    local group = button:CreateAnimationGroup()
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(0.3)
    button:AddAuraShownAnimation(group)
end

-- One aura slot covering `frame`: the button exists only while one of the
-- spells is on the player. `build(button)` adds the widgets and binds them.
local function slot(frame, ids, build)
    local c = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    c:SetEnabled(false) -- the client wants changes with the container off
    c:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    c:SetAllPoints(frame)
    pcall(c.EnableMouse, c, false)
    c:AddAuraSlot("aura", "HELPFUL", {
        candidateFilters = { includeSpellIDs = spellSet(ids) },
        initializeFrame = function(button)
            button:SetAllPoints(c)
            button:EnableMouse(false)
            build(button)
        end,
    })
    c:SetUnit("player")
    c:SetEnabled(true)
    return c
end

-- Stack pips over the bar's left edge, one per charge from the bottom up,
-- as in the WeakAuras. An invisible application bar grows with the
-- charges; a clip frame follows its fill and reveals the bright pips.
-- Dim pips mark the charges already used.
local function pips(button, maxPips, w, h, atlas, tint)
    w, h = w * PIP_ZOOM, h * PIP_ZOOM
    local column = CreateFrame("Frame", nil, button)
    column:SetSize(w, maxPips * PIP_STEP)
    column:SetPoint("BOTTOM", button, "BOTTOMLEFT", -3, 0)
    local bar = CreateFrame("StatusBar", nil, column)
    bar:SetAllPoints(column)
    bar:SetOrientation("VERTICAL")
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:GetStatusBarTexture():SetVertexColor(1, 1, 1, 0)
    local clip = CreateFrame("Frame", nil, bar, "DisableUntrustedLayoutScriptsTemplate")
    clip:SetClipsChildren(true)
    clip:SetPoint("BOTTOMLEFT", column, "BOTTOMLEFT", 0, -h)
    clip:SetPoint("BOTTOMRIGHT", column, "BOTTOMRIGHT", 0, -h)
    -- the fill ends at charges * PIP_STEP; the top pip reaches h / 2 - 4
    -- above that (its centre sits 8 above the bottom of its step)
    clip:SetPoint("TOP", bar:GetStatusBarTexture(), "TOP", 0, h / 2 - 4)
    -- behind the timer bar: as in TBC, the bar cuts off the pips' right edge
    for _, f in ipairs({ column, bar, clip }) do f:SetFrameLevel(button:GetFrameLevel() + 1) end
    for k = 1, maxPips do
        local y = 8 + (k - 1) * PIP_STEP
        local dim = column:CreateTexture(nil, "ARTWORK")
        dim:SetAtlas(atlas)
        dim:SetSize(w, h)
        dim:SetPoint("CENTER", column, "BOTTOM", 0, y)
        dim:SetDesaturated(true)
        dim:SetAlpha(0.3)
        -- lower pips on top: the next pip's sliver above the fill hides
        local bright = clip:CreateTexture(nil, "OVERLAY", nil, 7 - k)
        bright:SetAtlas(atlas)
        bright:SetSize(w, h)
        bright:SetPoint("CENTER", column, "BOTTOM", 0, y)
        bright:SetDesaturated(true)
        if tint then
            bright:SetVertexColor(unpack(tint))
            bright:SetBlendMode("ADD")
        end
    end
    -- hidden without charges, and the clip with it
    button:SetApplicationBar(bar, { minApplications = 1, maxApplications = maxPips })
end

-- A vertical timer bar in the WeakAuras look, optionally with stack pips.
local function timerBar(parent, x, ids, colors, stacks)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(BAR_W, BAR_H)
    f:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 0)
    slot(f, ids, function(button)
        local bg = button:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(button)
        bg:SetColorTexture(0, 0, 0, 0.68)
        local bar = CreateFrame("StatusBar", nil, button)
        bar:SetAllPoints(button)
        bar:SetOrientation("VERTICAL")
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:GetStatusBarTexture():SetGradient("VERTICAL", colors[2], colors[1])
        local spark = bar:CreateTexture(nil, "OVERLAY")
        spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
        spark:SetBlendMode("ADD")
        spark:SetSize(BAR_W, 30)
        spark:SetRotation(math.pi / 2)
        spark:SetPoint("CENTER", bar:GetStatusBarTexture(), "TOP")
        bar:SetFrameLevel(button:GetFrameLevel() + 3)
        -- above the fill, so the border lightens its edges as in TBC
        local frame = CreateFrame("Frame", nil, button)
        frame:SetAllPoints(button)
        frame:SetFrameLevel(button:GetFrameLevel() + 4)
        border(frame, 0.45)
        button:SetDurationBar(bar, { direction = Enum.StatusBarTimerDirection.RemainingTime })
        if stacks then
            pips(button, stacks.max, stacks.w, stacks.h, stacks.atlas or PIP_ATLAS, stacks.tint)
        end
    end)
end

local function healthBars()
    local content = PlayerFrame.PlayerFrameContent
    local main = content and content.PlayerFrameContentMain
    return main and main.HealthBarsContainer
end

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
            round:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask",
                "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            round:SetAllPoints(icon)
            icon:AddMaskTexture(round)
            button:SetIcon(icon)
            fadeIn(button)
        end)
    end
end

-- An icon only while none of the spells is on the player. A one-frame aura
-- group sizes its container to the button while a buff is there and
-- shrinks to 1x1 without it; a clip frame starting at the container's
-- right edge then spans the slot and shows the icon.
local function whenMissing(frame, ids, show)
    local w, h = frame:GetSize()
    local c = CreateFrame("AuraContainer", nil, frame, "CustomAuraContainerTemplate")
    c:SetEnabled(false)
    c:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    c:SetSize(1, 1)
    c:SetPoint("TOPLEFT", frame, "TOPLEFT")
    pcall(c.EnableMouse, c, false)
    c:AddAuraGroup("present", "HELPFUL", {
        maxFrameCount = 1,
        candidateFilters = { includeSpellIDs = spellSet(ids) },
        layout = { elementWidth = w + 1, elementHeight = h },
        initializeFrame = function(button)
            button:SetSize(w + 1, h)
            button:EnableMouse(false)
        end,
    })
    c:SetUnit("player")
    c:SetEnabled(true)
    local clip = CreateFrame("Frame", nil, frame, "DisableUntrustedLayoutScriptsTemplate")
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT", c, "TOPRIGHT", -1, 0)
    clip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT")
    show(clip, frame)
end

local function pulse(region)
    local group = region:CreateAnimationGroup()
    group:SetLooping("BOUNCE")
    local alpha = group:CreateAnimation("Alpha")
    alpha:SetFromAlpha(1)
    alpha:SetToAlpha(0.35)
    alpha:SetDuration(0.8)
    group:Play()
end

-- An icon in Blizzard's proc glow, as the missing buffs had in TBC.
local function procIcon(parent, cell, texture, size)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetPoint("CENTER", cell, "CENTER")
    icon:SetTexture(texture)
    local glow = CreateFrame("Frame", nil, parent, "ActionButtonSpellAlertTemplate")
    glow:SetSize(size * 1.4, size * 1.4)
    glow:SetPoint("CENTER", icon, "CENTER")
    glow.ProcStartFlipbook:SetAlpha(0)
    glow.animationPlaying = true -- the template restarts the loop on show
    glow:Show()
    glow.ProcLoop:Play()
end

-- What isn't a buff (items, pet, weapon enchant) is plain addon state:
-- the cell shows while missing() says so. A secret answer keeps the last
-- state, so the icon never flickers on what can't be known in combat; the
-- end of combat asks again.
local function whenTrue(cell, entry, show)
    local holder = CreateFrame("Frame", nil, cell)
    holder:SetAllPoints(cell)
    show(holder, cell)
    local function update()
        local ok, missing = pcall(entry.missing)
        if not ok or (issecretvalue and issecretvalue(missing)) then return end
        holder:SetShown(missing and true or false)
    end
    local events = CreateFrame("Frame", nil, cell)
    for _, event in ipairs(entry.events) do
        if event:find("^UNIT_") then
            events:RegisterUnitEvent(event, "player")
        else
            events:RegisterEvent(event)
        end
    end
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", update)
    update()
end

-- Missing buffs: a row of icons above the PlayerFrame's left edge, growing
-- left, each in Blizzard's proc glow as in TBC. Places are fixed: which
-- icon shows depends on secret state, so the row can't close its gaps.
-- The cell is larger than the icon, so the clip leaves room for the glow.
-- An entry is a buff ({ ids }) or a check ({ missing, events, icon }).
-- When reminders only nag, as the TBC WeakAuras' load conditions had it:
-- missing buffs not while dead, mounted, on a flight path or in a capital
-- city; the aura glow only not while dead. Alpha, not Hide: the cells hold
-- Blizzard's containers.
local CAPITALS = {
    ["Stormwind City"] = true, ["Ironforge"] = true, ["Darnassus"] = true,
    ["The Exodar"] = true, ["Orgrimmar"] = true, ["Thunder Bluff"] = true,
    ["Undercity"] = true, ["Silvermoon City"] = true, ["Shattrath City"] = true,
}

local function quiet(deathOnly)
    if UnitIsDeadOrGhost("player") then return true end
    if deathOnly then return false end
    return IsMounted() or UnitOnTaxi("player") or CAPITALS[GetRealZoneText()] or false
end

local function hideWhenQuiet(frame, deathOnly)
    local watch = CreateFrame("Frame", nil, frame)
    local function update() frame:SetAlpha(quiet(deathOnly) and 0 or 1) end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE",
        "PLAYER_UNGHOST", "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_CONTROL_LOST",
        "PLAYER_CONTROL_GAINED", "ZONE_CHANGED_NEW_AREA" }) do
        watch:RegisterEvent(event)
    end
    -- the taxi flag may follow the control event by a moment
    watch:SetScript("OnEvent", function() update(); C_Timer.After(0.5, update) end)
    update()
end

local function missingBuffs(entries)
    local size, space, pad = 40, 8, 10
    for i, entry in ipairs(entries) do
        local f = CreateFrame("Frame", nil, PlayerFrame)
        f:SetScale(SCALE)
        f:SetSize(size + 2 * pad, size + 2 * pad)
        -- the row's first place stays where it was; the steps shrink with it
        local bars = healthBars()
        if bars then
            f:SetPoint("CENTER", bars, "TOPLEFT", -146 / SCALE - (i - 1) * (size + space), 96 / SCALE)
        else
            f:SetPoint("CENTER", PlayerFrame, "TOPLEFT", -24 / SCALE - (i - 1) * (size + space), 50 / SCALE)
        end
        local texture = entry.icon or C_Spell.GetSpellTexture(entry.ids[1])
        local show = function(parent, cell) procIcon(parent, cell, texture, size) end
        if entry.ids then whenMissing(f, entry.ids, show) else whenTrue(f, entry, show) end
        hideWhenQuiet(f)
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

-- The target's creature type as a round badge at the TargetFrame's top
-- right corner. Creature type is secret for units that are neither player-
-- controlled nor in the group (SecretWhenUnitIdentityRestricted); the badge
-- hides then, since keeping it would show the previous target's type.
local CREATURE = { -- English client: UnitCreatureType names
    Beast = { atlas = "WildBattlePet", color = { 1, 0.09, 0 } },
    Demon = { atlas = "DemonInvasion5", color = { 1, 1, 1 }, add = true },
    Dragonkin = { atlas = "nameplates-icon-elite-silver", color = { 0, 1, 0.42 } },
    Elemental = { file = 166125, color = { 0.68, 0.17, 1 }, add = true },
    Giant = { file = "Interface\\PVPFrame\\Icons\\PVP-Banner-Emblem-34", color = { 0.78, 0.9, 1 }, add = true },
    Humanoid = { atlas = "charactercreate-gendericon-female", color = { 0.04, 0.8, 1 }, add = true },
    Mechanical = { atlas = "Mobile-Enginnering", color = { 0.83, 0.68, 0.67 }, add = true },
    Undead = { file = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", color = { 0.83, 0.49, 0.36 } },
}

-- The CREATURE entry of the target; false without one or while secret.
local function creatureKind()
    local name = UnitExists("target") and UnitCreatureType("target")
    if issecretvalue and issecretvalue(name) then return false end
    return CREATURE[name or ""] or false
end

local function creatureBadge()
    local badge = CreateFrame("Frame", "BoAurenCreature", TargetFrame)
    badge:SetSize(34, 34)
    -- on the portrait, so it follows the frame's size; measured on TBC shots
    local portrait = TargetFrame.TargetFrameContainer and TargetFrame.TargetFrameContainer.Portrait
    if portrait then
        badge:SetPoint("CENTER", portrait, "CENTER", 23, 42)
    else
        badge:SetPoint("CENTER", TargetFrame, "TOPRIGHT", -32, -6)
    end
    badge:SetFrameLevel(TargetFrame:GetFrameLevel() + 10)
    local disc = badge:CreateTexture(nil, "BACKGROUND")
    disc:SetSize(32, 32)
    disc:SetPoint("CENTER")
    disc:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    disc:SetVertexColor(0.145, 0.137, 0.11, 1)
    local ring = badge:CreateTexture(nil, "BORDER")
    ring:SetAllPoints(badge)
    ring:SetAtlas("MainPet-PetFamilyFrame")
    ring:SetDesaturated(true)
    local icon = badge:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("CENTER")
    icon:SetDesaturated(true)
    local function update()
        local kind = creatureKind()
        badge:SetShown(kind and true or false)
        if not kind then return end
        if kind.atlas then icon:SetAtlas(kind.atlas) else icon:SetTexture(kind.file) end
        icon:SetVertexColor(unpack(kind.color))
        icon:SetBlendMode(kind.add and "ADD" or "BLEND")
    end
    badge:RegisterEvent("PLAYER_TARGET_CHANGED")
    badge:RegisterUnitEvent("UNIT_NAME_UPDATE", "target")
    badge:SetScript("OnEvent", update)
    update()
end

-- Group buffs come from other players too, in ranks I may not know: the
-- spellbook gives my own ranks, these add the rest (Classic and TBC spell
-- IDs, from memory; an ID Forever lacks only never matches).
local RANKS = {
    fortitude = { 1243, 1244, 1245, 2791, 10937, 10938, 25389, 21562, 21564, 25392 },
    spirit = { 14752, 14818, 14819, 27841, 25312, 27681, 32999 },
    wild = { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 26990, 21849, 21850, 26991 },
    intellect = { 1459, 1460, 1461, 10156, 10157, 27126, 23028, 27127 },
}

-- item IDs, from the WeakAuras and from memory
local HEALTHSTONES = { 5512, 5511, 5509, 5510, 9421, 22103, 22104, 22105,
    19004, 19005, 19006, 19007, 19008, 19009, 19010, 19011, 19012, 19013 }
local MANA_GEMS = { 5514, 5513, 8007, 8008, 22044 }

local function concat(...)
    local out = {}
    for _, list in ipairs({ ... }) do
        for _, v in ipairs(list) do out[#out + 1] = v end
    end
    return out
end

local function noneInBags(items)
    return {
        icon = C_Item.GetItemIconByID(items[1]),
        events = { "BAG_UPDATE_DELAYED" },
        missing = function()
            for _, id in ipairs(items) do
                if C_Item.GetItemCount(id) > 0 then return false end
            end
            return true
        end,
    }
end

local function noPet(icon)
    return {
        icon = icon,
        events = { "UNIT_PET" },
        missing = function() return not UnitExists("pet") or UnitIsDead("pet") end,
    }
end

local function offHandWeapon()
    local id = GetInventoryItemID("player", INVSLOT_OFFHAND)
    local loc = id and select(4, C_Item.GetItemInfoInstant(id))
    return loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND"
end

-- A fishing pole needs no enchant: classID 2 (weapon), subclass 20.
local function fishingPole()
    local id = GetInventoryItemID("player", INVSLOT_MAINHAND)
    local class, subclass = select(6, C_Item.GetItemInfoInstant(id))
    return class == 2 and subclass == 20
end

-- A weapon without enchant (shaman imbues, rogue poisons); only with a
-- weapon in hand, not while fishing, and the off hand only where it counts.
local function noEnchant(icon, withOffHand)
    return {
        icon = icon,
        -- the events Blizzard's BuffFrame uses for its enchant icons
        events = { "WEAPON_ENCHANT_CHANGED", "WEAPON_SLOT_CHANGED" },
        missing = function()
            if not GetInventoryItemID("player", INVSLOT_MAINHAND) or fishingPole() then
                return false
            end
            local enchant = C_PaperDollInfo.GetTemporaryEnchantmentInfo
            return not enchant(INVSLOT_MAINHAND)
                or (withOffHand and offHandWeapon() and not enchant(INVSLOT_OFFHAND)) or false
        end,
    }
end

-- Missing buffs per class. Only what this character knows gets a place.
local function classMissing(class)
    local known = knownSpells(function() return true end)
    local function texture(name) return known[name] and C_Spell.GetSpellTexture(known[name][1]) end
    local function knowsAny(...)
        for _, name in ipairs({ ... }) do if known[name] then return name end end
    end
    local list = {}
    local function buff(ids) if #ids > 0 then list[#list + 1] = { ids = ids } end end
    local function check(entry) list[#list + 1] = entry end
    if class == "PRIEST" then
        if knowsAny("Power Word: Fortitude") then
            buff(concat(idsOf(known, "Power Word: Fortitude", "Prayer of Fortitude"), RANKS.fortitude))
        end
        buff(idsOf(known, "Inner Fire"))
        if knowsAny("Divine Spirit") then
            buff(concat(idsOf(known, "Divine Spirit", "Prayer of Spirit"), RANKS.spirit))
        end
    elseif class == "DRUID" then
        if knowsAny("Mark of the Wild") then
            buff(concat(idsOf(known, "Mark of the Wild", "Gift of the Wild"), RANKS.wild))
        end
    elseif class == "MAGE" then
        if knowsAny("Arcane Intellect") then
            buff(concat(idsOf(known, "Arcane Intellect", "Arcane Brilliance"), RANKS.intellect))
        end
        buff(idsOf(known, "Frost Armor", "Ice Armor", "Mage Armor", "Molten Armor"))
        if knowsAny("Conjure Mana Agate", "Conjure Mana Jade", "Conjure Mana Citrine",
                "Conjure Mana Ruby", "Conjure Mana Emerald") then
            check(noneInBags(MANA_GEMS))
        end
    elseif class == "WARLOCK" then
        buff(idsOf(known, "Demon Skin", "Demon Armor", "Fel Armor"))
        if knowsAny("Create Healthstone") then check(noneInBags(HEALTHSTONES)) end
        local summon = knowsAny("Summon Imp", "Summon Voidwalker", "Summon Succubus",
            "Summon Felhunter", "Summon Felguard")
        if summon then check(noPet(texture(summon))) end
    elseif class == "HUNTER" then
        local aspects = {}
        for name in pairs(known) do
            if name:find("^Aspect of") then aspects[#aspects + 1] = name end
        end
        table.sort(aspects)
        buff(idsOf(known, unpack(aspects)))
        if knowsAny("Call Pet") then check(noPet(texture("Call Pet"))) end
    elseif class == "SHAMAN" then
        local imbue = knowsAny("Rockbiter Weapon", "Flametongue Weapon", "Frostbrand Weapon",
            "Windfury Weapon")
        if imbue then check(noEnchant(texture(imbue), false)) end
    elseif class == "ROGUE" then
        if knowsAny("Poisons") then check(noEnchant(texture("Poisons"), true)) end
    end
    return list
end

-- Soul shards as five bowls under the portrait, as the TBC WeakAura had
-- them: bowl i is full with at least i shards, the first one shows the
-- count above five. Shards are items in Forever, so the count stays
-- readable in combat.
local SOUL_SHARD = 6265

local function soulShards()
    local portrait = PlayerFrame.PlayerFrameContainer and PlayerFrame.PlayerFrameContainer.PlayerPortrait
    local row = CreateFrame("Frame", "BoAurenShards", PlayerFrame)
    row:SetSize(4 * 11 + 20, 26)
    if portrait then
        row:SetPoint("CENTER", portrait, "BOTTOM", -1, -20)
    else
        row:SetPoint("CENTER", PlayerFrame, "BOTTOMLEFT", 58, 0)
    end
    row:SetFrameLevel(PlayerFrame:GetFrameLevel() + 10)
    -- the atlas the WeakAura used; the item icon if this client lacks it
    local atlas = C_Texture.GetAtlasInfo("Warlock-ReadyShard") ~= nil
    local full = {}
    for i = 1, 5 do
        local x = (i - 3) * 11
        -- the left bowl lies on top, so the full ones cover the empty ones
        local layer = (5 - i) * 2 - 4
        local empty = row:CreateTexture(nil, "ARTWORK", nil, layer)
        local fill = row:CreateTexture(nil, "ARTWORK", nil, layer + 1)
        if atlas then
            -- the WeakAura stretched the atlas to 17 x 22 at scale 1.2
            empty:SetAtlas("Warlock-EmptyShard")
            fill:SetAtlas("Warlock-ReadyShard")
            empty:SetSize(20, 26)
            -- its offset 1 grows the full bowl on each side (area anchoring)
            fill:SetSize(22, 29)
        else
            local icon = C_Item.GetItemIconByID(SOUL_SHARD)
            empty:SetTexture(icon)
            empty:SetDesaturated(true)
            empty:SetVertexColor(0.3, 0.3, 0.3)
            fill:SetTexture(icon)
            empty:SetSize(11, 11)
            fill:SetSize(11, 11)
        end
        empty:SetPoint("CENTER", row, "CENTER", x, 0)
        fill:SetPoint("CENTER", row, "CENTER", x, 0)
        full[i] = fill
    end
    local count = row:CreateFontString(nil, "OVERLAY")
    count:SetFont(STANDARD_TEXT_FONT, 15, "THICKOUTLINE")
    count:SetPoint("CENTER", full[1], "CENTER", 0, 2)
    local function update()
        local n = C_Item.GetItemCount(SOUL_SHARD)
        for i = 1, 5 do full[i]:SetShown(n >= i) end
        count:SetText(n)
        count:SetShown(n > 5)
    end
    row:RegisterEvent("BAG_UPDATE_DELAYED")
    row:RegisterEvent("PLAYER_ENTERING_WORLD")
    row:SetScript("OnEvent", update)
    update()
end

-- Each part on its own: one that the client refuses must not take the
-- others down, and must say so.
local function run(name, fn)
    local ok, err = pcall(fn)
    if not ok then print(PREFIX .. "|cffff6666" .. name .. " failed|r: " .. tostring(err)) end
end

local function build()
    run("creature badge", creatureBadge) -- every class
    local class = select(2, UnitClass("player"))
    if class ~= "PALADIN" then
        run("missing buffs", function() missingBuffs(classMissing(class)) end)
        if class == "WARLOCK" then run("soul shards", soulShards) end
        return
    end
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
    run("missing buffs", function() missingBuffs(missing) end)
    run("aura missing", function() if next(auras) then auraMissing(allIds(auras)) end end)
    run("aura bar", function() if next(auras) then barOnlyWithoutAura(StanceBar) end end)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self)
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    self:UnregisterAllEvents()
    build()
end)

-- the pure parts, for tools/auren-smoke.lua
ns.test = { classMissing = classMissing, noEnchant = noEnchant, whenTrue = whenTrue,
    creatureKind = creatureKind, barOnlyWithoutAura = barOnlyWithoutAura }
