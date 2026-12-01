-- Keeps the mouse cursor hidden after an /equip macro (0B Weapons, the
-- fishing pole macros). Measured (Bo_Probe watch, 2 Dec): across an equipment
-- change freelook stays on, but gamepad cursor control flips from off to on
-- (2 of 4 equips, right after the change or 0.3 s later), which shows the
-- mouse cursor while Bo plays with the gamepad.
-- If cursor control was off before the change and is on now, with an empty
-- cursor, it is switched off again, now and after the later delays. If it was
-- on before (Bo uses the cursor, say in the bags) it stays on.
-- "Before" is a cheap sample: every SAMPLE seconds, while the cursor is
-- empty and for FREEZE seconds after the last cursor or equipment event, so
-- a change the item on the cursor causes never counts as "before".
local SAMPLE, FREEZE = 0.25, 1
local RECHECKS = { 0.2, 0.5 }

if not (IsGamePadCursorControlEnabled and SetGamePadCursorControl) then return end

local wasOff, frozenUntil = false, 0

local function hideAgain()
    if wasOff and IsGamePadCursorControlEnabled() and not GetCursorInfo() then
        pcall(SetGamePadCursorControl, false) -- in combat too; a refusal is no error
    end
end

C_Timer.NewTicker(SAMPLE, function()
    if GetTime() >= frozenUntil and not GetCursorInfo() then
        wasOff = not IsGamePadCursorControlEnabled()
    end
end)

local frame = CreateFrame("Frame")
frame:RegisterEvent("CURSOR_CHANGED")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:SetScript("OnEvent", function(_, event)
    frozenUntil = GetTime() + FREEZE
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        hideAgain()
        for _, delay in ipairs(RECHECKS) do C_Timer.After(delay, hideAgain) end
    end
end)
