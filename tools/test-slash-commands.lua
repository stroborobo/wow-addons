-- Rule 2 of "Working with Bo" (README.md): a slash command needs a reason,
-- either Window or User, nothing else. Fails when
--   (a) an addon under src/ registers a slash command (SLASH_<NAME>1 =
--       "/x") that WINDOWS, USERS and PENDING below do not name,
--   (b) a window (a frame made with BoCore.panel) has no row in WINDOWS, or
--       its row lacks a slash command or a key binding, or
--   (c) a row points at something that is gone: a slash command nobody
--       registers, a binding missing from Bindings.xml or without its
--       BINDING_NAME_ global, a ring entry or generated entry that is not in
--       the source, or
--   (d) a chat line (print) names a slash command no addon registers.
-- The one allowed special row is PENDING: a command whose fate is undecided,
-- printed on every run.
-- Usage: lua tools/test-slash-commands.lua   (exit 1 on a failure)
--
-- TODO(test): the forms of a command (its arguments) are named by hand in
-- USERS; a new argument added to a window command or to a listed command is
-- not seen. Revisit if forms start to multiply; the upgrade path is to read
-- the handler's branches.

-- Window: a BoCore.panel frame name -> its toggle as slash command and as
-- key binding (rings call the slash command).
local WINDOWS = {
    BoZapFrame = { slash = "/zap", binding = "BOZAP_TOGGLE" },
    BoRallyFrame = { slash = "/rally", binding = "BORALLY_TOGGLE" },
}

-- User: a form of a command that a ring entry or menu entry calls.
--   ring = "ID"            an entry `id = "ID"` in src/Bo_Rings/Data.lua
--   file = PATH, has = TEXT   an entry made in code: TEXT is in PATH
local USERS = {
    { form = "/fluffy pet", ring = "/fluffy pet" },
    { form = "/rings menu N", file = "src/Bo_Rings/Rings.lua", has = 'id = "/rings menu "' },
}

-- Pending decision: command -> why it is still here.
local PENDING = {
    ["/probe"] = "Bo and the concept session decide which on-demand probes stay",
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

local lua, bindingFiles = {}, {}
for path in sh("git ls-files -z src"):gmatch("([^%z]+)") do
    if path:match("%.lua$") then lua[path] = read(path)
    elseif path:match("Bindings%.xml$") then bindingFiles[path] = read(path) end
end

local function anywhere(set, needle)
    for _, text in pairs(set) do
        if text:find(needle, 1, true) then return true end
    end
    return false
end

-- registered slash commands: "/x" -> true; windows: frame name -> true
local registered, windows = {}, {}
for path, text in pairs(lua) do
    for command in text:gmatch('SLASH_%u+%d+%s*=%s*"(/[^"]*)"') do registered[command] = true end
    if path ~= "src/Bo_Core/Panel.lua" then
        for name in text:gmatch('BoCore%.panel%(%{%s*name%s*=%s*"([%w_]+)"') do windows[name] = true end
    end
end

local failures = {}
local function fail(msg) failures[#failures + 1] = msg end

-- the commands the rows name, and what the reason is
local reasons = {}
local function claim(command, reason)
    if not registered[command] then
        fail(reason .. ": " .. command .. " is registered by no addon any more")
    end
    reasons[command] = true
end

local windowNames = {}
for name in pairs(windows) do windowNames[#windowNames + 1] = name end
table.sort(windowNames)
for _, name in ipairs(windowNames) do
    local row = WINDOWS[name]
    if not row then
        fail("window " .. name .. " (BoCore.panel) has no WINDOWS row: it needs a slash toggle and a key binding")
    else
        if not row.slash then fail("window " .. name .. " has no slash command") end
        if not row.binding then fail("window " .. name .. " has no key binding") end
    end
end
for name, row in pairs(WINDOWS) do
    if not windows[name] then
        fail("WINDOWS row " .. name .. ": no BoCore.panel window of that name in src/")
    end
    if row.slash then claim(row.slash, "window " .. name) end
    if row.binding then
        if not anywhere(bindingFiles, 'name="' .. row.binding .. '"') then
            fail("window " .. name .. ": key binding " .. row.binding .. " is in no Bindings.xml")
        end
        if not anywhere(lua, "BINDING_NAME_" .. row.binding .. " =") then
            fail("window " .. name .. ": BINDING_NAME_" .. row.binding .. " is not set")
        end
    end
end

for _, row in ipairs(USERS) do
    claim(row.form:match("^(/%S+)"), "user of " .. row.form)
    if row.ring then
        if not (lua["src/Bo_Rings/Data.lua"] or ""):find('id = "' .. row.ring .. '"', 1, true) then
            fail(row.form .. ": ring entry \"" .. row.ring .. "\" is not in src/Bo_Rings/Data.lua")
        end
    elseif row.file then
        local text = read(row.file)
        if not (text and text:find(row.has, 1, true)) then
            fail(row.form .. ": " .. row.file .. " no longer has " .. row.has)
        end
    else
        fail(row.form .. ": a USERS row needs a ring or a file")
    end
end

for command in pairs(PENDING) do claim(command, "pending") end

local commands = {}
for command in pairs(registered) do commands[#commands + 1] = command end
table.sort(commands)
for _, command in ipairs(commands) do
    if not reasons[command] then
        fail(command .. " is registered and is neither a window toggle, nor called by a ring or menu entry, nor pending: delete it")
    end
end

-- A chat line that names a slash command Bo would have to type (rule 1: Bo
-- is given the entry's name). Only the commands we register may appear.
-- TODO(test): reads single-line print( ... ) calls; a call split over lines
-- is not seen. Revisit if chat lines start to be built across lines.
for path, text in pairs(lua) do
    local n = 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        n = n + 1
        if line:find("print%(") and not line:match("^%s*%-%-") then
            for literal in line:gmatch('"([^"]*)"') do
                for word in literal:gmatch("[%s(;:]/(%a+)") do
                    if not registered["/" .. word] then
                        fail(path .. ":" .. n .. ": chat line names /" .. word .. ", which no addon registers: name the menu entry instead")
                    end
                end
            end
        end
    end
end

assert(#commands >= 4 and #windowNames >= 2, "scanner found " .. #commands .. " commands and "
    .. #windowNames .. " windows: it is broken")

for command, why in pairs(PENDING) do print("pending decision: " .. command .. ": " .. why) end
if #failures > 0 then
    io.stderr:write("slash commands (README.md, Working with Bo, rule 2):\n")
    for _, f in ipairs(failures) do io.stderr:write("  " .. f .. "\n") end
    os.exit(1)
end
print("slash commands: " .. #commands .. " registered, each with a reason")
