-- Quartermaster's disenchant window in wow-ui-sim: it builds from Blizzard's
-- real templates (ButtonFrameTemplate, the proc glow, the scroll frame) and
-- lays out the card and the groups. Bags and macros are stubs.
-- Run: tools/sim.sh --test Bo_Quartermaster

local bags = { [0] = {
    [1] = { itemID = 2589, isBound = false }, -- free
    [2] = { itemID = 2589, isBound = true },
    [3] = { itemID = 25, isBound = false },   -- spare of a worn item: free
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

test("opens with the first free item on the card and the rest grouped", function()
    BoQuartermasterDB = BoQuartermasterDB or {}
    BoQuartermasterDB.disenchant = { [2589] = true, [25] = true, [159] = true }
    SlashCmdList.BOQUDISENCHANT("")
    local f = frame()
    assertTrue(f and f:IsShown())
    assertEquals(2589, f.card.row and f.card.row.id)
    -- the soulbound copy goes first
    assertEquals(2, f.card:GetAttribute("target-slot"))
    -- the card's item stays in Next with its count, then the worn item's
    -- spare (25), then absent (159)
    assertEquals(3, shownRows(f))
    assertEquals(2589, f.rowPool[1].row.id)
    assertEquals("2", f.rowPool[1].count:GetText())
    assertEquals("ok", f.rowPool[2].row.state)
    assertEquals("absent", f.rowPool[3].row.state)
    assertEquals("spell", f.rowPool[1]:GetAttribute("type1"))
    assertEquals(nil, f.rowPool[3]:GetAttribute("type1"))
end)

local DUST = "You receive loot: |cff1eff00|Hitem:10940::::::::1:::::::|h[Strange Dust]|h|rx"
local dustInBags = 0
-- Only the dust is stubbed: other addons' counts stay the simulator's.
local realCount = C_Item.GetItemCount
C_Item.GetItemCount = function(id, ...)
    if id == 10940 then return dustInBags end
    return realCount(id, ...)
end
local function disenchant(n)
    dustInBags = dustInBags + n
    A_Admin.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262)
    A_Admin.FireEvent("CHAT_MSG_LOOT", DUST .. n)
end

test("the tray shows what is in the bags of each result, and the gain", function()
    local f = frame()
    assertTrue(not (f.foot.tiles[1] and f.foot.tiles[1]:IsShown()))
    dustInBags = 4 -- some dust from before
    disenchant(3)
    assertEquals("7", f.foot.tiles[1].count:GetText())
    assertEquals("+3", f.foot.tiles[1].plus:GetText())
    disenchant(2)
    assertEquals("9", f.foot.tiles[1].count:GetText())
    assertEquals("+2", f.foot.tiles[1].plus:GetText())
    assertTrue(not (f.foot.tiles[2] and f.foot.tiles[2]:IsShown()))
end)

test("the section backgrounds switch from Bo's stuff menu", function()
    local f = frame()
    local looks = {}
    for _, e in ipairs(BoStuffMenu) do
        local i = e.text:match("^Disenchant look (%d+)")
        if i then looks[tonumber(i)] = e end
        assertTrue(e.text ~= "Disenchant")
    end
    assertEquals(14, #looks)
    looks[2].func()
    assertTrue(f.foot.inset:IsShown())
    looks[3].func()
    assertTrue(not f.foot.inset:IsShown())
    assertEquals(C_Texture.GetAtlasInfo("weeklyrewards-background-currency-unlocked") ~= nil, f.foot.art:IsShown())
    looks[1].func()
    assertTrue(not f.foot.art:IsShown())
    assertTrue(f.foot.tiles[1]:IsShown())
end)

test("forgetting by the X removes the row", function()
    local f = frame()
    f.rowPool[3].x:Click()
    assertEquals(2, shownRows(f))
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
