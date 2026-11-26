-- Replays a trace that Probe recorded in the game (watch topic "tracking")
-- against Bo_Reflex with stubbed WoW API, and checks that Reflex remembers
-- what it remembered in the game. So the stubs follow the real client: each
-- trace line gives the time, the event, dead or alive, the tracking types
-- that were on, and what Reflex had remembered at that moment.
--
-- Usage: direnv exec . lua tools/replay-tracking.lua TRACE
--   TRACE is a text file with one Probe line per line (data/traces/reflex-*.txt)
--   or a client's Bo_Probe.lua SavedVariables file.
-- Exit 0 when every line matches, 1 on a mismatch (listed), 2 on bad input.
--
-- A trace without GUIDs (recorded before Probe logged them) is split into
-- logins at each PLAYER_ALIVE after a pause; each login is replayed from
-- what Reflex had remembered at its first line. Timestamps have whole
-- seconds, so a mismatch while Reflex's 3 s remember delay is about to run
-- out is reported as ambiguous, not as a failure.
local path = arg[1]
if not path then io.stderr:write("usage: lua tools/replay-tracking.lua TRACE\n"); os.exit(2) end

local LOGIN_GAP = 10 -- seconds of silence before a PLAYER_ALIVE that start a new login
local SLACK = 1      -- seconds of timestamp rounding

