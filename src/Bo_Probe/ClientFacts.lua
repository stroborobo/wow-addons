-- The client facts themselves (engine: Facts.lua). Only definitions here, no
-- game calls at load: tools/client-facts.lua loads this file outside the game
-- to learn which facts exist. Each fact answers one question an agent would
-- otherwise guess at.
local _, ns = ...

local function exists(name) return type(_G[name]) == "function" end

-- Calls f and returns its first result, or "ERROR: text".
local function read(f, ...)
    local ok, value = pcall(f, ...)
    if ok then return value end
    return "ERROR: " .. tostring(value)
end

-- Runs one call on record's behalf and writes its outcome into answer:
-- answer[label] ("ok" or the error text), the blocked events it caused and
-- whether the client was in combat lockdown.
local function step(record, answer, label, f, ...)
    local before = #record.blocked
    local ok, err = pcall(f, ...)
    answer[label] = ok and "ok" or ("error: " .. tostring(err))
    answer[label .. ".blocked"] = #record.blocked - before
    answer[label .. ".lockdown"] = InCombatLockdown() and true or false
end

-- login ----------------------------------------------------------------------

ns.fact("icon-file-4644002", "login",
    "Does the client have icon file 4644002 (C_Texture.GetFilenameFromFileDataID answers with a name)?",
    function()
        if not (C_Texture and C_Texture.GetFilenameFromFileDataID) then
            return "C_Texture.GetFilenameFromFileDataID is missing"
        end
        local name = read(C_Texture.GetFilenameFromFileDataID, 4644002)
        return { has = type(name) == "string" and name ~= "" and not name:find("^ERROR"), filename = tostring(name) }
    end)

ns.fact("freelook-api", "login",
    "Do SetGamePadFreeLook, IsGamePadFreelookEnabled and IsGamePadCursorControlEnabled exist, and what do the getters say now?",
    function()
        return {
            SetGamePadFreeLook = exists("SetGamePadFreeLook"),
            IsGamePadFreelookEnabled = exists("IsGamePadFreelookEnabled"),
            IsGamePadCursorControlEnabled = exists("IsGamePadCursorControlEnabled"),
            freelookNow = exists("IsGamePadFreelookEnabled") and tostring(read(IsGamePadFreelookEnabled)) or "n/a",
            cursorControlNow = exists("IsGamePadCursorControlEnabled") and tostring(read(IsGamePadCursorControlEnabled)) or "n/a",
        }
    end)

ns.fact("cvar-gamepad-cursor", "login",
    "What are GamePadCursorAutoDisableSticks, GamePadCursorAutoEnable and GamePadCursorCentering set to?",
    function()
        local values = {}
        for _, name in ipairs({ "GamePadCursorAutoDisableSticks", "GamePadCursorAutoEnable", "GamePadCursorCentering" }) do
            values[name] = tostring(read(C_CVar.GetCVar, name))
        end
        return values
    end)

-- Only reads: no call into Blizzard's gamepad navigation.
ns.fact("blizzard-navigation", "login",
    "Which parts of Blizzard's gamepad navigation (SmartNavigation, GamepadMode) exist in this client?",
    function()
        local nav, mode = _G.SmartNavigation, _G.GamepadMode
        local manager = type(mode) == "table" and mode.FrameControlsManager or nil
        local names = {}
        if type(manager) == "table" then
            for k, v in pairs(manager) do
                if type(k) == "string" and type(v) == "function" then names[#names + 1] = k end
            end
            table.sort(names)
        end
        return {
            SmartNavigation = type(nav) == "table",
            GamepadMode = type(mode) == "table",
            ["SmartNavigation.SetTargetButtonForFrame"] = type(nav) == "table" and type(nav.SetTargetButtonForFrame) == "function",
            ["SmartNavigation.GetPanelInfo"] = type(nav) == "table" and type(nav.GetPanelInfo) == "function",
            ["GamepadMode.FrameControlsManager"] = type(manager),
            ["FrameControlsManager functions"] = table.concat(names, " "),
        }
    end)

-- combat ---------------------------------------------------------------------

-- Tiny, transparent, no mouse: the player never notices it.
ns.fact("own-frame-in-combat", "combat",
    "Does a plain, unprotected frame of the addon accept Show, Hide, SetPoint and SetSize in combat?",
    function(record, frame)
        local answer = { inCombat = InCombatLockdown() and true or false }
        step(record, answer, "SetPoint", frame.SetPoint, frame, "BOTTOMLEFT", UIParent, "BOTTOMLEFT", 1, 1)
        step(record, answer, "SetSize", frame.SetSize, frame, 2, 2)
        step(record, answer, "Show", frame.Show, frame)
        answer["Show.IsShown"] = frame:IsShown() and true or false
        step(record, answer, "Hide", frame.Hide, frame)
        answer["Hide.IsShown"] = frame:IsShown() and true or false
        return answer
    end,
    {
        setup = function()
            local frame = CreateFrame("Frame")
            frame:SetSize(1, 1)
            frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
            frame:SetAlpha(0)
            frame:EnableMouse(false)
            frame:Hide()
            return frame
        end,
    })

-- The button gets no type attribute out of combat and no mouse; in combat the
-- only attribute set is type = "macro" without a macro text, which does nothing.
ns.fact("secure-button-in-combat", "combat",
    "What happens to a hidden SecureActionButtonTemplate button on Show, Hide, SetPoint and SetAttribute in combat, and when a second one is created?",
    function(record, button)
        local answer = { inCombat = InCombatLockdown() and true or false }
        step(record, answer, "SetPoint", button.SetPoint, button, "BOTTOMLEFT", UIParent, "BOTTOMLEFT", -200, -200)
        step(record, answer, "SetAttribute", button.SetAttribute, button, "type", "macro")
        step(record, answer, "Show", button.Show, button)
        answer["Show.IsShown"] = button:IsShown() and true or false
        step(record, answer, "Hide", button.Hide, button)
        answer["Hide.IsShown"] = button:IsShown() and true or false
        step(record, answer, "CreateSecondButton", CreateFrame, "Button", nil, UIParent, "SecureActionButtonTemplate")
        return answer
    end,
    {
        setup = function()
            local button = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
            button:SetSize(1, 1)
            button:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -100, -100)
            button:SetAlpha(0)
            button:EnableMouse(false)
            button:Hide()
            return button
        end,
    })

