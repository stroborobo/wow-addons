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

-- The window rebuilds once per frame: a test lets the frame pass.
A_Admin.SetManualClock(0)
local function flush() A_Admin.AdvanceTime(0.1) end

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
    -- spare (25); absent (159) waits folded under Previously
    assertEquals(2, shownRows(f))
    assertTrue(f.fold:IsShown())
    assertTrue(f.fold.label:GetText():find("Previously (1)", 1, true) ~= nil)
    assertTrue(f.fold.expand:IsShown())
    f.fold:Click()
    flush()
    assertTrue(f.fold.collapse:IsShown())
    assertEquals(3, shownRows(f))
    assertEquals(2589, f.rowPool[1].row.id)
    assertEquals("2", f.rowPool[1].count:GetText())
    assertEquals("ok", f.rowPool[2].row.state)
    assertEquals("absent", f.rowPool[3].row.state)
    assertEquals("spell", f.rowPool[1]:GetAttribute("type1"))
    assertEquals(nil, f.rowPool[3]:GetAttribute("type1"))
end)

test("Previously is folded again on every open", function()
    local f = frame()
    f:Hide()
    f:Show()
    flush()
    assertEquals(2, shownRows(f))
    assertTrue(f.fold.expand:IsShown())
    -- unfolded again for the tests below, which look at the absent row
    f.fold:Click()
    flush()
    assertEquals(3, shownRows(f))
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
    flush()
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

test("a result with none left in the bags has no tile until some come back", function()
    local f = frame()
    dustInBags = 0 -- all of it went to the bank
    A_Admin.FireEvent("BAG_UPDATE_DELAYED")
    flush()
    assertTrue(not f.foot.tiles[1]:IsShown())
    disenchant(1)
    assertTrue(f.foot.tiles[1]:IsShown())
    assertEquals("+1", f.foot.tiles[1].plus:GetText())
end)

test("the tray has its section art; Zap adds nothing to the Bo's stuff menu", function()
    assertTrue(frame().foot.art:IsShown())
    -- only Bo_Zap and Bo_Core load here: an entry would have created the table
    assertEquals(nil, _G.BoStuffMenu)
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
    flush()
    local casting = { label = f.card.label:GetText(), cast = f.card.cast:IsShown(),
        name = f.card.name:GetText() or "", id = f.card.row and f.card.row.id }
    A_Admin.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262)
    flush()
    local done = { label = f.card.label:GetText(), cast = f.card.cast:IsShown() }
    -- the game takes the copy out a moment later; here it comes back, so
    -- later tests find the bags as before
    local copy = bags[0][3]
    bags[0][3] = nil
    A_Admin.FireEvent("BAG_UPDATE_DELAYED")
    flush()
    bags[0][3] = copy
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

-- Rows change on the next frame after the bags do; combat blocks the window
-- from touching its secure buttons at all.
local function shape(f)
    local out = {}
    for _, b in ipairs(f.rowPool) do
        if b:IsShown() then out[#out + 1] = b.row.id .. ":" .. b.row.state end
    end
    return table.concat(out, " ")
end

local function bagUpdate()
    A_Admin.FireEvent("BAG_UPDATE_DELAYED")
    flush()
end

test("a press on a slot that holds another item by now puts the card right", function()
    local f = frame()
    assertEquals(2, f.card:GetAttribute("target-slot"))
    -- the soulbound copy was sold, no bag update yet
    local sold = bags[0][2]
    bags[0][2] = nil
    f.card:GetScript("PreClick")(f.card)
    local slot, id = f.card:GetAttribute("target-slot"), f.card.row and f.card.row.id
    bags[0][2] = sold
    bagUpdate()
    assertEquals(1, slot)
    assertEquals(2589, id)
end)

test("a press on a card that shows another item by now disenchants nothing", function()
    local f = frame()
    assertEquals(2589, f.card.row.id)
    -- both copies were sold, no bag update yet: another item moves up
    local one, two = bags[0][1], bags[0][2]
    bags[0][1], bags[0][2] = nil, nil
    f.card:GetScript("PreClick")(f.card)
    local kind, id = f.card:GetAttribute("type1"), f.card.row and f.card.row.id
    flush()
    local rearmed = f.card:GetAttribute("type1")
    bags[0][1], bags[0][2] = one, two
    bagUpdate()
    assertEquals(25, id)
    assertEquals(nil, kind)
    assertEquals("spell", rearmed)
end)

test("in combat a press leaves the attributes alone", function()
    local f = frame()
    local sold = bags[0][2]
    bags[0][2] = nil
    local known = InCombatLockdown
    InCombatLockdown = function() return true end
    f.card:GetScript("PreClick")(f.card)
    InCombatLockdown = known
    local slot = f.card:GetAttribute("target-slot")
    bags[0][2] = sold
    bagUpdate()
    assertEquals(2, slot)
end)

test("in combat the window is not rebuilt", function()
    local f = frame()
    local known = InCombatLockdown
    InCombatLockdown = function() return true end
    bags[0][3] = nil
    bagUpdate()
    local rows = shape(f)
    InCombatLockdown = known
    bagUpdate()
    local after = shape(f)
    bags[0][3] = { itemID = 25, isBound = false }
    bagUpdate()
    assertEquals("2589:ok 25:ok 159:absent", rows)
    assertEquals("2589:ok 25:absent 159:absent", after)
end)

test("switched off, the window still follows the bags", function()
    local f = frame()
    BoZapDB.enabled = false
    bags[0][3] = nil
    bagUpdate()
    local rows = shape(f)
    BoZapDB.enabled = nil
    bags[0][3] = { itemID = 25, isBound = false }
    bagUpdate()
    assertEquals("2589:ok 25:absent 159:absent", rows)
    assertEquals("2589:ok 25:ok 159:absent", shape(f))
end)

test("a burst of events rebuilds the window once", function()
    -- each rebuild asks for the name of every row once
    local real = C_Item.GetItemNameByID
    local scans = 0
    C_Item.GetItemNameByID = function(id)
        if id == 2589 then scans = scans + 1 end
        return real(id)
    end
    A_Admin.FireEvent("BAG_UPDATE_DELAYED")
    A_Admin.FireEvent("GET_ITEM_INFO_RECEIVED")
    A_Admin.FireEvent("BAG_UPDATE_DELAYED")
    local early = scans
    flush()
    C_Item.GetItemNameByID = real
    assertEquals(0, early)
    assertEquals(1, scans)
end)

test("forgetting by the X removes the row", function()
    local f = frame()
    f.rowPool[3].x:Click()
    flush()
    assertEquals(2, shownRows(f))
    assertEquals(nil, BoZapDB.list[159])
end)

test("nothing ready: the card disenchants by hand", function()
    BoZapDB.list = {}
    frame():Hide()
    SlashCmdList.BOZAP("") -- opens again: the list is read anew
    flush()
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
-- although Enchanting's line was asked the bar must stay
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

test("the remove button's art exists in this client", function()
    assertTrue(C_Texture.GetAtlasInfo("common-icon-redx") ~= nil)
    assertTrue(C_Texture.GetAtlasInfo("no-such-atlas-bo") == nil)
end)

test("a refusal right after a press hides that item", function()
    local f = frame()
    local b = f.rowPool[2]
    local id = b.row.id
    b:GetScript("PreClick")(b)
    A_Admin.FireEvent("UI_ERROR_MESSAGE", 0, "Your Enchanting skill is not high enough to disenchant that")
    flush()
    local afterSkill = BoZapDB.never and BoZapDB.never[id]
    A_Admin.FireEvent("UI_ERROR_MESSAGE", 0, ERR_CANT_BE_DISENCHANTED)
    flush()
    local refused = BoZapDB.never and BoZapDB.never[id]
    BoZapDB.never = nil
    assertEquals(nil, afterSkill)
    assertEquals(true, refused)
end)
