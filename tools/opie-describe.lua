-- Describe OPie rings as a tree, not as they are stored.
--
-- Usage: lua tools/opie-describe.lua <OPie.lua> [--names FILE]
--   <OPie.lua>    the OPie SavedVariables file of one client
--   --names FILE  optional: lines "<id>TAB<name>" or "<kind>:<id>TAB<name>"
--                 (kind = spell, item, toy, mount); entries and
--                 {{spell:a/b}} lists then show the names. No names file
--                 ships with the repo: data/forever-spells has names but
--                 no spell IDs, so IDs cannot be resolved from it.
--
-- Writes plain text to stdout, all or nothing. Exit 0 on success, 1 when
-- the file is unusable (missing, no OPie_SavedData, no RingKeeper), 2 on
-- bad usage. Lua 5.1.
--
-- Layout:
--   BINDINGS     per profile: binding -> ring (or "unbound")
--   TREE         per bound ring, entries indented, nested rings expanded
--                once; a repeat says "see above"; a ring inside itself
--                says "cycle"
--   NOT REACHED  rings no binding reaches (directly or nested)
--   OTHER DATA   profile settings and other stored keys, verbatim
--   SUMMARY      counts
--
-- What the reading rests on (OPie 8.10 source, CustomRings.lua and
-- ActionBook.lua, read 29 Nov 2026):
-- * A slice is {type, arg, ...} or has id: a number is a spell id, a string
--   is macro text. Ring-level keys (name, limit, hotkey, ...) sit beside the
--   array part of the ring table.
-- * A ring with "v" is a copy of a ring OPie itself bundles ("vm" says
--   which parts were modified). A bundled ring nobody modified is not in
--   the file at all; a nested ring missing from the file is reported as
--   such (it is either an unmodified bundled ring or missing).
-- * Entry "embed" (else the nested ring's own "embed") true: the nested
--   ring's entries are merged into the parent circle; otherwise the entry
--   opens the nested ring as a sub-ring.
-- * Ring "hotkey" is a default binding that applies only when the profile
--   has no Bindings entry for the ring (false = explicitly unbound) and
--   the option UseDefaultBindings is on (on by default).
-- * "onOpen" is the index of an entry that runs when the ring opens
--   instead of being a slice.
-- Anything not named here is printed under "other field" and never dropped.

local function usage()
    io.stderr:write("Usage: lua tools/opie-describe.lua <OPie.lua> [--names FILE]\n")
    os.exit(2)
end

local path, namesPath
do
    local i = 1
    while i <= #arg do
        local a = arg[i]
        if a == "--names" then
            i = i + 1
            namesPath = arg[i]
            if not namesPath then usage() end
        elseif a:sub(1, 2) == "--" or path then
            usage()
        else
            path = a
        end
        i = i + 1
    end
    if not path then usage() end
end

local function fail(msg)
    io.stderr:write("opie-describe: " .. msg .. "\n")
    os.exit(1)
end

local fh = io.open(path, "r")
if not fh then fail("cannot read " .. path) end
local src = fh:read("*a")
fh:close()
local env = {}
local chunk, err = loadstring(src, "=" .. path)
if not chunk then fail(path .. " is not valid Lua: " .. tostring(err)) end
setfenv(chunk, env)
local ok, rerr = pcall(chunk)
if not ok then fail(path .. " failed to run: " .. tostring(rerr)) end
local SV = env.OPie_SavedData
if type(SV) ~= "table" then fail(path .. " has no OPie_SavedData table") end
local PS = SV.PersistentStorage
local RK = type(PS) == "table" and PS.RingKeeper
if type(RK) ~= "table" then fail(path .. " has no OPie_SavedData.PersistentStorage.RingKeeper table") end

local names = {}
if namesPath then
    local nf = io.open(namesPath, "r")
    if not nf then fail("cannot read names file " .. namesPath) end
    for line in nf:lines() do
        local k, v = line:match("^([^\t]+)\t(.+)$")
        if k then names[k] = v end
    end
    nf:close()
end
local function nameOf(kind, id)
    return names[kind .. ":" .. tostring(id)] or names[tostring(id)]
end

----------------------------------------------------------------- helpers
local function sortedKeys(t)
    local ks = {}
    for k in pairs(t) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then return ta == "number" end
        return a < b
    end)
    return ks
