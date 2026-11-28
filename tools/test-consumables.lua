-- Checks the consumable choice of Bo_Quartermaster outside the game: stubs
-- the WoW API, fills the bags with known items and asserts the macro bodies.
-- Usage: direnv exec . lua tools/test-consumables.lua   (from the repo root; exit 1 on failure)
local dir = "src/Bo_Quartermaster"
local bags = { [0] = {
  {itemID=13935,stackCount=5}, -- Baked Salmon, buff food 2065
  {itemID=8932,stackCount=3},  -- Alterac Swiss 2065
  {itemID=1113,stackCount=10}, -- Conjured Bread 234
  {itemID=8079,stackCount=4},  -- Conjured Crystal Water
  {itemID=19300,stackCount=2}, -- Bottled Winterspring Water
  {itemID=9421,stackCount=1},  -- Major Healthstone
  {itemID=13446,stackCount=2}, {itemID=929,stackCount=4}, {itemID=858,stackCount=1}, {itemID=118,stackCount=9},
  {itemID=13444,stackCount=1}, {itemID=8008,stackCount=1},
  {itemID=12404,stackCount=2}, {itemID=12643,stackCount=2}, {itemID=20749,stackCount=1},
  {itemID=4632,stackCount=1,hasLoot=true},  -- Ornate Bronze Lockbox, still locked
  {itemID=7973,stackCount=3,hasLoot=true},  -- Big-mouth Clam
} }
local lockedSlot = 16
C_TooltipInfo = { GetBagItem=function(_, slot)
  return { lines = { { leftText = slot == lockedSlot and "Locked" or "Junk" } } } end }
local fed = false
local macros, created = {}, {}
_G.NUM_BAG_SLOTS = 0
C_Container = { GetContainerNumSlots=function(b) return bags[b] and #bags[b] or 0 end,
  GetContainerItemInfo=function(b,s) return bags[b][s] end }
C_UnitAuras = { GetAuraDataByIndex=function(_,i) if fed and i==1 then return fed end end }
C_Item = { GetItemInfo=function(id) return nil,nil,nil,nil,1 end }
UnitLevel=function() return 60 end
UnitName=function() return "Tester" end
UnitGUID=function() return "Player-1-TEST" end
GetRealmName=function() return "Realm" end
local class, enchanted = "WARRIOR", {}
UnitClass=function() return "Warrior", class end
-- main hand: a sword (subclass 7), off hand: a mace (subclass 4)
GetInventoryItemLink=function(_, slot) return ({ [16] = "sword", [17] = "mace" })[slot] end
Enum={ItemClass={Weapon=2}}
C_Item.GetItemInfoInstant=function(link) return 0,nil,nil,nil,nil,2,({sword=7,mace=4})[link] end
C_PaperDollInfo={GetTemporaryEnchantmentInfo=function(slot) return enchanted[slot] end}
local skills = {} -- skill line id -> rank
C_SkillInfo={GetNumSkillLines=function() return #skills end,
  GetSkillLineInfo=function(i) return skills[i] end}
local equippedID -- main hand item id, for fishing
GetInventoryItemID=function(_, slot) if slot == 16 then return equippedID end end
geterrorhandler=function() return function(e) io.stderr:write(e, "\n"); os.exit(1) end end
InCombatLockdown=function() return false end
GetNumMacros=function() return 50,0 end
GetMacroIndexByName=function(n) return macros[n] and 1 or 0 end
local icons = {}
CreateMacro=function(n,i,b) macros[n]=b; icons[n]=i end
Constants={MacroConsts={MAX_ACCOUNT_MACROS=120,MAX_CHARACTER_MACROS=18}}
print=function() end
C_Timer={After=function() end}
CreateFrame=function() return setmetatable({}, {__index=function() return function() end end}) end
EventUtil={ContinueOnAddOnLoaded=function() end}
for _, f in ipairs{"Core.lua","Store.lua","Macros.lua"} do assert(loadfile("src/Bo_Core/"..f))("Bo_Core", {}) end
local ns = {}
for _, f in ipairs{"Connoisseur/Food-and-Water.lua","Connoisseur/Potions.lua","Connoisseur/Healthstones.lua","Connoisseur/Mana-Gems.lua","Connoisseur/Bandages.lua","Connoisseur/Well-Fed-Buffs.lua","Store.lua","Consumables.lua"} do
  assert(loadfile(dir.."/"..f))("Bo_Quartermaster", ns)
