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
local classes = { [600] = 4, [700] = 7 } -- armour, trade goods
_G.C_Item = {
    GetItemNameByID = function(id) return names[id] end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, classes[id] end,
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
_G.EditMacro = function(i, _, _, text) macros[i].body = text end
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
local ns = { enabled = function() return true end, db = function() return BoZapDB end }
for _, f in ipairs({ "Core.lua", "Macros.lua" }) do assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {}) end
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

-- a failed cast teaches nothing
put(6, 400, false)
fire("UNIT_SPELLCAST_START", "player", "g", 13262)
fire("UNIT_SPELLCAST_FAILED", "player", "g", 13262)
bags[0][6] = nil
fire("BAG_UPDATE_DELAYED")
check("failed cast not learned", BoZapDB.list[400], nil)

-- not listed: a green armour piece shows as "other", green cloth not at all
bags[0][8] = { itemID = 600, quality = 2 }
bags[0][3] = { itemID = 700, quality = 2 }
check("unlisted green armour offered", shape():match("600:other@8") ~= nil, true)
check("trade goods not offered", shape():match("700") == nil, true)
bags[0][8], bags[0][3] = nil, nil

SlashCmdList.BOZAP("forget 1")
check("forget the first entry", BoZapDB.list[100], nil)

-- The macro is gone: Zap waits out combat, and without a free slot it gives
-- up without an error and tries again at the next update.
local function hasMacro() return GetMacroIndexByName("0P Disenchant") > 0 end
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
