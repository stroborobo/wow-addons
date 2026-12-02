-- Tea against fake chat frames: channel names and levels on new lines, and
-- the restore after /reload (old talk left out, the rest back with its age,
-- intro lines that every load prints again only once), the guild roster
-- throttle, and the cases where Tea must not trip (a failing restore, secret
-- values, a message body that looks like a channel, BasicChatMods loaded).
-- Usage: direnv exec . lua tools/tea-smoke.lua   (exit 0 ok, 1 failed)

local stubs = dofile("tools/stubs.lua")
local clock, now = 1000, 1700000000
_G.GetTime = function() return clock end
_G.time = function() return now end

-- the buffer as Blizzard's CircularBuffer behaves: index 1 is the newest,
-- PushFront overwrites the oldest when full, PushBack adds at the old end
-- and refuses (nil) when full
local function buffer(max)
    local b = { list = {}, max = max or 1000 }
    function b:PushFront(e)
        table.insert(self.list, 1, e)
        if #self.list > self.max then table.remove(self.list) end
        return 1
    end
    function b:PushBack(e)
        if #self.list >= self.max then return nil end
        table.insert(self.list, e)
        return 1
    end
    function b:GetNumElements() return #self.list end
    function b:GetEntryAtIndex(i) return self.list[i] end
    return b
end

local frames, handlers = {}, {}
local function chatFrame(id, name)
    local cf = { id = id, name = "ChatFrame" .. id, historyBuffer = buffer(), max = 128 }
    function cf:GetID() return self.id end
    function cf:GetName() return self.name end
    function cf:GetFont() return "Fonts\\FRIZQT__.TTF", 16, "" end
    function cf:SetFont(f, s, o) self.font = { f, s, o } end
    function cf:GetMaxLines() return self.max end
    function cf:SetMaxLines(n) self.max = n end
    function cf:AddMessage(m, r, g, b, ...)
        local extra = select("#", ...) > 0 and { ... } or nil
        self.historyBuffer:PushFront({ message = m, r = r, g = g, b = b, extraData = extra, timestamp = GetTime() })
    end
    function cf:BackFillMessage(m, r, g, b, ...)
        local extra = select("#", ...) > 0 and { ... } or nil
        self.historyBuffer:PushBack({ message = m, r = r, g = g, b = b, extraData = extra, timestamp = GetTime() })
    end
    function cf:newest() return self.historyBuffer.list[1] end
    cf.buttonFrame = { minimizeButton = { SetParent = function(b, p) b.parent = p end } }
    _G[cf.name] = cf
    frames[id] = { cf = cf, name = name }
    return cf
end
local general, talk = chatFrame(1, "General"), chatFrame(3, "Talk")
chatFrame(2, "Combat Log")
_G.CHAT_FRAMES = { "ChatFrame1", "ChatFrame2", "ChatFrame3" }
_G.GetChatWindowInfo = function(id) return frames[id].name end

_G.hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then return end
    local orig = t[name]
    t[name] = function(...) local r = orig(...); fn(...); return r end
end
_G.CreateFrame = function()
    local f = {}
    function f:RegisterEvent(e) handlers[e] = true; _G.teaFrame = _G.teaFrame or self end
    function f:SetScript(_, fn) self.fn = fn end
    function f:Hide() self.hidden = true end
    return f
