-- Quartermaster's disenchant window in wow-ui-sim: it builds from Blizzard's
-- real templates (ButtonFrameTemplate, the proc glow, the scroll frame) and
-- lays out the card and the groups. Bags and macros are stubs.
-- Run: tools/sim.sh --test Bo_Quartermaster

local bags = { [0] = {
    [1] = { itemID = 2589, isBound = false }, -- free
    [2] = { itemID = 2589, isBound = true },
    [3] = { itemID = 25, isBound = true },    -- worn copy: kept
} }
C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end
C_Container.GetContainerItemInfo = function(bag, slot) return bags[bag] and bags[bag][slot] end
GetInventoryItemID = function(_, slot) return slot == 16 and 25 or nil end
IsPlayerSpell = function() return true end
-- No macros: the simulator's CreateMacro wants a string icon where the game
-- takes a file id, and the macro is not what this tests.
GetNumMacros = function() return 0, 0 end
-- An engine constant the game has (Blizzard_MacroUI reads it) and the
-- simulator lacks.
Constants.MacroConsts = Constants.MacroConsts or {}
Constants.MacroConsts.MAX_ACCOUNT_MACROS = Constants.MacroConsts.MAX_ACCOUNT_MACROS or 120

local function frame() return _G.BoQuDisenchantFrame end

local function shownRows(f)
    local n = 0
    for _, b in ipairs(f.rowPool) do if b:IsShown() then n = n + 1 end end
    return n
end

test("opens with the next item on the card and the rest grouped", function()
    BoQuartermasterDB = BoQuartermasterDB or {}
    BoQuartermasterDB.disenchant = { [2589] = true, [25] = true, [159] = true }
    SlashCmdList.BOQUDISENCHANT("")
    local f = frame()
    assertTrue(f and f:IsShown())
    assertEquals(2589, f.card.row and f.card.row.id)
    -- the soulbound copy goes first
    assertEquals(2, f.card:GetAttribute("target-slot"))
    -- kept (25) and absent (159) below; 2589 is on the card only
    assertEquals(2, shownRows(f))
    assertEquals("kept", f.rowPool[1].row.state)
    assertEquals("absent", f.rowPool[2].row.state)
    assertEquals(nil, f.rowPool[1]:GetAttribute("type1"))
end)

test("forgetting by the X removes the row", function()
    local f = frame()
    f.rowPool[2].x:Click()
    assertEquals(1, shownRows(f))
    assertEquals(nil, BoQuartermasterDB.disenchant[159])
end)

test("nothing ready: the card disenchants by hand", function()
    BoQuartermasterDB.disenchant = {}
    SlashCmdList.BOQUDISENCHANT("list") -- any edit path runs update
    SlashCmdList.BOQUDISENCHANT("clear")
    local f = frame()
    assertEquals(nil, f.card.row)
    assertEquals("spell", f.card:GetAttribute("type1"))
    assertEquals(nil, f.card:GetAttribute("target-bag"))
    assertEquals(0, shownRows(f))
end)

test("closes when combat starts", function()
    A_Admin.FireEvent("PLAYER_REGEN_DISABLED")
    assertTrue(not frame():IsShown())
end)
