-- Fishy: while the Fishing channel runs, sound effects go to full volume so
-- the bobber's splash stands out; ambience, music and the master volume stay
-- as they are. Afterwards the old values come back.
--
-- The old values live in BoFishyDB.saved until they are restored, so a
-- disconnect or /reload mid-cast doesn't leave the boost on: the next login
-- puts them back. A slider moved while fishing is overwritten by the restore.
--
-- Fishing by spell id, so any client language works. 7620 is measured in
-- Forever (Probe, every cast from 0P Fishy); the higher Classic ranks are
-- remembered, in case Forever switches rank as the skill grows.
local FISHING = { [7620] = true, [7731] = true, [7732] = true, [18248] = true }
local RESTORE_DELAY = 1.5 -- seconds; a recast right after the catch keeps the boost

-- cvar -> value while fishing; a cvar the client doesn't have is skipped
local BOOST = {
    Sound_SFXVolume = "1",
    Sound_GameplaySFX = "1",
    Sound_EnableSoundWhenGameIsInBG = "1",
}

-- Options → AddOns → Bo's stuff: one shared page, a section per addon. The
-- first of Bo's addons to load creates it, the others find it in
-- BoStuffSettings. The same few lines are in each of Bo's addons; they share
-- no library. An addon that outgrows its section gets its own subpage.
local function settingsSection(name)
    if not BoStuffSettings then
        local category, layout = Settings.RegisterVerticalLayoutCategory("Bo's stuff")
        Settings.RegisterAddOnCategory(category)
        BoStuffSettings = { category = category, layout = layout }
    end
    BoStuffSettings.layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
    return BoStuffSettings.category, BoStuffSettings.layout
end

-- Saves only what differs from the default: an untouched setting stays nil,
-- so a changed default still reaches it.
local function booleanSetting(category, variable, key, tbl, name, default)
    if tbl[key] == default then tbl[key] = nil end
    local function get()
        if tbl[key] == nil then return default end
        return tbl[key]
    end
    local function set(value)
        if value == default then tbl[key] = nil else tbl[key] = value end
    end
    return Settings.RegisterProxySetting(category, variable, Settings.VarType.Boolean, name, default, get, set)
end

local function boost()
    if BoFishyDB.saved then return end -- already on
    local saved = {}
    for cvar, value in pairs(BOOST) do
        local old = C_CVar.GetCVar(cvar)
        if old ~= nil then
            saved[cvar] = old
            C_CVar.SetCVar(cvar, value)
        end
    end
    BoFishyDB.saved = saved
end

local function restore()
    local saved = BoFishyDB.saved
    if not saved then return end
    for cvar, value in pairs(saved) do
        C_CVar.SetCVar(cvar, value)
    end
    BoFishyDB.saved = nil
end

local function enabled()
    return BoFishyDB.enabled ~= false
end

local function isFishing(spellID)
    return spellID and FISHING[spellID]
end

local pendingRestore -- timer between the channel's end and the restore

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
f:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
f:SetScript("OnEvent", function(_, event, arg, _, spellID)
    if event == "ADDON_LOADED" then
        if arg ~= "Bo_Fishy" then return end
        BoFishyDB = type(BoFishyDB) == "table" and BoFishyDB or {}
        restore() -- left over from a disconnect or /reload mid-cast
        local category = settingsSection("Fishy")
        local setting = booleanSetting(category, "BoFishy_enabled", "enabled",
            BoFishyDB, "Louder effects while fishing", true)
        Settings.CreateCheckbox(category, setting,
            "Sound effects at full volume while Fishing channels; ambience and master stay.")
        setting:SetValueChangedCallback(function(_, value)
            if not value then restore() end
        end)
    elseif not isFishing(spellID) then
        return
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        if pendingRestore then pendingRestore:Cancel(); pendingRestore = nil end
        if enabled() then boost() end
    else
        pendingRestore = C_Timer.NewTimer(RESTORE_DELAY, function()
            pendingRestore = nil
            restore()
        end)
    end
end)
