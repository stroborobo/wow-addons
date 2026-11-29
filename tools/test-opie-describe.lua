-- Checks opie-describe.lua on a made-up OPie.lua: nesting, a repeated ring,
-- a cycle, a macro with a modifier condition, a class-limited ring, an
-- unknown field, and the exit codes for unusable input.
-- Usage: lua tools/test-opie-describe.lua   (exit 1 on a failure)

local function write(text)
    local name = os.tmpname()
    local f = assert(io.open(name, "w"))
    f:write(text)
    f:close()
    return name
end

local fixture = write([[
OPie_SavedData = {
  _OPieVersion = "9.9.9 (1)", _GameVersion = "1.2.3",
  ProfileStorage = { default = { Bindings = { Main = "CTRL-SHIFT-PADLSHOULDER", Gone = false },
    RingScale = 1.5 } },
  PersistentStorage = { RingKeeper = {
    OPieFlagStore = { StoreVersion = 3 },
    Main = { name = "Main", save = true,
      { "ring", "Sub", sliceToken = "a1" },
      { "ring", "Sub", sliceToken = "a2", embed = false },
      { "ring", "Loop", sliceToken = "a3" },
      { "ring", "Missing", sliceToken = "a4" },
      { id = "/cast [mod] {{spell:111}}; {{spell:222/333}}\n/use item:5", label = "Macro", sliceToken = "a5" },
      { id = 12345, show = "[nomod:shift]", sliceToken = "a6", mystery = "x" },
      { "toy", 42, sliceToken = "a7" },
      { "opie.databroker.launcher", "Launcher", sliceToken = "a8" },
      { "weirdtype", 7, sliceToken = "a9" },
    },
    Sub = { name = "Sub Ring", limit = "WARLOCK", hotkey = "BUTTON4", futureKey = { 1, 2 },
      { id = 6, sliceToken = "b1", fastClick = true, rotationMode = "cycle" },
    },
    Loop = { name = "Loop", { "ring", "Loop", sliceToken = "c1" } },
    Bundled = { name = "Bundled", v = 3, vm = 2, { id = 7, sliceToken = "d1", vm = 2 } },
  } },
}
]])

local here = arg[0]:match("^(.*)/") or "."
local function quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local tool = quote(here .. "/opie-describe.lua")

-- run the tool; returns stdout, exit code
local function run(args)
    local p = assert(io.popen("lua " .. tool .. " " .. args .. " 2>/dev/null; echo \"exit:$?\""))
    local text = p:read("*a")
    p:close()
    local code = tonumber(text:match("exit:(%d+)%s*$"))
    return (text:gsub("exit:%d+%s*$", "")), code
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

local text, code = run(quote(fixture))
check("valid input exits 0", code == 0, "exit " .. tostring(code))
if not text:match("%S") then
    io.stderr:write("FAIL opie-describe printed nothing\n")
    os.exit(1)
end

has(text, "binding shown with its profile", "profile default: CTRL-SHIFT-PADLSHOULDER -> ring Main")
has(text, "false binding is explicit unbinding", "ring Gone is explicitly unbound")
has(text, "nested ring expanded with its title", 'ring Sub "Sub Ring", 1 entries')
has(text, "a repeated ring says see above", "ring Sub \"Sub Ring\": see above")
has(text, "a cycle does not loop", "ring Loop: cycle")
has(text, "missing nested ring is reported", "ring Missing: not in SavedVariables")
has(text, "embed false is explained", "embed: false (opens as a sub-ring)")
has(text, "macro text printed per line", "macro line 2: /use item:5")
has(text, "modifier condition in macro is flagged",
    "condition in line 1: [mod]   <-- MODIFIER/BUTTON")
has(text, "spell alternatives listed in order", "alternatives in line 1: {{spell:222/333}}")
has(text, "show condition printed and flagged", "show: \"[nomod:shift]\"")
has(text, "class limit stated", 'limit: only for "WARLOCK"')
has(text, "ring default hotkey explained", "used only if the profile has no binding")
has(text, "unknown slice field is kept", 'other field mystery: "x"')
has(text, "unknown ring field is kept", "other field futureKey: {1, 2}")
has(text, "unknown action type named", "unknown action type weirdtype")
has(text, "data-broker launcher named", 'data-broker launcher "Launcher"')
has(text, "fastClick and rotationMode printed", "fastClick: true")
has(text, "rotationMode printed", "rotationMode: cycle")
has(text, "unreached section lists bundled ring", "[OPie bundled ring v=3]")
has(text, "bundled ring after the NOT REACHED heading",
    "NOT REACHED (rings no binding reaches, directly or nested)\n\n  ring Bundled")
has(text, "profile settings kept verbatim", "profile default RingScale = 1.5")
has(text, "counts", "rings: 4, entries: 12, deepest nesting: 1")
hasNot(text, "flag store is no ring", "ring OPieFlagStore")

-- names file: IDs get names, the kind prefix tells a toy from a spell
local names = write("spell:6\tTest Spell\nspell:111\tMod Spell\n42\tTest Toy\n")
local named = run(quote(fixture) .. " --names " .. quote(names))
os.remove(names)
os.remove(fixture)
has(named, "spell id gets its name", "spell 6 (Test Spell)")
has(named, "toy id gets its name", "toy 42 (Test Toy)")
has(named, "macro spell id gets its name", "spell 111 = Mod Spell")

-- invalid input
local _, c1 = run("/nonexistent/OPie.lua")
check("missing file exits 1", c1 == 1, "exit " .. tostring(c1))
local empty = write("Other = {}\n")
local o2, c2 = run(quote(empty))
os.remove(empty)
check("no OPie_SavedData exits 1", c2 == 1, "exit " .. tostring(c2))
check("no partial output on error", not o2:match("%S"))
local noRK = write("OPie_SavedData = { PersistentStorage = {} }\n")
local _, c3 = run(quote(noRK))
os.remove(noRK)
check("no RingKeeper exits 1", c3 == 1, "exit " .. tostring(c3))
local _, c4 = run("")
check("no argument exits 2", c4 == 2, "exit " .. tostring(c4))

if failures > 0 then os.exit(1) end
