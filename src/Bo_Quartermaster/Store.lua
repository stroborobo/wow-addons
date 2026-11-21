-- Per-character tables in BoQuartermasterDB, keyed by the character's GUID.
-- Not by name and realm: Forever's UnitName gives only the first name, so
-- two characters with the same first name would share an entry, and early
-- in the login GetRealmName is still empty, which split one character into
-- "Gelmni-" and "Gelmni-<realm>".
local _, ns = ...

-- The character's table in BoQuartermasterDB[section], created on first
-- use; nil before the character exists (no GUID yet). Entries under the old
-- name-realm keys move over once, the full realm winning over the empty one.
function ns.characterStore(section)
    local guid = UnitGUID("player")
    if not guid then return nil end
    BoQuartermasterDB = BoQuartermasterDB or {}
    local db = BoQuartermasterDB
    db[section] = db[section] or {}
    local store = db[section][guid]
    if not store then
        store = {}
        local name = UnitName("player")
        for _, old in ipairs({ name .. "-", name .. "-" .. GetRealmName() }) do
            if old ~= guid and type(db[section][old]) == "table" then
                for k, v in pairs(db[section][old]) do store[k] = v end
                db[section][old] = nil
            end
        end
        db[section][guid] = store
    end
    return store
end
