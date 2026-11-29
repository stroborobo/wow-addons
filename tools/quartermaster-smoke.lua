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
_G.EditMacro = function(index, _, _, body) local list, i = slot(index); list[i].body = body end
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

finish()
