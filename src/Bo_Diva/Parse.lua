-- Diva's pure part, no WoW API: the keyword at the start of a dictated
-- message, the whisper target among known names, and two dictations glued
-- together. Diva.lua uses it in the game, tools/test-diva.lua outside.
local _, ns = ...

-- Spoken first word (lowercased, trailing punctuation dropped) -> what it
-- picks. GENERAL and REPLY are resolved in the game; the rest are chat types.
ns.KEYWORDS = {
    say = "SAY", sag = "SAY", sage = "SAY",
    yell = "YELL", schrei = "YELL", schreie = "YELL",
    shout = "YELL", rufe = "YELL", ruf = "YELL", -- dictation mishears "yell"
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

-- Accented letters as their plain base letter, so "Dàrvök" and a dictated
-- "Darvok" compare equal. TODO(feat): Latin letters only; extend the table
-- if names with other scripts or rarer marks turn up.
local FOLD = {}
for plain, accented in pairs({
    a = "àáâãäåāăą", c = "çćĉċč", d = "ďđ", e = "èéêëēĕėęě", g = "ĝğġģ",
    h = "ĥħ", i = "ìíîïĩīĭįı", j = "ĵ", k = "ķ", l = "ĺļľŀł", n = "ñńņňŉ",
    o = "òóôõöøōŏő", r = "ŕŗř", s = "śŝşšß", t = "ţťŧ", u = "ùúûüũūŭůűų",
    w = "ŵ", y = "ýÿŷ", z = "źżž",
}) do
    for char in accented:gmatch("[\192-\244][\128-\191]*") do FOLD[char] = plain end
end
-- Lua's upper() leaves multi-byte letters alone, so the capitals are listed.
local UPPER_ACCENTED = {
    ["À"]="a",["Á"]="a",["Â"]="a",["Ã"]="a",["Ä"]="a",["Å"]="a",["Ç"]="c",["È"]="e",["É"]="e",
    ["Ê"]="e",["Ë"]="e",["Ì"]="i",["Í"]="i",["Î"]="i",["Ï"]="i",["Ñ"]="n",["Ò"]="o",["Ó"]="o",
    ["Ô"]="o",["Õ"]="o",["Ö"]="o",["Ø"]="o",["Ù"]="u",["Ú"]="u",["Û"]="u",["Ü"]="u",["Ý"]="y",
}
for char, plain in pairs(UPPER_ACCENTED) do FOLD[char] = plain end

-- Lower case, accents folded, everything but letters and digits dropped:
-- "Mordek Stone Rose" and "Mordek Stonerose" both become "mordekstonerose".
function ns.fold(text)
    local folded = text:gsub("[\192-\244][\128-\191]*", function(char) return FOLD[char] or char end)
    return (folded:lower():gsub("[^%w\128-\255]", ""))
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

-- The client's emote table (hash_EmoteTokenList: "/WAVE" -> "WAVE", the key
-- is the upper-cased slash command with its slash, the value the emote
-- token) as lower-case word without the slash -> token.
function ns.emoteWords(hash)
    local words = {}
    for command, token in pairs(hash) do words[command:gsub("^/", ""):lower()] = token end
    return words
end

-- "Emote wave" -> { kind = "emote", token = "WAVE" }: the text is exactly one
-- known emote word, so the real emote with its animation. "Emote dances
-- wildly" -> { kind = "emote", text = "dances wildly" }: a free emote. A lone
-- "Emote" -> { kind = "emote", empty = true }. Nil when the first word isn't
-- "emote". tokens: ns.emoteWords of the client's table (a test passes its own).
function ns.parseEmote(text, tokens)
    local word, rest = text:match("^%s*(%S+)%s*(.-)%s*$")
    if not word or bare(word) ~= "emote" then return nil end
    rest = rest:gsub("^[%p%s]+", "")
    if rest == "" then return { kind = "emote", empty = true } end
    local single = rest:match("^(%S+)$")
    local token = single and tokens[bare(single)]
    if token then return { kind = "emote", token = token } end
    return { kind = "emote", text = rest }
end

