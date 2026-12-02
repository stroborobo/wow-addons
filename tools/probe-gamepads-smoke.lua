-- The "gamepads" probe against a fake client: it runs only from its menu
-- entry, takes a snapshot (devices, states, configs, CVars), logs each new
-- press as "name: raw N -> BINDING", sets a swap config only out of combat
-- (and keeps an existing one), undoes only its own remap, reports an error of
-- SetConfig instead of raising, and a client without C_GamePad says so.
-- Usage: direnv exec . lua tools/probe-gamepads-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local t = 0
function GetTime() t = t + 0.5; return t end
function GetBuildInfo() return "0.0.0", "0", "stub", 0 end
time = os.time
date = os.date
SlashCmdList = {}
UISpecialFrames = {}
tinsert = table.insert
UIParent = {}
local onEvent
local windows = {}
local function widget(name)
    local w = { name = name, scripts = {}, shown = false }
    return setmetatable(w, { __index = function(_, k)
        if k:find("^%l") or k == "TitleText" then return nil end
        local fn = function(self, ...) if k == "SetText" then self.textValue = ... end end
        return fn
    end })
end
function CreateFrame(kind, name, _, template)
    local w = widget(name)
    function w:SetScript(which, fn) if name == nil and not template and not onEvent then onEvent = fn end self.scripts[which] = fn end
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
    function w:CreateFontString() local f = widget(); f.SetText = function(s, x) s.textValue = x end; return f end
    if name then _G[name] = w; windows[#windows + 1] = w end
    return w
end
function GetNumMacros() return 0, 0 end
function geterrorhandler() return function() end end
function UnitGUID() return "Player-1" end
C_Timer = { After = function(_, f) f() end }
local ticker
C_Timer.NewTicker = function(_, fn)
    ticker = { fn = fn, cancelled = false }
    function ticker:Cancel() self.cancelled = true end
    return ticker
end
local function step() if not ticker.cancelled then ticker.fn() end end

local BUTTONS = { [0] = "PAD1", "PAD2", "PAD3", "PAD4" }
local raw = { name = "Joy-Con (R)", vendorID = 1406, productID = 8199, rawButtonCount = 4, rawAxisCount = 2,
    rawButtons = { [0] = false, false, false, false }, rawAxes = {} }
local mapped = { name = "Joy-Con (R)", labelStyle = "Letters", buttonCount = 4, axisCount = 2, stickCount = 1,
    buttons = { [0] = false, false, false, false }, axes = {}, sticks = {} }
local configs, calls, combat, failSet = {}, {}, false, false
local function key(id) return id.vendorID .. "/" .. id.productID end
C_GamePad = {
    IsEnabled = function() return true end,
    GetActiveDeviceID = function() return 4 end,
    GetCombinedDeviceID = function() return 9 end,
    GetAllDeviceIDs = function() return { 4 } end,
    GetDeviceRawState = function(id) if id == 4 then return raw end end,
    GetDeviceMappedState = function(id) if id == 4 then return mapped end end,
    ButtonIndexToBinding = function(i) return BUTTONS[i] end,
    GetAllConfigIDs = function() local ids = {} for _, c in pairs(configs) do ids[#ids + 1] = c.configID end return ids end,
    GetConfig = function(id) return configs[key(id)] end,
    SetConfig = function(c) calls[#calls + 1] = "SetConfig"; if failSet then error("SetConfig HasRestrictions") end configs[key(c.configID)] = c end,
    DeleteConfig = function(id) calls[#calls + 1] = "DeleteConfig"; configs[key(id)] = nil end,
    ApplyConfigs = function() calls[#calls + 1] = "ApplyConfigs" end,
}
local cvars = { GamePadEnable = "1", GamePadSingleActiveID = "0", GamePadBackend = "0" }
function GetCVar(n) return cvars[n] end
function InCombatLockdown() return combat end

local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
onEvent()
check("login does not run it", BoProbeDB.results.gamepads, nil)
local entry
for _, item in ipairs(BoStuffMenu) do if item.text == "Probe: gamepads" then entry = item end end
check("menu entry exists, first", entry ~= nil and BoStuffMenu[1] == entry, true)

local said = {}
local real = print
print = function(s) said[#said + 1] = s end
local function said_(text) for _, l in ipairs(said) do if l:find(text, 1, true) then return true end end return false end
local function logged(text)
    for _, l in ipairs(BoProbeDB.runs[#BoProbeDB.runs].lines) do if l:find(text, 1, true) then return true end end
    return false
end

entry.func()
local store = BoProbeDB.results.gamepads
check("snapshot: active device", store.snapshot.active, 4)
check("snapshot: raw state of the device", store.snapshot.devices[1].raw.vendorID, 1406)
check("snapshot: the combined device has no state, no crash", #store.snapshot.devices, 2)
check("snapshot: mapped state", store.snapshot.devices[1].mapped.labelStyle, "Letters")
check("snapshot: CVars", store.snapshot.cvars.GamePadBackend, "0")
check("snapshot: no config yet", #store.snapshot.configs, 0)
check("window exists and closes on Escape", UISpecialFrames[1], "BoProbeGamepadsFrame")
check("window: opened", BoProbeGamepadsFrame.shown, true)
check("window: summary shows the device", BoProbeGamepadsFrame.text.textValue:find("Joy%-Con %(R%)") ~= nil, true)

-- a press: raw 2 and mapped 2 go down together
raw.rawButtons[2], mapped.buttons[2] = true, true
step(); step()
check("press: logged once with the binding", store.recent and #store.recent, 1)
check("press: text", store.recent[1]:find("Joy-Con (R): raw 2 -> 2=PAD3", 1, true) ~= nil, true)
check("press: also in the run log", logged("Joy-Con (R): raw 2 -> 2=PAD3"), true)
check("press: shown as down", BoProbeGamepadsFrame.text.textValue:find("raw 2, 2=PAD3", 1, true) ~= nil, true)
raw.rawButtons[2], mapped.buttons[2] = false, false
raw.rawButtons[0], mapped.buttons[0] = true, true
step()
raw.rawButtons[0], mapped.buttons[0] = false, false
step()
check("two presses logged", #store.recent, 2)

-- remap: out of combat only
said = {}
combat = true
BoProbeGamepadsFrame.test.scripts.OnClick()
check("in combat: nothing set", #calls, 0)
check("in combat: says so", said_("in combat"), true)
combat = false
BoProbeGamepadsFrame.test.scripts.OnClick()
check("remap: SetConfig then ApplyConfigs", table.concat(calls, ","), "SetConfig,ApplyConfigs")
local set = configs["1406/8199"]
check("remap: for the device's vendor and product", set ~= nil, true)
check("remap: the two seen raw buttons swapped", set.rawButtonMappings[1].rawIndex .. set.rawButtonMappings[1].button .. set.rawButtonMappings[2].rawIndex .. set.rawButtonMappings[2].button, "0PAD32PAD1")
check("remap: chat said so", said_("SetConfig ok, ApplyConfigs ok"), true)
check("remap: stored", store.remap.set, true)
check("remap: snapshot taken again, with the config", #store.snapshot.configs, 1)
check("remap: mapped state logged", logged("after remap mapped state"), true)

-- a second press of the button keeps the existing config
calls = {}
BoProbeGamepadsFrame.test.scripts.OnClick()
check("existing config: nothing set", #calls, 0)
check("existing config: kept in the store", store.keptConfig["1406/8199"] ~= nil, true)

-- undo
BoProbeGamepadsFrame.undo.scripts.OnClick()
check("undo: DeleteConfig then ApplyConfigs", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")
check("undo: config gone", configs["1406/8199"], nil)
calls = {}
BoProbeGamepadsFrame.undo.scripts.OnClick()
check("undo without a remap of the probe: nothing deleted", #calls, 0)

-- an error of SetConfig is logged and said, not raised
store.keptConfig = nil
failSet = true
BoProbeGamepadsFrame.test.scripts.OnClick()
check("SetConfig error: logged", logged("HasRestrictions"), true)
check("SetConfig error: said in chat", said_("SetConfig failed"), true)
failSet = false

-- closing stops the polling
BoProbeGamepadsFrame:Hide()
check("hidden: polling stopped", ticker.cancelled, true)

-- a client without C_GamePad
C_GamePad = nil
said = {}
entry.func()
check("no C_GamePad: said", said_("no C_GamePad"), true)
print = real
finish()
