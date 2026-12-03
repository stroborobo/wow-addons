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
-- The layout also lives in BoTwirlDB.layouts["vendor/product"] = {
--   name, vendorID, productID,
--   seen = { [raw] = true }, defaults = { [raw] = binding },
--   buttons = { [raw] = binding } (the changes only) }
-- so it can be put back if the client loses its config, and read by hand.
-- A config that Twirl did not write (its name does not start with MARKER)
-- is never changed or deleted: it is shown read-only.
--
-- Stick rotation is not built (open): it needs the raw axis, axis name and
-- scale the controller's default config uses, which no call reports.
local _, ns = ...

local MARKER = "Bo_Twirl"
local PREFIX = "|cff88ccffTwirl|r: "
ns.MARKER = MARKER

local function say(text) print(PREFIX .. text) end

local db = function()
    BoTwirlDB = type(BoTwirlDB) == "table" and BoTwirlDB or {}
    BoTwirlDB.layouts = type(BoTwirlDB.layouts) == "table" and BoTwirlDB.layouts or {}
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

-- The game's own button picture (KEY_* globals, inline atlases) in front of
-- the name, when the client has one.
function ns.bindingText(binding)
    if type(binding) ~= "string" then return "?" end
    local icon = _G["KEY_" .. binding]
    local name = NAMES[binding] or binding
    return (type(icon) == "string" and (icon .. " ") or "") .. name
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
ns.keyOf = keyOf

-- The layout of a controller; made on request.
function ns.layout(key, make)
    local layouts = db().layouts
    if not layouts[key] and make then
        local vendor, product = key:match("^(%d+)/(%d+)$")
        layouts[key] = { vendorID = tonumber(vendor), productID = tonumber(product),
            seen = {}, defaults = {}, buttons = {} }
    end
    return layouts[key]
end

-- The rows of the editor: every raw button seen or set, by raw index.
function ns.rows(key)
    local layout = ns.layout(key)
    if not layout then return {} end
    local set, rows = {}, {}
    for _, field in ipairs({ "seen", "defaults", "buttons" }) do
        for raw in pairs(layout[field] or {}) do set[raw] = true end
    end
    for raw in pairs(set) do
        rows[#rows + 1] = { rawIndex = raw, default = layout.defaults[raw], target = layout.buttons[raw] }
    end
    table.sort(rows, function(a, b) return a.rawIndex < b.rawIndex end)
    return rows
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
    for raw, binding in pairs(layout.buttons) do list[#list + 1] = { rawIndex = raw, button = binding } end
    table.sort(list, function(a, b) return a.rawIndex < b.rawIndex end)
    return {
        name = MARKER .. ": " .. tostring(layout.name or (layout.vendorID .. "/" .. layout.productID)),
        comment = "written by Bo_Twirl; change it in /twirl",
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
    if next(layout.buttons) == nil then
        if not existing then ns.status[key] = "default layout"; return "same" end
        if not (call("DeleteConfig", C_GamePad.DeleteConfig, existing.configID) and call("ApplyConfigs", C_GamePad.ApplyConfigs)) then return "error" end
        ns.status[key] = "default layout (our config deleted)"
        return "deleted"
    end
    local config = buildConfig(layout)
    if keepIfSame and existing and signature(existing) == signature(config) then
        ns.status[key] = "layout set"
        return "same"
    end
    if not (call("SetConfig", C_GamePad.SetConfig, config) and call("ApplyConfigs", C_GamePad.ApplyConfigs)) then return "error" end
    ns.status[key] = "layout set"
    return "set"
end

-- A row's target binding: nil or the default's own name means unchanged.
function ns.setButton(key, rawIndex, binding)
    local layout = ns.layout(key, true)
    if binding == "" or binding == nil or binding == layout.defaults[rawIndex] then
        layout.buttons[rawIndex] = nil
    else
        layout.buttons[rawIndex] = binding
    end
    layout.seen[rawIndex] = true
    return ns.apply(key)
end

-- Forget the layout of this controller and delete our config. A config that
-- is not ours stays.
function ns.reset(key)
    local layout = ns.layout(key)
    if layout then layout.buttons = {} end
    local result = ns.apply(key)
    if result ~= "foreign" then
        db().layouts[key] = nil
        ns.pending[key] = nil
    end
    return result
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

local function plainName(name)
    local prefix = MARKER .. ": "
    if type(name) == "string" and name:sub(1, #prefix) == prefix then return name:sub(#prefix + 1) end
    return name
end

-- The controller whose button went down last: { key, name, vendorID, productID, id, pressed }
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
                ns.target = { key = key, id = id, name = plainName(raw.name), vendorID = raw.vendorID, productID = raw.productID, pressed = n }
                local layout = ns.layout(key, true)
                if not layout.name then layout.name = plainName(raw.name) end
                if first or ns.foreign[key] == nil then ns.refreshForeign(key) end
                layout.seen[n] = true
                -- one raw button and one binding down together, and nothing of ours on
                -- this button: that is what the default gives
                if #newRaw == 1 and #newMapped == 1 and layout.buttons[n] == nil and not ns.foreign[key] then
                    layout.defaults[n] = newMapped[1]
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
        ns.apply(key)
    end
end

-- Puts our configs back where the client lost them.
local function ensureAll()
    for key, layout in pairs(db().layouts) do
        if next(layout.buttons) ~= nil then ns.apply(key, true) end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" then
        if arg == "Bo_Twirl" then db() end
    elseif event == "PLAYER_LOGIN" then
        local ok, err = pcall(ensureAll)
        if not ok then say("could not put the layouts back: " .. tostring(err)) end
    else
        local ok, err = pcall(flush)
        if not ok then say("could not write the layouts: " .. tostring(err)) end
    end
end)

ns.flush, ns.ensureAll = flush, ensureAll

SLASH_BOTWIRL1 = "/twirl"
SlashCmdList.BOTWIRL = function()
    if ns.window then ns.window:toggle() end
end
