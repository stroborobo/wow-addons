-- Magpie offline: the counting (GUID parsing, keys, attempts, corpse dedupe,
-- skill-ups, the /magpie ranking) and its event wiring against stubbed
-- loot windows and a Disenchant cast.
-- Usage: direnv exec . lua tools/magpie-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local ns = {}
for _, f in ipairs({ "Core.lua", "Loot.lua" }) do
    assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {})
end
_G.BoMagpieDB = { sources = {}, skillups = {}, future = "kept" }
assert(loadfile("src/Bo_Magpie/Magpie.lua"))("Bo_Magpie", ns)

-- GUIDs
local kind, id = ns.parseGUID("Creature-0-1465-0-2105-448-0000345678")
check("creature kind", kind, "Creature"); check("creature id", id, 448)
kind, id = ns.parseGUID("GameObject-0-1-2-3-1731-0000ABCD")
check("object kind", kind, "GameObject"); check("object id", id, 1731)
kind, id = ns.parseGUID("Item-4408-0-400000000A1B2C3D")
check("item kind", kind, "Item"); check("item has no id", id, nil)
kind, id = ns.parseGUID("Player-4408-0A1B2C3D")
check("player kind", kind, "Player"); check("player has no id", id, nil)
check("garbage", ns.parseGUID("nonsense"), nil)
check("not a string", ns.parseGUID(nil), nil)

-- keys
check("disenchant key", BoMagpie.disenchantKey(2, false, 16), "disenchant:q2:armor:16")
check("disenchant key weapon", BoMagpie.disenchantKey(4, true, 60), "disenchant:q4:weapon:60")
check("disenchant label", ns.disenchantLabel(2, false, 16), "Disenchant green armor, item level 16")

-- attempts: times counts attempts with the item, total sums the quantity
ns.record("npc:1", "npc", nil, "NPC 1", { [100] = 2, money = 35 })
ns.record("npc:1", "npc", "Wolf", "NPC 1", { [100] = 1 })
ns.record("npc:1", "npc", nil, "NPC 1", {})
local s = BoMagpie.source("npc:1")
check("attempts", s.attempts, 3)
check("times", s.items[100].times, 2)
check("total", s.items[100].total, 3)
check("money times", s.items.money.times, 1)
check("money total in copper", s.items.money.total, 35)
check("known name beats fallback, later fallback keeps it", s.label, "Wolf")
check("kind", s.kind, "npc")
check("unknown source", BoMagpie.source("npc:2"), nil)
check("unknown fields kept", BoMagpieDB.future, "kept")

-- dedupe
local seen = {}
check("first sight counts", ns.markSeen(seen, "Creature-0-0-0-0-1-A"), true)
check("second sight does not", ns.markSeen(seen, "Creature-0-0-0-0-1-A"), false)

-- skill-ups
ns.recordSkillup(100, 16, false); ns.recordSkillup(100, 16, true)
local tries, gains = BoMagpie.skillup(100, 16)
check("skillup tries", tries, 2); check("skillup gains", gains, 1)
tries, gains = BoMagpie.skillup(101, 16)
check("skillup unknown", tries .. "/" .. gains, "0/0")

