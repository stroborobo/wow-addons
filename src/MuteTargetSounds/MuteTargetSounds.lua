local frame = CreateFrame("frame", "MuteTargetLost")

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_TARGET_CHANGED" then
        MuteSoundFile(567520) -- INTERFACESOUND_LOSTTARGETUNIT
        MuteSoundFile(567453) -- GAMETARGETHOSTILEUNIT
        MuteSoundFile(567403) -- GAMETARGETNEUTRALUNIT
    elseif event == "PLAYER_LOGIN" then
        MuteSoundFile(562388) -- mTigerStand2A (big cat idle yawn)
    end
end)
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("PLAYER_LOGIN")
