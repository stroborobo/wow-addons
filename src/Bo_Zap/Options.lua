-- Zap's saved data and its section on Bo's stuff. BoZapDB:
--   enabled  false when switched off (nil = on)
--   list     itemID -> true, every item this account disenchanted
--   never    itemID -> true, items the game refused to disenchant
-- The list moves over once from Quartermaster (BoQuartermasterDB.
-- disenchant). Quartermaster's copy stays as it was, so going back loses
-- nothing.
local _, ns = ...

function ns.db()
    BoZapDB = type(BoZapDB) == "table" and BoZapDB or {}
    if not BoZapDB.list then
        local old = BoQuartermasterDB and BoQuartermasterDB.disenchant
        BoZapDB.list = type(old) == "table" and CopyTable(old) or {}
    end
    return BoZapDB
end

function ns.enabled()
    return not BoZapDB or BoZapDB.enabled ~= false
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, name)
    if name ~= "Bo_Zap" then return end
    self:UnregisterEvent("ADDON_LOADED")
    local db = ns.db()
    local category = BoCore.settingsSection("Zap")
    local enabled = BoCore.booleanSetting(category, "BoZap_enabled", "enabled", db, "Enabled", true)
    enabled:SetValueChangedCallback(function(_, on)
        if on and ns.updateDisenchant then ns.updateDisenchant() end
    end)
    Settings.CreateCheckbox(category, enabled,
        "Keeps the macro 0P Disenchant, which opens the window (/zap). "
        .. "Off, the macro is no longer written; the window, the list and /zap work as before.")
end)
