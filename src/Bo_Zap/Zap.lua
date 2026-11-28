-- Zap: the disenchant list for the window (Window.lua):
--   - Every item this account disenchants goes on a list (by item id); the
--     window offers the bag copies of listed items.
--   - Soulbound copies first, Bind on Equip after (most disenchants are
--     BoE, so they count); within each, lowest item level, then most
--     copies.
--   - Kept, per copy: the copy an equipment set holds, and one copy of an
--     item an /equip line of any macro names (a weapon swap needs no bind
--     popup in combat) unless one is worn. The window shows them in red;
--     every other copy is free.
--   - Only bag items: the target is bag and slot, never an equipped item.
-- The macro "0P Disenchant" only opens the window (/zap); the addon
-- rewrites any other text in it, so a macro from an older version follows.
-- /zap opens the window, /zap list prints the list, /zap forget <number>
-- takes one off, /zap clear empties it.
--
-- Verified in the game: a Disenchant onto bag and slot takes that item,
-- and the item a cast took is the one whose count went down between its
-- start and the next bag update.
local _, ns = ...

-- shared with Window.lua
ns.PREFIX = "|cff88ccffZap:|r "
ns.SPELL = 13262 -- Disenchant (wago.tools SpellName, Forever 71139)
local PREFIX, SPELL = ns.PREFIX, ns.SPELL
local NAME = "0P Disenchant"
local ICON = 134400 -- question mark: #showtooltip shows Disenchant
local BODY = "#showtooltip Disenchant\n/zap"

local function list() return ns.db().list end

-- Calls visit(bag, slot, info) for every filled bag slot.
local function eachSlot(visit)
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then visit(bag, slot, info) end
        end
    end
end

-- Item counts in the bags, and one slot's info per item (its quality).
local function counts()
    local c, infos = {}, {}
    eachSlot(function(_, _, info)
        local id = info.itemID
        c[id] = (c[id] or 0) + (info.stackCount or 1)
        infos[id] = infos[id] or info
    end)
    return c, infos
end

-- Bag slots an equipment set holds: exactly those copies stay.
local function setSlots()
    local slots = {}
    if not (C_EquipmentSet and C_EquipmentSet.GetItemLocations and EquipmentManager_GetLocationData) then
        return slots
    end
    for _, set in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
        for _, location in pairs(C_EquipmentSet.GetItemLocations(set) or {}) do
            local at = type(location) == "number" and EquipmentManager_GetLocationData(location)
            if at and at.isBags and not at.isBank and at.bag then
                slots[at.bag .. ":" .. at.slot] = true
            end
        end
    end
    return slots
end

