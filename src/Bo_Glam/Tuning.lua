-- Options → AddOns → Bo's stuff → Glam, "Bars": one slider for each number of
-- the player bars' look that is still being tried out, applied to the live
-- bars as it moves. The numbers live in BoGlamDB.tune (only those that differ
-- from the default, see ns.setTune); "Reset bars" clears them.
-- Colours and alphas only: no value of the unit is touched.
local _, ns = ...

local TUNABLE = {
    { "costR", "Cost preview: red", "The spell cost on the power bar, red part." },
    { "costG", "Cost preview: green", "The spell cost on the power bar, green part." },
    { "costB", "Cost preview: blue", "The spell cost on the power bar, blue part." },
    { "costA", "Cost preview: opacity", "How see-through the spell cost on the power bar is." },
    { "shieldR", "Shield: red", "The shield's tint, red part." },
    { "shieldG", "Shield: green", "The shield's tint, green part." },
    { "shieldB", "Shield: blue", "The shield's tint, blue part." },
    { "shieldAlpha", "Shield: opacity", "Multiplies the shield's opacity (both places it can sit)." },
    { "healAlpha", "Incoming heal (mine): opacity", "Opacity of my incoming heal on the health bar." },
    { "otherHealAlpha", "Incoming heal (others): opacity", "Opacity of other players' incoming heals." },
    { "healAbsorbAlpha", "Heal absorb: opacity", "Opacity of the heal absorb over the health bar." },
    { "healthR", "Health: red", "The health bar's tint, red part (also on the target)." },
    { "healthG", "Health: green", "The health bar's tint, green part (also on the target)." },
    { "healthB", "Health: blue", "The health bar's tint, blue part (also on the target)." },
    { "manaR", "Mana: red", "The mana bar's tint, red part (also on the target)." },
    { "manaG", "Mana: green", "The mana bar's tint, green part (also on the target)." },
    { "manaB", "Mana: blue", "The mana bar's tint, blue part (also on the target)." },
}

ns.atLogin(function()
    local category, layout = BoCore.settingsSection("Glam")
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Bars"))
    local settings = {}
    for _, row in ipairs(TUNABLE) do
        local key, name, tooltip = row[1], row[2], row[3]
        local setting = Settings.RegisterProxySetting(category, "BoGlam_tune_" .. key, Settings.VarType.Number, name,
            ns.tuneDefaultOf(key), function() return ns.tune(key) end, function(value) ns.setTune(key, value) end)
        local options = Settings.CreateSliderOptions(0, 1, 0.01)
        if options.SetLabelFormatter and MinimalSliderWithSteppersMixin then
            options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(value) return string.format("%.2f", value) end)
        end
        Settings.CreateSlider(category, setting, options, tooltip)
        settings[#settings + 1] = { key = key, setting = setting }
    end
    layout:AddInitializer(CreateSettingsButtonInitializer("Bars", "Reset bars", function()
        ns.resetTune()
        -- the sliders show the defaults again
        for _, entry in ipairs(settings) do entry.setting:SetValue(ns.tuneDefaultOf(entry.key)) end
    end, "Puts every number above back to its default.", true))
end)
