-- Glam's building blocks for displays that work in combat. In combat Forever
-- hides aura data from addons (secret values), so nothing here reads a buff:
-- the widgets hand Blizzard's aura containers our own frames, and Blizzard's
-- secure code fills them. The class files say what to show; these say how.
local _, ns = ...

local PIP_ATLAS = "groupfinder-icon-role-micro-tank"
local BAR_W, BAR_H = 10, 125
local PIP_STEP = 12
-- the pip atlas draws smaller in Forever than in TBC; measured on screenshots
local PIP_ZOOM = 1.3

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

-- The setup every aura container shares: made while disabled (the client
-- wants changes with the container off), no aura processing of our own, no
-- mouse. place(c) positions it, add(c) adds its aura slot or group; then it
-- is bound to the player and enabled.
local function container(parent, place, add)
    local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
    c:SetEnabled(false)
    c:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    place(c)
    pcall(c.EnableMouse, c, false)
    add(c)
    c:SetUnit("player")
    c:SetEnabled(true)
    return c
end

-- One aura slot covering `frame`: the button exists only while one of the
-- spells is on the player. `build(button)` adds the widgets and binds them.
local function slot(frame, ids, build)
    return container(frame, function(c) c:SetAllPoints(frame) end, function(c)
        c:AddAuraSlot("aura", "HELPFUL", {
            candidateFilters = { includeSpellIDs = spellSet(ids) },
            initializeFrame = function(button)
                button:SetAllPoints(c)
                button:EnableMouse(false)
                build(button)
            end,
        })
    end)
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

-- An icon only while none of the spells is on the player. A one-frame aura
-- group sizes its container to the button while a buff is there and
-- shrinks to 1x1 without it; a clip frame starting at the container's
-- right edge then spans the slot and shows the icon.
local function whenMissing(frame, ids, show)
    local w, h = frame:GetSize()
    local c = container(frame, function(c)
        c:SetSize(1, 1)
        c:SetPoint("TOPLEFT", frame, "TOPLEFT")
    end, function(c)
        c:AddAuraGroup("present", "HELPFUL", {
            maxFrameCount = 1,
            candidateFilters = { includeSpellIDs = spellSet(ids) },
            layout = { elementWidth = w + 1, elementHeight = h },
            initializeFrame = function(button)
                button:SetSize(w + 1, h)
                button:EnableMouse(false)
            end,
        })
    end)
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
        if not ok or BoCore.isSecret(missing) then return end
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
-- missing buffs not while dead, mounted, on a flight path, in a capital
-- city or without a weapon or shield equipped (fishing); the aura glow only not while dead. Alpha, not Hide: the cells hold
-- Blizzard's containers.
local CAPITALS = {
    ["Stormwind City"] = true, ["Ironforge"] = true, ["Darnassus"] = true,
    ["The Exodar"] = true, ["Orgrimmar"] = true, ["Thunder Bluff"] = true,
    ["Undercity"] = true, ["Silvermoon City"] = true, ["Shattrath City"] = true,
}

-- classID and subclassID of what sits in an equipment slot.
local function itemClass(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local class, subclass = select(6, C_Item.GetItemInfoInstant(id))
    return class, subclass
end

-- classID 2 is weapons, subclass 20 the fishing pole; classID 4 armor,
-- subclass 6 shields.
local function fishingPole()
    local class, subclass = itemClass(INVSLOT_MAINHAND)
    return class == 2 and subclass == 20
end

local function isWeapon(slot)
    local class, subclass = itemClass(slot)
    return class == 2 and type(subclass) == "number" and subclass <= 19
end

-- The TBC WeakAuras' shared load condition was "item type equipped" 1030 and
-- 512..531 (classID * 256 + subclass): every weapon subclass but the fishing
-- pole, or a shield. Without one of those (a pole, or empty hands) the missing
-- buffs stayed quiet.
local function armed()
    if isWeapon(INVSLOT_MAINHAND) or isWeapon(INVSLOT_OFFHAND) then return true end
    local class, subclass = itemClass(INVSLOT_OFFHAND)
    return class == 4 and subclass == 6
end

local function quiet(deathOnly)
    if UnitIsDeadOrGhost("player") then return true end
    if deathOnly then return false end
    return IsMounted() or UnitOnTaxi("player") or CAPITALS[GetRealZoneText()] or not armed()
end

local function hideWhenQuiet(frame, deathOnly)
    local watch = CreateFrame("Frame", nil, frame)
    local function update() frame:SetAlpha(quiet(deathOnly) and 0 or 1) end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_DEAD", "PLAYER_ALIVE",
        "PLAYER_UNGHOST", "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_CONTROL_LOST",
        "PLAYER_CONTROL_GAINED", "ZONE_CHANGED_NEW_AREA", "PLAYER_EQUIPMENT_CHANGED" }) do
        watch:RegisterEvent(event)
    end
    -- the taxi flag may follow the control event by a moment
    watch:SetScript("OnEvent", function() update(); C_Timer.After(0.5, update) end)
    update()
end

ns.BAR_W, ns.BAR_H = BAR_W, BAR_H
ns.container, ns.slot, ns.whenMissing, ns.whenTrue = container, slot, whenMissing, whenTrue
ns.timerBar, ns.pips, ns.border, ns.fadeIn = timerBar, pips, border, fadeIn
ns.pulse, ns.procIcon, ns.hideWhenQuiet, ns.fishingPole = pulse, procIcon, hideWhenQuiet, fishingPole
