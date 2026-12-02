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
-- emote: a known word is the real emote, anything else a free emote
-- the keys have the shape of the client's table: upper case, with the slash
local words = ns.emoteWords({ ["/WAVE"] = "WAVE", ["/DANCE"] = "DANCE", ["/CHEER"] = "CHEER" })
check("emote words: slash and case dropped, client token kept", words.wave, "WAVE")
local function emoted(text)
    local e = ns.parseEmote(text, words)
    if not e then return "nil" end
    return e.kind .. "|" .. tostring(e.token) .. "|" .. tostring(e.text) .. "|" .. tostring(e.empty)
end
check("emote known word", emoted("Emote wave"), "emote|WAVE|nil|nil")
check("emote known word, dictation period", emoted("Emote wave."), "emote|WAVE|nil|nil")
check("emote mixed case", emoted("EMOTE Dance"), "emote|DANCE|nil|nil")
check("emote with colon", emoted("emote: cheer"), "emote|CHEER|nil|nil")
check("emote free text", emoted("Emote bows deeply."), "emote|nil|bows deeply.|nil")
check("emote known word inside text is free", emoted("emote wave hello"), "emote|nil|wave hello|nil")
check("emote unknown single word is free", emoted("emote shivers"), "emote|nil|shivers|nil")
check("emote alone", emoted("Emote"), "emote|nil|nil|true")
check("emote alone with period", emoted("Emote."), "emote|nil|nil|true")
check("emote mid text is no keyword", emoted("I emote wave"), "nil")
check("emote wave cancel is cancelled", tostring(ns.cancelled("emote wave cancel")), "true")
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

-- Links and colour codes pass untouched, so Diva sends them as typed.
check("item link", tostring(ns.hasEscape("see |cnIQ4:|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r now")), "true")
check("colour code", tostring(ns.hasEscape("|cnIQ4:Sword|r")), "true")
check("colour hex", tostring(ns.hasEscape("a |cffff0000red|r b")), "true")
check("plain text", tostring(ns.hasEscape("Hello there, it's 5 | 6")), "false")
check("typed join, no escape", tostring(ns.hasEscape("HelloWorld")), "false")

-- distance() against a plain Levenshtein: equal up to the limit, limit + 1
-- beyond it. Fixed seed, short strings over a small alphabet so near
-- matches are common.
local function levenshtein(a, b)
    local prev = {}
    for j = 0, #b do prev[j] = j end
    for i = 1, #a do
        local cur = { [0] = i }
        for j = 1, #b do
            local cost = a:byte(i) == b:byte(j) and 0 or 1
            cur[j] = math.min(prev[j - 1] + cost, prev[j] + 1, cur[j - 1] + 1)
        end
        prev = cur
    end
    return prev[#b]
end
math.randomseed(42)
local function randomString()
    local t = {}
    for j = 1, math.random(0, 9) do t[j] = string.char(96 + math.random(4)) end
    return table.concat(t)
end
local mismatches = 0
for _ = 1, 500 do
    local a, b, limit = randomString(), randomString(), math.random(0, 4)
    local want = math.min(levenshtein(a, b), limit + 1)
    local got = ns.distance(a, b, limit)
    if got ~= want then
        mismatches = mismatches + 1
        if mismatches <= 5 then print(string.format("distance(%q, %q, %d) = %d, want %d", a, b, limit, got, want)) end
    end
end
check("distance vs Levenshtein, 500 pairs", mismatches, 0)

local people = { "Kaal Silverleaf", "Nic Ironbrew-Realm", "Orlmin Goldforge", "Kaalu Nightbreeze",
    "Mordek Stonerose", "Dako Mistwind", "Dàrvök", "Tobin Hartrichz" }
local function resolved(rest)
    local target, message = ns.resolveName(rest, people)
    return tostring(target) .. "|" .. tostring(message)
end

check("first name", resolved("Kaal how are you"), "Kaal Silverleaf|how are you")
check("dictated Cal", resolved("Cal how are you"), "Kaal Silverleaf|how are you")
check("full name", resolved("Kaalu Nightbreeze hi"), "Kaalu Nightbreeze|hi")
check("surname picks", resolved("Kaal Nightbreeze hi"), "Kaalu Nightbreeze|hi")
check("realm stripped", resolved("Nike, see you"), "Nic Ironbrew-Realm|see you")
check("nobody", resolved("Bartholomew hi"), "nil|nil")
check("name only", resolved("Kaal"), "nil|nil")

-- short names: one letter off at most, c and k count as the same
check("short name, two letters off", resolved("Dino hi"), "nil|nil")
check("short name, one letter off", resolved("Dako hi") , "Dako Mistwind|hi")
check("short word is no three-letter name", ns.resolveName("the plan is", { "Nic Ironbrew" }), nil)
check("c for k", resolved("Daco hi"), "Dako Mistwind|hi")
-- two different people fit equally well: nobody is picked, both are named
do
    local target, message, a, b = ns.resolveName("Mira hi", { "Mara Oakfield", "Mika Redfern" })
    check("tie picks nobody", tostring(target) .. "|" .. tostring(message), "nil|nil")
    check("tie names both", tostring(a) .. "|" .. tostring(b), "Mara Oakfield|Mika Redfern")
    check("the closer one wins, no tie", (ns.resolveName("Mara hi", { "Mara Oakfield", "Mika Redfern" })), "Mara Oakfield")
    check("with and without realm is one person", (ns.resolveName("Mira hi", { "Mara", "Mara-Realm" })), "Mara")
    check("two realms are two people", (ns.resolveName("Mira hi", { "Mara-East", "Mara-West" })), nil)
    check("the same name twice is no tie", (ns.resolveName("Mira hi", { "Mara Oakfield", "Mara Oakfield" })), "Mara Oakfield")
end

check("split surname", resolved("Mordek Stone Rose hi"), "Mordek Stonerose|hi")
check("three-word surname", resolved("Dako Mist Wind, hallo"), "Dako Mistwind|hallo")
check("accent folded", resolved("Darvok hi"), "Dàrvök|hi")
check("surname start", resolved("Tobin Hart. Sure."), "Tobin Hartrichz|Sure.")
check("first name only", resolved("Tobin, sure"), "Tobin Hartrichz|sure")
check("short word stays", resolved("Tobin hi there"), "Tobin Hartrichz|hi there")
check("surname start misheard", resolved("Tobin Hurt rich hello"), "Tobin Hartrichz|hello")
check("surname beats first", resolved("Mordek Stonerose hi"), "Mordek Stonerose|hi")

local near, d = ns.nearestName("Erlminx Gold hello", people)
check("nearest name", tostring(near) .. "|" .. tostring(d), "Orlmin Goldforge|2")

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
varied[#varied + 1] = "Mordek Stonerose"
crowd[#crowd + 1] = "Mordek Stonerose"
local start = os.clock()
for _ = 1, 10 do ns.resolveName("Mordek Stone Rose how are you doing today my friend", crowd) end
local ms = (os.clock() - start) * 1000 / 10
print(string.format("resolveName, 301 names of equal length: %.1f ms per send", ms))
start = os.clock()
for _ = 1, 10 do ns.resolveName("Mordek Stone Rose how are you doing today my friend", varied) end
print(string.format("resolveName, 301 varied names: %.1f ms per send", (os.clock() - start) * 100))
-- os.clock varies with the machine and its load: the bound only catches a
-- blow-up (under 10 ms per send on a laptop), not a slower run
if ms > 500 then failures = failures + 1; print("FAIL too slow") end

if failures > 0 then
    print(failures .. " failure(s)")
    os.exit(1)
end
print("ok")
