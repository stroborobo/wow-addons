-- Missing-buff reminders: a row of icons above the PlayerFrame, and the
-- class registry the class files fill. A class file sets ns.classes[CLASS]
-- to a table with any of: missing(m) (adds what the class should have on, with
-- m.buff and m.check), extras(run) (more displays), or own(run) (builds
-- everything itself, as the Paladin does).
local _, ns = ...

local SCALE, healthBars = ns.SCALE, ns.healthBars
local knownSpells, idsOf, concat = ns.knownSpells, ns.idsOf, ns.concat
local procIcon, whenMissing, whenTrue, hideWhenQuiet = ns.procIcon, ns.whenMissing, ns.whenTrue, ns.hideWhenQuiet

ns.classes = {}

local function missingBuffs(entries)
    local size, space, pad = 40, 8, 10
    for i, entry in ipairs(entries) do
        local f = CreateFrame("Frame", nil, PlayerFrame)
        f:SetScale(SCALE)
        f:SetSize(size + 2 * pad, size + 2 * pad)
        -- the row's first place stays where it was; the steps shrink with it
        local bars = healthBars()
        if bars then
            f:SetPoint("CENTER", bars, "TOPLEFT", -146 / SCALE - (i - 1) * (size + space), 96 / SCALE)
        else
            f:SetPoint("CENTER", PlayerFrame, "TOPLEFT", -24 / SCALE - (i - 1) * (size + space), 50 / SCALE)
        end
        local texture = entry.icon or C_Spell.GetSpellTexture(entry.ids[1])
        local show = function(parent, cell) procIcon(parent, cell, texture, size) end
        if entry.ids then whenMissing(f, entry.ids, show) else whenTrue(f, entry, show) end
        hideWhenQuiet(f)
    end
end

local function noneInBags(items)
    return {
        icon = C_Item.GetItemIconByID(items[1]),
        events = { "BAG_UPDATE_DELAYED" },
        missing = function()
            for _, id in ipairs(items) do
                if C_Item.GetItemCount(id) > 0 then return false end
            end
            return true
        end,
    }
end

local function noPet(icon)
    return {
        icon = icon,
        events = { "UNIT_PET" },
        missing = function() return not UnitExists("pet") or UnitIsDead("pet") end,
    }
end

local function offHandWeapon()
    local id = GetInventoryItemID("player", INVSLOT_OFFHAND)
    local loc = id and select(4, C_Item.GetItemInfoInstant(id))
    return loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND"
end

-- A fishing pole needs no enchant: classID 2 (weapon), subclass 20.
local function fishingPole()
    local id = GetInventoryItemID("player", INVSLOT_MAINHAND)
    local class, subclass = select(6, C_Item.GetItemInfoInstant(id))
    return class == 2 and subclass == 20
end

-- A weapon without enchant (shaman imbues, rogue poisons); only with a
-- weapon in hand, not while fishing, and the off hand only where it counts.
local function noEnchant(icon, withOffHand)
    return {
        icon = icon,
        -- the events Blizzard's BuffFrame uses for its enchant icons
        events = { "WEAPON_ENCHANT_CHANGED", "WEAPON_SLOT_CHANGED" },
        missing = function()
            if not GetInventoryItemID("player", INVSLOT_MAINHAND) or fishingPole() then
                return false
            end
            local enchant = C_PaperDollInfo.GetTemporaryEnchantmentInfo
            return not enchant(INVSLOT_MAINHAND)
                or (withOffHand and offHandWeapon() and not enchant(INVSLOT_OFFHAND)) or false
        end,
    }
end

-- Missing buffs per class. Only what this character knows gets a place.
local function classMissing(class)
    local def = ns.classes[class]
    local list = {}
    if not (def and def.missing) then return list end
    local known = knownSpells(function() return true end)
    local function texture(name) return known[name] and C_Spell.GetSpellTexture(known[name][1]) end
    local function knowsAny(...)
        for _, name in ipairs({ ... }) do if known[name] then return name end end
    end
    def.missing({
        known = known, texture = texture, knowsAny = knowsAny,
        buff = function(ids) if #ids > 0 then list[#list + 1] = { ids = ids } end end,
        check = function(entry) list[#list + 1] = entry end,
    })
    return list
end

ns.missingBuffs, ns.classMissing = missingBuffs, classMissing
ns.noneInBags, ns.noPet, ns.noEnchant = noneInBags, noPet, noEnchant
