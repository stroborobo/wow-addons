-- Checks Diva's pure part (src/Bo_Diva/Parse.lua) outside the game: keywords,
-- whisper names, repaired dictation seams.
-- Usage: direnv exec . lua tools/test-diva.lua   (from the repo root; exit 1 on failure)
local ns = {}
assert(loadfile("src/Bo_Diva/Parse.lua"))("Bo_Diva", ns)

local failures = 0
local function check(label, got, want)
    if got ~= want then
        failures = failures + 1
        print(string.format("FAIL %s: got %s, want %s", label, tostring(got), tostring(want)))
    end
end

local function parsed(text)
    local kind, rest = ns.parse(text)
    return tostring(kind) .. "|" .. tostring(rest)
end

check("party comma", parsed("Party, hello there"), "PARTY|hello there")
check("german yell", parsed("Schrei Hilfe!"), "YELL|Hilfe!")
check("instance colon", parsed("Instance: pull now"), "INSTANCE_CHAT|pull now")
check("umlaut whisper", parsed("Flüster Kaal wie gehts"), "WHISPER|Kaal wie gehts")
check("reply", parsed("Reply on my way"), "REPLY|on my way")
check("no keyword", parsed("Hello there"), "nil|nil")
check("lone keyword", parsed("Party"), "nil|nil")
check("keyword mid text", parsed("Hello party people"), "nil|nil")

check("shout", parsed("Shout, over here"), "YELL|over here")
check("cancel", tostring(ns.cancelled("Party, Zelle hello cancel.")), "true")
check("abbrechen", tostring(ns.cancelled("bla bla Abbrechen")), "true")
check("cancel mid text", tostring(ns.cancelled("cancel the pull now")), "false")

check("final period", ns.dropFinalPeriod("See you there."), "See you there")
check("final period, space", ns.dropFinalPeriod("Okay. Go. "), "Okay. Go")
check("ellipsis stays", ns.dropFinalPeriod("Well..."), "Well...")
check("question stays", ns.dropFinalPeriod("Ready?"), "Ready?")
check("inner period stays", ns.dropFinalPeriod("Wait. Now"), "Wait. Now")
check("seam", ns.repairJoins("HelloWhat is it"), "Hello What is it")
check("no seam", ns.repairJoins("Hello What is it"), "Hello What is it")

local people = { "Kaal Silverleaf", "Nic Ironbrew-Realm", "Gelmni Brightforge", "Kaala Duskwhisper",
    "Croker Whiterose", "Biko Notwind", "Zàrlök", "Robin Hoodrichz" }
local function resolved(rest)
    local target, message = ns.resolveName(rest, people)
    return tostring(target) .. "|" .. tostring(message)
end

check("first name", resolved("Kaal how are you"), "Kaal Silverleaf|how are you")
check("dictated Cal", resolved("Cal how are you"), "Kaal Silverleaf|how are you")
check("full name", resolved("Kaala Duskwhisper hi"), "Kaala Duskwhisper|hi")
check("surname picks", resolved("Kaal Duskwhisper hi"), "Kaala Duskwhisper|hi")
check("realm stripped", resolved("Nike, see you"), "Nic Ironbrew-Realm|see you")
check("nobody", resolved("Bartholomew hi"), "nil|nil")
check("name only", resolved("Kaal"), "nil|nil")

check("split surname", resolved("Croker White Rose hi"), "Croker Whiterose|hi")
check("three-word surname", resolved("Biko Not Wind, hallo"), "Biko Notwind|hallo")
check("accent folded", resolved("Zarlok hi"), "Zàrlök|hi")
check("surname start", resolved("Robin Hood. Sure."), "Robin Hoodrichz|Sure.")
check("first name only", resolved("Robin, sure"), "Robin Hoodrichz|sure")
check("short word stays", resolved("Robin hi there"), "Robin Hoodrichz|hi there")
check("surname start misheard", resolved("Robin Hud rich hello"), "Robin Hoodrichz|hello")
check("surname beats first", resolved("Croker Whiterose hi"), "Croker Whiterose|hi")

local near, d = ns.nearestName("Kelmnix Brite hello", people)
check("nearest name", tostring(near) .. "|" .. tostring(d), "Gelmni Brightforge|2")

check("target", tostring(ns.targetMessage("target hello")), "hello")
check("ziel comma", tostring(ns.targetMessage("Ziel, hallo")), "hallo")
check("no target word", tostring(ns.targetMessage("Kaal hello")), "nil")

local zones = {}
for _, name in ipairs({ "Westfall", "Stormwind City", "Dun Morogh", "Elwynn Forest" }) do zones[ns.fold(name)] = name end
check("split zone", ns.correctTerms("meet me in west fall.", zones), "meet me in Westfall.")
check("three words", ns.correctTerms("go to storm wind city now", zones), "go to Stormwind City now")
check("case only", ns.correctTerms("in dun morogh", zones), "in Dun Morogh")
check("untouched", ns.correctTerms("west of the fall", zones), "west of the fall")

check("quest names", table.concat(ns.namesIn("WANTED: Chok'sul"), ","), "Chok'sul")
check("objective name", table.concat(ns.namesIn("Defias Pillager slain: 3/10"), ","), "Defias Pillager")
local questNames = { "Chok'sul", "Bingels", "Morgan", "Brute", "Hogger", "Old Blanchy" }
check("sounds like", ns.correctNames("I'll give Bengalsus stuff back", questNames), "I'll give Bingels stuff back")
check("two words", ns.correctNames("When do Chuck's soup?", questNames), "When do Chok'sul?")
check("exact stays", ns.correctNames("Okay Morgan is here", questNames), "Okay Morgan is here")
check("sentence start", ns.correctNames("Bengalsus is there", questNames), "Bengalsus is there")
check("lower case", ns.correctNames("give bengalsus stuff", questNames), "give bengalsus stuff")
check("plain words", ns.correctNames("Thanks, ha ha. I'm sprinting. Can I join", questNames),
    "Thanks, ha ha. I'm sprinting. Can I join")

-- Timing: a crowd of 300 names and a long message, as on a busy server.
-- Worst case: every name as long as the dictated words, so the length check
-- skips none. Realistic: random letters, first names and surnames 4-12 long.
local crowd, varied = {}, {}
for i = 1, 300 do crowd[i] = string.format("Name%03d Surname%03d", i, i) end
math.randomseed(1)
local function word(n)
    local t = {}
    for j = 1, n do t[j] = string.char(96 + math.random(26)) end
    return table.concat(t)
end
for i = 1, 300 do varied[i] = word(math.random(4, 12)) .. " " .. word(math.random(4, 12)) end
varied[#varied + 1] = "Croker Whiterose"
crowd[#crowd + 1] = "Croker Whiterose"
local start = os.clock()
for _ = 1, 10 do ns.resolveName("Croker White Rose how are you doing today my friend", crowd) end
local ms = (os.clock() - start) * 1000 / 10
print(string.format("resolveName, 301 names of equal length: %.1f ms per send", ms))
start = os.clock()
for _ = 1, 10 do ns.resolveName("Croker White Rose how are you doing today my friend", varied) end
print(string.format("resolveName, 301 varied names: %.1f ms per send", (os.clock() - start) * 100))
-- os.clock varies with the machine and its load: the bound only catches a
-- blow-up (under 10 ms per send on a laptop), not a slower run
if ms > 500 then failures = failures + 1; print("FAIL too slow") end

if failures > 0 then
    print(failures .. " failure(s)")
    os.exit(1)
end
print("ok")