end
local function fire(e, ...) teaFrame.fn(teaFrame, e, ...) end
stubs.settings()
assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
assert(loadfile("src/Bo_Core/Settings.lua"))("Bo_Core", {})
local errors = {}
_G.geterrorhandler = function() return function(e) errors[#errors + 1] = e end end
_G.C_AddOns = { IsAddOnLoaded = function() return false end }
_G.C_FriendList = { ShowFriends = function() end, GetNumOnlineFriends = function() return 0 end }
_G.C_Timer = { After = function() end }
_G.C_CVar = { GetCVar = function() return "%H:%M " end }
_G.IsInGuild = function() return false end
_G.GetNumGroupMembers = function() return 1 end
_G.GetRaidRosterInfo = function() return "Bob-Realm", nil, 1, 40 end
_G.UnitName = function() return "Player" end
_G.UnitIsPlayer = function() return true end
_G.UnitIsFriend = function() return true end
_G.GetNumGuildMembers = function() return 0 end
_G.UnitLevel = function() return 25 end
_G.Ambiguate = function(n) return (n:gsub("%-.*", "")) end
_G.CHAT_PARTY_GET = "|Hchannel:PARTY|h[Party]|h %s: "
_G.CHAT_PARTY_LEADER_GET = "|Hchannel:PARTY|h[Party Leader]|h %s: "
_G.print = function() end

local check, finish = stubs.checker()

local function load()
    _G.teaFrame = nil
    assert(loadfile("src/Bo_Tea/Tea.lua"))("Bo_Tea")
    fire("ADDON_LOADED", "Bo_Tea")
    fire("PLAYER_LOGIN")
end

load()
check("font: Arial Narrow, outline, own size", table.concat(general.font, ","), "Fonts\\ARIALN.TTF,16,OUTLINE")
check("combat log untouched", ChatFrame2.font, nil)
check("minimize button under a hidden parent", talk.buttonFrame.minimizeButton.parent
    and talk.buttonFrame.minimizeButton.parent.hidden, true)

general:AddMessage("[2. Trade - City] |Hplayer:Bob-Realm:7:CHANNEL:2|h[Bob]|h: wts", 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
check("trade short, level before name", general:newest().message,
    "[Tr] |Hplayer:Bob-Realm:7:CHANNEL:2|h[40:Bob]|h: wts")
talk:AddMessage("|Hchannel:PARTY|h[Party]|h |Hplayer:Mo-Realm:8:PARTY|h[Mo]|h: hi", 1, 1, 1, 1, nil, nil, "CHAT_MSG_PARTY")
check("party short, unknown level left", talk:newest().message,
    "|Hchannel:PARTY|h[P]|h |Hplayer:Mo-Realm:8:PARTY|h[Mo]|h: hi")

talk:AddMessage("|Hplayer:Lalo-Realm:9:SAY|h[Lalo]|h says: ty", 1, 1, 1, 1, nil, nil, "CHAT_MSG_SAY",
    { "ty", "Lalo-Realm", "", "", "Lalo", "NEWCOMER", n = 6 })
check("newcomer icon before the sender", talk:newest().message,
    "|Hplayer:Lalo-Realm:9:SAY|h|A:newplayerchat-chaticon-newcomer:0:0|a[Lalo]|h says: ty")

-- lines of different ages, then /reload
local function line(cf, text, event, ago)
    clock = clock - ago
    cf:AddMessage(text, 1, 1, 1, 1, nil, nil, event)
    clock = clock + ago
end
line(talk, "say old", "CHAT_MSG_SAY", 20 * 60)
line(talk, "say new", "CHAT_MSG_SAY", 5 * 60)
line(general, "system old", "CHAT_MSG_SYSTEM", 3600)
fire("PLAYER_LOGOUT")

now, clock = now + 10, clock + 10
general.historyBuffer, talk.historyBuffer = buffer(), buffer()
load()
local function texts(cf)
    local l = {}
    for i = #cf.historyBuffer.list, 1, -1 do l[#l + 1] = cf.historyBuffer.list[i].message end
    return table.concat(l, " | ")
end
check("talk back without old say", texts(talk),
    "|Hchannel:PARTY|h[P]|h |Hplayer:Mo-Realm:8:PARTY|h[Mo]|h: hi | "
    .. "|Hplayer:Lalo-Realm:9:SAY|h|A:newplayerchat-chaticon-newcomer:0:0|a[Lalo]|h says: ty | say new")
check("general keeps old system line", texts(general):match("system old") ~= nil, true)
check("restored line keeps its age", clock - talk:newest().timestamp, 5 * 60 + 10)
check("restored line not rewritten twice", general.historyBuffer.list[2].message,
    "[Tr] |Hplayer:Bob-Realm:7:CHANNEL:2|h[40:Bob]|h: wts")

-- a later login, not a /reload: nothing comes back
fire("PLAYER_LOGOUT")
now = now + 600
general.historyBuffer = buffer()
load()
check("no restore after a later login", #general.historyBuffer.list, 0)

-- intro lines: addon prints and system lines of a load's first seconds
local function reload()
    fire("PLAYER_LOGOUT")
    now, clock = now + 10, clock + 10
    general.historyBuffer, talk.historyBuffer = buffer(), buffer()
    load()
end
local function count(cf, text)
    local n = 0
    for _, e in ipairs(cf.historyBuffer.list) do if e.message:find(text, 1, true) then n = n + 1 end end
    return n
end
local function intro(minute, extra)
    general:AddMessage("Hi from an addon", 1, 1, 1)
    general:AddMessage("15:0" .. minute .. " Welcome", 1, 1, 1, 1, nil, nil, "CHAT_MSG_SYSTEM")
    if extra then general:AddMessage(extra, 1, 1, 1) end
    -- an addon that greets late, like Spoken after about 12 seconds
    clock = clock + 12
    general:AddMessage("Late hello", 1, 1, 1)
    clock = clock - 12
end
reload()
intro(0)
clock = clock + 30
general:AddMessage("a later print", 1, 1, 1)
reload()
intro(1, "only this time")
check("first reload: old intro back once more", count(general, "Hi from an addon"), 2)
reload()
intro(2)
check("then each intro line once", count(general, "Hi from an addon"), 1)
check("a late greeting within the window once", count(general, "Late hello"), 1)
check("system intro once, despite its time", count(general, "Welcome"), 1)
check("later print kept", count(general, "a later print"), 1)
check("intro line seen once kept", count(general, "only this time"), 1)

-- "Trade (...)" channels get their own short name
local function fresh()
    general.historyBuffer, talk.historyBuffer = buffer(), buffer()
    load()
end
fresh()
general:AddMessage("[2. Trade (Services) - City] |Hplayer:Bob-Realm:7:CHANNEL:2|h[Bob]|h: lfw", 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
check("trade (services) short", general:newest().message, "[T/S] |Hplayer:Bob-Realm:7:CHANNEL:2|h[40:Bob]|h: lfw")

-- a message body that looks like a channel or a name stays as typed
general:AddMessage("[2. Trade - City] |Hplayer:Bob-Realm:7:CHANNEL:2|h[Bob]|h: [Party] [1. foo]", 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
check("body left as typed", general:newest().message,
    "[Tr] |Hplayer:Bob-Realm:7:CHANNEL:2|h[40:Bob]|h: [Party] [1. foo]")
general:AddMessage("[2. Trade - City] Bob: no link", 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
check("line without sender link rewritten whole", general:newest().message, "[Tr] Bob: no link")

-- a failing BackFillMessage during restore is reported and does not stop the other lines
talk:AddMessage("boom", 1, 1, 1, 1, nil, nil, "CHAT_MSG_SAY")
talk:AddMessage("fine", 1, 1, 1, 1, nil, nil, "CHAT_MSG_SAY")
fire("PLAYER_LOGOUT")
now, clock = now + 10, clock + 10
local backFill = talk.BackFillMessage
function talk:BackFillMessage(m, ...)
    if m == "boom" then error("boom in BackFillMessage") end
    return backFill(self, m, ...)
end
fresh()
check("failed restore line reported", #errors == 1 and errors[1]:find("boom in BackFillMessage", 1, true) ~= nil, true)
check("restore goes on after the failure", texts(talk), "fine")
general:AddMessage("[2. Trade - City] |Hplayer:Bob-Realm:7:CHANNEL:2|h[Bob]|h: wts", 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
check("line after a failed restore still rewritten", general:newest().message,
    "[Tr] |Hplayer:Bob-Realm:7:CHANNEL:2|h[40:Bob]|h: wts")
talk.BackFillMessage = backFill

-- the restored lines go before the lines this load printed already, in their
-- saved order, each with its old time; a full window stops the restore
local function saveTwo()
    fresh()
    local t0 = clock
    for _, l in ipairs({ { "old A", 100 }, { "old B", 50 }, { "old C", 20 } }) do
        clock = t0 - l[2]
        general:AddMessage(l[1], 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
    end
    clock = t0
    fire("PLAYER_LOGOUT")
    now, clock = now + 10, clock + 10
end
saveTwo()
general.historyBuffer, talk.historyBuffer = buffer(), buffer()
general:AddMessage("early print", 1, 1, 1)
local early = general:newest()
local earlyTime = early.timestamp
load()
check("restored lines before the earlier print, in saved order", texts(general), "old A | old B | old C | early print")
local oldest = general.historyBuffer.list[4]
check("the oldest restored line keeps its age", clock - oldest.timestamp, 110)
check("restored lines are marked", oldest.teaRestored and general.historyBuffer.list[2].teaRestored, true)
check("the earlier print is untouched", early.teaRestored == nil and early.timestamp == earlyTime, true)
check("restored line keeps its color and event", oldest.r .. oldest.extraData[4], "1CHAT_MSG_CHANNEL")

saveTwo()
general.historyBuffer, talk.historyBuffer = buffer(2), buffer()
general:AddMessage("early print", 1, 1, 1)
early = general:newest()
earlyTime = early.timestamp
load()
check("a full window: the newest saved line fits, the rest stays out", texts(general), "old C | early print")
check("a full window: only the added line is stamped", general.historyBuffer.list[1] == early
    and early.teaRestored == nil and early.timestamp == earlyTime and general.historyBuffer.list[2].teaRestored, true)

-- a window made anew in the same slot gets nothing
saveTwo()
general.historyBuffer, talk.historyBuffer = buffer(), buffer()
frames[1].name = "Other"
load()
check("a renamed window gets no lines", #general.historyBuffer.list, 0)
frames[1].name = "General"

-- a secret result of UnitIsPlayer is not used; a plain one is
_G.issecretvalue = function(v) return v == "SECRET" end
fresh()
_G.UnitName = function() return "Sly" end
fire("PLAYER_TARGET_CHANGED")
_G.UnitName = function() return "Tia" end
_G.UnitIsPlayer = function() return "SECRET" end
fire("PLAYER_TARGET_CHANGED")
_G.UnitIsPlayer = function() return true end
_G.UnitName = function() return "Player" end
_G.issecretvalue = nil
general:AddMessage("|Hplayer:Sly-Realm:1|h[Sly]|h says: a |Hplayer:Tia-Realm:2|h[Tia]|h", 1, 1, 1)
general:AddMessage("|Hplayer:Tia-Realm:2|h[Tia]|h says: b", 1, 1, 1)
check("level of a plain unit shown", general.historyBuffer.list[2].message:find("[25:Sly]", 1, true) ~= nil, true)
check("secret unit not learned", general:newest().message, "|Hplayer:Tia-Realm:2|h[Tia]|h says: b")

-- guild roster events: one loop now, a trailing one after the wait
local loops, timers = 0, {}
_G.GetNumGuildMembers = function() loops = loops + 1; return 0 end
_G.C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end }
fresh()
loops, timers = 0, {}
fire("GUILD_ROSTER_UPDATE")
check("first roster event runs the loop", loops, 1)
clock = clock + 3
fire("GUILD_ROSTER_UPDATE")
fire("GUILD_ROSTER_UPDATE")
check("roster events within 10 s wait", loops, 1)
check("one trailing run for them, after the rest of the 10 s", #timers == 1 and timers[1].d, 7)
clock = clock + 7
timers[1].fn()
check("trailing run loops once", loops, 2)
fire("GUILD_ROSTER_UPDATE")
check("then the throttle starts again", loops == 2 and #timers, 2)

-- BasicChatMods loaded: Tea stays off, says so, and drops the saved chat
local printed
_G.print = function(m) printed = m end
_G.C_AddOns.IsAddOnLoaded = function(n) return n == "BasicChatMods" end
general.font = nil
TeaChatDB.saved = { at = now, frames = {} }
fresh()
general:AddMessage("[2. Trade - City] |Hplayer:Bob-Realm:7:CHANNEL:2|h[Bob]|h: wts", 1, 1, 1, 1, nil, nil, "CHAT_MSG_CHANNEL")
check("BasicChatMods: font untouched", general.font, nil)
check("BasicChatMods: lines not rewritten", general:newest().message,
    "[2. Trade - City] |Hplayer:Bob-Realm:7:CHANNEL:2|h[Bob]|h: wts")
check("BasicChatMods: says so", printed ~= nil and printed:find("BasicChatMods", 1, true) ~= nil, true)
check("BasicChatMods: saved chat dropped", TeaChatDB.saved, nil)

finish()