end
local function check(name, want)
  local got = macros[name]
  if got ~= want then
    io.stderr:write(name .. ": expected\n" .. want .. "\ngot\n" .. tostring(got) .. "\n")
    os.exit(1)
  end
end
ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:13935")           -- buff food first
check("0C Water", "#showtooltip\n/use item:8079")           -- conjured first
check("0C Health", "#showtooltip\n/use item:9421\n/use item:13446\n/use item:929\n/use item:858")
check("0C Mana", "#showtooltip\n/use item:8008\n/use item:13444")
check("0B Open", "#showtooltip\n/use item:7973")            -- the clam; the locked box stays out
lockedSlot = nil; macros = {}; ns.updateConsumables()
check("0B Open", "#showtooltip\n/use item:4632")            -- once picked, the box comes first
lockedSlot = 16; macros = {}; ns.updateConsumables()
-- nothing fits: the default item, greyed out because it is not in the bags
check("0C Bandage", '#showtooltip item:1251\n/use item:1251')
check("0C Weapon", "#showtooltip\n/use item:12404\n/use 16")  -- warrior: stone for the sword
enchanted[16] = { remainingTimeMs = 600000 }; macros = {}
ns.updateConsumables()
check("0C Weapon", "#showtooltip\n/use item:12643\n/use 17")  -- next free weapon: the mace
enchanted[17] = { remainingTimeMs = 60000 }; class = "PALADIN"; macros = {}
ns.updateConsumables()
check("0C Weapon", "#showtooltip\n/use item:20749\n/use 17")  -- paladin: oil, on what runs out first
enchanted = {}; class = "WARRIOR"
fed = { spellId = 18191 }; macros = {}
ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:1113")            -- Well Fed: no buff food, conjured next
fed = { spellId = 1249519, icon = 133943 }; macros = {}      -- Forever food aura, known only by its icon
ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:1113")
GetInventoryItemLink=function(_, slot) return ({ [16] = "pole" })[slot] end
C_Item.GetItemInfoInstant=function() return 0,nil,nil,nil,nil,2,20 end
macros = {}; ns.updateConsumables()
assert(not macros["0C Weapon"]:find("/use 16"), "fishing pole must not be a target")
bags[0] = { {itemID=13754,stackCount=5} } -- Raw Glossy Mightfish only: kept for cooking
macros = {}; ns.updateConsumables()
assert(not macros["0C Food"]:find("13754"), "raw fish must not be eaten")
-- only the question mark lets #showtooltip show the item
for name, icon in pairs(icons) do assert(icon == 134400, name .. " has a fixed icon") end
-- empty bags: the item last used, not the default
bags[0] = {}; macros = {}; ns.updateConsumables()
check("0C Water", '#showtooltip item:8079\n/use item:8079')
-- Well Fed with only buff food left: the buff food is in the bags, so the
-- default stands in rather than an item a press would eat
bags[0] = { {itemID=13935,stackCount=5} }; fed = false; macros = {}; ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:13935")
fed = { spellId = 18191 }; macros = {}; ns.updateConsumables()
check("0C Food", '#showtooltip item:4540\n/use item:4540')
-- Fishing buff food comes last (0P Fishy Buff wants it): any other food
-- first, but alone it is eaten, Well Fed or not
bags[0] = { {itemID=6316,stackCount=5}, {itemID=4540,stackCount=2} }; fed = false; macros = {}; ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:4540")
bags[0] = { {itemID=6316,stackCount=5} }; macros = {}; ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:6316")
fed = { spellId = 18191 }; macros = {}; ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:6316")
-- Warlock without a healthstone: create it out of combat, potions in combat,
-- under its own icon; with a stone, the usual macro
local known = {}
ns.knownSpells = function() return known end
known = { ["Create Healthstone"] = 1, ["Conjure Water"] = 1 }
bags[0] = { {itemID=929,stackCount=4} }; macros = {}; ns.updateConsumables()
check("0C Health", "/cast [nocombat] Create Healthstone\n/use [combat] item:929")
assert(icons["0C Health"] == 237477, "missing healthstone needs its own icon")
bags[0] = { {itemID=929,stackCount=4}, {itemID=9421,stackCount=1} }; macros = {}; ns.updateConsumables()
check("0C Health", "#showtooltip\n/use item:9421\n/use item:929")
assert(icons["0C Health"] == 134400)
-- Mage with no water at all: conjure; any water in the bags still comes first
check("0C Water", "#showtooltip Conjure Water\n/cast Conjure Water")
known = {}
-- Fishing: the best pole the skill allows; the lure has its own macro
local CASTS = "/cast [nochanneling] Fishing\n/cast [nochanneling] Fishing\n/cast Fishing"
skills = { { skillID = 356, rank = 150 } }
bags[0] = { {itemID=6365,stackCount=1}, {itemID=6367,stackCount=1}, {itemID=19970,stackCount=1},
  {itemID=6529,stackCount=5}, {itemID=6532,stackCount=2}, {itemID=21150,stackCount=1} }
