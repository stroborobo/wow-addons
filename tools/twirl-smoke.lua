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
            if k == "SetupMenu" then self.menu = ... end
            if k == "SetEnabled" then self.enabled = ... end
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
}
_G.GameFontHighlightLarge = {}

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
check("rows: by raw index, default shown", #ns.rows(KEY) .. ns.rows(KEY)[1].rawIndex .. ns.rows(KEY)[2].default, "20PADLSHOULDER")

-- set
check("setting a target writes the config", ns.setButton(KEY, 0, "PAD2"), "set")
check("SetConfig then ApplyConfigs", table.concat(calls, ","), "SetConfig,ApplyConfigs")
local set = configs[KEY]
check("the config is for the controller's vendor and product", set.configID.vendorID .. "/" .. set.configID.productID, KEY)
check("rawIndex is 0-based, only the changed button is listed", #set.rawButtonMappings .. ":" .. set.rawButtonMappings[1].rawIndex .. "=" .. set.rawButtonMappings[1].button, "1:0=PAD2")
check("the config carries Twirl's name", set.name:sub(1, 8), "Bo_Twirl")
check("no axis lists (sticks keep working)", #set.rawAxisMappings + #set.axisConfigs + #set.stickConfigs, 0)
check("the layout is in BoTwirlDB too", BoTwirlDB.layouts[KEY].buttons[0], "PAD2")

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
check("the layout still holds the wish", ns.layout(KEY).buttons[0], "PAD3")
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

-- the window
SlashCmdList.BOTWIRL()
local W = _G.BoTwirlFrame
check("the slash command opens the window", W ~= nil and W.shown, true)
check("the window polls", W.ticker ~= nil, true)
local header
for _, f in ipairs(frames) do if f.textValue and f.textValue:find(KEY, 1, true) then header = f.textValue end end
-- fontstrings are made by widget(): find texts through the window's own fields
W.ticker.fn()
local function find(text) for _, f in ipairs(frames) do if f.textValue == text then return f end end end
local rowWidgets = {}
for _, f in ipairs(frames) do if f.kind == "DropdownButton" and f.menu then rowWidgets[#rowWidgets + 1] = f end end
check("a dropdown per row", #rowWidgets > 0, true)
-- the menu lists "Unchanged" and every binding
local items = {}
local root = { CreateRadio = function(_, text, isSelected, set, value) items[#items + 1] = { text = text, set = set, value = value } end }
local dropdown = rowWidgets[1]
dropdown.menu(nil, root)
check("the menu has Unchanged and every binding", #items, 1 + #BINDINGS + 1)
check("the menu shows the game's icon with a readable name", items[6].text, "|A:Gamepad_Gen_1_64:24:24|a Button 1")
-- choosing writes at once
calls = {}
local rowData
for _, item in ipairs(items) do if item.value == "PAD6" then item.set("PAD6") end end
check("choosing a binding in the menu applies at once", table.concat(calls, ","), "SetConfig,ApplyConfigs")
-- reset
calls = {}
local reset
for _, f in ipairs(frames) do if f.template == "UIPanelButtonTemplate" then reset = f end end
reset.scripts.OnClick()
check("Reset deletes our config", table.concat(calls, ","), "DeleteConfig,ApplyConfigs")
check("Reset clears the BoTwirlDB entry", BoTwirlDB.layouts[KEY], nil)
W.scripts.OnHide(W)
check("closing stops the polling", W.ticker, nil)

print = real
finish()
