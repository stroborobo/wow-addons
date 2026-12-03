-- The "gamepads" probe (a six-step wizard) against a fake client: it runs only from its menu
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
        return function(self, ...)
            if k == "SetText" then self.textValue = ... end
            if k == "GetText" then return self.textValue end
            if k == "SetShown" then self.shown = ... and true or false end
            if k == "Disable" then self.disabled = true end
            if k == "Enable" then self.disabled = false end
        end
    end })
end
function CreateFrame(kind, name, _, template)
    local w = widget(name)
    function w:SetScript(which, fn) if name == nil and not template and not onEvent then onEvent = fn end self.scripts[which] = fn end
    function w:Show() self.shown = true end
    function w:Hide() self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
    function w:CreateFontString(_, _, font) local f = widget(); f.font = font; return f end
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

local BUTTONS = { [0] = "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PADLSHOULDER" }
local raw = { name = "Joy-Con (R)", vendorID = 1406, productID = 8199, rawButtonCount = 4, rawAxisCount = 2,
    rawButtons = { [0] = false, false, false, false, false, false }, rawAxes = { [0] = 0, [1] = 0 } }
local mapped = { name = "Joy-Con (R)", labelStyle = "Letters", buttonCount = 4, axisCount = 2, stickCount = 1,
    buttons = { [0] = false, false, false, false, false, false }, axes = { [0] = 0 }, sticks = { [0] = { x = 0, y = 0, len = 0 } } }
-- as on Bo's client: the active device is the combined one (no raw state), the
-- device IDs change between sessions (joyId), an Xbox gamepad is connected too,
-- and one generic config has an empty configID and answers for unknown IDs
local COMBINED, XBOX_ID = 5, 3
local joyId = 1
local xboxRaw = { name = "Xbox Elite 2", vendorID = 1118, productID = 2834, rawButtonCount = 16, rawAxisCount = 6,
    rawButtons = { [13] = false }, rawAxes = {} }
local xboxMapped = { name = "Xbox Elite 2", labelStyle = "Xbox", buttonCount = 16, axisCount = 6, stickCount = 2,
    buttons = { [13] = false }, axes = {}, sticks = {} }
