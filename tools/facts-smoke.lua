-- Bo_Probe's client-facts engine (src/Bo_Probe/Facts.lua) against stubs of
-- the game: stages run once and at the right time, answers and errors are
-- stored, blocked events are attributed, and the gamepad listener propagates
-- before it takes input, stops when done and when switched off.
-- Usage: direnv exec . lua tools/facts-smoke.lua   (exit 0 ok, 1 failed)
-- The stubs take and refuse what Blizzard's documentation says: the frame
-- methods need booleans, and SetPropagateKeyboardInput (HasRestrictions) is
-- refused in combat. Calls made in combat are counted: the engine makes none.
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local OUT, IN = "out-of-combat", "in-combat"

-- A fresh game: frames, clock, combat flag; boot() loads the addon files.
local function newGame()
    local game = { frames = {}, inCombat = false, said = {}, combatCalls = 0, calls = {} }
    local function protected()
        if game.inCombat then
            game.combatCalls = game.combatCalls + 1
            error("action blocked in combat")
        end
    end
    function game.fire(event, ...)
        for _, f in ipairs(game.frames) do
            if f.events[event] then f.scripts.OnEvent(f, event, ...) end
        end
    end
    game.clock = stubs.clock()
    _G.CreateFrame = function()
        local f = { events = {}, scripts = {}, propagate = false, padOn = false }
        function f:RegisterEvent(e) self.events[e] = true end
        function f:UnregisterEvent(e) self.events[e] = nil end
        function f:SetScript(name, fn) self.scripts[name] = fn end
        function f:SetPropagateKeyboardInput(on)
            assert(type(on) == "boolean", "bad argument")
            protected()
            game.calls[#game.calls + 1] = "propagate " .. tostring(on)
            if not game.propagateStuck then self.propagate = on end
        end
        function f:GetPropagateKeyboardInput() return self.propagate end
        function f:EnableGamePadButton(on)
            assert(type(on) == "boolean", "bad argument")
            game.calls[#game.calls + 1] = "enable " .. tostring(on)
            if game.inCombat then game.combatCalls = game.combatCalls + 1 end
            self.padOn = on
        end
        game.frames[#game.frames + 1] = f
        return f
    end
    -- A gamepad button press: the listener hears it if it is on, and eats it
    -- unless it propagates.
    function game.press(button)
        game.pressed = (game.pressed or 0) + 1
        for _, f in ipairs(game.frames) do
            if f.padOn and f.scripts.OnGamePadButtonDown then
                f.scripts.OnGamePadButtonDown(f, button)
                if not f.propagate then game.eaten = (game.eaten or 0) + 1 end
            end
        end
    end
    function game.listener()
        for _, f in ipairs(game.frames) do
            if f.scripts.OnGamePadButtonDown then return f end
        end
    end
    _G.InCombatLockdown = function() return game.inCombat end
    _G.GetBuildInfo = function() return "9.9.9", "123", "x", 16001 end
    _G.GetTime = function() return game.clock.now end
    _G.time = os.time
    _G.geterrorhandler = function() return function(err) game.error = err end end
    _G.print = function(text) game.said[#game.said + 1] = text end
    _G.SlashCmdList = {}
    _G.C_CVar = { GetCVar = function() end, GetCVarDefault = function() end, SetCVar = function() end }
    _G.WOW_PROJECT_ID, _G.WOW_PROJECT_MAINLINE = 11, 1
    return game
end

-- Loads Probe.lua and Facts.lua, then define(ns) registers the facts, then
-- the game logs in. db carries SavedVariables over a "reload".
local function boot(game, define, db)
    _G.BoProbeDB = db
    local ns = {}
    assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
    assert(loadfile("src/Bo_Probe/Facts.lua"))("Bo_Probe", ns)
    define(ns)
    game.fire("PLAYER_LOGIN")
    return ns
end

local function count(list, what)
    local n = 0
    for _, v in ipairs(list) do if v == what then n = n + 1 end end
    return n
end

-- login and combat facts, errors, setup -------------------------------------

do
    local game = newGame()
    local runs = { login = 0, combat = 0, setup = 0 }
    boot(game, function(ns)
        ns.fact("a", "login", "q", function() runs.login = runs.login + 1; return { x = 1, y = "z", n = {}, no = false } end)
        ns.fact("bad", "login", "q", function() error("boom") end)
        ns.fact("c", "combat", "q", function(_, prepared)
            runs.combat = runs.combat + 1
            game.fire("ADDON_ACTION_BLOCKED", "Bo_Probe", "Show()")
            return prepared
        end, { setup = function() runs.setup = runs.setup + 1; return "prepared" end })
    end)
    local facts = BoProbeDB.facts
    check("login fact runs at login", runs.login, 1)
    check("login answer stored flat", facts.a.answer.x == 1 and facts.a.answer.y == "z" and type(facts.a.answer.n), "string")
    check("a false answer stays a boolean", type(facts.a.answer.no), "boolean")
    check("record carries the build as Probe.lua formats it", facts.a.build, "9.9.9 (123) 16001")
    check("record carries a time", type(facts.a.time), "number")
    check("a raising fact stores its error", tostring(facts.bad.error):find("boom") ~= nil, true)
    check("a raising fact stores no answer", facts.bad.answer, nil)
    check("setup ran once at login", runs.setup, 1)
    check("combat fact has not run at login", runs.combat, 0)
    -- the client sends the event before the lockdown starts
    game.fire("PLAYER_REGEN_DISABLED")
    check("combat fact does not run inside the event", runs.combat, 0)
    game.inCombat = true
    game.clock.advance(0.1)
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(0.1)
    check("combat fact runs once the lockdown is on, once", runs.combat, 1)
    check("combat fact gets the setup result", facts.c.answer, "prepared")
    check("a blocked event during the fact is attributed to it", facts.c.blocked[1], "ADDON_ACTION_BLOCKED Bo_Probe Show()")
    game.clock.advance(1) -- the record listens until the next frame
    game.fire("ADDON_ACTION_BLOCKED", "Other", "Hide()")
    check("blocked events outside a fact are not recorded", #facts.c.blocked, 1)
    check("login facts do not rerun in combat", runs.login, 1)
    check("no listener without press facts", game.listener(), nil)
    check("no character name in a record", facts.a.name == nil and facts.a.character == nil, true)
end

-- the combat stage waits for the lockdown; a refused answer stays pending ----------

do
    local game = newGame()
    local runs, answerLockdown = 0, true
    boot(game, function(ns)
        ns.fact("c", "combat", "q", function()
            runs = runs + 1
            return { inCombat = InCombatLockdown() and true or false, ["Show.lockdown"] = answerLockdown }
        end)
    end)
    local frame, retry = 0.02, 0.05
    -- the fight ends before the lockdown was ever seen: nothing is recorded
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(1)
    check("no lockdown at all: the fact does not run", runs, 0)
    check("and records nothing", BoProbeDB.facts.c, nil)
    -- the lockdown starts a few frames after the event
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(frame)
    game.clock.advance(frame)
    check("lockdown still off after two frames: still waiting", runs, 0)
    game.inCombat = true
    game.clock.advance(retry)
    check("lockdown on: the next look runs the fact", runs, 1)
    check("and its record says inCombat true", BoProbeDB.facts.c.answer.inCombat, true)
    game.inCombat = false
    -- an answer that says lockdown false is refused and stays pending
    BoProbeDB.facts.c = nil
    runs = 0
    local game2 = newGame()
    boot(game2, function(ns)
        ns.fact("c", "combat", "q", function()
            runs = runs + 1
            return { ["Show.lockdown"] = answerLockdown }
        end)
    end)
    answerLockdown = false
    game2.inCombat = true
    game2.fire("PLAYER_REGEN_DISABLED")
    game2.clock.advance(frame)
    check("a lockdown=false answer ran", runs, 1)
    check("but is never stored", BoProbeDB.facts.c, nil)
    answerLockdown = true
    game2.fire("PLAYER_REGEN_DISABLED")
    game2.clock.advance(frame)
    check("the fact is tried again in the next fight", runs, 2)
    check("and a lockdown=true answer is stored", BoProbeDB.facts.c.answer["Show.lockdown"], true)
end

-- a fact measured on this build is not run again; another build runs it ---------

do
    local runs = { login = 0, combat = 0, press = 0, setup = 0 }
    local function define(ns)
        ns.fact("l", "login", "q", function() runs.login = runs.login + 1; return "ok" end)
        ns.fact("c", "combat", "q", function() runs.combat = runs.combat + 1; return { inCombat = true } end,
            { setup = function() runs.setup = runs.setup + 1 end })
        ns.fact("p", "press", "q", function() runs.press = runs.press + 1; return "ok" end, { only = OUT })
    end
    local game = newGame()
    boot(game, define)
    game.press("PAD1")
    game.inCombat = true
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(0.1)
    check("first build: every fact ran once", runs.login .. runs.combat .. runs.press, "111")
    -- reload on the same build
    local db = BoProbeDB
    game = newGame()
    boot(game, define, db)
    game.press("PAD1")
    game.inCombat = true
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(0.1)
    check("same build: nothing runs again", runs.login .. runs.combat .. runs.press, "111")
    check("same build: no setup for a measured fact", runs.setup, 1)
    check("same build: nothing pending, no listener", game.listener(), nil)
    -- a client patch
    _G.GetBuildInfo = function() return "9.9.10", "124", "x", 16001 end
    game = newGame()
    _G.GetBuildInfo = function() return "9.9.10", "124", "x", 16001 end
    boot(game, define, db)
    game.press("PAD1")
    game.inCombat = true
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(0.1)
    check("new build: every fact runs again", runs.login .. runs.combat .. runs.press, "222")
    check("new build: the record carries the new build", db.facts.l.build, "9.9.10 (124) 16001")
    -- an error, or a refused combat answer, stays pending on the same build
    db.facts.l.answer, db.facts.l.error = nil, "boom"
    game = newGame()
    _G.GetBuildInfo = function() return "9.9.10", "124", "x", 16001 end
    boot(game, define, db)
    check("an error record runs again", runs.login, 3)
    db.facts.c.answer = { inCombat = false }
    game = newGame()
    _G.GetBuildInfo = function() return "9.9.10", "124", "x", 16001 end
    boot(game, define, db)
    game.inCombat = true
    game.fire("PLAYER_REGEN_DISABLED")
    game.clock.advance(0.1)
    check("an out-of-combat answer to a combat fact runs again", runs.combat, 3)
    _G.GetBuildInfo = function() return "9.9.9", "123", "x", 16001 end
end

-- a failing setup is reported, the fact does not run ----------------------------

do
    local game = newGame()
    local ran = false
    boot(game, function(ns)
        ns.fact("s", "combat", "q", function() ran = true end, { setup = function() error("no frame") end })
    end)
    game.fire("PLAYER_REGEN_DISABLED")
    check("failed setup is stored as the answer", tostring(BoProbeDB.facts.s.error):find("setup failed") ~= nil, true)
    check("failed setup: fact does not run", ran, false)
end

-- press facts and the listener ----------------------------------------------------

local function pressDefs(ns, log)
    ns.fact("seen", "press", "q", function(_, _, ctx)
        log[#log + 1] = ctx.button .. (ctx.inCombat and " combat" or " calm")
        return { button = ctx.button, propagate = tostring(ctx.listener:GetPropagateKeyboardInput()) }
    end)
    ns.fact("late", "press", "q", function(_, _, ctx)
        ctx.after(0.2, function() return "later" end)
        return "first"
    end, { only = OUT })
end

do
    local game = newGame()
    local log = {}
    boot(game, function(ns) pressDefs(ns, log) end)
    local listener = game.listener()
    check("listener is enabled at login", listener.padOn, true)
    check("listener propagates before it takes input", game.calls[1] .. "," .. game.calls[2], "propagate true,enable true")
    game.press("PAD1")
    game.press("PAD2")
    local seen = BoProbeDB.facts.seen
    check("press fact runs out of combat once", #log, 1)
    check("press answer out of combat", seen[OUT].answer.button .. seen[OUT].answer.propagate, "PAD1true")
    check("late answer starts as the first", BoProbeDB.facts.late[OUT].answer, "first")
    game.clock.advance(0.3)
    check("ctx.after replaces the answer", BoProbeDB.facts.late[OUT].answer, "later")
    check("listener still on while the combat answer is missing", listener.padOn, true)
    game.inCombat = true
    game.fire("PLAYER_REGEN_DISABLED")
    game.press("PAD3")
    check("press fact runs once more in combat", log[2], "PAD3 combat")
    check("press answer in combat", seen[IN].answer.button, "PAD3")
    check("the out-of-combat answer stays", seen[OUT].answer.button, "PAD1")
    check("in combat the listener is not turned off", listener.padOn, true)
    game.press("PAD4")
    check("no third run", #log, 2)
    game.inCombat = false
    game.fire("PLAYER_REGEN_ENABLED")
    check("after combat the listener stops", listener.padOn, false)
    check("nothing was eaten", game.eaten, nil)
    check("no protected call was made in combat", game.combatCalls, 0)
end

-- facts off survives a reload, on turns it back on -------------------------

do
    local game = newGame()
    local log = {}
    local ns = boot(game, function(ns) pressDefs(ns, log) end)
    local listener = game.listener()
    ns.factsCommand("off")
    check("facts off stops the listener at once", listener.padOn, false)
    check("facts off is remembered", BoProbeDB.factsOff, true)
    game.press("PAD1")
    check("no press fact runs while off", #log, 0)
    local db = BoProbeDB
    local game2 = newGame()
    local ns2 = boot(game2, function(ns) pressDefs(ns, {}) end, db)
    check("after a reload the listener is not even created", game2.listener(), nil)
    ns2.factsCommand("on")
    check("facts on enables the listener", game2.listener() and game2.listener().padOn, true)
    check("facts on clears the flag", BoProbeDB.factsOff, nil)
    -- off during combat: no call in combat, stopped afterwards
    game2.inCombat = true
    ns2.factsCommand("off")
    check("facts off in combat makes no protected call", game2.combatCalls, 0)
    game2.press("PAD1")
    check("facts off in combat: presses are ignored", BoProbeDB.facts.seen, nil)
    game2.inCombat = false
    game2.fire("PLAYER_REGEN_ENABLED")
    check("facts off in combat: the listener stops after combat", game2.listener().padOn, false)
end

-- a listener that cannot propagate is not enabled ---------------------------------

do
    local game = newGame()
    game.propagateStuck = true
    boot(game, function(ns) pressDefs(ns, {}) end)
    check("a listener that cannot propagate is never enabled", count(game.calls, "enable true"), 0)
    check("the press fact records why", tostring(BoProbeDB.facts.seen[OUT].error):find("listener not enabled") ~= nil, true)
    game.press("PAD1")
    check("no input was taken", game.eaten, nil)
end

-- Retail ---------------------------------------------------------------------------

do
    local game = newGame()
    _G.WOW_PROJECT_ID = 1
    boot(game, function(ns) ns.fact("a", "login", "q", function() return 1 end) end)
    _G.WOW_PROJECT_ID = 11
    check("facts do not run in Retail", BoProbeDB.facts, nil)
end

-- every menu entry of the facts engine brings an icon (the Bo's stuff ring shows it)
do
    local game = newGame()
    _G.BoStuffMenu = nil
    boot(game, function() end)
    local missing = 0
    for _, item in ipairs(BoStuffMenu) do if not item.icon then missing = missing + 1 end end
    check("the facts engine adds one menu entry", #BoStuffMenu, 1)
    check("and each has an icon", missing, 0)
    -- entries of other addons are above or below by load order; Probe's go to the front
    _G.BoStuffMenu = { { text = "Early" } }
    boot(newGame(), function() end)
    check("facts entries go in front of an earlier addon's", BoStuffMenu[#BoStuffMenu].text, "Early")
    _G.BoStuffMenu = nil
end

-- the answered overlap probe: a CVar it left at 100 is reset once at login ---

do
    local cvars = { GamePadOverlapMouseMs = "100" }
    local game = newGame()
    _G.C_CVar = {
        GetCVar = function(name) return cvars[name] end,
        GetCVarDefault = function() return "2000" end,
        SetCVar = function(name, value) cvars[name] = value end,
    }
    boot(game, function() end)
    check("a CVar left at 100 goes back to its default", cvars.GamePadOverlapMouseMs, "2000")
    check("and says so once", count(game.said, "|cff88ccffProbe|r facts: GamePadOverlapMouseMs was 100 from an old probe, back to its default 2000"), 1)
    cvars.GamePadOverlapMouseMs = "500"
    local again = newGame()
    _G.C_CVar = { GetCVar = function(name) return cvars[name] end, GetCVarDefault = function() return "2000" end,
        SetCVar = function(name, value) cvars[name] = value end }
    boot(again, function() end)
    check("another value is left alone", cvars.GamePadOverlapMouseMs, "500")
end

-- the real list loads and registers ------------------------------------------------

do
    local ids = {}
    assert(loadfile("src/Bo_Probe/ClientFacts.lua"))("Bo_Probe", { fact = function(id, stage)
        ids[#ids + 1] = id .. ":" .. stage
    end })
    check("ClientFacts.lua registers the nine facts", table.concat(ids, " "),
        "icon-file-4644002:login freelook-api:login cvar-gamepad-cursor:login blizzard-navigation:login " ..
        "own-frame-in-combat:combat secure-button-in-combat:combat click-hidden-button:press gamepad-press-seen:press freelook-on-press:press")
end

finish()
