-- The "gamepad check" probe against a fake client: it runs only from its menu
-- entry, records devices and CVars, notices a gamepad whose state changes (and
-- one whose state stays dead), lists the frames that take gamepad buttons, and
-- toggles GamePadEnable only out of combat.
-- Usage: direnv exec . lua tools/probe-padcheck-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local t = 0
function GetTime() t = t + 0.5; return t end
function GetBuildInfo() return "0.0.0", "0", "stub", 0 end
time = os.time
date = os.date
SlashCmdList = {}
local onEvent
function CreateFrame()
    return { RegisterEvent = function() end, UnregisterAllEvents = function() end,
        UnregisterEvent = function() end, SetScript = function(_, _, f) onEvent = onEvent or f end }
end
function GetNumMacros() return 0, 0 end
function geterrorhandler() return function() end end
function UnitGUID() return "Player-1" end
C_Timer = { After = function(_, f) f() end }
local entry, tick -- advances the gamepad's state before each sample
-- the ticker runs after the probe returned, as in the game: its object exists
-- when the first tick comes
local pending
C_Timer.NewTicker = function(_, fn, n)
    local ticker = { cancelled = false }
    function ticker:Cancel() self.cancelled = true end
    pending = function()
        for i = 1, n do
            if ticker.cancelled then break end
            tick(i)
            fn()
        end
    end
    return ticker
end
local function press() entry.func(); pending() end

local raw, mapped = { buttons = { a = false }, axes = { lx = 0 } }, { buttons = { PAD1 = false } }
local live = true
C_GamePad = {
    IsEnabled = function() return true end,
    GetActiveDeviceID = function() return 4 end,
    GetCombinedDeviceID = function() return 9 end,
    GetAllDeviceIDs = function() return { 4, 9 } end,
    GetDeviceRawState = function() return raw end,
    GetDeviceMappedState = function() return mapped end,
}
local cvars = { GamePadEnable = "1", GamePadBackend = "0" }
local setCalls = {}
function GetCVar(n) return cvars[n] end
function SetCVar(n, v) if n == "GamePadEnable" then setCalls[#setCalls + 1] = n .. "=" .. v end cvars[n] = v end -- other probes set CVars too
local combat = false
function InCombatLockdown() return combat end
function GetCurrentKeyBoardFocus() return nil end

local function frame(name, enabled, shown)
    local f = { name = name }
    function f:IsGamePadButtonEnabled() return enabled end
    function f:IsShown() return shown end
    function f:IsVisible() return shown end
    function f:GetEffectiveAlpha() return 1 end
    function f:GetPropagateKeyboardInput() return false end
    function f:GetName() return self.name end
    function f:GetParent() return nil end
    return f
end
local frames = { frame("PadFrame", true, true), frame("Hidden", true, false), frame("Plain", false, true) }
function EnumerateFrames(prev)
    if not prev then return frames[1] end
    for i, f in ipairs(frames) do if f == prev then return frames[i + 1] end end
end

local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
onEvent()
check("login does not run it", BoProbeDB.results.padcheck, nil)

entry = nil
for _, item in ipairs(BoStuffMenu) do if item.text == "Probe: gamepad check" then entry = item end end
check("menu entry exists", entry ~= nil, true)
check("menu entry has an icon", entry.icon ~= nil, true)

local said = {}
local real = print
print = function(s) said[#said + 1] = s end

-- a live gamepad: a button and a stick move during the 3 seconds
tick = function(i)
    raw.buttons.a = i > 10 and i < 20
    raw.axes.lx = i > 5 and 0.5 or 0
    mapped.buttons.PAD1 = i > 10 and i < 20
end
press()
local first = BoProbeDB.results.padcheck.checks[1]
check("30 samples in 3 seconds", first.samples, 30)
check("raw changes seen", first.rawChangeCount > 0, true)
check("mapped changes seen", first.mappedChangeCount > 0, true)
check("starting state is not a change", first.rawChanges[1]:find("nil%->") == nil, true)
check("devices recorded", first.before.activeDevice .. "," .. first.before.combinedDevice, "4,9")
check("device list recorded", first.before.allDevices, "4,9")
check("CVar recorded", first.cvars.GamePadEnable, "1")
check("only the shown gamepad frame listed", #first.frames, 1)
check("frame name recorded", first.frames[1].frame, "PadFrame")
check("keyboard focus recorded", first.keyboardFocus, "none")
check("CVar toggled off then on", table.concat(setCalls, ";"), "GamePadEnable=0;GamePadEnable=1")
local function said_(text) for _, l in ipairs(said) do if l:find(text, 1, true) then return true end end return false end
check("chat said what to do", said_("press gamepad buttons"), true)
check("chat asks about the toggled gamepad", said_("gamepad toggled - does the gamepad work now?"), true)
check("chat one-line result", said_("raw changed yes, mapped changed yes"), true)

-- a dead gamepad, in combat: nothing changes, nothing is toggled
tick = function() end
combat, setCalls, said = true, {}, {}
press()
local second = BoProbeDB.results.padcheck.checks[2]
check("dead gamepad: no raw change", second.rawChangeCount, 0)
check("dead gamepad: result says no", said_("raw changed no, mapped changed no"), true)
check("in combat: not toggled", #setCalls, 0)
check("in combat: says so", second.toggled, "skipped: in combat")
print = real
finish()
