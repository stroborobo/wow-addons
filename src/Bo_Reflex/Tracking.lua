-- Action: minimap tracking comes back after death. Dying switches it off
-- (Find Minerals, Find Treasure, ...), so it is remembered per character
-- while alive and switched on again once the situation ends. Forever tracks
-- several types at once, so all of them are restored.
--
-- While the situation holds, nothing is remembered: the tracking may switch
-- off before the death shows anywhere else. The restore switches on one type
-- per step and says in one chat line what came back, or what stayed off, so
-- a silent failure shows.
--
-- Townsfolk types (Mailbox, trainers, Repair, ...) belong to no character:
-- they are the same on all characters of the account, kept in
-- BoReflexDB.townsfolk (name -> on or off) and set at every login. Switched
-- on or off on one character, they follow on the others. Option "Townsfolk
-- tracking on all characters", on by default.
--
-- C_Minimap.SetTracking runs from a timer here, without a key press. Should
-- a client refuse that, the chat line says what stayed off.
local _, ns = ...

local PREFIX = "|cff88ccffReflex:|r "
local STEP = 1.7 -- seconds between steps, above the 1.5 s global cooldown
local STEPS = 15
local TOWNSFOLK = 2 -- subType of townsfolk tracking (Blizzard's TOWNSFOLK_TRACKING)

local function sharing()
    return BoReflexDB and BoReflexDB.rules.sharedTownsfolk ~= false
end

-- Account-wide townsfolk state, or nil while sharing is off.
local function shared()
    if not sharing() then return nil end
    BoReflexDB.townsfolk = BoReflexDB.townsfolk or {}
    return BoReflexDB.townsfolk
end

-- The character's remembered types. Quartermaster remembered them before
-- Reflex did; its entry moves over once, while Reflex has none.
-- TODO(refactor): drop the move once no SavedVariables file has
-- BoQuartermasterDB.tracking any more.
local function saved()
    local names = BoCore.characterStore(BoReflexDB, "tracking")
    if not names then return nil end
    local old = BoQuartermasterDB and BoQuartermasterDB.tracking
    local guid = UnitGUID("player")
    if old and old[guid] then
        if next(names) == nil then
            for name, on in pairs(old[guid]) do names[name] = on end
        end
        old[guid] = nil
    end
    -- Only type names with true belong here; Quartermaster's entries also
    -- carried the character's name, which then showed as a type.
    for name, on in pairs(names) do
        if on ~= true then names[name] = nil end
    end
    return names
end

-- name -> index and active state of every tracking type
local function current()
    local types = {}
    for i = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(i)
        if info and info.name then
            types[info.name] = { index = i, active = info.active, townsfolk = info.subType == TOWNSFOLK }
        end
    end
    return types
end

local paused = false -- from the death until the restore is done

local function remember()
    if paused or not BoReflexDB or UnitIsDeadOrGhost("player") then return end
    local names = saved()
    if not names then return end
    local account = shared()
    for name, t in pairs(current()) do
        if account and t.townsfolk then
            account[name] = t.active
            names[name] = nil
        else
            names[name] = t.active or nil
        end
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

-- Remembered types that are off right now, sorted.
local function missing()
    local names = saved() or {}
    local account = shared()
    local off = {}
    for name, t in pairs(current()) do
        local wanted = (account and t.townsfolk) and account[name] or names[name]
        if wanted == true and not t.active then off[#off + 1] = name end
    end
    table.sort(off)
    return off
end

-- The restore under way, or nil. A death meanwhile cancels it: its steps
-- would switch tracking on for a dead character, and its end would let
-- remembering start again while the tracking is off.
local restoring

local function stopRestore()
    if restoring then restoring:Cancel() end
    restoring = nil
end

-- One type per step: the tracking spells trigger the global cooldown, so a
-- second one switched on in the same moment failed silently, and was then
-- remembered as off. Each step checks what is still off, so a type that
-- failed is simply tried again.
local function restore()
    if restoring then return end
    local wanted = missing()
    local steps = 0
    local ticker
    ticker = C_Timer.NewTicker(STEP, function()
        steps = steps + 1
        local off = missing()
        if #off == 0 then
            if #wanted > 0 then
                print(PREFIX .. "tracking back: " .. table.concat(wanted, ", "))
            end
            -- The last type reports back later; remember from then on. The
            -- restore counts as under way until then, so a death in between
            -- still cancels it.
            ticker:Cancel()
            restoring = C_Timer.NewTimer(STEP, function()
                restoring = nil
                paused = false
            end)
            return
        end
        -- The type shows as on only a moment later, so the same one may be
        -- set on again in the next step; that does no harm.
        C_Minimap.SetTracking(current()[off[1]].index, true)
        if steps >= STEPS then
            stopRestore()
            paused = false
            print(PREFIX .. "|cffff6666tracking still off|r: " .. table.concat(off, ", "))
        end
    end, STEPS)
    restoring = ticker
end

function ns.actions.restoreTracking(on)
    if on then
        paused = true
        stopRestore()
    else
        restore()
    end
end

-- At login and /reload: townsfolk types as the account has them. They are no
-- spells, so no global cooldown: all in one go. Types the account has never
-- seen stay as they are, and get remembered from this character.
local function syncTownsfolk()
    local account = shared()
    if not account then return end
    for name, t in pairs(current()) do
        if t.townsfolk and account[name] ~= nil and account[name] ~= t.active then
            C_Minimap.SetTracking(t.index, account[name])
        end
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("MINIMAP_UPDATE_TRACKING")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function(_, event, isLogin, isReload)
    if event == "PLAYER_ENTERING_WORLD" then
        if isLogin or isReload then syncTownsfolk() end
        return
    end
    rememberLater()
end)
