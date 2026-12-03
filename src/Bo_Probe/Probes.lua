-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login; log(...) writes one line into BoProbeDB. Only probes
-- that still answer an open question stay here; a finished one is deleted
-- (git keeps it). A probe that is heavy or rarely needed runs only on its
-- menu entry (ns.menu; run.trigger is the probe's name). Whatever Bo presses by hand
-- (menu entries, probe windows) also prints a short line to chat, so Bo
-- sees that something happened. A probe window closes on
-- Escape (UISpecialFrames).
-- New probes are appended at the end of this file: their menu entries go in
-- at the front of the Bo's stuff menu, so the newest probe shows first.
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
ns.menu("record", "record", "Interface\\Icons\\INV_Misc_PocketWatch_01")   -- a timed measurement (Blizzard_TimeManager.xml:56)

-- Calls fn guarded: an API this client lacks, or one that errors, is a
-- result too (a string), not a failed probe. Used by the probes below.
local function try(fn, ...)
    if type(fn) ~= "function" then return "no such function" end
    local ok, a, b = pcall(fn, ...)
    if not ok then return "ERROR " .. tostring(a) end
    return a, b
end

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

-- Gamepad check: after switching between macOS apps the gamepad can stay connected
-- in macOS and in WoW (IsEnabled) while WoW takes no input from it. This asks
-- which layer drops it: the device state the client reads (raw, mapped), the
-- frames that would take gamepad buttons or keep keyboard focus, or the CVar.
-- Runs only from "Probe: gamepad check"; newest PAD_KEEP checks in
-- BoProbeDB.results.padcheck.checks, so a good check and a bad one sit side
-- by side. Run it while the gamepad is dead, and press buttons when chat says so.
local PAD_KEEP = 5
local PAD_SECONDS, PAD_INTERVAL = 3, 0.1
local PAD_CVARS = { "GamePadEnable", "GamePadBackend", "GamePadSingleActiveID", "GamePadOverlapMouseMs",
    "GamePadStickAxisButtons", "GamePadCursorOnLogin", "GamePadCursorAutoEnable", "GamePadTouchCursorEnable" }
local PAD_MAX_FRAMES = 100

-- A state table as { "path" = "value" }, numbers rounded so stick noise
-- below 0.01 doesn't count as a change.
local function flatten(value, path, out, depth)
    out = out or {}
    if type(value) == "table" and depth < 4 then
        for k, v in pairs(value) do flatten(v, path .. "." .. tostring(k), out, depth + 1) end
    elseif type(value) == "number" then
        out[path] = string.format("%.2f", value)
    else
        local ok, text = pcall(tostring, value)
        out[path] = ok and text or "?"
    end
    return out
end

-- Appends to changes every path whose value differs from last; returns how many.
local function diffState(last, current, changes, at)
    local count = 0
    for path, value in pairs(current) do
        if last[path] ~= value then
            count = count + 1
            if #changes < 200 then changes[#changes + 1] = string.format("%.1fs %s %s->%s", at, path, tostring(last[path]), value) end
        end
    end
    return count
end

local function chainOf(frame)
    local names = {}
    local f = frame
    for _ = 1, 6 do
        if not f then break end
        local ok, name = pcall(f.GetName, f)
        names[#names + 1] = (ok and name) or ("<" .. tostring(select(2, pcall(f.GetObjectType, f))) .. ">")
        local okParent, parent = pcall(f.GetParent, f)
        f = okParent and parent or nil
    end
    return table.concat(names, " < ")
end

local function padFrames()
    local found, total = {}, 0
    local frame = EnumerateFrames()
    while frame do
        local ok, enabled = pcall(frame.IsGamePadButtonEnabled, frame)
        if ok and enabled and frame:IsShown() then
            total = total + 1
            if #found < PAD_MAX_FRAMES then
                found[#found + 1] = {
                    frame = chainOf(frame),
                    visible = frame:IsVisible(),
                    alpha = frame:GetEffectiveAlpha(),
                    propagatesKeyboard = select(2, pcall(frame.GetPropagateKeyboardInput, frame)),
                }
            end
        end
        frame = EnumerateFrames(frame)
    end
    return found, total
end

local function padDevices()
    local gp = C_GamePad or {}
    return {
        isEnabled = try(gp.IsEnabled),
        activeDevice = try(gp.GetActiveDeviceID),
        combinedDevice = try(gp.GetCombinedDeviceID),
        allDevices = try(function() return table.concat(gp.GetAllDeviceIDs(), ",") end),
    }
end

ns.add("padcheck", function(log, run)
    if run.trigger ~= "padcheck" then return end
    local gp = C_GamePad or {}
    local check = { time = date("%Y-%m-%d %H:%M:%S"), build = ns.buildString(), cvars = {}, rawChanges = {}, mappedChanges = {} }
    check.before = padDevices()
    for _, name in ipairs(PAD_CVARS) do check.cvars[name] = try(GetCVar, name) end
    check.inCombat = InCombatLockdown() and true or false
    local store = ns.store("padcheck")
    store.checks = type(store.checks) == "table" and store.checks or {}
    table.insert(store.checks, check)
    while #store.checks > PAD_KEEP do table.remove(store.checks, 1) end

    local devices = {}
    for _, id in ipairs({ check.before.activeDevice, check.before.combinedDevice }) do
        if type(id) == "number" then devices[id] = true end
    end
    local last = { raw = {}, mapped = {} }
    local rawCount, mappedCount, samples = 0, 0, 0
    print("|cff88ccffProbe|r: gamepad check: press gamepad buttons and move the sticks now (3 seconds)")

    local function finish()
        check.samples, check.rawChangeCount, check.mappedChangeCount = samples, rawCount, mappedCount
        check.frames, check.frameCount = padFrames()
        check.keyboardFocus = try(function()
            local focus = GetCurrentKeyBoardFocus()
            return focus and chainOf(focus) or "none"
        end)
        if check.inCombat or InCombatLockdown() then
            check.toggled = "skipped: in combat"
            print("|cff88ccffProbe|r: gamepad check: in combat, CVar not toggled")
        else
            try(SetCVar, "GamePadEnable", "0")
            try(SetCVar, "GamePadEnable", "1")
            check.after = padDevices()
            check.toggled = "GamePadEnable 0 then 1"
            print("|cff88ccffProbe|r: gamepad toggled - does the gamepad work now?")
        end
        print(string.format("|cff88ccffProbe|r: gamepad check: raw changed %s, mapped changed %s (%d samples); Reload to save",
            rawCount > 0 and "yes" or "no", mappedCount > 0 and "yes" or "no", samples))
    end

    local ticks = math.floor(PAD_SECONDS / PAD_INTERVAL + 0.5)
    local ticker
    ticker = C_Timer.NewTicker(PAD_INTERVAL, function()
        samples = samples + 1
        local at = samples * PAD_INTERVAL
        for id in pairs(devices) do
            local raw = try(gp.GetDeviceRawState, id)
            local mapped = try(gp.GetDeviceMappedState, id)
            if type(raw) == "table" then
                local flat = flatten(raw, "raw" .. id, {}, 0)
                -- the first sample is the starting state, not a change
                if samples > 1 then rawCount = rawCount + diffState(last.raw, flat, check.rawChanges, at) end
                for k, v in pairs(flat) do last.raw[k] = v end
            elseif samples == 1 then
                check.rawChanges[#check.rawChanges + 1] = "raw" .. id .. " answers " .. tostring(raw)
            end
            if type(mapped) == "table" then
                local flat = flatten(mapped, "mapped" .. id, {}, 0)
                if samples > 1 then mappedCount = mappedCount + diffState(last.mapped, flat, check.mappedChanges, at) end
                for k, v in pairs(flat) do last.mapped[k] = v end
            elseif samples == 1 then
                check.mappedChanges[#check.mappedChanges + 1] = "mapped" .. id .. " answers " .. tostring(mapped)
            end
        end
        if samples >= ticks then
            ticker:Cancel()
            local ok, err = pcall(finish)
            if not ok then geterrorhandler()(err) end
        end
    end, ticks)
    log("started", "devices", check.before.activeDevice, check.before.combinedDevice)
end)
ns.menu("padcheck", "gamepad check", "Interface\\Icons\\INV_Misc_Gear_01")

-- Gamepads: can the client keep a layout per controller? WoW stores bindings
-- as abstract buttons (PAD1, ...); C_GamePad configs (vendorID/productID ->
-- rawButtonMappings) may remap one device's raw buttons onto them. The window
-- is a six-step wizard with the instruction in large type at the top: the
-- snapshot (devices, raw and mapped state, configs, CVars), the buttons that
-- are down right now (raw index and mapped binding), "Swap two buttons"
-- (a config that swaps two raw buttons) and "Undo" (deletes it again). Only
-- out of combat. Only reads and the config calls; no binding and no CVar is
-- written.
-- That a mapped state's buttons are keyed by the same index
-- ButtonIndexToBinding takes (0-based, like the raw buttons) is unverified:
-- the live view logs both numbers so the first run shows it.
local PAD_POLL = 0.05
local PAD_PRESS_KEEP = 300
local PAD_CVAR_NAMES = { "GamePadEnable", "GamePadSingleActiveID", "GamePadBackend" }
local PAD_PREFIX = "|cff88ccffProbe|r: gamepads: "

local function padLine(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    return table.concat(parts, " ")
end

local function padCall(log, label, fn, ...)
    if type(fn) ~= "function" then log(label, "missing"); return false end
    local results = pack(pcall(fn, ...))
    if not results[1] then log(label, "ERROR", results[2]); return false, results[2] end
    return true, unpack(results, 2, results.n)
end

-- The config calls: every result is logged verbatim, errors too (a blocked
-- or tainted call raises, or fires ADDON_ACTION_BLOCKED/FORBIDDEN).
local function loggedCall(log, label, fn, ...)
    if type(fn) ~= "function" then log(label, "missing"); return false, "missing" end
    local results = pack(pcall(fn, ...))
    if not results[1] then log(label, "ERROR", results[2]); return false, results[2] end
    local out = {}
    for i = 2, results.n do out[#out + 1] = dump(results[i]) end
    log(label, "returned", #out == 0 and "(no results)" or table.concat(out, "  "))
    return true
end

-- A copy that can be stored: plain values only, depth-limited.
local function plainCopy(value, depth)
    if type(value) ~= "table" then
        if type(value) == "number" or type(value) == "string" or type(value) == "boolean" then return value end
        return value ~= nil and tostring(value) or nil
    end
    if (depth or 0) >= DUMP_DEPTH then return "{...}" end
    local copy = {}
    for k, v in pairs(value) do copy[k] = plainCopy(v, (depth or 0) + 1) end
    return copy
end

local function sortedDown(buttons)
    local down = {}
    for k, v in pairs(type(buttons) == "table" and buttons or {}) do
        if v == true then down[#down + 1] = k end
    end
    table.sort(down, function(a, b) return tostring(a) < tostring(b) end)
    return down
end

local function bindingOf(key)
    if type(key) ~= "number" then return tostring(key) end
    local ok, binding = pcall(C_GamePad.ButtonIndexToBinding, key)
    return ok and binding or "?"
end

local function deviceIDs()
    local gp = C_GamePad
    local ids, seen = {}, {}
    local function add(id) if type(id) == "number" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    local ok, all = pcall(gp.GetAllDeviceIDs)
    for _, id in ipairs(ok and type(all) == "table" and all or {}) do add(id) end
    local okCombined, combined = pcall(gp.GetCombinedDeviceID)
    if okCombined then add(combined) end
    return ids
end

local function padSnapshot(log, store)
    local gp = C_GamePad
    local snap = { time = date("%Y-%m-%d %H:%M:%S"), build = ns.buildString(), devices = {}, configs = {}, cvars = {}, summary = {} }
    local function say(...) snap.summary[#snap.summary + 1] = padLine(...) end
    local _, enabled = padCall(log, "IsEnabled", gp.IsEnabled)
    local _, active = padCall(log, "GetActiveDeviceID", gp.GetActiveDeviceID)
    local _, combined = padCall(log, "GetCombinedDeviceID", gp.GetCombinedDeviceID)
    local _, all = padCall(log, "GetAllDeviceIDs", gp.GetAllDeviceIDs)
    snap.enabled, snap.active, snap.combined, snap.all = enabled, active, combined, plainCopy(all)
    say("enabled", enabled, "active", active, "combined", combined, "devices", dump(all))
    for _, id in ipairs(deviceIDs()) do
        local _, raw = padCall(log, "GetDeviceRawState " .. id, gp.GetDeviceRawState, id)
        local _, mapped = padCall(log, "GetDeviceMappedState " .. id, gp.GetDeviceMappedState, id)
        local d = { id = id }
        if type(raw) == "table" then
            d.raw = { name = raw.name, vendorID = raw.vendorID, productID = raw.productID,
                rawButtonCount = raw.rawButtonCount, rawAxisCount = raw.rawAxisCount }
        end
        if type(mapped) == "table" then
            d.mapped = { name = mapped.name, labelStyle = mapped.labelStyle, buttonCount = mapped.buttonCount,
                axisCount = mapped.axisCount, stickCount = mapped.stickCount }
        end
        snap.devices[#snap.devices + 1] = d
        log("device " .. id, dump(d))
        say("device", id, d.raw and d.raw.name, d.raw and ("vendor " .. tostring(d.raw.vendorID) .. " product " .. tostring(d.raw.productID)),
            d.raw and ("raw " .. tostring(d.raw.rawButtonCount) .. " buttons " .. tostring(d.raw.rawAxisCount) .. " axes"),
            d.mapped and ("mapped " .. tostring(d.mapped.buttonCount) .. " buttons, labels " .. tostring(d.mapped.labelStyle)))
    end
    local _, ids = padCall(log, "GetAllConfigIDs", gp.GetAllConfigIDs)
    for i, id in ipairs(type(ids) == "table" and ids or {}) do
        local ok, config = padCall(log, "GetConfig " .. i, gp.GetConfig, id)
        if ok then
            snap.configs[#snap.configs + 1] = plainCopy(config)
            log("config " .. i, dump(config))
            say("config", dump(id), config and ("name " .. tostring(config.name) .. ", " .. #(config.rawButtonMappings or {}) .. " raw button mappings") or "nil")
        end
    end
    if not (type(ids) == "table" and #ids > 0) then say("no configs") end
    for _, name in ipairs(PAD_CVAR_NAMES) do
        local ok, value = pcall(GetCVar, name)
        snap.cvars[name] = ok and value or ("ERROR " .. tostring(value))
        log("CVar " .. name, snap.cvars[name])
    end
    say("CVars", dump(snap.cvars))
    store.snapshot = snap
    return snap
end

-- The config swapping two raw buttons of the active device, or nil and why.
-- Axes and sticks stay empty: if the device loses its sticks while this is
-- set, that is a finding too, and "Undo remap" brings them back.
-- `key` is "vendorID/productID": device IDs change between sessions and the
-- combined device has none, so the seen presses are kept per product.
local function padKey(raw) return raw.vendorID .. "/" .. raw.productID end

local FACE_BUTTONS = { PAD1 = true, PAD2 = true, PAD3 = true, PAD4 = true, PAD5 = true, PAD6 = true }
local function isFaceButton(binding) return FACE_BUTTONS[binding] == true end

-- The test config: every raw button seen with its observed binding (so the
-- others keep working if a config replaces the device's default mapping),
-- two of them swapped: the two lowest face buttons (PAD1..PAD6) when known,
-- else the two lowest raw indices. Returns config, text, a, b or nil, why.
local function remapConfig(configID, store, key, id)
    local seen = type(store.seen) == "table" and type(store.seen[key]) == "table" and store.seen[key] or {}
    local mappings, indices, faces = {}, {}, {}
    for raw, binding in pairs(seen) do
        local index = tonumber(raw)
        if index then
            indices[#indices + 1] = index
            mappings[index] = binding
            if isFaceButton(binding) then faces[#faces + 1] = index end
        end
    end
    table.sort(indices); table.sort(faces)
    local a, b
    if #faces >= 2 then
        a, b = faces[1], faces[2]
    elseif #indices >= 2 then
        a, b = indices[1], indices[2]
    else
        local _, state = pcall(C_GamePad.GetDeviceRawState, id)
        local keys = {}
        for k in pairs(type(state) == "table" and state.rawButtons or {}) do keys[#keys + 1] = tonumber(k) end
        table.sort(keys)
        if #keys < 2 then return nil, "fewer than two raw buttons known" end
        a, b = keys[1], keys[2]
        mappings[a], mappings[b] = mappings[a] or "PAD1", mappings[b] or "PAD2"
        indices = { a, b }
    end
    local bindA, bindB = mappings[a] or "PAD1", mappings[b] or "PAD2"
    mappings[a], mappings[b] = bindB, bindA
    local list = {}
    for _, index in ipairs(indices) do list[#list + 1] = { rawIndex = index, button = mappings[index] } end
    return {
        name = "Bo_Probe remap test",
        comment = "swaps raw " .. a .. " and " .. b .. "; delete with Probe: gamepads / Undo remap",
        configID = configID,
        rawButtonMappings = list,
        rawAxisMappings = {}, axisConfigs = {}, stickConfigs = {},
    }, string.format("raw %d %s -> %s, raw %d %s -> %s", a, bindA, bindB, b, bindB, bindA), a, b
end

ns.add("gamepads", function(log, run)
    if run.trigger ~= "gamepads" then return end
    local gp = C_GamePad
    local store = ns.store("gamepads")
    store.seen = type(store.seen) == "table" and store.seen or {}
    -- entries keyed by device ID (an earlier version) mix products
    for k in pairs(store.seen) do if type(k) ~= "string" then store.seen[k] = nil end end
    local result = "" -- what the last button press did, shown in the wizard
    local function say(text) result = text; print(PAD_PREFIX .. text) end
    if type(gp) ~= "table" then log("C_GamePad", "missing"); say("this client has no C_GamePad"); return end

    local snap = padSnapshot(log, store)
    local frame = _G.BoProbeGamepadsFrame
    if frame == nil then
        frame = CreateFrame("Frame", "BoProbeGamepadsFrame", UIParent, "BasicFrameTemplateWithInset")
        frame:SetSize(760, 640)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:EnableMouse(true)
        frame:SetMovable(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        if frame.TitleText then frame.TitleText:SetText("Probe: gamepads") end
        tinsert(UISpecialFrames, "BoProbeGamepadsFrame")
        -- fixed at the top: the step and its instruction, never scrolling
        frame.count = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        frame.count:SetPoint("TOPLEFT", 16, -34)
        frame.instruction = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        frame.instruction:SetPoint("TOPLEFT", frame.count, "BOTTOMLEFT", 0, -8)
        frame.instruction:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
        frame.instruction:SetHeight(76)
        frame.instruction:SetJustifyH("LEFT")
        frame.instruction:SetJustifyV("TOP")
        -- below it: the live area
        frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.text:SetPoint("TOPLEFT", frame.instruction, "BOTTOMLEFT", 0, -10)
        frame.text:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 84)
        frame.text:SetJustifyH("LEFT")
        frame.text:SetJustifyV("TOP")
        frame.back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.back:SetSize(110, 28)
        frame.back:SetPoint("BOTTOMLEFT", 16, 14)
        frame.back:SetText("Back")
        frame.next = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.next:SetSize(110, 28)
        frame.next:SetPoint("BOTTOMRIGHT", -16, 14)
        frame.next:SetText("Next")
        -- the two action buttons share a spot above Back/Next; one step each
        frame.test = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.test:SetSize(220, 32)
        frame.test:SetPoint("BOTTOM", 0, 48)
        frame.test:SetText("Swap two buttons")
        frame.undo = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        frame.undo:SetSize(220, 32)
        frame.undo:SetPoint("BOTTOM", 0, 48)
        frame.undo:SetText("Undo")
    end
    frame.snap, frame.log, frame.store = snap, log, store

    local presses = 0
    local previous = {} -- "id:raw:N" / "id:mapped:K" -> true while down
    local lastShown
    local step = 1
    local STEPS = {
        "Connect the Joy-Con (and the Xbox gamepad if you like). The list below shows what the game sees.",
        "Press every Joy-Con button once, the shoulders and SL/SR too. Each press adds a line below.",
        "Hold the Joy-Con the way you play. Push the stick fully up, then right, then down, then left, a second each.",
        "Press any Joy-Con button: the swap targets the controller you pressed last. Then press 'Swap two buttons'.",
        "Press the two swapped buttons: does each now do the other's action? If the stick stops working, that's expected: Undo restores it.",
        "Press 'Undo' to put everything back.",
        "Done. Close with Escape; /reload saves the results.",
    }
    local S_STICK, S_SWAP, S_CHECK, S_UNDO = 3, 4, 5, 6
    local lastDown = {}
    local stickView = { "Press a Joy-Con button first, then push the stick." }
    local undoneHere = false
    -- the controller of the most recent raw press that has a vendorID; the
    -- active device is no good (it can be the combined one, without a raw state)
    local target
    local function pairLine()
        if not target then return "No target yet: press a Joy-Con button." end
        local config, what = remapConfig({}, store, target.key, target.id)
        return "Target: " .. target.name .. " (" .. target.key .. ")\n"
            .. (config and ("Will swap: " .. what) or ("Cannot swap yet: " .. tostring(what)))
    end
    local function stepText(n)
        if n == S_UNDO and type(store.remap) == "table" and not undoneHere then
            return string.format("A remap is set on %s. Press 'Undo' with the mouse to put everything back.",
                tostring(store.remap.name or (store.remap.vendorID .. "/" .. store.remap.productID)))
        end
        return STEPS[n]
    end
    local function rebuild(downLines)
        if downLines then lastDown = downLines end
        local lines = {}
        local function recent(n)
            local list = store.recent or {}
            for i = math.max(1, #list - n + 1), #list do lines[#lines + 1] = list[i] end
        end
        if step == 1 then
            for _, l in ipairs(snap.summary) do lines[#lines + 1] = l end
        elseif step == 2 then
            lines[#lines + 1] = "Down now:"
            for _, l in ipairs(lastDown) do lines[#lines + 1] = l end
            lines[#lines + 1] = ""
            lines[#lines + 1] = "Presses (newest last):"
            recent(18)
        elseif step == S_STICK then
            for _, l in ipairs(stickView) do lines[#lines + 1] = l end
        else
            if step == S_SWAP then lines[#lines + 1] = pairLine() end
            if step == S_CHECK and type(store.remap) == "table" then
                lines[#lines + 1] = "Swapped: " .. tostring(store.remap.what)
                lines[#lines + 1] = "Read back from the client now: " .. tostring(store.remap.readback)
            end
            if result ~= "" and step >= S_SWAP then lines[#lines + 1] = "Result: " .. result end
            lines[#lines + 1] = ""
            lines[#lines + 1] = "Down now:"
            for _, l in ipairs(lastDown) do lines[#lines + 1] = l end
            lines[#lines + 1] = ""
            lines[#lines + 1] = "Presses (newest last):"
            recent(8)
        end
        local text = table.concat(lines, "\n")
        local label = string.format("Step %d of %d", step, #STEPS)
        if frame.count:GetText() ~= label then frame.count:SetText(label) end
        frame.instruction:SetText(stepText(step))
        if text ~= lastShown then lastShown = text; frame.text:SetText(text) end
        local font = step == S_STICK and "GameFontHighlightLarge" or "GameFontHighlight"
        if frame.textFont ~= font then frame.textFont = font; frame.text:SetFontObject(_G[font] or font) end
        frame.test:SetShown(step == S_SWAP)
        frame.undo:SetShown(step == S_UNDO)
        if step == 1 then frame.back:Disable() else frame.back:Enable() end
        if step == #STEPS then frame.next:Disable() else frame.next:Enable() end
    end
    local function showStep(n)
        step = math.max(1, math.min(#STEPS, n))
        lastShown = nil
        rebuild()
    end
    frame.back:SetScript("OnClick", function() showStep(step - 1) end)
    frame.next:SetScript("OnClick", function() showStep(step + 1) end)

    -- Step 3, read only: the raw axes, the mapped axes and the sticks of the
    -- controller pressed last. A line is logged when a value moved more than
    -- 0.5 from the last logged one, so a push is one line, not one per tick.
    local axisRef = {} -- "raw:N" / "axis:K" / "stick:S" -> the last logged value(s)
    local function number(v) return type(v) == "number" and v or 0 end
    local function stickPoll()
        if not target then stickView = { "Press a Joy-Con button first, then push the stick." }; return end
        local okRaw, raw = pcall(gp.GetDeviceRawState, target.id)
        local okMapped, mapped = pcall(gp.GetDeviceMappedState, target.id)
        raw, mapped = okRaw and type(raw) == "table" and raw or {}, okMapped and type(mapped) == "table" and mapped or {}
        local axes = store.axes and store.axes[target.key]
        if not axes then
            store.axes = type(store.axes) == "table" and store.axes or {}
            axes = { raw = {}, log = {} }
            store.axes[target.key] = axes
        end
        local view, moved = { target.name .. " (" .. target.key .. ")" }, {}
        local function name(fn, k)
            local ok, n = pcall(fn, k)
            return ok and n or "?"
        end
        local rawParts = {}
        for i, v in pairs(raw.rawAxes or {}) do
            v = number(v)
            rawParts[#rawParts + 1] = string.format("%s=%.2f", tostring(i), v)
            local seen = axes.raw[i] or { min = v, max = v }
            seen.min, seen.max = math.min(seen.min, v), math.max(seen.max, v)
            axes.raw[i] = seen
            local ref = axisRef["raw:" .. tostring(i)]
            if ref == nil then axisRef["raw:" .. tostring(i)] = v
            elseif math.abs(v - ref) > 0.5 then
                axisRef["raw:" .. tostring(i)] = v
                moved[#moved + 1] = string.format("raw axis %s = %.2f", tostring(i), v)
            end
        end
        table.sort(rawParts)
        view[#view + 1] = "Raw axes: " .. (#rawParts > 0 and table.concat(rawParts, "  ") or "-")
        local mappedParts = {}
        for k, v in pairs(mapped.axes or {}) do
            v = number(v)
            local label = string.format("%s (%s)", tostring(k), tostring(name(gp.AxisIndexToConfigName, k)))
            mappedParts[#mappedParts + 1] = string.format("%s=%.2f", label, v)
            local ref = axisRef["axis:" .. tostring(k)]
            if ref == nil then axisRef["axis:" .. tostring(k)] = v
            elseif math.abs(v - ref) > 0.5 then
                axisRef["axis:" .. tostring(k)] = v
                moved[#moved + 1] = string.format("mapped axis %s = %.2f", label, v)
            end
        end
        table.sort(mappedParts)
        view[#view + 1] = "Mapped axes: " .. (#mappedParts > 0 and table.concat(mappedParts, "  ") or "-")
        for k, st in pairs(mapped.sticks or {}) do
            local x, y = number(type(st) == "table" and st.x), number(type(st) == "table" and st.y)
            local label = string.format("%s (%s)", tostring(k), tostring(name(gp.StickIndexToConfigName, k)))
            view[#view + 1] = string.format("Stick %s: %.2f, %.2f", label, x, y)
            local ref = axisRef["stick:" .. tostring(k)]
            if ref == nil then axisRef["stick:" .. tostring(k)] = { x, y }
            elseif math.abs(x - ref[1]) > 0.5 or math.abs(y - ref[2]) > 0.5 then
                axisRef["stick:" .. tostring(k)] = { x, y }
                moved[#moved + 1] = string.format("stick %s %.2f,%.2f", label, x, y)
            end
        end
        if #moved > 0 then
            local text = target.name .. ": " .. table.concat(moved, "; ")
            log("stick", text)
            axes.log[#axes.log + 1] = text
            while #axes.log > PAD_PRESS_KEEP do table.remove(axes.log, 1) end
        end
        stickView = view
    end

    local function poll()
        local downLines = {}
        for _, id in ipairs(deviceIDs()) do
            local okRaw, raw = pcall(gp.GetDeviceRawState, id)
            local okMapped, mapped = pcall(gp.GetDeviceMappedState, id)
            raw, mapped = okRaw and raw or nil, okMapped and mapped or nil
            local name = (raw and raw.name) or (mapped and mapped.name) or ("device " .. id)
            local rawDown, mappedDown = sortedDown(raw and raw.rawButtons), sortedDown(mapped and mapped.buttons)
            local mappedNew = {}
            for _, k in ipairs(mappedDown) do
                local key = id .. ":mapped:" .. tostring(k)
                if not previous[key] then mappedNew[#mappedNew + 1] = tostring(k) .. "=" .. bindingOf(k) end
            end
            for _, n in ipairs(rawDown) do
                local key = id .. ":raw:" .. tostring(n)
                if not previous[key] and presses < PAD_PRESS_KEEP then
                    presses = presses + 1
                    local text = string.format("%s%s: raw %s -> %s", store.remap and "after swap: " or "", name, tostring(n),
                        #mappedNew > 0 and table.concat(mappedNew, "+") or "(no mapped button went down)")
                    log("press", text)
                    ns.remember(store, PAD_PRESS_KEEP, text)
                    if raw and raw.vendorID then
                        local key = padKey(raw)
                        target = { key = key, id = id, name = name, vendorID = raw.vendorID, productID = raw.productID }
                        -- frozen while a remap is set: these presses show the swapped mapping
                        if tonumber(n) and #mappedNew == 1 and not store.remap then
                            store.seen[key] = type(store.seen[key]) == "table" and store.seen[key] or {}
                            store.seen[key][tonumber(n)] = mappedNew[1]:match("=(.+)$")
                        end
                    end
                end
            end
            -- only the buttons still down stay in `previous`
            for key in pairs(previous) do if key:find("^" .. id .. ":") then previous[key] = nil end end
            for _, n in ipairs(rawDown) do previous[id .. ":raw:" .. tostring(n)] = true end
            for _, k in ipairs(mappedDown) do previous[id .. ":mapped:" .. tostring(k)] = true end
            local parts = {}
            for _, n in ipairs(rawDown) do parts[#parts + 1] = "raw " .. tostring(n) end
            for _, k in ipairs(mappedDown) do parts[#parts + 1] = tostring(k) .. "=" .. bindingOf(k) end
            downLines[#downLines + 1] = name .. " (" .. id .. "): " .. (#parts > 0 and table.concat(parts, ", ") or "-")
        end
        if step == S_STICK then stickPoll() end
        rebuild(downLines)
    end

    local function afterChange(label, id)
        local _, mapped = pcall(gp.GetDeviceMappedState, id)
        log(label .. " mapped state", dump(mapped))
        local fresh = padSnapshot(log, store)
        snap = fresh
        frame.snap = fresh
        local remap = store.remap
        if type(remap) == "table" and remap.a then
            local okGet, config = pcall(gp.GetConfig, { vendorID = remap.vendorID, productID = remap.productID })
            local found = {}
            if okGet and type(config) == "table" and type(config.configID) == "table"
                and config.configID.vendorID == remap.vendorID and config.configID.productID == remap.productID then
                for _, m in ipairs(config.rawButtonMappings or {}) do
                    if m.rawIndex == remap.a or m.rawIndex == remap.b then found[#found + 1] = "raw " .. tostring(m.rawIndex) .. " -> " .. tostring(m.button) end
                end
            end
            remap.readback = #found > 0 and table.concat(found, ", ") or "the client does not list the config (not set, or not readable)"
            log("readback", remap.readback)
        end
    end

    frame.test:SetScript("OnClick", function()
        if InCombatLockdown() then say("in combat, nothing done"); return end
        if not target then
            log("remap", "no target: no raw press with a vendorID yet"); say("press a Joy-Con button first"); return
        end
        local configID = { vendorID = target.vendorID, productID = target.productID }
        local okGet, existing = padCall(log, "GetConfig " .. target.key, gp.GetConfig, configID)
        -- exactly this device's: a generic config with an empty configID is not
        local mine = okGet and type(existing) == "table" and type(existing.configID) == "table"
            and existing.configID.vendorID == target.vendorID and existing.configID.productID == target.productID
        if mine then
            store.keptConfig = store.keptConfig or {}
            store.keptConfig[target.key] = plainCopy(existing)
            log("remap", "config exists, kept, nothing changed", dump(existing))
            say("this device already has a config: kept in BoProbeDB, nothing changed")
            return
        end
        if okGet and type(existing) == "table" then log("remap", "GetConfig answered another config, not counted", dump(existing.configID)) end
        local config, what, a, b = remapConfig(configID, store, target.key, target.id)
        if not config then log("remap", "not set:", what); say("not set: " .. tostring(what)); return end
        local okSet, errSet = loggedCall(log, "SetConfig", gp.SetConfig, config)
        local okApply, errApply = loggedCall(log, "ApplyConfigs", gp.ApplyConfigs)
        say(string.format("remap: SetConfig %s, ApplyConfigs %s (%s)", okSet and "ok" or ("failed: " .. tostring(errSet)),
            okApply and "ok" or ("failed: " .. tostring(errApply)), what))
        log("remap", what, "set", okSet, "applied", okApply)
        if not okSet then afterChange("after failed swap", target.id); return end
        store.remap = { vendorID = target.vendorID, productID = target.productID, name = target.name, what = what, a = a, b = b,
            set = okSet, applied = okApply, time = date("%Y-%m-%d %H:%M:%S") }
        afterChange("after remap", target.id)
    end)
    frame.undo:SetScript("OnClick", function()
        if InCombatLockdown() then say("in combat, nothing done"); return end
        -- the remap this probe set, whatever device is active or pressed
        if not (type(store.remap) == "table" and store.remap.vendorID) then
            log("undo", "no remap of this probe, nothing deleted")
            say("no remap set by this probe: nothing deleted")
            return
        end
        local done = store.remap
        local okDel, errDel = loggedCall(log, "DeleteConfig", gp.DeleteConfig, { vendorID = done.vendorID, productID = done.productID })
        local okApply, errApply = loggedCall(log, "ApplyConfigs", gp.ApplyConfigs)
        say(string.format("undo: DeleteConfig %s, ApplyConfigs %s", okDel and "ok" or ("failed: " .. tostring(errDel)),
            okApply and "ok" or ("failed: " .. tostring(errApply))))
        store.remap = nil
        undoneHere = true
        afterChange("after undo", target and target.id)
    end)

    if frame.ticker then frame.ticker:Cancel() end
    -- blocked or tainted config calls are reported by these events: logged while the window is open
    frame:SetScript("OnEvent", function(_, event, ...)
        log(event, ...)
        say(event .. ": " .. padLine(...))
    end)
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    frame:SetScript("OnHide", function(self)
        self:UnregisterEvent("ADDON_ACTION_BLOCKED")
        self:UnregisterEvent("ADDON_ACTION_FORBIDDEN")
        if self.ticker then self.ticker:Cancel(); self.ticker = nil end
    end)
    frame:Show()
    frame.ticker = C_Timer.NewTicker(PAD_POLL, function()
        local ok, err = pcall(poll)
        if not ok then
            frame.ticker:Cancel(); frame.ticker = nil
            log("poll ERROR", err)
            say("live view stopped: " .. tostring(err))
        end
    end)
    -- a remap still set (the controller may not work any more): straight to Undo
    showStep(type(store.remap) == "table" and S_UNDO or 1)
    poll()
    print(PAD_PREFIX .. "window open: follow the steps")
end)
ns.menu("gamepads", "gamepads", "Interface\\Icons\\INV_Misc_Gear_01")
