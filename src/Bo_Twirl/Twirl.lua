-- Twirl: a button layout per controller, on top of the client's own
-- C_GamePad configs. A config is keyed by the controller's vendorID and
-- productID (device IDs change between sessions, and the active device is
-- usually the "Combined GamePad", which has no raw state), lists raw button
-- indices with the binding they should give, and leaves every raw index it
-- does not list at its default. Measured in the game (Bo, probe "gamepads"):
-- SetConfig then ApplyConfigs works from addon code, persists across
-- /reload, and DeleteConfig then ApplyConfigs brings the default back.
--
-- Index conventions (measured; do not mix them up):
--   - GetDeviceRawState().rawButtons: Lua key = raw index + 1;
--     a config's rawIndex is the 0-based raw index.
--   - GetDeviceMappedState().buttons: Lua key = binding index + 1;
--     ButtonIndexToBinding(i) takes the 0-based binding index.
--
-- The layouts also live in BoTwirlDB, so they can be put back if the client
-- loses its config, and read by hand:
--   modes  = { mode name, ... } in the order they were made; "Default" is
--            implicit and always means no changes,
--   active = the current mode; nil is "Default",
--   layouts["vendor/product"] = {
--     name, vendorID, productID,
--     defaults = { [raw] = binding } (what each raw button gives by default),
--     changes = { [mode name] = { [raw] = binding } } (the changes only) }
-- A mode is global: every controller is in the same one, and the config
-- written for a controller is its changes for the active mode (none: its
-- config is deleted). A config that Twirl did not write (its name does not
-- start with MARKER) is never changed or deleted: it is shown read-only.
--
-- Stick rotation is not built (open): it needs the raw axis, axis name and
-- scale the controller's default config uses, which no call reports.
local _, ns = ...

local MARKER = "Bo_Twirl"
local PREFIX = "|cff88ccffTwirl|r: "

local function say(text) print(PREFIX .. text) end
ns.say = say -- the window talks the same way

local db = function()
    BoTwirlDB = type(BoTwirlDB) == "table" and BoTwirlDB or {}
    BoTwirlDB.layouts = type(BoTwirlDB.layouts) == "table" and BoTwirlDB.layouts or {}
    BoTwirlDB.modes = type(BoTwirlDB.modes) == "table" and BoTwirlDB.modes or {}
    return BoTwirlDB
end

------------------------------------------------------------------------
-- Bindings, in the client's order, with readable names

local NAMES = {
    PADDUP = "D-pad up", PADDRIGHT = "D-pad right", PADDDOWN = "D-pad down", PADDLEFT = "D-pad left",
    PAD1 = "Button 1", PAD2 = "Button 2", PAD3 = "Button 3", PAD4 = "Button 4", PAD5 = "Button 5", PAD6 = "Button 6",
    PADLSTICK = "Left stick click", PADRSTICK = "Right stick click",
    PADLSHOULDER = "Left shoulder", PADRSHOULDER = "Right shoulder",
    PADLTRIGGER = "Left trigger", PADRTRIGGER = "Right trigger",
    PADLSTICKUP = "Left stick up", PADLSTICKRIGHT = "Left stick right", PADLSTICKDOWN = "Left stick down", PADLSTICKLEFT = "Left stick left",
    PADRSTICKUP = "Right stick up", PADRSTICKRIGHT = "Right stick right", PADRSTICKDOWN = "Right stick down", PADRSTICKLEFT = "Right stick left",
    PADPADDLE1 = "Paddle 1", PADPADDLE2 = "Paddle 2", PADPADDLE3 = "Paddle 3", PADPADDLE4 = "Paddle 4",
    PADFORWARD = "Forward", PADBACK = "Back", PADSYSTEM = "System", PADSOCIAL = "Share",
}

-- The readable name alone, without the game's icon.
function ns.bindingName(binding)
    if type(binding) ~= "string" then return "?" end
    return NAMES[binding] or binding
end

