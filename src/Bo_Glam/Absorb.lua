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
local TEXT_KEYS = { "TextString", "LeftText", "RightText" }

-- Does the client know this file? A client without the lookup can't tell;
-- then Blizzard's own files are trusted.
local function hasFile(path)
    if type(GetFileIDFromPath) ~= "function" then return true end
    local ok, id = pcall(GetFileIDFromPath, path)
    return not ok or (type(id) == "number" and id > 0)
end

-- Moves a font string onto `overlay`, keeping its anchors to `container`.
local function lift(text, container, overlay)
    local points = {}
    for i = 1, text:GetNumPoints() do
        local point, relative, relativePoint, x, y = text:GetPoint(i)
        points[i] = { point, relative or container, relativePoint, x, y }
    end
    text:SetParent(overlay)
    text:ClearAllPoints()
    for _, p in ipairs(points) do text:SetPoint(unpack(p)) end
end

local function liftNumbers(bars, bar)
    local health = bars.HealthBar
    if not health then return end
    local overlay = CreateFrame("Frame", "BoGlamAbsorbText", bars)
    overlay:SetAllPoints(bars)
    overlay:SetFrameLevel(bar:GetFrameLevel() + 1)
    overlay:EnableMouse(false)
    for _, key in ipairs(TEXT_KEYS) do
        if health[key] then lift(health[key], bars, overlay) end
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
    bar:SetAllPoints(bars)
    bar:SetFrameLevel(bars:GetFrameLevel() + 3)
    bar:EnableMouse(false)
    bar:SetReverseFill(true)
    bar:SetAlpha(ALPHA)
    if hasFile(FILL) then
        bar:SetStatusBarTexture(FILL)
        if hasFile(OVERLAY) then
            local overlay = bar:CreateTexture(nil, "ARTWORK", nil, 1)
            overlay:SetAllPoints(bar:GetStatusBarTexture())
            overlay:SetTexture(OVERLAY, true, true) -- tiled both ways, as Blizzard's
        end
    else
        print(PREFIX .. "shield bar: this client lacks " .. FILL .. ", plain fill instead")
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:GetStatusBarTexture():SetVertexColor(unpack(FALLBACK))
    end

    local lifted, err = pcall(liftNumbers, bars, bar)
    if not lifted then print(PREFIX .. "shield bar: the health numbers stay under it: " .. tostring(err)) end

    local failed = false
    local function update()
        local ok, err = pcall(function()
            bar:SetMinMaxValues(0, UnitHealthMax("player"))
            bar:SetValue(UnitGetTotalAbsorbs("player"))
        end)
        if not ok and not failed then
            failed = true
            print(PREFIX .. "shield bar: " .. tostring(err))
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