-- "… cancel" / "… abbrechen" as the last word: send nothing. The only way
-- to drop a botched dictation from the controller without another button.
ns.CANCEL_WORDS = { cancel = true, abbrechen = true }
function ns.cancelled(text)
    local last = text:match("(%S+)%s*$")
    return last ~= nil and ns.CANCEL_WORDS[bare(last)] == true
end

-- Dictation ends every sentence with a period, which reads stiff in chat.
-- Only a single one goes: "..." , "?" and "!" stay.
function ns.dropFinalPeriod(text)
    if text:match("%.%.%s*$") then return text end
    return (text:gsub("%.%s*$", ""))
end

-- Hyperlinks (|Hitem:...|h) and colour codes (|cnIQ4:...|r, |cffrrggbb) are
-- escape sequences: text holding one must reach WoW exactly as typed.
function ns.hasEscape(text)
    return text:find("|[Hc]") ~= nil
end

-- Dictation started again after a pause appends without a space:
-- "HelloWhat is it". A lower-case letter right before a capital marks the
-- seam. TODO(fix): also splits names with an inner capital (McAllister); WoW
-- names have one capital, so revisit only if chat text gets mangled.
function ns.repairJoins(text)
    return (text:gsub("(%l)(%u)", "%1 %2"))
end

-- Edit distance, or limit + 1 once it must exceed limit. Only the band of
-- cells within limit of the diagonal is computed (Ukkonen), so a long name
-- costs length x limit, not length x length.
local rowA, rowB = {}, {} -- reused between calls: sends allocate nothing per name
local function distance(a, b, limit)
    if a == b then return 0 end
    local la, lb = #a, #b
    if math.abs(la - lb) > limit then return limit + 1 end
    local over = limit + 1
    local prev, cur = rowA, rowB
    for j = 0, lb do prev[j] = j <= limit and j or over end
    for i = 1, la do
        local from, to = math.max(1, i - limit), math.min(lb, i + limit)
        cur[from - 1] = (from == 1) and ((i <= limit) and i or over) or over
        -- the left edge cell counts for the row minimum: with an empty b it is the only one
        local ca, rowMin = a:byte(i), (from == 1) and cur[0] or over
        for j = from, to do
            local v = prev[j - 1] + ((ca == b:byte(j)) and 0 or 1)
            local up = (prev[j] or over) + 1
            local left = cur[j - 1] + 1
            if up < v then v = up end
            if left < v then v = left end
            if v > over then v = over end
            cur[j] = v
            if v < rowMin then rowMin = v end
        end
        if to < lb then cur[to + 1] = over end
        if rowMin > limit then return over end
        prev, cur = cur, prev
    end
    return prev[lb] or over
end

ns.distance = distance -- exposed for tools/test-diva.lua

