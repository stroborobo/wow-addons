-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login and on /probe; log(...) writes one line into BoProbeDB. Only probes
-- that still answer an open question stay here; a finished one is deleted
-- (git keeps it). A probe that is heavy or rarely needed runs only on
-- "/probe <name>" (run.trigger is that name). Whatever Bo presses by hand
-- (menu entries, probe windows) also prints a short line to chat, so Bo
-- sees that something happened (logAndSay). A probe window closes on
-- Escape (UISpecialFrames).
local _, ns = ...

-- Real-client answers for the simulator shim (sim/!BoSimShim) and for
-- comparing wow-ui-sim with the client: gamepad mappings and configs, the
-- APIs the shim fakes, widget methods and script types, and an inventory of
-- every API name. Only on "/probe record": one run is about 0.75 MB of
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
    -- Bindings on pad buttons, as the binding system reports them.
    local pad = {}
    for i = 1, GetNumBindings() do
        local result = { GetBinding(i) }
        for k = 3, #result do
            if tostring(result[k]):find("PAD") then
                pad[#pad + 1] = tostring(result[k]) .. "=" .. tostring(result[1])
            end
        end
    end
    table.sort(pad)
    log("pad bindings", table.concat(pad, " | "))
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
ns.add("trainer", function()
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
            print("|cff88ccffProbe|r: trainer list stored for " .. class .. "; /reload to save")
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
            dumpSpellbook()
        end)
    end)
end)

-- Spell focus (Cooking Fire, Anvil, Forge) for a "station nearby" addon
-- (WoW Addons note). Answered on the 14 Nov town walk: a focus recipe's
-- GetRecipeRequirements met flag follows Anvil and Forge with the
-- professions window closed; IsNearProfessionSpellFocus flaps at the edge;
-- spell usability, tooltip color and soft interact never showed a focus.
-- Still open, measured silently: a Cooking Fire, and whether met works
-- after a fresh login before any professions window was opened (each
-- change notes "login only" until a TRADE_SKILL_SHOW this session).
--   * focus: requirement name -> one recipe that needs it, collected
--     whenever a professions window shows its recipes.
--   * changes: "<focus> met <old> -> <new>, window open|closed[, login only]".
local spellFocus = { started = false }

local function startSpellFocus()
    local store = ns.store("spellfocus")
    store.focus = type(store.focus) == "table" and store.focus or {}
    store.changes = type(store.changes) == "table" and store.changes or {}
    local TSU = C_TradeSkillUI
    local opened = false -- a professions window showed this session

    -- TRADE_SKILL_LIST_UPDATE also comes at login without a window
    local function collect(_, event)
        if event == "TRADE_SKILL_SHOW" then opened = true end
        local ok, ids = pcall(TSU.GetAllRecipeIDs or TSU.GetFilteredRecipeIDs)
        if not ok or type(ids) ~= "table" then return end
        for _, id in ipairs(ids) do
            local okR, reqs = pcall(TSU.GetRecipeRequirements, id)
            for _, r in ipairs(okR and reqs or {}) do
                if r.type == Enum.RecipeRequirementType.SpellFocus and not store.focus[r.name] then
                    store.focus[r.name] = id
                    ns.remember(store, 40, "focus", r.name, id)
                end
            end
        end
    end

    local last = {}
    local function poll()
        for name, id in pairs(store.focus) do
            local ok, reqs = pcall(TSU.GetRecipeRequirements, id)
            local met = "?"
            for _, r in ipairs(ok and reqs or {}) do
                if r.name == name then met = tostring(r.met) end
            end
            if last[name] ~= nil and last[name] ~= met then
                local window = ProfessionsFrame and ProfessionsFrame:IsShown() and "open" or "closed"
                local key = string.format("%s met %s -> %s, window %s%s", name, last[name], met, window,
                    opened and "" or ", login only")
                store.changes[key] = (store.changes[key] or 0) + 1
                ns.remember(store, 40, key)
            end
            last[name] = met
        end
    end

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
    frame:RegisterEvent("TRADE_SKILL_SHOW")
    frame:SetScript("OnEvent", collect)
    C_Timer.NewTicker(1, poll)
end

ns.add("spellfocus", function()
    if not spellFocus.started then
        spellFocus.started = true
        startSpellFocus()
    end
end)