macros = {}; ns.updateConsumables()
check("0P Fishy", "#showtooltip Fishing\n/equip item:6367\n/use item:21150\n" .. CASTS) -- Arcanite needs 300; the trunk
check("0P Fishy Buff", "#showtooltip\n/use item:6532\n/use 16")        -- best lure for skill 150
bags[0][7] = {itemID=6316,stackCount=3}; fed = false; macros = {}; ns.updateConsumables()
check("0P Fishy Buff", "#showtooltip\n/use item:6316")                 -- fishing food first
fed = { spellId = 433 }; macros = {}; ns.updateConsumables()
check("0P Fishy Buff", "#showtooltip\n/use item:6532\n/use 16")        -- eating: the lure next
fed = { spellId = 18191 }; macros = {}; ns.updateConsumables()
check("0P Fishy Buff", "#showtooltip\n/use item:6532\n/use 16")        -- Well Fed: the lure
fed = false; bags[0][7] = nil
equippedID = 6367; bags[0][2] = nil; macros = {}; ns.updateConsumables()
check("0P Fishy", "#showtooltip Fishing\n/use item:21150\n" .. CASTS)  -- no lure yet: still fish
equippedID = nil; skills = {}; bags[0] = {}; macros = {}; ns.updateConsumables()
check("0P Fishy", "#showtooltip Fishing\n" .. CASTS)                    -- no pole, no skill
check("0P Fishy Buff", "#showtooltip item:6532\n/use item:6532")        -- greyed: the lure last used
-- no stone for the sword, but Coarse Stone and the recipe: craft, greyed
GetInventoryItemLink=function(_, slot) return ({ [16] = "sword" })[slot] end
C_Item.GetItemInfoInstant=function(link) return 0,nil,nil,nil,nil,2,({sword=7})[link] end
local recipes = { [2665] = true, [3116] = true }
C_SpellBook = { IsSpellKnown = function(id) return recipes[id] or false end }
bags[0] = { {itemID=2836,stackCount=1} }; macros = {}; ns.updateConsumables()
check("0C Weapon", "#showtooltip item:2863\n/run BoQuCraft(2665)")
recipes = {}; macros = {}; ns.updateConsumables()
assert(not macros["0C Weapon"]:find("/run"), "unknown recipe: no craft")
-- the reagent sits in the reagent bag (Forever has one, bag 5): still craft
_G.NUM_REAGENTBAG_SLOTS = 1
_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 1 -- NUM_BAG_SLOTS (0 here) + the reagent bag
recipes = { [2665] = true }
bags[0] = {}; bags[1] = { {itemID=2836,stackCount=14} }; macros = {}; ns.updateConsumables()
check("0C Weapon", "#showtooltip item:2863\n/run BoQuCraft(2665)")
bags[1] = nil
-- secret auras raise an error: no macro changes, no error, retry later
C_UnitAuras.GetAuraDataByIndex = function() error("Auras cannot be accessed when secret") end
macros = {}; ns.updateConsumables()
assert(next(macros) == nil, "no macro writes while auras are secret")
io.write("ok\n")
