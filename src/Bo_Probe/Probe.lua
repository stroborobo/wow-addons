-- A remote eye for an agent outside the game. Probes written in Probes.lua run
-- at login and on /probe; what they log lands in BoProbeDB, which the client
-- writes to SavedVariables only on /reload or logout. So the loop is: agent
-- edits Probes.lua, player types /reload, agent reads the SavedVariables file.
local ADDON, ns = ...

local MAX_RUNS = 20 -- older runs are dropped so the file stays small
local MAX_DEPTH = 3 -- tables are flattened this deep; deeper ones show as "{...}"

local function describe(value, depth)
    if type(value) == "string" then
        return string.format("%q", value)
    elseif type(value) ~= "table" then
        return tostring(value)
    elseif depth >= MAX_DEPTH then
        return "{...}"
    end
    local parts = {}
    for k, v in pairs(value) do
        parts[#parts + 1] = "[" .. describe(k, MAX_DEPTH) .. "]=" .. describe(v, depth + 1)
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function line(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[i] = describe((select(i, ...)), 0)
    end
    return table.concat(parts, "  ")
end

local probes = {}

-- Probes register here: fn(log, run) where log(...) appends one line and run
-- is the current run record (for probes that keep logging later, e.g. traces).
function ns.add(name, fn)
    probes[#probes + 1] = { name = name, fn = fn }
end

-- Setup steps prepare another addon's saved settings before a test, like the
-- setup step of an integration test. They must run after the addon's
-- SavedVariables load but before its own ADDON_LOADED handler copies them.
-- Handlers of one event run in no order we control: on Forever OPie's
-- ADDON_LOADED ran before Probe's, although Probe loads first. So each step
-- also runs on PLAYER_LOGOUT (also on /reload): if the addon's handler runs
-- first there too, it has put its live settings back into the global, and
-- the step's change gets saved. Steps must be idempotent.
local setups = {}
local setupLines = {}

local function runSetup(step, when)
    local function log(...)
        setupLines[#setupLines + 1] = string.format("0.00 setup %s: %s", step.name, line(when, ...))
    end
    local ok, err = pcall(step.fn, log)
    if not ok then
        log("ERROR", err)
    end
end

function ns.setup(addon, name, fn)
    local step = { addon = addon, name = name, fn = fn }
    setups[#setups + 1] = step
end

local setupFrame = CreateFrame("Frame")
setupFrame:RegisterEvent("ADDON_LOADED")
setupFrame:RegisterEvent("PLAYER_LOGOUT")
setupFrame:SetScript("OnEvent", function(_, event, addon)
    for _, step in ipairs(setups) do
        if event == "PLAYER_LOGOUT" then
            runSetup(step, "on PLAYER_LOGOUT")
        elseif step.addon == addon then
            runSetup(step, "on ADDON_LOADED")
        end
    end
    -- Nothing runs after logout, so its lines go into the last run.
    local runs = event == "PLAYER_LOGOUT" and BoProbeDB and BoProbeDB.runs
    local last = runs and runs[#runs]
    if last then
        for _, l in ipairs(setupLines) do
            last.lines[#last.lines + 1] = l
        end
        setupLines = {}
    end
end)

local function newRun(trigger)
    local version, build, _, interface = GetBuildInfo()
    local run = {
        trigger = trigger,
        time = time(),
        clock = GetTime(),
        build = string.format("%s (%s) %s", tostring(version), tostring(build), tostring(interface)),
        project = WOW_PROJECT_ID,
        lines = setupLines,
    }
    setupLines = {} -- setup lines go into the first run after they were logged
    local runs = BoProbeDB.runs
    runs[#runs + 1] = run
    while #runs > MAX_RUNS do
        table.remove(runs, 1)
    end
    return run
end

local function runAll(trigger)
    local run = newRun(trigger)
    for _, probe in ipairs(probes) do
        local function log(...)
            run.lines[#run.lines + 1] = string.format("%.2f %s: %s", GetTime() - run.clock, probe.name, line(...))
        end
        local ok, err = pcall(probe.fn, log, run)
        if not ok then
            log("ERROR", err)
        end
    end
    print(string.format("|cff88ccffProbe|r: %d probes ran (%s); /reload to save", #probes, trigger))
end

-- Records events with their arguments for a while, into the run that started it.
function ns.trace(log, events, seconds)
    local frame = CreateFrame("Frame")
    for _, event in ipairs(events) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", function(_, event, ...)
        log(event, ...)
    end)
    C_Timer.After(seconds, function()
        frame:UnregisterAllEvents()
        log("trace ended")
    end)
end

-- Calls fn(log) every interval seconds for a while, for state that changes
-- without an event (CVars, bindings while a ring is open).
function ns.sample(log, interval, seconds, fn)
    local ticker
    local stopAt = GetTime() + seconds
    ticker = C_Timer.NewTicker(interval, function()
        if GetTime() >= stopAt then
            ticker:Cancel()
            log("sampling ended")
            return
        end
        local ok, err = pcall(fn, log)
        if not ok then
            log("ERROR", err)
            ticker:Cancel()
        end
    end)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    BoProbeDB = type(BoProbeDB) == "table" and BoProbeDB or {}
    BoProbeDB.runs = type(BoProbeDB.runs) == "table" and BoProbeDB.runs or {}
    runAll("login")
end)

SLASH_BOPROBE1 = "/probe"
SlashCmdList.BOPROBE = function()
    runAll("slash")
end
