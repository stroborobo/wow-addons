-- MuteSoundFile is client-wide state that lasts until logout, and any addon can
-- undo it with UnmuteSoundFile. Immersion addons that zoom in and hide the UI
-- while talking to NPCs mute and unmute sounds themselves and end up
-- re-enabling these, so the mutes are re-applied on every target change, not
-- just once at login.
local sounds = {
    567520, -- INTERFACESOUND_LOSTTARGETUNIT
    567453, -- GAMETARGETHOSTILEUNIT
    567403, -- GAMETARGETNEUTRALUNIT
    562388, -- mTigerStand2A (big cat idle yawn)
}

local function MuteAll()
    for _, id in ipairs(sounds) do
        MuteSoundFile(id)
    end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", MuteAll)
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
