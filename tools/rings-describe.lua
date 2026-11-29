-- Prints the rings of src/Bo_Rings/Data.lua as a tree, the way OPie would get
-- them for a given client and set of loaded addons, in the layout of
-- opie-describe.lua so the two outputs can be compared line by line.
--
-- Usage: lua tools/rings-describe.lua [--client NAME] [--addon NAME]...
--                                     [--all-addons] [--menu TEXT]...
--                                     [--data FILE]
--   --client NAME   game client, default "forever" (the only one so far)
--   --addon NAME    an addon that counts as loaded; repeatable
--   --all-addons    every addon the data names counts as loaded
--   --menu TEXT     an action in the "Bo's stuff" menu; repeatable, in order.
--                   Without any the menu is empty and its ring is left out
--   --data FILE     another data file than src/Bo_Rings/Data.lua
-- Run from anywhere; paths of the addon resolve from this file.
--
-- Writes plain text to stdout, all or nothing: the tree (tokens left out, they
-- are derived and checked by Rings.lua), then what the addon's own rules
-- (`addon`, `client`) left out. Exit 0 on success, 1 when the data is broken
-- (a duplicate token, a nested ring that does not exist, a cycle, ...; the
-- problems go to stderr), 2 on bad usage. Lua 5.1.

local here = arg[0]:match("^(.*)/") or "."
local root = here .. "/.."

local function usage()
    io.stderr:write("Usage: lua tools/rings-describe.lua [--client NAME] [--addon NAME]... [--all-addons] [--menu TEXT]... [--data FILE]\n")
    os.exit(2)
end

local client, addons, allAddons, menu, dataPath = "forever", {}, false, {}, root .. "/src/Bo_Rings/Data.lua"
do
    local i = 1
    local function value()
        i = i + 1
        if not arg[i] then usage() end
        return arg[i]
    end
    while i <= #arg do
        local a = arg[i]
        if a == "--client" then client = value()
        elseif a == "--addon" then addons[value()] = true
        elseif a == "--all-addons" then allAddons = true
        elseif a == "--menu" then menu[#menu + 1] = value()
        elseif a == "--data" then dataPath = value()
        else usage() end
        i = i + 1
    end
end

local function fail(msg)
    io.stderr:write("rings-describe: " .. msg .. "\n")
    os.exit(1)
end

-- Rings.lua also sets up the game's side (slash command, login frame); give
-- it just enough to load.
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.SlashCmdList = {}

local ns = {}
for _, file in ipairs({ dataPath, root .. "/src/Bo_Rings/Rings.lua" }) do
    local chunk, err = loadfile(file)
    if not chunk then fail("cannot load " .. file .. ": " .. tostring(err)) end
    local ok, rerr = pcall(chunk, "Bo_Rings", ns)
    if not ok then fail(file .. " failed to run: " .. tostring(rerr)) end
end
if type(ns.data) ~= "table" then fail(dataPath .. " did not set ns.data") end

if allAddons then
    for _, ring in ipairs(ns.data.rings or {}) do
        for _, entry in ipairs(ring) do
            if type(entry) == "table" and type(entry.addon) == "string" then addons[entry.addon] = true end
        end
    end
end

local plan, errors = ns.plan(ns.data, { client = client, addons = addons, menu = menu })
if not plan then
    for _, e in ipairs(errors) do io.stderr:write("rings-describe: " .. e .. "\n") end
    os.exit(1)
end

----------------------------------------------------------------- helpers
local out = {}
local function w(indent, text) out[#out + 1] = indent .. text end

local function sortedKeys(t)
    local ks = {}
    for k in pairs(t) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b)
        if type(a) ~= type(b) then return type(a) == "number" end
        return a < b
    end)
    return ks
end

local function inline(v)
    if type(v) == "string" then return '"' .. v:gsub("\r?\n", " | ") .. '"' end
    return tostring(v)
end

local function describeConditions(indent, label, s)
    for group in s:gmatch("%[([^%]]*)%]") do w(indent, label .. ": [" .. group .. "]") end
end

local KIND = {
    item = "item", toy = "toy", mount = "mount", ring = "nested ring", petspell = "pet action",
    uipanel = "UI panel", raidmark = "raid marker", worldmark = "world marker",
    ["opie.databroker.launcher"] = "data-broker launcher",
    extrabutton = "OPie built-in: extra action button",
    zoneability = "OPie built-in: zone abilities",
    ["opie.autoquest"] = "OPie built-in: auto quest item",
    ["opie.ext"] = "OPie built-in: extension",
}
local SHOWN_FIELDS = { label = 1, icon = 1, c = 1, show = 1, embed = 1, id = 1, _u = 1 }