-- press ----------------------------------------------------------------------

-- A named, hidden, plain (non-secure) Button of the addon that counts its
-- OnClick calls. This measures Button:Click() on such a button only. It says
-- nothing about a secure `/click` of Blizzard's protected buttons (the micro
-- buttons): `/click` is not in SlashCmdList (Blizzard registers it with
-- SlashCommandUtil.CheckAddSecureSlashCommand), so the slashClick half
-- reports "SlashCmdList.CLICK is missing" in Forever, by design.
ns.fact("click-hidden-button", "press",
    "Does Button:Click() on a loaded but hidden, plain (non-secure) Button run its OnClick, out of combat and in combat?",
    function(record, button)
        local answer = { inCombat = InCombatLockdown() and true or false }
        answer.hidden = not button:IsShown()
        local n = button.clicks
        step(record, answer, "Click", button.Click, button)
        answer["Click.ranOnClick"] = button.clicks == n + 1
        n = button.clicks
        local slash = _G.SlashCmdList and _G.SlashCmdList.CLICK
        if slash then
            step(record, answer, "slashClick", slash, "BoProbeHiddenButton")
            answer["slashClick.ranOnClick"] = button.clicks == n + 1
        else
            answer.slashClick = "SlashCmdList.CLICK is missing"
        end
        return answer
    end,
    {
        setup = function()
            local button = CreateFrame("Button", "BoProbeHiddenButton", UIParent)
            button.clicks = 0
            button:SetScript("OnClick", function(self) self.clicks = self.clicks + 1 end)
            button:SetSize(1, 1)
            button:Hide()
            return button
        end,
    })

ns.fact("gamepad-press-seen", "press",
    "Which button name does the first gamepad press bring, and is the listener still propagating?",
    function(_, _, ctx)
        return {
            button = tostring(ctx.button),
            inCombat = InCombatLockdown() and true or false,
            propagate = tostring(read(ctx.listener.GetPropagateKeyboardInput, ctx.listener)),
        }
    end)

-- Changes what the player sees once per session: the mouse cursor hides.
ns.fact("freelook-on-press", "press",
    "What do IsGamePadFreelookEnabled answer before, right after and 0.2 s after SetGamePadFreeLook(true), out of combat?",
    function(_, _, ctx)
        if not (exists("IsGamePadFreelookEnabled") and exists("SetGamePadFreeLook")) then
            return "skipped: SetGamePadFreeLook or IsGamePadFreelookEnabled is missing"
        end
        local before = IsGamePadFreelookEnabled()
        if before then return { skipped = "freelook was already on (mouse cursor not shown)", before = true } end
        local answer = { before = before }
        local ok, err = pcall(SetGamePadFreeLook, true)
        answer.call = ok and "ok" or ("error: " .. tostring(err))
        answer.right = tostring(read(IsGamePadFreelookEnabled))
        ctx.after(0.2, function()
            answer.after200ms = tostring(read(IsGamePadFreelookEnabled))
            return answer
        end)
        return answer
    end,
    { only = "out-of-combat" })
