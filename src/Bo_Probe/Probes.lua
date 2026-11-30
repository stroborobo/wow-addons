-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login; log(...) writes one line into BoProbeDB. Only probes
-- that still answer an open question stay here; a finished one is deleted
-- (git keeps it). A probe that is heavy or rarely needed runs only on its
-- menu entry (ns.menu; run.trigger is the probe's name). Whatever Bo presses by hand
-- (menu entries, probe windows) also prints a short line to chat, so Bo
-- sees that something happened. A probe window closes on
-- Escape (UISpecialFrames).
local _, ns = ...

-- Real-client answers for the simulator shim (sim/!BoSimShim) and for
-- comparing wow-ui-sim with the client: gamepad mappings and configs, the
-- APIs the shim fakes, widget methods and script types, and an inventory of
-- every API name. Only on the menu entry "Probe: record": one run is about 0.75 MB of
-- SavedVariables, and it only reads (getters, hidden frames it creates).
local DUMP_DEPTH = 8

local function dump(value, depth)
    depth = depth or 0
    if type(value) == "string" then
        return string.format("%q", value)
    elseif type(value) ~= "table" then
        return tostring(value)
    elseif depth >= DUMP_DEPTH then
        return "{...}"
    end
    local parts = {}
    for k, v in pairs(value) do
        parts[#parts + 1] = "[" .. dump(k, DUMP_DEPTH) .. "]=" .. dump(v, depth + 1)
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ", ") .. "}"
end

-- Keeps trailing nils, which {...} would drop.
local function pack(...)
    return { n = select("#", ...), ... }
end

-- Logs label plus every result of fn(...), or the error; never raises.
local function try(log, label, fn, ...)
    if type(fn) ~= "function" then
        log(label, "missing")
        return
    end
    local results = pack(pcall(fn, ...))
    if not results[1] then
        log(label, "ERROR", results[2])
        return
    end
    local out = {}
    for i = 2, results.n do
        out[#out + 1] = dump(results[i])
    end
    log(label, #out == 0 and "(no results)" or table.concat(out, "  "))
    return unpack(results, 2, results.n)
end

local function sortedKeys(tbl, wanted)
    local keys = {}
    for k, v in pairs(tbl) do
        if type(k) == "string" and (not wanted or type(v) == wanted) then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys)
    return keys
end

local function recordGamePad(log)
    local gp = C_GamePad
    log("C_GamePad functions", table.concat(sortedKeys(gp, "function"), " "))
    try(log, "IsEnabled", gp.IsEnabled)
    try(log, "GetActiveDeviceID", gp.GetActiveDeviceID)
    try(log, "GetCombinedDeviceID", gp.GetCombinedDeviceID)
    local ids = try(log, "GetAllDeviceIDs", gp.GetAllDeviceIDs) or {}
    local devices = {}
    for _, id in ipairs(ids) do devices[#devices + 1] = id end
    local combined = gp.GetCombinedDeviceID and gp.GetCombinedDeviceID()
    if combined then devices[#devices + 1] = combined end
    for _, id in ipairs(devices) do
        try(log, "GetDeviceRawState " .. id, gp.GetDeviceRawState, id)
        try(log, "GetDeviceMappedState " .. id, gp.GetDeviceMappedState, id)
        try(log, "GetPowerLevel " .. id, gp.GetPowerLevel, id)
        try(log, "GetLedColor " .. id, gp.GetLedColor, id)
    end
    try(log, "GetDeviceMappedState active", gp.GetDeviceMappedState, gp.GetActiveDeviceID and gp.GetActiveDeviceID())
    local configIDs = try(log, "GetAllConfigIDs", gp.GetAllConfigIDs) or {}
    for i, configID in ipairs(configIDs) do
        try(log, "GetConfig " .. i, gp.GetConfig, configID)
    end
    -- Index ranges are generous on purpose: the log shows where nil starts.
    for _, fn in ipairs({ "ButtonIndexToBinding", "ButtonIndexToConfigName", "AxisIndexToConfigName",
        "StickIndexToConfigName" }) do
        local out = {}
        for i = -1, 63 do
            local ok, a, b = pcall(gp[fn] or error, i)
            out[#out + 1] = i .. "=" .. (ok and (tostring(a) .. (b ~= nil and ("," .. tostring(b)) or "")) or "ERR")
        end
        log(fn, table.concat(out, " "))
    end
    if gp.ButtonIndexToBinding and gp.ButtonBindingToIndex then
        local out = {}
        for i = 0, 63 do
            local ok, binding = pcall(gp.ButtonIndexToBinding, i)
            if ok and binding then
                local ok2, back = pcall(gp.ButtonBindingToIndex, binding)
                out[#out + 1] = binding .. "=" .. (ok2 and tostring(back) or "ERR")
            end
        end
        for _, name in ipairs({ "PAD1", "PADLSHOULDER", "PADLTRIGGER", "PADDUP", "PADSYSTEM", "PADBACK",
            "PADFORWARD", "PADPADDLE1", "PADSOCIAL", "PADLSTICK", "NOTAPAD" }) do
            local ok, back = pcall(gp.ButtonBindingToIndex, name)
            out[#out + 1] = "asked " .. name .. "=" .. (ok and tostring(back) or "ERR")
        end
        log("ButtonBindingToIndex", table.concat(out, " "))
    end
    -- Gamepad and cursor CVars with their defaults.
    local cvars = {}
    if C_Console and C_Console.GetAllCommands then
        for _, cmd in ipairs(C_Console.GetAllCommands()) do
            local name = cmd.command
            if type(name) == "string" and (name:find("^GamePad") or name:find("Cursor") or name:find("^Gamepad")) then
                local value, default = C_CVar.GetCVar(name), C_CVar.GetCVarDefault(name)
                cvars[#cvars + 1] = name .. "=" .. tostring(value) .. (value ~= default and (" (default " .. tostring(default) .. ")") or "")
            end
        end
        table.sort(cvars)
    end
    log("gamepad cvars", #cvars > 0 and table.concat(cvars, " | ") or "C_Console.GetAllCommands missing")
    -- Bindings on gamepad buttons, as the binding system reports them.
    local gamepadBindings = {}
    for i = 1, GetNumBindings() do
        local result = { GetBinding(i) }
        for k = 3, #result do
            if tostring(result[k]):find("PAD") then
                gamepadBindings[#gamepadBindings + 1] = tostring(result[k]) .. "=" .. tostring(result[1])
            end
        end
    end
    table.sort(gamepadBindings)
    log("gamepad bindings", table.concat(gamepadBindings, " | "))
end

local function recordShimmed(log)
    for _, atlas in ipairs({ "common-dropdown-classic-textholder", "common-dropdown-textholder",
        "common-dropdown-classic-b-button", "UI-HUD-ActionBar-IconFrame" }) do
        try(log, "GetAtlasElementID " .. atlas, C_Texture.GetAtlasElementID, atlas)
        try(log, "GetAtlasInfo " .. atlas, C_Texture.GetAtlasInfo, atlas)
    end
    for _, addon in ipairs({ "OPie", "ConsolePort", "Bo_Probe", "NoSuchAddon" }) do
        try(log, "GetAddOnInterfaceVersion " .. addon, C_AddOns.GetAddOnInterfaceVersion, addon)
        try(log, "GetAddOnMetadata Interface " .. addon, C_AddOns.GetAddOnMetadata, addon, "Interface")
    end
    try(log, "C_Loot.IsLegacyLootModeEnabled", C_Loot and C_Loot.IsLegacyLootModeEnabled)
    log("C_Loot functions", C_Loot and table.concat(sortedKeys(C_Loot, "function"), " ") or "no C_Loot")
    local click = _G.GetClickFrame
    for _, name in ipairs({ "UIParent", "NoSuchFrameName" }) do
        if click then
            local ok, frame = pcall(click, name)
            log("GetClickFrame " .. name, ok and (frame == _G[name] and "same as _G" or tostring(frame)) or "ERROR")
        else
            log("GetClickFrame", "missing")
        end
    end
    log("C_Widget functions", C_Widget and table.concat(sortedKeys(C_Widget, "function"), " ") or "no C_Widget")
    if C_Widget then
        try(log, "IsWidget UIParent", C_Widget.IsWidget, UIParent)
        try(log, "IsWidget table", C_Widget.IsWidget, {})
        try(log, "IsRenderableWidget UIParent", C_Widget.IsRenderableWidget, UIParent)
        try(log, "IsRenderableWidget AnimationGroup", C_Widget.IsRenderableWidget, UIParent:CreateAnimationGroup())
        try(log, "IsRenderableWidget table", C_Widget.IsRenderableWidget, {})
    end
end

local FRAME_TYPES = { "Frame", "Button", "CheckButton", "EditBox", "ScrollFrame", "Slider", "StatusBar",
    "Cooldown", "GameTooltip", "MessageFrame", "ScrollingMessageFrame", "SimpleHTML", "ColorSelect",
    "Model", "PlayerModel", "DressUpModel", "CinematicModel", "TabardModel", "ModelScene", "MovieFrame",
    "Browser", "Checkout", "FogOfWarFrame", "UnitPositionFrame", "OffScreenFrame", "DropdownButton",
    "EventFrame", "EventButton", "EventEditBox", "QuestPOIFrame", "ArchaeologyDigSiteFrame",
    "ScenarioPOIFrame" }

local SCRIPTS = { "OnLoad", "OnShow", "OnHide", "OnEvent", "OnUpdate", "OnSizeChanged", "OnAttributeChanged",
    "OnEnable", "OnDisable", "OnEnter", "OnLeave", "OnMouseDown", "OnMouseUp", "OnMouseWheel",
    "OnDragStart", "OnDragStop", "OnReceiveDrag", "OnKeyDown", "OnKeyUp", "OnChar", "OnGamePadButtonDown",
    "OnGamePadButtonUp", "OnGamePadStick", "OnClick", "PreClick", "PostClick", "OnDoubleClick",
    "OnTextChanged", "OnTextSet", "OnEnterPressed", "OnEscapePressed", "OnTabPressed", "OnSpacePressed",
    "OnArrowPressed", "OnEditFocusGained", "OnEditFocusLost", "OnCursorChanged", "OnInputLanguageChanged",
    "OnCharComposition", "OnValueChanged", "OnMinMaxChanged", "OnVerticalScroll", "OnHorizontalScroll",
    "OnScrollRangeChanged", "OnHyperlinkClick", "OnHyperlinkEnter", "OnHyperlinkLeave", "OnCooldownDone",
    "OnColorSelect", "OnTooltipCleared", "OnTooltipSetDefaultAnchor", "OnTooltipAddMoney",
    "OnTooltipSetItem", "OnTooltipSetUnit", "OnTooltipSetSpell", "OnUpdateModel", "OnModelLoaded",
    "OnAnimFinished", "OnAnimStarted", "OnDressModel", "OnMovieFinished", "OnMovieShowSubtitle",
    "OnMovieHideSubtitle", "OnExternalLink", "OnButtonUpdate", "OnError", "OnRequestNewSize",
    "OnPlay", "OnPause", "OnStop", "OnFinished", "OnLoop" }

local function methods(obj)
    local mt = getmetatable(obj)
    local index = mt and mt.__index
    return type(index) == "table" and sortedKeys(index, "function") or {}
end

local function scripts(obj)
    local out = {}
    for _, name in ipairs(SCRIPTS) do
        local ok, has = pcall(obj.HasScript, obj, name)
        if ok and has then out[#out + 1] = name end
    end
    return out
end

local function regionList(frame)
    local out = {}
    for _, region in ipairs({ frame:GetRegions() }) do
        local layer = region.GetDrawLayer and region:GetDrawLayer()
        out[#out + 1] = region:GetObjectType() .. "(" .. tostring(layer) .. ")"
    end
    return table.concat(out, " ")
end

-- "+name" for methods base lacks, "-name" for base methods list lacks.
local function difference(list, base)
    local out, have = {}, {}
    for _, m in ipairs(list) do
        have[m] = true
        if not base[m] then out[#out + 1] = "+" .. m end
    end
    for _, m in ipairs(sortedKeys(base)) do
        if not have[m] then out[#out + 1] = "-" .. m end
    end
    return out
end

local function recordWidgets(log)
    local base = {}
    local host = CreateFrame("Frame")
    host:Hide()
    for _, kind in ipairs(FRAME_TYPES) do
        local ok, frame = pcall(CreateFrame, kind, nil, host)
        if ok and frame then
            log("widget " .. kind, "type", frame:GetObjectType(), "regions", select("#", frame:GetRegions()),
                regionList(frame))
            -- Frame in full, the others as their difference from it: the
            -- shared methods would repeat in every line.
            local list = methods(frame)
            if kind == "Frame" then
                for _, m in ipairs(list) do base[m] = true end
                log("methods Frame", table.concat(list, " "))
            else
                log("methods " .. kind, "vs Frame", table.concat(difference(list, base), " "))
            end
            log("scripts " .. kind, table.concat(scripts(frame), " "))
        else
            log("widget " .. kind, "ERROR", frame)
        end
    end
    local regions = {
        Texture = host:CreateTexture(), FontString = host:CreateFontString(),
        Line = host.CreateLine and host:CreateLine(), MaskTexture = host.CreateMaskTexture and host:CreateMaskTexture(),
    }
    local group = host:CreateAnimationGroup()
    regions.AnimationGroup = group
    for _, anim in ipairs({ "Alpha", "Translation", "Scale", "LineScale", "Rotation", "Path",
        "FlipBook", "VertexColor", "TextureCoordTranslation", "Animation" }) do
        local ok, a = pcall(group.CreateAnimation, group, anim)
        regions["Animation " .. anim] = ok and a or nil
        if not ok then log("widget Animation " .. anim, "ERROR", a) end
    end
    for _, kind in ipairs(sortedKeys(regions)) do
        local obj = regions[kind]
        log("methods " .. kind, obj:GetObjectType(), table.concat(methods(obj), " "))
        if obj.HasScript then log("scripts " .. kind, table.concat(scripts(obj), " ")) end
    end
    -- What templates add to an EditBox: the simulator lacks its cursor region.
    for _, template in ipairs({ "InputBoxTemplate", "SearchBoxTemplate", "InputBoxInstructionsTemplate" }) do
        local ok, box = pcall(CreateFrame, "EditBox", nil, host, template)
        log("EditBox " .. template, ok and regionList(box) or ("ERROR " .. tostring(box)))
    end
end

-- Every API name the client has, for diffing against the simulator. C
-- functions are told apart from Blizzard's Lua ones where string.dump exists.
local function recordInventory(log)
    local canDump = type(string.dump) == "function"
    log("string.dump", canDump and "present" or "missing")
    local function kind(fn)
        if not canDump then return "" end
        return pcall(string.dump, fn) and "" or "*"
    end
    local namespaces, groups, numbers = {}, {}, {}
    for _, name in ipairs(sortedKeys(_G)) do
        local v = _G[name]
        if type(v) == "table" and name:find("^C_") then
            local fns = {}
            for _, fname in ipairs(sortedKeys(v, "function")) do
                fns[#fns + 1] = fname .. kind(v[fname])
            end
            namespaces[#namespaces + 1] = name
            log("ns " .. name, table.concat(fns, " "))
        elseif type(v) == "function" then
            local key = name:sub(1, 1):upper()
            groups[key] = groups[key] or {}
            table.insert(groups[key], name .. kind(v))
        elseif type(v) == "number" or type(v) == "boolean" then
            local key = name:sub(1, 1):upper()
            numbers[key] = numbers[key] or {}
            table.insert(numbers[key], name .. "=" .. tostring(v))
        end
    end
    log("namespaces", #namespaces, table.concat(namespaces, " "))
    for _, key in ipairs(sortedKeys(groups)) do
        log("functions " .. key, #groups[key], table.concat(groups[key], " "))
    end
    for _, key in ipairs(sortedKeys(numbers)) do
        log("constants " .. key, #numbers[key], table.concat(numbers[key], " "))
    end
    if type(Enum) == "table" then
        for _, name in ipairs(sortedKeys(Enum, "table")) do
            log("enum " .. name, dump(Enum[name]))
        end
    end
    log("legend", canDump and "* marks a C function (string.dump failed)" or "no C/Lua distinction")
end

ns.add("record", function(log, run)
    if run.trigger ~= "record" then
        return
    end
    for _, part in ipairs({ { "gamepad", recordGamePad }, { "shimmed", recordShimmed },
        { "widgets", recordWidgets }, { "inventory", recordInventory } }) do
        local ok, err = pcall(part[2], log)
        log(part[1], ok and "done" or ("ERROR " .. tostring(err)))
    end
end)
ns.menu("record", "record")

-- Trainer: everything a class trainer offers, also what needs a higher level
-- and what is already learned. Stored once per class in the probe's store
-- (BoProbeDB is per account; a class with an entry is done), and only from a
-- full class trainer: starting-zone trainers lack
-- the higher spells; profession, weapon, riding and pet trainers are no
-- class trainers. Showing all filters is needed for the dump but gets in the
-- way when playing, so it happens only at class trainers until the class is
-- done, and the filters go back a second later.
-- Each service also gets its spell ID from the tooltip data (no tooltip is
-- shown; that the data carries `id` for trainer services is unverified, a
-- nil there says it doesn't), so data can be looked up by ID, not by a
-- name that several spell IDs share. A stored list without IDs is redone.
local trainerStarted = false
ns.add("trainer", function()
    if trainerStarted then return end -- a rerun (menu entry): one frame is enough
    trainerStarted = true
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("TRAINER_SHOW")
    -- Blizzard's defaults; restoring them, not the state found, also undoes
    -- earlier probe versions that left "used" switched on.
    local DEFAULTS = { available = true, unavailable = true, used = false }
    -- A trainer offering spells up to this level is a full one.
    -- TODO(fix): assumes Forever's level cap is 60; raise if the cap rises.
    local FULL_LEVEL = 60
    local _, class = UnitClass("player")
    -- The old done flags had no data behind them once their run rotated out.
    BoProbeDB.trainerDone = nil
    local done = ns.store("trainer")
    local busy = false

    -- Spell names on the class tabs of the spellbook (line 1 is General).
    local function classSpells()
        local names = {}
        for line = 2, C_SpellBook.GetNumSpellBookSkillLines() do
            local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
            for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(index, Enum.SpellBookSpellBank.Player)
                if info and info.name then names[info.name] = true end
            end
        end
        return names
    end

    -- A class trainer offers higher ranks of spells I know (ranks share the
    -- name), which the default filters already show.
    local function isClassTrainer()
        local known = classSpells()
        for i = 1, GetNumTrainerServices() do
            if known[GetTrainerServiceInfo(i)] then return true end
        end
        return false
    end

    local function dump()
        local count, top = GetNumTrainerServices(), 0
        for i = 1, count do
            local _, _, _, reqLevel = GetTrainerServiceInfo(i)
            top = math.max(top, reqLevel or 0)
        end
        if top >= FULL_LEVEL then
            local services = {}
            for i = 1, count do
                local name, kind, _, reqLevel, subText = GetTrainerServiceInfo(i)
                -- the client reports level 0 for spells already learned
                -- ("used"; 19 of 21 on the Paladin dump), so none is stored
                local tip = C_TooltipInfo.GetTrainerService(i)
                services[i] = { name = name, rank = subText, kind = kind,
                    level = kind ~= "used" and reqLevel or nil,
                    cost = (GetTrainerServiceCost(i)), id = tip and tip.id }
            end
            done[class] = { npc = UnitName("npc"), date = date("%Y-%m-%d %H:%M"), services = services,
                withIDs = true }
            print("|cff88ccffProbe|r: trainer list stored for " .. class .. "; Reload to save")
        end
        for filter, on in pairs(DEFAULTS) do
            SetTrainerServiceTypeFilter(filter, on)
        end
        busy = false
    end

    -- At TRAINER_SHOW the list is still empty (first run: 0 services), so
    -- each step waits a second.
    frame:SetScript("OnEvent", function()
        if busy or (done[class] and done[class].withIDs) then return end
        busy = true
        C_Timer.After(1, function()
            if not isClassTrainer() then
                busy = false
                return
            end
            for filter in pairs(DEFAULTS) do
                SetTrainerServiceTypeFilter(filter, true)
            end
            C_Timer.After(1, dump)
        end)
    end)
end)

-- Spellbook: every spell of this character with its spell ID, rank text and
-- spellbook line, so data can be looked up by the ID the game really uses.
-- Silent: rewritten at login and whenever the spellbook changes.
local spellbook = { started = false }

local function dumpSpellbook()
    local spells = {}
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
            local info = C_SpellBook.GetSpellBookItemInfo(index, Enum.SpellBookSpellBank.Player)
            if info and info.spellID then
                spells[#spells + 1] = { id = info.spellID, name = info.name, rank = info.subName,
                    line = skill.name, passive = info.isPassive or nil }
            end
        end
    end
    -- GUID, not name-realm: see Store.lua in Quartermaster
    ns.store("spellbook")[UnitGUID("player")] = { name = UnitName("player"),
        class = select(2, UnitClass("player")), level = UnitLevel("player"),
        date = date("%Y-%m-%d %H:%M"), spells = spells }
end

ns.add("spellbook", function()
    dumpSpellbook()
    if spellbook.started then return end
    spellbook.started = true
    local frame, queued = CreateFrame("Frame"), false
    frame:RegisterEvent("SPELLS_CHANGED")
    frame:SetScript("OnEvent", function()
        if queued then return end -- it fires in bursts
        queued = true
        C_Timer.After(2, function()
            queued = false
            -- outside ns.add's pcall: an error here still reaches the handler
            local ok, err = pcall(dumpSpellbook)
            if not ok then geterrorhandler()(err) end
        end)
    end)
end)

-- Taint log on while ConsolePort's combat taint and the LFG search block
-- are open: the CVar is not kept in Config.wtf, so a session started without
-- it logs nothing. Probe is the one place that sets it, at the level named
-- here; set nothing by hand. Level 2 also names the tainted values, not only
-- the blocked action. The log is Logs/taint.log. The client buffers it and
-- writes on exit (tested 24 Nov: a block was missing until the client
-- closed); each session's first entry starts the file anew, and level 2
-- writes entries at login, so a /reload loses the session before. Read it
-- after quitting, before the next start. In Retail it stays off (0): nothing
-- there needs it, and level 2 wrote 25,000 lines a minute.
local TAINT_LOG_LEVEL = ns.isRetail and "0" or "2"
ns.add("taintlog", function(log)
    if GetCVar("taintLog") ~= TAINT_LOG_LEVEL then SetCVar("taintLog", TAINT_LOG_LEVEL) end
    local store = ns.store("taintlog")
    store.value = GetCVar("taintLog")
    store.checked = date("%Y-%m-%d %H:%M:%S")
    log("taintLog", store.value)
end, { retail = true })

-- What lies on every action slot, per character, kept across runs: the data
-- for default action bar layouts (global, per class, per level range). Read
-- again at logout, so the file holds the bars as I left them. ConsolePort's
-- combos point to these same slots; which combo is which slot comes from its
-- own SavedVariables.
local actionbarsStarted = false
ns.add("actionbars", function()
    local spellName = C_Spell and C_Spell.GetSpellName or function(id) return (GetSpellInfo(id)) end
    local itemName = C_Item and C_Item.GetItemNameByID or function(id) return (GetItemInfo(id)) end
    local hasAction = C_ActionBar and C_ActionBar.HasAction or HasAction
    local function snapshot()
        local slots = {}
        for slot = 1, 200 do
            if hasAction(slot) then
                local kind, id, subType = GetActionInfo(slot)
                local name
                if kind == "spell" then name = spellName(id)
                elseif kind == "item" then name = itemName(id)
                elseif kind == "macro" then name = GetMacroInfo(id)
                end
                slots[slot] = string.format("%s:%s:%s:%s", tostring(kind), tostring(id), tostring(subType), tostring(name))
            end
        end
        local _, class = UnitClass("player")
        local _, race = UnitRace("player")
        -- GUID, not name-realm: see Store.lua in Quartermaster
        ns.store("actionbars")[UnitGUID("player")] = {
            name = UnitName("player"), realm = GetRealmName(),
            class = class, race = race, level = UnitLevel("player"),
            project = WOW_PROJECT_ID, time = date("%Y-%m-%d %H:%M"), slots = slots,
        }
    end
    snapshot()
    if actionbarsStarted then return end
    actionbarsStarted = true
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGOUT")
    frame:SetScript("OnEvent", snapshot)
end)

-- Weather for Reflex (volume by weather, WoW Addons note). Forever has
-- C_Weather.GetCurrentWeather and WEATHER_CHANGED; what either carries is
-- unknown. Measured silently while playing:
--   * seen: "<event args> | <GetCurrentWeather returns>" -> count, so each
--     distinct weather shows once with how often it came.
--   * recent: the newest 60 changes with zone and subzone, to match a value
--     to what was on screen (rain, snow, sandstorm).
-- Also read at login, as "login", to see the value before any change.
local weather = { started = false }

local function startWeather()
    local store = ns.store("weather")
    store.seen = type(store.seen) == "table" and store.seen or {}
    for key in pairs(store.seen) do
        if key:find("table: 0x", 1, true) then store.seen, store.recent = {}, nil; break end
    end
    local function pack(...) return { n = select("#", ...), ... } end
    local function show(t)
        local parts = {}
        -- dump, not tostring: GetCurrentWeather returns a table, and its
        -- address said nothing (the first 131 "kinds" were all addresses)
        for i = 1, t.n do parts[i] = dump(t[i]) end
        return table.concat(parts, ", ")
    end
    local function record(source, ...)
        local args = show(pack(...))
        local now
        if C_Weather and C_Weather.GetCurrentWeather then
            local result = pack(pcall(C_Weather.GetCurrentWeather))
            now = result[1] and show(pack(select(2, unpack(result, 1, result.n))))
                or "error " .. tostring(result[2])
        else
            now = "no C_Weather"
        end
        local key = string.format("%s(%s) | %s", source, args, now)
        store.seen[key] = (store.seen[key] or 0) + 1
        ns.remember(store, 60, key, GetZoneText(), GetSubZoneText())
    end
    record("login")
    local frame = CreateFrame("Frame")
    -- RegisterEvent errors on an event the client doesn't know
    if pcall(frame.RegisterEvent, frame, "WEATHER_CHANGED") then
        frame:SetScript("OnEvent", function(_, _, ...) record("WEATHER_CHANGED", ...) end)
    else
        ns.remember(store, 60, "no WEATHER_CHANGED")
    end
end

ns.add("weather", function()
    if not weather.started then
        weather.started = true
        startWeather()
    end
end)

-- Performance: what each loaded addon costs, from Blizzard's own addon
-- profiler (C_AddOnProfiler; calls and metric names are in Forever's
-- function lists, but not yet seen answering in game, so every call is
-- guarded and status says what the client offers). Written at logout and /reload, the newest
-- PERF_KEEP sessions in BoProbeDB.results.perf.sessions; status says once
-- per login whether the profiler answers at all. Times are milliseconds per
-- frame as the profiler reports them; counts are frames over the threshold.
local PERF_KEEP = 10
local PERF_METRICS = {
    "SessionAverageTime", "RecentAverageTime", "EncounterAverageTime", "PeakTime",
    "CountTimeOver5Ms", "CountTimeOver50Ms", "CountTimeOver100Ms",
}
local perfStarted = false

local function perfMetric(get, metric, ...)
    local id = Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric[metric]
    if id == nil then return nil end
    local ok, value = pcall(get, id, ...)
    return ok and value or nil
end

local function perfSnapshot()
    local store = ns.store("perf")
    local profiler = C_AddOnProfiler
    local overall = {}
    local addons = {}
    if profiler and profiler.GetOverallMetric and profiler.GetAddOnMetric then
        for _, metric in ipairs(PERF_METRICS) do
            overall[metric] = perfMetric(function(id) return profiler.GetOverallMetric(id) end, metric)
        end
        for i = 1, C_AddOns.GetNumAddOns() do
            local name = C_AddOns.GetAddOnInfo(i)
            if name and C_AddOns.IsAddOnLoaded(i) then
                local entry = {}
                for _, metric in ipairs(PERF_METRICS) do
                    entry[metric] = perfMetric(function(id) return profiler.GetAddOnMetric(name, id) end, metric)
                end
                addons[name] = entry
            end
        end
    end
    store.sessions = type(store.sessions) == "table" and store.sessions or {}
    table.insert(store.sessions, {
        time = date("%Y-%m-%d %H:%M"), character = UnitName("player"), zone = GetZoneText(),
        overall = overall, addons = addons,
    })
    while #store.sessions > PERF_KEEP do table.remove(store.sessions, 1) end
end

ns.add("perf", function()
    if perfStarted then return end
    perfStarted = true
    local profiler = C_AddOnProfiler
    local enabled = profiler and profiler.IsEnabled and select(2, pcall(profiler.IsEnabled))
    ns.store("perf").status = string.format("%s: C_AddOnProfiler %s, IsEnabled %s, metric enum %s",
        date("%Y-%m-%d %H:%M"), profiler and "present" or "missing", tostring(enabled),
        Enum.AddOnProfilerMetric and "present" or "missing")
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGOUT")
    frame:SetScript("OnEvent", perfSnapshot)
end, { retail = true })

-- Watch: logs what Bo would otherwise have to observe by hand, per topic,
-- the newest WATCH_MAX lines each (BoProbeDB.results.watch.<topic>.recent).
-- Read from outside, so the watched addons stay untouched. Switch a topic
-- off here once its question is answered.
local WATCH = {
    lfg = true,      -- blocked LFG searches and the input right before
}
local WATCH_MAX = 200

local watching = false
ns.add("watch", function()
    if watching then return end -- a rerun (menu entry): one watcher is enough
    watching = true
    local store = ns.store("watch")
    local function topic(name)
        store[name] = type(store[name]) == "table" and store[name] or {}
        return function(...) ns.remember(store[name], WATCH_MAX, ...) end
    end
    local handlers = {}
    local frame = CreateFrame("Frame")
    local function on(event, fn, unit)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], fn)
        -- an event this client lacks must not stop the other topics
        local ok = pcall(function()
            if unit then frame:RegisterUnitEvent(event, unit) else frame:RegisterEvent(event) end
        end)
        if not ok then ns.remember(store, WATCH_MAX, "no such event", event) end
    end
    frame:SetScript("OnEvent", function(_, event, ...)
        for _, fn in ipairs(handlers[event]) do fn(event, ...) end
    end)

    if WATCH.lfg then
        local log = topic("lfg")
        local function rallyOpen() return BoRallyFrame and BoRallyFrame:IsShown() end
        on("ADDON_ACTION_BLOCKED", function(event, addon, func) log(event, addon, func) end)
        on("LFG_LIST_SEARCH_RESULTS_RECEIVED", function(event) log(event) end)
        on("LFG_LIST_SEARCH_FAILED", function(event, reason) log(event, reason) end)
        -- The input right before a search: mouse or gamepad, only while
        -- Rally is open, so the log stays small.
        on("GLOBAL_MOUSE_DOWN", function(event, button)
            if rallyOpen() and BoRallyFrame:IsMouseOver() then log("mouse", button) end
        end)
        on("GAME_PAD_BUTTON_DOWN", function(event, button)
            if rallyOpen() then log("gamepad", button) end
        end)
    end
end)

-- Hitches: every frame that takes longer than HITCH_MS, with the addons
-- that spent more than HITCH_ADDON_MS in it (the profiler's LastTime), what
-- was open and the bag events just before. The session averages in `perf`
-- hide a single 800 ms frame; this names it. One profiler call per frame;
-- the per-addon loop runs only on a hitch. The first HITCH_GRACE seconds
-- after login are loading and skipped. Newest HITCH_MAX lines in
-- BoProbeDB.results.hitch.recent, counts per addon in .byAddon.
local HITCH_MS = 100
local HITCH_ADDON_MS = 5
local HITCH_GRACE = 30
local HITCH_MAX = 300
-- Windows worth naming when a hitch happens; missing ones are skipped.
local HITCH_WINDOWS = {
    "SettingsPanel", "ContainerFrameCombinedBags", "ContainerFrame1", "BankFrame",
    "Baganator_SingleViewBackpackViewFrame", "Baganator_CategoryViewBackpackViewFrame",
    "ProfessionsFrame", "MerchantFrame", "AuctionHouseFrame", "WorldMapFrame",
    "CollectionsJournal", "EncounterJournal", "ChatConfigFrame", "PlayerSpellsFrame",
}
local HITCH_EVENTS = { "BAG_UPDATE", "BAG_UPDATE_DELAYED", "LOOT_OPENED", "MERCHANT_SHOW" }

local hitchStarted = false
ns.add("hitch", function()
    if hitchStarted then return end
    hitchStarted = true
    local store = ns.store("hitch")
    store.byAddon = type(store.byAddon) == "table" and store.byAddon or {}
    local profiler = C_AddOnProfiler
    local lastId = Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric.LastTime
    if not (profiler and profiler.GetOverallMetric and lastId) then
        store.status = date("%Y-%m-%d %H:%M") .. ": no profiler, hitch off"
        return
    end
    store.status = date("%Y-%m-%d %H:%M") .. ": watching frames over " .. HITCH_MS .. " ms"

    local recentEvents = {}
    local frame = CreateFrame("Frame")
    for _, event in ipairs(HITCH_EVENTS) do pcall(frame.RegisterEvent, frame, event) end
    frame:SetScript("OnEvent", function(_, event) recentEvents[event] = GetTime() end)

    local started = GetTime()
    frame:SetScript("OnUpdate", function(_, elapsed)
        local ms = elapsed * 1000
        if ms < HITCH_MS or GetTime() - started < HITCH_GRACE then return end
        local ok, addonsMs = pcall(profiler.GetOverallMetric, lastId)
        local culprits = {}
        for i = 1, C_AddOns.GetNumAddOns() do
            local name = C_AddOns.GetAddOnInfo(i)
            if name and C_AddOns.IsAddOnLoaded(i) then
                local okA, t = pcall(profiler.GetAddOnMetric, name, lastId)
                if okA and type(t) == "number" and t >= HITCH_ADDON_MS then
                    culprits[#culprits + 1] = { name = name, t = t }
                    store.byAddon[name] = (store.byAddon[name] or 0) + 1
                end
            end
        end
        table.sort(culprits, function(a, b) return a.t > b.t end)
        local parts = {}
        for _, c in ipairs(culprits) do parts[#parts + 1] = string.format("%s %.0f", c.name, c.t) end
        local open = {}
        for _, name in ipairs(HITCH_WINDOWS) do
            local w = _G[name]
            if w and w.IsShown and w:IsShown() then open[#open + 1] = name end
        end
        local events = {}
        local now = GetTime()
        for event, at in pairs(recentEvents) do
            if now - at < 1 then events[#events + 1] = event end
        end
        table.sort(events)
        ns.remember(store, HITCH_MAX, string.format("frame %.0f ms, addons %s ms", ms,
                ok and type(addonsMs) == "number" and string.format("%.0f", addonsMs) or "?"),
            "| " .. (#parts > 0 and table.concat(parts, ", ") or "no addon over " .. HITCH_ADDON_MS .. " ms"),
            "| open " .. (#open > 0 and table.concat(open, " ") or "-"),
            "| events " .. (#events > 0 and table.concat(events, " ") or "-"),
            InCombatLockdown() and "| combat" or "")
    end)
end, { retail = true })

-- Voice and text to speech: why the Voice chat tab stays and the TTS panel
-- throws errors in Retail. The settings it depends on, once per login.
ns.add("voice", function()
    local function cvar(name)
        local ok, v = pcall(GetCVar, name)
        return ok and tostring(v) or "?"
    end
    local function call(fn)
        if not fn then return "missing" end
        local ok, v = pcall(fn)
        return ok and tostring(v) or "error"
    end
    local vc = C_VoiceChat or {}
    ns.store("voice").state = string.format(
        "%s: textToSpeech %s, remoteTextToSpeech %s, speechToText %s, IsSpeakForMeActive %s, IsTranscribing %s",
        date("%Y-%m-%d %H:%M"), cvar("textToSpeech"), cvar("remoteTextToSpeech"), cvar("speechToText"),
        call(vc.IsSpeakForMeActive), call(vc.IsTranscribing))
end, { retail = true })