-- Taint log on while ConsolePort's combat taint and the LFG search block
-- are open: the CVar is not kept in Config.wtf, so a session started without
-- it logs nothing. Probe is the one place that sets it, at the level named
-- here; set nothing by hand. Level 2 also names the tainted values, not only
-- the blocked action. The log is Logs/taint.log. The client buffers it and
-- writes on exit (tested 24 Nov: a block was missing until the client
-- closed); each session's first entry starts the file anew, and level 2
-- writes entries at login, so a /reload loses the session before. Read it
-- after quitting, before the next start.
local TAINT_LOG_LEVEL = "2"
ns.add("taintlog", function(log)
    if GetCVar("taintLog") ~= TAINT_LOG_LEVEL then SetCVar("taintLog", TAINT_LOG_LEVEL) end
    local store = ns.store("taintlog")
    store.value = GetCVar("taintLog")
    store.checked = date("%Y-%m-%d %H:%M:%S")
    log("taintLog", store.value)
end)

-- What lies on every action slot, per character, kept across runs: the data
-- for default action bar layouts (global, per class, per level range). Read
-- again at logout, so the file holds the bars as I left them. ConsolePort's
-- combos point to these same slots; which combo is which slot comes from its
-- own SavedVariables.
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

-- LFG by controller: the last unknowns for an LFG browser of our own. A
-- small window with our own buttons, pressed through ConsolePort's cursor.
-- Answered 24 Nov: its click counts as a hardware event (Search and
-- CreateListing work), and RemoveListing from a timer is blocked although
-- LFGListInfoDocumentation does not mark it. Still open: how a group is
-- contacted. Blizzard's browser offers only a whisper (ChatFrameUtil.SendTell
-- opens the edit box with "/w leader"; nothing is sent) and an invite of a
-- solo lister (C_PartyInfo.InviteUnit). The invite goes to the player
-- themself, so no stranger gets one: the server refuses it, but a block by
-- the client shows as ADDON_ACTION_BLOCKED first; once by click, once by
-- timer.
local lfgWindow
local function lfgFirstActivity()
    local categoryID = (C_LFGList.GetAvailableCategories() or {})[1]
    local activities = categoryID and C_LFGList.GetAvailableActivities(categoryID) or {}
    return categoryID, activities
end

local function inviteSelf(w, label)
    try(w.log, label, C_PartyInfo.InviteUnit, UnitName("player"))
end

