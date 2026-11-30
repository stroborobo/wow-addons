-- Rule 1 of "Working with Bo" (README.md): Bo holds the gamepad, so nothing
-- he is to trigger may need a typed slash command. Fails when
--   - an addon under src/ registers a slash command (SLASH_<NAME>1 = "/x")
--     that REACH below does not list, or
--   - a REACH entry claims a way in (menu text, ring entry, window or
--     settings text, key binding) that no longer exists in the source.
-- Known gaps (reached by nothing) pass but are printed, with the entry
-- Bo may want. Delete the `gap` line when the entry exists.
-- Usage: lua tools/test-slash-commands.lua   (exit 1 on a failure)
--
-- Every REACH row is { sub, how... } for one form of the command:
--   menu = "TEXT"       a `text = "TEXT"` entry of BoStuffMenu in src/
--                       (shown in the Bo's stuff menu and its ring)
--   ring = "ID"         an entry `id = "ID"` in src/Bo_Rings/Data.lua
--   file = "PATH", has = "TEXT"   a window button or setting: TEXT is in
--                       PATH (a plain substring)
--   binding = "NAME"    a key binding NAME in a Bindings.xml (reached once
--                       Bo puts it on a gamepad button)
--   exempt = "WHY"      needs no way in
--   gap = "SUGGESTION"  known gap: nothing reaches it today
local REACH = {
    BOMAGPIE = { { "/magpie [filter]", gap = "menu entry \"Magpie: top sources\" that prints the top sources (no filter)" } },
    BORINGS = {
        { "/rings left", menu = "Rings: what is left out" },
        { "/rings menu N", exempt = "runs the N-th Bo's stuff entry; the ring \"Rings: Bo's stuff\" is built from macros that call it" },
        { "/rings", gap = "menu entry \"Rings: set again\" (re-hands the rings to OPie)" },
    },
    BOZAP = {
        { "/zap", ring = "/zap" },
        { "/zap forget N", file = "src/Bo_Zap/Window.lua", has = "ns.forgetDisenchant" },
        { "/zap list", file = "src/Bo_Zap/Window.lua", has = "ns.disenchantRows" },
        { "/zap clear", gap = "a \"Clear list\" button in the Zap window, or a menu entry \"Zap: clear list\"" },
    },
    BOPROBE = {
        { "/probe facts on|off", menu = "Probe: facts listener on/off" },
        { "/probe, /probe NAME", gap = "list the on-demand probes with ns.menu in Probes.lua (entries \"Probe: ...\"), as the README says" },
    },
    BOQUARTERMASTER = {
        { "/qm, /quartermaster", gap = "menu entry \"Quartermaster: update macros\" for the rare case macros were not written at login" },
    },
    BONEARBY = {
        { "/nearby unlock|lock", file = "src/Bo_Nearby/Nearby.lua", has = "\"Unlock bar\"" },
        { "/nearby", exempt = "prints the two sub-commands, nothing else" },
    },
    BOFLUFFY = {
        { "/fluffy pet", ring = "/fluffy pet" },
        { "/fluffy", exempt = "prints the remembered pet, status only" },
    },
    BORALLY = {
        { "/rally", binding = "BORALLY_TOGGLE" },
    },
}

local root = (arg[0]:match("^(.*)/tools/[^/]*$")) or "."

local function sh(cmd)
    local p = assert(io.popen("cd '" .. root .. "' && " .. cmd))
    local out = p:read("*a")
    p:close()
    return out
end

local function read(path)
    local f = io.open(root .. "/" .. path)
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local files = {}
for path in sh("git ls-files -z src"):gmatch("([^%z]+)") do files[#files + 1] = path end

local lua, xml = {}, {}
for _, path in ipairs(files) do
    if path:match("%.lua$") then lua[path] = read(path)
    elseif path:match("Bindings%.xml$") then xml[path] = read(path) end
end

local function anywhere(set, needle)
    for _, text in pairs(set) do
        if text:find(needle, 1, true) then return true end
    end
    return false
end

-- the slash commands the source registers: list name -> { "/a", "/b" }
local registered = {}
for _, text in pairs(lua) do
    for name, command in text:gmatch('SLASH_(%u+)%d+%s*=%s*"(/[^"]*)"') do
        registered[name] = registered[name] or {}
        table.insert(registered[name], command)
    end
end

local failures, gaps = {}, {}
local function fail(msg) failures[#failures + 1] = msg end

local names = {}
for name in pairs(registered) do names[#names + 1] = name end
table.sort(names)
for _, name in ipairs(names) do
    local rows = REACH[name]
    local label = table.concat(registered[name], ", ")
    if not rows then
        fail(label .. " (SlashCmdList." .. name .. ") has no REACH row: add a menu or ring entry, or name why not")
    else
        for _, row in ipairs(rows) do
            local sub = row[1]
            if row.menu then
                if not anywhere(lua, 'text = "' .. row.menu .. '"') then
                    fail(sub .. ": menu text \"" .. row.menu .. "\" is in no BoStuffMenu entry any more")
                end
            elseif row.ring then
                if not (lua["src/Bo_Rings/Data.lua"] or ""):find('id = "' .. row.ring .. '"', 1, true) then
                    fail(sub .. ": ring entry \"" .. row.ring .. "\" is not in src/Bo_Rings/Data.lua any more")
                end
            elseif row.file then
                local text = read(row.file)
                if not text then
                    fail(sub .. ": " .. row.file .. " does not exist")
                elseif not text:find(row.has, 1, true) then
                    fail(sub .. ": " .. row.file .. " no longer has " .. row.has)
                end
            elseif row.binding then
                if not anywhere(xml, 'name="' .. row.binding .. '"') then
                    fail(sub .. ": key binding " .. row.binding .. " is in no Bindings.xml any more")
                end
            elseif row.exempt then
                -- nothing to look up
            elseif row.gap then
                gaps[#gaps + 1] = sub .. ": " .. row.gap
            else
                fail(sub .. ": REACH row names no way in (menu, ring, file, binding, exempt or gap)")
            end
        end
    end
end

-- a REACH list for a command the source no longer registers is stale
for name in pairs(REACH) do
    if not registered[name] then
        fail("REACH has SlashCmdList." .. name .. ", but no addon registers it any more")
    end
end

assert(#names >= 8, "found only " .. #names .. " slash commands: the scanner is broken")

if #gaps > 0 then
    print("not reachable from the gamepad (known gaps):")
    for _, g in ipairs(gaps) do print("  " .. g) end
end
if #failures > 0 then
    io.stderr:write("slash commands (README.md, Working with Bo, rule 1):\n")
    for _, f in ipairs(failures) do io.stderr:write("  " .. f .. "\n") end
    os.exit(1)
end
print("slash commands: " .. #names .. " registered, all listed")
