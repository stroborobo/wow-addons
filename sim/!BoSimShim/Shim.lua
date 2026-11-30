-- Client APIs that wow-ui-sim lacks, so third-party addons load in it. Loads
-- first by its "!" name. Simulator only: tools/sim.sh adds it, link.sh never
-- does. Each fill() entry fills a gap and never replaces what the simulator
-- has; the two wrappers at the end (CreateFrame, AddBreakpoint) wrap the
-- simulator's own functions on purpose, to behave as the client does.
-- Values follow Probe's "record" run in Forever 1.60.1 (70862) on
-- 2026-11-10; where the client's answer can't be derived offline, the
-- comment says what is approximated.
local function fill(tbl, name, fn)
    if tbl[name] == nil then
        tbl[name] = fn
    end
end

-- OPie's ActionBook names its buttons until a name is free.
fill(_G, "GetClickFrame", function(name)
    return _G[name]
end)

-- The client returns 0 for an unknown atlas, else its element ID. The
-- simulator has no IDs, so a known atlas gets 1 (approximated).
_G.C_Texture = _G.C_Texture or {}
fill(C_Texture, "GetAtlasElementID", function(atlas)
    return C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) and 1 or 0
end)

-- The client's file ID for a texture path, nil for a file it lacks. The
-- simulator has no file list, so every path gets 1 (approximated).
fill(_G, "GetFileIDFromPath", function(path)
    return type(path) == "string" and path:find("[\\/]") and 1 or nil
end)

-- The client answers its own interface for every installed addon (16001
-- for OPie, ConsolePort, Bo_Probe) and 0 for an unknown one.
_G.C_AddOns = _G.C_AddOns or {}
fill(C_AddOns, "GetAddOnInterfaceVersion", function(addon)
    return C_AddOns.GetAddOnInfo and C_AddOns.GetAddOnInfo(addon) and select(4, GetBuildInfo()) or 0
end)

_G.C_Loot = _G.C_Loot or {}
fill(C_Loot, "IsLegacyLootModeEnabled", function()
    return false
end)

-- ConsolePort: gamepad API gaps. Index -> binding name as the client maps
-- it (0..31; 32 and up give nil, a negative index raises).
local PAD_BUTTONS = { "PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT", "PAD1", "PAD2", "PAD3",
    "PAD4", "PAD5", "PAD6", "PADLSTICK", "PADRSTICK", "PADLSHOULDER", "PADRSHOULDER",
    "PADLTRIGGER", "PADRTRIGGER", "PADLSTICKUP", "PADLSTICKRIGHT", "PADLSTICKDOWN",
    "PADLSTICKLEFT", "PADRSTICKUP", "PADRSTICKRIGHT", "PADRSTICKDOWN", "PADRSTICKLEFT",
    "PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4", "PADFORWARD", "PADBACK",
    "PADSYSTEM", "PADSOCIAL" }
_G.C_GamePad = _G.C_GamePad or {}
fill(C_GamePad, "ButtonIndexToBinding", function(index)
    if index < 0 then error("bad button index " .. tostring(index)) end
    return PAD_BUTTONS[index + 1]
end)
fill(C_GamePad, "ButtonBindingToIndex", function(binding)
    for i, name in ipairs(PAD_BUTTONS) do
        if name == binding then return i - 1 end
    end
end)
fill(C_GamePad, "GetAllDeviceIDs", function() return {} end)
fill(C_GamePad, "GetActiveDeviceID", function() return nil end)
fill(C_GamePad, "GetCombinedDeviceID", function() return nil end)
fill(C_GamePad, "GetDeviceRawState", function() return nil end)
-- The client knows one empty config.
local CONFIG = { configID = {}, labelStyle = "Letters", axisConfigs = {}, stickConfigs = {},
    rawAxisMappings = {}, rawButtonMappings = {} }
fill(C_GamePad, "GetConfig", function() return CONFIG end)
fill(C_GamePad, "GetLedColor", function() return nil end)
fill(C_GamePad, "SetLedColor", function() end)
fill(C_GamePad, "ClearLedColor", function() end)
fill(C_GamePad, "SetVibration", function() end)
fill(C_GamePad, "StopVibration", function() end)
fill(C_GamePad, "GetPowerLevel", function() return nil end)
fill(C_GamePad, "IsEnabled", function() return true end)

_G.C_Widget = _G.C_Widget or {}
-- The client says false for UIParent, an AnimationGroup and a plain table;
-- true for regions is assumed (not recorded).
local REGIONS = { Texture = true, FontString = true, Line = true, MaskTexture = true }
fill(C_Widget, "IsRenderableWidget", function(obj)
    return type(obj) == "table" and type(obj.GetObjectType) == "function" and REGIONS[obj:GetObjectType()] == true
end)
fill(C_Widget, "IsWidget", function(obj)
    return type(obj) == "table" and type(obj.GetObjectType) == "function"
end)
fill(C_GamePad, "GetAllConfigIDs", function() return { {} } end)
fill(C_GamePad, "SetConfig", function() end)
fill(C_GamePad, "DeleteConfig", function() end)
fill(C_GamePad, "ApplyConfigs", function() end)


-- The client gives every EditBox a cursor texture as its second region
-- (Probe: "FontString(ARTWORK) Texture(OVERLAY)"); OPie's TextArea takes
-- it from GetRegions(). Only frames made through CreateFrame get one.
local createFrame = CreateFrame
CreateFrame = function(kind, ...)
    local frame = createFrame(kind, ...)
    if type(kind) == "string" and kind:lower():find("editbox$") and frame:GetNumRegions() == 1 then
        frame:CreateTexture(nil, "OVERLAY")
    end
    return frame
end

-- OPie's Mirage passes a breakpoint's components as one table
-- ({div=60, step=1}); the simulator accepts only a list of them and
-- otherwise errors "format/component count mismatch". The client accepts
-- OPie's form (inferred: OPie loads in the game). Wrap it into a list.
if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
    local mt = getmetatable(C_StringUtil.CreateNumericRuleFormatter())
    local index = type(mt) == "table" and mt.__index
    local add = type(index) == "table" and index.AddBreakpoint
    if add then
        index.AddBreakpoint = function(self, rule, ...)
            if type(rule) == "table" and type(rule.components) == "table" and rule.components[1] == nil then
                local copy = {}
                for k, v in pairs(rule) do copy[k] = v end
                copy.components = { rule.components }
                rule = copy
            end
            return add(self, rule, ...)
        end
    end
end

-- Engine constants the game has (Blizzard_MacroUI reads them) and the
-- simulator lacks.
Constants.MacroConsts = Constants.MacroConsts or {}
Constants.MacroConsts.MAX_ACCOUNT_MACROS = Constants.MacroConsts.MAX_ACCOUNT_MACROS or 120
Constants.MacroConsts.MAX_CHARACTER_MACROS = Constants.MacroConsts.MAX_CHARACTER_MACROS or 18
