-- The "absorb" probe against a fake client: it logs on UNIT_ABSORB_AMOUNT_CHANGED
-- and on entering and leaving combat, reads the player's absorbs with the calls
-- Blizzard's UnitFrame.lua makes, notes secret values without computing with
-- them, tests a hidden StatusBar with pcall, keeps only the newest lines, and
-- logs once from its menu entry.
-- Usage: direnv exec . lua tools/probe-absorb-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()
local function yes(cond, what) check(what, cond and true or false, true) end

local t = 0
function GetTime() t = t + 0.5; return t end
function GetBuildInfo() return "0.0.0", "0", "stub", 0 end
time = os.time
date = os.date
SlashCmdList = {}
function geterrorhandler() return function() end end
C_Timer = { After = function(_, f) f() end, NewTicker = function() return { Cancel = function() end } end }
function GetNumMacros() return 0, 0 end
function UnitGUID() return "Player-1" end

local handlers, registered, unitEvents = {}, {}, {}
local barRejects = false
function CreateFrame(kind)
    local f = {}
    function f:RegisterEvent(e) registered[e] = true end
    function f:RegisterUnitEvent(e, unit) unitEvents[e] = unit end
    function f:UnregisterAllEvents() end
    function f:UnregisterEvent() end
    function f:SetScript(_, fn) handlers[#handlers + 1] = fn; self.onEvent = fn end
    function f:Hide() end
    if kind == "StatusBar" then
        function f:SetMinMaxValues() if barRejects then error("secret in range") end end
        function f:SetValue(v) if barRejects then error("secret in value") end self.value = v end
        function f:SetReverseFill() end
        function f:GetValue() return self.value end
    end
    return f
end

local combat, absorb = false, 0
-- a secret value as the client has it: tostring, format and concat raise or
-- hand on a secret, so nothing derived from it may reach the log
local secret = setmetatable({}, {
    __tostring = function() error("secret value has no text") end,
    __concat = function() error("secret value in concat") end,
})
function InCombatLockdown() return combat end
function UnitGetTotalAbsorbs() return absorb end
function UnitGetTotalHealAbsorbs() return 0 end
local health = 900
function UnitHealth() return health end
function UnitHealthMax() return 1000 end

local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
handlers[1]() -- Probe.lua's own frame: PLAYER_LOGIN runs all probes
local watcher
for _, f in ipairs(handlers) do watcher = f end

local function recent() return BoProbeDB.results.absorb.recent or {} end
yes(registered.PLAYER_REGEN_DISABLED and registered.PLAYER_REGEN_ENABLED, "watches both combat events")
yes(unitEvents.UNIT_ABSORB_AMOUNT_CHANGED == "player", "watches the absorb event for the player only")

absorb = 250
watcher(nil, "UNIT_ABSORB_AMOUNT_CHANGED", "player")
local lines = recent()
yes(#lines == 3, "one event logs three lines, got " .. #lines)
yes(lines[1]:find("absorb: 250 (no issecretvalue)", 1, true), "first line has the absorb value and the secret note: " .. tostring(lines[1]))
yes(lines[2]:find("absorb bar: SetMinMaxValues ok, SetValue ok", 1, true), "absorb bar accepted: " .. tostring(lines[2]))

-- secret values, as in the game (even out of combat): the snapshot must not
-- build a string from them, still runs the bar tests, and logs only flags
function issecretvalue(v) return v == secret end
absorb, health = secret, secret
watcher(nil, "UNIT_ABSORB_AMOUNT_CHANGED")
lines = recent()
yes(#lines == 6, "a secret value still logs three lines, got " .. #lines)
yes(lines[4]:find("absorb: table (secret)", 1, true) and lines[4]:find("max: 1000 (plain)", 1, true), "values logged as flags only: " .. tostring(lines[4]))
yes(lines[5]:find("SetMinMaxValues ok, SetValue ok, SetReverseFill ok, GetValue table (secret)", 1, true), "bar test ran with the secret: " .. tostring(lines[5]))
yes(lines[6]:find("health bar: SetMinMaxValues ok", 1, true), "health bar test ran: " .. tostring(lines[6]))

-- a rejecting bar is logged as ERR, in combat
barRejects = true
combat = true
watcher(nil, "PLAYER_REGEN_DISABLED")
lines = recent()
yes(lines[#lines - 2]:find("combat", 1, true) and not lines[#lines - 2]:find("no combat", 1, true), "combat flag logged")
yes(lines[#lines - 1]:find("SetMinMaxValues ERR", 1, true) and lines[#lines - 1]:find("SetValue ERR", 1, true), "bar errors logged: " .. tostring(lines[#lines - 1]))

-- an error nobody foresaw still lands in the store as text
local savedMax = UnitHealthMax
UnitHealthMax = function() error(secret) end
local n = #recent()
watcher(nil, "PLAYER_REGEN_ENABLED")
yes(#recent() > n, "an error inside the snapshot still logs")
UnitHealthMax = savedMax
barRejects = false

-- a client without the API logs "no such function" instead of failing
local savedAbsorbs = UnitGetTotalAbsorbs
UnitGetTotalAbsorbs = nil
watcher(nil, "PLAYER_REGEN_ENABLED")
yes(recent()[#recent() - 2]:find("absorb: no such function", 1, true), "missing API noted")
UnitGetTotalAbsorbs = savedAbsorbs

-- only the newest lines stay
for _ = 1, 30 do watcher(nil, "UNIT_ABSORB_AMOUNT_CHANGED") end
yes(#recent() == 40, "keeps the newest 40 lines, got " .. #recent())

-- menu entry: logs once and says to reload
local entry
for _, item in ipairs(BoStuffMenu) do if item.text == "Probe: absorb check" then entry = item end end
yes(entry and entry.icon, "menu entry with an icon")
local said, real = {}, print
print = function(s) said[#said + 1] = s end
entry.func()
print = real
yes(#recent() == 40 and recent()[40]:find("menu", 1, true), "menu run logs a snapshot")
yes(said[1] and said[1]:find("Reload to save", 1, true), "menu run says to reload")
finish()
