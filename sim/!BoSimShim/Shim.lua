-- Client APIs that wow-ui-sim lacks, so third-party addons load in it. Loads
-- first by its "!" name. Simulator only: tools/sim.sh adds it, link.sh never
-- does. Each entry fills a gap and never replaces what the simulator has.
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
fill(C_Texture, "GetAtlasElementID", function(atlas)
    return C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) and 1 or 0
end)

-- The client answers its own interface for every installed addon (16001
-- for OPie, ConsolePort, Bo_Probe) and 0 for an unknown one.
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

