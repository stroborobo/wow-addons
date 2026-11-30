-- Turns what Bo_Probe measured in the game (BoProbeDB.facts, see
-- src/Bo_Probe/Facts.lua) into data/client-facts.md, the list agents look
-- up before they claim something about the client. The client writes the
-- SavedVariables only on /reload or logout.
-- Usage: lua tools/client-facts.lua [--saved FILE] [--out FILE]
--   --saved FILE  read this SavedVariables file instead of the Forever
--                 client's (WOW_DIR, default /Applications/World of Warcraft)
--   --out FILE    write here instead of data/client-facts.md
-- Prints which answers are new or changed since the last write. Exit 0 when
-- the SavedVariables were read (and the list written), 1 when they cannot be
-- read (nothing is written), 2 on bad usage. The list holds no character,
-- realm or account names and no WTF paths: the repo is public.
local root = (arg[0]:match("^(.*)/[^/]*$") or ".") .. "/.."
local savedPath, outPath
do
    local i = 1
    while arg[i] do
        if arg[i] == "--saved" and arg[i + 1] then
            savedPath, i = arg[i + 1], i + 2
        elseif arg[i] == "--out" and arg[i + 1] then
            outPath, i = arg[i + 1], i + 2
        else
            io.stderr:write("usage: lua tools/client-facts.lua [--saved FILE] [--out FILE]\n")
            os.exit(2)
        end
    end
end
outPath = outPath or (root .. "/data/client-facts.md")

local function fail(text)
    io.stderr:write(text .. "\n")
    os.exit(1)
end

