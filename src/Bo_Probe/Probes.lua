-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login and on /probe; log(...) writes one line into BoProbeDB.
local _, ns = ...

ns.add("client", function(log)
    log("build", GetBuildInfo())
    log("project", WOW_PROJECT_ID, "gamepad", C_GamePad and C_GamePad.IsEnabled and C_GamePad.IsEnabled())
end)

-- OPie ring on Forever: does OPie's camera lock run, and where do gamepad
-- presses go while a ring is open? Starts only on /probe, records 30 s.
local TRACE_SECONDS = 30
local hooked = false
local clickHooked = {}
-- Hooks outlive the run that installed them (one install per UI load), so
-- they write to the log of whichever run is current.
local current = function() end

local function chord(button)
    return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
        .. (IsShiftKeyDown() and "SHIFT-" or "") .. button
end

ns.add("ring", function(log, run)
    if run.trigger ~= "slash" then
        return
    end
    current = log
    log("tracing " .. TRACE_SECONDS .. " s: open the ring, move the camera stick, press D-pad down")

    -- Post-hooks only observe; they run after the original call.
    if not hooked then
        hooked = true
        -- Run 4 showed OPie setting the yaw to 0 while GetCVar kept 1.75:
        -- read the value right after the set to see whether it sticks.
        hooksecurefunc("SetCVar", function(name, value)
            if tostring(name):find("GamePad") then current("SetCVar", name, value, "now", GetCVar(name)) end
        end)
        hooksecurefunc(C_CVar, "SetCVar", function(name, value)
            if tostring(name):find("GamePad") then current("C_CVar.SetCVar", name, value, "now", GetCVar(name)) end
        end)
        for _, fn in ipairs({ "SetGamePadFreeLook", "SetGamePadCursorControl", "MouselookStop" }) do
            if _G[fn] then
                hooksecurefunc(fn, function(...) current(fn, ...) end)
            else
                log("missing", fn)
            end
        end
    end

    for _, name in ipairs({ "GamePadCameraYawSpeed", "GamePadCameraPitchSpeed" }) do
        log("info " .. name, "value,default,serverAccount,serverChar,locked,secure,readOnly",
            C_CVar.GetCVarInfo(name))
    end

    ns.trace(log, { "CVAR_UPDATE", "MODIFIER_STATE_CHANGED", "GAME_PAD_ACTIVE_CHANGED", "UPDATE_BINDINGS" }, TRACE_SECONDS)

    -- Sees each gamepad press and passes it on (propagate), so play keeps
    -- working; logs the chord and what the binding system would run for it.
    local buttons = CreateFrame("Frame")
    buttons:EnableGamePadButton(true)
    buttons:SetPropagateKeyboardInput(true)
    buttons:SetScript("OnGamePadButtonDown", function(_, button)
        local c = chord(button)
        local action = GetBindingAction(c, true)
        log("down", c, action)
        -- Does OPie's button get the click its binding names? OPie's button
        -- names change per load, so hook each one on its first press.
        local target = action and action:match("^CLICK ([^:]+):")
        local frame = target and _G[target]
        if frame and not clickHooked[frame] and frame.HookScript then
            clickHooked[frame] = true
            frame:HookScript("OnClick", function(_, mouseButton, isDown)
                current("OnClick", target, mouseButton, isDown)
            end)
            log("hooked OnClick", target)
        end
    end)
    buttons:SetScript("OnGamePadButtonUp", function(_, button)
        log("up", button)
    end)
    C_Timer.After(TRACE_SECONDS, function()
        buttons:EnableGamePadButton(false)
        buttons:SetScript("OnGamePadButtonDown", nil)
        buttons:SetScript("OnGamePadButtonUp", nil)
    end)

    -- Logs camera speed and freelook only when they change.
    local last
    ns.sample(log, 0.25, TRACE_SECONDS, function(sampleLog)
        -- OPie's secure slice pick uses the stick only while the cursor sits
        -- exactly at (0.5, CursorCenteredYPos); otherwise it reads the mouse.
        local cx, cy = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        local now = string.format("yaw=%s pitch=%s freelook=%s cursorctl=%s cursor=%.6f,%.6f centeredY=%s",
            GetCVar("GamePadCameraYawSpeed"), GetCVar("GamePadCameraPitchSpeed"),
            tostring(IsGamePadFreelookEnabled and IsGamePadFreelookEnabled()),
            tostring(IsGamePadCursorControlEnabled and IsGamePadCursorControlEnabled()),
            cx / (UIParent:GetWidth() * scale), cy / (UIParent:GetHeight() * scale),
            tostring(GetCVar("CursorCenteredYPos")))
        if now ~= last then
            last = now
            sampleLog(now)
        end
    end)
end)

-- Which gamepads does the client see, and what does it know about each? Used
-- to compare the virtual pad with a real one before changing GamePadBackend.
ns.add("devices", function(log)
    log("GamePadBackend", GetCVar("GamePadBackend"), "active", C_GamePad.GetActiveDeviceID(),
        "combined", C_GamePad.GetCombinedDeviceID())
    for _, id in ipairs(C_GamePad.GetAllDeviceIDs()) do
        local raw = C_GamePad.GetDeviceRawState(id)
        if raw then
            local fields = {}
            for k, v in pairs(raw) do
                fields[#fields + 1] = k .. "=" .. (type(v) == "table" and ("#" .. #v) or tostring(v))
            end
            table.sort(fields)
            log("device", id, table.concat(fields, " "))
        else
            log("device", id, "no raw state")
        end
    end
end)
