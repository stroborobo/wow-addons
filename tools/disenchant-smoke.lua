-- Zap's disenchant list against fake bags: learns from a
-- Disenchant cast, orders the rows (free soulbound first, then kept: set,
-- /equip, worn; then absent), and rewrites the macro to open the window.
-- Usage: direnv exec . lua tools/disenchant-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")

local bags = { [0] = {} }
local function put(slot, id, bound) bags[0][slot] = { itemID = id, isBound = bound } end
_G.NUM_BAG_SLOTS = 0
_G.C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 8 or 0 end,
    GetContainerItemInfo = function(bag, slot) return bags[bag] and bags[bag][slot] end,
}
local names = { [100] = "Brown Linen Robe", [200] = "Rusty Sword", [300] = "Set Helm", [500] = "Worn Shield" }
-- armour, trade goods; the learned items (100, 200, 300) are weapons or armour
local levels = {} -- item level by id; missing = not in the item cache yet
local classes = { [100] = 4, [200] = 2, [300] = 4, [600] = 4, [601] = 4, [700] = 7, [800] = 0 }
_G.C_Item = {
    GetItemNameByID = function(id) return names[id] end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, classes[id] end,
    GetItemInfo = function(id) return nil, nil, nil, levels[id] end,
}
_G.C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1 } end,
    GetItemIDs = function() return { [1] = 300 } end,
    GetItemLocations = function() return { [1] = 5 } end, -- bag 0, slot 5
}
_G.EquipmentManager_GetLocationData = function(l) return { isBags = true, bag = 0, slot = l } end
local macros = { { name = "Weapons", body = "/equip [combat] Rusty Sword" },
    { name = "0P Disenchant", body = "#showtooltip item:100\n/cast Disenchant\n/use 0 2" } }
