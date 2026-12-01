-- Quartermaster outside the game: the weapons macro body for one-hand and
-- two-hand sets, the class macros split between account and character macros
-- at level 10, Bo's other macros (Fixed.lua) by class and known spells and
-- restored when edited, and no macro written while the macro window is open
-- (written once it hides).
-- Usage: direnv exec . lua tools/quartermaster-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

stubs.settings()
local fire = stubs.frames()
local clock = stubs.clock()
local baseFrame = CreateFrame
local noop = function(self) return self end
local named = {}
-- Frames of the minimap and weapons buttons call widget methods the stubs
-- lack: any unknown method does nothing and hands the frame back.
_G.CreateFrame = function(kind, name, ...)
    local f = baseFrame(kind, name, ...)
    f.scripts = {}
    function f:SetScript(script, fn)
        self.scripts[script] = fn
        if script == "OnEvent" then self.fn = fn end
    end
    if name then named[name] = f end
    return setmetatable(f, { __index = function() return noop end })
end
_G.Minimap = { GetWidth = function() return 140 end, ClearAllPoints = noop, SetPoint = noop }
_G.SlashCmdList = {}
_G.print = function() end
_G.GetCursorInfo = function() end -- the drop tests below set real ones
_G.GetActionInfo = function() end
_G.UnitClass = function() return "Warrior", "WARRIOR" end
_G.UnitGUID = function() return "Player-1-000000AA" end
_G.UnitName = function() return "Testchar" end
_G.GetRealmName = function() return "Realm" end
_G.InCombatLockdown = function() return false end
_G.Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 18 } }

-- Macros as the client holds them: account macros first, a character's
-- from index 121 on.
local account, character = {}, {}
local function slot(index)
    if index > 120 then return character, index - 120 end
    return account, index
end
_G.GetNumMacros = function() return #account, #character end
_G.GetMacroInfo = function(index) local list, i = slot(index); return list[i] and list[i].name end
_G.GetMacroBody = function(index) local list, i = slot(index); return list[i] and list[i].body end
_G.GetMacroIndexByName = function(name)
    for i, m in ipairs(account) do if m.name == name then return i end end
    for i, m in ipairs(character) do if m.name == name then return 120 + i end end
    return 0
end
_G.CreateMacro = function(name, _, body, perCharacter)
    table.insert(perCharacter and character or account, { name = name, body = body })
end
_G.EditMacro = function(index, name, _, body)
    local list, i = slot(index)
    list[i].name = name or list[i].name
    list[i].body = body or list[i].body
end
local function find(list, name)
    for _, m in ipairs(list) do if m.name == name then return m end end
end

-- The spellbook: a General line without spells, then the class line.
local spells = { "Heroic Strike", "Taunt", "Cleave" }
_G.Enum = { SpellBookSpellBank = { Player = 0 } }
_G.C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 2 end,
    GetSpellBookSkillLineInfo = function(line)
        return { itemIndexOffset = 0, numSpellBookItems = line == 2 and #spells or 0 }
    end,
    GetSpellBookItemInfo = function(index) return { spellID = index, name = spells[index], isPassive = false } end,
}

-- The weapons button sits on the character window; its click remembers what
-- is worn. "[Name]" is the part of an item link the macro uses.
local worn = {}
_G.CharacterMainHandSlot = { GetParent = function() return {} end }
_G.GetInventoryItemLink = function(_, slotId) return worn[slotId] and "|Hitem:1|h[" .. worn[slotId][1] .. "]|h" end
_G.C_Item = { GetItemInfoInstant = function(link)
    for _, w in pairs(worn) do if link:find("[" .. w[1] .. "]", 1, true) then return nil, nil, nil, w[2] end end
end }

local macroWindow = { shown = false }
function macroWindow:IsShown() return self.shown end
function macroWindow:HookScript(_, fn) self.onHide = fn end
function macroWindow:hide() self.shown = false; self.onHide() end
_G.MacroFrame = macroWindow
_G.EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }

for _, f in ipairs({ "Core.lua", "Settings.lua", "Store.lua", "Macros.lua" }) do
    assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {})
end
local ns = {}
for _, f in ipairs({ "Store.lua", "Data.lua", "Fixed.lua", "Quartermaster.lua" }) do
    assert(loadfile("src/Bo_Quartermaster/" .. f))("Bo_Quartermaster", ns)
end
fire("ADDON_LOADED", "Bo_Quartermaster")
fire("UPDATE_MACROS")

