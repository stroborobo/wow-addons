-- Checks rings-describe.lua on made-up data files: the tree, the addon and
-- client rules, a ring OPie has itself, the real data, and the exit codes for
-- broken data (a duplicate token, a nested ring that does not exist, a cycle)
-- and bad usage.
-- Usage: lua tools/test-rings-describe.lua   (exit 1 on a failure)

local function write(text)
    local name = os.tmpname()
    local f = assert(io.open(name, "w"))
    f:write(text)
    f:close()
    return name
end

local here = arg[0]:match("^(.*)/") or "."
local function quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local tool = quote(here .. "/rings-describe.lua")

-- run the tool; returns stdout, stderr, exit code
local function run(args)
    local errFile = os.tmpname()
    local p = assert(io.popen("lua " .. tool .. " " .. args .. " 2>" .. quote(errFile) .. "; echo \"exit:$?\""))
    local text = p:read("*a")
    p:close()
    local f = assert(io.open(errFile))
    local err = f:read("*a")
    f:close()
    os.remove(errFile)
    local code = tonumber(text:match("exit:(%d+)%s*$"))
    return (text:gsub("exit:%d+%s*$", "")), err, code
end

local failures = 0
local function check(trap, ok, detail)
    if not ok then
        failures = failures + 1
        io.stderr:write("FAIL " .. trap .. (detail and ("\n  " .. detail) or "") .. "\n")
    end
end
local function has(text, trap, needle)
    check(trap, text:find(needle, 1, true), "expected: " .. needle)
end
local function hasNot(text, trap, needle)
    check(trap, not text:find(needle, 1, true), "unexpected: " .. needle)
end

local function dataFile(rings)
    return write("local _, ns = ...\nns.data = { rings = {\n" .. rings .. "\n} }\n")
end

local good = dataFile([[
{ key = "Main", name = "Main ring", hotkey = "CTRL-SHIFT-PADLSHOULDER",
  { "ring", "Sub", embed = false },
  { "ring", "RaidSymbols", opie = true },
  { id = "/cast {{spell:111/222}}", show = "[known:111]", icon = 5, c = "ff0000" },
  { id = 6603 },
  { "opie.databroker.launcher", "Thing", addon = "Thing" },
  { id = "/wave", label = "Wave", client = { "retail" } },
},
{ key = "Sub", name = "Sub ring",
  { id = "/dance", label = "Dance", show = "[race:worgen][alliance]" },
  { "item", 6948 },
},
]])

local text, err, code = run("--data " .. quote(good) .. " --all-addons")
check("valid data exits 0", code == 0, "exit " .. tostring(code) .. " " .. err)
has(text, "a bound ring with its binding", '[root] CTRL-SHIFT-PADLSHOULDER opens:')
has(text, "a ring by its OPie name and title", 'ring BoRingsMain "Main ring", 5 entries')
has(text, "a sub-ring nested", 'nested ring "BoRingsSub"')
has(text, "embed false explained", "embed: false (opens as a sub-ring)")
has(text, "OPie's own ring named as such", "ring RaidSymbols: OPie's own ring, not in this data")
has(text, "macro line", "macro line 1: /cast {{spell:111/222}}")
has(text, "alternatives listed", "alternatives in line 1: {{spell:111/222}}")
has(text, "show condition", 'show: "[known:111]"')
has(text, "the condition split into groups", "condition: [known:111]")
has(text, "colour", "colour: ff0000")
has(text, "plain spell", "spell 6603")
has(text, "item", "item 6948")
has(text, "data-broker launcher", 'data-broker launcher "Thing"')
has(text, "a race condition", "condition: [race:worgen]")
has(text, "the client rule drops the entry", "Main #6 macro /wave \"Wave\"")
has(text, "and says why", "client forever is not one of retail")
hasNot(text, "the dropped entry is not in the tree", "macro line 1: /wave")
has(text, "all addons loaded: the addon entry stays", "data-broker launcher")
has(text, "counts", "rings: 2, entries: 7, left out: 1")
hasNot(text, "tokens are not printed", "sliceToken")

local text2 = run("--data " .. quote(good))
has(text2, "without the addon the entry is left out", "Main #5 opie.databroker.launcher Thing: addon Thing is not loaded")
hasNot(text2, "and not in the tree", 'data-broker launcher "Thing"')
local text3 = run("--data " .. quote(good) .. " --addon Thing")
has(text3, "--addon counts as loaded", 'data-broker launcher "Thing"')
local text4 = run("--data " .. quote(good) .. " --client retail --addon Thing")
has(text4, "another client keeps its own entries", 'macro label "Wave"')

-- the real data renders
local real, rerr, rcode = run("--all-addons")
check("the real data exits 0", rcode == 0, "exit " .. tostring(rcode) .. " " .. rerr)
local withMenu = run("--all-addons --menu " .. quote("Probe: one") .. " --menu " .. quote("Probe: two"))
has(withMenu, "--menu fills the menu ring", 'ring BoRingsBoStuff "Rings: Bo\'s stuff", 2 entries')
has(withMenu, "with a macro per text", "macro line 1: /rings menu 2")
has(real, "the real data has one tree per bound ring", "[root] CTRL-SHIFT-PADLSHOULDER opens:")
has(real, "and one for the class ring", "[root] CTRL-SHIFT-PADRSHOULDER opens:")
has(real, "the class ring's rings carry their limit", 'limit: only for "WARLOCK"')
has(real, "the real data has its root", 'ring BoRingsRoot "Rings: Root", 7 entries')
has(real, "a texture path icon is printed as written", 'icon: Interface\\Icons\\Trade_Tailoring')
has(real, "and Target Markers in it", "ring RaidSymbols: OPie's own ring")

-- broken data
local function broken(trap, rings, needle)
    local f = dataFile(rings)
    local out, e, c = run("--data " .. quote(f))
    os.remove(f)
    check(trap .. ": exits 1", c == 1, "exit " .. tostring(c))
    check(trap .. ": no partial output", not out:match("%S"))
    has(e, trap .. ": says what is wrong", needle)
end
broken("a missing nested ring", '{ key = "Main", name = "M", hotkey = "X", { "ring", "Nope" } },',
    "ring Main, entry 1: nests ring Nope, which does not exist")
broken("a cycle", '{ key = "Main", name = "M", hotkey = "X", { "ring", "Sub" } }, { key = "Sub", name = "S", { "ring", "Main" } },',
    "cycle: Main -> Sub -> Main")
broken("a duplicate token", '{ key = "Main", name = "M", hotkey = "X", { id = "/a" }, { id = "/a", label = "B" } },',
    "both get the token")
broken("a duplicate ring key", '{ key = "Main", name = "M", hotkey = "X", { id = "/a" } }, { key = "Main", name = "N", { id = "/b" } },',
    "ring Main: the key is used twice")

local notLua = write("this is not lua (\n")
local _, e2, c2 = run("--data " .. quote(notLua))
os.remove(notLua)
check("data that is not Lua exits 1", c2 == 1, "exit " .. tostring(c2))
has(e2, "and says so", "cannot load")
local _, _, c3 = run("--data /nonexistent/Data.lua")
check("a missing data file exits 1", c3 == 1, "exit " .. tostring(c3))

-- usage
local _, _, c4 = run("--bogus")
check("an unknown option exits 2", c4 == 2, "exit " .. tostring(c4))
local _, _, c5 = run("--client")
check("an option without its value exits 2", c5 == 2, "exit " .. tostring(c5))

os.remove(good)
if failures > 0 then os.exit(1) end
print("ok")
