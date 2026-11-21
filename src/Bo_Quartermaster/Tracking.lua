-- Minimap tracking comes back after death: dying switches it off (Find
-- Minerals, Find Treasure, ...), so it is remembered per character while
-- alive and switched on again once the character lives. Forever tracks
-- several types at once, so all of them are restored.
--
-- From PLAYER_DEAD until the restore, nothing is remembered: the tracking
-- may switch off before UnitIsDeadOrGhost says so. The restore waits while
-- the character still counts as dead and switches on one type per step.
-- It says in chat what it switched on, so a silent failure shows.
--
-- Untested assumption: C_Minimap.SetTracking needs no key press (it has none
-- in Retail, remembered). If it does, the chat line says what it tried and
-- the tracking stays off; the fallback is a button that does it on a press.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local STEP = 1.7 -- seconds between steps, above the 1.5 s global cooldown
local STEPS = 15

local function saved()
    return ns.characterStore("tracking")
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

-- Remembered types that are off right now, sorted; nil while dead or before
-- the character exists.
local function missing()
    if UnitIsDeadOrGhost("player") then return nil end
    local names = saved()
    if not names then return nil end
    local off = {}
    for name, t in pairs(current()) do
        if names[name] == true and not t.active then off[#off + 1] = name end
    end
    table.sort(off)
    return off
end

local running = false

-- One type per step: the tracking spells trigger the global cooldown, so a
-- second one switched on in the same moment failed silently, and was then
-- remembered as off. Each step checks what is still off, so a type that
-- failed is simply tried again.
local function restoreSoon()
    if running then return end
    running = true
    local steps = 0
    local ticker
    ticker = C_Timer.NewTicker(STEP, function()
        steps = steps + 1
        local off = missing()
        if off and #off == 0 then
            ticker:Cancel()
            running = false
            -- the last type reports back later; remember from then on
            C_Timer.After(STEP, function() died = false end)
        elseif off then
            local t = current()[off[1]]
            C_Minimap.SetTracking(t.index, true)
            print(PREFIX .. "tracking on: " .. off[1])
        end
        if running and steps >= STEPS then
            ticker:Cancel()
            running = false
            if off then
                -- alive but types stay off: say so, and remember again
                died = false
                print(PREFIX .. "|cffff6666tracking still off|r: " .. table.concat(off, ", "))
            end
            -- still a ghost (PLAYER_ALIVE on release): PLAYER_UNGHOST
            -- starts it again, so `died` stays set
        end
    end, STEPS)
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
