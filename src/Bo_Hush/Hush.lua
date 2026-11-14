-- MuteSoundFile is client-wide state that lasts until logout, and any addon can
-- undo it with UnmuteSoundFile. Immersion addons that zoom in and hide the UI
-- while talking to NPCs mute and unmute sounds themselves and end up
-- re-enabling these, so the mutes are re-applied on every target change, not
-- just once at login.
local sounds = {
    567520, -- INTERFACESOUND_LOSTTARGETUNIT
    567453, -- GAMETARGETHOSTILEUNIT
    567403, -- GAMETARGETNEUTRALUNIT
    562388, -- mTigerStand2A (big cat idle yawn)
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

local db -- BoHushDB: { enabled = bool }, from the options page

local function MuteAll()
    if not db or db.enabled == false then return end
    for _, id in ipairs(sounds) do
        MuteSoundFile(id)
    end
end

-- Options → AddOns → Hush: off gives the sounds back right away.
local function options()
    local category = settingsSection("Hush")
    local enabled = Settings.RegisterAddOnSetting(category, "BoHush_enabled", "enabled", db,
        Settings.VarType.Boolean, "Enabled", true)
    enabled:SetValueChangedCallback(function(_, on)
        if on then MuteAll() else
            for _, id in ipairs(sounds) do UnmuteSoundFile(id) end
        end
    end)
    Settings.CreateCheckbox(category, enabled, "Mutes the annoying sounds.")
    end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "Bo_Hush" then return end
        BoHushDB = type(BoHushDB) == "table" and BoHushDB or {}
        db = BoHushDB
        options()
    else
        MuteAll()
    end
end)
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
