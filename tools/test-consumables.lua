-- Checks the consumable choice of Bo_Quartermaster outside the game: stubs
-- the WoW API, fills the bags with known items and asserts the macro bodies.
-- Usage: direnv exec . lua tools/test-consumables.lua   (from the repo root; exit 1 on failure)
local stubs = dofile("tools/stubs.lua")
local check_, finish = stubs.checker()
local fire = stubs.frames()
local clock = stubs.clock()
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
local numAccount = 50
GetNumMacros=function() return numAccount,0 end
local ids, byId = {}, {} -- a macro's index: stable per name
local function idOf(n) if not ids[n] then ids[n] = #byId + 1; byId[ids[n]] = n end return ids[n] end
GetMacroIndexByName=function(n) return macros[n] and idOf(n) or 0 end
GetMacroBody=function(i) return macros[byId[i]] end
local icons = {}
CreateMacro=function(n,i,b) macros[n]=b; icons[n]=i end
EditMacro=function(i,_,icon,b) macros[byId[i]]=b; if icon then icons[byId[i]]=icon end end
local macroWindow = { shown = false }
function macroWindow:IsShown() return self.shown end
function macroWindow:HookScript(_, fn) self.onHide = fn end
function macroWindow:hide() self.shown = false; self.onHide() end
MacroFrame = macroWindow
local secretValues = {}
issecretvalue=function(v) return secretValues[v] == true end
Constants={MacroConsts={MAX_ACCOUNT_MACROS=120,MAX_CHARACTER_MACROS=18}}
local printed = {}
print=function(line) printed[#printed+1] = line end
EventUtil={ContinueOnAddOnLoaded=function(_, fn) fn() end}
for _, f in ipairs{"Core.lua","Store.lua","Macros.lua"} do assert(loadfile("src/Bo_Core/"..f))("Bo_Core", {}) end
local enabled = true
local ns = { enabled = function() return enabled end }
for _, f in ipairs{"Connoisseur/Food-and-Water.lua","Connoisseur/Potions.lua","Connoisseur/Healthstones.lua","Connoisseur/Mana-Gems.lua","Connoisseur/Bandages.lua","Connoisseur/Well-Fed-Buffs.lua","Store.lua","Consumables.lua"} do
  assert(loadfile(dir.."/"..f))("Bo_Quartermaster", ns)
end
local function noRoomLines(name)
  local n = 0
  for _, line in ipairs(printed) do if line:find("no room for", 1, true) and line:find(name, 1, true) then n = n + 1 end end
  return n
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
local realAuras = C_UnitAuras.GetAuraDataByIndex
C_UnitAuras.GetAuraDataByIndex = function() error("Auras cannot be accessed when secret") end
bags[0] = { {itemID=4540,stackCount=2} }
macros = {}; ns.updateConsumables()
assert(next(macros) == nil, "no macro writes while auras are secret")
-- secret outside combat sends no PLAYER_REGEN_ENABLED: the 5 s timer retries
C_UnitAuras.GetAuraDataByIndex = realAuras
clock.advance(4)
assert(next(macros) == nil, "the retry waits its 5 s")
clock.advance(1)
check("0C Food", "#showtooltip\n/use item:4540")
-- aura data that is a secret value counts as unknown, too
fed = { spellId = 18191 }; secretValues[fed] = true
macros = {}; ns.updateConsumables()
assert(next(macros) == nil, "a secret aura table: no macro writes")
fed = { spellId = 18191, icon = 1 }; secretValues[fed.icon] = true
macros = {}; ns.updateConsumables()
assert(next(macros) == nil, "a secret aura field: no macro writes")
fed = false
-- the retry respects the enabled setting
C_UnitAuras.GetAuraDataByIndex = function() error("secret") end
macros = {}; ns.updateConsumables()
C_UnitAuras.GetAuraDataByIndex = realAuras
enabled = false; clock.advance(5)
assert(next(macros) == nil, "off: the retry writes nothing")
enabled = true; macros = {}

-- a bag change rewrites the macro body (the update path, not a create)
bags[0] = { {itemID=4540,stackCount=2} }; ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:4540")
bags[0] = { {itemID=4540,stackCount=2}, {itemID=1113,stackCount=10} }
ns.updateConsumables()
check("0C Food", "#showtooltip\n/use item:1113")            -- conjured bread now wins, same macro

-- Q3: item info arriving starts a pass only after a pass met an uncached item
local passes = 0
local realInfo = C_Item.GetItemInfo
C_Item.GetItemInfo = function(...) passes = passes + 1; return realInfo(...) end
clock.advance(2); passes = 0
fire("GET_ITEM_INFO_RECEIVED"); clock.advance(2)
check_("item info with nothing uncached: no pass", passes, 0)
C_Item.GetItemInfo = function(id) passes = passes + 1; if id == 1113 then return end return realInfo(id) end
macros = {}; ns.updateConsumables()
passes = 0
fire("GET_ITEM_INFO_RECEIVED"); clock.advance(2)
check_("item info after an uncached item: a pass", passes > 0, true)
C_Item.GetItemInfo = realInfo
fire("GET_ITEM_INFO_RECEIVED"); clock.advance(2) -- this pass sees it cached
passes = 0
C_Item.GetItemInfo = function(...) passes = passes + 1; return realInfo(...) end
fire("GET_ITEM_INFO_RECEIVED"); clock.advance(2)
check_("and not again once everything is cached", passes, 0)
C_Item.GetItemInfo = realInfo

-- Q1: the macro window open: nothing written; once it hides, the pass runs
macros = {}; macroWindow.shown = true
ns.updateConsumables(); fire("BAG_UPDATE_DELAYED"); clock.advance(2)
check_("window open: no macro written", next(macros), nil)
macroWindow.shown = false; macroWindow:hide()
clock.advance(2)
check_("window closed: the waiting pass runs", macros["0C Food"] ~= nil, true)
-- switched off while a pass waits: it does not run; a by-hand one does
macros = {}; macroWindow.shown = true
fire("BAG_UPDATE_DELAYED"); clock.advance(2)
enabled = false
macroWindow:hide(); clock.advance(2)
check_("off: nothing after the window", next(macros), nil)
macroWindow.shown = true; ns.updateConsumables(); macroWindow.shown = false; macroWindow:hide(); clock.advance(2)
check_("by hand while off: runs after the window", macros["0C Food"] ~= nil, true)
enabled = true

-- 0B Shootaz: the shot for the weapon in the ranged slot, if known
local linkBefore, infoBefore = GetInventoryItemLink, C_Item.GetItemInfoInstant
local ranged
GetInventoryItemLink=function(_, slot) if slot == 18 then return ranged end return linkBefore(_, slot) end
C_Item.GetItemInfoInstant=function(link)
  local sub = ({ gun = 3, wand = 19, thrown = 16 })[link]
  if sub then return 0,nil,nil,nil,nil,2,sub end
  return infoBefore(link)
end
ranged = "gun"; known = { ["Shoot Gun"] = 1, ["Shoot"] = 1 }; macros = {}; ns.updateConsumables()
check("0B Shootaz", "#showtooltip\n/cast !Shoot Gun")       -- the gun's own spell, not the wand's
ranged = "wand"; macros = {}; ns.updateConsumables()
check("0B Shootaz", "#showtooltip\n/cast !Shoot")
ranged = "thrown"; macros = {}; ns.updateConsumables()
check("0B Shootaz", "#show 16\n#showtooltip\n/startattack") -- Throw not known: melee
ranged = nil; macros = {}; ns.updateConsumables()
check("0B Shootaz", "#show 16\n#showtooltip\n/startattack") -- nothing in the ranged slot
GetInventoryItemLink, C_Item.GetItemInfoInstant, known = linkBefore, infoBefore, {}

-- 0B Trinkets: only the worn trinkets with a use effect
local trinkets = {}
GetInventoryItemLink=function(_, slot) return trinkets[slot] or linkBefore(_, slot) end
C_Item.GetItemSpell=function(link) if link == "onuse" then return "Some Effect", 1 end end
trinkets = { [13] = "passive", [14] = "onuse" }; macros = {}; ns.updateConsumables()
check("0B Trinkets", "#showtooltip\n/use 14")               -- the passive one left out
trinkets = { [13] = "onuse", [14] = "onuse" }; macros = {}; ns.updateConsumables()
check("0B Trinkets", "#showtooltip\n/use 13\n/use 14")
trinkets = { [13] = "passive" }; macros = {}; ns.updateConsumables()
check("0B Trinkets", "#showtooltip\n/use 13\n/use 14")      -- none with use: both slots
GetInventoryItemLink = linkBefore

-- Q6: macros not loaded yet: the pass is pending, not dropped
local loaded = true
local realMacrosLoaded = BoCore.macrosLoaded
BoCore.macrosLoaded = function() return loaded end
loaded = false; macros = {}; ns.updateConsumables()
check_("macros not loaded: nothing written", next(macros), nil)
loaded = true; fire("PLAYER_REGEN_ENABLED"); clock.advance(2)
check_("pending: the next regen pass writes", macros["0C Food"] ~= nil, true)
loaded = false; macros = {}; ns.updateConsumables()
loaded = true; clock.advance(2)
check_("macros load a moment later: the retry writes", macros["0C Food"] ~= nil, true)
loaded = false; macros = {}; printed = {}
ns.updateConsumables()
clock.advance(60)
local never = 0
for _, line in ipairs(printed) do if line:find("never loaded the macros", 1, true) then never = never + 1 end end
check_("macros never load: one loud line, no endless retry", never, 1)
check_("and nothing written", next(macros), nil)
loaded = true; ns.updateConsumables()
check_("a later pass works again", macros["0C Food"] ~= nil, true)
BoCore.macrosLoaded = realMacrosLoaded

-- Q2: no free slot: one line per name, printed once per session
numAccount = 120; macros = {}; printed = {}
ns.updateConsumables()
check_("no free slot: nothing created", next(macros), nil)
check_("no free slot: one line for 0C Food", noRoomLines("0C Food"), 1)
ns.updateConsumables(); ns.updateConsumables()
check_("and no repeat on later passes", noRoomLines("0C Food"), 1)
numAccount = 50
finish()
