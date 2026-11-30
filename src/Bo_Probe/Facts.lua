-- Client facts: assumptions about how the client behaves, measured once in
-- the game with as little work for the player as possible. A fact is
-- ns.fact(id, stage, question, fn, opts); ClientFacts.lua lists them, the
-- answers land in BoProbeDB.facts, and tools/client-facts.lua turns them into
-- data/client-facts.md. A fact is measured once per client build: at login,
-- every fact (per situation) whose saved record has an answer, no error, is
-- no refused combat answer and carries the current build (GetBuildInfo) is
-- done and never runs again; a new build, a missing record or an error makes
-- it pending. With nothing pending no listener is made. Stages say when a
-- pending fact runs, once per session:
--   login   at PLAYER_LOGIN
--   combat  in the first fight, once InCombatLockdown() is true: the client
--           sends PLAYER_REGEN_DISABLED before the lockdown starts, so the
--           stage waits a few frames for it (see runCombatStage)
--   press   on the first gamepad button the player presses anyway, once out
--           of combat and once in combat (opts.only limits it to one)
-- fn(record, prepared, ctx) returns the answer: a string, number or boolean,
-- or a flat table of those. prepared is what opts.setup() returned at login
-- (things a combat fact needs made out of combat). ctx.set(answer) replaces
-- the answer later; ctx.after(delay, f) runs f(record) after delay seconds
-- and takes its return value as the answer; press facts also get ctx.button,
-- ctx.inCombat and ctx.listener.
-- The package never injects input: the listener only hears what the player
-- presses anyway and lets it propagate to the game.
local _, ns = ...