local byName = {}
for _, ring in ipairs(plan.rings) do byName[ring.name] = ring end

local shown, reached = {}, {}

local describeRing
local function describeEntry(indent, i, e)
    local kind, what
    if type(e.id) == "number" then
        kind, what = "spell", tostring(e.id)
    elseif type(e.id) == "string" then
        kind = "macro"
    else
        kind = KIND[e[1]] or ("unknown action type " .. tostring(e[1]))
        local rest = {}
        for j = 2, #e do rest[#rest + 1] = inline(e[j]) end
        what = table.concat(rest, " ")
    end
    local head = i .. ". " .. kind
    if what then head = head .. " " .. what end
    if e.label then head = head .. ' label "' .. e.label .. '"' end
    w(indent, head)
    local d = indent .. "    "
    if kind == "macro" then
        local n = 0
        for line in (e.id:gsub("\r?\n$", "") .. "\n"):gmatch("(.-)\r?\n") do
            n = n + 1
            w(d, "macro line " .. n .. ": " .. line)
            describeConditions(d, "  condition in line " .. n, line)
            for list in line:gmatch("{{(%w+:[^}]*)}}") do
                local k, ids = list:match("^(%w+):(.*)$")
                if ids:find("/", 1, true) then
                    w(d, "  alternatives in line " .. n .. ": {{" .. list .. "}} (" .. k .. " IDs, in this order)")
                end
            end
        end
    end
    if e.show ~= nil then
        w(d, "show: " .. inline(e.show))
        if type(e.show) == "string" then describeConditions(d, "  condition", e.show) end
    end
    if e.embed ~= nil then
        w(d, "embed: " .. tostring(e.embed) .. (e[1] == "ring" and (e.embed
            and " (nested ring's entries are merged into this ring's circle)"
            or " (opens as a sub-ring)") or ""))
    end
    if e.icon ~= nil then w(d, "icon: " .. tostring(e.icon)) end
    if e.c ~= nil then w(d, "colour: " .. tostring(e.c)) end
    for _, k in ipairs(sortedKeys(e)) do
        if type(k) == "string" and not SHOWN_FIELDS[k] then
            w(d, "other field " .. k .. ": " .. inline(e[k]))
        end
    end
    if e[1] == "ring" then describeRing(d, e[2]) end
end

function describeRing(indent, name)
    local ring = byName[name]
    if not ring then
        w(indent, "ring " .. name .. ": OPie's own ring, not in this data")
        return
    end
    local title = ring.desc.name ~= name and (' "' .. ring.desc.name .. '"') or ""
    if shown[name] then
        w(indent, "ring " .. name .. title .. ": see above")
        return
    end
    shown[name], reached[name] = true, true
    w(indent, "ring " .. name .. title .. ", " .. #ring.desc .. " entries")
    local d = indent .. "    "
    if ring.desc.hotkey then w(d, "hotkey: " .. inline(ring.desc.hotkey)) end
    if ring.desc.limit then w(d, "limit: only for " .. inline(ring.desc.limit)) end
    for i, e in ipairs(ring.desc) do describeEntry(d, i, e) end
end

---------------------------------------------------------------- output
local names = {}
for a in pairs(addons) do names[#names + 1] = a end
table.sort(names)
w("", "Rings data: " .. dataPath)
w("", "client " .. client .. ", loaded addons: " .. (#names > 0 and table.concat(names, ", ") or "(none)"))
w("", "")
w("", "TREE")
local bound = 0
for _, ring in ipairs(plan.rings) do
    if ring.desc.hotkey then
        bound = bound + 1
        w("", "")
        w("", "[root] " .. ring.desc.hotkey .. " opens:")
        describeRing("  ", ring.name)
    end
end
if bound == 0 then w("  ", "(no bound ring has entries left)") end

w("", "")
w("", "LEFT OUT by the addon's own rules (addon, client)")
if #plan.leftOut == 0 then w("  ", "(nothing)") end
for _, l in ipairs(plan.leftOut) do
    w("  ", string.format("%s #%d %s: %s", l.ring, l.index, l.entry, l.why))
end

local entries = 0
for _, ring in ipairs(plan.rings) do entries = entries + #ring.desc end
w("", "")
w("", "SUMMARY")
w("", "rings: " .. #plan.rings .. ", entries: " .. entries .. ", left out: " .. #plan.leftOut)

io.write(table.concat(out, "\n"), "\n")
