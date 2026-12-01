-- Runs Bo_Probe outside the game with minimal WoW API stubs, to catch errors in
-- Probe.lua or Probes.lua before a reload. Usage: lua tools/probe-smoke.lua
-- Stubs only what the framework itself calls; a probe that uses other API
-- shows up as an ERROR line, which is expected here.
local t = 0
function GetTime() t = t + 0.5; return t end
function GetBuildInfo() return "0.0.0", "0", "stub", 0 end
time = os.time
SlashCmdList = {}
local onEvent
function CreateFrame()
    return {
        RegisterEvent = function() end,
        UnregisterAllEvents = function() end,
        UnregisterEvent = function() end,
        -- the first frame is Probe.lua's own: its handler starts the run
        SetScript = function(_, _, f) onEvent = onEvent or f end,
    }
end
function GetNumMacros() return 0, 0 end
function geterrorhandler() return function() end end
function seterrorhandler() end
C_Timer = {
    After = function(_, f) f() end,
    NewTicker = function() return { Cancel = function() end } end,
}

local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
local failed = false
ns.add("smoke", function() error("expected failure") end)
onEvent()
local run = BoProbeDB.runs[1]
for _, l in ipairs(run.lines) do
    print(l)
end
local last = run.lines[#run.lines] or ""
if not last:find("smoke: \"ERROR\"") then
    print("FAIL: a failing probe was not caught and logged")
    failed = true
end

-- "record" runs only from its menu entry, and the chat line says to reload
local entry
for _, item in ipairs(BoStuffMenu or {}) do
    if item.text == "Probe: record" then entry = item end
end
if not entry then
    print("FAIL: no menu entry \"Probe: record\"")
    failed = true
else
    if not entry.icon then
        print("FAIL: the entry \"Probe: record\" has no icon")
        failed = true
    end
    local said, real = {}, print
    print = function(s) said[#said + 1] = s end
    entry.func()
    print = real
    local newest = BoProbeDB.runs[#BoProbeDB.runs]
    if newest.trigger ~= "record" then
        print("FAIL: the entry ran with trigger " .. tostring(newest.trigger))
        failed = true
    end
    if not (said[1] and said[1]:find("Reload to save", 1, true)) then
        print("FAIL: the chat line does not tell Bo to Reload: " .. tostring(said[1]))
        failed = true
    end
end
-- Bo's stuff menu order: probe entries first, the newest first, whatever
-- other addons added before or after
do
    local function index(text)
        for i, item in ipairs(BoStuffMenu) do if item.text == text then return i end end
    end
    ns.menu("order-old", "order old", "icon")
    ns.menu("order-new", "order new", "icon")
    table.insert(BoStuffMenu, { text = "Other late" })
    local last = 0
    for i, item in ipairs(BoStuffMenu) do
        if item.text:find("^Probe:") then last = i end
    end
    local function expect(ok, message) if not ok then print("FAIL: " .. message) failed = true end end
    expect(index("Probe: order new") == 1, "the newest probe is not the first entry")
    expect(index("Probe: order old") == 2, "the older probe is not right after the newest")
    expect(index("Other late") > last, "another addon's entry is above a probe")
end
os.exit(failed and 1 or 0)