_G.Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 18 } }
_G.GetNumMacros = function() return #macros, 0 end
_G.GetMacroBody = function(i) return macros[i] and macros[i].body end
_G.GetMacroIndexByName = function(n) for i, m in ipairs(macros) do if m.name == n then return i end end return 0 end
local editedIcon = "none"
_G.EditMacro = function(i, _, icon, text) editedIcon = icon macros[i].body = text end
_G.CreateMacro = function(n, _, text) macros[#macros + 1] = { name = n, body = text } end
_G.IsPlayerSpell = function() return true end
_G.InCombatLockdown = function() return false end
_G.GetInventoryItemID = function(_, slot) return slot == 1 and 500 or nil end
_G.print = function() end
_G.BoZapDB = { list = {} }
local onEvent
_G.CreateFrame = function()
    return { RegisterEvent = function() end, RegisterUnitEvent = function() end,
        SetScript = function(_, _, fn) onEvent = fn end }
end
_G.SlashCmdList = {}
local enabled = true
local ns = { enabled = function() return enabled end, db = function() return BoZapDB end }
for _, f in ipairs({ "Core.lua", "Macros.lua" }) do assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {}) end
assert(loadfile("src/Bo_Zap/NoDisenchant.lua"))("Bo_Zap", ns)
assert(loadfile("src/Bo_Zap/Zap.lua"))("Bo_Zap", ns)
local function fire(event, ...) onEvent(nil, event, ...) end
local function macro() return macros[GetMacroIndexByName("0P Disenchant")].body end
local function shape()
    local out = {}
    for _, r in ipairs(ns.disenchantRows()) do
        out[#out + 1] = r.id .. ":" .. r.state .. (r.slot and ("@" .. r.slot) or "")
    end
    return table.concat(out, " ")
end

local check, finish = stubs.checker()

put(1, 100, false); put(2, 100, true); put(3, 100, false); put(4, 200, false); put(5, 300, false)
fire("PLAYER_ENTERING_WORLD")
check("old macro text rewritten", macro(), "#showtooltip Disenchant\n/zap")
check("nothing learned: no rows", shape(), "")

-- a robe disenchanted by hand
bags[0][1].quality = 2
fire("UNIT_SPELLCAST_START", "player", "g", 13262)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
bags[0][1] = nil
fire("BAG_UPDATE_DELAYED")
check("learned the robe", BoZapDB.list[100], true)
check("robe row, soulbound copy first", shape(), "100:ok@2")

bags[0][2] = nil
fire("BAG_UPDATE_DELAYED")
check("then the BoE robe", shape(), "100:ok@3")

-- sword and helm disenchanted once each by hand: on the list, but kept
for _, slot in ipairs({ 4, 5 }) do
    bags[0][slot].quality = 2
    fire("UNIT_SPELLCAST_START", "player", "g", 13262)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
    local copy = bags[0][slot]; bags[0][slot] = nil
    fire("BAG_UPDATE_DELAYED")
    bags[0][slot] = copy -- another copy in the bags
end
bags[0][3] = nil
fire("BAG_UPDATE_DELAYED")
BoZapDB.list[500] = true -- worn, a spare in the bags
put(7, 500, false)
-- worn (500): the worn copy isn't in the bags, the bag copy is free
check("kept per copy: macro and set copies stay, worn item's spare goes",
    shape(), "500:ok@7 200:kept@4 300:kept@5 100:absent")
-- a second sword: the /equip line needs only one, the soulbound one
put(6, 200, true)
check("one copy for the /equip line, soulbound kept, the other free",
    shape(), "200:ok@4 500:ok@7 200:kept@6 300:kept@5 100:absent")
bags[0][6] = nil

-- Teaching needs one disenchantable item gone after a succeeded cast.
local function cast(outcome, change)
    fire("UNIT_SPELLCAST_START", "player", "g", 13262)
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
    if outcome then fire(outcome, "player", "g", 13262) end
    change()
    fire("BAG_UPDATE_DELAYED")
end

-- a cast that failed after it had succeeded teaches nothing: without the
-- FAILED branch the next bag update would learn the armour
bags[0][6] = { itemID = 600, quality = 2 }
cast("UNIT_SPELLCAST_FAILED", function() bags[0][6] = nil end)
check("failed cast not learned", BoZapDB.list[600], nil)
bags[0][6] = { itemID = 600, quality = 2 }
cast("UNIT_SPELLCAST_INTERRUPTED", function() bags[0][6] = nil end)
check("interrupted cast not learned", BoZapDB.list[600], nil)

-- eating something during the cast teaches nothing
bags[0][6] = { itemID = 800, quality = 2, stackCount = 2 }
cast(nil, function() bags[0][6].stackCount = 1 end)
check("food eaten during a cast not learned", BoZapDB.list[800], nil)
bags[0][6] = nil

-- two items gone during the cast: nothing says which one it took
bags[0][6] = { itemID = 600, quality = 2 }
bags[0][8] = { itemID = 601, quality = 2 }
cast(nil, function() bags[0][6], bags[0][8] = nil, nil end)
check("two items gone: first not learned", BoZapDB.list[600], nil)
check("two items gone: second not learned", BoZapDB.list[601], nil)

-- one disenchantable item gone: learned
bags[0][6] = { itemID = 600, quality = 2 }
cast(nil, function() bags[0][6] = nil end)
check("one armour piece gone: learned", BoZapDB.list[600], true)
BoZapDB.list[600] = nil

-- not listed: a green armour piece shows as "other", green cloth not at all
bags[0][8] = { itemID = 600, quality = 2 }
bags[0][3] = { itemID = 700, quality = 2 }
check("unlisted green armour offered", shape():match("600:other@8") ~= nil, true)
check("trade goods not offered", shape():match("700") == nil, true)
bags[0][8], bags[0][3] = nil, nil

SlashCmdList.BOZAP("forget 1")
check("forget the first entry", BoZapDB.list[100], nil)

-- An item the item cache doesn't know yet is protected by its name from the
-- bag slot: an /equip line names it, one copy stays.
bags[0][6] = { itemID = 900, itemName = "Uncached Axe", quality = 2, isBound = false }
BoZapDB.list[900] = true
macros[#macros + 1] = { name = "Axe", body = "/equip Uncached Axe" }
fire("UPDATE_MACROS")
check("uncached item kept by its /equip line", shape():match("900:kept@6") ~= nil, true)
-- the name from the hyperlink serves too
bags[0][6] = { itemID = 900, hyperlink = "|cff1eff00|Hitem:900::::::::|h[Uncached Axe]|h|r", quality = 2 }
check("name from the hyperlink", shape():match("900:kept@6") ~= nil, true)
-- /equipset names a set, not an item
macros[#macros].body = "/equipset Uncached Axe"
fire("UPDATE_MACROS")
check("/equipset keeps nothing", shape():match("900:ok@6") ~= nil, true)
-- the lines are read once until UPDATE_MACROS
local reads = 0
local realBody = GetMacroBody
_G.GetMacroBody = function(i) reads = reads + 1 return realBody(i) end
shape(); shape()
check("macros not read again without UPDATE_MACROS", reads, 0)
fire("UPDATE_MACROS")
shape()
check("macros read again after UPDATE_MACROS", reads > 0, true)
_G.GetMacroBody = realBody
table.remove(macros)
fire("UPDATE_MACROS")
BoZapDB.list[900] = nil
bags[0][6] = nil

-- "Enabled" off: no macro, but the window still refreshes
local hasMacro = function() return GetMacroIndexByName("0P Disenchant") > 0 end
local refreshes = 0
ns.refreshDisenchantWindow = function() refreshes = refreshes + 1 end
table.remove(macros, GetMacroIndexByName("0P Disenchant"))
enabled = false
fire("BAG_UPDATE_DELAYED")
check("enabled off: window refreshed", refreshes, 1)
check("enabled off: no macro written", hasMacro(), false)
enabled = true
fire("BAG_UPDATE_DELAYED")
check("enabled on: window refreshed", refreshes, 2)
check("enabled on: macro written", hasMacro(), true)
-- a stranger's macro of that name is rewritten, but keeps its icon
macros[GetMacroIndexByName("0P Disenchant")].body = "/cast Something"
fire("BAG_UPDATE_DELAYED")
check("macro text rewritten, icon left alone", editedIcon, nil)
ns.refreshDisenchantWindow = nil

-- The macro is gone: Zap waits out combat, and without a free slot it gives
-- up without an error and tries again at the next update.
table.remove(macros, GetMacroIndexByName("0P Disenchant"))
_G.InCombatLockdown = function() return true end
fire("BAG_UPDATE_DELAYED")
check("no macro written in combat", hasMacro(), false)
_G.InCombatLockdown = function() return false end
local realNum = GetNumMacros
_G.GetNumMacros = function() return 120, 0 end
fire("PLAYER_REGEN_ENABLED")
check("no macro without a free slot", hasMacro(), false)
_G.GetNumMacros = realNum
fire("BAG_UPDATE_DELAYED")
check("created once a slot is free", hasMacro() and macro(), "#showtooltip Disenchant\n/zap")

-- Order within a state: soulbound first, then lowest item level, then the
-- biggest stack; an item level not cached yet goes last.
do
    bags[0] = {}
    BoZapDB.list = { [10] = true, [11] = true, [12] = true, [13] = true, [14] = true }
    levels[10], levels[11], levels[12], levels[13] = 20, 16, 16, 25
    bags[0][1] = { itemID = 10, isBound = false, stackCount = 3 }
    bags[0][2] = { itemID = 11, isBound = false }
    bags[0][3] = { itemID = 12, isBound = false, stackCount = 5 }
    bags[0][4] = { itemID = 13, isBound = true }
    bags[0][8] = { itemID = 14, isBound = false } -- slot 5 is the set's
    check("soulbound, then item level, then stack size, uncached last",
        shape(), "13:ok@4 12:ok@3 11:ok@2 10:ok@1 14:ok@8")
end

-- A successful cast: the copy counts one less at once, before the bag
-- catches up; once the slot changes, the bags count again.
do
    local timers = {}
    _G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    bags[0] = {}
    BoZapDB.list = { [11] = true, [12] = true }
    bags[0][1] = { itemID = 11, isBound = false, stackCount = 3 }
    bags[0][2] = { itemID = 12, isBound = false }
    local function first() return ns.disenchantRows()[1] end
    ns.noteSpent(first())
    check("spent: one less at once", first().id .. "x" .. first().count, "11x2")
    bags[0][1].stackCount = 2
    check("bag caught up: not taken twice", first().count, 2)
    bags[0][1] = { itemID = 11, isBound = false }
    ns.noteSpent(first())
    check("last copy spent: the next item comes up", shape(), "12:ok@2 11:absent")
    timers[#timers]()
    check("after the wait the bags count as they are", shape(), "11:ok@1 12:ok@2")
    ns.noteSpent(first())
    bags[0][1] = nil
    shape()
    bags[0][1] = { itemID = 11, isBound = false }
    check("a copy landing in the emptied slot counts in full", shape(), "11:ok@1 12:ok@2")
end

-- An item the game refused stays out of the window.
do
    bags[0] = { { itemID = 600, quality = 2 } }
    BoZapDB.list = {}
    check("green armour offered", shape(), "600:other@1")
    ns.refuseDisenchant(600)
    check("refused: no longer offered", shape(), "")
    classes[11288] = 2
    bags[0] = { { itemID = 11288, quality = 2 } } -- Greater Magic Wand
    check("flagged in the client's tables: never offered", shape(), "")
end

-- Options.lua: the list Quartermaster kept moves over once; its copy stays.
_G.CopyTable = function(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
_G.BoQuartermasterDB = { disenchant = { [7] = true } }
_G.BoZapDB = nil
local opts = {}
assert(loadfile("src/Bo_Zap/Options.lua"))("Bo_Zap", opts)
check("Quartermaster's list moved over", opts.db().list[7], true)
opts.db().list[8] = true
check("Quartermaster's copy untouched", BoQuartermasterDB.disenchant[8], nil)
BoQuartermasterDB.disenchant[9] = true
check("moves only once", opts.db().list[9], nil)

finish()