local OUT, IN = "out-of-combat", "in-combat"
local STAGES = { login = true, combat = true, press = true }
local BLOCKED = { "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "MACRO_ACTION_BLOCKED" }

local defs = {}
local done = {}      -- ["id/situation"] = true, this session only
local prepared = {}  -- setup results by id
local current        -- the record that blocked events are attributed to
local listener       -- the frame that hears gamepad buttons
local listenerOn = false
local startAfterCombat, stopAfterCombat = false, false
local combatChecking = false -- a runCombatStage chain is waiting for the lockdown

function ns.fact(id, stage, question, fn, opts)
    assert(STAGES[stage], "fact " .. tostring(id) .. ": unknown stage " .. tostring(stage))
    defs[#defs + 1] = {
        id = id, stage = stage, question = question, fn = fn,
        setup = opts and opts.setup, only = opts and opts.only,
    }
end

-- Pure: true when a combat fact's answer says it was not measured in combat
-- (a lockdown or inCombat flag that is false). tools/client-facts.lua holds
-- the same rule for records written before the engine refused them; those
-- hold the text "false", because normalize used to turn false into text.
local function outOfCombat(answer)
    if type(answer) ~= "table" then return false end
    for k, v in pairs(answer) do
        if (k == "inCombat" or tostring(k):match("lockdown$")) and (v == false or v == "false") then return true end
    end
    return false
end
ns.answerOutOfCombat = outOfCombat

-- Pure: what a fact may store. Scalars stay, a table is copied flat, the
-- rest becomes text, so SavedVariables holds nothing that cannot be read back.
local function normalize(answer)
    local kind = type(answer)
    if kind == "string" or kind == "number" or kind == "boolean" then return answer end
    if kind ~= "table" then return tostring(answer) end
    local flat = {}
    for k, v in pairs(answer) do
        local vk = type(v)
        -- not "cond and v or ...": that turns false into the text "false"
        if vk == "string" or vk == "number" or vk == "boolean" then flat[tostring(k)] = v else flat[tostring(k)] = tostring(v) end
    end
    return flat
end
ns.normalizeFact = normalize

-- The situations a fact is answered in: press facts per situation, the
-- others once (nil).
local function situations(def)
    if def.stage ~= "press" then return { false } end
    return def.only and { def.only } or { OUT, IN }
end

local function key(def, situation) return def.id .. "/" .. tostring(situation) end

local function save(def, situation, record)
    local facts = BoProbeDB.facts
    if def.stage ~= "press" then
        facts[def.id] = record
        return
    end
    local per = facts[def.id]
    -- a record here (it has a time) is from when the fact had another stage
    if type(per) ~= "table" or per.time then per = {} end
    facts[def.id] = per
    per[situation] = record
end

local function newRecord()
    return { time = time(), build = ns.buildString(), blocked = {} }
end

-- Blocked events fire while the call runs; the record keeps listening until
-- the next frame in case the client delivers them late.
local function release(record)
    C_Timer.After(0, function()
        if current == record then current = nil end
    end)
end

local function execute(def, situation, extra)
    local record = newRecord()
    current = record
    local ctx = extra or {}
    function ctx.set(answer)
        record.answer, record.error = normalize(answer), nil
    end
    function ctx.after(delay, f)
        C_Timer.After(delay, function()
            current = record
            local ok, result = pcall(f, record)
            if ok then
                ctx.set(result)
            else
                record.answer, record.error = nil, tostring(result)
            end
            release(record)
        end)
    end
    local ok, result = pcall(def.fn, record, prepared[def.id], ctx)
    if not ok then
        record.error = tostring(result)
    elseif result ~= nil then
        ctx.set(result)
    end
    -- Invalid stays invalid: an answer that says it was not measured in combat
    -- is never kept, and the fact stays pending for the next fight.
    if def.stage == "combat" and outOfCombat(record.answer) then
        release(record)
        return false
    end
    save(def, situation, record)
    done[key(def, situation)] = true
    release(record)
    return true
end

-- A fact that cannot run at all still leaves its reason as the answer.
local function fail(def, why)
    for _, situation in ipairs(situations(def)) do
        local record = newRecord()
        record.error = why
        save(def, situation, record)
        done[key(def, situation)] = true
    end
end

-- Pure: a saved record that settles its fact for this client build.
local function measured(def, record, build)
    return type(record) == "table" and record.build == build
        and record.answer ~= nil and record.error == nil
        and not (def.stage == "combat" and outOfCombat(record.answer))
end

-- Marks every fact measured on this build as done (see the header).
local function markMeasured()
    local build = ns.buildString()
    for _, def in ipairs(defs) do
        local record = BoProbeDB.facts[def.id]
        for _, situation in ipairs(situations(def)) do
            local saved = record
            if def.stage == "press" then saved = type(record) == "table" and not record.time and record[situation] or nil end
            if measured(def, saved, build) then done[key(def, situation)] = true end
        end
    end
end

local function pending(stage, situation)
    local list = {}
    for _, def in ipairs(defs) do
        if def.stage == stage then
            for _, s in ipairs(situations(def)) do
                if (not situation or s == situation) and not done[key(def, s)] then
                    list[#list + 1] = { def = def, situation = s }
                end
            end
        end
    end
    return list
end

local function pendingOf(def)
    local list = {}
    for _, s in ipairs(situations(def)) do
        if not done[key(def, s)] then list[#list + 1] = s end
    end
    return list
end

local function say(text)
    print("|cff88ccffProbe|r facts: " .. text)
end

-- Listener -----------------------------------------------------------------

local stopListener

local function onPress(_, button)
    local frame = listener
    if not listenerOn or BoProbeDB.factsOff then return end
    local inCombat = InCombatLockdown() and true or false
    local situation = inCombat and IN or OUT
    for _, item in ipairs(pending("press", situation)) do
        execute(item.def, item.situation, { button = button, inCombat = inCombat, listener = frame })
    end
    if #pending("press") == 0 then stopListener() end
end

-- Makes the listener pass input on, then turns it on: in that order, so a
-- press is never taken without being handed on. Returns nil, why when it
-- cannot be sure; then nothing is enabled.
local function enableListener()
    if not listener then
        local frame = CreateFrame("Frame")
        for _, method in ipairs({ "SetPropagateKeyboardInput", "GetPropagateKeyboardInput", "EnableGamePadButton" }) do
            if type(frame[method]) ~= "function" then return nil, method .. " is missing" end
        end
        frame:SetScript("OnGamePadButtonDown", function(...)
            local ok, err = pcall(onPress, ...)
            if not ok then geterrorhandler()(err) end
        end)
        listener = frame
    end
    local ok, err = pcall(listener.SetPropagateKeyboardInput, listener, true)
    if not ok then return nil, "SetPropagateKeyboardInput failed: " .. tostring(err) end
    local readOk, on = pcall(listener.GetPropagateKeyboardInput, listener)
    if not readOk or on ~= true then return nil, "propagate is not on after setting it: " .. tostring(on) end
    ok, err = pcall(listener.EnableGamePadButton, listener, true)
    if not ok then return nil, "EnableGamePadButton failed: " .. tostring(err) end
    listenerOn = true
    return true
end

local function startListener()
    if listenerOn or #pending("press") == 0 then return end
    if InCombatLockdown() then
        startAfterCombat = true
        return
    end
    startAfterCombat = false
    local ok, why = enableListener()
    if not ok then
        for _, item in ipairs(pending("press")) do fail(item.def, "listener not enabled: " .. why) end
        say("listener not enabled: " .. why)
    end
end

-- Not in combat: the call is kept for the first calm moment, and the handler
-- ignores presses meanwhile (they still propagate).
function stopListener()
    startAfterCombat = false
    if not listenerOn then return end
    if InCombatLockdown() then
        stopAfterCombat = true
        return
    end
    if pcall(listener.EnableGamePadButton, listener, false) then
        listenerOn, stopAfterCombat = false, false
    else
        stopAfterCombat = true
    end
end

function ns.factsCommand(arg)
    if ns.isRetail then
        say("not in Retail")
    elseif arg == "off" then
        BoProbeDB.factsOff = true
        stopListener()
        say("listener off")
    elseif arg == "on" then
        BoProbeDB.factsOff = nil
        startListener()
        say("listener on")
    end
end

-- Menu ---------------------------------------------------------------------

-- In the Bo's stuff menu, and so in the "Rings: Bo's stuff" ring: with the
-- gamepad in hand nobody types a slash command.
BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, {
    text = "Probe: facts listener on/off",
    func = function() ns.factsCommand(BoProbeDB.factsOff and "on" or "off") end,
})

-- An open question tried by hand: is GamePadOverlapMouseMs (default 2000,
-- "Duration after gamepad+mouse input to switch to just one or the other")
-- the delay before the mouse cursor hides on gamepad input?
local OVERLAP, SHORT = "GamePadOverlapMouseMs", "100"
table.insert(BoStuffMenu, {
    text = "Probe: mouse overlap 100 ms / default",
    func = function()
        local default = C_CVar.GetCVarDefault(OVERLAP)
        local to = C_CVar.GetCVar(OVERLAP) == SHORT and default or SHORT
        C_CVar.SetCVar(OVERLAP, to)
        say(OVERLAP .. " is now " .. tostring(C_CVar.GetCVar(OVERLAP)) .. " (default " .. tostring(default) .. ")")
    end,
})

-- TEMPORARY, goes once Bo has looked at it (README, Working with Bo, rule 1).
-- Blizzard's own "always collapsed" buff frame: BuffFrame.lua reads the CVar
-- `consolidateBuffs` and collapses itself, no addon code touching BuffFrame.
-- The CVar is not in the client's CVar list (.wow-resources), so it may not
-- exist in Forever: say so loudly instead of doing nothing.
local CONSOLIDATE = "consolidateBuffs"
table.insert(BoStuffMenu, {
    text = "Buffs: consolidate on/off",
    func = function()
        local was = C_CVar.GetCVar(CONSOLIDATE)
        if was == nil then
            print("|cffff4040Probe|r buffs: the CVar " .. CONSOLIDATE
                .. " does not exist in this client; nothing changed")
            return
        end
        local to = was == "1" and "0" or "1"
        -- SetCVar refuses an invalid, read-only or secure CVar by raising an error
        local ok, err = pcall(C_CVar.SetCVar, CONSOLIDATE, to)
        if not ok then
            print("|cffff4040Probe|r buffs: SetCVar " .. CONSOLIDATE .. " failed: " .. tostring(err))
            return
        end
        say(CONSOLIDATE .. " is now " .. tostring(C_CVar.GetCVar(CONSOLIDATE)) .. " (was " .. was .. ")")
    end,
})

-- Stages -------------------------------------------------------------------

-- PLAYER_REGEN_DISABLED arrives before InCombatLockdown() is true (measured
-- 30 November: every step of the first combat facts said lockdown false). So
-- the stage looks on the next frame and then every COMBAT_RETRY seconds, and
-- runs only while the lockdown is on; after COMBAT_TRIES looks without it
-- (the fight ended) it gives up and the facts stay pending for the next fight.
local COMBAT_TRIES, COMBAT_RETRY = 5, 0.05

local function runCombatStage(tries)
    C_Timer.After(tries == 1 and 0 or COMBAT_RETRY, function()
        if InCombatLockdown() then
            combatChecking = false
            for _, item in ipairs(pending("combat")) do execute(item.def, item.situation) end
        elseif tries < COMBAT_TRIES then
            runCombatStage(tries + 1)
        else
            combatChecking = false
        end
    end)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        if ns.isRetail then return end
        BoProbeDB = type(BoProbeDB) == "table" and BoProbeDB or {}
        BoProbeDB.facts = type(BoProbeDB.facts) == "table" and BoProbeDB.facts or {}
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        for _, blocked in ipairs(BLOCKED) do self:RegisterEvent(blocked) end
        markMeasured()
        for _, def in ipairs(defs) do
            -- nothing to prepare for a fact that is already measured
            if def.setup and #pendingOf(def) > 0 then
                local ok, result = pcall(def.setup)
                if ok then prepared[def.id] = result else fail(def, "setup failed: " .. tostring(result)) end
            end
        end
        for _, item in ipairs(pending("login")) do execute(item.def, item.situation) end
        if not BoProbeDB.factsOff then startListener() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if not combatChecking and #pending("combat") > 0 then
            combatChecking = true
            runCombatStage(1)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if stopAfterCombat then stopListener() end
        if startAfterCombat and not BoProbeDB.factsOff then startListener() end
    elseif current then
        local args = {}
        for i = 1, select("#", ...) do
            local ok, text = pcall(tostring, (select(i, ...)))
            args[i] = ok and text or "?"
        end
        current.blocked[#current.blocked + 1] = event .. (#args > 0 and (" " .. table.concat(args, " ")) or "")
    end
end)
