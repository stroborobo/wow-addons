-- Disenchant list for the window (DisenchantWindow.lua):
--   - Every item this account disenchants goes on a list (by item id); the
--     window offers the bag copies of listed items.
--   - Soulbound copies first, Bind on Equip after (most disenchants are
--     BoE, so they count).
--   - Kept: items of an equipment set, items an /equip line of any macro
--     names (Bo's weapon swaps: no bind popup in combat later), and items
--     worn right now. The window shows them in red.
--   - Only bag items: the target is bag and slot, never an equipped item.
-- The macro "0P Disenchant" only opens the window (/qmde); it once carried
-- "/use <bag> <slot>", which equips the item on a second press mid-cast,
-- so the addon rewrites any older text.
-- /qmde opens the window, /qmde list prints the list, /qmde forget <number>
-- takes one off, /qmde clear empties it.
--
-- Tested in the game (Probe, 27 Nov): a Disenchant onto bag and slot takes
-- that item, and the item a cast took is the one whose count went down
-- between its start and the next bag update.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local NAME = "0P Disenchant"
local SPELL = 13262 -- Disenchant (wago.tools SpellName, Forever 71139)
local ICON = 134400 -- question mark: #showtooltip shows Disenchant
local BODY = "#showtooltip Disenchant\n/qmde"

local function list()
    BoQuartermasterDB = BoQuartermasterDB or {}
    BoQuartermasterDB.disenchant = BoQuartermasterDB.disenchant or {}
    return BoQuartermasterDB.disenchant
end

local function counts()
    local c = {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then c[info.itemID] = (c[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    return c
end

-- Item ids and lowercased names that must stay: equipment sets and /equip
-- lines of all macros.
local function kept()
    local ids, names = {}, {}
    if C_EquipmentSet then
        for _, set in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
            for _, id in pairs(C_EquipmentSet.GetItemIDs(set) or {}) do
                if type(id) == "number" and id > 0 then ids[id] = true end
            end
        end
    end
    local account, character = GetNumMacros()
    local indexes = {}
    for i = 1, account do indexes[#indexes + 1] = i end
    for i = 1, character do indexes[#indexes + 1] = Constants.MacroConsts.MAX_ACCOUNT_MACROS + i end
    for _, index in ipairs(indexes) do
        local text = GetMacroBody(index) or ""
        for line in text:gmatch("[^\n]+") do
            local rest = line:match("^%s*/equip%S*%s+(.+)$")
            if rest then
                for id in rest:gmatch("item:(%d+)") do ids[tonumber(id)] = true end
                for part in rest:gsub("%[.-%]", ""):gmatch("[^;,]+") do
                    names[part:match("^%s*(.-)%s*$"):lower()] = true
                end
            end
        end
    end
    return ids, names
end

-- Items worn right now: a copy in the bags may be the spare.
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
local function disenchantable(info)
    local quality = info.quality
    if not quality or quality < 2 or quality > 4 then return false end
    local classID = select(6, C_Item.GetItemInfoInstant(info.itemID))
    return DISENCHANTABLE_CLASS[classID] == true
end

-- One row per item, in the order the window shows them:
--   "ok"     listed and in the bags, free to go; bag and slot of the copy
--            to take (soulbound first)
--   "other"  not listed, but disenchantable and in the bags
--   "kept"   in the bags, but in an equipment set, an /equip line or worn
--   "absent" listed, not in the bags
-- row.learned says whether the item is on the list.
local function rows()
    local wanted = list()
    local ids, names = kept()
    local wearing = worn()
    local byId = {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and (wanted[id] or byId[id] or disenchantable(info)) then
                local row = byId[id]
                if not row then
                    row = { id = id, count = 0 }
                    byId[id] = row
                end
                row.count = row.count + (info.stackCount or 1)
                if not row.bag or (info.isBound and not row.bound) then
                    row.bag, row.slot, row.bound = bag, slot, info.isBound
                end
            end
        end
    end
    for id in pairs(wanted) do byId[id] = byId[id] or { id = id, count = 0 } end
    local result = {}
    for id, row in pairs(byId) do
        local name = C_Item.GetItemNameByID(id)
        row.name, row.learned = name, wanted[id] == true
        if row.count == 0 then
            row.state = "absent"
        elseif ids[id] or wearing[id] or (name and names[name:lower()]) then
            row.state = "kept"
        else
            row.state = row.learned and "ok" or "other"
        end
        result[#result + 1] = row
    end
    local rank = { ok = 1, other = 2, kept = 3, absent = 4 }
    table.sort(result, function(a, b)
        if rank[a.state] ~= rank[b.state] then return rank[a.state] < rank[b.state] end
        if (a.bound or false) ~= (b.bound or false) then return a.bound == true end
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

local function trim(s) return (s or ""):gsub("%s+$", "") end

local pending = false
local function update()
    if not IsPlayerSpell(SPELL) then return end
    if InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then
        pending = true
        return
    end
    pending = false
    if ns.refreshDisenchantWindow then ns.refreshDisenchantWindow() end
    local account = GetNumMacros()
    if account == 0 then return end
    local index = GetMacroIndexByName(NAME)
    if index and index > 0 then
        if trim(GetMacroBody(index)) ~= BODY then EditMacro(index, nil, ICON, BODY) end
    elseif account < Constants.MacroConsts.MAX_ACCOUNT_MACROS then
        CreateMacro(NAME, ICON, BODY, false)
        print(PREFIX .. "created " .. NAME)
    end
end

-- Learning: counts at the cast's start, compared at the first bag update
-- after it succeeded.
local before, succeeded
local frame = CreateFrame("Frame")
frame:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
frame:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("EQUIPMENT_SETS_CHANGED")
frame:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_START" then
        if spellID == SPELL then before, succeeded = counts(), false end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if spellID == SPELL and before then succeeded = true end
    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if spellID == SPELL then before, succeeded = nil, false end
    elseif event == "BAG_UPDATE_DELAYED" then
        if succeeded then
            local now = counts()
            for id, n in pairs(before) do
                if (now[id] or 0) < n then
                    if ns.disenchanted then ns.disenchanted(id) end
                    if not list()[id] then
                        list()[id] = true
                        print(PREFIX .. "disenchant list: + " .. (C_Item.GetItemNameByID(id) or id))
                    end
                end
            end
            before, succeeded = nil, false
        end
        if not ns.enabled() then return end
        update()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then update() end
    elseif ns.enabled() then
        update()
    end
end)

local function sorted()
    local ids = {}
    for id in pairs(list()) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

SLASH_BOQUDISENCHANT1 = "/qmde"
SlashCmdList.BOQUDISENCHANT = function(msg)
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local ids = sorted()
    if cmd == "forget" then
        local id = ids[tonumber(arg) or 0]
        if not id then print(PREFIX .. "/qmde forget <number from /qmde>") return end
        list()[id] = nil
        print(PREFIX .. "disenchant list: - " .. (C_Item.GetItemNameByID(id) or id))
    elseif cmd == "clear" then
        BoQuartermasterDB.disenchant = {}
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
function ns.forgetDisenchant(id)
    list()[id] = nil
    print(PREFIX .. "disenchant list: - " .. (C_Item.GetItemNameByID(id) or id))
    update()
end
