-- The target's creature type as a badge on every class; see below.
local _, ns = ...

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
    if BoCore.isSecret(name) then return false end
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
    disc:SetTexture(ns.MASK)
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

ns.creatureKind, ns.creatureBadge = creatureKind, creatureBadge
