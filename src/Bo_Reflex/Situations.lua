-- Situations: states the character is in or not (fishing, in combat, dead,
-- resting).
-- Each one only says when it starts and ends; what happens then is an action
-- (Actions.lua), and a rule (Rules.lua) joins the two. So a new situation
-- serves every action, and the other way round.
--
-- ns.watch(name, fn) calls fn(true) when the situation starts and fn(false)
-- when it ends; ns.isActive(name) says whether it holds right now.
local _, ns = ...

local active = {}   -- name -> true while the situation holds
local watchers = {} -- name -> list of fn(active)

local function set(name, value)
    value = value or nil
    if active[name] == value then return end
    active[name] = value
    for _, fn in ipairs(watchers[name] or {}) do fn(value == true) end
end

function ns.watch(name, fn)
    watchers[name] = watchers[name] or {}
    table.insert(watchers[name], fn)
end

function ns.isActive(name)
    return active[name] == true
end

local frame = CreateFrame("Frame")
local handlers = {} -- event -> fn(...)

local function on(event, fn, unit)
    handlers[event] = fn
    if unit then frame:RegisterUnitEvent(event, unit) else frame:RegisterEvent(event) end
end

frame:SetScript("OnEvent", function(_, event, ...)
    handlers[event](...)
end)

-- fishing: the Fishing channel runs. It ends a moment after the channel, so
-- a recast right after the catch keeps it going.
--
-- By spell id, so any client language works. 7620 is measured in Forever
-- (Probe, every cast from 0P Fishy); the higher Classic ranks are
-- remembered, in case Forever switches rank as the skill grows.
local FISHING = { [7620] = true, [7731] = true, [7732] = true, [18248] = true }
local FISHING_LINGER = 1.5 -- seconds
local fishingEnd

on("UNIT_SPELLCAST_CHANNEL_START", function(_, _, spellID)
    if not FISHING[spellID] then return end
    if fishingEnd then fishingEnd:Cancel(); fishingEnd = nil end
    set("fishing", true)
end, "player")

on("UNIT_SPELLCAST_CHANNEL_STOP", function(_, _, spellID)
    if not FISHING[spellID] then return end
    fishingEnd = C_Timer.NewTimer(FISHING_LINGER, function()
        fishingEnd = nil
        set("fishing", false)
    end)
end, "player")

-- combat: from entering combat until leaving it. PLAYER_REGEN_DISABLED comes
-- just before the combat lockdown, so an action may still change settings.
on("PLAYER_REGEN_DISABLED", function() set("combat", true) end)
on("PLAYER_REGEN_ENABLED", function() set("combat", false) end)

-- dead: from dying until alive again. Releasing the spirit fires
-- PLAYER_ALIVE while still a ghost, so it ends only once UnitIsDeadOrGhost
-- says no; that is checked for a few seconds after each sign of life, in
-- case the event comes before the flag clears. A /reload or a login while
-- dead or a ghost brings no PLAYER_DEAD, so entering the world asks too.
local ALIVE_CHECKS, ALIVE_STEP = 5, 1 -- tries, seconds apart

local function checkAlive()
    local tries = 0
    local function check()
        tries = tries + 1
        if not UnitIsDeadOrGhost("player") then
            set("dead", false)
        elseif tries < ALIVE_CHECKS then
            C_Timer.After(ALIVE_STEP, check)
        end
    end
    check()
end

-- resting: IsResting() (inns, capital cities). Entering the world asks too,
-- for a login or a /reload inside the rest area.
local function checkResting() set("resting", IsResting() and true or false) end

on("PLAYER_UPDATE_RESTING", checkResting)
on("PLAYER_DEAD", function() set("dead", true) end)
on("PLAYER_ENTERING_WORLD", function()
    if UnitIsDeadOrGhost("player") then set("dead", true) end
    checkResting()
end)
on("PLAYER_ALIVE", function() if active.dead then checkAlive() end end)
on("PLAYER_UNGHOST", function() if active.dead then checkAlive() end end)
