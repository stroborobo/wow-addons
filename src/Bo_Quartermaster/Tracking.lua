-- Minimap tracking comes back after death: dying switches it off (Find
-- Minerals, Find Treasure, ...), so it is remembered per character while
-- alive and switched on again once the character lives. Forever tracks
-- several types at once, so all of them are restored.
--
-- From PLAYER_DEAD until the restore, nothing is remembered: the tracking
-- may switch off before UnitIsDeadOrGhost says so. The restore retries for a
-- while, since the character may still count as dead when the event comes.
-- It says in chat what it switched on, so a silent failure shows.
--
-- Untested assumption: C_Minimap.SetTracking needs no key press (it has none
-- in Retail, remembered). If it does, the chat line says what it tried and
-- the tracking stays off; the fallback is a button that does it on a press.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local TRIES, INTERVAL = 10, 1 -- seconds between tries

-- Keyed by GUID: early in the login GetRealmName is still empty, so a
-- name-realm key saved "Gelmni-" and looked up "Gelmni-<realm>" later.
-- nil before the character exists.
local function saved()
    local guid = UnitGUID("player")
    if not guid then return nil end
    BoQuartermasterDB = BoQuartermasterDB or {}
    BoQuartermasterDB.tracking = BoQuartermasterDB.tracking or {}
    BoQuartermasterDB.tracking[guid] = BoQuartermasterDB.tracking[guid] or { name = UnitName("player") }
    return BoQuartermasterDB.tracking[guid]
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

local died = false -- from PLAYER_DEAD until the restore is done

local function remember()
    if died or UnitIsDeadOrGhost("player") then return end
    local names = saved()
    if not names then return end
    for name, t in pairs(current()) do
        names[name] = t.active or nil
    end
end

-- true once alive and every remembered type was switched on
local function restore()
    if UnitIsDeadOrGhost("player") then return false end
    local names = saved()
    if not names then return false end
    local missing = {}
    for name, t in pairs(current()) do
        if names[name] == true and not t.active then
            C_Minimap.SetTracking(t.index, true)
            missing[#missing + 1] = name
        end
    end
    if #missing > 0 then
        table.sort(missing)
        print(PREFIX .. "tracking on: " .. table.concat(missing, ", "))
    end
    return true
end

local running = false

local function restoreSoon()
    if running then return end
    running = true
    local tries = 0
    local ticker
    ticker = C_Timer.NewTicker(INTERVAL, function()
        tries = tries + 1
        if restore() then
            ticker:Cancel()
            running = false
            -- the switched-on types report back later; remember them then
            C_Timer.After(INTERVAL, function() died = false end)
        elseif tries >= TRIES then
            -- still a ghost (PLAYER_ALIVE on release): PLAYER_UNGHOST
            -- starts it again, so `died` stays set
            ticker:Cancel()
            running = false
        end
    end, TRIES)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
frame:RegisterEvent("PLAYER_DEAD")
frame:RegisterEvent("PLAYER_ALIVE")
frame:RegisterEvent("PLAYER_UNGHOST")
frame:SetScript("OnEvent", function(_, event)
    if event == "MINIMAP_UPDATE_TRACKING" then
        remember()
    elseif event == "PLAYER_DEAD" then
        died = true
    elseif died then
        -- PLAYER_ALIVE also comes on releasing the spirit; the tries then
        -- run out and PLAYER_UNGHOST starts them again
        restoreSoon()
    end
end)
