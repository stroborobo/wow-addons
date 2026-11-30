-- A remote eye for an agent outside the game. Probes written in Probes.lua run
-- at login and on /probe; what they log lands in BoProbeDB, which the client
-- writes to SavedVariables only on /reload or logout. So the loop is: agent
-- edits Probes.lua, player types /reload, agent reads the SavedVariables file.
-- Trimming to MAX_RUNS happens when a run starts, so it needs no restart.
-- Runs suit short tests (log in, read, done). A probe that measures over days
-- keeps its answers in its own store instead (ns.store), which never rotates.
local ADDON, ns = ...

local MAX_RUNS = 5 -- older runs are dropped so the file stays small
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
-- A probe runs in Retail only with opts.retail: the Forever probes there broke
-- Blizzard's own UI (Text to Speech, Cooldown Viewer: "attempt to call a nil
-- value" by the thousand, gone with Probe off; which probe was never isolated).
function ns.add(name, fn, opts)
    probes[#probes + 1] = { name = name, fn = fn, retail = opts and opts.retail or false }
end

local isRetail = WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
ns.isRetail = isRetail
local function runsHere(probe)
    return probe.retail or not isRetail
end

-- The probe's own table in BoProbeDB.results, kept across runs: a probe
-- writes what it wants to know there (counts, first sightings), so the file
-- stays small without dropping rare events.
function ns.store(name)
    local results = BoProbeDB.results
    results[name] = type(results[name]) == "table" and results[name] or {}
    return results[name]
end

-- Appends a dated line to store.recent, keeping the newest max: the order of
-- events, for what can only be inferred from one event and the next.
function ns.remember(store, max, ...)
    store.recent = type(store.recent) == "table" and store.recent or {}
    local recent = store.recent
    recent[#recent + 1] = date("%Y-%m-%d %H:%M:%S ") .. line(...)
    while #recent > max do
        table.remove(recent, 1)
    end
end

-- The client build as one string; Facts.lua stamps its answers with it too.
local function buildString()
    local version, build, _, interface = GetBuildInfo()
    return string.format("%s (%s) %s", tostring(version), tostring(build), tostring(interface))
end
ns.buildString = buildString

local function newRun(trigger)
    local run = {
        trigger = trigger,
        time = time(),
        clock = GetTime(),
        build = buildString(),
        project = WOW_PROJECT_ID,
        lines = {},
    }
    local runs = BoProbeDB.runs
    runs[#runs + 1] = run
    while #runs > MAX_RUNS do
        table.remove(runs, 1)
    end
    return run
end

local function runAll(trigger)
    local run = newRun(trigger)
    local count = 0
    for _, probe in ipairs(probes) do
        if runsHere(probe) then
            count = count + 1
            local function log(...)
                run.lines[#run.lines + 1] = string.format("%.2f %s: %s", GetTime() - run.clock, probe.name, line(...))
            end
            local ok, err = pcall(probe.fn, log, run)
            if not ok then
                log("ERROR", err)
            end
        end
    end
    print(string.format("|cff88ccffProbe|r: %d probes ran (%s); /reload to save", count, trigger))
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
    BoProbeDB.results = type(BoProbeDB.results) == "table" and BoProbeDB.results or {}
    -- A deleted probe's store goes too: its answer lives in the notes, and
    -- the file stays small.
    local names = {}
    for _, probe in ipairs(probes) do names[probe.name] = true end
    for name in pairs(BoProbeDB.results) do
        if not names[name] then BoProbeDB.results[name] = nil end
    end
    runAll("login")
end)

-- Entries in the Bo's stuff minimap menu (Quartermaster): the same as typing
-- "/probe NAME", for probes Probes.lua lists with ns.menu.
BoStuffMenu = BoStuffMenu or {}
function ns.menu(name, text)
    table.insert(BoStuffMenu, { text = "Probe: " .. text, func = function() runAll(name) end })
end

SLASH_BOPROBE1 = "/probe"
-- "/probe" runs the default probes, "/probe NAME" also the on-demand one,
-- "/probe facts off|on" switches the client-facts listener (Facts.lua).
SlashCmdList.BOPROBE = function(msg)
    local name, rest = (msg or ""):match("^%s*(%S+)%s*(.-)%s*$")
    if name == "facts" then
        ns.factsCommand(rest)
        return
    end
    runAll(name or "slash")
end
