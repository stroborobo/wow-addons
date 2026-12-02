-- Auren outside the game: the missing-buff lists per class (an older rank of
-- a known spell is not missing), the weapon enchant check (no weapon, fishing
-- pole, off hand), a check that keeps its last state on an error or a secret
-- answer and asks again when combat ends, and the creature badge hiding on a
-- secret type.
-- Usage: direnv exec . lua tools/auren-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local fire = stubs.frames()
-- frames as the addon uses them: the stub records events, these hold state
local plainFrame = _G.CreateFrame
_G.CreateFrame = function(...)
    local f = plainFrame(...)
    function f:SetAllPoints() end
    function f:SetShown(shown) self.shown = shown end
    return f
end
_G.CreateColor = function() return {} end
_G.C_AddOns = { IsAddOnLoaded = function() return false end }
_G.tContains = function(list, v)
    for _, x in ipairs(list) do if x == v then return true end end
    return false
end
-- a secret value: anything but a plain Lua value
local secret = { secret = true }
_G.issecretvalue = function(v) return v == secret end

-- the spellbook lists only the highest rank of each spell
local book = {}
_G.Enum = { SpellBookSpellBank = { Player = 0 } }
_G.C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
    GetSpellBookItemInfo = function(index) return book[index] end,
}
_G.C_Spell = { GetSpellTexture = function(id) return "tex" .. id end }
_G.C_Item = { GetItemIconByID = function(id) return "item" .. id end }
local function knows(...)
    book = {}
    for _, spell in ipairs({ ... }) do book[#book + 1] = { name = spell[1], spellID = spell[2] } end
end

assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
local ns = {}
for line in io.lines("src/Bo_Glam/Bo_Glam.toc") do
    local file = line:match("^(%S+%.lua)%s*$")
    if file then assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns) end
end
local test = ns.test

local function has(ids, id)
    for _, x in ipairs(ids) do if x == id then return true end end
    return false
end
local function ids(entry) return entry and entry.ids or {} end