-- Class macros: up to level 10 account macros, above it character macros.
fire("PLAYER_ENTERING_WORLD", true, false)
clock.advance(2)
check("Heroic Strike (level 1): account macro", find(account, "WA Heroic Strike") ~= nil, true)
check("Taunt (level 10): account macro", find(account, "WA Taunt") ~= nil, true)
check("Cleave (level 20): character macro", find(character, "WA Cleave") ~= nil, true)
check("Cleave is not an account macro", find(account, "WA Cleave"), nil)
check("a spell not known gets no macro", find(account, "WA Charge"), nil)
check("the body comes from the data", find(account, "WA Taunt").body,
    "#showtooltip\n/startattack\n/cast [nostance:2] Defensive Stance\n/cast Taunt")

-- Bo's other macros: every character, or the class once its spells are known.
check("a macro for every character", find(account, "0B Attack").body, "#show Attack\n/startattack")
check("another class's macro is not written", find(account, "RO Stealth"), nil)
check("a class macro waits for its spell", find(account, "WA Stance"), nil)
spells[#spells + 1] = "Defensive Stance"
fire("SPELLS_CHANGED")
clock.advance(2)
check("written once the spell is known", find(account, "WA Stance") ~= nil, true)
find(account, "0B Attack").body = "edited in the game"
fire("SPELLS_CHANGED")
clock.advance(2)
check("the source wins over an edit in the game", find(account, "0B Attack").body, "#show Attack\n/startattack")
local names = {}
for _, list in pairs(ns.macros) do
    for _, m in ipairs(list) do names[m.name] = true end
end
local clash = {}
for _, m in ipairs(ns.fixedMacros) do
    if names[m.name] then clash[#clash + 1] = m.name end
    names[m.name] = true
end
check("no name in both Data.lua and Fixed.lua, none twice", table.concat(clash, ", "), "")

-- A new spell while the macro window is open: nothing written until it hides.
spells[#spells + 1] = "Charge"
macroWindow.shown = true
fire("SPELLS_CHANGED")
clock.advance(2)
check("window open: no macro written", find(account, "WA Charge"), nil)
macroWindow:hide()
check("window closed: the waiting sync writes it", find(account, "WA Charge") ~= nil, true)
-- an edit made in the window is also not overwritten while it is open
find(account, "WA Taunt").body = "edited by hand"
macroWindow.shown = true
fire("SPELLS_CHANGED")
clock.advance(2)
check("window open: a macro in edit stays", find(account, "WA Taunt").body, "edited by hand")
macroWindow:hide()
check("window closed: the managed body is restored", find(account, "WA Taunt").body ~= "edited by hand", true)

-- Weapons macro: the button remembers the worn weapons per character.
local click = named.BoQuartermasterWeaponsButton.scripts.OnClick
account[#account + 1] = { name = "0B Weapons", body = "an account macro of the same name" }
worn = { [16] = { "Rusty Sword", "INVTYPE_WEAPONMAINHAND" }, [17] = { "Worn Shield", "INVTYPE_SHIELD" } }
click()
check("one-hand set: main hand and equipslot for the off hand", find(character, "0B Weapons").body,
    "#showtooltip\n/equip Rusty Sword\n/equipslot 17 Worn Shield")
check("an account macro of the same name is never written", find(account, "0B Weapons").body,
    "an account macro of the same name")
worn = { [16] = { "Big Axe", "INVTYPE_2HWEAPON" } }
click()
check("two-hand set first, the one-hand set kept", find(character, "0B Weapons").body,
    "#showtooltip\n/equip Big Axe\n/equip Rusty Sword\n/equipslot 17 Worn Shield")
macroWindow.shown = true
worn = { [16] = { "Rusty Mace", "INVTYPE_WEAPONMAINHAND" } }
click()
check("window open: the weapons macro stays", find(character, "0B Weapons").body,
    "#showtooltip\n/equip Big Axe\n/equip Rusty Sword\n/equipslot 17 Worn Shield")
macroWindow:hide()
check("window closed: the click runs, no off hand clears it", find(character, "0B Weapons").body,
    "#showtooltip\n/equip Big Axe\n/equip Rusty Mace")

-- A spell dropped on an action slot becomes its macro.
local ranks = { [8042] = "Earth Shock(Rank 1)", [8045] = "Earth Shock(Rank 3)" }
local rankIds = { ["Earth Shock(Rank 1)"] = 8042, ["Earth Shock(Rank 3)"] = 8045 }
_G.C_Spell = {
    GetSpellName = function(id) return id == 8042 and "Earth Shock" or id == 8045 and "Earth Shock" or nil end,
    GetSpellIDForSpellIdentifier = function(text) return rankIds[text] end,
    GetSpellSubtext = function(id) return id == 8042 and "Rank 1" or id == 8045 and "Rank 3" or "" end,
}
local said = {}
_G.print = function(text) said[#said + 1] = text end
local cursor, bars, placed = nil, {}, {}
_G.GetCursorInfo = function() if cursor then return "spell", 1, "spell", cursor end end
local macroSlot = {} -- slots that hold a macro now
_G.GetActionInfo = function(s)
    if macroSlot[s] then return "macro", 1 end
    if bars[s] then return "spell", bars[s] end
end
_G.PickupMacro = function(index) placed.picked = index end
_G.PlaceAction = function(s) placed.slot = s; macroSlot[s] = true end
_G.ClearCursor = function() placed.cleared = true end
local function dropSpell(id, slotNumber)
    placed, said = {}, {}
    cursor = id
    fire("CURSOR_CHANGED")
    cursor = nil
    bars[slotNumber] = id; macroSlot[slotNumber] = nil
    fire("ACTIONBAR_SLOT_CHANGED", slotNumber)
    fire("CURSOR_CHANGED")
end
-- Only Quartermaster's own macros count. A fake ranked entry stands in for
-- the real ones (none in the data yet).
local savedWA = ns.macros.WA
local anyRank = { name = "WA Earth Shock", spell = "Earth Shock", level = 1, body = "" }
local rankOne = { name = "WA Earth Interr", spell = "Earth Shock", level = 1, rank = 1, body = "" }
ns.macros.WA = { anyRank, rankOne }
account[#account + 1] = { name = "Mine", body = "/cast Earth Shock(Rank 3)" } -- hand-made: never used
account[#account + 1] = { name = "WA Earth Shock", body = "#showtooltip\n/cast Earth Shock" }
local normalIndex = #account
dropSpell(8045, 5)
check("any rank: Quartermaster's macro for the spell, not a hand-made one", placed.picked, normalIndex)
check("placed on the slot dropped on, cursor emptied", placed.slot == 5 and placed.cleared, true)
check("one chat line names spell, rank and macro", table.concat(said, "|"),
    "|cff88ccffQuartermaster:|r Earth Shock (Rank 3) → WA Earth Shock")
dropSpell(8042, 6)
check("rank 1 without its macro: the any-rank macro", placed.picked, normalIndex)
account[#account + 1] = { name = "WA Earth Interr", body = "#showtooltip\n/cast Earth Shock(Rank 1)" }
local rankOneIndex = #account
dropSpell(8042, 7)
check("rank-exact macro wins over the any-rank one", placed.picked, rankOneIndex)
dropSpell(8045, 8)
check("another rank: the ranked macro is skipped", placed.picked, normalIndex)
ns.macros.WA = { rankOne }
dropSpell(8045, 9)
check("only a ranked macro for another rank: the spell stays", placed.picked, nil)
check("no chat line", #said, 0)
ns.macros.WA = {}
dropSpell(8042, 9)
check("hand-made macros only: the spell stays", placed.picked, nil)
check("no chat line", #said, 0)
ns.macros.WA = { anyRank, rankOne }
_G.InCombatLockdown = function() return true end
dropSpell(8045, 10)
check("in combat: nothing replaced", placed.picked, nil)
check("no chat line", #said, 0)
_G.InCombatLockdown = function() return false end
BoQuartermasterDB.dropMacro = false
dropSpell(8045, 11)
check("option off: nothing replaced", placed.picked, nil)
check("no chat line", #said, 0)
BoQuartermasterDB.dropMacro = nil
-- Dropping on an occupied slot: the displaced action is on the cursor, gets
-- the macro, and is picked up again afterwards; a kind that can't be is left.
local function dropOnOccupied(displaced, slotNumber)
    placed = {}
    cursor = 8045; fire("CURSOR_CHANGED")
    bars[slotNumber] = 8045; macroSlot[slotNumber] = nil
    local kind, a1, a2, a3 = unpack(displaced)
    _G.GetCursorInfo = function() return kind, a1, a2, a3 end
    fire("ACTIONBAR_SLOT_CHANGED", slotNumber)
    _G.GetCursorInfo = function() if cursor then return "spell", 1, "spell", cursor end end
    cursor = nil; fire("CURSOR_CHANGED")
end
_G.PickupSpell = function(id) placed.again = "spell:" .. id end
_G.PickupItem = function(id) placed.again = "item:" .. id end
local pickMacro = _G.PickupMacro
_G.PickupMacro = function(index)
    if placed.picked then placed.again = "macro:" .. index else pickMacro(index) end
end
dropOnOccupied({ "spell", 3, "spell", 6603 }, 12)
check("occupied slot: gets the macro", placed.picked == normalIndex and placed.slot == 12, true)
check("occupied slot: the displaced spell is back on the cursor", placed.again, "spell:6603")
dropOnOccupied({ "macro", 7 }, 14)
check("occupied slot: the displaced macro is back", placed.again, "macro:7")
dropOnOccupied({ "item", 6948 }, 15)
check("occupied slot: the displaced item is back", placed.again, "item:6948")
dropOnOccupied({ "mount", 1 }, 16)
check("a kind that can't be restored: nothing replaced", placed.picked, nil)
_G.PickupMacro = pickMacro
-- a slot of a special bar (totem page, shapeshift page): left alone
dropSpell(8045, 137)
check("drop on the totem bar: nothing replaced", placed.picked, nil)
check("and nothing said", #said, 0)
dropSpell(8045, 197)
check("drop on the temporary shapeshift page: nothing replaced", placed.picked, nil)
-- the client refuses the macro on an own slot: no chat line
_G.PlaceAction = function(s) placed.slot = s end
dropSpell(8045, 20)
check("drop refused by the client: nothing said", #said, 0)
_G.PlaceAction = function(s) placed.slot = s; macroSlot[s] = true end
-- a slot change long after the drop is not a drop
clock.advance(2) -- a sweep queued by an earlier sync may run here
placed = {}
bars[13] = 8045
fire("ACTIONBAR_SLOT_CHANGED", 13)
check("no spell carried: nothing replaced", placed.picked, nil)

-- Sweep: the spells already on the bars, after a sync, after combat.
do
    for k in pairs(bars) do bars[k] = nil end
    ns.macros.WA = { anyRank, rankOne }
    local macroOf = {}
    local pickedMacro
    _G.PickupMacro = function(index) pickedMacro = index end
    _G.PlaceAction = function(slotNumber)
        if pickedMacro then macroOf[slotNumber] = pickedMacro; bars[slotNumber] = nil end
    end
    _G.GetActionInfo = function(slotNumber)
        if macroOf[slotNumber] then return "macro", macroOf[slotNumber] end
        if bars[slotNumber] then return "spell", bars[slotNumber] end
    end
    local function reset()
        for k in pairs(macroOf) do macroOf[k] = nil end
        bars[3], bars[40], bars[100], bars[101], bars[150], bars[170] = 8045, 8042, 8045, 12345, 8045, 8042
        bars[137], bars[197] = 8045, 8045 -- totem bar, temporary shapeshift page
        said = {}
    end
    local function sweepAfter(event)
        fire(event)
        clock.advance(3)
    end
    reset()
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: rank 3 and rank 1 slots replaced, rank-exact for rank 1",
        macroOf[3] == normalIndex and macroOf[100] == normalIndex and macroOf[40] == rankOneIndex
        and macroOf[150] == normalIndex and macroOf[170] == rankOneIndex, true)
    check("sweep: the totem bar and the shapeshift page are left alone", bars[137] == 8045 and bars[197] == 8045
        and macroOf[137] == nil and macroOf[197] == nil, true)
    check("sweep: a spell without a macro stays", bars[101], 12345)
    local P = "|cff88ccffQuartermaster:|r "
    local line3, line1 = P .. "Earth Shock (Rank 3) → WA Earth Shock", P .. "Earth Shock (Rank 1) → WA Earth Interr"
    check("sweep: one line per replacement, in slot order", table.concat(said, "|"),
        table.concat({ line3, line1, line3, line3, line1 }, "|"))
    said = {}
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: nothing left, nothing said", #said, 0)
    -- a page the client names as special is skipped; a refused placement says nothing
    reset()
    bars[50], bars[60] = 8045, 8045
    _G.C_ActionBar = { GetOverrideBarIndex = function() return 5 end } -- page 5: slots 49-60
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: the client's override page is skipped", macroOf[50] == nil and bars[50] == 8045, true)
    _G.C_ActionBar = nil
    bars[50], bars[60] = nil, nil
    local place = _G.PlaceAction
    _G.PlaceAction = function(slotNumber) if slotNumber ~= 60 then place(slotNumber) end end
    reset()
    bars[60] = 8045
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: a refused placement says nothing", #said, 5)
    _G.PlaceAction = place
    bars[50], bars[60] = nil, nil
    -- several triggers in a row run one sweep
    reset()
    fire("PLAYER_REGEN_ENABLED"); fire("SPELLS_CHANGED"); fire("PLAYER_REGEN_ENABLED")
    clock.advance(3)
    check("one sweep for several triggers", #said, 5)
    -- after a sync (login, a learned spell)
    reset()
    sweepAfter("SPELLS_CHANGED")
    check("sweep after the sync of a learned spell", macroOf[3], normalIndex)
    -- never in combat, never with the cursor busy: skipped, the next moment catches it
    reset()
    _G.InCombatLockdown = function() return true end
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: nothing in combat", next(macroOf), nil)
    _G.InCombatLockdown = function() return false end
    cursor = 6603
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: nothing with something on the cursor", next(macroOf), nil)
    cursor = nil
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: the next moment catches it", macroOf[3], normalIndex)
    reset()
    BoQuartermasterDB.dropMacro = false
    sweepAfter("PLAYER_REGEN_ENABLED")
    check("sweep: option off", next(macroOf), nil)
    BoQuartermasterDB.dropMacro = nil
end
ns.macros.WA = savedWA

finish()
