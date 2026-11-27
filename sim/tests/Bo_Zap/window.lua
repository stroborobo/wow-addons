-- Zap's window in wow-ui-sim: it builds from Blizzard's
-- real templates (ButtonFrameTemplate, the proc glow, the scroll frame) and
-- lays out the card and the groups. Bags and macros are stubs.
-- Run: tools/sim.sh --test Bo_Zap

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

local function frame() return _G.BoZapFrame end

local function shownRows(f)
    local n = 0
    for _, b in ipairs(f.rowPool) do if b:IsShown() then n = n + 1 end end
    return n
end

test("opens with the first free item on the card and the rest grouped", function()
    BoZapDB = BoZapDB or {}
    BoZapDB.list = { [2589] = true, [25] = true, [159] = true }
    SlashCmdList.BOZAP("")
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

test("the tray has its section art; the menu has no disenchant entries", function()
    local f = frame()
    assertTrue(f.foot.art:IsShown())
    for _, e in ipairs(BoStuffMenu or {}) do
        assertTrue(not e.text:find("Disenchant"))
    end
end)

test("a press on a row shows that item on the card while it casts", function()
    local f = frame()
    local b = f.rowPool[2]
    assertEquals(25, b.row.id)
    -- the whole tuple: Blizzard's player frame reads the spell id too
    local realCasting = UnitCastingInfo
    local now = GetTime() * 1000
    UnitCastingInfo = function() return "Disenchant", "", 132871, now, now + 3000, true, "cast", false, 13262 end
    b:GetScript("PreClick")(b)
    A_Admin.FireEvent("UNIT_SPELLCAST_START", "player", "cast", 13262)
    local casting = { label = f.card.label:GetText(), cast = f.card.cast:IsShown(),
        name = f.card.name:GetText() or "", id = f.card.row and f.card.row.id }
    A_Admin.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262)
    local done = { label = f.card.label:GetText(), cast = f.card.cast:IsShown() }
    -- restored before the asserts, so a failed one leaves later tests the real API
    UnitCastingInfo = realCasting
    assertEquals("DISENCHANTING", casting.label)
    assertTrue(casting.cast)
    assertTrue(casting.name:find(b.row.name or "item 25", 1, true) ~= nil)
    -- the card still disenchants the next item when pressed
    assertEquals(2589, casting.id)
    assertEquals("PRESS TO DISENCHANT", done.label)
    assertTrue(not done.cast)
end)

test("forgetting by the X removes the row", function()
    local f = frame()
    f.rowPool[3].x:Click()
    assertEquals(2, shownRows(f))
    assertEquals(nil, BoZapDB.list[159])
end)

test("nothing ready: the card disenchants by hand", function()
    SlashCmdList.BOZAP("clear") -- empties the list and updates the window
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

test("Enchanting's skill bar sits under the title", function()
    local f = frame()
    assertTrue(f.rank ~= nil)
    local point, relativeTo, relativePoint = f.rank:GetPoint(1)
    assertEquals("TOP", point)
    assertTrue(relativeTo == f.TitleContainer)
    assertEquals("BOTTOM", relativePoint)
end)

-- With Tailoring's crafting window open the API answered for Tailoring
-- although Enchanting's line was asked (27 Nov): the bar must stay
-- Enchanting's.
test("the skill bar stays Enchanting while Tailoring's window is open", function()
    local f = frame()
    local saved = { GetProfessions, GetProfessionInfo, C_TradeSkillUI.GetProfessionInfoBySkillLineID }
    GetProfessions = function() return 1, 2 end
    GetProfessionInfo = function(i)
        if i == 1 then return "Tailoring", 0, 78, 150, 0, 0, 197, 0 end
        return "Enchanting", 0, 43, 75, 0, 0, 333, 0
    end
    C_TradeSkillUI.GetProfessionInfoBySkillLineID = function()
        return { professionName = "Tailoring", skillLevel = 78, maxSkillLevel = 150 }
    end
    if not f:IsShown() then ShowUIPanel(f) end -- an earlier test closed it
    A_Admin.FireEvent("SKILL_LINES_CHANGED")
    local text = f.rank.Rank.Text:GetText() or ""
    GetProfessions, GetProfessionInfo, C_TradeSkillUI.GetProfessionInfoBySkillLineID = saved[1], saved[2], saved[3]
    assertTrue(text:find("Enchanting") ~= nil, "bar text: " .. text)
    assertTrue(text:find("43") ~= nil, "bar text: " .. text)
end)

test("without Enchanting the window stays shut", function()
    local f = frame()
    if f:IsShown() then SlashCmdList.BOZAP("") end
    local known = IsPlayerSpell
    IsPlayerSpell = function() return false end
    SlashCmdList.BOZAP("")
    IsPlayerSpell = known
    assertTrue(not f:IsShown())
end)
