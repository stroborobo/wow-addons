-- Client APIs that wow-ui-sim lacks, so third-party addons load in it. Loads
-- first by its "!" name. Simulator only: tools/sim.sh adds it, link.sh never
-- does. Each entry fills a gap and never replaces what the simulator has.
-- TODO(test): values are placeholders; replace them with answers Probe
-- records in the real client once a recording run exists.
local function fill(tbl, name, fn)
    if tbl[name] == nil then
        tbl[name] = fn
    end
end

-- OPie's ActionBook names its buttons until a name is free.
fill(_G, "GetClickFrame", function(name)
    return _G[name]
end)

-- OPie's dropdowns ask for one classic atlas; nil means "not present".
fill(C_Texture, "GetAtlasElementID", function()
    return nil
end)

fill(C_AddOns, "GetAddOnInterfaceVersion", function()
    return select(4, GetBuildInfo())
end)

_G.C_Loot = _G.C_Loot or {}
fill(C_Loot, "IsLegacyLootModeEnabled", function()
    return false
end)

-- ConsolePort: gamepad API gaps. The client maps button indexes to binding
-- names like "PAD1". The order is a guess (unverified); a Probe recording
-- of ButtonIndexToBinding(0..n) in the client replaces it.
local PAD_BUTTONS = { "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PAD6", "PADLSHOULDER",
    "PADRSHOULDER", "PADLTRIGGER", "PADRTRIGGER", "PADLSTICK", "PADRSTICK",
    "PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT", "PADSYSTEM", "PADSOCIAL",
    "PADBACK", "PADFORWARD", "PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4" }
fill(C_GamePad, "ButtonIndexToBinding", function(index)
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
fill(C_GamePad, "GetConfig", function() return nil end)
fill(C_GamePad, "GetLedColor", function() return nil end)
fill(C_GamePad, "SetLedColor", function() end)
fill(C_GamePad, "ClearLedColor", function() end)
fill(C_GamePad, "SetVibration", function() end)
fill(C_GamePad, "StopVibration", function() end)
fill(C_GamePad, "GetPowerLevel", function() return nil end)
fill(C_GamePad, "IsEnabled", function() return true end)

_G.C_Widget = _G.C_Widget or {}
fill(C_Widget, "IsRenderableWidget", function(obj)
    return type(obj) == "table" and type(obj.GetObjectType) == "function"
end)
fill(C_Widget, "IsWidget", function(obj)
    return type(obj) == "table" and type(obj.GetObjectType) == "function"
end)
fill(C_GamePad, "GetAllConfigIDs", function() return {} end)
fill(C_GamePad, "SetConfig", function() end)
fill(C_GamePad, "DeleteConfig", function() end)
fill(C_GamePad, "ApplyConfigs", function() end)