-- The facts that exist: ClientFacts.lua only registers, it calls no game API.
local defs = {}
do
    local chunk, err = loadfile(root .. "/src/Bo_Probe/ClientFacts.lua")
    if not chunk then fail("cannot load ClientFacts.lua: " .. tostring(err)) end
    chunk("Bo_Probe", { fact = function(id, stage, question)
        defs[#defs + 1] = { id = id, stage = stage, question = question }
    end })
end

-- Reading ----------------------------------------------------------------------

local function load(path)
    local chunk, err = loadfile(path)
    if not chunk then return nil, err end
    local env = {}
    local ok, runErr = pcall(setfenv(chunk, env))
    if not ok then return nil, runErr end
    return env.BoProbeDB
end

local wow = os.getenv("WOW_DIR") or "/Applications/World of Warcraft"
local lookup = wow .. "/_forever_/WTF/Account/*/SavedVariables/Bo_Probe.lua"
local paths = {}
if savedPath then
    paths[1] = savedPath
else
    local accounts = io.popen('ls "' .. wow .. '/_forever_/WTF/Account" 2>/dev/null')
    for account in accounts:read("*a"):gmatch("[^\n]+") do
        local path = string.format("%s/_forever_/WTF/Account/%s/SavedVariables/Bo_Probe.lua", wow, account)
        local f = io.open(path)
        if f then
            f:close()
            paths[#paths + 1] = path
        end
    end
    accounts:close()
end
if #paths == 0 then
    fail("no Bo_Probe SavedVariables found (looked for " .. lookup .. "); is the addon enabled, and did you /reload?")
end

-- Per fact and situation ("" for facts without one) the newest record, over
-- all accounts of the client.
local newest = {}
local function take(id, situation, record)
    if type(record) ~= "table" then return end
    local k = id .. "/" .. situation
    local old = newest[k]
    if not old or (tonumber(record.time) or 0) >= (tonumber(old.time) or 0) then newest[k] = record end
end
for _, path in ipairs(paths) do
    local db, err = load(path)
    if type(db) ~= "table" then
        -- the account's path stays out of the message
        fail("cannot read a Bo_Probe SavedVariables file" .. (savedPath and (": " .. tostring(err)) or "") ..
            (db == nil and "" or " (no BoProbeDB table)"))
    end
    for id, entry in pairs(type(db.facts) == "table" and db.facts or {}) do
        if type(entry) == "table" and entry.time then
            take(id, "", entry)
        elseif type(entry) == "table" then
            for situation, record in pairs(entry) do take(id, tostring(situation), record) end
        end
    end
end

-- Rendering --------------------------------------------------------------------

-- No WTF path may reach the public list, whatever an error text holds.
local function scrub(text)
    text = text:gsub("[^%s`'\"]*WTF[^%s`'\"]*", "<path>"):gsub("[\r\n]+", " "):gsub("`", "'")
    return text
end

local function show(value)
    if type(value) ~= "table" then return tostring(value) end
    local parts = {}
    for k, v in pairs(value) do parts[#parts + 1] = tostring(k) .. "=" .. tostring(v) end
    table.sort(parts)
    return table.concat(parts, "; ")
end

local function answerText(record)
    if record.error ~= nil then return "ERROR: " .. scrub(tostring(record.error)) end
    return scrub(show(record.answer))
end

local function measured(record)
    return string.format("%s, client %s", os.date("!%Y-%m-%d", tonumber(record.time) or 0), scrub(tostring(record.build)))
end

local function blocked(record)
    local list = type(record.blocked) == "table" and record.blocked or {}
    if #list == 0 then return "none" end
    local out = {}
    for i, text in ipairs(list) do out[i] = "`" .. scrub(tostring(text)) .. "`" end
    return table.concat(out, ", ")
end

-- A combat fact whose record says the client was not in combat (a lockdown
-- or inCombat flag that is false) measured the out-of-combat case; older
-- versions of Facts.lua stored such records as answers. Same rule as
-- ns.answerOutOfCombat in src/Bo_Probe/Facts.lua, which now refuses them.
local function notInCombat(def, record)
    if def.stage ~= "combat" or type(record.answer) ~= "table" then return false end
    for k, v in pairs(record.answer) do
        if (k == "inCombat" or tostring(k):match("lockdown$")) and (v == false or v == "false") then return true end
    end
    return false
end

local answers = {} -- "id/situation" -> text, for the comparison with the old file
local lines = {
    "# Client facts (measured)",
    "",
    "Written by `tools/client-facts.lua` from what Bo_Probe measured in the game",
    "(`src/Bo_Probe/ClientFacts.lua`); do not edit by hand. Facts that are read or",
    "remembered, not measured, are in [client-facts-read.md](client-facts-read.md).",
    "Look here before claiming how the client behaves.",
}
for _, def in ipairs(defs) do
    lines[#lines + 1] = ""
    lines[#lines + 1] = "## " .. def.id
    lines[#lines + 1] = ""
    lines[#lines + 1] = def.question
    lines[#lines + 1] = ""
    lines[#lines + 1] = "- Stage: " .. def.stage
    local any = false
    for _, situation in ipairs(def.stage == "press" and { "out-of-combat", "in-combat" } or { "" }) do
        local record = newest[def.id .. "/" .. situation]
        if record and notInCombat(def, record) then
            any = true
            lines[#lines + 1] = "- Source: not measured in combat (the record says the lockdown was off; the next fight measures it)"
        elseif record then
            any = true
            local tag = situation == "" and "" or (" (" .. situation .. ")")
            local text = answerText(record)
            answers[def.id .. "/" .. situation] = text
            lines[#lines + 1] = "- Source: measured"
            lines[#lines + 1] = "- Answer" .. tag .. ": `" .. text .. "`"
            lines[#lines + 1] = "- Measured" .. tag .. ": " .. measured(record)
            lines[#lines + 1] = "- Blocked events" .. tag .. ": " .. blocked(record)
        end
    end
    if not any then lines[#lines + 1] = "- Source: not measured yet" end
end
local output = table.concat(lines, "\n") .. "\n"

-- Comparison with the last write ---------------------------------------------------

local old = {}
do
    local f = io.open(outPath)
    if f then
        local id
        for line in f:lines() do
            id = line:match("^## (.+)$") or id
            local tag, text = line:match("^%- Answer%s*%(?([%w%-]*)%)?: `(.*)`$")
            if id and text then old[id .. "/" .. tag] = text end
        end
        f:close()
    end
end
local report = {}
for _, def in ipairs(defs) do
    for _, situation in ipairs(def.stage == "press" and { "out-of-combat", "in-combat" } or { "" }) do
        local k = def.id .. "/" .. situation
        local label = def.id .. (situation == "" and "" or (" (" .. situation .. ")"))
        if answers[k] and old[k] == nil then
            report[#report + 1] = "new: " .. label .. ": " .. answers[k]
        elseif answers[k] and old[k] ~= answers[k] then
            report[#report + 1] = "changed: " .. label .. ": " .. old[k] .. " -> " .. answers[k]
        end
    end
end

-- Written whole or not at all.
local tmp = outPath .. ".tmp"
local f = io.open(tmp, "w")
if not f then fail("cannot write " .. outPath) end
f:write(output)
f:close()
if not os.rename(tmp, outPath) then
    os.remove(tmp)
    fail("cannot write " .. outPath)
end

if #report == 0 then
    print("nothing changed")
else
    for _, text in ipairs(report) do print(text) end
end
