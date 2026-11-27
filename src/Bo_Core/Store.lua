-- Per-character data in an addon's SavedVariables, keyed by the character's
-- GUID. Not by name and realm: Forever's UnitName gives only the first name,
-- so two characters with the same first name would share an entry, and
-- early in the login GetRealmName is still empty, which split one character
-- into "Gelmni-" and "Gelmni-<realm>".

-- The character's table in db[section], created on first use; nil before
-- the character exists (no GUID yet). db is the addon's SavedVariables
-- table, which the caller makes sure exists. Entries under the old
-- name-realm keys move over once, the full realm winning over the empty
-- one; a section that never had such keys finds none, so the move costs
-- nothing there.
function BoCore.characterStore(db, section)
    if type(db) ~= "table" or type(section) ~= "string" then
        error("BoCore.characterStore(db, section): pass the addon's SavedVariables table and a section name", 2)
    end
    local guid = UnitGUID("player")
    if not guid then return nil end
    db[section] = db[section] or {}
    local entries = db[section]
    local store = entries[guid]
    if not store then
        store = {}
        local name = UnitName("player")
        for _, old in ipairs({ name .. "-", name .. "-" .. GetRealmName() }) do
            if old ~= guid and type(entries[old]) == "table" then
                for k, v in pairs(entries[old]) do store[k] = v end
                entries[old] = nil
            end
        end
        entries[guid] = store
    end
    return store
end
