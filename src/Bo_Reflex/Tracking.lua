-- Action: minimap tracking comes back after death. Dying switches it off
-- (Find Minerals, Find Treasure, ...), so it is remembered per character
-- while alive and switched on again once the situation ends. Forever tracks
-- several types at once, so all of them are restored.
--
-- While the situation holds, nothing is remembered: the tracking may switch
-- off before the death shows anywhere else. The restore switches on one type
-- per step and says in chat what it switched on, so a silent failure shows.
--
-- Untested assumption: C_Minimap.SetTracking needs no key press (it has none
-- in Retail, remembered). If it does, the chat line says what it tried and
-- the tracking stays off; the fallback is a button that does it on a press.
local _, ns = ...

local PREFIX = "|cff88ccffReflex:|r "
local STEP = 1.7 -- seconds between steps, above the 1.5 s global cooldown
local STEPS = 15

-- The character's remembered types, keyed by GUID (see the README: Forever's
-- UnitName gives only the first name, and the realm is empty early in the
-- login). Types Quartermaster remembered before Reflex took this over move
-- over once.
local function saved()
    local guid = UnitGUID("player")
    if not guid then return nil end
    local db = BoReflexDB.tracking
    if not db[guid] then
        local old = BoQuartermasterDB and BoQuartermasterDB.tracking
        db[guid] = old and old[guid] or {}
        if old then old[guid] = nil end
    end
    -- Only type names with true belong here; Quartermaster's old entries
    -- also carried the character's name, which then showed as a type.
    for name, on in pairs(db[guid]) do
        if on ~= true then db[guid][name] = nil end
    end
    return db[guid]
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

local paused = false -- from the death until the restore is done

local function remember()
    if paused or not BoReflexDB or UnitIsDeadOrGhost("player") then return end
    local names = saved()
    if not names then return end
    for name, t in pairs(current()) do
        names[name] = t.active or nil
    end
end

-- The tracking may switch off before PLAYER_DEAD or UnitIsDeadOrGhost show
-- the death, so a change is only remembered once it has held for a while:
-- by then a death has paused remembering.
local REMEMBER_DELAY = 3 -- seconds
local rememberTimer

local function rememberLater()
    if rememberTimer then rememberTimer:Cancel() end
    rememberTimer = C_Timer.NewTimer(REMEMBER_DELAY, function()
        rememberTimer = nil
        remember()
    end)
end

-- TODO(chore): diagnosis for a restore that stayed silent; drop it
-- once a death restored the tracking.
local function remembered()
    local list = {}
    for name in pairs(saved() or {}) do list[#list + 1] = name end
    table.sort(list)
    return #list > 0 and table.concat(list, ", ") or "none"
end

-- Remembered types that are off right now, sorted.
local function missing()
    local names = saved() or {}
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
local function restore()
    if running then return end
    running = true
    local off = missing()
    print(PREFIX .. "alive, tracking to restore: " .. (#off > 0 and table.concat(off, ", ") or "none"))
    local steps = 0
    local ticker
    ticker = C_Timer.NewTicker(STEP, function()
        steps = steps + 1
        local off = missing()
        if #off == 0 then
            ticker:Cancel()
            running = false
            -- the last type reports back later; remember from then on
            C_Timer.After(STEP, function() paused = false end)
            return
        end
        C_Minimap.SetTracking(current()[off[1]].index, true)
        print(PREFIX .. "tracking on: " .. off[1])
        if steps >= STEPS then
            ticker:Cancel()
            running = false
            paused = false
            print(PREFIX .. "|cffff6666tracking still off|r: " .. table.concat(off, ", "))
        end
    end, STEPS)
end

function ns.actions.restoreTracking(on)
    if on then
        paused = true
        print(PREFIX .. "dead, tracking remembered: " .. remembered())
    else
        restore()
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
frame:SetScript("OnEvent", rememberLater)