-- Every line also goes to chat, so a press visibly does something.
local function logAndSay(log, tag)
    return function(...)
        log(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
        print("|cff88ccffProbe " .. tag .. "|r: " .. table.concat(parts, " "))
    end
end

local function openLfgWindow(log)
    log = logAndSay(log, "LFG")
    if lfgWindow then lfgWindow.log = log; lfgWindow:Show(); return end
    local w = CreateFrame("Frame", "BoProbeLfgWindow", UIParent, "BasicFrameTemplateWithInset")
    lfgWindow = w
    w.log = log
    w:SetSize(220, 278)
    w:SetPoint("CENTER")
    w:SetFrameStrata("DIALOG")
    w.TitleText:SetText("Probe: LFG")
    -- Escape closes it, like Blizzard's own windows.
    tinsert(UISpecialFrames, w:GetName())
    local function button(text, y, onClick)
        local b = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
        b:SetSize(160, 26)
        b:SetPoint("TOP", 0, y)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    button("Search", -36, function()
        local categoryID, activities = lfgFirstActivity()
        try(w.log, "window search", C_LFGList.Search, categoryID, 0, 0, nil, false, nil, activities)
    end)
    button("List", -68, function()
        local _, activities = lfgFirstActivity()
        try(w.log, "window create", C_LFGList.CreateListing, {
            activityIDs = { activities[1] },
            newPlayerFriendly = false,
            generalPlaystyle = Enum.LFGEntryGeneralPlaystyle.FunRelaxed,
        })
    end)
    button("Delist", -100, function()
        try(w.log, "window remove", C_LFGList.RemoveListing)
        C_Timer.After(1, function()
            w.log("listed after remove", C_LFGList.HasActiveEntryInfo())
        end)
    end)
    button("Whisper leader", -132, function()
        w.log("whisper", w.leader)
        if w.leader then try(w.log, "window whisper", ChatFrameUtil.SendTell, w.leader) end
    end)
    button("Invite myself", -164, function() inviteSelf(w, "window invite") end)
    button("Invite myself in 2 s", -196, function()
        C_Timer.After(2, function() inviteSelf(w, "timer invite") end)
    end)
    button("Close", -228, function() w:Hide() end)

    local events = CreateFrame("Frame", nil, w)
    for _, e in ipairs({ "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_FAILED",
        "LFG_LIST_ACTIVE_ENTRY_UPDATE", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
        "UI_ERROR_MESSAGE", "CHAT_MSG_SYSTEM" }) do
        events:RegisterEvent(e)
    end
    events:SetScript("OnEvent", function(_, event, ...)
        w.log(event, ...)
        if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
            local total, results = C_LFGList.GetSearchResults()
            w.log("results", total)
            -- The search Blizzard runs after listing returns results without
            -- a leader name first (24 Nov), so take the first named one.
            for _, id in ipairs(results or {}) do
                local named = C_LFGList.GetSearchResultInfo(id)
                if named and named.leaderName then w.leader = named.leaderName break end
            end
            local info = results and results[1] and C_LFGList.GetSearchResultInfo(results[1])
            if info then
                w.log("first result", info.leaderName, info.numMembers,
                    info.activityIDs and info.activityIDs[1], info.generalPlaystyle, info.comment)
            end
        end
    end)
    if ConsolePort and ConsolePort.AddInterfaceCursorFrame then
        ConsolePort:AddInterfaceCursorFrame(w)
    end
    w:Show()
end

ns.add("lfgwindow", function(log, run)
    if run.trigger ~= "lfgwindow" then return end
    openLfgWindow(log)
    log("window open")
end)
ns.menu("lfgwindow", "LFG controller test")

-- Texture gallery for Rally: rounded atlases cut into left cap, middle
-- strip and right cap, so a row of segments gets round outer ends and
-- straight inner joins, and a single tile stays round all around. Each set
-- shows its four states (normal, hover, active, active+hover) and live
-- controls. Atlases from the retail atlas table (wago.tools, 12.1.7);
-- missing ones in Forever are logged.
--
-- A layer is { atlas, cap, alpha, blend }: cap is the corner width in atlas
-- pixels, drawn scaled to the control's height so corners keep their shape.
local GALLERY_SETS = {
    { name = "Pet list",
      normal = { { "petlist-buttonbackground", 14 } },
      hover = { { "petlist-buttonhighlight", 14 } },
      active = { { "petlist-buttonselect", 14 } } },
    { name = "Pet gold",
      normal = { { "petlist-buttonbackground", 14 } },
      hover = { { "petlist-buttonselect", 14, 0.45 } },
      active = { { "petlist-buttonselect", 14 } },
      both = { { "petlist-buttonselect", 14 }, { "petlist-buttonselect", 14, 0.35, "ADD" } } },
    { name = "Pill glow",
      normal = { { "petlist-buttonbackground", 14 } },
      hover = { { "ui-panel-button-glow-yellow", 18, 0.45 } },
      active = { { "ui-panel-button-glow-yellow", 18 } },
      both = { { "ui-panel-button-glow-yellow", 18 }, { "ui-panel-button-glow-yellow", 18, 0.35, "ADD" } } },
}
local GALLERY_STATES = { "normal", "hover", "active", "both" }
local SEG_W, SEG_H, TILE_W, TILE_H, GAP = 108, 30, 100, 56, 8

local galleryWindow

-- Layers a state draws over the normal ones: hover and active draw on top of
-- the base; both falls back to active plus hover.
local function stateLayers(set, state)
    if state == "normal" then return {} end
    if state == "both" and not set.both then
        local layers = {}
        for _, l in ipairs(set.active) do layers[#layers + 1] = l end
        for _, l in ipairs(set.hover) do layers[#layers + 1] = l end
        return layers
    end
    return set[state]
end

-- Three textures from one atlas. left/right say whether that end gets its
-- rounded cap or the straight middle strip.
local function capped(parent, height, layer, sub, left, right, log, missing)
    local atlas, cap, alpha, blend = layer[1], layer[2], layer[3] or 1, layer[4] or "BLEND"
    local info = C_Texture.GetAtlasInfo(atlas)
    local parts = {}
    if not info then
        if not missing[atlas] then missing[atlas] = true; log("missing atlas", atlas) end
        return parts
    end
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local capU = (r - l) * cap / info.width
    -- From the known height, not GetHeight: an inset child frame has no
    -- size until its unanchored parent gets placed, and width 0 means unset.
    local capW = function() return cap * height / info.height end
    local function part(u1, u2)
        local tex = parent:CreateTexture(nil, "ARTWORK", nil, sub)
        tex:SetTexture(info.file or info.filename)
        tex:SetTexCoord(u1, u2, t, b)
        tex:SetAlpha(alpha)
        tex:SetBlendMode(blend)
        parts[#parts + 1] = tex
        return tex
    end
    local lt = left and part(l, l + capU) or nil
    local rt = right and part(r - capU, r) or nil
    local mid = part(l + capU, r - capU)
    local function layout()
        local w = capW()
        if lt then lt:SetPoint("TOPLEFT"); lt:SetPoint("BOTTOMLEFT"); lt:SetWidth(w) end
        if rt then rt:SetPoint("TOPRIGHT"); rt:SetPoint("BOTTOMRIGHT"); rt:SetWidth(w) end
        mid:SetPoint("TOPLEFT", lt or parent, lt and "TOPRIGHT" or "TOPLEFT")
        mid:SetPoint("BOTTOMRIGHT", rt or parent, rt and "BOTTOMLEFT" or "BOTTOMRIGHT")
    end
    layout()
    return parts
end

-- One control: base by position, then every state's layers, shown by
-- state. pill = the state layers get round caps on both ends, inset, so a
-- selected middle segment is a closed shape inside the track.
local function galleryControl(parent, w, h, set, left, right, pill, text, log, missing)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    for i, layer in ipairs(set.normal) do capped(b, h, layer, i, left, right, log, missing) end
    local holder = b
    if pill then
        holder = CreateFrame("Frame", nil, b)
        holder:SetPoint("TOPLEFT", 2, -2)
        holder:SetPoint("BOTTOMRIGHT", -2, 2)
    end
    b.layers = {}
    for _, state in ipairs(GALLERY_STATES) do
        local textures = {}
        for i, layer in ipairs(stateLayers(set, state)) do
            for _, tex in ipairs(capped(holder, pill and h - 4 or h, layer, 3 + i,
                pill or left, pill or right, log, missing)) do
                textures[#textures + 1] = tex
            end
        end
        b.layers[state] = textures
    end
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.label:SetPoint("CENTER")
    b.label:SetText(text)
    function b:ShowState(state)
        for key, textures in pairs(self.layers) do
            for _, tex in ipairs(textures) do tex:SetShown(key == state) end
        end
        if state == "active" or state == "both" then
            self.label:SetTextColor(1, 1, 1)
        else
            self.label:SetTextColor(1, 0.82, 0)
        end
    end
    b:ShowState("normal")
    return b
end

local function liveState(b)
    local over = b:IsMouseOver()
    if b.active then return over and "both" or "active" end
    return over and "hover" or "normal"
end

local function makeLive(b, onClick)
    local update = function() b:ShowState(liveState(b)) end
    b:SetScript("OnEnter", update)
    b:SetScript("OnLeave", update)
    b:SetScript("OnClick", onClick)
    b.update = update
end

local PLAYSTYLES = { "Learning", "Relaxed", "Serious", "Expert" }

-- Four segments side by side; static shows one state per segment, live is
-- a single choice like Rally's play style.
local function galleryStrip(parent, x, y, set, pill, live, log, missing)
    local segs = {}
    for i = 1, 4 do
        local seg = galleryControl(parent, SEG_W, SEG_H, set, i == 1, i == 4, pill,
            live and PLAYSTYLES[i] or GALLERY_STATES[i], log, missing)
        seg:SetPoint("TOPLEFT", x + (i - 1) * SEG_W, y)
        if live then
            makeLive(seg, function()
                for _, other in ipairs(segs) do other.active = other == seg; other.update() end
                log(set.name, pill and "pill" or "open", "picked", PLAYSTYLES[i])
            end)
        else
            seg:ShowState(GALLERY_STATES[i])
        end
        segs[i] = seg
    end
end

local function openGallery(log)
    log = logAndSay(log, "Textures")
    if galleryWindow then galleryWindow:Show(); return end
    local w = CreateFrame("Frame", "BoProbeGalleryWindow", UIParent, "PortraitFrameTemplate")
    galleryWindow = w
    local LABEL_W, TOP = 78, -64
    local rowsH = SEG_H * 3 + TILE_H + GAP * 3 + 26
    w:SetSize(LABEL_W + (TILE_W + GAP) * 5 + 8, -TOP + rowsH * #GALLERY_SETS + 8)
    w:SetPoint("CENTER")
    w:SetFrameStrata("DIALOG")
    w:SetTitle("Probe: Textures")
    w:SetPortraitToAsset("Interface\\ICONS\\INV_SideTab_GroupFinder_c60")
    -- Same shade as Rally, so the art is judged on Rally's background.
    local shade = w:CreateTexture(nil, "BACKGROUND", nil, 1)
    shade:SetPoint("TOPLEFT", 2, -21)
    shade:SetPoint("BOTTOMRIGHT", -2, 2)
    shade:SetColorTexture(0, 0, 0, 0.6)
    tinsert(UISpecialFrames, w:GetName())

    local missing = {}
    local function rowLabel(text, y)
        local fs = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 12, y - 9)
        fs:SetText(text)
    end
    for i, set in ipairs(GALLERY_SETS) do
        local y = TOP - (i - 1) * rowsH - 20
        local name = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        name:SetPoint("TOPLEFT", 12, y + 18)
        name:SetText(set.name)
        rowLabel("open", y)
        galleryStrip(w, LABEL_W, y, set, false, false, log, missing)
        y = y - SEG_H - GAP
        rowLabel("pill", y)
        galleryStrip(w, LABEL_W, y, set, true, false, log, missing)
        y = y - SEG_H - GAP
        rowLabel("pill live", y)
        galleryStrip(w, LABEL_W, y, set, true, true, log, missing)
        y = y - SEG_H - GAP
        rowLabel("tiles", y - 14)
        for col, state in ipairs(GALLERY_STATES) do
            local tile = galleryControl(w, TILE_W, TILE_H, set, true, true, false, "Tank", log, missing)
            tile:SetPoint("TOPLEFT", LABEL_W + (col - 1) * (TILE_W + GAP), y)
            tile:ShowState(state)
        end
        local live = galleryControl(w, TILE_W, TILE_H, set, true, true, false, "Live", log, missing)
        live:SetPoint("TOPLEFT", LABEL_W + 4 * (TILE_W + GAP), y)
        makeLive(live, function()
            live.active = not live.active
            live.update()
            log(set.name, "tile", live.active and "active" or "normal")
        end)
    end
    if ConsolePort and ConsolePort.AddInterfaceCursorFrame then
        ConsolePort:AddInterfaceCursorFrame(w)
    end
    log("gallery open", next(missing) and "some atlases missing" or "all atlases found")
    w:Show()
end

ns.add("gallery", function(log, run)
    if run.trigger ~= "gallery" then return end
    openGallery(log)
end)
ns.menu("gallery", "Texture gallery for Rally")

-- Watch: logs what Bo would otherwise have to observe by hand, per topic,
-- the newest WATCH_MAX lines each (BoProbeDB.results.watch.<topic>.recent).
-- Read from outside, so the watched addons stay untouched. Switch a topic
-- off here once its question is answered.
local WATCH = {
    food = true,     -- Quartermaster's food macro after Well Fed ends
    tracking = true, -- Reflex's tracking restore after death
    lfg = true,      -- blocked LFG searches and the input right before
    recipe = false,  -- Stay's recipe memory after an asked-for recipe (answered 27 Nov)
    chat = true,     -- sender flags (newcomer, guide, GM) and whether Tea marks them
    disenchant = true, -- Quartermaster's disenchant macro: which item a cast took, errors
    cursor = true,     -- why ConsolePort's cursor skips the disenchant window but not Rally
}
local WATCH_MAX = 200
local WELL_FED_ICONS = { [136000] = true, [133943] = true }
local EATING_SPELL = 433

local function auraState()
    local ok, fed, eating = pcall(function()
        local fed, eating = false, false
        for i = 1, 40 do
            local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
            if not aura then break end
            if WELL_FED_ICONS[aura.icon] then fed = true end
            if aura.spellId == EATING_SPELL then eating = true end
        end
        return fed, eating
    end)
    if not ok then return "secret" end
    return (fed and "fed" or "not fed") .. (eating and ", eating" or "")
end

local function macroBody(name)
    local index = GetMacroIndexByName(name)
    return index and index > 0 and GetMacroBody(index) or nil
end

local function activeTracking()
    local on = {}
    for i = 1, C_Minimap.GetNumTrackingTypes() do
        local info = C_Minimap.GetTrackingInfo(i)
        if info and info.active and info.name then on[#on + 1] = info.name end
    end
    table.sort(on)
    return table.concat(on, ", ")
end

local function reflexRemembered()
    local db = BoReflexDB and BoReflexDB.tracking
    local names = db and db[UnitGUID("player")]
    if not names then return "nil" end
    local list = {}
    for name in pairs(names) do list[#list + 1] = name end
    table.sort(list)
    return table.concat(list, ", ")
end

local watching = false
ns.add("watch", function()
    if watching then return end -- /probe reruns probes; one watcher is enough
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

    if WATCH.food then
        local log = topic("food")
        local lastAura, lastBody
        on("UNIT_AURA", function()
            local state = auraState()
            if state ~= lastAura then
                lastAura = state
                log("aura", state, InCombatLockdown() and "combat" or "no combat")
            end
        end, "player")
        local function macro(event)
            local body = macroBody("0C Food")
            if body ~= lastBody then
                lastBody = body
                local id = body and tonumber(body:match("item:(%d+)"))
                log(event, "0C Food", id, id and C_Item.GetItemNameByID(id), auraState())
            end
        end
        on("UPDATE_MACROS", macro)
        on("PLAYER_REGEN_ENABLED", function() log("combat ended", auraState()) end)
        macro("login")
    end

    if WATCH.tracking then
        local log = topic("tracking")
        local function state(event)
            log(event, UnitIsDeadOrGhost("player") and "dead" or "alive",
                "on: " .. activeTracking(), "reflex: " .. reflexRemembered(),
                "guid: " .. tostring(UnitGUID("player")))
        end
        for _, event in ipairs({ "MINIMAP_UPDATE_TRACKING", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
            on(event, state)
        end
    end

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

    if WATCH.recipe then
        local log = topic("recipe")
        local function name(id)
            local info = id and C_TradeSkillUI.GetRecipeInfo(id)
            return tostring(id) .. " " .. (info and info.name or "?")
        end
        local function state(page)
            local info = page.professionInfo
            local key = info and (info.parentProfessionID or info.professionID)
            local db = BoStayDB and BoStayDB.recipe
            return "profession: " .. tostring(info and info.professionID)
                .. " parent " .. tostring(info and info.parentProfessionID),
                "asked: " .. name(info and info.openRecipeID),
                "list: " .. name(page.RecipeList:GetPreviousRecipeID()),
                "stay: " .. name(key and db and db[key])
        end
        local hooked = false
        local function hook()
            local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
            if hooked or not page then return end
            hooked = true
            hooksecurefunc(page, "Init", function(self, info)
                log("Init", "passed asked: " .. name(info and info.openRecipeID), state(self))
            end)
            EventRegistry:RegisterCallback("ProfessionsRecipeListMixin.Event.OnRecipeSelected",
                function(_, recipeInfo, list)
                    log("selected", name(recipeInfo and recipeInfo.recipeID),
                        list == page.RecipeList and "page list" or tostring(list), state(page))
                end, "Bo_Probe")
            ProfessionsFrame:HookScript("OnShow", function() log("shown", state(page)) end)
            ProfessionsFrame:HookScript("OnHide", function() log("hidden", state(page)) end)
        end
        on("ADDON_LOADED", function(_, addon) if addon == "Blizzard_Professions" then hook() end end)
        if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then hook() end
    end
    if WATCH.chat then
        local log = topic("chat")
        local secret = issecretvalue or function() return false end
        local function show(v)
            if secret(v) then return "secret" end
            return tostring(v)
        end
        -- What the event brings: arg2 sender, arg6 the flag, arg9 the channel.
        local function event(name, _, sender, _, _, _, flag, _, _, channel)
            if secret(flag) or (flag ~= nil and flag ~= "") then
                log(name, "flag: " .. show(flag), "sender: " .. show(sender), "channel: " .. show(channel))
            end
        end
        for _, name in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_CHANNEL",
            "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
            "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD",
            "CHAT_MSG_WHISPER" }) do
            on(name, event)
        end
        -- What a chat window stores: the flag as Tea reads it (extraData[5][6])
        -- and whether the line ended up with the icon. Hooked late, so it runs
        -- after Tea's own hook on the same buffer.
        local function pushed(frameName)
            return function(_, entry)
                local extra = entry and entry.extraData
                -- print() lines and the like come without extraData
                local args = type(extra) == "table" and extra[5] or nil
                local flag = type(args) == "table" and args[6] or nil
                if flag == nil or (not secret(flag) and flag == "") then return end
                local text = entry.message
                local icon = type(text) == "string" and not secret(text) and text:find("newplayerchat", 1, true) ~= nil
                log("pushed", frameName, "event: " .. show(extra[4]), "args: " .. type(args),
                    "flag: " .. show(flag), icon and "icon" or "no icon")
            end
        end
        C_Timer.After(2, function()
            log("hooks", "Tea " .. (C_AddOns.IsAddOnLoaded("Bo_Tea") and "loaded" or "not loaded"),
                "BasicChatMods " .. (C_AddOns.IsAddOnLoaded("BasicChatMods") and "loaded" or "not loaded"))
            for _, frameName in ipairs(CHAT_FRAMES or {}) do
                local cf = _G[frameName]
                if cf and cf.historyBuffer then hooksecurefunc(cf.historyBuffer, "PushFront", pushed(frameName)) end
            end
        end)
    end
    if WATCH.disenchant then
        local log = topic("disenchant")
        local SPELL = 13262
        local function locked()
            local out = {}
            for bag = 0, NUM_BAG_SLOTS do
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local info = C_Container.GetContainerItemInfo(bag, slot)
                    if info and info.isLocked then
                        out[#out + 1] = bag .. "/" .. slot .. " " .. tostring(info.itemID)
                            .. (info.isBound and " bound" or " unbound")
                    end
                end
            end
            return "locked: " .. (#out > 0 and table.concat(out, ", ") or "none")
        end
        local function macro()
            local body = macroBody("0P Disenchant")
            return "macro: " .. (body and body:gsub("\n", " | ") or "nil")
        end
        local function listSize()
            local n = 0
            for _ in pairs(BoQuartermasterDB and BoQuartermasterDB.disenchant or {}) do n = n + 1 end
            return "list: " .. n
        end
        local casting = false
        local function cast(event, unit, _, spellID)
            if spellID ~= SPELL then return end
            casting = event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SENT"
            log(event, locked(), macro(), listSize())
        end
        on("UNIT_SPELLCAST_SENT", function(event, unit, _, _, spellID) cast(event, unit, nil, spellID) end, "player")
        for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED",
            "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
            on(event, cast, "player")
        end
        -- "Item must be in your bags" and the like, while a Disenchant is up
        on("UI_ERROR_MESSAGE", function(event, _, message)
            if casting or (SpellIsTargeting and SpellIsTargeting()) then log(event, tostring(message)) end
        end)
        local lastBody
        on("UPDATE_MACROS", function(event)
            local m = macro()
            if m ~= lastBody then lastBody = m; log(event, m, listSize()) end
        end)
    end
    if WATCH.cursor then
        -- ConsolePort counts a frame as open when it has a point, is
        -- visible and its anchoring isn't restricted (Stack.lua checkVisible);
        -- logged right at ShowUIPanel and after, for both windows.
        local log = topic("cursor")
        local WATCHED = { BoQuDisenchantFrame = true, BoRallyFrame = true }
        local function state(f, when)
            local db = ConsolePort and ConsolePort.GetData and ConsolePort:GetData()
            local names = {}
            if db and db.Stack and db.Stack.GetVisibleCursorFrames then
                for _, v in ipairs({ db.Stack:GetVisibleCursorFrames() }) do
                    names[#names + 1] = (v.GetName and v:GetName()) or tostring(v)
                end
            end
            local cursor = db and db.Cursor
            log(when, f:GetName(),
                "visible " .. tostring(f:IsVisible()),
                "points " .. tostring(f:GetNumPoints()),
                "anchorRestricted " .. tostring(f.IsAnchoringRestricted and f:IsAnchoringRestricted()),
                "protected " .. tostring(f:IsProtected()),
                "cursorShown " .. tostring(cursor and cursor:IsShown()),
                "onDemand " .. tostring(cursor and cursor.IsOnDemand and cursor:IsOnDemand()),
                "spellTargeting " .. tostring(SpellIsTargeting and SpellIsTargeting()),
                "stack: " .. table.concat(names, ", "))
        end
        hooksecurefunc("ShowUIPanel", function(f)
            if not (f and f.GetName and WATCHED[f:GetName() or ""]) then return end
            state(f, "show")
            C_Timer.After(0, function() state(f, "next frame") end)
            C_Timer.After(0.5, function() state(f, "0.5 s") end)
        end)
    end
end)
