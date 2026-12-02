-- The shield on the PlayerFrame's health bar: a bar over the health bar that
-- fills from its right end leftwards, so the size of the shield shows while
-- health is full (Blizzard's own absorb bar only fills past the health).
-- Absorbs and health are secret values in Forever, also out of combat: they
-- are never compared, computed with or turned into text here, only handed
-- to the bar, which accepts them (SetMinMaxValues, SetValue). A zero absorb
-- simply draws nothing.
--
-- The health numbers are font strings of Blizzard's health bar container
-- (PlayerFrame.xml, layer OVERLAY of HealthBarsContainer), and our bar is a
-- frame above that container, so it would cover them. They are lifted onto
-- a frame of ours above the bar (SetParent, then anchored to the container
-- as before); Blizzard only calls SetText, Show and Hide on them afterwards.
local _, ns = ...

local PREFIX = "|cff88ccffGlam:|r "
-- Blizzard's own shield look (CompactUnitFrame, nameplates): the fill with
-- a tiled pattern on top
local FILL = "Interface\\RaidFrame\\Shield-Fill"
local OVERLAY = "Interface\\RaidFrame\\Shield-Overlay"
local FALLBACK = { 0.55, 0.8, 1, 0.9 } -- plain light blue if the client lacks the fill
local ALPHA = 0.8 -- the health under the shield stays visible

-- Does the client know this file? A client without the lookup can't tell;
-- then Blizzard's own files are trusted.
local function hasFile(path)
    if type(GetFileIDFromPath) ~= "function" then return true end
    local ok, id = pcall(GetFileIDFromPath, path)
    return not ok or (type(id) == "number" and id > 0)
end

-- Where Blizzard anchors the three numbers on the container (PlayerFrame.xml,
-- HealthBarText CENTER 0,0; LeftText LEFT 2,0; RightText RIGHT -2,0). Not
-- read back with GetPoint: it can return secret values, which SetPoint refuses.
local ANCHORS = {
    TextString = { "CENTER", 0, 0 },
    LeftText = { "LEFT", 2, 0 },
    RightText = { "RIGHT", -2, 0 },
}

-- Moves a font string onto `overlay`, anchored to `container` as before.
local function lift(text, container, overlay, anchor)
    text:SetParent(overlay)
    text:ClearAllPoints()
    text:SetPoint(anchor[1], container, anchor[1], anchor[2], anchor[3])
end

local function liftNumbers(bars, bar)
    local health = bars.HealthBar
    if not health then return end
    local overlay = CreateFrame("Frame", "BoGlamAbsorbText", bars)
    overlay:SetAllPoints(bars)
    overlay:SetFrameLevel(bar:GetFrameLevel() + 1)
    overlay:EnableMouse(false)
    for key, anchor in pairs(ANCHORS) do
        if health[key] then lift(health[key], bars, overlay, anchor) end
    end
end

local function build()
    local bars = ns.healthBars()
    if not bars then
        print(PREFIX .. "shield bar: no health bar found, not built")
        return
    end
    if not (UnitGetTotalAbsorbs and UnitHealthMax) then
        print(PREFIX .. "shield bar: this client has no absorb function, not built")
        return
    end
    local bar = CreateFrame("StatusBar", "BoGlamAbsorb", PlayerFrame)
    bar:SetAllPoints(bars.HealthBar or bars)
    bar:SetFrameLevel(bars:GetFrameLevel() + 3)
    bar:EnableMouse(false)
    bar:SetReverseFill(true)
    bar:SetAlpha(ALPHA)
    -- The health bar sticks out of its container and is cut to shape by the
    -- container's mask; the shield gets the same mask, so the corners match.
    local mask = bars.HealthBarMask
    local function masked(texture)
        if mask then texture:AddMaskTexture(mask) end
    end
    if hasFile(FILL) then
        bar:SetStatusBarTexture(FILL)
        if hasFile(OVERLAY) then
            local overlay = bar:CreateTexture(nil, "ARTWORK", nil, 1)
            overlay:SetAllPoints(bar:GetStatusBarTexture())
            overlay:SetTexture(OVERLAY, true, true) -- tiled both ways, as Blizzard's
            masked(overlay)
        end
    else
        print(PREFIX .. "shield bar: this client lacks " .. FILL .. ", plain fill instead")
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:GetStatusBarTexture():SetVertexColor(unpack(FALLBACK))
    end
    masked(bar:GetStatusBarTexture())

    local lifted, err = pcall(liftNumbers, bars, bar)
    if not lifted then ns.report("shield bar, lifting the health numbers", err) end

    local failed = false
    local function update()
        local ok, err = pcall(function()
            bar:SetMinMaxValues(0, UnitHealthMax("player"))
            bar:SetValue(UnitGetTotalAbsorbs("player"))
        end)
        if not ok and not failed then
            failed = true
            ns.report("shield bar", err)
        end
    end
    local events = CreateFrame("Frame", nil, bar)
    events:RegisterUnitEvent("UNIT_ABSORB_AMOUNT_CHANGED", "player")
    events:RegisterUnitEvent("UNIT_MAXHEALTH", "player")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", update)
    update()
end

ns.atLogin(build)