local generic = { configID = {}, name = "generic", rawButtonMappings = {}, rawAxisMappings = {}, axisConfigs = {}, stickConfigs = {} }
local configs, calls, combat, failSet, deleted = {}, {}, false, false, nil
local function key(id) return tostring(id.vendorID) .. "/" .. tostring(id.productID) end
BUTTONS[13] = "PADDLEFT"
C_GamePad = {
    IsEnabled = function() return true end,
    GetActiveDeviceID = function() return COMBINED end,
    GetCombinedDeviceID = function() return COMBINED end,
    GetAllDeviceIDs = function() return { joyId, XBOX_ID } end,
    GetDeviceRawState = function(id) if id == joyId then return raw elseif id == XBOX_ID then return xboxRaw end end,
    GetDeviceMappedState = function(id) if id == joyId then return mapped elseif id == XBOX_ID then return xboxMapped end end,
    ButtonIndexToBinding = function(i) return BUTTONS[i] end,
    AxisIndexToConfigName = function(i) return "axis" .. i end,
    StickIndexToConfigName = function(i) return "stick" .. i end,
    GetAllConfigIDs = function() local ids = { generic.configID } for _, c in pairs(configs) do ids[#ids + 1] = c.configID end return ids end,
    GetConfig = function(id) return configs[key(id)] or generic end,
    SetConfig = function(c) calls[#calls + 1] = "SetConfig"; if failSet then error("SetConfig HasRestrictions") end configs[key(c.configID)] = c end,
    DeleteConfig = function(id) calls[#calls + 1] = "DeleteConfig"; deleted = key(id); configs[key(id)] = nil end,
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

-- seen entries keyed by device ID, as an earlier version wrote them, are dropped
BoProbeDB.results.gamepads = { seen = { [1] = { [13] = "PADDLEFT" } } }
entry.func()
local store = BoProbeDB.results.gamepads
check("old device-ID entries of seen are dropped", store.seen[1], nil)
check("snapshot: active device is the combined one", store.snapshot.active, COMBINED)
check("snapshot: raw state of the device", store.snapshot.devices[1].raw.vendorID, 1406)
check("snapshot: the combined device has no state, no crash", #store.snapshot.devices, 3)
check("snapshot: mapped state", store.snapshot.devices[1].mapped.labelStyle, "Letters")
check("snapshot: CVars", store.snapshot.cvars.GamePadBackend, "0")
check("snapshot: only the generic config", #store.snapshot.configs, 1)
check("window exists and closes on Escape", UISpecialFrames[1], "BoProbeGamepadsFrame")
check("window: opened", BoProbeGamepadsFrame.shown, true)
local W = BoProbeGamepadsFrame
local function go(n)
    for _ = 1, 10 do
        local current = tonumber(W.count.textValue:match("Step (%d+)"))
        if current == n then return end
        (current < n and W.next or W.back).scripts.OnClick()
    end
end
check("wizard: step 1 of 7", W.count.textValue, "Step 1 of 7")
check("wizard: the instruction is in large type", W.instruction.font, "GameFontHighlightLarge")
check("wizard: the step text has the wording", W.instruction.textValue:find("Connect the Joy-Con", 1, true) ~= nil, true)
check("wizard: the live area is not the small font", W.text.font, "GameFontHighlight")
check("wizard: step 1 shows the snapshot", W.text.textValue:find("Joy%-Con %(R%)") ~= nil, true)
check("wizard: Back is off on step 1", W.back.disabled, true)
check("wizard: no action button on step 1", W.test.shown == false and W.undo.shown == false, true)
W.next.scripts.OnClick()
check("wizard: step 2", W.count.textValue .. "|" .. W.instruction.textValue:sub(1, 20), "Step 2 of 7|Press every Joy-Con ")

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
-- a shoulder button (not a face button): kept as it is in the config
raw.rawButtons[5], mapped.buttons[5] = true, true
step()
raw.rawButtons[5], mapped.buttons[5] = false, false
step()
check("presses logged", #store.recent, 3)

-- the Xbox gamepad is pressed too: its own seen entry, and it becomes the target
xboxRaw.rawButtons[13], xboxMapped.buttons[13] = true, true
step()
xboxRaw.rawButtons[13], xboxMapped.buttons[13] = false, false
step()
check("seen is per product: the Xbox press is not the Joy-Con's", store.seen["1118/2834"][13] .. "|" .. tostring(store.seen["1406/8199"][13]), "PADDLEFT|nil")
check("seen has no device-ID keys", store.seen[joyId], nil)
go(4)
check("swap step: the instruction says to press a Joy-Con button", W.instruction.textValue:find("Press any Joy-Con button", 1, true) ~= nil, true)
check("swap step: the target is the controller pressed last", W.text.textValue:find("Target: Xbox Elite 2 (1118/2834)", 1, true) ~= nil, true)
go(2)
raw.rawButtons[0], mapped.buttons[0] = true, true
step()
raw.rawButtons[0], mapped.buttons[0] = false, false
step()

-- the stick step, read only: a push is one line, values are stored per product
go(3)
check("stick step: instruction", W.instruction.textValue:find("Push the stick fully up", 1, true) ~= nil, true)
check("stick step: big text", W.textFont, "GameFontHighlightLarge")
step()
check("stick step: shows the raw axes", W.text.textValue:find("Raw axes: 0=0.00  1=0.00", 1, true) ~= nil, true)
local function stickLines() local n = 0 for _, l in ipairs(BoProbeDB.runs[#BoProbeDB.runs].lines) do if l:find("gamepads: \"stick\"", 1, true) then n = n + 1 end end return n end
check("stick step: nothing moved, nothing logged", stickLines(), 0)
raw.rawAxes[1], mapped.axes[0], mapped.sticks[0].y = 1, 1, 1
step(); step(); step()
check("stick step: one line for the push", stickLines(), 1)
check("stick step: raw, mapped and stick in it", logged("raw axis 1 = 1.00; mapped axis 0 (axis0) = 1.00; stick 0 (stick0) 0.00,1.00"), true)
raw.rawAxes[1], mapped.axes[0], mapped.sticks[0].y = -1, -1, -1
step()
check("stick step: the opposite push is another line", stickLines(), 2)
check("stick step: min and max stored under the product", store.axes["1406/8199"].raw[1].min .. "," .. store.axes["1406/8199"].raw[1].max, "-1,1")
check("stick step: the lines are stored too", #store.axes["1406/8199"].log, 2)
raw.rawAxes[1], mapped.axes[0], mapped.sticks[0].y = 0, 0, 0
step()
check("stick step: no config written", #calls, 0)
go(2)
check("other steps: normal text size", W.textFont, "GameFontHighlight")
-- remap: out of combat only, on the swap step
go(4)
check("swap step: the target is now the Joy-Con", W.text.textValue:find("Target: Joy-Con (R) (1406/8199)", 1, true) ~= nil, true)
check("swap step: the swap button shows, undo does not", W.test.shown == true and W.undo.shown == false, true)
check("swap step: says which two buttons it will swap", W.text.textValue:find("Will swap: raw 0 PAD1 -> PAD3, raw 2 PAD3 -> PAD1", 1, true) ~= nil, true)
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
local byIndex = {}
for _, m in ipairs(set.rawButtonMappings) do byIndex[m.rawIndex] = m.button end
check("remap: the two lowest face buttons swapped", byIndex[0] .. byIndex[2], "PAD3PAD1")
check("remap: every other seen button keeps its binding", byIndex[5] .. "|" .. #set.rawButtonMappings, "PADLSHOULDER|3")
check("remap: results logged verbatim", logged("SetConfig  \"returned\"") or logged("returned"), true)
check("remap: chat said so", said_("SetConfig ok, ApplyConfigs ok"), true)
check("remap: stored", store.remap.set, true)
check("remap: the generic config did not count as the device's", #store.snapshot.configs, 2)
check("remap: the active (combined) device did not matter", store.remap.vendorID .. "/" .. store.remap.productID, "1406/8199")
check("remap: mapped state logged", logged("after remap mapped state"), true)
step()
check("remap: the result shows in the wizard", W.text.textValue:find("Result: remap: SetConfig ok", 1, true) ~= nil, true)
go(5)
check("check step: question, no action button", W.instruction.textValue:find("does each now do", 1, true) ~= nil and W.test.shown == false, true)
check("check step: shows the swapped pair", W.text.textValue:find("Swapped: raw 0", 1, true) ~= nil, true)
check("check step: shows what the client reports for the two", W.text.textValue:find("Read back from the client now: raw 0 -> PAD3, raw 2 -> PAD1", 1, true) ~= nil, true)
check("check step: says the stick may stop working", W.instruction.textValue:find("If the stick stops working", 1, true) ~= nil, true)

-- while the remap is set `seen` is frozen and presses are logged as after-swap
mapped.buttons[1], raw.rawButtons[0] = true, true
step()
mapped.buttons[1], raw.rawButtons[0] = false, false
step()
check("frozen: seen keeps the observed default", store.seen["1406/8199"][0], "PAD1")
check("frozen: the press is logged as after swap", store.recent[#store.recent]:find("after swap: Joy-Con (R): raw 0 -> 1=PAD2", 1, true) ~= nil, true)

-- an action-blocked event is logged while the window is open
W.scripts.OnEvent(W, "ADDON_ACTION_BLOCKED", "Bo_Probe", "SetConfig()")
check("ADDON_ACTION_BLOCKED is logged", logged("ADDON_ACTION_BLOCKED"), true)

-- a second press of the button keeps the existing config
calls = {}
BoProbeGamepadsFrame.test.scripts.OnClick()
check("existing config: nothing set", #calls, 0)
check("existing config: kept in the store", store.keptConfig["1406/8199"] ~= nil, true)

-- reopened with the remap set (the controller may be dead): straight to Undo
BoProbeGamepadsFrame:Hide()
entry.func()
check("reopened with a remap: on the undo step", W.count.textValue, "Step 6 of 7")
check("reopened with a remap: names the device, says to use the mouse", W.instruction.textValue:find("Joy-Con (R)", 1, true) ~= nil and W.instruction.textValue:find("with the mouse", 1, true) ~= nil, true)
check("reopened with a remap: the undo button shows", W.undo.shown, true)
go(5)
-- undo, on its step
go(6)
check("undo step: the undo button shows", W.undo.shown == true and W.test.shown == false, true)
BoProbeGamepadsFrame.undo.scripts.OnClick()
step()
check("undo: the result shows in the wizard", W.text.textValue:find("Result: undo: DeleteConfig ok", 1, true) ~= nil, true)
check("undo: DeleteConfig then ApplyConfigs", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")
check("undo: config gone", configs["1406/8199"], nil)
check("undo: deleted the stored remap's ID", deleted, "1406/8199")
go(7)
check("last step: done, Next is off", W.instruction.textValue:find("Close with Escape", 1, true) ~= nil and W.next.disabled, true)
go(5)
check("Back goes to step 5", W.count.textValue, "Step 5 of 7")
calls = {}
BoProbeGamepadsFrame.undo.scripts.OnClick()
check("undo without a remap of the probe: nothing deleted", #calls, 0)

-- an error of SetConfig is logged and said, not raised
store.keptConfig = nil
failSet = true
go(4)
check("on the swap step", W.count.textValue, "Step 4 of 7")
raw.rawButtons[0], mapped.buttons[0] = true, true -- the window was reopened: a press sets the target again
step()
raw.rawButtons[0], mapped.buttons[0] = false, false
step()
BoProbeGamepadsFrame.test.scripts.OnClick()
check("SetConfig error: logged", logged("HasRestrictions"), true)
check("SetConfig error: said in chat", said_("SetConfig failed"), true)
failSet = false

-- a new session: the Joy-Con has another device ID, its seen presses still count
BoProbeGamepadsFrame:Hide()
joyId = 2
entry.func()
raw.rawButtons[2], mapped.buttons[2] = true, true
step()
raw.rawButtons[2], mapped.buttons[2] = false, false
step()
check("new device ID: still one entry for the product", store.seen["1406/8199"][2], "PAD3")
check("new device ID: no entry keyed by it", store.seen[2], nil)
go(4)
check("new device ID: the target is found by its product", W.text.textValue:find("Target: Joy-Con (R) (1406/8199)", 1, true) ~= nil, true)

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
