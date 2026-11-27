-- Tea against fake chat frames: channel names and levels on new lines, and
-- the restore after /reload (old talk left out, the rest back with its age,
-- intro lines that every load prints again only once).
-- Usage: direnv exec . lua tools/tea-smoke.lua   (exit 0 ok, 1 failed)

local clock, now = 1000, 1700000000
_G.GetTime = function() return clock end
_G.time = function() return now end

-- the buffer as Blizzard's CircularBuffer behaves: index 1 is the newest
local function buffer()
    local b = { list = {} }
    function b:PushFront(e) table.insert(self.list, 1, e) end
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
_G.Settings = {
    RegisterVerticalLayoutCategory = function() return {}, { AddInitializer = function() end } end,
    RegisterAddOnCategory = function() end, VarType = { String = "string" },
    RegisterProxySetting = function() return { SetValueChangedCallback = function() end } end,
    CreateDropdown = function() end,
}
_G.CreateSettingsListSectionHeaderInitializer = function() end
_G.C_AddOns = { IsAddOnLoaded = function() return false end }
_G.C_FriendList = { ShowFriends = function() end, GetNumOnlineFriends = function() return 0 end }
_G.C_Timer = { After = function() end }
_G.C_CVar = { GetCVar = function() return "%H:%M " end }
_G.IsInGuild = function() return false end
_G.GetNumGroupMembers = function() return 1 end
_G.GetRaidRosterInfo = function() return "Bob-Realm", nil, 1, 40 end
_G.UnitName = function() return "Paula" end
_G.UnitLevel = function() return 25 end
_G.Ambiguate = function(n) return (n:gsub("%-.*", "")) end
_G.CHAT_PARTY_GET = "|Hchannel:PARTY|h[Party]|h %s: "
_G.CHAT_PARTY_LEADER_GET = "|Hchannel:PARTY|h[Party Leader]|h %s: "
_G.print = function() end

local failed = false
local function check(what, got, want)
    print = _G.realPrint or print
    io.write((got == want and "ok   " or "FAIL ") .. what .. "\n")
    if got ~= want then io.write("  got:  " .. tostring(got) .. "\n  want: " .. tostring(want) .. "\n") end
    failed = failed or got ~= want
end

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
end
reload()
intro(0)
clock = clock + 20
general:AddMessage("a later print", 1, 1, 1)
reload()
intro(1, "only this time")
check("first reload: old intro back once more", count(general, "Hi from an addon"), 2)
reload()
intro(2)
check("then each intro line once", count(general, "Hi from an addon"), 1)
check("system intro once, despite its time", count(general, "Welcome"), 1)
check("later print kept", count(general, "a later print"), 1)
check("intro line seen once kept", count(general, "only this time"), 1)

if failed then os.exit(1) end
io.write("ok\n")
