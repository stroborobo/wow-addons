-- Disenchant macro ("0P Disenchant"), minimal version to test the idea:
--   - Every item this account disenchants goes on a list (by item id). The
--     macro then targets the next item from the bags that is on the list,
--     so each press disenchants one more; with none left it is a plain
--     Disenchant, for picking a new item by hand.
--   - Soulbound copies first, Bind on Equip after (most disenchants are
--     BoE, so they count).
--   - Left out: items of an equipment set, and items an /equip line of any
--     macro names (Bo's weapon swaps): no bind popup in combat later.
--   - Only bag items: the macro names bag and slot, never an equipped item.
-- /qmde lists the list, /qmde forget <number> takes one off, /qmde clear
-- empties it.
--
-- Untested assumptions (Probe topic "disenchant" logs them):
--   - "/cast Disenchant" followed by "/use <bag> <slot>" in one macro
--     disenchants that item (remembered from Classic; not tried in Forever).
--   - The item a Disenchant took is the one whose count went down between
--     the cast's start and the next bag update after it succeeded.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local NAME = "0P Disenchant"
local SPELL = 13262 -- Disenchant (wago.tools SpellName, Forever 71139)
local ICON = 134400 -- question mark: #showtooltip shows the item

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

-- Bag and slot of the next listed item, soulbound first; nil if none.
local function nextItem()
    local wanted = list()
    local ids, names = kept()
    local best
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and wanted[id] and not ids[id] then
                local name = C_Item.GetItemNameByID(id)
                if not (name and names[name:lower()]) then
                    local candidate = { bag = bag, slot = slot, id = id, bound = info.isBound }
                    if candidate.bound then return candidate end
                    best = best or candidate
                end
            end
        end
    end
    return best
end

local function body()
    local item = nextItem()
    if item then
        return "#showtooltip item:" .. item.id .. "\n/cast Disenchant\n/use " .. item.bag .. " " .. item.slot
    end
    return "#showtooltip Disenchant\n/cast Disenchant"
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
    local account = GetNumMacros()
    if account == 0 then return end
    local text = body()
    local index = GetMacroIndexByName(NAME)
    if index and index > 0 then
        if trim(GetMacroBody(index)) ~= text then EditMacro(index, nil, ICON, text) end
    elseif account < Constants.MacroConsts.MAX_ACCOUNT_MACROS then
        CreateMacro(NAME, ICON, text, false)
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
                if (now[id] or 0) < n and not list()[id] then
                    list()[id] = true
                    print(PREFIX .. "disenchant list: + " .. (C_Item.GetItemNameByID(id) or id))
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
    else
        if #ids == 0 then print(PREFIX .. "disenchant list is empty") end
        for i, id in ipairs(ids) do print(PREFIX .. i .. ". " .. (C_Item.GetItemNameByID(id) or id)) end
        return
    end
    update()
end

ns.disenchantMacroBody = body -- for the smoke test
