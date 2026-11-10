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

-- Real-client answers for the simulator shim (sim/!BoSimShim) and for
-- comparing wow-ui-sim with the client: gamepad mappings and configs, the
-- APIs the shim fakes, widget methods and script types, and an inventory of
-- every API name. Only on /probe: one run is a few hundred KB of
-- SavedVariables, and it only reads (getters, hidden frames it creates).
local DUMP_DEPTH = 8

local function dump(value, depth)
    depth = depth or 0
    if type(value) == "string" then
        return string.format("%q", value)
    elseif type(value) ~= "table" then
        return tostring(value)
    elseif depth >= DUMP_DEPTH then
        return "{...}"
    end
    local parts = {}
    for k, v in pairs(value) do
        parts[#parts + 1] = "[" .. dump(k, DUMP_DEPTH) .. "]=" .. dump(v, depth + 1)
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
end

-- Keeps trailing nils, which {...} would drop.
local function pack(...)
    return { n = select("#", ...), ... }
end

-- Logs label plus every result of fn(...), or the error; never raises.
local function try(log, label, fn, ...)
    if type(fn) ~= "function" then
        log(label, "missing")
        return
    end
    local results = pack(pcall(fn, ...))
    if not results[1] then
        log(label, "ERROR", results[2])
        return
    end
    local out = {}
    for i = 2, results.n do
        out[#out + 1] = dump(results[i])
    end
    log(label, #out == 0 and "(no results)" or table.concat(out, "  "))
    return unpack(results, 2, results.n)
end

local function sortedKeys(tbl, wanted)
    local keys = {}
    for k, v in pairs(tbl) do
        if type(k) == "string" and (not wanted or type(v) == wanted) then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys)
    return keys
end

local function recordGamePad(log)
    local gp = C_GamePad
    log("C_GamePad functions", table.concat(sortedKeys(gp, "function"), " "))
    try(log, "IsEnabled", gp.IsEnabled)
    try(log, "GetActiveDeviceID", gp.GetActiveDeviceID)
    try(log, "GetCombinedDeviceID", gp.GetCombinedDeviceID)
    local ids = try(log, "GetAllDeviceIDs", gp.GetAllDeviceIDs) or {}
    local devices = {}
    for _, id in ipairs(ids) do devices[#devices + 1] = id end
    local combined = gp.GetCombinedDeviceID and gp.GetCombinedDeviceID()
    if combined then devices[#devices + 1] = combined end
    for _, id in ipairs(devices) do
        try(log, "GetDeviceRawState " .. id, gp.GetDeviceRawState, id)
        try(log, "GetDeviceMappedState " .. id, gp.GetDeviceMappedState, id)
        try(log, "GetPowerLevel " .. id, gp.GetPowerLevel, id)
        try(log, "GetLedColor " .. id, gp.GetLedColor, id)
    end
    try(log, "GetDeviceMappedState active", gp.GetDeviceMappedState, gp.GetActiveDeviceID and gp.GetActiveDeviceID())
    local configIDs = try(log, "GetAllConfigIDs", gp.GetAllConfigIDs) or {}
    for i, configID in ipairs(configIDs) do
        try(log, "GetConfig " .. i, gp.GetConfig, configID)
    end
    -- Index ranges are generous on purpose: the log shows where nil starts.
    for _, fn in ipairs({ "ButtonIndexToBinding", "ButtonIndexToConfigName", "AxisIndexToConfigName",
        "StickIndexToConfigName" }) do
        local out = {}
        for i = -1, 63 do
            local ok, a, b = pcall(gp[fn] or error, i)
            out[#out + 1] = i .. "=" .. (ok and (tostring(a) .. (b ~= nil and ("," .. tostring(b)) or "")) or "ERR")
        end
        log(fn, table.concat(out, " "))
    end
    if gp.ButtonIndexToBinding and gp.ButtonBindingToIndex then
        local out = {}
        for i = 0, 63 do
            local ok, binding = pcall(gp.ButtonIndexToBinding, i)
            if ok and binding then
                local ok2, back = pcall(gp.ButtonBindingToIndex, binding)
                out[#out + 1] = binding .. "=" .. (ok2 and tostring(back) or "ERR")
            end
        end
        for _, name in ipairs({ "PAD1", "PADLSHOULDER", "PADLTRIGGER", "PADDUP", "PADSYSTEM", "PADBACK",
            "PADFORWARD", "PADPADDLE1", "PADSOCIAL", "PADLSTICK", "NOTAPAD" }) do
            local ok, back = pcall(gp.ButtonBindingToIndex, name)
            out[#out + 1] = "asked " .. name .. "=" .. (ok and tostring(back) or "ERR")
        end
        log("ButtonBindingToIndex", table.concat(out, " "))
    end
    -- Gamepad and cursor CVars with their defaults.
    local cvars = {}
    if C_Console and C_Console.GetAllCommands then
        for _, cmd in ipairs(C_Console.GetAllCommands()) do
            local name = cmd.command
            if type(name) == "string" and (name:find("^GamePad") or name:find("Cursor") or name:find("^Gamepad")) then
                local value, default = C_CVar.GetCVar(name), C_CVar.GetCVarDefault(name)
                cvars[#cvars + 1] = name .. "=" .. tostring(value) .. (value ~= default and (" (default " .. tostring(default) .. ")") or "")
            end
        end
        table.sort(cvars)
    end
    log("gamepad cvars", #cvars > 0 and table.concat(cvars, " | ") or "C_Console.GetAllCommands missing")
    -- Bindings on pad buttons, as the binding system reports them.
    local pad = {}
    for i = 1, GetNumBindings() do
        local result = { GetBinding(i) }
        for k = 3, #result do
            if tostring(result[k]):find("PAD") then
                pad[#pad + 1] = tostring(result[k]) .. "=" .. tostring(result[1])
            end
        end
    end
    table.sort(pad)
    log("pad bindings", table.concat(pad, " | "))
end

local function recordShimmed(log)
    for _, atlas in ipairs({ "common-dropdown-classic-textholder", "common-dropdown-textholder",
        "common-dropdown-classic-b-button", "UI-HUD-ActionBar-IconFrame" }) do
        try(log, "GetAtlasElementID " .. atlas, C_Texture.GetAtlasElementID, atlas)
        try(log, "GetAtlasInfo " .. atlas, C_Texture.GetAtlasInfo, atlas)
    end
    for _, addon in ipairs({ "OPie", "ConsolePort", "Bo_Probe", "NoSuchAddon" }) do
        try(log, "GetAddOnInterfaceVersion " .. addon, C_AddOns.GetAddOnInterfaceVersion, addon)
        try(log, "GetAddOnMetadata Interface " .. addon, C_AddOns.GetAddOnMetadata, addon, "Interface")
    end
    try(log, "C_Loot.IsLegacyLootModeEnabled", C_Loot and C_Loot.IsLegacyLootModeEnabled)
    log("C_Loot functions", C_Loot and table.concat(sortedKeys(C_Loot, "function"), " ") or "no C_Loot")
    local click = _G.GetClickFrame
    for _, name in ipairs({ "UIParent", "NoSuchFrameName" }) do
        if click then
            local ok, frame = pcall(click, name)
            log("GetClickFrame " .. name, ok and (frame == _G[name] and "same as _G" or tostring(frame)) or "ERROR")
        else
            log("GetClickFrame", "missing")
        end
    end
    log("C_Widget functions", C_Widget and table.concat(sortedKeys(C_Widget, "function"), " ") or "no C_Widget")
    if C_Widget then
        try(log, "IsWidget UIParent", C_Widget.IsWidget, UIParent)
        try(log, "IsWidget table", C_Widget.IsWidget, {})
        try(log, "IsRenderableWidget UIParent", C_Widget.IsRenderableWidget, UIParent)
        try(log, "IsRenderableWidget AnimationGroup", C_Widget.IsRenderableWidget, UIParent:CreateAnimationGroup())
        try(log, "IsRenderableWidget table", C_Widget.IsRenderableWidget, {})
    end
end

local FRAME_TYPES = { "Frame", "Button", "CheckButton", "EditBox", "ScrollFrame", "Slider", "StatusBar",
    "Cooldown", "GameTooltip", "MessageFrame", "ScrollingMessageFrame", "SimpleHTML", "ColorSelect",
    "Model", "PlayerModel", "DressUpModel", "CinematicModel", "TabardModel", "ModelScene", "MovieFrame",
    "Browser", "Checkout", "FogOfWarFrame", "UnitPositionFrame", "OffScreenFrame", "DropdownButton",
    "EventFrame", "EventButton", "EventEditBox", "QuestPOIFrame", "ArchaeologyDigSiteFrame",
    "ScenarioPOIFrame" }

local SCRIPTS = { "OnLoad", "OnShow", "OnHide", "OnEvent", "OnUpdate", "OnSizeChanged", "OnAttributeChanged",
    "OnEnable", "OnDisable", "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp", "OnMouseWheel",
    "OnDragStart", "OnDragStop", "OnReceiveDrag", "OnKeyDown", "OnKeyUp", "OnChar", "OnGamePadButtonDown",
    "OnGamePadButtonUp", "OnGamePadStick", "OnClick", "PreClick", "PostClick", "OnDoubleClick",
    "OnTextChanged", "OnTextSet", "OnEnterPressed", "OnEscapePressed", "OnTabPressed", "OnSpacePressed",
    "OnArrowPressed", "OnEditFocusGained", "OnEditFocusLost", "OnCursorChanged", "OnInputLanguageChanged",
    "OnCharComposition", "OnValueChanged", "OnMinMaxChanged", "OnVerticalScroll", "OnHorizontalScroll",
    "OnScrollRangeChanged", "OnHyperlinkClick", "OnHyperlinkEnter", "OnHyperlinkLeave", "OnCooldownDone",
    "OnColorSelect", "OnTooltipCleared", "OnTooltipSetDefaultAnchor", "OnTooltipAddMoney",
    "OnTooltipSetItem", "OnTooltipSetUnit", "OnTooltipSetSpell", "OnUpdateModel", "OnModelLoaded",
    "OnAnimFinished", "OnAnimStarted", "OnDressModel", "OnMovieFinished", "OnMovieShowSubtitle",
    "OnMovieHideSubtitle", "OnExternalLink", "OnButtonUpdate", "OnError", "OnRequestNewSize",
    "OnPlay", "OnPause", "OnStop", "OnFinished", "OnLoop" }

local function methods(obj)
    local mt = getmetatable(obj)
    local index = mt and mt.__index
    return type(index) == "table" and sortedKeys(index, "function") or {}
end

local function scripts(obj)
    local out = {}
    for _, name in ipairs(SCRIPTS) do
        local ok, has = pcall(obj.HasScript, obj, name)
        if ok and has then out[#out + 1] = name end
    end
    return out
end

local function regionList(frame)
    local out = {}
    for _, region in ipairs({ frame:GetRegions() }) do
        local layer = region.GetDrawLayer and region:GetDrawLayer()
        out[#out + 1] = region:GetObjectType() .. "(" .. tostring(layer) .. ")"
    end
    return table.concat(out, " ")
end

-- "+name" for methods base lacks, "-name" for base methods list lacks.
local function difference(list, base)
    local out, have = {}, {}
    for _, m in ipairs(list) do
        have[m] = true
        if not base[m] then out[#out + 1] = "+" .. m end
    end
    for _, m in ipairs(sortedKeys(base)) do
        if not have[m] then out[#out + 1] = "-" .. m end
    end
    return out
end

local function recordWidgets(log)
    local base = {}
    local host = CreateFrame("Frame")
    host:Hide()
    for _, kind in ipairs(FRAME_TYPES) do
        local ok, frame = pcall(CreateFrame, kind, nil, host)
        if ok and frame then
            log("widget " .. kind, "type", frame:GetObjectType(), "regions", select("#", frame:GetRegions()),
                regionList(frame))
            -- Frame in full, the others as their difference from it: the
            -- shared methods would repeat in every line.
            local list = methods(frame)
            if kind == "Frame" then
                for _, m in ipairs(list) do base[m] = true end
                log("methods Frame", table.concat(list, " "))
            else
                log("methods " .. kind, "vs Frame", table.concat(difference(list, base), " "))
            end
            log("scripts " .. kind, table.concat(scripts(frame), " "))
        else
            log("widget " .. kind, "ERROR", frame)
        end
    end
    local regions = {
        Texture = host:CreateTexture(), FontString = host:CreateFontString(),
        Line = host.CreateLine and host:CreateLine(), MaskTexture = host.CreateMaskTexture and host:CreateMaskTexture(),
    }
    local group = host:CreateAnimationGroup()
    regions.AnimationGroup = group
    for _, anim in ipairs({ "Alpha", "Translation", "Scale", "LineScale", "Rotation", "Path",
        "FlipBook", "VertexColor", "TextureCoordTranslation", "Animation" }) do
        local ok, a = pcall(group.CreateAnimation, group, anim)
        regions["Animation " .. anim] = ok and a or nil
        if not ok then log("widget Animation " .. anim, "ERROR", a) end
    end
    for _, kind in ipairs(sortedKeys(regions)) do
        local obj = regions[kind]
        log("methods " .. kind, obj:GetObjectType(), table.concat(methods(obj), " "))
        if obj.HasScript then log("scripts " .. kind, table.concat(scripts(obj), " ")) end
    end
    -- What templates add to an EditBox: the simulator lacks its cursor region.
    for _, template in ipairs({ "InputBoxTemplate", "SearchBoxTemplate", "InputBoxInstructionsTemplate" }) do
        local ok, box = pcall(CreateFrame, "EditBox", nil, host, template)
        log("EditBox " .. template, ok and regionList(box) or ("ERROR " .. tostring(box)))
    end
end

-- Every API name the client has, for diffing against the simulator. C
-- functions are told apart from Blizzard's Lua ones where string.dump exists.
local function recordInventory(log)
    local canDump = type(string.dump) == "function"
    log("string.dump", canDump and "present" or "missing")
    local function kind(fn)
        if not canDump then return "" end
        return pcall(string.dump, fn) and "" or "*"
    end
    local namespaces, groups, numbers = {}, {}, {}
    for _, name in ipairs(sortedKeys(_G)) do
        local v = _G[name]
        if type(v) == "table" and name:find("^C_") then
            local fns = {}
            for _, fname in ipairs(sortedKeys(v, "function")) do
                fns[#fns + 1] = fname .. kind(v[fname])
            end
            namespaces[#namespaces + 1] = name
            log("ns " .. name, table.concat(fns, " "))
        elseif type(v) == "function" then
            local key = name:sub(1, 1):upper()
            groups[key] = groups[key] or {}
            table.insert(groups[key], name .. kind(v))
        elseif type(v) == "number" or type(v) == "boolean" then
            local key = name:sub(1, 1):upper()
            numbers[key] = numbers[key] or {}
            table.insert(numbers[key], name .. "=" .. tostring(v))
        end
    end
    log("namespaces", #namespaces, table.concat(namespaces, " "))
    for _, key in ipairs(sortedKeys(groups)) do
        log("functions " .. key, #groups[key], table.concat(groups[key], " "))
    end
    for _, key in ipairs(sortedKeys(numbers)) do
        log("constants " .. key, #numbers[key], table.concat(numbers[key], " "))
    end
    if type(Enum) == "table" then
        for _, name in ipairs(sortedKeys(Enum, "table")) do
            log("enum " .. name, dump(Enum[name]))
        end
    end
    log("legend", canDump and "* marks a C function (string.dump failed)" or "no C/Lua distinction")
end

ns.add("record", function(log, run)
    if run.trigger ~= "slash" then
        return
    end
    for _, part in ipairs({ { "gamepad", recordGamePad }, { "shimmed", recordShimmed },
        { "widgets", recordWidgets }, { "inventory", recordInventory } }) do
        local ok, err = pcall(part[2], log)
        log(part[1], ok and "done" or ("ERROR " .. tostring(err)))
    end
end)
