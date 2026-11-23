-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login and on /probe; log(...) writes one line into BoProbeDB. Only probes
-- that still answer an open question stay here; a finished one is deleted
-- (git keeps it). A probe that is heavy or rarely needed runs only on
-- "/probe <name>" (run.trigger is that name).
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

-- Which attacks start auto attack on their own (then /startattack is
-- redundant), and which buffs replace each other (aspects, armors, shields).
-- From login on, every successful cast logs whether auto attack ran before
-- it was sent and 0.5 s after it landed (only casts with before=false say
-- anything), and which player buffs it removed or added.
local AUTO_ATTACK = 6603

-- One listener for the whole session. Every probe run points it at its own
-- run record, so casts land in the newest run; "/probe melee" also prints
-- each cast in chat.
local melee = { log = nil, verbose = false, started = false }

local function startMeleeLog()
    local function log(...)
        melee.log(...)
    end
    local before, buffsBefore = {}, {}
    local function say(text)
        print("|cff88ccffProbe|r: " .. text)
    end
    -- In combat, auras are secret and GetBuffDataByIndex raises for an
    -- addon; then the buff list is nil and the cast logs "n/a". Buff
    -- replacement (aspects, armors) has to be tested out of combat.
    local function buffs()
        local ok, names = pcall(function()
            local names = {}
            for i = 1, 40 do
                local aura = C_UnitAuras.GetBuffDataByIndex("player", i)
                if not aura then break end
                names[aura.name] = true
            end
            return names
        end)
        return ok and names or nil
    end
    local function diff(a, b)
        if not a or not b then return "n/a" end
        local out = {}
        for name in pairs(a) do
            if not b[name] then out[#out + 1] = name end
        end
        table.sort(out)
        return table.concat(out, ",")
    end
    -- Where a cast came from: the last action button used (spell or macro,
    -- via the secure UseAction) and whether /startattack or the attack
    -- binding ran just before. Casts without a button (typed /cast, rings)
    -- show "other".
    local lastAction, lastStartAttack = nil, -1
    hooksecurefunc("UseAction", function(slot)
        local kind, id = GetActionInfo(slot)
        local name = kind == "macro" and GetMacroInfo(id) or kind == "spell" and C_Spell.GetSpellName(id) or id
        lastAction = { time = GetTime(), text = tostring(kind) .. ":" .. tostring(name) }
    end)
    hooksecurefunc("StartAttack", function()
        lastStartAttack = GetTime()
    end)
    local source = {}
    local function sourceOf()
        local now = GetTime()
        local action = lastAction and now - lastAction.time < 0.5 and lastAction.text or "other"
        return action, now - lastStartAttack < 0.5
    end
    local frame = CreateFrame("Frame")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    local function onEvent(event, a, b, c)
        if event == "UNIT_SPELLCAST_SENT" then
            before[c] = C_Spell.IsCurrentSpell(AUTO_ATTACK) -- a target, b castGUID, c spellID
            buffsBefore[c] = buffs()
            source[c] = { sourceOf() }
        else
            local spellID = b -- a castGUID, b spellID
            if spellID == AUTO_ATTACK then return end
            local was, had = before[spellID], buffsBefore[spellID]
            C_Timer.After(0.5, function()
                local ok, err = pcall(function()
                    local now, has = C_Spell.IsCurrentSpell(AUTO_ATTACK), buffs()
                    -- A target that died or vanished ends auto attack, so
                    -- after=false then says nothing about the ability.
                    local target = not UnitExists("target") and "none"
                        or UnitIsDead("target") and "dead" or "alive"
                    local from = source[spellID] or {}
                    log("cast", spellID, C_Spell.GetSpellName(spellID), "before", was, "after", now,
                        "target", target, "from", from[1], "startattack", from[2], "removed", diff(had, has), "added", diff(has, had))
                    if melee.verbose then say(string.format("%s via %s%s: auto attack before=%s after=%s, target %s",
                        tostring(C_Spell.GetSpellName(spellID)), tostring(from[1]),
                        from[2] and " +startattack" or "", tostring(was), tostring(now), target)) end
                end)
                if not ok then
                    log("cast ERROR", spellID, err)
                    say("error after cast " .. tostring(spellID) .. ": " .. tostring(err))
                end
            end)
        end
    end
    frame:SetScript("OnEvent", function(_, event, _, a, b, c)
        local ok, err = pcall(onEvent, event, a, b, c)
        if not ok then
            log("event ERROR", event, err)
            say("error in " .. event .. ": " .. tostring(err))
        end
    end)
end

ns.add("melee", function(log, run)
    melee.log = log
    if not melee.started then
        melee.started = true
        startMeleeLog()
    end
    if run.trigger == "melee" then
        melee.verbose = true
        log("melee log verbose")
        print("|cff88ccffProbe|r: each cast now prints a line here; /reload saves")
    elseif not melee.verbose then
        log("melee log quiet")
        print("|cff88ccffProbe|r: melee log on (quiet); /probe melee prints each cast")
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

-- Consumables and weapon enhancements (Quartermaster's 0C macros): measures
-- what Quartermaster only assumes, as counts in the probe's store (no run
-- lines), plus the newest events in order in store.recent. One listener for
-- the session.
--   * enchantSeen: how a temporary enchant's apply, expiry or replacement was
--     noticed, "kind: source"; a 10 s ticker compares too, so "ticker" means
--     no event came. enchantSeconds: the longest time left seen per enchant.
--   * permanentChanged: a stone or oil changed the permanent enchant (from
--     the item link). Empty means it never happened.
--   * replaceEnchant: when the game asks to replace an enchant (its args).
--   * pressPairs: two different items cast within 0.5 s, e.g. healthstone and
--     potion from one press; itemCasts counts all item casts for comparison.
--   * wellFed: Well Fed aura ids with their icon (Quartermaster's table).
--   * openable: bag items that report loot or say "Locked" in the tooltip,
--     as "name: hasLoot, locked"; does a locked lockbox report loot (0B Open
--     keeps it out by the tooltip), and does picking it change the state?
local consumables = { started = false }

local function startConsumables()
    local store = ns.store("consumables")
    for _, key in ipairs({ "enchantSeen", "enchantSeconds", "permanentChanged", "replaceEnchant",
        "pressPairs", "itemCasts", "wellFed", "openable" }) do
        store[key] = type(store[key]) == "table" and store[key] or {}
    end
    local function count(tbl, key)
        tbl[key] = (tbl[key] or 0) + 1
    end
    local function remember(...)
        ns.remember(store, 40, ...)
    end

    local function weaponState(slot)
        local link = GetInventoryItemLink("player", slot)
        if not link then return { item = "-" } end
        local temp = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot)
        return { item = link:match("%[(.-)%]"), permanent = tonumber(link:match("item:%d+:(%d*)")) or 0,
            temp = temp and temp.enchantID or 0, left = temp and math.floor(temp.remainingTimeMs / 1000) or 0 }
    end
    local last = {}
    local function compare(source)
        for _, slot in ipairs({ 16, 17 }) do
            local now, before = weaponState(slot), last[slot]
            if before and now.item == before.item then
                if now.permanent ~= before.permanent then
                    local text = string.format("%s: %d -> %d via %s", now.item, before.permanent, now.permanent, source)
                    store.permanentChanged[#store.permanentChanged + 1] = date("%Y-%m-%d %H:%M ") .. text
                    remember("PERMANENT CHANGED", slot, text)
                end
                if now.temp ~= before.temp then
                    local kind = before.temp == 0 and "apply" or now.temp == 0 and "expire" or "replace"
                    count(store.enchantSeen, kind .. ": " .. source)
                    if now.temp ~= 0 then
                        store.enchantSeconds[now.temp] = math.max(store.enchantSeconds[now.temp] or 0, now.left)
                    end
                    remember(kind, slot, now.item, before.temp, "->", now.temp, "left", now.left, "via", source)
                end
            end
            last[slot] = now
        end
    end

    -- spell id -> item name for the items in the bags, so a cast can be
    -- matched to the item that made it
    local itemSpells = {}
    local function mapItemSpells()
        for bag = 0, NUM_BAG_SLOTS do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info and info.itemID then
                    local _, spellID = C_Item.GetItemSpell(info.itemID)
                    if spellID then itemSpells[spellID] = info.itemName or info.hyperlink end
                    local locked = false
                    local tip = C_TooltipInfo and C_TooltipInfo.GetBagItem(bag, slot)
                    for _, l in ipairs(tip and tip.lines or {}) do
                        if l.leftText == (LOCKED or "Locked") then locked = true end
                    end
                    if info.hasLoot or locked then
                        local key = string.format("%s: hasLoot %s, locked %s",
                            tostring(info.itemName or info.itemID), tostring(info.hasLoot), tostring(locked))
                        if not store.openable[key] then remember("openable", key) end
                        store.openable[key] = true
                    end
                end
            end
        end
    end
    local lastCast = { item = nil, time = 0 }
    local function itemCast(item)
        count(store.itemCasts, item)
        local now = GetTime()
        if lastCast.item and lastCast.item ~= item and now - lastCast.time <= 0.5 then
            count(store.pressPairs, lastCast.item .. " + " .. item)
            remember("pair", lastCast.item, item, string.format("%.2f s", now - lastCast.time))
        end
        lastCast.item, lastCast.time = item, now
    end
    local function wellFed()
        pcall(function() -- auras are secret in combat
            for i = 1, 40 do
                local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
                if not aura then break end
                if aura.name == "Well Fed" and not store.wellFed[aura.spellId] then
                    store.wellFed[aura.spellId] = aura.icon
                    remember("well fed", aura.spellId, aura.icon)
                end
            end
        end)
    end

    local frame = CreateFrame("Frame")
    frame:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    frame:RegisterEvent("REPLACE_ENCHANT")
    frame:RegisterEvent("BAG_UPDATE_DELAYED")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "REPLACE_ENCHANT" then
            local parts = {}
            for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
            local args = table.concat(parts, " | ")
            count(store.replaceEnchant, args)
            remember("REPLACE_ENCHANT", args)
        elseif event == "BAG_UPDATE_DELAYED" then
            mapItemSpells()
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            local _, _, spellID = ...
            if itemSpells[spellID] then itemCast(itemSpells[spellID]) end
        elseif event == "UNIT_AURA" then
            wellFed()
        else
            compare(event)
        end
    end)
    mapItemSpells()
    compare("start")
    C_Timer.NewTicker(10, function() compare("ticker") end)
end

ns.add("consumables", function()
    if not consumables.started then
        consumables.started = true
        startConsumables()
    end
end)

-- Toggle buttons (Quartermaster's Toggles.lua, e.g. BoQuToggleRF): does a
-- press do what the button meant, in and out of combat? Only observes; the
-- press stays the player's. Per release it notes combat, the action meant
-- (the opposite of the type after the flip, since the hook runs after the
-- wrapped click) and, 1 s later, whether the buff is up ("secret" when auras
-- can't be read in combat), plus any ADDON_ACTION_BLOCKED/FORBIDDEN in that
-- second. store.outcomes counts "spell, combat: meant -> buff"; a cast that
-- leaves the buff off or a cancel that leaves it on is a failed press.
local TOGGLE_BUTTONS = { BoQuToggleRF = "Righteous Fury" }
local toggles = { started = false }

local function startToggles()
    local store = ns.store("toggles")
    store.outcomes = type(store.outcomes) == "table" and store.outcomes or {}
    local blocked = {} -- messages since the newest press
    local function buff(spell)
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", spell, "HELPFUL")
        if not ok then return "secret" end
        return aura and "on" or "off"
    end
    for name, spell in pairs(TOGGLE_BUTTONS) do
        local b = _G[name]
        if b then
            b:HookScript("OnClick", function(self, _, down)
                if down then return end
                local meant = self:GetAttribute("type") == "spell" and "cancel" or "cast"
                local combat = InCombatLockdown() and "combat" or "no combat"
                wipe(blocked)
                C_Timer.After(1, function()
                    local state = buff(spell)
                    local key = string.format("%s, %s: %s -> %s", spell, combat, meant, state)
                    store.outcomes[key] = (store.outcomes[key] or 0) + 1
                    ns.remember(store, 40, key, #blocked > 0 and table.concat(blocked, "; ") or "")
                end)
            end)
        else
            ns.remember(store, 40, "no button", name)
        end
    end
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    frame:SetScript("OnEvent", function(_, event, addon, func)
        blocked[#blocked + 1] = string.format("%s %s %s", event, tostring(addon), tostring(func))
    end)
end

ns.add("toggles", function()
    if not toggles.started then
        toggles.started = true
        startToggles()
    end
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

-- Taint log on while ConsolePort's combat taint is open (ConsolePort note,
-- Bugs): the CVar is not kept in Config.wtf, so a session started without it
-- logs nothing. Every run switches it on and stores what the client reports
-- back; the log is Logs/taint.log, maybe only written on logout.
ns.add("taintlog", function(log)
    if GetCVar("taintLog") ~= "1" then SetCVar("taintLog", "1") end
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
    local function pack(...) return { n = select("#", ...), ... } end
    local function show(t)
        local parts = {}
        for i = 1, t.n do parts[i] = tostring(t[i]) end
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

-- Friend lists for Deja-vu, the parts it assumes without having seen them:
--   * events: which list events come after login, in what order and how
--     many seconds in, with the list sizes at that moment (does
--     IGNORELIST_UPDATE come at login, or only FRIENDLIST_UPDATE?)
--   * friend: how GetFriendInfoByIndex spells a name (surname with space
--     or hyphen?), and whether guid is there for offline friends too
--   * allies: one Recent Allies entry's interactions (type, description,
--     time), for a tooltip later
-- Per character by GUID, the newest login only.
ns.add("friends", function()
    local guid = UnitGUID("player")
    if not guid then return end
    local start = GetTime()
    -- Forever may run friends through Battle.net ("title friends") instead
    -- of the per-character list; these say which system is on
    local out = { name = UnitName("player"), events = {},
        legacy = C_FriendList.IsLegacyFriendSystemEnabled and C_FriendList.IsLegacyFriendSystemEnabled(),
        titleFriends = C_BattleNet and C_BattleNet.AreTitleFriendsEnabled and C_BattleNet.AreTitleFriendsEnabled() }
    ns.store("friends")[guid] = out
    local function sizes()
        return string.format("friends %d, ignores %d", C_FriendList.GetNumFriends(), C_FriendList.GetNumIgnores())
    end
    local function sample()
        for i = 1, C_FriendList.GetNumFriends() do
            local info = C_FriendList.GetFriendInfoByIndex(i)
            if info then
                out.friend = string.format("name %q, guid %s, connected %s, notes %d chars",
                    tostring(info.name), info.guid and "yes" or "no", tostring(info.connected),
                    #(info.notes or ""))
                if not info.connected then return end -- an offline one says most
            end
        end
    end
    local function allies()
        if not (C_RecentAllies and C_RecentAllies.IsSystemEnabled and C_RecentAllies.IsSystemEnabled()) then
            out.allies = "system off"
            return
        end
        -- TryRequestRecentAlliesData is protected (ADDON_ACTION_FORBIDDEN in
        -- Forever); the data comes once the game asks, RECENT_ALLIES_DATA_READY
        if not C_RecentAllies.IsRecentAllyDataReady() then return end
        local list = C_RecentAllies.GetRecentAllies()
        local ally = list and list[1]
        if not ally then out.allies = "none"; return end
        local interactions = {}
        for i, it in ipairs(ally.interactionData and ally.interactionData.interactions or {}) do
            if i > 5 then break end
            interactions[i] = string.format("%s | %s | %s", tostring(it.type), tostring(it.description),
                it.timestamp and date("%Y-%m-%d %H:%M", it.timestamp) or "?")
        end
        out.allies = { count = #list, interactions = interactions }
    end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({ "FRIENDLIST_UPDATE", "IGNORELIST_UPDATE", "RECENT_ALLIES_DATA_READY" }) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        if #out.events < 20 then
            out.events[#out.events + 1] = string.format("%.1f s %s: %s", GetTime() - start, event, sizes())
        end
        if event == "FRIENDLIST_UPDATE" then sample() end
        allies()
    end)
    C_FriendList.ShowFriends()
    allies()
end)

-- Secret values: Forever has Retail's addon restrictions (C_Secrets, secret
-- predicates in the API docs). In combat, aura and cooldown values may come
-- back secret: readable only by Blizzard widgets, not comparable in Lua.
-- Records whether restrictions are on, which player auras and values turn
-- secret in combat, and whether a secret stack count still drives a status
-- bar, a curve-driven alpha and a stack text (the ways a stack display could
-- work without comparing the count). Store "secrets".
-- Parent of the secret probes' test widgets. A Cooldown frame shows itself
-- once it gets a value; under a hidden parent nothing of them ever draws.
local hidden = CreateFrame("Frame", nil, UIParent)
hidden:Hide()

ns.add("secrets", function()
    local store = ns.store("secrets")
    store.secrecy = type(store.secrecy) == "table" and store.secrecy or {}
    store.display = type(store.display) == "table" and store.display or {}
    local secret = issecretvalue or function() return false end
    local function show(v)
        if secret(v) then return "SECRET" end
        return tostring(v)
    end
    local function call(fn, ...)
        if not fn then return "missing" end
        local r = { pcall(fn, ...) }
        if not r[1] then return "error " .. tostring(r[2]):sub(1, 80) end
        return show(r[2])
    end
    local function restricted()
        return call(C_Secrets and C_Secrets.HasSecretRestrictions)
    end

    -- out of combat: which secrecy level each player aura has
    local function levels()
        for i = 1, 40 do
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or not a then break end
            if not secret(a.spellId) and C_Secrets and C_Secrets.GetSpellAuraSecrecy then
                store.secrecy[a.spellId] = (secret(a.name) and "?" or a.name) .. " | "
                    .. call(C_Secrets.GetSpellAuraSecrecy, a.spellId)
            end
        end
    end

    local bar = CreateFrame("StatusBar", nil, hidden)
    bar:SetMinMaxValues(0, 8)
    bar:Hide()
    local tex = hidden:CreateTexture()
    tex:Hide()
    local text = hidden:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    text:Hide()
    local curve = C_CurveUtil and C_CurveUtil.CreateCurve and C_CurveUtil.CreateCurve()
    if curve then
        pcall(curve.SetType, curve, Enum.LuaCurveType.Step)
        curve:AddPoint(0, 0)
        curve:AddPoint(3, 1) -- like a pip shown from 3 stacks
    end

    -- a stack count that is secret: does it still reach the widgets?
    local function tryDisplay(a)
        local apps = a.applications
        local d = store.display
        d.when = date("%Y-%m-%d %H:%M:%S")
        d.spell = show(a.spellId)
        d.applications = show(apps)
        d.statusBar = call(bar.SetValue, bar, apps) .. " -> " .. call(bar.GetValue, bar)
        if curve then
            local ok, y = pcall(curve.Evaluate, curve, apps)
            d.curve = ok and show(y) or ("error " .. tostring(y):sub(1, 80))
            d.alpha = ok and call(tex.SetAlpha, tex, y) or "skipped"
        else
            d.curve = "no C_CurveUtil"
        end
        d.countText = call(C_UnitAuras.GetAuraApplicationDisplayCount, "player", a.auraInstanceID, 1, 9)
        local ok, s = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, "player", a.auraInstanceID, 1, 9)
        d.setText = ok and call(text.SetText, text, s) or "skipped"
    end

    local fight = 0
    local function sample(source)
        local parts = {}
        local shown = false
        for i = 1, 40 do
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok then parts[#parts + 1] = "error " .. tostring(a):sub(1, 60); break end
            if not a then break end
            if issecrettable and issecrettable(a) then
                parts[#parts + 1] = i .. ":SECRET TABLE"
            else
                parts[#parts + 1] = string.format("%d:%s x%s", i, show(a.spellId), show(a.applications))
                -- the first aura with stacks, or else any aura, tests the widgets
                if not shown and (secret(a.applications) or (a.applications or 0) > 1) then
                    tryDisplay(a)
                    shown = true
                end
            end
        end
        local byId = {}
        for id in pairs(store.secrecy) do
            local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
            byId[#byId + 1] = id .. (not ok and "=err" or a and "=data" or "=nil")
        end
        table.sort(byId)
        ns.remember(store, 40, source, "fight " .. fight, "restricted " .. restricted(),
            "health " .. call(UnitHealth, "player"), "power " .. call(UnitPower, "player"),
            "soulshards " .. call(C_Item.GetItemCount, 6265),
            "spellpower " .. call(GetSpellBonusDamage, 2),
            "targetType " .. call(UnitCreatureType, "target"),
            "auras " .. table.concat(parts, " "), "byId " .. table.concat(byId, " "))
    end

    local lastAura = 0
    local inFight = false
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            inFight = true
            fight = fight + 1
            -- REGEN_DISABLED comes before the lockdown starts
            C_Timer.After(0.5, function() sample("combat start") end)
        elseif event == "PLAYER_REGEN_ENABLED" then
            inFight = false
            C_Timer.After(0.5, function() sample("combat end"); levels() end)
        elseif event == "UNIT_AURA" and inFight and GetTime() - lastAura > 2 then
            lastAura = GetTime()
            sample("aura in combat")
        elseif event == "UNIT_AURA" and not inFight then
            levels()
        end
    end)
    store.functions = string.format("issecretvalue %s, issecrettable %s, C_Secrets %s, C_CurveUtil %s",
        tostring(issecretvalue ~= nil), tostring(issecrettable ~= nil),
        tostring(C_Secrets ~= nil), tostring(C_CurveUtil ~= nil))
    levels()
    sample("login")
end)

-- Secret values, round 2. Round 1 showed: in combat GetAuraDataByIndex
-- refuses tainted callers outright. Left to try: the UNIT_AURA payload and
-- the functions keyed by aura instance ID, with IDs remembered before the
-- fight or taken from the payload, and whether their results (secret or
-- not) still drive widgets: a stack text, a status bar timer, a cooldown
-- swipe, a status bar value and a curve-driven alpha. Store "secrets2".
ns.add("secrets2", function()
    local store = ns.store("secrets2")
    local secret = issecretvalue or function() return false end
    local function show(v)
        if secret(v) then return "SECRET" end
        if issecrettable and type(v) == "table" and issecrettable(v) then return "SECRETTABLE" end
        return tostring(v)
    end
    -- "ok <first result>" or "error <message>"
    local function call(fn, ...)
        if not fn then return "missing", nil end
        local r = { pcall(fn, ...) }
        if not r[1] then return "error " .. tostring(r[2]):sub(1, 70), nil end
        return "ok " .. show(r[2]), r[2]
    end

    local bar = CreateFrame("StatusBar", nil, hidden)
    bar:SetMinMaxValues(0, 8)
    bar:Hide()
    local timer = CreateFrame("StatusBar", nil, hidden)
    timer:Hide()
    local cd = CreateFrame("Cooldown", nil, hidden, "CooldownFrameTemplate")
    cd:Hide()
    local tex = hidden:CreateTexture()
    tex:Hide()
    local text = hidden:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    text:Hide()
    local curve = C_CurveUtil.CreateCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    curve:AddPoint(0, 0)
    curve:AddPoint(3, 1)

    -- every way to get at one aura instance and put it on screen
    local function probeInstance(id)
        local out = {}
        local r, data = call(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", id)
        out[#out + 1] = "data " .. r
        if type(data) == "table" and not (issecrettable and issecrettable(data)) then
            out[#out + 1] = "spell " .. show(data.spellId) .. " apps " .. show(data.applications)
            local apps = data.applications
            out[#out + 1] = "bar " .. (call(bar.SetValue, bar, apps))
            local cr, y = call(curve.Evaluate, curve, apps)
            out[#out + 1] = "curve " .. cr
            if cr:find("^ok") then out[#out + 1] = "alpha " .. (call(tex.SetAlpha, tex, y)) end
        end
        local tr, s = call(C_UnitAuras.GetAuraApplicationDisplayCount, "player", id, 1, 9)
        out[#out + 1] = "count " .. tr
        if tr:find("^ok") then out[#out + 1] = "setText " .. (call(text.SetText, text, s)) end
        local dr, dur = call(C_UnitAuras.GetAuraDuration, "player", id)
        out[#out + 1] = "duration " .. dr
        if dr:find("^ok") then
            out[#out + 1] = "timer " .. (call(timer.SetTimerDuration, timer, dur))
            out[#out + 1] = "swipe " .. (call(cd.SetCooldownFromDurationObject, cd, dur))
        end
        out[#out + 1] = "expires " .. (call(C_UnitAuras.DoesAuraHaveExpirationTime, "player", id))
        return table.concat(out, ", ")
    end

    local known = {} -- instance IDs seen out of combat
    local function rememberIDs()
        known = {}
        local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "player", "HELPFUL")
        if ok and type(ids) == "table" then
            for _, id in ipairs(ids) do known[#known + 1] = id end
        end
    end

    local inFight, fight, lines = false, 0, 0
    local function sample(source, info)
        if lines >= 12 then return end -- per fight, keeps the log readable
        lines = lines + 1
        local parts = { source, "fight " .. fight }
        parts[#parts + 1] = "instanceIDs " .. (call(C_UnitAuras.GetUnitAuraInstanceIDs, "player", "HELPFUL"))
        if info then
            parts[#parts + 1] = "payload " .. show(info) .. " full " .. show(info.isFullUpdate)
            local added = info.addedAuras
            parts[#parts + 1] = "added " .. (added and (#added .. " " .. show(added)) or "none")
            for i, a in ipairs(added or {}) do
                if i > 3 then break end
                if issecrettable and issecrettable(a) then
                    parts[#parts + 1] = "a" .. i .. " SECRETTABLE"
                else
                    parts[#parts + 1] = string.format("a%d id %s spell %s apps %s name %s", i,
                        show(a.auraInstanceID), show(a.spellId), show(a.applications), show(a.name))
                    if not secret(a.auraInstanceID) then
                        parts[#parts + 1] = "a" .. i .. " -> " .. probeInstance(a.auraInstanceID)
                    end
                end
            end
            local upd = info.updatedAuraInstanceIDs
            if upd and upd[1] then
                parts[#parts + 1] = "updated " .. show(upd[1]) .. " -> "
                    .. (secret(upd[1]) and "skipped" or probeInstance(upd[1]))
            end
        end
        if known[1] then parts[#parts + 1] = "known " .. known[1] .. " -> " .. probeInstance(known[1]) end
        -- the Cooldown Manager's own stack text: can an addon pass it on?
        for _, viewer in ipairs({ BuffIconCooldownViewer, BuffBarCooldownViewer }) do
            for _, item in ipairs(viewer and viewer.GetItemFrames and viewer:GetItemFrames() or {}) do
                local fs = item.GetApplicationsFontString and item:GetApplicationsFontString()
                if fs and item:IsShown() then
                    local gr, t = call(fs.GetText, fs)
                    parts[#parts + 1] = "viewer " .. show(item.GetSpellID and item:GetSpellID()) .. " text " .. gr
                        .. " setText " .. (call(text.SetText, text, t)) .. " tonumber " .. (call(tonumber, t))
                    break
                end
            end
        end
        ns.remember(store, 60, unpack(parts))
    end

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:SetScript("OnEvent", function(_, event, _, info)
        if event == "PLAYER_REGEN_DISABLED" then
            inFight, fight, lines = true, fight + 1, 0
            C_Timer.After(0.5, function() sample("combat start") end)
        elseif event == "PLAYER_REGEN_ENABLED" then
            inFight = false
            C_Timer.After(0.5, function() lines = 0; sample("combat end"); rememberIDs() end)
        elseif event == "UNIT_AURA" then
            if inFight then sample("aura in combat", info) else rememberIDs() end
        end
    end)
    -- which buffs the Cooldown Manager offers this character at all
    local function offered(category)
        local ok, ids = pcall(C_CooldownViewer.GetCooldownViewerCategorySet, category, true)
        if not ok or type(ids) ~= "table" then return "error" end
        local names = {}
        for _, id in ipairs(ids) do
            local info = C_CooldownViewer.GetCooldownViewerCooldownInfo(id)
            local spell = info and info.spellID
            names[#names + 1] = (spell and C_Spell.GetSpellName(spell) or "?") .. " " .. tostring(spell)
        end
        return table.concat(names, ", ")
    end
    if C_CooldownViewer and Enum.CooldownViewerCategory then
        store.trackedBuff = offered(Enum.CooldownViewerCategory.TrackedBuff)
        store.trackedBar = offered(Enum.CooldownViewerCategory.TrackedBar)
    end
    rememberIDs()
    sample("login")
end)
