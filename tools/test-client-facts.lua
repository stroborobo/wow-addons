-- tools/client-facts.lua: answers in a SavedVariables file become the list,
-- a second run reports what changed (old -> new), an unreadable file exits
-- non-zero and writes nothing, and no WTF path reaches the list.
-- Usage: direnv exec . lua tools/test-client-facts.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local dir = os.tmpname()
os.remove(dir)
os.execute('mkdir "' .. dir .. '"')
local saved, out, log = dir .. "/Bo_Probe.lua", dir .. "/client-facts.md", dir .. "/log"

local function write(path, text)
    local f = assert(io.open(path, "w"))
    f:write(text)
    f:close()
end
local function read(path)
    local f = io.open(path)
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end
-- Runs the tool; returns its exit code and everything it printed.
local function run(savedPath)
    local code = os.execute(string.format('lua tools/client-facts.lua --saved "%s" --out "%s" >"%s" 2>&1', savedPath, out, log))
    return code, read(log)
end

local function db(freelook, press)
    return string.format([[
BoProbeDB = {
  facts = {
    ["freelook-api"] = { time = 1764500000, build = "1.2.3 (456) 16001", blocked = {},
      answer = { SetGamePadFreeLook = true, freelookNow = "%s" } },
    ["gamepad-press-seen"] = {
      ["out-of-combat"] = { time = 1764500100, build = "1.2.3 (456) 16001", blocked = {}, answer = { button = "%s" } },
    },
    ["secure-button-in-combat"] = { time = 1764500200, build = "1.2.3 (456) 16001",
      blocked = { "ADDON_ACTION_BLOCKED Bo_Probe Show()" }, error = "boom in Interface/WTF/Account/SECRET/x.lua" },
    ["own-frame-in-combat"] = { time = 1764500300, build = "1.2.3 (456) 16001", blocked = {},
      answer = { inCombat = "false", ["Show.lockdown"] = "false", Show = "ok" } },
  },
}]], freelook, press)
end

write(saved, db("false", "PAD1"))
local code, printed = run(saved)
local list = read(out) or ""
check("first run exits 0", code, 0)
check("first run reports new answers", printed:find("new: freelook%-api: SetGamePadFreeLook=true; freelookNow=false") ~= nil, true)
check("press answer per situation", list:find("- Answer (out-of-combat): `button=PAD1`", 1, true) ~= nil, true)
check("question is listed", list:find("Does the client have icon file 4644002", 1, true) ~= nil, true)
check("date and build", list:find("- Measured: 2025-11-30, client 1.2.3 (456) 16001", 1, true) ~= nil, true)
check("blocked events are listed", list:find("`ADDON_ACTION_BLOCKED Bo_Probe Show()`", 1, true) ~= nil, true)
check("an error answer is listed", list:find("ERROR: boom", 1, true) ~= nil, true)
check("no WTF path in the list", list:find("WTF") == nil and list:find("SECRET") == nil, true)
local heading = list:find("## icon-file-4644002", 1, true)
check("unmeasured fact is listed with its stage", heading ~= nil and
    list:find("- Stage: login\n- Source: not measured yet", heading, true) ~= nil, true)
local own = list:find("## own-frame-in-combat", 1, true)
check("a combat record with lockdown false is not an answer", own ~= nil and
    list:find("- Source: not measured in combat", own, true) ~= nil, true)
check("its flags are not printed as an answer", list:find("Show.lockdown=false", 1, true), nil)
check("and the comparison does not report it", printed:find("own%-frame") == nil, true)
check("source is measured", list:find("- Source: measured", 1, true) ~= nil, true)

code, printed = run(saved)
check("same data: nothing changed", printed, "nothing changed\n")

write(saved, db("true", "PAD1"))
code, printed = run(saved)
check("changed answer reports old -> new", printed:find("changed: freelook%-api: SetGamePadFreeLook=true; freelookNow=false %-> SetGamePadFreeLook=true; freelookNow=true") ~= nil, true)
check("unchanged answers are not reported", printed:find("gamepad%-press") == nil, true)

local before = read(out)
write(saved, "BoProbeDB = {{{ not lua")
code, printed = run(saved)
check("unreadable file exits non-zero", code ~= 0, true)
check("unreadable file writes nothing", read(out), before)
code = run(dir .. "/missing.lua")
check("missing file exits non-zero", code ~= 0, true)
check("missing file writes nothing", read(out), before)

os.execute('rm -rf "' .. dir .. '"')
finish()