local function readLines()
    if path:match("%.lua$") then
        local chunk = assert(loadfile(path))
        local env = {}
        setfenv(chunk, env)()
        local w = env.BoProbeDB and env.BoProbeDB.results and env.BoProbeDB.results.watch
        return w and w.tracking and w.tracking.recent or {}
    end
    local lines = {}
    for l in io.lines(path) do if l:match("%S") then lines[#lines + 1] = l end end
    return lines
end

local function list(s)
    local set = {}
    for name in (s or ""):gmatch("[^,]+") do
        name = name:match("^%s*(.-)%s*$")
        if name ~= "" and name ~= "none" then set[name] = true end
    end
    return set
end

-- "2026-11-25 22:46:21 "EVENT"  "alive"  "on: a, b"  "reflex: a"  ["guid: X"]"
local function parse(l)
    local y, mo, d, h, mi, s, rest = l:match("^(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+) (.*)$")
    if not y then return nil end
    local fields = {}
    for f in rest:gmatch('"(.-)"') do fields[#fields + 1] = f end
    local e = { time = os.time { year = y, month = mo, day = d, hour = h, min = mi, sec = s },
        event = fields[1], dead = fields[2] == "dead", raw = l }
    for i = 3, #fields do
        local key, value = fields[i]:match("^(%a+): ?(.*)$")
        if key == "on" then e.on = list(value)
        elseif key == "reflex" then e.reflex = list(value)
        elseif key == "guid" then e.guid = value end
    end
    if not (e.event and e.on and e.reflex) then return nil end
    return e
end

local entries = {}
for _, l in ipairs(readLines()) do
    local e = parse(l)
    if not e then io.stderr:write("not a tracking line: " .. l .. "\n"); os.exit(2) end
    entries[#entries + 1] = e
end
if #entries == 0 then io.stderr:write("no tracking lines in " .. path .. "\n"); os.exit(2) end

-- Tracking types the client offers: every name ever seen on. Names only in
-- Reflex's memory are leftovers in its SavedVariables, not types.
local typeNames = {}
for _, e in ipairs(entries) do for n in pairs(e.on) do typeNames[n] = true end end
local order = {}
for n in pairs(typeNames) do order[#order + 1] = n end
table.sort(order)

local logins, current = {}, nil
for i, e in ipairs(entries) do
    local prev = entries[i - 1]
    local new = not prev
        or (e.guid or prev.guid) and e.guid ~= prev.guid
        or not e.guid and e.event == "PLAYER_ALIVE" and not e.dead and e.time - prev.time >= LOGIN_GAP
    if new then current = {}; logins[#logins + 1] = current end
    current[#current + 1] = e
end

local function setString(set)
    local l = {}
    for n in pairs(set) do l[#l + 1] = n end
    table.sort(l)
    return #l > 0 and table.concat(l, ", ") or "none"
end

-- One login: a fresh Reflex with fresh stubs, seeded from the first line.
local function replay(login)
    local frames, timers, now = {}, {}, 0
    local dead = false
    local tracking = {}
    for i, n in ipairs(order) do tracking[i] = { name = n, active = false } end
    local switched = {}

    _G.CreateFrame = function()
        local f = { ev = {} }
        function f:RegisterEvent(e) self.ev[e] = true end
        f.RegisterUnitEvent = f.RegisterEvent
        function f:UnregisterEvent(e) self.ev[e] = nil end
        function f:SetScript(_, fn) self.fn = fn end
        frames[#frames + 1] = f
        return f
    end
    local function fire(e, ...) for _, f in ipairs(frames) do if f.ev[e] then f.fn(f, e, ...) end end end
    local function timer(d, fn, n)
        local t = { at = now + d, fn = fn, d = d, n = n or 1 }
        function t:Cancel() self.dead = true end
        timers[#timers + 1] = t
        return t
    end
    _G.C_Timer = { After = function(d, fn) timer(d, fn) end, NewTimer = timer, NewTicker = timer }
    local function advance(to)
        while true do
            table.sort(timers, function(a, b) return a.at < b.at end)
            local t = timers[1]
            if not t or t.at > to then break end
            table.remove(timers, 1); now = t.at
            if not t.dead then
                t.fn(); t.n = t.n - 1
                if t.n > 0 and not t.dead then t.at = now + t.d; timers[#timers + 1] = t end
            end
        end
        now = to
    end
    local function pendingNear()
        for _, t in ipairs(timers) do
            if not t.dead and math.abs(t.at - now) <= SLACK then return true end
        end
        return false
    end
    _G.C_CVar = { GetCVar = function() return "0" end, SetCVar = function() end }
    _G.C_Minimap = {
        GetNumTrackingTypes = function() return #tracking end,
        GetTrackingInfo = function(i) return tracking[i] end,
        SetTracking = function(i, v)
            tracking[i].active = v
            switched[#switched + 1] = string.format("+%ds %s", now, tracking[i].name)
        end,
    }
    _G.UnitGUID = function() return login[1].guid or "Player-replay" end
    _G.UnitIsDeadOrGhost = function() return dead end
    _G.BoQuartermasterDB = nil
    _G.BoReflexDB = { tracking = { [UnitGUID()] = {} } }
    for n in pairs(login[1].reflex) do BoReflexDB.tracking[UnitGUID()][n] = true end
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return {}, { AddInitializer = function() end } end,
        RegisterAddOnCategory = function() end, VarType = { Boolean = 1 },
        RegisterProxySetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() end,
    }
    _G.CreateSettingsListSectionHeaderInitializer = function() end
    _G.print = function() end

    local ns = {}
    for _, f in ipairs { "Situations", "Actions", "Tracking", "Rules" } do
        assert(loadfile("src/Bo_Reflex/" .. f .. ".lua"))("Bo_Reflex", ns)
    end
    fire("ADDON_LOADED", "Bo_Reflex")

    local mismatches, ambiguous = {}, {}
    local t0 = login[1].time
    for _, e in ipairs(login) do
        advance(e.time - t0)
        dead = e.dead
        for _, t in ipairs(tracking) do t.active = e.on[t.name] == true end
        local remembered = {}
        for n, v in pairs(BoReflexDB.tracking[UnitGUID()]) do if v == true then remembered[n] = true end end
        local got, want = setString(remembered), setString(e.reflex)
        if got ~= want then
            local m = string.format("+%ds %s: Reflex here remembers %s; in the game %s",
                e.time - t0, e.event, got, want)
            if pendingNear() then ambiguous[#ambiguous + 1] = m else mismatches[#mismatches + 1] = m end
        end
        fire(e.event)
    end
    advance(now + 60) -- let a restore run out
    return mismatches, ambiguous, switched
end

local failed = false
local realPrint = print
for i, login in ipairs(logins) do
    local mismatches, ambiguous, switched = replay(login)
    realPrint(string.format("login %d: %s, %d lines, %s", i, os.date("%Y-%m-%d %H:%M:%S", login[1].time),
        #login, login[1].guid or "no guid"))
    for _, m in ipairs(mismatches) do realPrint("  MISMATCH " .. m) end
    for _, m in ipairs(ambiguous) do realPrint("  ambiguous " .. m) end
    if #switched > 0 then realPrint("  Reflex here switched on: " .. table.concat(switched, "; ")) end
    failed = failed or #mismatches > 0
end
_G.print = realPrint
if failed then os.exit(1) end
print("ok")
