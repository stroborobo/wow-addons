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
local frames, textures = {}, {}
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
            if k == "SetSize" or k == "SetWidth" then self.width = ... end
            if k == "SetEnabled" then self.enabled = ... end
            if k == "SetupMenu" then self.menuFn = ... end
            if k == "SetDefaultText" then self.defaultText = ... end
            if k == "GetHeight" then return 300 end
            if k == "GetVerticalScroll" then return 0 end
            if k == "SetTexture" then self.texture = ... end
            if k == "SetPortraitToAsset" then self.portraitAsset = ... end
            if k == "CreateTexture" then local t = widget(k); textures[#textures + 1] = t; return t end
            if k == "CreateFontString" then return widget(k) end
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
    squareButton = function(parent, _, _, name) return CreateFrame("Button", name, parent, "SquareIconButtonTemplate") end,
    listHighlight = function(button, bar) return bar and widget("Bar") or nil end,
    finderArt = function() return { line = widget("Line") } end,
    stepper = function(parent, _, _, defaultText, items, isSelected, select)
        local f = CreateFrame("Frame", nil, parent, "Metal2DropdownWithSteppersAndLabelTemplate")
        f.Dropdown.defaultText = defaultText
        f.Dropdown.SetSelectionTranslator = function() end
        f.Dropdown.menuFn = function(_, root)
            for _, item in ipairs(items()) do
                if item.action then root:CreateButton(item.text, item.action)
                else root:CreateRadio(item.text, isSelected, select, item.value) end
            end
        end
        return f
    end,
    stepperWidth = function() end,
    updateStepper = function(f, enabled) f:SetEnabled(enabled) end,
}
for _, font in ipairs({ "GameFontHighlightLarge", "GameFontHighlight", "GameFontNormal", "GameFontDisable" }) do _G[font] = {} end
ACCEPT, CANCEL = "Accept", "Cancel"
StaticPopupDialogs = {}
local popups = {}
-- the gear's context menu: what the generator made, as { text, fn, enabled }
local lastMenu
MenuUtil = { CreateContextMenu = function(owner, generator)
    local entries = {}
    generator(owner, { CreateButton = function(_, text, fn)
        local entry = { text = text, fn = fn, enabled = true }
        function entry:SetEnabled(on) self.enabled = on end
        entries[#entries + 1] = entry
        return entry
    end })
    lastMenu = entries
end }
local function gearMenu()
    local gear = _G.BoTwirlFrameModes
    gear.scripts.OnClick(gear)
    return lastMenu
end
local function menuEntry(text)
    for _, e in ipairs(gearMenu()) do if e.text == text then return e end end
end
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

local ns = {}
for _, file in ipairs({ "Twirl.lua", "Window.lua" }) do assert(loadfile("src/Bo_Twirl/" .. file))("Bo_Twirl", ns) end
fire("ADDON_LOADED", "Bo_Twirl")
check("saved variables made", type(BoTwirlDB.layouts), "table")
check("menu entry with an icon", BoStuffMenu[1].text .. "|" .. tostring(BoStuffMenu[1].icon ~= nil), "Twirl: controller mappings|true")

-- the profile stepper's menu: the radios the dropdown would list
local function stepperFrame(n)
    local seen = 0
    for _, f in ipairs(frames) do
        if f.template == "Metal2DropdownWithSteppersAndLabelTemplate" then
            seen = seen + 1
            if seen == (n or 1) then return f end
        end
    end
end
local function stepperMenu(n)
    local list = {}
    local root = {
        CreateRadio = function(_, text, isSelected, select, value)
            list[#list + 1] = { text = text, selected = isSelected(value), pick = function() select(value) end }
        end,
        CreateButton = function(_, text, action)
            list[#list + 1] = { text = text, button = true, pick = action }
        end,
    }
    stepperFrame(n).Dropdown.menuFn(nil, root)
    return list
end
local function stepperNames(n)
    local names, at = {}, nil
    for i, r in ipairs(stepperMenu(n)) do names[i] = r.text; if r.selected then at = r.text end end
    return table.concat(names, ",") .. "|" .. tostring(at)
end
local function stepperPick(text, n)
    for _, r in ipairs(stepperMenu(n)) do if r.text == text then r.pick() end end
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
check("the target is the pressed controller, by vendor/product (not the combined device)", ns.target.key, KEY)
local layout = ns.layout(KEY)
check("raw 0 (Lua key 1) default is PAD1 (binding Lua key 5)", layout.defaults[0], "PAD1")
press(9)
check("raw 9 (Lua key 10) default is PADLSHOULDER (binding Lua key 13)", layout.defaults[9], "PADLSHOULDER")
check("rows are the changed buttons only: none yet", #ns.rows(KEY), 0)
check("the plain controller is on Default, with no mode", tostring(ns.activeMode()) .. #ns.modes(), "nil0")
check("an unchanged button on Default is no change", ns.setButton(KEY, 9, ""), "same")
check("(and makes no mode)", #ns.modes(), 0)

-- a change on Default creates no mode and writes nothing
calls = {}
check("a change on Default needs a mode first", ns.setButton(KEY, 0, "PAD2"), "nomode")
check("and writes and creates nothing", #calls .. #ns.modes() .. tostring(ns.activeMode()), "00nil")
check("a mode is made and active", tostring(ns.newMode("Custom")) .. "|" .. ns.activeMode() .. "|" .. table.concat(ns.modes(), ","), "true|Custom|Custom")
-- set
check("setting a target writes the config", ns.setButton(KEY, 0, "PAD2"), "set")
check("SetConfig then ApplyConfigs", table.concat(calls, ","), "SetConfig,ApplyConfigs")
local set = configs[KEY]
check("the config is for the controller's vendor and product", set.configID.vendorID .. "/" .. set.configID.productID, KEY)
check("rawIndex is 0-based, only the changed button is listed", #set.rawButtonMappings .. ":" .. set.rawButtonMappings[1].rawIndex .. "=" .. set.rawButtonMappings[1].button, "1:0=PAD2")
check("the config carries Twirl's name", set.name:sub(1, 8), "Bo_Twirl")
check("no axis lists (sticks keep working)", #set.rawAxisMappings + #set.axisConfigs + #set.stickConfigs, 0)
check("the mode is Custom and active", ns.activeMode() .. "|" .. table.concat(ns.modes(), ","), "Custom|Custom")
check("the changes are in BoTwirlDB too", BoTwirlDB.layouts[KEY].changes.Custom[0], "PAD2")
check("rows: the changed button with its default", #ns.rows(KEY) .. ns.rows(KEY)[1].rawIndex .. ns.rows(KEY)[1].default .. ns.rows(KEY)[1].target, "10PAD1PAD2")

-- the button now gives PAD2: that is not its default
press(0)
check("a changed button's press does not overwrite the default", layout.defaults[0], "PAD1")
check("the device reports the config's name, Twirl shows the plain name", ns.controllers()[1].name, "Joy-Con (L)")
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
-- every saved layout is put back, not only the pressed one
BoTwirlDB.layouts["1/9"] = { vendorID = 1, productID = 9, name = "Nine", defaults = {}, changes = { [ns.activeMode()] = { [0] = "PAD4" } } }
configs[KEY], configs["1/9"], calls = nil, nil, {}
fire("PLAYER_LOGIN")
check("login: every layout is put back", tostring(configs[KEY] ~= nil) .. tostring(configs["1/9"] ~= nil), "truetrue")
BoTwirlDB.layouts["1/9"], configs["1/9"] = nil, nil

-- an error of the client is said, not raised
local realSet = C_GamePad.SetConfig
C_GamePad.SetConfig = function() error("blocked") end
said = {}
check("a failing SetConfig is reported", ns.setButton(KEY, 3, "PAD1"), "error")
check("a failing SetConfig is said in chat", saidIt("SetConfig failed"), true)
C_GamePad.SetConfig = realSet
ns.setButton(KEY, 3, "")

-- modes
check("a name is needed", select(2, ns.newMode("  ")), "Give the mode a name.")
check("Default is taken", select(2, ns.newMode("default")), "\"Default\" is taken: it means no mappings.")
check("a name exists once, whatever its case", select(2, ns.newMode("custom")), "There is already a mode with that name.")
check("a name is short", select(2, ns.newMode(("x"):rep(25))), "Use at most 24 characters.")
calls = {}
check("a new mode switches to it and writes the plain controller", tostring(ns.newMode(" Fishing ")) .. "|" .. ns.activeMode() .. "|" .. table.concat(calls, ","), "true|Fishing|DeleteConfig,ApplyConfigs")
check("the new mode has no rows", #ns.rows(KEY), 0)
ns.setButton(KEY, 1, "PAD6")
check("a change goes into the active mode only", ns.buttonsOf(KEY)[1] .. tostring(BoTwirlDB.layouts[KEY].changes.Custom[1]), "PAD6nil")
-- switching modes
calls = {}
check("switching to Custom writes its layout", tostring(ns.activate("custom")) .. "|" .. ns.activeMode() .. "|" .. configs[KEY].rawButtonMappings[1].button, "true|Custom|PAD4")
check("Default is the plain controller", tostring(ns.activate("Default")) .. "|" .. tostring(ns.activeMode()) .. tostring(configs[KEY]), "true|nilnil")
check("an unknown mode switches nothing", tostring(ns.activate("Nope")) .. tostring(ns.activeMode()), "nilnil")
-- /twirl profile NAME: every controller goes to the mode; a saved controller with changes in it is written too
BoTwirlDB.layouts["1/2"] = { vendorID = 1, productID = 2, name = "Pro", defaults = {}, changes = { Fishing = { [4] = "PAD3" } } }
said = {}
SlashCmdList.BOTWIRL("profile Fishing")
check("/twirl profile switches the mode", ns.activeMode(), "Fishing")
check("and says so", saidIt("mode Fishing"), true)
check("the other controller's config is written for it", configs["1/2"] ~= nil and configs["1/2"].rawButtonMappings[1].button, "PAD3")
check("this controller has its change in it too", configs[KEY].rawButtonMappings[1].button, "PAD6")
said = {}
SlashCmdList.BOTWIRL("profile Fishing")
check("nothing to switch when it is on already", saidIt("already in Fishing"), true)
SlashCmdList.BOTWIRL("profile Custom")
check("a controller with no changes in the mode loses its config", tostring(configs["1/2"]) .. configs[KEY].rawButtonMappings[1].button, "nilPAD4")
SlashCmdList.BOTWIRL("profile Default")
check("/twirl profile Default is the plain controller everywhere", tostring(ns.activeMode()) .. tostring(configs[KEY]) .. tostring(configs["1/2"]), "nilnilnil")
said = {}
SlashCmdList.BOTWIRL("profile Nonexistent")
check("an unknown mode switches nothing", saidIt("no mode named Nonexistent"), true)
SlashCmdList.BOTWIRL("profile Fishing")
check("controllers: connected first, then saved ones", (function()
    local list = ns.controllers()
    return #list .. list[1].key .. tostring(list[1].connected) .. list[2].key .. tostring(list[2].connected)
end)(), "21406/8198true1/2false")
check("controller entries tell the changes in the active mode", tostring(ns.controllers()[1].changes) .. tostring(ns.controllers()[2].changes), "11")
BoTwirlDB.layouts["1/2"] = nil
-- older shapes move to global modes (idempotent)
local savedModes, savedActive = { unpack(BoTwirlDB.modes) }, BoTwirlDB.active
BoTwirlDB.layouts["1/3"] = { vendorID = 1, productID = 3, name = "Old", seen = { [0] = true }, defaults = {}, buttons = { [4] = "PAD3" } }
BoTwirlDB.layouts["1/4"] = { vendorID = 1, productID = 4, name = "Older", defaults = {}, profiles = { Raid = { [1] = "PAD2" }, Fishing = {} }, active = "Raid" }
ns.migrate()
local l3 = ns.layout("1/3")
check("a layout from before profiles becomes the mode Custom", l3.changes.Custom[4] .. "|" .. table.concat(ns.modes(), ","), "PAD3|Custom,Fishing,Raid")
local l4 = ns.layout("1/4")
check("profiles per controller become changes per mode", l4.changes.Raid[1] .. tostring(l4.changes.Fishing ~= nil), "PAD2true")
check("without the old fields", tostring(l3.buttons) .. tostring(l3.seen) .. tostring(l4.profiles) .. tostring(l4.active), "nilnilnilnil")
check("the active mode stays", BoTwirlDB.active, savedActive)
ns.migrate(); ns.controllers()
check("a second look changes nothing", table.concat(ns.modes(), ","), "Custom,Fishing,Raid")
-- a case variant of a mode name is stored under the mode's own name
BoTwirlDB.layouts["1/5"] = { vendorID = 1, productID = 5, name = "Five", defaults = {}, changes = { raid = { [1] = "PAD2" } } }
ns.migrate()
check("changes move under the stored name of the mode", BoTwirlDB.layouts["1/5"].changes.Raid[1] .. tostring(BoTwirlDB.layouts["1/5"].changes.raid), "PAD2nil")
BoTwirlDB.layouts["1/3"], BoTwirlDB.layouts["1/4"], BoTwirlDB.layouts["1/5"], BoTwirlDB.modes = nil, nil, nil, savedModes
-- a mode is deleted from every controller; the active one takes everything back to Default
BoTwirlDB.layouts["1/2"] = { vendorID = 1, productID = 2, name = "Pro", defaults = {}, changes = { Fishing = { [4] = "PAD3" } } }
check("a mode is deleted from every controller", tostring(ns.deleteMode("Fishing")) .. tostring(BoTwirlDB.layouts[KEY].changes.Fishing) .. tostring(BoTwirlDB.layouts["1/2"].changes.Fishing) .. table.concat(ns.modes(), ","), "truenilnilCustom")
check("it was the active one: back to Default", tostring(ns.activeMode()) .. tostring(configs[KEY]), "nilnil")
check("an unknown mode deletes nothing", ns.deleteMode("Nope"), nil)
BoTwirlDB.layouts["1/2"] = nil
ns.newMode("Fishing")
ns.setButton(KEY, 1, "PAD6")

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
check("and keeps the layout, empty, until it is written", tostring(ns.layout(KEY) ~= nil) .. tostring(next(ns.layout(KEY).changes)), "truenil")
combat = false
fire("PLAYER_REGEN_ENABLED")
check("the queued reset deletes our config", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")
check("and then drops the layout", BoTwirlDB.layouts[KEY], nil)
-- a reset that failed keeps the layout, so the leftover config stays tracked
ns.setButton(KEY, 0, "PAD5")
local realDelete = C_GamePad.DeleteConfig
C_GamePad.DeleteConfig = function() error("refused") end
check("a failed reset", ns.reset(KEY), "error")
check("keeps the layout", BoTwirlDB.layouts[KEY] ~= nil, true)
C_GamePad.DeleteConfig = realDelete

-- the window
ns.activate(nil)
SlashCmdList.BOTWIRL("")
local W = _G.BoTwirlFrame
check("the slash command opens the window", W ~= nil and W.shown, true)
check("the window polls", W.ticker ~= nil, true)
-- rows are Buttons whose label (a font string of their own) holds the text
local function plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function buttonWith(text)
    for _, f in ipairs(frames) do
        local shownText = f.label and f.label.textValue or f.textValue -- a cell's label, or a plain button's own text
        if f.kind == "Button" and shownText and plain(shownText) == text and f.shown ~= false then return f end
    end
end
local function xButtons()
    local list = {}
    for _, f in ipairs(frames) do
        if f.template == "SquareIconButtonTemplate" and not f.name and f.shown ~= false then list[#list + 1] = f end
    end
    return list
end
local function labelWith(text)
    for _, f in ipairs(frames) do
        if f.kind == "Frame" and f.label and f.label.textValue and plain(f.label.textValue) == text and f.shown ~= false then return f end
    end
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
check("and says only that it is connected", card.note.textValue, "Connected")
check("the mode stepper lists Default and the modes only, Default chosen", stepperNames(1), "Default,Custom,Fishing|Default")
check("with one controller the controller stepper is not there", stepperFrame(2).shown, false)
check("the gear menu: Rename, Delete", (function()
    local names = {}
    for i, e in ipairs(gearMenu()) do names[i] = e.text end
    return table.concat(names, ",")
end)(), "Rename…,Delete…")
check("the gear is off on Default", _G.BoTwirlFrameModes.enabled, false)
check("New mode and Add mapping share the row", _G.BoTwirlFrameNewMode.width .. "|" .. _G.BoTwirlFrameAdd.width, "175|175")
press("BoTwirlFrameNewMode")
check("New mode asks for a name", popups[#popups].name .. popups[#popups].text, "BOTWIRL_NEW_MODEName the new mode:")
check("no changed row yet", buttonWith("Button 1") == nil, true)
check("no X without a change", #xButtons(), 0)
check("the list has no Changes header bar", (function()
    for _, f in ipairs(frames) do
        if f.text and f.text.textValue and f.text.textValue:find("^Changes") and f.shown ~= false then return false end
    end
    return true
end)(), true)
check("every button is the red template, Reset too", _G.BoTwirlFrameAdd.template .. _G.BoTwirlFrameReset.template .. _G.BoTwirlFrameBack.template, ("UIPanelButtonTemplate"):rep(3))
check("the portrait ring gets the generic picture", W.portraitAsset:match("[^\\]+$"), "generic")
check("the band shows the controller's picture", (function()
    for _, t in ipairs(textures) do if t.texture and t.texture:find("joycon%-l") then return true end end
    return false
end)(), true)

-- "Add mapping" on Default asks for a mode first, then captures
local add = _G.BoTwirlFrameAdd
check("Add mapping is enabled for a connected controller", add.enabled ~= false, true)
add.scripts.OnClick(add)
check("on Default it asks for the mode's name first", popups[#popups].name .. tostring(popups[#popups].data.thenCapture) .. popups[#popups].text, "BOTWIRL_NEW_MODEtrueMappings live in a mode. Name the new mode:")
local cap
for _, f in ipairs(frames) do if f.secs ~= nil then cap = f end end
check("and does not capture yet", tostring(cap.gamepad), "nil")
local box = { SetText = function(self, t) self.text = t end, HighlightText = function() end }
check("the name box starts empty: no prefill", StaticPopupDialogs.BOTWIRL_NEW_MODE.OnShow, nil)
StaticPopupDialogs.BOTWIRL_NEW_MODE.OnAccept({ EditBox = { GetText = function() return "Boss" end } }, popups[#popups].data)
check("the mode is made and active", ns.activeMode(), "Boss")
check("the capture frame enables the game's gamepad button events", cap.gamepad, true)
check("capture listens for Escape", cap.keyboard, true)
check("capture is shown", cap.shown, true)
check("the page is hidden during the capture", _G.BoTwirlFrameModes.shown, false)
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn()
held = nil
W.ticker.fn() -- released
check("a press ends the capture and switches off the button events", tostring(cap.gamepad) .. tostring(cap.shown), "falsefalse")
check("the capture's binding is the raw button's default", BoTwirlDB.layouts[KEY].defaults[0], "PAD1")
check("the output page has the Back button and the Default row", buttonWith("Back") ~= nil and buttonWith("Button 1 (default)") ~= nil, true)
calls = {}
click("Left shoulder")
check("choosing applies at once, back to the rows", table.concat(calls, ","), "SetConfig,ApplyConfigs")
check("the new row exists, with its input as a plain label and its output as a button", labelWith("Button 1") ~= nil and buttonWith("Button 1") == nil and buttonWith("Left shoulder") ~= nil, true)
check("Back is gone on the rows", buttonWith("Back"), nil)
check("the buttons are back on the rows", _G.BoTwirlFrameModes.shown, true)
check("the change is in the new mode", BoTwirlDB.layouts[KEY].changes.Boss[0], "PADLSHOULDER")
check("the mode stepper lists the modes, the new one chosen, and Rename and Delete are on", stepperNames(1) .. tostring(menuEntry("Rename…").enabled) .. tostring(menuEntry("Delete…").enabled), "Default,Custom,Fishing,Boss|Bosstruetrue")
check("the card says nothing of the mode or the count", card.note.textValue, "Connected")
-- the right zone: output page; choosing the default removes the row
click("Left shoulder")
check("the output zone opens the output page", buttonWith("Back") ~= nil, true)
check("the current target has the check", buttonWith("Left shoulder").check.shown, true)
calls = {}
click("Button 1 (default)")
check("choosing the default deletes the config and the row", table.concat(calls, ",") .. #ns.rows(KEY), "DeleteConfig,ApplyConfigs0")

-- Back
ns.activate("Custom")
ns.refresh(true)
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn(); held = nil; W.ticker.fn()
check("the output page again", buttonWith("Back") ~= nil, true)
click("Back")
check("Back goes to the rows and keeps the window", buttonWith("Back") == nil and W.shown, true)
-- the controller of the output page drops out: back to the rows
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn(); held = nil; W.ticker.fn()
check("the output page, before its controller goes", buttonWith("Back") ~= nil, true)
local allIds, savedLayout = C_GamePad.GetAllDeviceIDs, BoTwirlDB.layouts[KEY]
C_GamePad.GetAllDeviceIDs = function() return { 5 } end
BoTwirlDB.layouts[KEY] = nil
ns.refresh(true)
check("a controller that is gone: no output page", buttonWith("Back") == nil, true)
C_GamePad.GetAllDeviceIDs, BoTwirlDB.layouts[KEY] = allIds, savedLayout
ns.refresh(true)
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD1")
held = 0
W.ticker.fn(); held = nil; W.ticker.fn()
click("Back")
check("Back leaves the page", buttonWith("Back"), nil)

-- modes: new, switch, delete
press("BoTwirlFrameNewMode")
check("New mode asks for a name", popups[#popups].name .. tostring(popups[#popups].data), "BOTWIRL_NEW_MODEnil")
StaticPopupDialogs.BOTWIRL_NEW_MODE.OnAccept({ EditBox = { GetText = function() return "Raid" end } }, nil)
check("the name makes and activates the mode", ns.activeMode(), "Raid")
check("the menu lists all modes, the new one chosen", stepperNames(1), "Default,Custom,Fishing,Boss,Raid|Raid")
stepperPick("Fishing", 1)
check("choosing a mode in the menu activates it", ns.activeMode(), "Fishing")
stepperPick("Raid", 1)
check("and another one", ns.activeMode(), "Raid")
-- Delete mode: ask first, then delete
menuEntry("Delete…").fn()
check("Delete… asks first", popups[#popups].name .. popups[#popups].data, "BOTWIRL_DELETE_MODE" .. "Raid")
check("nothing deleted before the answer", ns.activeMode() .. #ns.modes(), "Raid4")
StaticPopupDialogs.BOTWIRL_DELETE_MODE.OnAccept(nil, popups[#popups].data)
check("deleting the active mode makes Default active", tostring(ns.activeMode()) .. #ns.modes(), "nil3")
ns.deleteMode("Boss")
ns.activate("Custom")
ns.refresh(true)

-- two controllers: the controller stepper
BoTwirlDB.layouts["1/2"] = { vendorID = 1, productID = 2, name = "Pro", defaults = {}, changes = { Custom = { [4] = "PAD3" } } }
ns.refresh(true)
check("with two controllers the controller stepper shows", stepperFrame(2).shown, true)
check("it lists them, the connected one first and chosen, the other greyed", stepperNames(2), "Joy-Con (L),|cff888888Pro (not connected)|r|Joy-Con (L)")
stepperPick("|cff888888Pro (not connected)|r", 2)
check("choosing the other controller shows it in the card", card.name.textValue .. "|" .. card.note.textValue, "Pro|Not connected")
check("Add mapping needs a connected controller", _G.BoTwirlFrameAdd.enabled, false)
-- on opening, the controller pressed last is selected
ns.target = { key = "1/2" }
W.scripts.OnHide(W)
SlashCmdList.BOTWIRL("")
check("the window opens on the controller pressed last", card.name.textValue, "Pro")
ns.target = { key = KEY }
W.scripts.OnHide(W)
SlashCmdList.BOTWIRL("")
check("or, with none pressed that is listed, the first connected one", card.name.textValue, "Joy-Con (L)")
BoTwirlDB.layouts["1/2"] = nil
ns.refresh(true)

-- a row's input is a plain label
press("BoTwirlFrameAdd")
cap = capFrame()
cap.scripts.OnGamePadButtonDown(cap, "PAD2")
held = 1
W.ticker.fn(); held = nil; W.ticker.fn()
click("Right shoulder")
check("a row for raw 1", ns.buttonsOf(KEY)[1], "PADRSHOULDER")
check("its input is a label, not a stop", labelWith("Button 2") ~= nil and buttonWith("Button 2") == nil, true)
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

-- Add mapping on Default with a mode that exists: activate it, then capture
SlashCmdList.BOTWIRL("")
ns.newMode("Fishing")
ns.activate(nil)
ns.refresh(true)
press("BoTwirlFrameAdd")
StaticPopupDialogs.BOTWIRL_NEW_MODE.OnAccept({ EditBox = { GetText = function() return "fishing" end } }, popups[#popups].data)
check("an existing mode is activated, not made twice", tostring(ns.activeMode()) .. #ns.modes() .. tostring(capFrame().shown), "Fishing" .. #ns.modes() .. "true")
capFrame().scripts.OnKeyDown(capFrame(), "ESCAPE")

-- a button held when the capture starts does not count
held = 2
press("BoTwirlFrameAdd")
W.ticker.fn()
check("the held button is not captured", buttonWith("Back") == nil, true)
held = nil
capFrame().scripts.OnKeyDown(capFrame(), "ESCAPE")

-- /twirl profile in combat says when it is written
combat = true
said = {}
SlashCmdList.BOTWIRL("profile Custom")
check("the profile in combat is written after combat", saidIt("written after combat"), true)
combat = false
fire("PLAYER_REGEN_ENABLED")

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
check("and the controller's changes in every mode", BoTwirlDB.layouts[KEY], nil)

-- renaming a mode keeps its changes, its place and its being active
ns.activate("Fishing")
ns.setButton(KEY, 3, "PAD2")
local order = table.concat(ns.modes(), ",")
check("a rename works", tostring(ns.renameMode("Fishing", "Angling")), "true")
check("the changes, the place and the active state stay", BoTwirlDB.layouts[KEY].changes.Angling[3] .. tostring(BoTwirlDB.layouts[KEY].changes.Fishing) .. ns.activeMode() .. table.concat(ns.modes(), ","), "PAD2nilAngling" .. order:gsub("Fishing", "Angling"))
check("only the case may change", tostring(ns.renameMode("Angling", "ANGLING")) .. ns.activeMode() .. BoTwirlDB.layouts[KEY].changes.ANGLING[3], "trueANGLINGPAD2")
check("a name in use is refused", select(2, ns.renameMode("ANGLING", "custom")), "There is already a mode with that name.")
check("so is Default", select(2, ns.renameMode("ANGLING", "default")), "\"Default\" is taken: it means no mappings.")
check("an unknown mode too", select(2, ns.renameMode("Nope", "X")), "There is no such mode.")
StaticPopupDialogs.BOTWIRL_RENAME_MODE.OnAccept({ EditBox = { GetText = function() return "Fishing" end } }, "ANGLING")
check("the rename popup renames", ns.activeMode(), "Fishing")
box = { SetText = function(self, t) self.text = t end, HighlightText = function() end }
StaticPopupDialogs.BOTWIRL_RENAME_MODE.OnShow({ EditBox = box }, "Fishing")
check("and shows the current name", box.text, "Fishing")
menuEntry("Rename…").fn()
check("Rename… in the gear menu asks, for the active mode", popups[#popups].name .. popups[#popups].data, "BOTWIRL_RENAME_MODEFishing")

-- the OPie ring: after the login, out of combat, nothing without OPie
local rings, ringCalls = {}, 0
ns.syncRing()
check("without OPie nothing happens", ringCalls, 0)
OPie = { CustomRings = { SetExternalRing = function(_, name, desc) ringCalls = ringCalls + 1; rings[name] = desc end } }
combat = true
ns.newMode("Ring|Test\nline")
check("in combat the ring waits", ringCalls, 0)
combat = false
fire("PLAYER_REGEN_ENABLED")
local ring = rings.Twirl
check("the ring is set once combat ends", ringCalls, 1)
check("it opens the window first, then Default, then every mode", ring[1].id .. "|" .. ring[2].id .. "|" .. ring[3].id, "/twirl|/twirl profile Default|/twirl profile Custom")
check("a mode's entry is made of its name, safe to run and to show", ring[#ring].id .. "|" .. ring[#ring].label, "/twirl profile Ring|Test line|Ring||Test\nline")
check("its token is the name in hex, and every token is unique and plain", (function()
    local seen = {}
    for _, e in ipairs(ring) do
        if seen[e._u] or not e._u:match("^[%w_=/]+$") then return false end
        seen[e._u] = true
    end
    return ring[#ring]._u == "m" .. ("Ring|Test\nline"):gsub(".", function(c) return string.format("%02x", c:byte()) end)
end)(), true)
ns.renameMode("Ring|Test\nline", "Renamed")
check("a rename sets the ring again", ringCalls .. ring[1].label .. rings.Twirl[#rings.Twirl].label, "2TwirlRenamed")
ns.deleteMode("Renamed")
check("a delete too", ringCalls .. #rings.Twirl, "3" .. (#ring - 1))
OPie = nil

-- the controller's picture: by vendor and product
check("pictures: Joy-Con L and R, Xbox, PlayStation, any other", (function()
    local names = {}
    for i, ids in ipairs({ { 1406, 8198 }, { 1406, 8199 }, { 1118, 2816 }, { 1356, 2508 }, { 1406, 1 }, { 9999, 1 } }) do
        names[i] = ns.picture(ids[1], ids[2]):match("[^\\]+$")
    end
    return table.concat(names, ",")
end)(), "joycon-l,joycon-r,xbox,playstation,generic,generic")
check("no controller: the generic one", ns.picture():match("[^\\]+$"), "generic")

-- the wording
check("the delete popup", StaticPopupDialogs.BOTWIRL_DELETE_MODE.text, "Delete the mode %s and its mappings on every controller?")
check("the reset popup", StaticPopupDialogs.BOTWIRL_RESET.text, "Reset %s? This removes its mappings in every mode.")
check("the plain new-mode popup text comes from the caller", StaticPopupDialogs.BOTWIRL_NEW_MODE.text, "%s")

finish()
