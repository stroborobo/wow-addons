-- What the class files know about spells: this character's spells by name,
-- widened to every rank, and the lists they are looked up in.
local _, ns = ...

-- The spellbook lists only a spell's highest rank, and only the ranks known
-- at login: a lower rank cast, or one learned later, would count as
-- missing. So a known name matches every ID of that name in Forever's
-- SpellName table (wago.tools, build 1.60.1.70888). NPC variants are in
-- it too; they only match while on the player. The class files register
-- their names (ns.addRanks).
ns.ALL_RANKS = {}

function ns.addRanks(byName)
    for name, ids in pairs(byName) do ns.ALL_RANKS[name] = ids end
end

-- Spell IDs of the spells this character knows, by name, widened to all
-- ranks (ALL_RANKS). Returns name -> list of IDs.
local function knownSpells(match)
    local found = {}
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if skill then
            for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(index, Enum.SpellBookSpellBank.Player)
                if info and info.spellID and info.name and match(info.name) then
                    found[info.name] = found[info.name] or {}
                    table.insert(found[info.name], info.spellID)
                end
            end
        end
    end
    for name, ids in pairs(found) do
        for _, id in ipairs(ns.ALL_RANKS[name] or {}) do
            if not tContains(ids, id) then ids[#ids + 1] = id end
        end
    end
    return found
end

local function idsOf(byName, ...)
    local ids = {}
    for _, name in ipairs({ ... }) do
        for _, id in ipairs(byName[name] or {}) do ids[#ids + 1] = id end
    end
    return ids
end

local function allIds(byName)
    local ids = {}
    for _, list in pairs(byName) do
        for _, id in ipairs(list) do ids[#ids + 1] = id end
    end
    return ids
end

local function concat(...)
    local out = {}
    for _, list in ipairs({ ... }) do
        for _, v in ipairs(list) do out[#out + 1] = v end
    end
    return out
end


ns.knownSpells, ns.idsOf, ns.allIds, ns.concat = knownSpells, idsOf, allIds, concat
