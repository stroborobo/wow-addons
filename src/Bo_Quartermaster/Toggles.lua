-- Toggle buttons: one press casts a buff, the next cancels it, in combat
-- too. A macro can't ask whether a buff is up and an addon can't edit macros
-- in combat, so a secure button flips its own macro text on each press; the
-- class macro only does "/click BoQuToggle<initials>", e.g. BoQuToggleRF
-- (make-macros.py, TOGGLES; BoQu: the addon's short prefix, for names a
-- macro has to spell out).
--
-- In combat the button counts presses and can't see the buff (the secure
-- code has no aura access, no clock): a press that fails (no mana, global
-- cooldown) leaves it one step off until combat ends. Harmless: casting an
-- active buff refreshes it, cancelling a missing one does nothing, so it
-- costs a press at most. Out of combat it follows the real buff again.
local _, ns = ...

local TOGGLES = { "Righteous Fury" }

local header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
local buttons = {} -- spell -> button

-- After the action ran, the next press does the other thing. Only the
-- release acts (useOnKeyDown false), so only the release flips.
local FLIP = [[
    if not down then
        local castNext = self:GetAttribute("macrotext") == self:GetAttribute("cancel-text")
        self:SetAttribute("macrotext", self:GetAttribute(castNext and "cast-text" or "cancel-text"))
    end
]]

for _, spell in ipairs(TOGGLES) do
    local initials = spell:gsub("(%a)%a*%W*", "%1")
    local b = CreateFrame("Button", "BoQuToggle" .. initials, UIParent,
        "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("type", "macro")
    b:SetAttribute("cast-text", "/cast " .. spell)
    b:SetAttribute("cancel-text", "/cancelaura " .. spell)
    b:SetAttribute("macrotext", "/cast " .. spell)
    -- the post body runs only when the pre body returns a message
    header:WrapScript(b, "OnClick", "return nil, true", FLIP)
    buttons[spell] = b
end

-- true or false; nil while auras are secret
local function hasBuff(spell)
    local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", spell, "HELPFUL")
    if ok then return aura ~= nil end
end

local function sync()
    if InCombatLockdown() then return end
    for spell, b in pairs(buttons) do
        local up = hasBuff(spell)
        if up ~= nil then
            b:SetAttribute("macrotext", b:GetAttribute(up and "cancel-text" or "cast-text"))
        end
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterUnitEvent("UNIT_AURA", "player")
frame:SetScript("OnEvent", sync)
