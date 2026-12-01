-- The "ranks" probe against a fake client: it runs only from its menu entry,
-- records slots, same-name ranks, the spellbook and what rank names resolve
-- to, and survives an API the client lacks.
-- Usage: direnv exec . lua tools/probe-ranks-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local t = 0
function GetTime() t = t + 0.5; return t end
function GetBuildInfo() return "0.0.0", "0", "stub", 0 end
time = os.time
date = os.date
SlashCmdList = {}
local onEvent
function CreateFrame()
    return { RegisterEvent = function() end, UnregisterAllEvents = function() end,
        UnregisterEvent = function() end, SetScript = function(_, _, f) onEvent = onEvent or f end }
end
function GetNumMacros() return 0, 0 end
function geterrorhandler() return function() end end
C_Timer = { After = function(_, f) f() end, NewTicker = function() return { Cancel = function() end } end }
function UnitGUID() return "Player-1" end
function UnitName() return "Tester" end
function UnitClass() return "Shaman", "SHAMAN" end

-- Earth Shock: rank 1 is id 8042 (low rank), rank 2 is id 8044; both known
local names = { [8042] = "Earth Shock", [8044] = "Earth Shock", [403] = "Lightning Bolt" }
local ranks = { [8042] = "Rank 1", [8044] = "Rank 2", [403] = "Rank 1" }
local bar = { [1] = { "spell", 8042 }, [2] = { "spell", 8044 }, [3] = { "macro", 7 } }
function GetActionInfo(slot) if bar[slot] then return unpack(bar[slot]) end end
Enum = { SpellBookSpellBank = { Player = 0 } }
local items = { { spellID = 8042, name = "Earth Shock", subName = "Rank 1" },
    { spellID = 8044, name = "Earth Shock", subName = "Rank 2" } }
C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #items, name = "General" } end,
    GetSpellBookItemInfo = function(i) return items[i] end,
    IsSpellBookItemLowRank = function(i) return i == 1 end,
    FindSpellBookSlotForSpell = function(id) return id == 8042 and 1 or id == 8044 and 2 or nil end,
    -- FindBaseSpellByID, IsSpellKnown, IsSpellInSpellBook missing on purpose
}
C_Spell = {
    GetSpellInfo = function(x)
        if type(x) == "number" then return names[x] and { name = names[x], spellID = x } end
        if x == "Earth Shock" then return { name = x, spellID = 8044 } end
        if x == "Earth Shock(Rank 1)" then return { name = "Earth Shock", spellID = 8042 } end
    end,
    GetSpellSubtext = function(id) return ranks[id] end,
}
function IsPlayerSpell(id) return names[id] ~= nil end

local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
onEvent()
check("login does not run it", BoProbeDB.results.ranks, nil)

local entry
for _, item in ipairs(BoStuffMenu) do if item.text == "Probe: spell ranks" then entry = item end end
check("menu entry exists", entry ~= nil, true)
check("menu entry has an icon", entry.icon ~= nil, true)
local real = print
print = function() end
entry.func()
print = real

local out = BoProbeDB.results.ranks["Player-1"]
local lines = BoProbeDB.runs[#BoProbeDB.runs].lines
check("no error line", (lines[1] or ""):find("ERROR") == nil, true)
check("two spell slots, the macro left out", #out.slots, 2)
check("slot 1 id and rank", out.slots[1].id .. out.slots[1].subtext, "8042Rank 1")
check("slot 2 id differs for rank 2", out.slots[2].id, 8044)
check("one name, two ids", #out.byName["Earth Shock"].ids, 2)
check("low rank flag from the book", out.slots[1].lowRank, true)
check("missing API is a result, not an error", out.slots[1].base, "no such function")
check("book lists low ranks", out.book.lowRank, 1)
check("highest rank by spellbook scan", out.byName["Earth Shock"].highest.bySpellbookScan, 8044)
check("plain name resolves to the highest", out.resolve["Earth Shock"].info.id, 8044)
check("(Rank 1) resolves to rank 1", out.resolve["Earth Shock(Rank 1)"].info.id, 8042)
check("Frostbolt resolves to nothing here", out.resolve["Frostbolt(Rank 1)"].info, nil)
finish()
