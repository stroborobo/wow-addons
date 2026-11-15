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

check("seam", ns.repairJoins("HelloWhat is it"), "Hello What is it")
check("no seam", ns.repairJoins("Hello What is it"), "Hello What is it")

local people = { "Kaal Silverleaf", "Nic Ironbrew-Realm", "Gelmni Brightforge", "Kaala Duskwhisper" }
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

if failures > 0 then
    print(failures .. " failure(s)")
    os.exit(1)
end
print("ok")
