-- Auren, prototype. In combat Forever hides aura data from addons (secret
-- values), so nothing here reads a buff. Blizzard's CustomAuraContainer
-- does: the addon names buffs by spell ID and hands over its own widgets,
-- Blizzard's secure code fills them and shows the button only while the
-- buff is there. Idea from Musca Auras (GPL-2); no code taken from it.
--
-- Prototype: several variants side by side, each labelled, to see in
-- combat which ones work. Containers are built out of combat only.

local PREFIX = "|cff88ccffAuren:|r "
local REDOUBT = 20128 -- the buff; the talent is 20127
local RIGHTEOUS_FURY = 25780
local PIP_ATLAS = "groupfinder-icon-role-micro-tank"
local MAX_PIPS = 5 -- Redoubt has 5 charges
local BAR_W, BAR_H = 10, 125 -- the WeakAuras bars
local PIP_W, PIP_H = 14, 16
local COLUMN = 34 -- space between variants

-- colours from the WeakAuras: top, bottom
local BLUE = { CreateColor(0.29, 0.73, 1, 1), CreateColor(0, 0.51, 1, 1) }
local YELLOW = { CreateColor(1, 1, 0.51, 1), CreateColor(1, 0.91, 0, 1) }

local root = CreateFrame("Frame", "BoAurenRoot", UIParent)
root:SetSize(1, 1)
root:SetPoint("CENTER", UIParent, "CENTER", 220, -60)

-- A labelled slot for one variant, column i, given size.
local function place(i, name, width, height)
    local f = CreateFrame("Frame", nil, root)
    f:SetSize(width, height)
    f:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", (i - 1) * COLUMN, 0)
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("TOP", f, "BOTTOM", 0, -2)
    text:SetText(name)
    return f
end

local function border(frame, alpha)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, 2 },
        { "TOPLEFT", "BOTTOMLEFT", 2, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 2, 0 } }) do
        local t = frame:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 1, 1, alpha)
        t:SetPoint(side[1])
        t:SetPoint(side[2])
        if side[3] > 0 then t:SetWidth(side[3]) else t:SetHeight(side[4]) end
    end
end

local function spellSet(ids)
    local set = {}
    for _, id in ipairs(ids) do set[id] = true end
    return set
end

-- One aura slot on `parent`: the button covers the parent and exists only
-- while one of the spells is on the player. `build(button)` adds the
-- widgets and binds them.
local function slot(parent, ids, build)
    local c = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
    c:SetEnabled(false) -- the client wants changes with the container off
    c:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    c:SetAllPoints(parent)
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

local function dimPip(button, offsetY)
    local t = button:CreateTexture(nil, "BACKGROUND")
    t:SetAtlas(PIP_ATLAS)
    t:SetSize(PIP_W, PIP_H)
    t:SetPoint("BOTTOM", button, "BOTTOM", 0, offsetY)
    t:SetDesaturated(true)
    t:SetAlpha(0.3)
    return t
end

local function brightPip(parent, anchor, offsetY)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetAtlas(PIP_ATLAS)
    t:SetSize(PIP_W, PIP_H)
    t:SetPoint("BOTTOM", anchor, "BOTTOM", 0, offsetY)
    return t
end

-- A: one container per pip. Blizzard shows an application bar only while
-- the stack count reaches its minimum, so pip k is a bar with minimum k
-- that only carries the pip texture.
local function variantGates(i)
    local f = place(i, "A", PIP_W, MAX_PIPS * PIP_H)
    for k = 1, MAX_PIPS do
        local cell = CreateFrame("Frame", nil, f)
        cell:SetSize(PIP_W, PIP_H)
        cell:SetPoint("BOTTOM", f, "BOTTOM", 0, (k - 1) * PIP_H)
        slot(cell, { REDOUBT }, function(button)
            dimPip(button, 0)
            local bar = CreateFrame("StatusBar", nil, button)
            bar:SetAllPoints(button)
            brightPip(bar, bar, 0)
            button:SetApplicationBar(bar, { minApplications = k, maxApplications = MAX_PIPS })
        end)
    end
end

