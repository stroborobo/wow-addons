-- Minimap tracking comes back after death: dying switches it off (Find
-- Minerals, Find Treasure, ...), so it is remembered per character while
-- alive and switched on again once the character lives. Forever tracks
-- several types at once, so all of them are restored.
--
-- Untested assumption: C_Minimap.SetTracking needs no key press (it has none
-- in Retail, remembered). If it does, the restore fails and the error
-- reaches BugGrabber; the fallback is a button that does it on a press.
local _, ns = ...

local function saved()
    BoQuartermasterDB = BoQuartermasterDB or {}
    BoQuartermasterDB.tracking = BoQuartermasterDB.tracking or {}
    local key = UnitName("player") .. "-" .. GetRealmName()
    BoQuartermasterDB.tracking[key] = BoQuartermasterDB.tracking[key] or {}
    return BoQuartermasterDB.tracking[key]
end

-- name -> index and active state of every tracking type
local function current()
    local types = {}
    for i = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(i)
        if info and info.name then
            types[info.name] = { index = i, active = info.active }
        end
    end
    return types
end

local restoring = false

local function remember()
    if restoring or UnitIsDeadOrGhost("player") then return end
    local names = saved()
    for name, t in pairs(current()) do
        names[name] = t.active or nil
    end
end

local function restore()
    if UnitIsDeadOrGhost("player") then return end
    restoring = true
    for name, t in pairs(current()) do
        if saved()[name] and not t.active then
            C_Minimap.SetTracking(t.index, true)
        end
    end
    restoring = false
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
frame:RegisterEvent("PLAYER_ALIVE")
frame:RegisterEvent("PLAYER_UNGHOST")
frame:SetScript("OnEvent", function(_, event)
    if event == "MINIMAP_UPDATE_TRACKING" then
        remember()
    else
        restore()
    end
end)
