-- Widget method wrappers for wow-ui-sim. Runs in the simulator's secure
-- environment (TOC: UseSecureEnvironment), because Blizzard's secure code
-- calls these methods and checks issecure(): a wrapper from a normal addon
-- taints it ("Wrap frame cannot be used"). Globals set here stay in the
-- secure environment, so plain API fills live in !BoSimShim instead.

-- Widget script handling, where the simulator is stricter than the client.
-- Each widget type has its own method table, so every type is patched.
-- Names the client accepts (Probe "record": HasScript per type) but the
-- simulator rejects, and names addons spell in another case.
local CLIENT_ONLY_SCRIPTS = { OnGamePadButtonDown = true, OnGamePadButtonUp = true }
local CANONICAL = {}
for _, name in ipairs({ "OnHyperlinkClick", "OnHyperlinkEnter", "OnHyperlinkLeave",
    "OnGamePadButtonDown", "OnGamePadButtonUp", "OnGamePadStick" }) do
    CANONICAL[name:lower()] = name
end
-- Handlers for client-only scripts live here and never fire: the simulator
-- has no gamepad input, so this only lets addons load.
local stored = setmetatable({}, { __mode = "k" })

local function patchScripts(index)
    local hasScript, setScript, getScript, hookScript =
        index.HasScript, index.SetScript, index.GetScript, index.HookScript
    if not (hasScript and setScript) or index.__boSimShim then
        return
    end
    index.__boSimShim = true
    local function canon(name)
        return type(name) == "string" and CANONICAL[name:lower()] or name
    end
    -- The client answers false for a non-string key; ConsolePort walks a
    -- frame with pairs(), which includes the frame's [0] userdata.
    index.HasScript = function(self, name)
        if type(name) ~= "string" then return false end
        name = canon(name)
        if CLIENT_ONLY_SCRIPTS[name] then return true end
        return hasScript(self, name)
    end
    index.SetScript = function(self, name, fn, ...)
        name = canon(name)
        if CLIENT_ONLY_SCRIPTS[name] and not hasScript(self, name) then
            stored[self] = stored[self] or {}
            stored[self][name] = fn
            return
        end
        return setScript(self, name, fn, ...)
    end
    if getScript then
        index.GetScript = function(self, name, ...)
            name = canon(name)
            if stored[self] and stored[self][name] ~= nil then return stored[self][name] end
            if CLIENT_ONLY_SCRIPTS[name] and not hasScript(self, name) then return nil end
            return getScript(self, name, ...)
        end
    end
    if hookScript then
        index.HookScript = function(self, name, fn, ...)
            name = canon(name)
            if CLIENT_ONLY_SCRIPTS[name] and not hasScript(self, name) then
                local prev = stored[self] and stored[self][name]
                stored[self] = stored[self] or {}
                stored[self][name] = prev and function(...) prev(...) fn(...) end or fn
                return
            end
            return hookScript(self, name, fn, ...)
        end
    end
end

local WIDGET_TYPES = { "Frame", "Button", "CheckButton", "EditBox", "ScrollFrame", "Slider",
    "StatusBar", "Cooldown", "GameTooltip", "MessageFrame", "ScrollingMessageFrame", "SimpleHTML",
    "ColorSelect", "Model", "PlayerModel", "DressUpModel", "CinematicModel", "TabardModel",
    "ModelScene", "MovieFrame", "Browser", "Checkout", "FogOfWarFrame", "UnitPositionFrame",
    "OffScreenFrame", "DropdownButton", "EventFrame", "EventButton", "EventEditBox" }
for _, kind in ipairs(WIDGET_TYPES) do
    local ok, frame = pcall(CreateFrame, kind)
    local mt = ok and frame and getmetatable(frame)
    if mt and type(mt.__index) == "table" then
        patchScripts(mt.__index)
    end
end
local probeHost = CreateFrame("Frame")
for _, region in ipairs({ probeHost:CreateTexture(), probeHost:CreateFontString(),
    probeHost:CreateAnimationGroup() }) do
    local mt = getmetatable(region)
    if mt and type(mt.__index) == "table" then
        patchScripts(mt.__index)
    end
end