end
local function inline(v)
    local t = type(v)
    if t == "string" then return '"' .. v:gsub("\r?\n", " | ") .. '"' end
    if t ~= "table" then return tostring(v) end
    local parts = {}
    for _, k in ipairs(sortedKeys(v)) do
        parts[#parts + 1] = (type(k) == "number" and "" or (tostring(k) .. "=")) .. inline(v[k])
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local out = {}
local function w(indent, text) out[#out + 1] = indent .. text end

-- bracket groups of a conditional string: "[a,b][c]" -> {"a,b", "c"}
local function groups(s)
    local g = {}
    for inner in s:gmatch("%[([^%]]*)%]") do g[#g + 1] = inner end
    return g
end
-- a condition about modifier keys or mouse buttons cannot work on a gamepad
local function isModOrButton(group)
    for tok in group:gmatch("[^,/%s]+") do
        local t = tok:gsub(":.*", "")
        if t == "mod" or t == "nomod" or t == "modifier" or t == "nomodifier"
            or t == "btn" or t == "nobtn" or t == "button" or t == "nobutton" then
            return true
        end
    end
    return false
end
local function describeConditions(indent, label, s)
    for _, g in ipairs(groups(s)) do
        local flag = isModOrButton(g) and "   <-- MODIFIER/BUTTON" or ""
        w(indent, label .. ": [" .. g .. "]" .. flag)
    end
end

local KIND = {
    item = "item", toy = "toy", mount = "mount", ring = "nested ring",
    petspell = "pet action",
    uipanel = "UI panel", raidmark = "raid marker", worldmark = "world marker",
    ["opie.databroker.launcher"] = "data-broker launcher",
    extrabutton = "OPie built-in: extra action button",
    zoneability = "OPie built-in: zone abilities",
    ["opie.autoquest"] = "OPie built-in: auto quest item",
    ["opie.ext"] = "OPie built-in: extension",
    specset = "OPie built-in: specialization set",
    housing = "OPie built-in: housing travel",
}
local SLICE_KNOWN = { label = 1, icon = 1, c = 1, show = 1, embed = 1, fastClick = 1,
    rotationMode = 1, id = 1, sliceToken = 1, vm = 1 }
local RING_KNOWN = { name = 1, limit = 1, hotkey = 1, internal = 1, v = 1, vm = 1,
    save = 1, embed = 1, onOpen = 1, dropTokens = 1, noOpportunisticCA = 1 }

------------------------------------------------------------ ring registry
local rings, ringNames, nEntries = {}, {}, 0
local NOT_RINGS = { OPieFlagStore = 1, OPieDeletedRings = 1 }
for _, k in ipairs(sortedKeys(RK)) do
    if type(RK[k]) == "table" and not NOT_RINGS[k] then
        rings[k] = RK[k]
        ringNames[#ringNames + 1] = k
        nEntries = nEntries + #RK[k]
    end
end

local function ringTitle(key)
    local r = rings[key]
    return r and r.name and (r.name ~= key and ('"' .. r.name .. '"') or "") or ""
end

local function nestedTarget(slice)
    if slice[1] == "ring" and type(slice[2]) == "string" then return slice[2] end
end

------------------------------------------------------------- describing
local shown = {}   -- ring key -> true once expanded
local stack = {}   -- ring keys being expanded now
local reachable = {}

local function describeEntry(indent, i, s, parentRing, expand)
    local kind, what
    if type(s.id) == "number" then
        kind, what = "spell", tostring(s.id)
        local n = nameOf("spell", s.id)
        if n then what = what .. " (" .. n .. ")" end
    elseif type(s.id) == "string" then
        kind = "macro"
    elseif type(s[1]) == "string" then
        kind = KIND[s[1]] or ("unknown action type " .. s[1])
        local rest = {}
        for j = 2, #s do rest[#rest + 1] = inline(s[j]) end
        what = table.concat(rest, " ")
        if s[1] == "item" or s[1] == "toy" or s[1] == "mount" then
            local n = nameOf(s[1], s[2])
            if n then what = what .. " (" .. n .. ")" end
        end
    else
        kind, what = "empty or unreadable entry", inline(s)
    end
    local head = string.format("%d. %s", i, kind)
    if what then head = head .. " " .. what end
    if s.label then head = head .. ' label "' .. tostring(s.label) .. '"' end
    if s.sliceToken ~= nil then head = head .. "  [sliceToken " .. tostring(s.sliceToken) .. "]" end
    w(indent, head)
    local d = indent .. "    "
    if kind == "macro" then
        local lineNo = 0
        local text = s.id
        local trailing = text:sub(-1) == "\n"
        if trailing then text = text:sub(1, -2) end
        for line in (text .. "\n"):gmatch("(.-)\r?\n") do
            lineNo = lineNo + 1
            w(d, "macro line " .. lineNo .. ": " .. line)
            describeConditions(d, "  condition in line " .. lineNo, line)
            for list in line:gmatch("{{(%w+:[^}]*)}}") do
                local k, ids = list:match("^(%w+):(.*)$")
                if ids:find("/", 1, true) then
                    w(d, "  alternatives in line " .. lineNo .. ": {{" .. list .. "}} (" .. k .. " IDs, in this order)")
                end
                if k == "spell" then
                    for id in ids:gmatch("%d+") do
                        local n = nameOf("spell", id)
                        if n then w(d, "  spell " .. id .. " = " .. n) end
                    end
                end
            end
        end
    end
    if kind == "macro" and s.id:sub(-1) == "\n" then w(d, "(macro text ends with a newline)") end
    if s.show ~= nil then
        w(d, "show: " .. inline(s.show))
        if type(s.show) == "string" then describeConditions(d, "  condition", s.show) end
    end
    if s.embed ~= nil then
        w(d, "embed: " .. tostring(s.embed) .. (nestedTarget(s) and (s.embed
            and " (nested ring's entries are merged into this ring's circle)"
            or " (opens as a sub-ring)") or ""))
    end
    if s.fastClick ~= nil then w(d, "fastClick: " .. tostring(s.fastClick)) end
    if s.rotationMode ~= nil then w(d, "rotationMode: " .. tostring(s.rotationMode)) end
    if s.icon ~= nil then w(d, "icon: " .. tostring(s.icon)) end
    if s.c ~= nil then w(d, "colour: " .. tostring(s.c)) end
    if s.vm ~= nil then w(d, "modified-from-bundled mask vm: " .. tostring(s.vm)) end
    -- unknown fields, positional values beyond the type and its argument
    for _, k in ipairs(sortedKeys(s)) do
        if type(k) == "string" and not SLICE_KNOWN[k] then
            w(d, "other field " .. k .. ": " .. inline(s[k]))
        elseif type(k) == "number" and k > 2 then
            w(d, "other positional value " .. k .. ": " .. inline(s[k]))
        end
    end
    local target = nestedTarget(s)
    if target then expand(d, target, s) end
end

local function describeRing(indent, key, viaSlice)
    local r = rings[key]
    local title = ringTitle(key)
    local ident = "ring " .. key .. (title ~= "" and (" " .. title) or "")
    if not r then
        w(indent, ident .. ": not in SavedVariables (an unmodified OPie bundled ring, or missing)")
        return
    end
    for _, k in ipairs(stack) do
        if k == key then
            w(indent, ident .. ": cycle, already being expanded above")
            return
        end
    end
    if shown[key] then
        w(indent, ident .. ": see above")
        return
    end
    shown[key] = true
    reachable[key] = true
    stack[#stack + 1] = key
    local bundled = r.v ~= nil and " [OPie bundled ring v=" .. tostring(r.v) .. "]" or ""
    w(indent, ident .. bundled .. ", " .. #r .. " entries")
    local d = indent .. "    "
    if r.limit ~= nil then w(d, "limit: only for " .. inline(r.limit)) end
    if r.hotkey ~= nil then w(d, "hotkey (default binding, used only if the profile has no binding for this ring): " .. inline(r.hotkey)) end
    if r.embed ~= nil then w(d, "embed: " .. tostring(r.embed)) end
    if r.onOpen ~= nil then w(d, "onOpen: " .. inline(r.onOpen)) end
    if r.internal ~= nil then w(d, "internal: " .. tostring(r.internal)) end
    if r.noOpportunisticCA ~= nil then w(d, "noOpportunisticCA: " .. tostring(r.noOpportunisticCA)) end
    if r.vm ~= nil then w(d, "vm (modified-from-bundled mask): " .. tostring(r.vm)) end
    if r.dropTokens ~= nil then w(d, "dropTokens: " .. inline(r.dropTokens)) end
    if r.save ~= nil then w(d, "save: " .. tostring(r.save)) end
    for _, k in ipairs(sortedKeys(r)) do
        if type(k) == "string" and not RING_KNOWN[k] then
            w(d, "other field " .. k .. ": " .. inline(r[k]))
        end
    end
    local function expand(ind, target, slice)
        describeRing(ind, target, slice)
    end
    for i = 1, #r do describeEntry(d, i, r[i], key, expand) end
    stack[#stack] = nil
end

-- longest chain of nested rings below a ring (a bound ring is depth 0)
local function depthOf(key, seen)
    local r = rings[key]
    if not r or seen[key] then return 0 end
    seen[key] = true
    local best = 0
    for i = 1, #r do
        local t = nestedTarget(r[i])
        if t and rings[t] and not seen[t] then
            local dd = 1 + depthOf(t, seen)
            if dd > best then best = dd end
        end
    end
    seen[key] = nil
    return best
end

---------------------------------------------------------------- output
local profiles = type(SV.ProfileStorage) == "table" and SV.ProfileStorage or {}
local boundRings, maxDepth = {}, 0

w("", "OPie SavedVariables: " .. path)
w("", "OPie " .. tostring(SV._OPieVersion) .. ", game " .. tostring(SV._GameVersion)
    .. ", locale " .. tostring(SV._GameLocale))
w("", "")
w("", "BINDINGS")
local anyBinding = false
for _, p in ipairs(sortedKeys(profiles)) do
    local b = type(profiles[p]) == "table" and profiles[p].Bindings
    if type(b) == "table" then
        for _, ring in ipairs(sortedKeys(b)) do
            anyBinding = true
            local v = b[ring]
            if v == false then
                w("  ", "profile " .. p .. ": ring " .. ring .. " is explicitly unbound (false)")
            else
                w("  ", "profile " .. p .. ": " .. tostring(v) .. " -> ring " .. ring)
                if profiles[p] and type(v) == "string" then
                    boundRings[#boundRings + 1] = { profile = p, ring = ring, key = v }
                end
            end
        end
    end
end
if not anyBinding then w("  ", "(no bindings stored)") end

w("", "")
w("", "TREE (each ring is expanded once; depth 0 = a ring a binding opens)")
for _, b in ipairs(boundRings) do
    w("", "")
    w("", "[profile " .. b.profile .. "] " .. b.key .. " opens:")
    describeRing("  ", b.ring)
    local dd = depthOf(b.ring, {})
    if dd > maxDepth then maxDepth = dd end
end
if #boundRings == 0 then w("  ", "(none)") end

-- rings reached only by nesting count as reachable; the rest are listed
-- here, roots first so a nested ring is expanded under its parent
local referenced = {}
for _, k in ipairs(ringNames) do
    for i = 1, #rings[k] do
        local t = nestedTarget(rings[k][i])
        if t and t ~= k then referenced[t] = true end
    end
end
w("", "")
w("", "NOT REACHED (rings no binding reaches, directly or nested)")
local unreached = 0
local function listUnreached(requireRoot)
    for _, k in ipairs(ringNames) do
        if not reachable[k] and not shown[k] and (not requireRoot or not referenced[k]) then
            unreached = unreached + 1
            w("", "")
            describeRing("  ", k)
            local dd = depthOf(k, {})
            if dd > maxDepth then maxDepth = dd end
        end
    end
end
listUnreached(true)
listUnreached(false)
if unreached == 0 then w("  ", "(none)") end

w("", "")
w("", "OTHER DATA (verbatim)")
for _, k in ipairs(sortedKeys(SV)) do
    if k ~= "PersistentStorage" and k ~= "ProfileStorage" then
        w("  ", k .. " = " .. inline(SV[k]))
    end
end
for _, p in ipairs(sortedKeys(profiles)) do
    for _, k in ipairs(sortedKeys(profiles[p])) do
        if k ~= "Bindings" then w("  ", "profile " .. p .. " " .. k .. " = " .. inline(profiles[p][k])) end
    end
end
for _, k in ipairs(sortedKeys(PS)) do
    if k ~= "RingKeeper" then w("  ", "PersistentStorage." .. k .. " = " .. inline(PS[k])) end
end
for _, k in ipairs(sortedKeys(RK)) do
    if NOT_RINGS[k] or type(RK[k]) ~= "table" then
        w("  ", "RingKeeper." .. k .. " = " .. inline(RK[k]))
    end
end

w("", "")
w("", "SUMMARY")
w("", string.format("rings: %d, entries: %d, deepest nesting: %d (bound ring = 0), rings not reached: %d",
    #ringNames, nEntries, maxDepth, unreached))

io.write(table.concat(out, "\n"), "\n")
