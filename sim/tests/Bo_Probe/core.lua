-- Probe's core topic in wow-ui-sim: the watcher starts at login without an
-- error and records macro changes, duplicates and what the windows do in
-- combat. Macros are stubs; Core and its addons aren't loaded here, which
-- the topic must report rather than trip over.
-- Run: tools/sim.sh --test Bo_Probe

-- The topic is switched off once answered (WATCH.core in Probes.lua);
-- then these tests have nothing to watch. Switch it on to run them.
if not (BoProbeDB.results and BoProbeDB.results.watch and BoProbeDB.results.watch.core) then
    test("the core topic is off, so it records nothing", function()
        assertEquals(nil, BoProbeDB.results and BoProbeDB.results.watch and BoProbeDB.results.watch.core)
    end)
    return
end

local function lines() return BoProbeDB.results.watch.core.recent end
local function last() local l = lines() return l[#l] end
local function find(text)
    for _, line in ipairs(lines()) do
        if line:find(text, 1, true) then return line end
    end
end

local account, character = {}, {}
GetNumMacros = function() return #account, #character end
GetMacroInfo = function(index)
    local base = Constants.MacroConsts.MAX_ACCOUNT_MACROS
    local m = index > base and character[index - base] or account[index]
    if m then return m.name, m.icon, m.body end
end

test("the watcher started at login and says what loaded", function()
    for _, line in ipairs(BoProbeDB.runs[#BoProbeDB.runs].lines) do
        assertEquals(nil, line:match("watch: \"ERROR\".*"))
    end
    assertTrue(find("\"login\"") ~= nil)
    local loaded = find("\"loaded\"")
    assertTrue(loaded ~= nil and loaded:find("Bo_Core false", 1, true) ~= nil)
    assertTrue(loaded:find("ensureMacro", 1, true) ~= nil) -- Core isn't here: reported missing
    assertTrue(find("\"store\"  \"weapons\"") ~= nil)
end)

test("records a new macro, a changed one and a name twice", function()
    account[1] = { name = "A", icon = 1, body = "/a\n/b" }
    A_Admin.FireEvent("UPDATE_MACROS")
    assertTrue(last():find("new 1 A icon 1: /a | /b", 1, true) ~= nil)
    assertTrue(last():find("twice: none", 1, true) ~= nil)
    -- the login recorder may still add its own lines for the event
    local function macroLines()
        local n = 0
        for _, line in ipairs(lines()) do if line:find("\"macros\"", 1, true) then n = n + 1 end end
        return n
    end
    local count = macroLines()
    A_Admin.FireEvent("UPDATE_MACROS") -- nothing changed: no line
    assertEquals(count, macroLines())
    account[1] = { name = "A", icon = 1, body = "/c" }
    character[1] = { name = "A", icon = 2, body = "/mine" }
    A_Admin.FireEvent("UPDATE_MACROS")
    assertTrue(last():find("changed 1 A icon kept: /c", 1, true) ~= nil)
    assertTrue(last():find("twice: A x2", 1, true) ~= nil)
    character[1] = nil
    A_Admin.FireEvent("UPDATE_MACROS")
    assertTrue(last():find("gone " .. (Constants.MacroConsts.MAX_ACCOUNT_MACROS + 1) .. " A", 1, true) ~= nil)
end)

test("records the combat answer from chat", function()
    local count = #lines()
    DEFAULT_CHAT_FRAME:AddMessage("something else")
    assertEquals(count, #lines())
    DEFAULT_CHAT_FRAME:AddMessage("Rally: not in combat")
    assertTrue(last():find("Rally: not in combat", 1, true) ~= nil)
    assertTrue(last():find("BoZapFrame not built", 1, true) ~= nil)
end)

test("an error is recorded and still reaches the handler", function()
    local count = #lines()
    geterrorhandler()("probe test error")
    assertTrue(find("probe test error") ~= nil)
    assertTrue(#lines() > count)
end)
