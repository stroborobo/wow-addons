-- Keeps the mouse cursor hidden after an /equip macro (0B Weapons, the
-- fishing pole macros). Unverified guess: /equip puts the item on the cursor
-- for a moment and the client then turns gamepad freelook off, which shows
-- the mouse cursor while Bo plays with the gamepad. Bo_Probe's watch topic
-- "equipcursor" measures it.
-- Freelook is on only while the gamepad drives; if it was off before the
-- equipment change (Bo uses the mouse, say in the bags) it stays off.
-- "Before" is a cheap sample: every SAMPLE seconds, while the cursor is
-- empty and for FREEZE seconds after the last cursor or equipment event, so
-- a change the item on the cursor causes never counts as "before".
local SAMPLE, FREEZE, RECHECK = 0.25, 1, 0.2

if not (IsGamePadFreelookEnabled and SetGamePadFreeLook) then return end

local wasOn, frozenUntil = false, 0

local function hideAgain()
    if wasOn and not IsGamePadFreelookEnabled() and not GetCursorInfo() then
        pcall(SetGamePadFreeLook, true) -- combat: unmeasured, a refusal is no error
    end
end

C_Timer.NewTicker(SAMPLE, function()
    if GetTime() >= frozenUntil and not GetCursorInfo() then
        wasOn = IsGamePadFreelookEnabled() and true or false
    end
end)

local frame = CreateFrame("Frame")
frame:RegisterEvent("CURSOR_CHANGED")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:SetScript("OnEvent", function(_, event)
    frozenUntil = GetTime() + FREEZE
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        hideAgain()
        C_Timer.After(RECHECK, hideAgain) -- the client may switch it off a moment later
    end
end)
