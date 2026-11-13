-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login and on /probe; log(...) writes one line into BoProbeDB. Only probes
-- that still answer an open question stay here; a finished one is deleted
-- (git keeps it). A probe that is heavy or rarely needed runs only on
-- "/probe <name>" (run.trigger is that name).
local _, ns = ...

ns.add("client", function(log)
    log("build", GetBuildInfo())
    log("project", WOW_PROJECT_ID, "gamepad", C_GamePad and C_GamePad.IsEnabled and C_GamePad.IsEnabled())
end)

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

-- Class macros: which spell data the rules can rely on. Every spellbook
-- entry with what the rules would ask: helpful/harmful (attack or cast on
-- others), self buff, passive, rank, low rank, power cost (mana = spell,
-- rage/energy = ability), override (self-replacing), talent, level.
local function spellRow(log, index, bank)
    local info = C_SpellBook.GetSpellBookItemInfo(index, bank)
    if not info or not info.spellID then
        log("item", index, info and info.itemType, info and info.name)
        return
    end
    local id = info.spellID
    local costs = {}
    for _, cost in ipairs(C_Spell.GetSpellPowerCost(id) or {}) do
        costs[#costs + 1] = tostring(cost.name or cost.type) .. "=" .. tostring(cost.cost or cost.minCost)
    end
    local function safe(fn, ...)
        if type(fn) ~= "function" then return "missing" end
        local ok, value = pcall(fn, ...)
        if not ok then return "ERR" end
        return value
    end
    log("spell", id, info.name, info.subName,
        "harm", safe(C_Spell.IsSpellHarmful, id), "help", safe(C_Spell.IsSpellHelpful, id),
        "self", safe(C_Spell.IsSelfBuff, id), "passive", info.isPassive,
        "rank", safe(C_Spell.GetSpellSkillLineAbilityRank, id),
        "low", safe(C_SpellBook.IsSpellBookItemLowRank, index, bank),
        "cost", table.concat(costs, ","),
        "override", safe(C_Spell.GetOverrideSpell, id),
        "talent", safe(C_Spell.IsClassTalentSpell, id),
        "level", safe(C_Spell.GetSpellLevelLearned, id))
    local spell = C_Spell.GetSpellInfo(id)
    log("info", id, "cast", spell and spell.castTime, "range", spell and spell.minRange, spell and spell.maxRange,
        "cc", safe(C_Spell.IsSpellCrowdControl, id), "autoattack", safe(C_Spell.IsAutoAttackSpell, id))
    -- The tooltip carries what no API answers: required form or stance,
    -- "Melee Range", reagents, the rank's effect text.
    local tooltip = C_TooltipInfo and C_TooltipInfo.GetSpellByID(id)
    local texts = {}
    for _, row in ipairs(tooltip and tooltip.lines or {}) do
        texts[#texts + 1] = (row.leftText or "") .. (row.rightText and (" | " .. row.rightText) or "")
    end
    log("tooltip", id, table.concat(texts, " // "))
end

ns.add("spells", function(log)
    local _, class = UnitClass("player")
    log("player", class, UnitLevel("player"))
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        log("skillline", line, skill.name, skill.numSpellBookItems)
        for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
            spellRow(log, index, bank)
        end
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

-- Talents (Forever uses the retail trait tree): every node with its spell,
-- so the rules see talent attacks the spellbook doesn't have yet.
ns.add("talents", function(log)
    local configID = C_ClassTalents.GetActiveConfigID()
    local config = configID and C_Traits.GetConfigInfo(configID)
    if not config then
        log("no talent config")
        return
    end
    for _, treeID in ipairs(config.treeIDs or {}) do
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID)) do
            local node = C_Traits.GetNodeInfo(configID, nodeID)
            for _, entryID in ipairs(node and node.entryIDs or {}) do
                local entry = C_Traits.GetEntryInfo(configID, entryID)
                local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                local id = def and def.spellID
                if id then
                    log("talent", id, C_Spell.GetSpellName(id), "ranks", node.ranksPurchased, node.maxRanks,
                        "passive", C_Spell.IsSpellPassive(id), "harm", C_Spell.IsSpellHarmful(id),
                        "help", C_Spell.IsSpellHelpful(id), "override", def.overriddenSpellID)
                end
            end
        end
    end
end)

-- Trainer: everything a class trainer offers, also what needs a higher level
-- and what is already learned. Logged once per class (BoProbeDB is per
-- account), and only from a full class trainer: starting-zone trainers lack
-- the higher spells; profession, weapon, riding and pet trainers are no
-- class trainers. Showing all filters is needed for the dump but gets in the
-- way when playing, so it happens only at class trainers until the class is
-- done, and the filters go back a second later.
ns.add("trainer", function(log)
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("TRAINER_SHOW")
    -- Blizzard's defaults; restoring them, not the state found, also undoes
    -- earlier probe versions that left "used" switched on.
    local DEFAULTS = { available = true, unavailable = true, used = false }
    -- A trainer offering spells up to this level is a full one.
    -- TODO(fix): assumes Forever's level cap is 60; raise if the cap rises.
    local FULL_LEVEL = 60
    local _, class = UnitClass("player")
    BoProbeDB.trainerDone = type(BoProbeDB.trainerDone) == "table" and BoProbeDB.trainerDone or {}
    local done = BoProbeDB.trainerDone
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
            log("trainer", UnitName("npc"), class, count)
            for i = 1, count do
                local name, kind, _, reqLevel, subText = GetTrainerServiceInfo(i)
                log("service", i, name, subText, kind, "level", reqLevel, "cost", (GetTrainerServiceCost(i)))
            end
            done[class] = true
        end
        for filter, on in pairs(DEFAULTS) do
            SetTrainerServiceTypeFilter(filter, on)
        end
        busy = false
    end

    -- At TRAINER_SHOW the list is still empty (first run: 0 services), so
    -- each step waits a second.
    frame:SetScript("OnEvent", function()
        if busy or done[class] then return end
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

-- Consumables and weapon enhancements (Quartermaster's 0C macros): measures
-- what Quartermaster only assumes. One listener for the session, like melee.
--   * Does a temporary enchant running out fire UNIT_INVENTORY_CHANGED? A
--     10 s ticker compares too; "seen by ticker" means no event came.
--   * Does a stone or oil ever change the permanent enchant? Logged per slot
--     from the item link; "PERMANENT CHANGED" marks it.
--   * When does the game ask to replace an enchant (REPLACE_ENCHANT args)?
--   * Does one press use healthstone and potion (mana gem and potion)
--     together? Item casts logged with their time to the hundredth.
--   * Which Well Fed aura ids occur (compare with Quartermaster's table).
local consumables = { log = nil, started = false }

local function startConsumablesLog()
    local function log(...)
        consumables.log(...)
    end
    local function weaponState(slot)
        local link = GetInventoryItemLink("player", slot)
        if not link then return { item = "-" } end
        local permanent = tonumber(link:match("item:%d+:(%d*)")) or 0
        local temp = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot)
        local _, _, _, _, _, _, subclass = C_Item.GetItemInfoInstant(link)
        return { item = link:match("%[(.-)%]"), subclass = subclass, permanent = permanent,
            temp = temp and temp.enchantID or 0, left = temp and math.floor(temp.remainingTimeMs / 1000) or 0 }
    end
    local last = {}
    local function compare(source)
        for _, slot in ipairs({ 16, 17 }) do
            local now, before = weaponState(slot), last[slot]
            if before and now.item == before.item then
                if now.permanent ~= before.permanent then
                    log("PERMANENT CHANGED", slot, now.item, before.permanent, "->", now.permanent, "via", source)
                end
                if now.temp ~= before.temp then
                    log("temp enchant", slot, now.item, before.temp, "->", now.temp, "left", now.left,
                        "was left", before.left, "seen by", source)
                end
            elseif not before or now.item ~= before.item then
                log("weapon", slot, now.item, "subclass", now.subclass, "permanent", now.permanent,
                    "temp", now.temp, "left", now.left)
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
                end
            end
        end
    end
    local fedIds = {}
    local function wellFed()
        local ok, err = pcall(function()
            for i = 1, 40 do
                local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
                if not aura then break end
                if aura.name == "Well Fed" and not fedIds[aura.spellId] then
                    fedIds[aura.spellId] = true
                    log("well fed aura", aura.spellId, aura.icon)
                end
            end
        end)
        if not ok then return end -- auras are secret in combat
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
            log("REPLACE_ENCHANT", ...)
        elseif event == "BAG_UPDATE_DELAYED" then
            mapItemSpells()
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            local _, _, spellID = ...
            if itemSpells[spellID] then
                log("item cast", string.format("%.2f", GetTime()), itemSpells[spellID], spellID)
            end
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

ns.add("consumables", function(log)
    consumables.log = log
    if not consumables.started then
        consumables.started = true
        startConsumablesLog()
    end
end)
