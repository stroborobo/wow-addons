-- The watch topic "equipcursor": one line per equipment change with the
-- freelook state before, after the change and 0.3 s later, in or out of
-- combat, and the blocked actions meanwhile.
-- Usage: direnv exec . lua tools/probe-equipcursor-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()
local clock = stubs.clock()
local fire = stubs.frames()
_G.GetTime = function() return clock.now end
_G.GetBuildInfo = function() return "0.0.0", "0", "stub", 0 end
_G.time = os.time
_G.date = os.date
_G.SlashCmdList = {}
_G.GetNumMacros = function() return 0, 0 end
_G.geterrorhandler = function() return function() end end
_G.UnitGUID = function() return "Player-1" end

local freelook, cursor, combat = true, nil, false
local control = false
_G.IsGamePadFreelookEnabled = function() return freelook end
_G.IsGamePadCursorControlEnabled = function() return control end
_G.GetCursorInfo = function() return cursor end
_G.InCombatLockdown = function() return combat end

-- Probe.lua's own frame is the first one: its event starts the run
local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
fire("PLAYER_LOGIN")
local ok = BoProbeDB and BoProbeDB.results
-- another probe may be the first to touch the watch store: run the topic by hand
check("the run started", ok ~= nil, true)
clock.advance(1)

cursor = "item"; fire("CURSOR_CHANGED"); freelook = false; control = true
cursor = nil; fire("CURSOR_CHANGED")
fire("PLAYER_EQUIPMENT_CHANGED", 16)
fire("ADDON_ACTION_BLOCKED", "Bo_Quartermaster", "SetGamePadFreeLook()")
clock.advance(0.3)
local recent = BoProbeDB.results.watch.equipcursor.recent
check("one line", #recent, 1)
local function plain(t) return ((t or ""):gsub('"', ""):gsub("%s+", " ")) end -- the line quotes strings
local text = plain(recent[1])
check("cursor control: before false, after true, 0.3 s later true",
    text:find("cursor control before false after the change true 0.3 s later true", 1, true) ~= nil, true)
check("slot, combat, before true, after false, blocked", text:find("equipment slot 16 combat false freelook before true after the change false", 1, true) ~= nil
    and text:find("blocked ADDON_ACTION_BLOCKED Bo_Quartermaster:SetGamePadFreeLook()", 1, true) ~= nil, true)

clock.advance(2); freelook = true; clock.advance(1)
combat = true
fire("PLAYER_EQUIPMENT_CHANGED", 17)
clock.advance(0.3)
text = plain(BoProbeDB.results.watch.equipcursor.recent[2])
check("in combat, nothing blocked", text:find("combat true freelook before true", 1, true) ~= nil
    and text:find("blocked none", 1, true) ~= nil, true)
finish()