-- B: one invisible bar grows with the stacks; a clip frame follows its
-- fill and reveals the bright pips stacked inside it.
local function variantClip(i)
    local f = place(i, "B", PIP_W, MAX_PIPS * PIP_H)
    slot(f, { REDOUBT }, function(button)
        local bar = CreateFrame("StatusBar", nil, button)
        bar:SetAllPoints(button)
        bar:SetOrientation("VERTICAL")
        bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        bar:GetStatusBarTexture():SetVertexColor(1, 1, 1, 0)
        local clip = CreateFrame("Frame", nil, button, "DisableUntrustedLayoutScriptsTemplate")
        clip:SetClipsChildren(true)
        clip:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT")
        clip:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
        clip:SetPoint("TOP", bar:GetStatusBarTexture(), "TOP")
        for k = 1, MAX_PIPS do
            dimPip(button, (k - 1) * PIP_H)
            brightPip(clip, button, (k - 1) * PIP_H)
        end
        button:SetApplicationBar(bar, { minApplications = 0, maxApplications = MAX_PIPS })
    end)
end

-- C: the stack count as text; a rule formatter turns each count into a
-- column of pip icons.
local function variantText(i)
    local f = place(i, "C", PIP_W + 4, MAX_PIPS * PIP_H)
    slot(f, { REDOUBT }, function(button)
        local fs = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("BOTTOM", button, "BOTTOM")
        fs:SetJustifyV("BOTTOM")
        local pip = "|A:" .. PIP_ATLAS .. ":" .. PIP_H .. ":" .. PIP_W .. "|a"
        local rules = { { threshold = 0, format = "" } }
        for k = 1, MAX_PIPS do
            rules[#rules + 1] = { threshold = k, format = strtrim(string.rep(pip .. "\n", k)) }
        end
        local formatter = C_StringUtil.CreateNumericRuleFormatter()
        formatter:SetBreakpoints(rules)
        button:SetApplicationCount(fs, { formatter = formatter })
    end)
end

-- D, E: a vertical timer bar in the WeakAuras look.
local function durationBar(i, name, ids, colors)
    local f = place(i, name, BAR_W, BAR_H)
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
        border(button, 0.45)
        button:SetDurationBar(bar, { direction = Enum.StatusBarTimerDirection.RemainingTime })
    end)
end

-- F: an icon only while the buff is missing. A one-frame aura group sizes
-- its container to the button while the buff is there and shrinks to 1x1
-- without it; a clip frame starting at the container's right edge then
-- spans the slot and shows the icon.
local function variantMissing(i, id)
    local size = 32
    local f = place(i, "F", size, size)
    local c = CreateFrame("AuraContainer", nil, f, "CustomAuraContainerTemplate")
    c:SetEnabled(false)
    c:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    c:SetSize(1, 1)
    c:SetPoint("TOPLEFT", f, "TOPLEFT")
    pcall(c.EnableMouse, c, false)
    c:AddAuraGroup("present", "HELPFUL", {
        maxFrameCount = 1,
        candidateFilters = { includeSpellIDs = spellSet({ id }) },
        layout = { elementWidth = size + 1, elementHeight = size },
        initializeFrame = function(button)
            button:SetSize(size + 1, size)
            button:EnableMouse(false)
        end,
    })
    c:SetUnit("player")
    c:SetEnabled(true)
    local clip = CreateFrame("Frame", nil, f, "DisableUntrustedLayoutScriptsTemplate")
    clip:SetClipsChildren(true)
    clip:SetPoint("TOPLEFT", c, "TOPRIGHT", -1, 0)
    clip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT")
    local icon = clip:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT")
    icon:SetTexture(C_Spell.GetSpellTexture(id))
end

-- Seal auras carry the seal's spell ID; the ranks this character knows.
local function sealIDs()
    local ids = {}
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if skill then
            for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(index, Enum.SpellBookSpellBank.Player)
                if info and info.spellID and info.name and info.name:find("^Seal of") then
                    ids[#ids + 1] = info.spellID
                end
            end
        end
    end
    return ids
end

-- Each variant on its own: one that the client refuses must not take the
-- others down, and must say so.
local function build()
    local variants = {
        { "A pips per container", function() variantGates(1) end },
        { "B pips by clip", function() variantClip(2) end },
        { "C pips as text", function() variantText(3) end },
        { "D Redoubt timer bar", function() durationBar(4, "D", { REDOUBT }, BLUE) end },
        { "E Seal timer bar", function() durationBar(5, "E", sealIDs(), YELLOW) end },
        { "F Righteous Fury missing", function() variantMissing(6, RIGHTEOUS_FURY) end },
    }
    for _, v in ipairs(variants) do
        local ok, err = pcall(v[2])
        if not ok then print(PREFIX .. "|cffff6666" .. v[1] .. " failed|r: " .. tostring(err)) end
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event)
    if InCombatLockdown() then
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    self:UnregisterAllEvents()
    build()
end)