-- ranking
for _ = 1, 2 do ns.record("npc:2", "npc", "Boar", "NPC 2", { [7] = 1 }) end
ns.record("node:3", "node", "Peacebloom", "Object 3", { [8] = 1 })
local top = ns.top("", 2)
check("top limits", #top, 2)
check("top first by attempts", top[1].key, "npc:1")
check("top items first by times", top[1].items[1].item, 100)
check("filter by label", #ns.top("peace", 5), 1)
check("filter by key, any case", ns.top("NODE:", 5)[1].key, "node:3")

-- wiring: events against stubbed game state
local fire = stubs.frames()
local clock = stubs.clock()
local printed = {}
_G.print = function(t) printed[#printed + 1] = t end
_G.SlashCmdList = {}
_G.NUM_BAG_SLOTS = 0
local bags = {}
_G.C_Container = {
    GetContainerNumSlots = function() return 4 end,
    GetContainerItemInfo = function(_, slot) return bags[slot] end,
}
local loot, fishing, grouped = {}, false, false
local unitGUID = {}
_G.Enum = { LootSlotType = { Money = 2, Item = 1 } }
_G.GetNumLootItems = function() return #loot end
_G.GetLootSlotType = function(i) return loot[i].money and 2 or 1 end
_G.GetLootSlotLink = function(i) return loot[i].item and ("|Hitem:" .. loot[i].item .. "::|h[x]|h|r") end
_G.GetLootSlotInfo = function(i) return nil, loot[i].text end
_G.GetLootSourceInfo = function(i) return unpack(loot[i].from) end
_G.IsFishingLoot = function() return fishing end
_G.IsInGroup = function() return grouped end
_G.UnitGUID = function(u) return unitGUID[u] end
_G.UnitName = function(u) return u == "player" and "Bo" or "Wolf" end
_G.GOLD_AMOUNT, _G.SILVER_AMOUNT, _G.COPPER_AMOUNT = "%d Gold", "%d Silver", "%d Copper"
_G.C_Map = {
    GetBestMapForUnit = function() return 37 end,
    GetMapInfo = function() return { name = "Elwynn" } end,
}
local itemInfo = { quality = 2, level = 16, class = 4 }
_G.C_Item = {
    GetItemInfoInstant = function(x)
        local n = type(x) == "string" and tonumber(x:match("item:(%d+)")) or x
        return n, nil, nil, nil, nil, itemInfo.class
    end,
    GetItemInfo = function() return "x", "l", itemInfo.quality, itemInfo.level end,
    GetItemNameByID = function(i) return "Item" .. i end,
}
local rank = 100
_G.GetProfessions = function() return 1 end
_G.GetProfessionInfo = function() return nil, nil, rank, 300, nil, nil, 333 end
BoMagpieDB = { sources = {}, skillups = {} }
assert(loadfile("src/Bo_Magpie/Events.lua"))("Bo_Magpie", ns)

local wolf1, wolf2 = "Creature-0-1-0-0-448-0000000001", "Creature-0-1-0-0-448-0000000002"
loot = { { item = 2589, from = { wolf1, 2 } },
    { money = true, text = "1 Silver\n5 Copper", from = { wolf1, 1 } } }
unitGUID.target = wolf1
fire("LOOT_OPENED")
fire("LOOT_OPENED") -- the window opened again
local npc = BoMagpie.source("npc:448")
check("npc counted once", npc.attempts, 1)
check("npc item total", npc.items[2589].total, 2)
check("npc money in copper", npc.items.money.total, 105)
check("npc label from target", npc.label, "Wolf")
loot = { { item = 2589, from = { wolf2, 1 } } }
fire("LOOT_OPENED")
check("second corpse counts", BoMagpie.source("npc:448").attempts, 2)
grouped = true
loot = { { item = 2589, from = { "Creature-0-1-0-0-448-0000000003", 1 } } }
fire("LOOT_OPENED")
check("group: not counted", BoMagpie.source("npc:448").attempts, 2)
grouped = false
loot = { { item = 2589, from = { "Item-1-0-ABCD", 1 } } }
fire("LOOT_OPENED")
check("item source skipped", BoMagpie.source("npc:448").attempts, 2)

fire("UNIT_SPELLCAST_SENT", "player", "Peacebloom", "cg", 2366)
loot = { { item = 2447, from = { "GameObject-0-1-0-0-1618-0000000009", 1 } } }
fire("LOOT_OPENED")
fire("LOOT_OPENED") -- same node looted again
check("node counted once", BoMagpie.source("node:1618").attempts, 1)
check("node label from the cast target", BoMagpie.source("node:1618").label, "Peacebloom")

fishing = true
loot = { { item = 6358, from = { "GameObject-0-1-0-0-35591-0000000001", 1 } } }
fire("LOOT_OPENED")
fishing = false
check("fishing by map", BoMagpie.source("fishing:37").items[6358].times, 1)
check("fishing not also a node", BoMagpie.source("node:35591"), nil)

-- Disenchant: bag 1 holds the item; it leaves, loot lines arrive, rank rises
bags[1] = { itemID = 500, stackCount = 1, hyperlink = "|Hitem:500::|h[Robe]|h|r" }
fire("UNIT_SPELLCAST_START", "player", "cg", 13262)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cg", 13262)
bags[1] = nil; rank = 101
fire("CHAT_MSG_LOOT", "You receive loot: |cff|Hitem:10940::|h[Strange Dust]|h|rx2.", "")
fire("CHAT_MSG_LOOT", "Mate receives loot: |Hitem:10978::|h[Shard]|h|r", "Mate")
clock.advance(2)
local de = BoMagpie.source("disenchant:q2:armor:16")
check("disenchant counted", de.attempts, 1)
check("own loot line counted", de.items[10940].total, 2)
check("other's loot line ignored", de.items[10978], nil)
local t, g = BoMagpie.skillup(100, 16)
check("skill-up tried and gained", t .. "/" .. g, "1/1")

-- a second disenchant without a skill-up counts a try, not a gain
bags[1] = { itemID = 500, stackCount = 1 }
fire("UNIT_SPELLCAST_START", "player", "cg", 13262)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cg", 13262)
bags[1] = nil
clock.advance(2)
t, g = BoMagpie.skillup(101, 16)
check("no skill-up: try only", t .. "/" .. g, "1/0")

-- an interrupted cast counts nothing, not even a success that follows
-- without a start of its own
bags[1] = { itemID = 500, stackCount = 1 }
fire("UNIT_SPELLCAST_START", "player", "cg", 13262)
fire("UNIT_SPELLCAST_INTERRUPTED", "player", "cg", 13262)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cg", 13262)
bags[1] = nil
clock.advance(5)
check("interrupted: nothing", BoMagpie.source("disenchant:q2:armor:16").attempts, 2)

-- /magpie
SlashCmdList.BOMAGPIE("")
check("slash prints sources", #printed > 0 and printed[1]:find("%(") ~= nil, true)
printed = {}
SlashCmdList.BOMAGPIE("wolf")
check("slash filter", #printed, 1)

finish()