-- Item ids and lowercased names an /equip line of any macro names. Read
-- once per UPDATE_MACROS: every row refresh asks, and a macro body only
-- changes with that event.
local equipCache
local function equipLines()
    if equipCache then return equipCache.ids, equipCache.names end
    local ids, names = {}, {}
    local account, character = GetNumMacros()
    local indexes = {}
    for i = 1, account do indexes[#indexes + 1] = i end
    for i = 1, character do indexes[#indexes + 1] = Constants.MacroConsts.MAX_ACCOUNT_MACROS + i end
    for _, index in ipairs(indexes) do
        local text = GetMacroBody(index) or ""
        for line in text:gmatch("[^\n]+") do
            local command, rest = line:match("^%s*(/%S+)%s+(.+)$")
            -- not /equipset: its argument is a set's name
            if rest and (command == "/equip" or command == "/equipslot") then
                for id in rest:gmatch("item:(%d+)") do ids[tonumber(id)] = true end
                for part in rest:gsub("%[.-%]", ""):gmatch("[^;,]+") do
                    names[part:match("^%s*(.-)%s*$"):lower()] = true
                end
            end
        end
    end
    equipCache = { ids = ids, names = names }
    return ids, names
end

-- Items worn right now: a worn copy is never in the bags, so it needs no
-- keeping there, and it serves an /equip line itself.
local function worn()
    local ids = {}
    for slot = 1, 19 do
        local id = GetInventoryItemID("player", slot)
        if id then ids[id] = true end
    end
    return ids
end

-- Weapons and armour of Uncommon to Epic quality: what Disenchant takes
-- (remembered; the game still refuses some, and items above the
-- enchanting skill, with an error).
local DISENCHANTABLE_CLASS = { [2] = true, [4] = true } -- Weapon, Armor
-- Items the game won't disenchant carry a flag no API shows; the tooltip
-- names it only while Disenchant waits for a target. NoDisenchant.lua
-- lists them from the client's tables; what it misses (a patch's new
-- items) is learnt when the game refuses one.
local function refused()
    local db = ns.db()
    if type(db.never) ~= "table" then db.never = {} end
    return db.never
end

local function disenchantable(info)
    if ns.NO_DISENCHANT[info.itemID] or refused()[info.itemID] then return false end
    local quality = info.quality
    if not quality or quality < 2 or quality > 4 then return false end
    local classID = select(6, C_Item.GetItemInfoInstant(info.itemID))
    return DISENCHANTABLE_CLASS[classID] == true
end

-- Soulbound before Bind on Equip, then bag order.
local function soulboundFirst(a, b)
    if a.bound ~= b.bound then return a.bound end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-- The copy a successful Disenchant took. Forever takes the item out of
-- the bag a moment after the cast succeeds, and the window would show it
-- once more meanwhile; until the slot changes, it counts one less. A slot
-- that changed shows the bags as they are, so a wrong guess heals itself.
local spent -- { bag, slot, id, count = the stack at the cast }
local SPENT_FOR = 5 -- seconds; the bag has caught up long before

function ns.noteSpent(row)
    local info = row and row.bag and C_Container.GetContainerItemInfo(row.bag, row.slot)
    if not info or info.itemID ~= row.id then return end
    local mark = { bag = row.bag, slot = row.slot, id = row.id, count = info.stackCount or 1 }
    spent = mark
    C_Timer.After(SPENT_FOR, function()
        if spent ~= mark then return end
        spent = nil
        if ns.refreshDisenchantWindow then ns.refreshDisenchantWindow() end
    end)
end

-- The slot's stack as the window counts it: one less while it is spent.
-- Once the slot shows the change, the mark goes: a copy that lands there
-- later counts in full.
local function stackOf(bag, slot, info)
    local n = info.stackCount or 1
    if spent and spent.bag == bag and spent.slot == slot then
        if spent.id == info.itemID and spent.count == n then return n - 1 end
        spent = nil
    end
    return n
end

local function newRow(id, state, copies, learned, name)
    local first = copies[1]
    local count = 0
    for _, c in ipairs(copies) do count = count + c.count end
    return {
        id = id, state = state, count = count, learned = learned, name = name,
        bag = first and first.bag, slot = first and first.slot, bound = first and first.bound or false,
    }
end

-- Rows in the order the window shows them. Keeping is per copy, not per
-- item: only the copy an equipment set holds, and for an
-- item an /equip line names one copy (soulbound if any: no bind popup in
-- combat), unless one is worn. Every other copy is free.
--   "ok"     listed, free copies in the bags (target: the first of them)
--   "other"  not listed, disenchantable, free copies in the bags
--   "kept"   the copies that stay, as their own row
--   "absent" listed, not in the bags
-- row.learned says whether the item is on the list.
local function rows()
    local wanted = list()
    local inSet = setSlots()
    local equipIds, equipNames = equipLines()
    local wearing = worn()
    local copiesOf, bagNames = {}, {}
    if spent and not C_Container.GetContainerItemInfo(spent.bag, spent.slot) then spent = nil end
    eachSlot(function(bag, slot, info)
        local id = info.itemID
        local stack = stackOf(bag, slot, info)
        if stack > 0 and (wanted[id] or copiesOf[id] or disenchantable(info)) then
            copiesOf[id] = copiesOf[id] or {}
            -- the bag knows the name even where the item cache doesn't yet
            bagNames[id] = bagNames[id] or info.itemName or (info.hyperlink or ""):match("%[(.-)%]")
            table.insert(copiesOf[id], {
                bag = bag, slot = slot, bound = info.isBound == true,
                count = stack, inSet = inSet[bag .. ":" .. slot],
            })
        end
    end)
    for id in pairs(wanted) do copiesOf[id] = copiesOf[id] or {} end
    local result = {}
    for id, copies in pairs(copiesOf) do
        local name = bagNames[id] or C_Item.GetItemNameByID(id)
        local learned = wanted[id] == true
        table.sort(copies, soulboundFirst)
        local free, keep = {}, {}
        local forMacro = not wearing[id] and (equipIds[id] or (name and equipNames[name:lower()]))
        for _, c in ipairs(copies) do
            if c.inSet then
                keep[#keep + 1] = c
            elseif forMacro then
                keep[#keep + 1] = c
                forMacro = false
            else
                free[#free + 1] = c
            end
        end
        if #copies == 0 then
            result[#result + 1] = newRow(id, "absent", copies, learned, name)
        end
        if #free > 0 then
            result[#result + 1] = newRow(id, learned and "ok" or "other", free, learned, name)
        end
        if #keep > 0 then
            result[#result + 1] = newRow(id, "kept", keep, learned, name)
        end
    end
    -- Within a state: soulbound first, then the lowest item level (cheap
    -- items go first while skilling), then the most copies. An item
    -- level the cache doesn't know yet sorts last.
    local rank = { ok = 1, other = 2, kept = 3, absent = 4 }
    local level = {}
    for _, r in ipairs(result) do
        level[r.id] = level[r.id] or select(4, C_Item.GetItemInfo(r.id)) or math.huge
    end
    table.sort(result, function(a, b)
        if rank[a.state] ~= rank[b.state] then return rank[a.state] < rank[b.state] end
        if a.bound ~= b.bound then return a.bound end
        if level[a.id] ~= level[b.id] then return level[a.id] < level[b.id] end
        if a.count ~= b.count then return a.count > b.count end
        return (a.name or "") < (b.name or "")
    end)
    return result
end

-- Disenchant onto one bag item: a secure button with the spell and the
-- item as target-bag/target-slot. Blizzard uses the item only while the
-- spell waits for a target, so a second press mid-cast does nothing; a
-- macro's "/use <bag> <slot>" would equip the item then.
function ns.armDisenchant(button, row)
    if row then
        button:SetAttribute("type1", "spell")
        button:SetAttribute("spell1", SPELL)
        button:SetAttribute("target-bag", row.bag)
        button:SetAttribute("target-slot", row.slot)
    else
        button:SetAttribute("type1", nil)
        button:SetAttribute("target-bag", nil)
        button:SetAttribute("target-slot", nil)
    end
end

function ns.newDisenchantButton(name, parent)
    local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyUp")
    -- act on release for mouse and ConsolePort alike
    b:SetAttribute("useOnKeyDown", false)
    return b
end

local pending = false
local function update()
    if not IsPlayerSpell(SPELL) then return end
    -- the window shows the bags whether or not the macro is kept
    if ns.refreshDisenchantWindow then ns.refreshDisenchantWindow() end
    if not ns.enabled() then return end
    if InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then
        pending = true
        return
    end
    pending = false
    -- keepIcon: a macro of this name that isn't ours keeps its own icon
    if BoCore.ensureMacro({ name = NAME, body = BODY, icon = ICON, keepIcon = true }) == "created" then
        print(PREFIX .. "created " .. NAME)
    end
end

-- Learning: counts at the cast's start, compared at the first bag update
-- after it succeeded. Only a single disenchantable item that left the bags
-- counts: eating, selling or mailing something meanwhile must teach nothing.
local before, beforeInfos, succeeded
local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("EQUIPMENT_SETS_CHANGED")
frame:RegisterEvent("UPDATE_MACROS")
frame:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_START" then
        if spellID == SPELL then
            local c, infos = counts()
            before, beforeInfos, succeeded = c, infos, false
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if spellID == SPELL and before then succeeded = true end
    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if spellID == SPELL then before, beforeInfos, succeeded = nil, nil, false end
    elseif event == "BAG_UPDATE_DELAYED" then
        if succeeded then
            local now = counts()
            local gone = {}
            for id, n in pairs(before) do
                if (now[id] or 0) < n then gone[#gone + 1] = id end
            end
            local id = gone[1]
            if #gone == 1 and not list()[id] and disenchantable(beforeInfos[id]) then
                list()[id] = true
                print(PREFIX .. "disenchant list: + " .. (C_Item.GetItemNameByID(id) or id))
            end
            before, beforeInfos, succeeded = nil, nil, false
        end
        update()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then update() end
    else
        if event == "UPDATE_MACROS" then equipCache = nil end
        update()
    end
end)

local function sorted()
    local ids = {}
    for id in pairs(list()) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

SLASH_BOZAP1 = "/zap"
SlashCmdList.BOZAP = function(msg)
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local ids = sorted()
    if cmd == "forget" then
        local id = ids[tonumber(arg) or 0]
        if not id then print(PREFIX .. "/zap forget <number from /zap>") return end
        list()[id] = nil
        print(PREFIX .. "disenchant list: - " .. (C_Item.GetItemNameByID(id) or id))
    elseif cmd == "clear" then
        ns.db().list = {}
        print(PREFIX .. "disenchant list emptied")
    elseif cmd == "" and ns.toggleDisenchantWindow then
        ns.toggleDisenchantWindow()
        return
    else
        if #ids == 0 then print(PREFIX .. "disenchant list is empty") end
        for i, id in ipairs(ids) do print(PREFIX .. i .. ". " .. (C_Item.GetItemNameByID(id) or id)) end
        return
    end
    update()
end


ns.disenchantRows = rows
ns.updateDisenchant = update
function ns.refuseDisenchant(id)
    if refused()[id] then return end
    refused()[id] = true
    print(PREFIX .. "can't be disenchanted, no longer offered: " .. (C_Item.GetItemNameByID(id) or id))
    update()
end

function ns.forgetDisenchant(id)
    list()[id] = nil
    print(PREFIX .. "disenchant list: - " .. (C_Item.GetItemNameByID(id) or id))
    update()
end
