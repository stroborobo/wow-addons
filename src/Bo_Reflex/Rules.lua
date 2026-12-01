-- Rules: a situation joined to an action, each switched on or off in
-- Options → AddOns → Bo's stuff → Reflex. A new rule is one more line in
-- RULES; a new kind of situation or action goes into Situations.lua or
-- Actions.lua and serves every rule.
local _, ns = ...

local RULES = {
    {
        id = "fishingSound",
        situation = "fishing",
        action = ns.actions.cvars("fishingSound", {
            -- the splash follows Sound Effects only; Gameplay Sound Effects
            -- made no difference (tested in Forever, 22 Nov)
            Sound_SFXVolume = "1",
            Sound_EnableSoundWhenGameIsInBG = "1",
        }),
        label = "Louder effects while fishing",
        tooltip = "Sound Effects at full volume while Fishing channels, so the splash stands out; gameplay effects, ambience and master stay.",
    },
    {
        id = "combatHighlight",
        situation = "combat",
        action = ns.actions.cvars("combatHighlight", { findYourselfAnywhere = "1" }),
        label = "Highlight yourself in combat",
        tooltip = "Self highlight on while in combat, off again afterwards. The look (circle, outline, icon) is the one set under Combat.",
    },
    {
        id = "petSoundsResting",
        situation = "resting",
        -- one line per sound file ID; look the ID up, don't guess
        action = ns.actions.muteSounds("petSoundsResting", {
            562388, -- sound/creature/tiger/mtigerstand2a.ogg (big cat idle yawn)
            564211, -- sound/creature/wolf/wolfstandvar4.ogg (wolf idle)
            564217, -- sound/creature/wolf/wolfstandvar4b.ogg (wolf idle)
        }),
        label = "Pet sounds quiet while resting",
        tooltip = "Mutes some pet sounds (the big cat's idle yawn, wolf idle sounds) while you rest in an inn or a capital city, and gives them back when you leave.",
    },
    {
        id = "trackingAfterDeath",
        situation = "dead",
        action = ns.actions.restoreTracking,
        label = "Minimap tracking back after death",
        tooltip = "Remembers which tracking types are on and switches them on again, one by one, once you live again.",
    },
}

local function enabled(rule)
    return BoReflexDB.rules[rule.id] ~= false
end

local function setup()
    local db = type(BoReflexDB) == "table" and BoReflexDB or {}
    BoReflexDB = db
    db.saved = db.saved or {}
    db.muted = db.muted or {}
    db.rules = db.rules or {}
    ns.restoreLeftovers()

    local category = BoCore.settingsSection("Reflex")
    for _, rule in ipairs(RULES) do
        ns.watch(rule.situation, function(on)
            if enabled(rule) then rule.action(on) end
        end)
        local setting = BoCore.booleanSetting(category, "BoReflex_" .. rule.id, rule.id,
            db.rules, rule.label, true)
        Settings.CreateCheckbox(category, setting, rule.tooltip)
        -- switched off mid-situation: end it now; on: start it if it holds
        setting:SetValueChangedCallback(function(_, value)
            if ns.isActive(rule.situation) then rule.action(value) end
        end)
    end
    -- not a situation rule: Tracking.lua reads it at login and on changes
    local shared = BoCore.booleanSetting(category, "BoReflex_sharedTownsfolk", "sharedTownsfolk",
        db.rules, "Townsfolk tracking on all characters", true)
    Settings.CreateCheckbox(category, shared,
        "Mailbox, trainers, Repair and the other townsfolk types: switched on or off on one character, they follow on all others at their next login.")
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, name)
    if name ~= "Bo_Reflex" then return end
    frame:UnregisterEvent("ADDON_LOADED")
    setup()
end)