local bindingList
-- Every binding of the client, by binding index 0, 1, ... until it ends.
function ns.bindings()
    if bindingList then return bindingList end
    local list = {}
    for i = 0, 127 do
        local ok, binding = pcall(C_GamePad.ButtonIndexToBinding, i)
        if not ok or binding == nil then break end
        list[#list + 1] = binding
    end
    if #list > 0 then bindingList = list end
    return list
end

------------------------------------------------------------------------
-- Layouts

local function keyOf(raw) return raw.vendorID .. "/" .. raw.productID end

local DEFAULT = "Default"
local MIGRATED = "Custom" -- where a layout from before profiles goes
local NO_CHANGES = {}     -- the plain controller's changes; never written to

local names = {} -- key -> the name the controller reported last

-- The client may report our config's name for the device.
local function plainName(name)
    local prefix = MARKER .. ": "
    if type(name) == "string" and name:sub(1, #prefix) == prefix then return name:sub(#prefix + 1) end
    return name
end

-- A mode by name, ignoring case; returns its stored name.
local function findMode(name)
    local wanted = tostring(name):lower()
    for _, stored in ipairs(db().modes) do
        if stored:lower() == wanted then return stored end
    end
end

-- The stored name of a mode, made if it is new.
local function addMode(name)
    local stored = findMode(name)
    if stored then return stored end
    table.insert(db().modes, name)
    return name
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a):lower() < tostring(b):lower() end)
    return keys
end

-- Brings a stored layout into the current shape. Older shapes: `buttons`
-- (one layout per controller), then `profiles` and `active` per controller;
-- their names become global modes. Names are stored once, whatever their
-- case, and every lookup uses the stored name.
local function normalise(layout)
    layout.defaults = type(layout.defaults) == "table" and layout.defaults or {}
    layout.changes = type(layout.changes) == "table" and layout.changes or {}
    if type(layout.buttons) == "table" then
        if next(layout.buttons) ~= nil and layout.profiles == nil then
            layout.profiles = { [MIGRATED] = layout.buttons }
            layout.active = MIGRATED
        end
        layout.buttons = nil
    end
    if type(layout.profiles) == "table" then
        for _, name in ipairs(sortedKeys(layout.profiles)) do
            local stored = addMode(name)
            if layout.changes[stored] == nil then layout.changes[stored] = layout.profiles[name] end
        end
        if layout.active ~= nil and db().active == nil then db().active = findMode(layout.active) end
    end
    layout.profiles, layout.active, layout.seen = nil, nil, nil
    -- every mode with changes is a mode, under its stored name
    for _, name in ipairs(sortedKeys(layout.changes)) do
        local stored = addMode(name)
        if stored ~= name then
            if layout.changes[stored] == nil then layout.changes[stored] = layout.changes[name] end
            layout.changes[name] = nil
        end
    end
end

-- Once at load, in a fixed order, so the result does not depend on how the
-- saved layouts happen to be listed.
function ns.migrate()
    for _, key in ipairs(sortedKeys(db().layouts)) do normalise(db().layouts[key]) end
end

-- The layout of a controller; made on request.
function ns.layout(key, make)
    local layouts = db().layouts
    if not layouts[key] and make then
        local vendor, product = key:match("^(%d+)/(%d+)$")
        layouts[key] = { vendorID = tonumber(vendor), productID = tonumber(product),
            name = names[key], defaults = {}, changes = {} }
    end
    return layouts[key]
end

local function activeMode()
    local mode = db().active
    if mode ~= nil and not findMode(mode) then db().active = nil; return nil end
    return mode
end

-- The changes of the active mode: { [raw] = binding }. Read it only.
local function buttonsOf(layout)
    local mode = activeMode()
    return layout and mode and layout.changes[mode] or NO_CHANGES
end
ns.buttonsOf = function(key) return buttonsOf(ns.layout(key)) end

local function hasChanges(layout)
    for _, changes in pairs(layout.changes) do
        if next(changes) ~= nil then return true end
    end
    return false
end

