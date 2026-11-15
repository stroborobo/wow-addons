-- Diva's pure part, no WoW API: the keyword at the start of a dictated
-- message, the whisper target among known names, and two dictations glued
-- together. Diva.lua uses it in the game, tools/test-diva.lua outside.
local _, ns = ...

-- Spoken first word (lowercased, trailing punctuation dropped) -> what it
-- picks. GENERAL and REPLY are resolved in the game; the rest are chat types.
ns.KEYWORDS = {
    say = "SAY", sag = "SAY", sage = "SAY",
    yell = "YELL", schrei = "YELL", schreie = "YELL",
    party = "PARTY", gruppe = "PARTY",
    raid = "RAID",
    instance = "INSTANCE_CHAT", instanz = "INSTANCE_CHAT",
    guild = "GUILD", gilde = "GUILD",
    general = "GENERAL", allgemein = "GENERAL",
    whisper = "WHISPER", ["flüster"] = "WHISPER", ["flüstere"] = "WHISPER",
    reply = "REPLY", antwort = "REPLY", antworte = "REPLY",
}

local function bare(word)
    return (word:gsub("%p+$", "")):lower()
end

-- "Party, hello there" -> "PARTY", "hello there". Nil when the first word is
-- no keyword or nothing follows it (a lone "Party" is sent as it is).
function ns.parse(text)
    local word, rest = text:match("^%s*(%S+)%s*(.-)%s*$")
    if not word then return nil end
    local kind = ns.KEYWORDS[bare(word)]
    rest = rest:gsub("^[%p%s]+", "")
    if not kind or rest == "" then return nil end
    return kind, rest
end

-- Dictation started again after a pause appends without a space:
-- "HelloWhat is it". A lower-case letter right before a capital marks the
-- seam. TODO(fix): also splits names with an inner capital (McAllister); WoW
-- names have one capital, so revisit only if chat text gets mangled.
function ns.repairJoins(text)
    return (text:gsub("(%l)(%u)", "%1 %2"))
end

local function distance(a, b)
    if a == b then return 0 end
    local prev = {}
    for j = 0, #b do prev[j] = j end
    for i = 1, #a do
        local cur = { [0] = i }
        for j = 1, #b do
            local cost = a:sub(i, i) == b:sub(j, j) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        end
        prev = cur
    end
    return prev[#b]
end

-- How far a dictated name may be off: dictation turns Kaal into Cal.
local function tolerance(name)
    return math.max(2, math.floor(#name * 0.4))
end

-- "First Surname-Realm" -> "first", "surname" (surname may be nil).
local function nameParts(full)
    local name = full:gsub("%-.*$", "")
    local first, surname = name:match("^(%S+)%s+(%S+)$")
    return (first or name):lower(), surname and surname:lower()
end

-- rest: the words after the keyword; candidates: full names as the game gives
-- them, most relevant first (ties go to the earlier one). Matches one word
-- against first names, or two against first name and surname. Returns the
-- candidate and the message, or nil when nobody is close enough.
function ns.resolveName(rest, candidates)
    local w1, w2, after = rest:match("^(%S+)%s*(%S*)%s*(.*)$")
    if not w1 then return nil end
    w1, w2 = bare(w1), bare(w2)
    local best, bestScore, bestWords
    for _, full in ipairs(candidates) do
        local first, surname = nameParts(full)
        local d1 = distance(w1, first)
        if d1 <= tolerance(first) then
            -- A matched surname consumes the second word and wins over any
            -- first-name-only match.
            local score, words = d1 + 100, 1
            if surname and w2 ~= "" then
                local d2 = distance(w2, surname)
                if d2 <= tolerance(surname) then score, words = d1 + d2, 2 end
            end
            if not bestScore or score < bestScore then
                best, bestScore, bestWords = full, score, words
            end
        end
    end
    if not best then return nil end
    local message = bestWords == 2 and after or rest:match("^%S+%s*(.*)$")
    message = message:gsub("^[%p%s]+", "")
    if message == "" then return nil end
    return best, message
end