-- Priest: Divine Spirit unknown, so no place for it.
knows({ "Power Word: Fortitude", 10938 }, { "Inner Fire", 10952 })
local priest = test.classMissing("PRIEST")
check("priest: only what the spellbook knows gets a place", #priest, 2)
check("priest: Fortitude counts the ranks of other priests", has(ids(priest[1]), 1243), true)
check("priest: an older rank of Inner Fire does not count as missing", has(ids(priest[2]), 588), true)
check("priest: the known rank is in", has(ids(priest[2]), 10952), true)

-- Mage: armor ranks, and the mana gem check only with a conjure spell.
knows({ "Arcane Intellect", 10157 }, { "Frost Armor", 7301 })
local mage = test.classMissing("MAGE")
check("mage: two places without a conjure spell", #mage, 2)
check("mage: an older Frost Armor does not count as missing", has(ids(mage[2]), 168), true)
knows({ "Arcane Intellect", 10157 }, { "Mage Armor", 22783 }, { "Conjure Mana Ruby", 10054 })
mage = test.classMissing("MAGE")
check("mage: a conjure spell adds the gem check", mage[3] and mage[3].events[1], "BAG_UPDATE_DELAYED")

-- Hunter: aspects widened, pet check.
knows({ "Aspect of the Hawk", 25296 }, { "Call Pet", 883 })
local hunter = test.classMissing("HUNTER")
check("hunter: an older Aspect of the Hawk does not count as missing", has(ids(hunter[1]), 13165), true)
local alive, dead = true, false
_G.UnitExists = function() return alive end
_G.UnitIsDead = function() return dead end
local pet = hunter[2]
check("hunter: a pet check, not a buff", pet and pet.ids, nil)
check("pet there: nothing missing", pet.missing(), false)
dead = true
check("pet dead: missing", pet.missing(), true)
dead, alive = false, false
check("no pet: missing", pet.missing(), true)

-- Weapon enchant: main hand 16, off hand 17.
local items, enchanted, instant = {}, {}, {}
_G.INVSLOT_MAINHAND, _G.INVSLOT_OFFHAND = 16, 17
_G.GetInventoryItemID = function(_, slot) return items[slot] end
-- GetItemInfo is nil for what isn't cached; the Instant variant never is
-- (itemID, type, subtype, equipLoc, icon, classID, subClassID)
_G.C_Item.GetItemInfo = function() return nil end
_G.C_Item.GetItemInfoInstant = function(id)
    local i = instant[id]
    if i then return id, "", "", i.loc, 0, i.class, i.subclass end
end
_G.C_PaperDollInfo = { GetTemporaryEnchantmentInfo = function(slot) return enchanted[slot] end }
local function missing(withOffHand) return test.noEnchant("i", withOffHand).missing() end

instant[100] = { loc = "INVTYPE_WEAPONMAINHAND", class = 2, subclass = 7 }
instant[200] = { loc = "INVTYPE_WEAPON", class = 2, subclass = 7 }
instant[250] = { loc = "INVTYPE_WEAPONOFFHAND", class = 2, subclass = 7 }
instant[300] = { loc = "INVTYPE_SHIELD", class = 4, subclass = 6 }
instant[400] = { loc = "INVTYPE_2HWEAPON", class = 2, subclass = 20 } -- fishing pole
check("no weapon: not missing", missing(true), false)
items[16] = 400
check("fishing pole: not missing", missing(true), false)
items[16] = 100
check("main hand without enchant: missing", missing(false), true)
enchanted[16] = true
check("main hand enchanted, no off hand: not missing", missing(true), false)
items[17] = 200
check("off hand weapon without enchant: missing", missing(true), true)
check("off hand ignored where it doesn't count", missing(false), false)
enchanted[17] = true
check("off hand weapon enchanted: not missing", missing(true), false)
enchanted[17] = nil
items[17] = 250
check("an off-hand-only weapon without enchant: missing", missing(true), true)
items[17] = 300
check("shield in the off hand: not missing", missing(true), false)

-- A check keeps its last state on an error or a secret answer.
local answer
local holder
test.whenTrue({}, { events = { "TEST_EVENT" }, missing = function()
    if answer == "error" then error("boom") end
    return answer
end }, function(h) holder = h end)
local function ask(a) answer = a; fire("TEST_EVENT") end
ask(true)
check("a check that says missing shows the icon", holder.shown, true)
ask("error")
check("an error keeps the state", holder.shown, true)
ask(false)
check("a check that says present hides it", holder.shown, false)
ask(secret)
check("a secret answer keeps the state", holder.shown, false)
ask(true)
ask(secret)
check("also while shown", holder.shown, true)
answer = false
fire("PLAYER_REGEN_ENABLED")
check("the end of combat asks again", holder.shown, false)

-- Creature badge: a secret type hides it, like no type.
local target, kind = true, "Beast"
_G.UnitExists = function() return target end
_G.UnitCreatureType = function() return kind end
check("a creature type with an icon", test.creatureKind().atlas, "WildBattlePet")
kind = "Critter"
check("a type without one: hide", test.creatureKind(), false)
kind = secret
check("secret type: hide", test.creatureKind(), false)
target = false
check("no target: hide", test.creatureKind(), false)

-- Stance bar: visible only while the driver reports no stance.
local driven, bar = nil, { alpha = 1 }
function bar:SetAlpha(a) self.alpha = a end
_G.RegisterStateDriver = function(frame, state, rule) driven = { frame = frame, state = state, rule = rule } end
local driver = test.barOnlyWithoutAura(bar)
check("bar: the game evaluates [nostance]", driven.rule, "[nostance] none; on")
driver.fn(driver, "state-aura", "on")
check("bar: an aura is on: hidden", bar.alpha, 0)
driver.fn(driver, "state-aura", "none")
check("bar: no aura: shown", bar.alpha, 1)
driver.fn(driver, "state-other", "on")
check("bar: other attributes change nothing", bar.alpha, 1)

finish()
