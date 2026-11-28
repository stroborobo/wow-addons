-- Magpie's counting: what BoMagpieDB holds and the global BoMagpie other
-- addons read. No event code and no game calls, so an offline test
-- (tools/magpie-smoke.lua) can load it; Events.lua feeds it.
--
-- BoMagpieDB (account-wide, counts only, never raw event lines):
--   sources[key] = { kind, label, attempts, items = { [itemID | "money"] =
--                    { times, total } } }
--     times = attempts that gave the item at least once, total = summed
--     quantity (copper for money)
--   skillups["<rank before>:<item level>"] = { tries, gains }
-- Fields this version doesn't know stay as they are: every write changes
-- a field in place and never rebuilds a table.
local _, ns = ...

BoMagpie = BoMagpie or {}
local M = BoMagpie

-- Not a plain `or {}` on the global: a saved value of the wrong type must
-- not break every later call.
local function db()
    BoMagpieDB = type(BoMagpieDB) == "table" and BoMagpieDB or {}
    local d = BoMagpieDB
    if type(d.sources) ~= "table" then d.sources = {} end
    if type(d.skillups) ~= "table" then d.skillups = {} end
    return d
end
ns.db = db

-- "Creature-0-1465-0-2105-448-0000345678" -> "Creature", 448 (the NPC or
-- object ID is the 6th field; Item and Player GUIDs have no such ID).
local WITH_ID = { Creature = true, Vehicle = true, GameObject = true }
function ns.parseGUID(guid)
    if type(guid) ~= "string" then return nil end
    local kind = guid:match("^(%a+)%-")
    if not kind then return nil end
    if not WITH_ID[kind] then return kind end
    local id = guid:match("^[^-]*%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
    return kind, tonumber(id)
end

local QUALITY = { [2] = "green", [3] = "blue", [4] = "epic" }

function M.disenchantKey(quality, isWeapon, itemLevel)
    return ("disenchant:q%d:%s:%d"):format(quality, isWeapon and "weapon" or "armor", itemLevel)
end

function ns.disenchantLabel(quality, isWeapon, itemLevel)
    return ("Disenchant %s %s, item level %d"):format(
        QUALITY[quality] or ("quality " .. quality), isWeapon and "weapon" or "armor", itemLevel)
end

-- One attempt of a source. items = { [itemID | "money"] = quantity } of
-- this attempt. label (when known) replaces the stored one; fallback only
-- fills a missing label, so a known NPC name is never overwritten by
-- "NPC <id>".
function ns.record(key, kind, label, fallback, items)
    local sources = db().sources
    local s = sources[key]
    if type(s) ~= "table" then s = {}; sources[key] = s end
    s.kind = kind
    s.label = label or s.label or fallback or key
    s.attempts = (s.attempts or 0) + 1
    if type(s.items) ~= "table" then s.items = {} end
    for item, quantity in pairs(items or {}) do
        local entry = s.items[item]
        if type(entry) ~= "table" then entry = {}; s.items[item] = entry end
        entry.times = (entry.times or 0) + 1
        entry.total = (entry.total or 0) + quantity
    end
end

-- One Enchanting skill-up try, gained or not.
function ns.recordSkillup(rank, itemLevel, gained)
    local skillups = db().skillups
    local key = rank .. ":" .. itemLevel
    local s = skillups[key]
    if type(s) ~= "table" then s = {}; skillups[key] = s end
    s.tries = (s.tries or 0) + 1
    s.gains = (s.gains or 0) + (gained and 1 or 0)
end

function M.source(key)
    return db().sources[key]
end

function M.skillup(rank, itemLevel)
    local s = db().skillups[rank .. ":" .. itemLevel]
    if not s then return 0, 0 end
    return s.tries or 0, s.gains or 0
end

-- Corpses and nodes already counted this session: looting one again after
-- closing the window is not a new attempt. A set, filled by markSeen.
function ns.markSeen(seen, guid)
    if seen[guid] then return false end
    seen[guid] = true
    return true
end

-- Sources whose key or label contains filter (plain text, any case), most
-- attempts first; n of them at most. Items of each, most "times" first.
function ns.top(filter, n)
    local needle = (filter or ""):lower()
    local list = {}
    for key, s in pairs(db().sources) do
        if type(s) == "table" and ((s.attempts or 0) > 0)
            and (needle == "" or key:lower():find(needle, 1, true)
                or tostring(s.label or ""):lower():find(needle, 1, true)) then
            list[#list + 1] = { key = key, source = s }
        end
    end
    table.sort(list, function(a, b)
        local x, y = a.source.attempts, b.source.attempts
        if x ~= y then return x > y end
        return a.key < b.key
    end)
    while #list > n do list[#list] = nil end
    for _, row in ipairs(list) do
        local items = {}
        for item, e in pairs(type(row.source.items) == "table" and row.source.items or {}) do
            if type(e) == "table" then items[#items + 1] = { item = item, times = e.times or 0 } end
        end
        table.sort(items, function(a, b)
            if a.times ~= b.times then return a.times > b.times end
            return tostring(a.item) < tostring(b.item)
        end)
        row.items = items
    end
    return list
end
