local frame = CreateFrame("frame", "Bo_BuffCollapse")

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        BuffFrame.SetBuffsExpandedState(BuffFrame, false)

        -- local sf = CreateFrame("frame", "BuffCollapse_secure", nil, "SecureHandlerBaseTemplate")
        -- sf:SetFrameRef("b", BuffFrame)
        -- sf:Execute([[
        --     local b = self:GetFrameRef("b")
        --     b:CallMethod("SetBuffsExpandedState", false)
        -- ]])
            --b:CallMethod("SetBuffsExpandedState", false)
        -- BuffFrame.CollapseAndExpandButton:SetChecked(false)
        -- BuffFrame.CollapseAndExpandButton:OnClick()
    end
end)
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