-- How far a dictated name may be off: dictation turns Kaal into Cal. Short
-- names get one letter only: with two, a three-letter name fits almost any
-- short word.
local function tolerance(name)
    if #name <= 5 then return 1 end
    return math.max(2, math.floor(#name * 0.3))
end

-- For comparing names, c counts as k: dictation swaps them freely (Cal for
-- Kaal, Nike for Nic), and short names have no letter to spare for it.
local function hard(folded)
    return (folded:gsub("c", "k"))
end

-- "First Surname-Realm" -> folded "first", folded "firstsurname" (nil
-- without a surname).
local function nameKeys(full)
    local name = full:gsub("%-.*$", "")
    local first, surname = name:match("^(%S+)%s+(.+)$")
    first = hard(ns.fold(first or name))
    return first, surname and (first .. hard(ns.fold(surname)))
end

-- The lists the game gives name one person with and without the realm
-- ("Nic" as a friend, "Nic-Realm" in the guild); two realms are two people.
local function samePerson(a, b)
    if a == b then return true end
    local nameA, realmA = a:match("^([^-]*)%-?(.*)$")
    local nameB, realmB = b:match("^([^-]*)%-?(.*)$")
    return nameA == nameB and (realmA == "" or realmB == "")
end

local MAX_NAME_WORDS = 4 -- dictation splits a surname into a few words at most

-- rest: the words after the keyword; candidates: full names as the game gives
-- them. The first one to
-- MAX_NAME_WORDS dictated words, joined and folded, are compared with each
-- full name and each first name; a full-name match beats the start of a
-- full name, which beats any first-name-only match. Returns the candidate
-- and the message, or nil when nobody is close enough or nothing is left to
-- send. When two different candidates fit equally well, nobody is picked:
-- nil, nil and the two names, as a whisper to the wrong one can't be taken
-- back.
-- TODO(perf): candidates x MAX_NAME_WORDS bounded edit distances per send,
-- measured in tools/test-diva.lua; prefilter by first letter if candidate
-- lists ever reach thousands.
function ns.resolveName(rest, candidates)
    local words = {}
    for word in rest:gmatch("%S+") do words[#words + 1] = word end
    if #words == 0 then return nil end
    local spoken, joined = {}, ""
    for k = 1, math.min(MAX_NAME_WORDS, #words) do
        joined = joined .. hard(ns.fold(words[k]))
        spoken[k] = joined
    end
    local best, bestScore, bestWords, rival
    local function consider(full, score, k)
        if not bestScore or score < bestScore then
            best, bestScore, bestWords, rival = full, score, k, nil
        elseif score == bestScore and not samePerson(full, best) then
            rival = rival or full
        end
    end
    for _, full in ipairs(candidates) do
        local first, whole = nameKeys(full)
        for k, said in ipairs(spoken) do
            if whole then
                local limit = tolerance(whole)
                local d = distance(said, whole, limit)
                if d <= limit then consider(full, d, k) end
                -- The surname's start said ("Tobin Hart" for Tobin
                -- Hartrichz) still belongs to the name, not the message.
                -- At least three surname letters, so "Tobin hi" keeps "hi".
                local surnameSaid = #said - #first
                if k > 1 and surnameSaid >= 3 and #said < #whole then
                    local startLimit = math.floor(surnameSaid * 0.3)
                    local p = distance(said, whole:sub(1, #said), startLimit)
                    if p <= startLimit then consider(full, 50 + p, k) end
                end
            end
            if k == 1 then
                local limit = tolerance(first)
                local d = distance(said, first, limit)
                if d <= limit then consider(full, d + 100, 1) end
            end
        end
    end
    if not best then return nil end
    if rival then return nil, nil, best, rival end
    local message = table.concat(words, " ", bestWords + 1):gsub("^[%p%s]+", "")
    if message == "" then return nil end
    return best, message
end

-- The closest candidate whatever the tolerance, and its edit distance to
-- the dictated words (1 to MAX_NAME_WORDS joined): for the log when
-- resolveName finds nobody. Nil without candidates.
local FAR = 30
function ns.nearestName(rest, candidates)
    local best, bestDistance
    local joined, k = "", 0
    for word in rest:gmatch("%S+") do
        k = k + 1
        if k > MAX_NAME_WORDS then break end
        joined = joined .. hard(ns.fold(word))
        for _, full in ipairs(candidates) do
            local first, whole = nameKeys(full)
            for _, key in ipairs({ first, whole }) do
                local d = distance(joined, key, FAR)
                if not bestDistance or d < bestDistance then best, bestDistance = full, d end
            end
        end
    end
    return best, bestDistance
end

-- "target hello" / "Ziel, hallo" -> "hello": whisper whoever is targeted.
ns.TARGET_WORDS = { target = true, ziel = true }
function ns.targetMessage(rest)
    local word, message = rest:match("^(%S+)%s*(.-)$")
    if not word or not ns.TARGET_WORDS[bare(word)] then return nil end
    message = message:gsub("^[%p%s]+", "")
    return message ~= "" and message or nil
end

-- Known spellings (zone names) for dictation that splits or lower-cases them:
-- "west fall" -> "Westfall". index maps ns.fold(term) -> term. Only whole
-- runs of one to three words that fold to a term exactly are replaced, so a
-- near miss never changes what I said.
local MAX_TERM_WORDS = 3
function ns.correctTerms(text, index)
    local words = {}
    for word in text:gmatch("%S+") do words[#words + 1] = word end
    local out, i = {}, 1
    while i <= #words do
        local replaced = false
        for n = math.min(MAX_TERM_WORDS, #words - i + 1), 1, -1 do
            local tail = words[i + n - 1]:match("%p+$") or ""
            local run = table.concat(words, " ", i, i + n - 1)
            run = run:sub(1, #run - #tail)
            local term = index[ns.fold(run)]
            if term and (n > 1 or term ~= run) then
                out[#out + 1] = term .. tail
                i, replaced = i + n, true
                break
            end
        end
        if not replaced then
            out[#out + 1] = words[i]
            i = i + 1
        end
    end
    return table.concat(out, " ")
end

-- A rough sound key: folded, "ck" as "k", "ph" as "f", vowels after the
-- first letter dropped, doubled letters collapsed. "Bengalsus" and
-- "Bingels" both become "bngls": dictation hears names it doesn't know as
-- words that sound alike but are spelled differently.
function ns.soundKey(text)
    local s = ns.fold(text):gsub("ck", "k"):gsub("ph", "f")
    s = s:sub(1, 1) .. s:sub(2):gsub("[aeiouy]", "")
    local collapsed
    repeat -- Lua patterns can't repeat a back reference, so collapse pairs until none are left
        collapsed = s
        s = s:gsub("(%a)%1", "%1")
    until s == collapsed
    return s
end

-- Names from quest texts: runs of capitalized words ("Chok'sul" from
-- "WANTED: Chok'sul", "Defias Pillager" from "Defias Pillager slain"). Words
-- in capitals only (WANTED) are headings, not names.
function ns.namesIn(text)
    local names, run = {}, {}
    local function close()
        if #run > 0 then names[#names + 1] = table.concat(run, " ") end
        run = {}
    end
    for word in text:gmatch("%S+") do
        local bareWord = word:gsub("^[^%w\128-\255]+", ""):gsub("[^%w\128-\255]+$", "")
        local isName = bareWord:match("^%u") and bareWord:match("%l") and #bareWord >= 3
        if isName then run[#run + 1] = bareWord end
        if not isName or word ~= bareWord then close() end
    end
    close()
    return names
end

-- Capitalized words mid-sentence that sound like one of names are replaced
-- by it: "When do Chuck's soup?" -> "When do Chok'sul?". Only capitalized
-- words (dictation capitalizes names it doesn't know), never the first word
-- of a sentence, one or two words long, and only against the short list of
-- names that matter now (active quests, NPCs I talked to), so ordinary words
-- stay as they are. TODO(feat): sound keys are rough; check the log for
-- wrong replacements and tighten (longer minimum key, plain distance) if
-- any turn up.
local MIN_KEY = 4
function ns.correctNames(text, names)
    if #names == 0 then return text end
    local keyed, exact = {}, {}
    for _, name in ipairs(names) do
        -- a word already spelled like a name or part of one stays: "Okay
        -- Morgan is here" must not become "Okay Morgan here"
        for part in name:gmatch("%S+") do exact[ns.fold(part)] = true end
        local key = ns.soundKey(name)
        if #key >= MIN_KEY then keyed[#keyed + 1] = { name = name, key = key, fold = ns.fold(name) } end
    end
    local words = {}
    for word in text:gmatch("%S+") do words[#words + 1] = word end
    local out, i = {}, 1
    while i <= #words do
        local word = words[i]
        local startsSentence = i == 1 or words[i - 1]:match("[%.!?]$")
        local best, bestScore, bestN
        if not startsSentence and word:match("^%u") and not exact[ns.fold(word)] then
            for n = 1, math.min(2, #words - i + 1) do
                local run = table.concat(words, " ", i, i + n - 1)
                local said = ns.fold(run)
                local key = ns.soundKey(run)
                for _, entry in ipairs(keyed) do
                    if said ~= entry.fold and math.abs(#said - #entry.fold) <= 3 then
                        local d = distance(key, entry.key, 1)
                        -- ties go to the longer run: "Chuck's soup" is one name
                        if d <= 1 and (not bestScore or d <= bestScore) then
                            best, bestScore, bestN = entry.name, d, n
                        end
                    end
                end
            end
        end
        if best then
            local tail = words[i + bestN - 1]:match("[%p]+$") or ""
            if tail:match("^'") then tail = "" end
            out[#out + 1] = best .. tail
            i = i + bestN
        else
            out[#out + 1] = word
            i = i + 1
        end
    end
    return table.concat(out, " ")
end