-- The rows of the editor: the changed buttons, by raw index.
function ns.rows(key)
    local layout = ns.layout(key)
    local rows = {}
    for raw, binding in pairs(buttonsOf(layout)) do
        rows[#rows + 1] = { rawIndex = raw, default = layout.defaults[raw], target = binding }
    end
    table.sort(rows, function(a, b) return a.rawIndex < b.rawIndex end)
    return rows
end

-- The modes in the order they were made; "Default" is not in the list.
function ns.modes()
    activeMode()
    return { unpack(db().modes) }
end
function ns.activeMode() return activeMode() end

-- Whether a controller has changes in any mode.
function ns.hasChanges(key)
    local layout = ns.layout(key)
    return layout ~= nil and hasChanges(layout)
end

------------------------------------------------------------------------
-- The client's configs: ours, or someone else's

local function ours(config)
    return type(config) == "table" and type(config.name) == "string" and config.name:sub(1, #MARKER) == MARKER
end

-- The config the client holds for exactly this controller, or nil. GetConfig
-- also answers with a generic config whose configID is empty: that one is
-- nobody's for this controller.
local function clientConfig(key)
    local vendor, product = key:match("^(%d+)/(%d+)$")
    local ok, config = pcall(C_GamePad.GetConfig, { vendorID = tonumber(vendor), productID = tonumber(product) })
    if not (ok and type(config) == "table" and type(config.configID) == "table") then return nil end
    if config.configID.vendorID ~= tonumber(vendor) or config.configID.productID ~= tonumber(product) then return nil end
    return config
end

-- key -> a config in the client that is not ours (read-only for us)
ns.foreign = {}
function ns.refreshForeign(key)
    local config = clientConfig(key)
    ns.foreign[key] = config and not ours(config) and config or nil
    return ns.foreign[key]
end

local function buildConfig(layout)
    local list = {}
    for raw, binding in pairs(buttonsOf(layout)) do list[#list + 1] = { rawIndex = raw, button = binding } end
    table.sort(list, function(a, b) return a.rawIndex < b.rawIndex end)
    return {
        name = MARKER .. ": " .. tostring(layout.name or (layout.vendorID .. "/" .. layout.productID)),
        comment = "written by Bo_Twirl, mode " .. tostring(activeMode() or DEFAULT) .. "; change it in /twirl",
        configID = { vendorID = layout.vendorID, productID = layout.productID },
        rawButtonMappings = list,
        rawAxisMappings = {}, axisConfigs = {}, stickConfigs = {},
    }
end

local function signature(config)
    local parts = {}
    for _, m in ipairs(config.rawButtonMappings or {}) do parts[#parts + 1] = tostring(m.rawIndex) .. "=" .. tostring(m.button) end
    table.sort(parts)
    return tostring(config.name) .. "|" .. table.concat(parts, ",")
end

-- key -> true: layouts changed in combat, written when it ends
ns.pending = {}
ns.status = {} -- key -> what the last write did, in words

-- Writes the layout of a controller into the client: SetConfig and
-- ApplyConfigs, or DeleteConfig and ApplyConfigs when nothing is changed any
-- more. Out of combat only. Returns "set", "deleted", "same", "queued",
-- "foreign" or "error".
-- keepIfSame: leave a config alone that already holds exactly this.
function ns.apply(key, keepIfSame)
    local layout = ns.layout(key)
    if not layout then return "same" end
    if InCombatLockdown() then
        ns.pending[key] = true
        ns.status[key] = "queued until combat ends"
        return "queued"
    end
    local existing = clientConfig(key)
    if existing and not ours(existing) then
        ns.foreign[key] = existing
        ns.status[key] = "a config of another origin is set for this controller: left alone"
        return "foreign"
    end
    ns.foreign[key] = nil
    local function call(label, fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then
            ns.status[key] = label .. " failed: " .. tostring(err)
            say(label .. " failed: " .. tostring(err))
        end
        return ok
    end
    if next(buttonsOf(layout)) == nil then
        if not existing then ns.status[key] = nil; return "same" end
        if not (call("DeleteConfig", C_GamePad.DeleteConfig, existing.configID) and call("ApplyConfigs", C_GamePad.ApplyConfigs)) then return "error" end
        ns.status[key] = nil
        return "deleted"
    end
    local config = buildConfig(layout)
    if keepIfSame and existing and signature(existing) == signature(config) then
        ns.status[key] = nil
        return "same"
    end
    if not (call("SetConfig", C_GamePad.SetConfig, config) and call("ApplyConfigs", C_GamePad.ApplyConfigs)) then return "error" end
    ns.status[key] = nil
    return "set"
end

-- Writes every controller's layout for the active mode.
local function applyAll()
    for key in pairs(db().layouts) do ns.apply(key) end
end

-- A mode's name as typed, trimmed; or nil and what is wrong with it.
local function checkedName(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil, "Give the mode a name." end
    if name:lower() == DEFAULT:lower() then return nil, "\"Default\" is taken: it means no mappings." end
    if #name > 24 then return nil, "Use at most 24 characters." end
    return name
end

-- Makes a mode and switches to it. Returns true, or nil and what is wrong
-- with the name.
function ns.newMode(name)
    local why
    name, why = checkedName(name)
    if not name then return nil, why end
    activeMode()
    if findMode(name) then return nil, "There is already a mode with that name." end
    addMode(name)
    ns.activate(name)
    ns.syncRing()
    return true
end

-- Renames a mode: its changes in every controller and its place in the list
-- stay, and so does it being the active one. Only the case may change.
-- Returns true, or nil and what is wrong.
function ns.renameMode(old, name)
    activeMode()
    local stored = findMode(old)
    if not stored then return nil, "There is no such mode." end
    local why
    name, why = checkedName(name)
    if not name then return nil, why end
    local other = findMode(name)
    if other and other ~= stored then return nil, "There is already a mode with that name." end
    for i, mode in ipairs(db().modes) do if mode == stored then db().modes[i] = name; break end end
    for _, layout in pairs(db().layouts) do
        if stored ~= name then layout.changes[name], layout.changes[stored] = layout.changes[stored], nil end
    end
    if db().active == stored then db().active = name end
    ns.syncRing()
    return true
end

-- Switches every controller to a mode; nil or "Default" is the plain
-- controller. Returns true, or nil if there is no such mode.
function ns.activate(name)
    activeMode()
    local plain = name == nil or tostring(name):lower() == DEFAULT:lower()
    local stored = (not plain) and findMode(name) or nil
    if not plain and not stored then return nil end
    db().active = stored
    applyAll()
    return true
end

-- Switches to the mode of this name if there is one, else makes it. Returns
-- true, or nil and what is wrong with the name.
function ns.useMode(name)
    if findMode(tostring(name or "")) then return ns.activate(name) end
    return ns.newMode(name)
end

-- Deletes a mode from every controller; if it was the active one everything
-- goes back to Default.
function ns.deleteMode(name)
    activeMode()
    local stored = findMode(name)
    if not stored then return nil end
    for i, mode in ipairs(db().modes) do if mode == stored then table.remove(db().modes, i); break end end
    for _, layout in pairs(db().layouts) do layout.changes[stored] = nil end
    if db().active == stored then db().active = nil end
    applyAll()
    ns.syncRing()
    return true
end

-- A row's target binding: nil or the default's own name means unchanged, and
-- the row goes. Needs a mode: on Default nothing can change, the caller
-- makes a mode first ("nomode"). Returns what ns.apply returns.
function ns.setButton(key, rawIndex, binding)
    local layout = ns.layout(key, true)
    local unchanged = binding == "" or binding == nil or binding == layout.defaults[rawIndex]
    local mode = activeMode()
    if mode == nil then return unchanged and "same" or "nomode" end
    layout.changes[mode] = layout.changes[mode] or {}
    layout.changes[mode][rawIndex] = (not unchanged) and binding or nil
    return ns.apply(key)
end

-- controllers whose reset waits for the end of combat: their layout goes
-- once the delete has been written
local resetting = {}

-- Forget the changes of this controller, in every mode, and delete our
-- config. A config that is not ours stays, with the layouts.
function ns.reset(key)
    if ns.refreshForeign(key) then
        ns.status[key] = "a config of another origin is set for this controller: left alone"
        return "foreign"
    end
    local layout = ns.layout(key)
    if layout then layout.changes = {} end
    local result = ns.apply(key)
    -- the layout goes only when our config is gone: queued or failed, it
    -- stays (empty) so that the leftover config is still tracked
    if result == "deleted" or result == "same" then
        db().layouts[key] = nil
        ns.pending[key] = nil
    elseif result == "queued" then
        resetting[key] = true
    end
    return result
end

-- The controllers to choose from: the connected ones and the ones with saved
-- changes. { key, name, vendorID, productID, connected, changes (in the
-- active mode), foreign }, connected first, then by name.
function ns.controllers()
    local list, byKey = {}, {}
    local ok, ids = pcall(C_GamePad.GetAllDeviceIDs)
    for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
        local okRaw, raw = pcall(C_GamePad.GetDeviceRawState, id)
        if okRaw and type(raw) == "table" and raw.vendorID and raw.productID and not byKey[keyOf(raw)] then
            local key = keyOf(raw)
            byKey[key] = { key = key, name = plainName(raw.name) or key, vendorID = raw.vendorID, productID = raw.productID, connected = true }
            names[key] = byKey[key].name
            list[#list + 1] = byKey[key]
        end
    end
    for key, stored in pairs(db().layouts) do
        local layout = stored
        if not byKey[key] and hasChanges(layout) then
            list[#list + 1] = { key = key, name = layout.name or key, vendorID = layout.vendorID, productID = layout.productID, connected = false }
        end
    end
    for _, entry in ipairs(list) do
        local layout = ns.layout(entry.key)
        entry.changes = 0
        for _ in pairs(buttonsOf(layout)) do entry.changes = entry.changes + 1 end
        entry.foreign = ns.refreshForeign(entry.key)
    end
    table.sort(list, function(a, b)
        if a.connected ~= b.connected then return a.connected end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return list
end

------------------------------------------------------------------------
-- Watching the controllers

local function rawDown(raw)
    local down = {}
    for lua, value in pairs(raw.rawButtons or {}) do
        if value == true then down[#down + 1] = lua - 1 end -- raw index = Lua key - 1
    end
    table.sort(down)
    return down
end

local function mappedDown(mapped)
    local down = {}
    for lua, value in pairs(mapped.buttons or {}) do
        if value == true then
            local ok, binding = pcall(C_GamePad.ButtonIndexToBinding, lua - 1) -- binding index = Lua key - 1
            if ok and binding then down[#down + 1] = binding end
        end
    end
    table.sort(down)
    return down
end

-- The controller whose button went down last: { key }
ns.target = nil
local previous = {} -- device id -> { [rawIndex] = true, ... [binding] = true }

-- One look at every connected controller. A press sets the target and adds
-- the raw button to its layout (learning what the default gives for it
-- while nothing of ours changes that button). Returns the raw index pressed
-- this time, if any.
function ns.poll()
    local gp = C_GamePad
    local ok, ids = pcall(gp.GetAllDeviceIDs)
    if not ok or type(ids) ~= "table" then return nil end
    local pressed
    for _, id in ipairs(ids) do
        local okRaw, raw = pcall(gp.GetDeviceRawState, id)
        local okMapped, mapped = pcall(gp.GetDeviceMappedState, id)
        if okRaw and type(raw) == "table" and raw.vendorID and raw.productID then
            local down, mdown = rawDown(raw), okMapped and type(mapped) == "table" and mappedDown(mapped) or {}
            local before = previous[id] or {}
            local now, newRaw, newMapped = {}, {}, {}
            for _, n in ipairs(down) do now[n] = true; if not before[n] then newRaw[#newRaw + 1] = n end end
            for _, b in ipairs(mdown) do now[b] = true; if not before[b] then newMapped[#newMapped + 1] = b end end
            previous[id] = now
            for _, n in ipairs(newRaw) do
                local key = keyOf(raw)
                local first = not ns.target or ns.target.key ~= key
                ns.target = { key = key }
                names[key] = plainName(raw.name)
                local layout = ns.layout(key, true)
                if not layout.name then layout.name = plainName(raw.name) end
                if first or ns.foreign[key] == nil then ns.refreshForeign(key) end
                -- one raw button and one binding down together, and nothing of ours on
                -- this button: that is what the default gives. The capture window's
                -- own button event (ns.noteButton) says the same, more surely.
                if #newRaw == 1 and buttonsOf(layout)[n] == nil and not ns.foreign[key] then
                    local event = ns.event
                    if event and GetTime() - event.time < 0.5 then
                        layout.defaults[n] = event.binding
                    elseif #newMapped == 1 then
                        layout.defaults[n] = newMapped[1]
                    end
                end
                pressed = n
            end
        end
    end
    return pressed
end

-- Writes whatever waited for the end of combat.
local function flush()
    for key in pairs(ns.pending) do
        ns.pending[key] = nil
        local result = ns.apply(key)
        if resetting[key] and (result == "deleted" or result == "same") then
            db().layouts[key] = nil
            resetting[key] = nil
        end
    end
end

-- Puts our configs back where the client lost them, and takes a config away
-- that the saved layouts say should not be there.
local function ensureAll()
    for key in pairs(db().layouts) do ns.apply(key, true) end
end

------------------------------------------------------------------------
-- The OPie ring "Twirl": the window, then every mode (Default too)

local RING = "Twirl"
local RING_ICONS = {
    window = "Interface\\Icons\\INV_Misc_Wrench_01",
    default = "Interface\\Icons\\INV_Misc_Gear_02",
    mode = "Interface\\Icons\\INV_Misc_Gear_01",
}

local function hex(text)
    return (text:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

-- The ring as OPie takes it. A mode's name is user text: control characters
-- would break the macro line and "|" the label's colour codes. The token of
-- a mode's entry is its name in hex, so it stays the same across sessions
-- and holds only characters OPie accepts.
function ns.ringDescription()
    local desc = { name = RING, _u = "BoTwirl_" }
    desc[1] = { id = "/twirl", label = "Twirl", icon = RING_ICONS.window, _u = "window" }
    desc[2] = { id = "/twirl profile Default", label = DEFAULT, icon = RING_ICONS.default, _u = "default" }
    for _, mode in ipairs(ns.modes()) do
        desc[#desc + 1] = {
            id = "/twirl profile " .. mode:gsub("%c", " "), label = (mode:gsub("|", "||")),
            icon = RING_ICONS.mode, _u = "m" .. hex(mode),
        }
    end
    return desc
end

-- Hands the ring to OPie, after the login (OPie takes a ring set before that
-- as a default it will not let anyone change again). Not in combat: it waits
-- for the end of it. Without OPie, nothing happens.
local ringStale = false
function ns.syncRing()
    local keeper = OPie and OPie.CustomRings
    if not (keeper and keeper.SetExternalRing) or not ns.loggedIn then return end
    if InCombatLockdown() then ringStale = true; return end
    ringStale = false
    local ok, err = pcall(keeper.SetExternalRing, keeper, RING, ns.ringDescription())
    if not ok then say("OPie did not take the ring: " .. tostring(err)) end
end

------------------------------------------------------------------------
-- Controller pictures: Twirl's own drawings, by vendor and product

local MEDIA = "Interface\\AddOns\\Bo_Twirl\\media\\"
local PICTURES = {
    ["1406/8198"] = "joycon-l", ["1406/8199"] = "joycon-r", -- Nintendo
}
local BY_VENDOR = { [1118] = "xbox", [1356] = "playstation" } -- Microsoft, Sony

-- The texture path of a controller's picture; the generic one for any other.
function ns.picture(vendorID, productID)
    return MEDIA .. (PICTURES[tostring(vendorID) .. "/" .. tostring(productID)] or BY_VENDOR[vendorID] or "generic")
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" then
        if arg == "Bo_Twirl" then db(); ns.migrate() end
    elseif event == "PLAYER_LOGIN" then
        local ok, err = pcall(ensureAll)
        if not ok then say("could not put the layouts back: " .. tostring(err)) end
        ns.loggedIn = true
        ns.syncRing()
    else
        local ok, err = pcall(flush)
        if not ok then say("could not write the layouts: " .. tostring(err)) end
        if ringStale then ns.syncRing() end
    end
end)

-- The capture frame hands over the binding its button event named.
function ns.noteButton(binding) ns.event = { binding = binding, time = GetTime() } end

-- /twirl profile NAME: switches every controller to this mode.
function ns.profileCommand(name)
    if name == "" then say("usage: /twirl profile <name>"); return end
    local wasActive = activeMode()
    if not ns.activate(name) then
        say("no mode named " .. name)
    elseif activeMode() == wasActive then
        say("already in " .. (activeMode() or DEFAULT))
    else
        say("mode " .. (activeMode() or DEFAULT) .. (InCombatLockdown() and " (written after combat)" or ""))
    end
    if ns.refresh then ns.refresh() end
end

SLASH_BOTWIRL1 = "/twirl"
SlashCmdList.BOTWIRL = function(msg)
    local word, rest = tostring(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if word:lower() == "profile" then
        ns.profileCommand(rest)
    elseif ns.window then
        ns.window:toggle()
    end
end
