-- Twirl against a fake client: the index conventions (raw button Lua key =
-- raw index + 1, binding Lua key = binding index + 1, a config's rawIndex is
-- 0-based), learning the default of a button, SetConfig and DeleteConfig
-- each followed by ApplyConfigs, a config that is not Twirl's left alone
-- (while the generic one with an empty configID does not count), writes in
-- combat queued until it ends, layouts put back at login, and the window.
-- Usage: direnv exec . lua tools/twirl-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

SlashCmdList = {}
local now = 0
function GetTime() return now end
local combat = false
function InCombatLockdown() return combat end
local said = {}
local real = print
print = function(s) said[#said + 1] = s end
local function saidIt(text) for _, l in ipairs(said) do if l:find(text, 1, true) then return true end end return false end

-- widgets: every method is there and does nothing, except what the test reads
local frames = {}
local function widget(kind)
    local w = { kind = kind, shown = true, scripts = {}, events = {}, texts = {} }
    return setmetatable(w, { __index = function(_, k)
        if k:find("^%l") then return nil end
        return function(self, ...)
            if k == "SetText" then self.textValue = ... end
            if k == "SetShown" then self.shown = ... and true or false end
            if k == "Show" then self.shown = true end
            if k == "Hide" then self.shown = false end
            if k == "IsShown" then return self.shown end
            if k == "RegisterEvent" then self.events[...] = true end
            if k == "SetScript" then local which, fn = ...; self.scripts[which] = fn end
            if k == "HookScript" then local which, fn = ...; self.scripts[which] = fn end
            if k == "EnableGamePadButton" then self.gamepad = ... end
            if k == "EnableKeyboard" then self.keyboard = ... end
            if k == "SetPropagateKeyboardInput" then self.propagate = ... end
            if k == "SetValue" then self.value = ... end
            if k == "SetEnabled" then self.enabled = ... end
            if k == "SetupMenu" then self.menuFn = ... end
            if k == "SetDefaultText" then self.defaultText = ... end
            if k == "GetHeight" then return 300 end
            if k == "GetVerticalScroll" then return 0 end
            if k == "CreateFontString" or k == "CreateTexture" then return widget(k) end
            if k == "IsProtected" then return false end
        end
    end })
end
function CreateFrame(kind, name, parent, template)
    local w = widget(kind)
    w.name, w.template = name, template
    if template == "SquareIconButtonTemplate" then w.Icon = widget("Icon") end
    if template == "Metal2DropdownWithSteppersAndLabelTemplate" then w.Label = widget("Label"); w.Dropdown = widget("Dropdown") end
    if template == "ButtonFrameTemplate" then w.PortraitContainer = { portrait = widget("Texture") }; w.Inset = widget("Frame") end
    frames[#frames + 1] = w
    if name then _G[name] = w end
    return w
end
local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
C_Timer = { After = function(_, fn) fn() end, NewTicker = function(_, fn) return { fn = fn, Cancel = function(self) self.cancelled = true end } end }
BoStuffMenu = nil
function BoCore_scrollListStub() end
BoCore = {
    panel = function(spec)
        local h = {}
        function h:toggle()
            if not h.frame then h.frame = CreateFrame("Frame", spec.name, nil, "ButtonFrameTemplate"); spec.build(h.frame) end
            h.frame:Show(); if h.frame.scripts.OnShow then h.frame.scripts.OnShow(h.frame) end
        end
        return h
    end,
    scrollList = function() return widget("Scroll"), widget("Content") end,
    clipRows = function() end,
    stepper = function(parent, _, _, defaultText, items, isSelected, select)
        local f = CreateFrame("Frame", nil, parent, "Metal2DropdownWithSteppersAndLabelTemplate")
        f.Dropdown.defaultText = defaultText
        f.Dropdown.SetSelectionTranslator = function() end
        f.Dropdown.menuFn = function(_, root)
            for _, item in ipairs(items()) do root:CreateRadio(item.text, isSelected, select, item.value) end
        end
        return f
    end,
    updateStepper = function(f, enabled) f:SetEnabled(enabled) end,
}
for _, font in ipairs({ "GameFontHighlightLarge", "GameFontHighlight", "GameFontNormal", "GameFontDisable" }) do _G[font] = {} end
function PanelTemplates_SetNumTabs(f, n) f.numTabs = n end
function PanelTemplates_SetTab(f, i) f.selectedTab = i end
function PanelTemplates_TabResize() end
ACCEPT, CANCEL = "Accept", "Cancel"
StaticPopupDialogs = {}
local popups = {}
function StaticPopup_Show(name, text, _, data) popups[#popups + 1] = { name = name, text = text, data = data } end

-- the client: binding index order as in SharedConstants.lua; Lua key = index + 1
local BINDINGS = { [0] = "PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT", "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PAD6",
    "PADLSTICK", "PADRSTICK", "PADLSHOULDER", "PADRSHOULDER" }
local function bindingIndex(b) for i = 0, #BINDINGS do if BINDINGS[i] == b then return i end end end
-- Joy-Con (L), as measured: raw 0..3 -> PAD1..PAD4, 9 -> PADLSHOULDER
local DEFAULT = { [0] = "PAD1", [1] = "PAD2", [2] = "PAD3", [3] = "PAD4", [9] = "PADLSHOULDER" }
local VENDOR, PRODUCT, KEY = 1406, 8198, "1406/8198"
local joyId = 1
local held -- the raw index held down, or nil
local configs, calls = {}, {}
local generic = { configID = {}, name = "generic" }
local function cfgKey(id) return tostring(id.vendorID) .. "/" .. tostring(id.productID) end
local function effective(raw)
    local c = configs[KEY]
    if c then for _, m in ipairs(c.rawButtonMappings) do if m.rawIndex == raw then return m.button end end end
    return DEFAULT[raw]
end
C_GamePad = {
    GetAllDeviceIDs = function() return { joyId, 5 } end, -- 5: the combined device
    GetDeviceRawState = function(id)
        if id ~= joyId then return nil end
        local c = configs[KEY]
        local state = { name = c and c.name or "Joy-Con (L)", vendorID = VENDOR, productID = PRODUCT, rawButtons = {} }
        if held then state.rawButtons[held + 1] = true end -- Lua key = raw index + 1
        return state
    end,
    GetDeviceMappedState = function(id)
        local state = { buttons = {} }
        if id == joyId and held and effective(held) then state.buttons[bindingIndex(effective(held)) + 1] = true end -- Lua key = binding index + 1
        return state
    end,
    ButtonIndexToBinding = function(i) return BINDINGS[i] end,
    GetConfig = function(id) return configs[cfgKey(id)] or generic end,
    SetConfig = function(c) calls[#calls + 1] = "SetConfig"; configs[cfgKey(c.configID)] = c end,
    DeleteConfig = function(id) calls[#calls + 1] = "DeleteConfig"; configs[cfgKey(id)] = nil end,
    ApplyConfigs = function() calls[#calls + 1] = "ApplyConfigs" end,
}
_G.KEY_PAD1 = "|A:Gamepad_Gen_1_64:24:24|a"

local ns = {}
for _, file in ipairs({ "Twirl.lua", "Window.lua" }) do assert(loadfile("src/Bo_Twirl/" .. file))("Bo_Twirl", ns) end
fire("ADDON_LOADED", "Bo_Twirl")
check("saved variables made", type(BoTwirlDB.layouts), "table")
check("menu entry with an icon", BoStuffMenu[1].text .. "|" .. tostring(BoStuffMenu[1].icon ~= nil), "Twirl: button layouts|true")

-- the profile stepper's menu: the radios the dropdown would list
local function stepperFrame(n)
    local seen = 0
    for _, f in ipairs(frames) do
        if f.template == "Metal2DropdownWithSteppersAndLabelTemplate" then
            seen = seen + 1
            if seen == (n or 2) then return f end
        end
    end
end
local function stepperMenu(n)
    local list = {}
    local root = { CreateRadio = function(_, text, isSelected, select, value)
        list[#list + 1] = { text = text, selected = isSelected(value), pick = function() select(value) end }
    end }
    stepperFrame(n).Dropdown.menuFn(nil, root)
    return list
end
local function stepperNames(n)
    local names, at = {}, nil
    for i, r in ipairs(stepperMenu(n)) do names[i] = r.text; if r.selected then at = r.text end end
    return table.concat(names, ",") .. "|" .. tostring(at)
end
local function stepperPick(text)
    for _, r in ipairs(stepperMenu()) do if r.text == text then r.pick() end end
end

local function press(raw)
    held = raw
    local pressed = ns.poll()
    held = nil
    ns.poll() -- released
    return pressed
end

-- learning: raw 0 pressed, nothing of ours: the default is what the mapped state says
check("a press is reported by its 0-based raw index", press(0), 0)
check("the target is the pressed controller, by vendor/product (not the combined device)", ns.target.key .. "|" .. ns.target.name, KEY .. "|Joy-Con (L)")
local layout = ns.layout(KEY)
check("raw 0 (Lua key 1) default is PAD1 (binding Lua key 5)", layout.defaults[0], "PAD1")
press(9)
check("raw 9 (Lua key 10) default is PADLSHOULDER (binding Lua key 13)", layout.defaults[9], "PADLSHOULDER")
check("rows are the changed buttons only: none yet", #ns.rows(KEY), 0)
check("the plain controller has no profile", tostring(ns.active(KEY)) .. #ns.profiles(KEY), "nil0")
check("a button changed on the plain controller makes a profile first", ns.setButton(KEY, 9, "") , "same")
check("(an unchanged button on Default makes none)", #ns.profiles(KEY), 0)

-- set
check("setting a target writes the config", ns.setButton(KEY, 0, "PAD2"), "set")
check("SetConfig then ApplyConfigs", table.concat(calls, ","), "SetConfig,ApplyConfigs")
local set = configs[KEY]
check("the config is for the controller's vendor and product", set.configID.vendorID .. "/" .. set.configID.productID, KEY)
check("rawIndex is 0-based, only the changed button is listed", #set.rawButtonMappings .. ":" .. set.rawButtonMappings[1].rawIndex .. "=" .. set.rawButtonMappings[1].button, "1:0=PAD2")
check("the config carries Twirl's name", set.name:sub(1, 8), "Bo_Twirl")
check("no axis lists (sticks keep working)", #set.rawAxisMappings + #set.axisConfigs + #set.stickConfigs, 0)
check("the profile is Custom and active", tostring(ns.active(KEY)) .. "|" .. table.concat(ns.profiles(KEY), ","), "Custom|Custom")
check("the profile is in BoTwirlDB too", BoTwirlDB.layouts[KEY].profiles.Custom[0], "PAD2")
check("rows: the changed button with its default", #ns.rows(KEY) .. ns.rows(KEY)[1].rawIndex .. ns.rows(KEY)[1].default .. ns.rows(KEY)[1].target, "10PAD1PAD2")

-- the button now gives PAD2: that is not its default
press(0)
check("a changed button's press does not overwrite the default", layout.defaults[0], "PAD1")
check("the device reports the config's name, Twirl shows the plain name", ns.target.name, "Joy-Con (L)")
-- an unlisted button keeps its default and is learned
press(1)
check("an unlisted raw index keeps its default", layout.defaults[1], "PAD2")

-- unchanged again: our config goes
calls = {}
check("back to unchanged deletes our config", ns.setButton(KEY, 0, ""), "deleted")
check("DeleteConfig then ApplyConfigs", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")
check("config gone", configs[KEY], nil)
check("choosing the default's own binding is unchanged too", (ns.setButton(KEY, 1, "PAD2")), "same")

-- a config that is not ours is left alone; the generic one with an empty configID is not "foreign"
calls = {}
check("the generic config is nobody's: not foreign", ns.refreshForeign(KEY), nil)
configs[KEY] = { configID = { vendorID = VENDOR, productID = PRODUCT }, name = "Somebody's", rawButtonMappings = {}, rawAxisMappings = {}, axisConfigs = {}, stickConfigs = {} }
check("a foreign config is found", ns.refreshForeign(KEY) ~= nil, true)
check("no write over a foreign config", ns.setButton(KEY, 0, "PAD3"), "foreign")
check("nothing called", #calls, 0)
check("the layout still holds the wish", ns.buttonsOf(KEY)[0], "PAD3")
check("reset leaves a foreign config and the layout", ns.reset(KEY) .. #calls .. tostring(ns.layout(KEY) ~= nil), "foreign0true")
press(2)
check("a press under a foreign config learns no default", ns.layout(KEY).defaults[2], nil)
configs[KEY] = nil
ns.refreshForeign(KEY)

-- combat: queued, written when it ends
calls = {}
combat = true
check("in combat: queued", ns.setButton(KEY, 0, "PAD4"), "queued")
check("in combat: nothing called", #calls, 0)
check("in combat: status says so", ns.status[KEY]:find("queued") ~= nil, true)
combat = false
fire("PLAYER_REGEN_ENABLED")
check("after combat: written", table.concat(calls, ","), "SetConfig,ApplyConfigs")
check("after combat: the queued layout", configs[KEY].rawButtonMappings[1].button, "PAD4")
check("queue is empty", next(ns.pending), nil)

-- login: the client lost its config -> put back; the same config -> left alone
calls = {}
fire("PLAYER_LOGIN")
check("login: a config the client already has is not rewritten", #calls, 0)
configs[KEY] = nil
fire("PLAYER_LOGIN")
check("login: a lost config is put back", table.concat(calls, ","), "SetConfig,ApplyConfigs")

-- an error of the client is said, not raised
local realSet = C_GamePad.SetConfig
C_GamePad.SetConfig = function() error("blocked") end
said = {}
check("a failing SetConfig is reported", ns.setButton(KEY, 3, "PAD1"), "error")
check("a failing SetConfig is said in chat", saidIt("SetConfig failed"), true)
C_GamePad.SetConfig = realSet
ns.setButton(KEY, 3, "")

-- more of the client: another controller, to tell them apart
-- profiles
check("a name is needed", select(2, ns.newProfile(KEY, "  ")), "Give the profile a name.")
check("Default is taken", select(2, ns.newProfile(KEY, "default")), "Default is the plain controller.")
check("a name exists once, whatever its case", select(2, ns.newProfile(KEY, "custom")), "A profile with that name exists.")
check("a name is short", select(2, ns.newProfile(KEY, ("x"):rep(25))), "Use at most 24 characters.")
calls = {}
check("a new profile switches to it and writes the plain controller", tostring(ns.newProfile(KEY, " Fishing ")) .. "|" .. ns.active(KEY) .. "|" .. table.concat(calls, ","), "true|Fishing|DeleteConfig,ApplyConfigs")
check("the new profile has no rows", #ns.rows(KEY), 0)
ns.setButton(KEY, 1, "PAD6")
check("a change goes into the active profile only", ns.buttonsOf(KEY)[1] .. tostring(BoTwirlDB.layouts[KEY].profiles.Custom[1]), "PAD6nil")
-- moving a change to another raw button
check("a change moves to another raw button", tostring(ns.moveButton(KEY, 1, 3)) .. tostring(ns.buttonsOf(KEY)[1]) .. ns.buttonsOf(KEY)[3], "truenilPAD6")
check("the config follows", configs[KEY].rawButtonMappings[1].rawIndex, 3)
ns.setButton(KEY, 0, "PAD5")
check("a row of its own is not taken", select(2, ns.moveButton(KEY, 3, 0)), "That button already has a row.")
check("a change of a row that is gone", select(2, ns.moveButton(KEY, 7, 8)), "That change is gone.")
ns.setButton(KEY, 0, "")
-- switching profiles
calls = {}
check("switching to Custom writes its layout", ns.activate(KEY, "custom") .. "|" .. ns.active(KEY), "set|Custom")
check("Default is the plain controller", ns.activate(KEY, "Default") .. "|" .. tostring(ns.active(KEY)), "deleted|nil")
-- /twirl profile NAME
said = {}
SlashCmdList.BOTWIRL("profile Fishing")
check("/twirl profile switches the controller that has it", ns.active(KEY), "Fishing")
check("and says so", saidIt("Fishing on 1 controller"), true)
said = {}
SlashCmdList.BOTWIRL("profile Fishing")
check("nothing to switch when it is on already", saidIt("nothing to switch"), true)
SlashCmdList.BOTWIRL("profile Default")
check("/twirl profile Default is the plain controller", tostring(ns.active(KEY)) .. tostring(configs[KEY]), "nilnil")
said = {}
SlashCmdList.BOTWIRL("profile Nonexistent")
check("an unknown profile switches nothing", saidIt("nothing to switch"), true)
SlashCmdList.BOTWIRL("profile Fishing")
-- an old layout (before profiles) moves to a profile
BoTwirlDB.layouts["1/2"] = { vendorID = 1, productID = 2, name = "Old", seen = { [0] = true }, defaults = {}, buttons = { [4] = "PAD3" } }
check("an old layout becomes the profile Custom", ns.active("1/2") .. "|" .. ns.buttonsOf("1/2")[4], "Custom|PAD3")
check("without the old fields", tostring(BoTwirlDB.layouts["1/2"].buttons) .. tostring(BoTwirlDB.layouts["1/2"].seen), "nilnil")
check("controllers: connected first, then saved ones", (function()
    local list = ns.controllers()
    return #list .. list[1].key .. tostring(list[1].connected) .. list[2].key .. tostring(list[2].connected)
end)(), "21406/8198true1/2false")
check("controller entries tell the profile and the changes", (function()
    local c = ns.controllers()[1]
    return c.active .. c.changes
end)(), "Fishing1")
BoTwirlDB.layouts["1/2"] = nil
-- the default comes from the button event of the capture frame too
BoTwirlDB.layouts[KEY].defaults[5] = nil
ns.noteButton("PADRSTICK")
held = 5
ns.poll()
held = nil
ns.poll()
check("the capture frame's button event gives the default of a raw button", BoTwirlDB.layouts[KEY].defaults[5], "PADRSTICK")
-- reset in combat waits
combat = true
ns.setButton(KEY, 0, "PAD5")
calls = {}
check("reset in combat is queued", ns.reset(KEY), "queued")
check("and keeps the layout, empty, until it is written", tostring(ns.layout(KEY) ~= nil) .. #ns.profiles(KEY), "true0")
combat = false
fire("PLAYER_REGEN_ENABLED")
check("the queued reset deletes our config", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")

-- the window
SlashCmdList.BOTWIRL("")
local W = _G.BoTwirlFrame
check("the slash command opens the window", W ~= nil and W.shown, true)
check("the window polls", W.ticker ~= nil, true)
-- rows are Buttons whose label (a font string of their own) holds the text
local function plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function buttonWith(text)
    for _, f in ipairs(frames) do
        if f.kind == "Button" and f.label and f.label.textValue and plain(f.label.textValue) == text and f.shown ~= false then return f end
    end
end
local function xButtons()
    local list = {}
    for _, f in ipairs(frames) do
        if f.template == "SquareIconButtonTemplate" and not f.name and f.shown ~= false then list[#list + 1] = f end
    end
    return list
end
local function click(text)
    local b = buttonWith(text)
    check("button '" .. text .. "' is there", b ~= nil, true)
    if b then b.scripts.OnClick(b) end
end
local function capFrame()
    local cap
    for _, f in ipairs(frames) do if f.gamepad == true then cap = f end end
    return cap
end
local function press(name)
    local b = _G[name]
    check("button " .. name .. " is there", b ~= nil, true)
    if b then b.scripts.OnClick(b) end
end
local card = _G.BoTwirlFrameCard
check("the band's card names the connected controller", card ~= nil and card.name.textValue, "Joy-Con (L)")
check("and says it is connected, on its default layout", card.note.textValue, "Connected · Default layout")
check("the controller stepper lists it, chosen", stepperNames(1), "Joy-Con (L) · Default|Joy-Con (L) · Default")
check("on Default the stepper offers Default only, and nothing can be deleted", stepperNames() .. tostring(_G.BoTwirlFrameDelete.enabled), "Default|Defaultfalse")
check("no changed row yet: only the sections' rows", buttonWith("Button 1") == nil, true)
check("no X without a change", #xButtons(), 0)

-- "Add a button": capture, then the output page; the change makes a profile
local add = _G.BoTwirlFrameAdd
check("Add a button is enabled for a connected controller", add.enabled ~= false, true)
add.scripts.OnClick(add)
local cap = capFrame()
check("the capture frame enables the game's gamepad button events", cap ~= nil, true)
check("capture listens for Escape", cap.keyboard, true)
check("capture is shown", cap.shown, true)
check("the steppers and buttons are hidden during the capture", _G.BoTwirlFrameNew.shown, false)
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn()
held = nil
W.ticker.fn() -- released
check("a press ends the capture and switches off the button events", tostring(cap.gamepad) .. tostring(cap.shown), "falsefalse")
check("the capture's binding is the raw button's default", BoTwirlDB.layouts[KEY].defaults[0], "PAD1")
check("the output page has a Back row and the Default row", buttonWith("Back") ~= nil and buttonWith("Default: Button 1") ~= nil, true)
calls = {}
click("Left shoulder")
check("choosing applies at once, back to the rows", table.concat(calls, ","), "SetConfig,ApplyConfigs")
check("the new row exists, with its input and output", buttonWith("Button 1") ~= nil and buttonWith("Left shoulder") ~= nil, true)
check("Back is gone on the rows", buttonWith("Back"), nil)
check("the buttons are back on the rows", _G.BoTwirlFrameNew.shown, true)
check("the plain controller got a profile of its own", ns.active(KEY), "Custom")
check("the stepper lists Default and the profile, and can delete it", stepperNames() .. tostring(_G.BoTwirlFrameDelete.enabled), "Default,Custom|Customtrue")
-- the right zone: output page; choosing the default removes the row
click("Left shoulder")
check("the output zone opens the output page", buttonWith("Back") ~= nil, true)
check("the current target has the check", buttonWith("Left shoulder").check.shown, true)
calls = {}
click("Default: Button 1")
check("choosing the default deletes the config and the row", table.concat(calls, ",") .. #ns.rows(KEY), "DeleteConfig,ApplyConfigs0")

-- Back and Escape
ns.newProfile(KEY, "Fishing")
ns.activate(KEY, "Custom")
ns.refresh(true)
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn(); held = nil; W.ticker.fn()
check("the output page again", buttonWith("Back") ~= nil, true)
local keysFrame
for _, f in ipairs(frames) do if f.keyboard == true and f ~= cap then keysFrame = f end end
check("the output page listens for Escape", keysFrame ~= nil, true)
keysFrame.scripts.OnKeyDown(keysFrame, "ESCAPE")
check("Escape goes back to the rows and keeps the window", buttonWith("Back") == nil and W.shown, true)
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn(); held = nil; W.ticker.fn()
click("Back")
check("Back leaves the page", buttonWith("Back"), nil)

-- profiles: new, switch, delete
press("BoTwirlFrameNew")
check("a new profile asks for its name", popups[#popups].name .. tostring(popups[#popups].data), "BOTWIRL_NEW_PROFILE" .. KEY)
StaticPopupDialogs.BOTWIRL_NEW_PROFILE.OnAccept({ EditBox = { GetText = function() return "Raid" end } }, KEY)
check("the name makes and activates the profile", ns.active(KEY), "Raid")
check("the menu lists Default and both profiles, the new one chosen", stepperNames(), "Default,Custom,Fishing,Raid|Raid")
stepperPick("Fishing")
check("choosing a profile in the menu activates it", ns.active(KEY), "Fishing")
stepperPick("Raid")
check("and another one", ns.active(KEY), "Raid")
stepperPick("Fishing")
-- X: ask first, then delete
press("BoTwirlFrameDelete")
check("the X asks first", popups[#popups].name .. popups[#popups].data.name, "BOTWIRL_DELETE_PROFILE" .. "Fishing")
check("nothing deleted before the answer", ns.active(KEY) .. #ns.profiles(KEY), "Fishing3")
StaticPopupDialogs.BOTWIRL_DELETE_PROFILE.OnAccept(nil, popups[#popups].data)
check("deleting the active profile makes Default active", tostring(ns.active(KEY)) .. #ns.profiles(KEY), "nil2")
check("an unknown profile deletes nothing", ns.deleteProfile(KEY, "Nope"), "same")
ns.activate(KEY, "Custom")
ns.refresh(true)

-- re-record the input of a row
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD2")
held = 1
W.ticker.fn(); held = nil; W.ticker.fn()
click("Right shoulder")
check("a row for raw 1", ns.buttonsOf(KEY)[1], "PADRSHOULDER")
click("Button 2")
cap = capFrame()
check("the input zone opens the capture again", cap ~= nil and cap.shown, true)
held = 0
W.ticker.fn(); held = nil; W.ticker.fn()
check("the row's input moved to the raw button pressed", tostring(ns.buttonsOf(KEY)[1]) .. tostring(ns.buttonsOf(KEY)[0]), "nilPADRSHOULDER")
-- the X of a row removes the change
local before = #ns.rows(KEY)
local rowX = xButtons()
rowX[#rowX].scripts.OnClick(rowX[#rowX])
check("the X of a change row removes it", #ns.rows(KEY), before - 1)

-- the capture ends: Escape, time, combat, closing
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnKeyDown(cap, "ESCAPE")
check("Escape cancels the capture", tostring(cap.gamepad) .. tostring(cap.shown) .. tostring(cap.propagate), "falsefalsefalse")
press("BoTwirlFrameAdd")
now = now + 11
W.ticker.fn()
check("ten seconds without a press cancel the capture", tostring(cap.gamepad) .. tostring(cap.shown), "falsefalse")
press("BoTwirlFrameAdd")
local bar
for _, f in ipairs(frames) do if f.kind == "StatusBar" then bar = f end end
check("a countdown bar of ten seconds", bar.value, 10)
cap.scripts.OnEvent(cap, "PLAYER_REGEN_DISABLED")
check("combat cancels the capture", tostring(cap.gamepad) .. tostring(cap.shown), "falsefalse")
combat = true
press("BoTwirlFrameAdd")
check("no capture in combat", tostring(cap.shown), "false")
combat = false
press("BoTwirlFrameAdd")
W.scripts.OnHide(W)
check("closing the window ends the capture and stops the polling", tostring(cap.shown) .. tostring(W.ticker), "falsenil")

-- reset, with a question first
SlashCmdList.BOTWIRL("")
ns.setButton(KEY, 0, "PAD5")
ns.refresh(true)
press("BoTwirlFrameReset")
local last = popups[#popups]
check("Reset asks first", last.name .. tostring(last.data), "BOTWIRL_RESET" .. KEY)
calls = {}
StaticPopupDialogs.BOTWIRL_RESET.OnAccept(nil, KEY)
check("Reset deletes our config", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")
