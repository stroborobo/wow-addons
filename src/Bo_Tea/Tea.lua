-- Tea: a tidier chat. Takes over what it needs of BasicChatMods:
--   - font face and outline; each window keeps its own size
--   - short channel names ([T], [P], [2])
--   - the level in front of player names (Blizzard colors them by class),
--     and an icon for players the game marks as newcomers
--   - shift-click a chat tab: its text in a window to copy from
--   - no minimize button on windows pulled out of the dock
--   - after /reload the chat comes back, before the lines this load printed
--     already, without markers, each line with its own time; talk older
--     than 15 minutes stays out, and so do the intro lines that every load
--     prints again (see save)
-- While BasicChatMods is loaded Tea stays off and says so: both rewriting
-- the same lines would put two levels in front of a name.
local ADDON = ...

local TALK_MAX_AGE = 15 * 60 -- seconds
local RESTORE_WITHIN = 120   -- seconds from saving to loading: a /reload, not a later login
local SAVE_MAX = 500         -- lines per window
local MAX_LINES = 1000       -- lines a window keeps (Blizzard: 128)
local COMBAT_LOG = 2
local INTRO_WINDOW = 20      -- seconds after PLAYER_LOGIN in which addons greet (Spoken: ~12)
local GUILD_THROTTLE = 10    -- seconds between two walks of the guild roster
-- Lines that count as intro besides addon prints and the guild MOTD (those
-- two come without an event): Blizzard's system lines, the welcome among them.
local INTRO_EVENTS = { CHAT_MSG_SYSTEM = true }

-- The message types of conversation (say, whispers, group chat), as opposed to
-- channels, system and loot lines; old lines of these are noise.
local TALK = {
    CHAT_MSG_SAY = true, CHAT_MSG_EMOTE = true, CHAT_MSG_TEXT_EMOTE = true,
    CHAT_MSG_YELL = true, CHAT_MSG_WHISPER = true, CHAT_MSG_WHISPER_INFORM = true,
    CHAT_MSG_BN_WHISPER = true, CHAT_MSG_BN_WHISPER_INFORM = true,
    CHAT_MSG_PARTY = true, CHAT_MSG_PARTY_LEADER = true,
    CHAT_MSG_RAID = true, CHAT_MSG_RAID_LEADER = true, CHAT_MSG_RAID_WARNING = true,
    CHAT_MSG_INSTANCE_CHAT = true, CHAT_MSG_INSTANCE_CHAT_LEADER = true,
    CHAT_MSG_TARGETICONS = true,
}

local FONTS = {
    { "Fonts\\ARIALN.TTF", "Arial Narrow" },
    { "Fonts\\FRIZQT__.TTF", "Friz Quadrata (Blizzard)" },
    { "Fonts\\MORPHEUS.TTF", "Morpheus" },
    { "Fonts\\SKURRI.TTF", "Skurri" },
}
local OUTLINES = {
    { "", "None" },
    { "OUTLINE", "Outline" },
    { "THICKOUTLINE", "Thick outline" },
}
local DEFAULT_FONT, DEFAULT_OUTLINE = FONTS[1][1], "OUTLINE"

local db, chatDB -- TeaDB (account: settings), TeaChatDB (character: saved chat)
local issecret = issecretvalue or function() return false end

-- Chat frames ---------------------------------------------------------------

local function chatFrames()
    local frames = {}
    for _, name in ipairs(CHAT_FRAMES or {}) do
        local cf = _G[name]
        if cf and cf:GetID() ~= COMBAT_LOG then frames[#frames + 1] = cf end
    end
    return frames
end

local function applyFont(cf)
    local outline = db.outline or DEFAULT_OUTLINE
    local font = db.font or DEFAULT_FONT
    local _, size = cf:GetFont()
    if size then cf:SetFont(font, size, outline) end
    local edit = _G[cf:GetName() .. "EditBox"]
    if edit then
        local _, editSize = edit:GetFont()
        if editSize then edit:SetFont(font, editSize, outline) end
    end
end

-- Channel names ---------------------------------------------------------------

local function bracketPattern(format)
    local label = format and format:match("%[(.-)%]")
    return label and "%[" .. label:gsub("%p", "%%%0") .. "%]"
end

-- A star marks who leads (party, raid, instance, the guild's officers), an
-- exclamation mark the raid warning. Order matters: the leader and warning
-- forms before the plain ones, the numbered catch-all last. The patterns match
-- the English channel names only; on another locale a channel falls through to
-- the numbered form ([2]).
local CHANNELS = {
    { "%[%d+%. General[^%]]*%]", "[Gen]" },
    { "%[%d+%. Trade %([^%]]*%]", "[T/S]" },
    { "%[%d+%. Trade[^%]]*%]", "[Tr]" },
    { "%[%d+%. WorldDefense[^%]]*%]", "[WDef]" },
    { "%[%d+%. LocalDefense[^%]]*%]", "[Def]" },
    { "%[%d+%. LookingForGroup[^%]]*%]", "[LFG]" },
    { "%[%d+%. GuildRecruitment[^%]]*%]", "[GR]" },
    { bracketPattern(CHAT_INSTANCE_CHAT_LEADER_GET), "[I*]" },
    { bracketPattern(CHAT_INSTANCE_CHAT_GET), "[I]" },
    { bracketPattern(CHAT_PARTY_LEADER_GET), "[P*]" },
    { bracketPattern(CHAT_PARTY_GUIDE_GET), "[P*]" },
    { bracketPattern(CHAT_PARTY_GET), "[P]" },
    { bracketPattern(CHAT_RAID_LEADER_GET), "[R*]" },
    { bracketPattern(CHAT_RAID_WARNING_GET), "[R!]" },
    { bracketPattern(CHAT_RAID_GET), "[R]" },
    { bracketPattern(CHAT_OFFICER_GET), "[G*]" },
    { bracketPattern(CHAT_GUILD_GET), "[G]" },
    { "%[(%d+)%. [^%]]+%]", "[%1]" },
}

local function shortChannels(text)
    for _, c in ipairs(CHANNELS) do
        if c[1] then text = text:gsub(c[1], c[2]) end
    end
    return text
end

-- Player levels ---------------------------------------------------------------

local levels = {} -- short name -> level, from what the client tells

local function learn(name, level)
    if name and level and not issecret(name) and not issecret(level) and level > 0 then
        levels[Ambiguate(name, "none")] = level
    end
end

local function learnUnit(unit)
    local isPlayer, isFriend = UnitIsPlayer(unit), UnitIsFriend("player", unit)
    if issecret(isPlayer) or issecret(isFriend) or not (isPlayer and isFriend) then return end
    local name, realm = UnitName(unit)
    if issecret(name) or issecret(realm) then return end
    if realm and realm ~= "" then name = name .. "-" .. realm end
    learn(name, UnitLevel(unit))
end

local function learnGroup()
    for i = 1, GetNumGroupMembers() do
        local name, _, _, level = GetRaidRosterInfo(i)
        learn(name, level)
    end
end

local function learnGuild()
    for i = 1, GetNumGuildMembers() do
        local name, _, _, level = GetGuildRosterInfo(i)
        learn(name, level)
    end
end

-- The game fires GUILD_ROSTER_UPDATE in bursts and the loop walks the whole
-- guild: at most one run per GUILD_THROTTLE seconds, and a trailing run so the
-- last update is not lost.
local lastGuildRun, guildRunPending = -math.huge, false
local function learnGuildThrottled()
    local wait = lastGuildRun + GUILD_THROTTLE - GetTime()
    if wait <= 0 then
        lastGuildRun = GetTime()
        learnGuild()
    elseif not guildRunPending then
        guildRunPending = true
        C_Timer.After(wait, function()
            guildRunPending = false
            lastGuildRun = GetTime()
            learnGuild()
        end)
    end
end

local function learnFriends()
    for i = 1, C_FriendList.GetNumOnlineFriends() do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info then learn(info.name, info.level) end
    end
end

-- Forever flags new players; Blizzard shows it only in the newcomer channel.
-- Tea shows its newcomer icon (the one of the group finder's "newcomers
-- welcome") before the sender's name everywhere.
local NEWCOMER = "|A:newplayerchat-chaticon-newcomer:0:0|a"

-- The sender's chat flag ("NEWCOMER", "GM", ...): argument 6 of the chat
-- event, which the chat frame keeps in the line's extra data.
local function senderFlag(extra)
    local args = extra and extra[5]
    if type(args) == "table" then return args[6] end
end

-- |Hplayer:Name-Realm:...|h[Name]|h -> |Hplayer:...|h[60:Name]|h; the
-- newcomer icon goes before the first link, the sender's.
local function playerLevels(text, newcomer)
    local first = true
    return (text:gsub("(|Hplayer:([^:|]+)[^|]*|h)%[([^%]]+)(%]|h)", function(head, full, shown, tail)
        local level = levels[Ambiguate(full, "none")]
        local mark = first and newcomer and NEWCOMER or ""
        first = false
        if level then shown = level .. ":" .. shown end
        return head .. mark .. "[" .. shown .. tail
    end))
end

-- Rewriting each new line -------------------------------------------------------

-- Only what comes before the message body, up to the end of the sender's
-- link, is rewritten: "[Party]" or "[1. foo]" typed by a player stays as
-- typed. A line without a sender link has no body to protect.
local function rewrite(text, newcomer)
    local _, stop = text:find("|H[BN]*player:[^|]*|h%[[^%]]+%]|h")
    stop = stop or #text
    return playerLevels(shortChannels(text:sub(1, stop)), newcomer) .. text:sub(stop + 1)
end

local function onPush(_, entry)
    if type(entry) ~= "table" then return end
    local text = entry.message
    if type(text) ~= "string" or issecret(text) then return end
    local flag = senderFlag(entry.extraData)
    entry.message = rewrite(text, not issecret(flag) and flag == "NEWCOMER")
end

-- Copy window ---------------------------------------------------------------------

local copyFrame

local function makeCopyFrame()
    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    f:SetSize(750, 600)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:Hide()
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    local scroll = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -30)
    scroll:SetPoint("BOTTOMRIGHT", -30, 12)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetMaxLetters(0)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal)
    box:SetWidth(700)
    box:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(box)
    -- A font string resolves grammar escapes (|4hour:hours;) to plain text.
    local resolve = f:CreateFontString(nil, nil, "GameFontNormal")
    resolve:Hide()
    f.box, f.scroll, f.resolve = box, scroll, resolve
    return f
end

local function plain(f, line)
    f.resolve:SetText(line)
    local text = f.resolve:GetText() or ""
    return (text:gsub("|T[^|]+|t", ""):gsub("|A[^|]+|a", ""):gsub("|K[^|]+|k", "?"))
end

local function showCopy(cf)
    copyFrame = copyFrame or makeCopyFrame()
    local lines = {}
    for i = 1, cf:GetNumMessages() do
        local line = cf:GetMessageInfo(i)
        if type(line) == "string" and not issecret(line) then
            -- Some addons open a colour and never close it; in one shared
            -- text that colour would run into every later line.
            lines[#lines + 1] = plain(copyFrame, line) .. "|r"
        end
    end
    copyFrame.box:SetText(table.concat(lines, "\n"))
    copyFrame:Show()
    copyFrame.box:SetFocus()
    C_Timer.After(0, function()
        copyFrame.scroll:SetVerticalScroll(copyFrame.scroll:GetVerticalScrollRange() or 0)
    end)
end

-- Saving and restoring the chat ------------------------------------------------------

local loginClock -- GetTime() at PLAYER_LOGIN

-- Blizzard puts the time in front of event lines (option showTimestamps);
-- the same intro line would differ by it from one load to the next.
local function stampPattern()
    local fmt = C_CVar.GetCVar("showTimestamps")
    if not fmt or fmt == "none" then return nil end
    return "^" .. fmt:gsub("(%%?)(.)", function(pct, c)
        if pct == "%" then return c == "p" and "[AP]M" or "%d+" end
        return c:match("%w") and c or "%" .. c
    end)
end

-- The text a line is compared by if it is of an intro kind (an addon print,
-- the guild MOTD, a system line), else nil.
local function introText(e, stamp)
    local m = e.message
    if type(m) ~= "string" or issecret(m) then return nil end
    local event = e.extraData and e.extraData[4]
    if event ~= nil and not INTRO_EVENTS[event] then return nil end
    return stamp and m:gsub(stamp, "", 1) or m
end

-- An intro line of this load: of an intro kind, from its first seconds.
local function isIntro(e)
    return not e.teaRestored and loginClock and e.timestamp
        and e.timestamp <= loginClock + INTRO_WINDOW
end

-- Intro lines come again with every load. Not saved: an intro line that came
-- in the last load's intro as well (it comes fresh again), and a restored
-- line that this load's intro brought fresh (the old copy). An intro line
-- seen for the first time is saved like any other.
local function save()
    local now, clock = time(), GetTime()
    local stamp = stampPattern()
    local lastIntro, intro = chatDB.intro or {}, {}
    for _, cf in ipairs(chatFrames()) do
        local buffer = cf.historyBuffer
        for k = 1, buffer and buffer:GetNumElements() or 0 do
            local e = buffer:GetEntryAtIndex(k)
            local text = e and isIntro(e) and introText(e, stamp)
            if text then intro[text] = true end
        end
    end
    local function drop(e)
        local text = introText(e, stamp)
        if not text then return false end
        if e.teaRestored then return intro[text] == true end
        return isIntro(e) and lastIntro[text] == true
    end
    local frames = {}
    for _, cf in ipairs(chatFrames()) do
        local buffer = cf.historyBuffer
        local n = buffer and buffer:GetNumElements() or 0
        local lines = {}
        -- entry 1 is the newest; keep the newest SAVE_MAX, oldest first
        for k = math.min(n, SAVE_MAX), 1, -1 do
            local e = buffer:GetEntryAtIndex(k)
            local m = e and e.message
            if type(m) == "string" and not issecret(m) and not drop(e) then
                lines[#lines + 1] = { m = m, r = e.r, g = e.g, b = e.b,
                    e = e.extraData and e.extraData[4],
                    t = now - math.floor(clock - (e.timestamp or clock)) }
            end
        end
        if #lines > 0 then
            frames[cf:GetID()] = { name = GetChatWindowInfo(cf:GetID()), lines = lines }
        end
    end
    chatDB.saved = { at = now, frames = frames }
    chatDB.intro = intro
end

-- Restored lines go to the old end of the window (BackFillMessage), so they
-- sit before every line this load printed already. They skip onPush: save()
-- stored the text after the rewrite, so it is final.
local function restore()
    local saved = chatDB.saved
    chatDB.saved = nil
    if not saved or time() - saved.at > RESTORE_WITHIN then return end
    local now, clock = time(), GetTime()
    for id, f in pairs(saved.frames) do
        local cf = _G["ChatFrame" .. id]
        -- a window deleted and made anew in the same slot gets nothing
        if cf and GetChatWindowInfo(id) == f.name then
            local buffer = cf.historyBuffer
            -- newest first: each line goes before the ones already there
            for k = #f.lines, 1, -1 do
                local l = f.lines[k]
                local age = now - l.t
                if not (TALK[l.e] and age > TALK_MAX_AGE) then
                    local before = buffer:GetNumElements()
                    -- a failing call must not stop the other lines
                    local ok, err = pcall(cf.BackFillMessage, cf, l.m, l.r, l.g, l.b, nil, nil, nil, l.e)
                    if not ok then
                        geterrorhandler()(err)
                    elseif buffer:GetNumElements() == before then
                        break -- the window is full: older lines would not fit either
                    else
                        local entry = buffer:GetEntryAtIndex(before + 1) -- the oldest
                        entry.timestamp = clock - age -- fades by its own age
                        entry.teaRestored = true      -- not an intro line of this load
                    end
                end
            end
        end
    end
end

-- Setup ------------------------------------------------------------------------------

local hooked = {}

-- Blizzard shows the minimize button whenever a window is pulled out of the
-- dock; under a hidden parent it never appears. Reparenting is a method call,
-- not a write into Blizzard's tables, so nothing gets tainted.
local hidden = CreateFrame("Frame")
hidden:Hide()

local function setup(cf)
    if hooked[cf] then return end
    hooked[cf] = true
    applyFont(cf)
    if cf:GetMaxLines() < MAX_LINES then cf:SetMaxLines(MAX_LINES) end
    if cf.historyBuffer then hooksecurefunc(cf.historyBuffer, "PushFront", onPush) end
    local minimize = cf.buttonFrame and cf.buttonFrame.minimizeButton
    if minimize then minimize:SetParent(hidden) end
    local tab = _G[cf:GetName() .. "Tab"]
    if tab then
        tab:HookScript("OnClick", function() if IsShiftKeyDown() then showCopy(cf) end end)
    end
end

local function dropdown(category, key, label, choices, default, tooltip)
    local setting = Settings.RegisterProxySetting(category, "BoTea_" .. key, Settings.VarType.String,
        label, default,
        function() return db[key] or default end,
        function(value) db[key] = value ~= default and value or nil end)
    Settings.CreateDropdown(category, setting, function()
        local c = Settings.CreateControlTextContainer()
        for _, choice in ipairs(choices) do c:Add(choice[1], choice[2]) end
        return c:GetData()
    end, tooltip)
    setting:SetValueChangedCallback(function()
        for _, cf in ipairs(chatFrames()) do applyFont(cf) end
    end)
end

local function settings()
    local category = BoCore.settingsSection("Tea")
    dropdown(category, "font", "Chat font", FONTS, DEFAULT_FONT,
        "Font of every chat window; each window keeps its own size.")
    dropdown(category, "outline", "Chat outline", OUTLINES, DEFAULT_OUTLINE,
        "Outline of the chat font.")
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name ~= ADDON then return end
        TeaDB = type(TeaDB) == "table" and TeaDB or {}
        TeaChatDB = type(TeaChatDB) == "table" and TeaChatDB or {}
        db, chatDB = TeaDB, TeaChatDB
        settings()
        return
    end
    -- PLAYER_LOGIN: other addons are loaded now.
    loginClock = GetTime()
    if C_AddOns.IsAddOnLoaded("BasicChatMods") then
        chatDB.saved = nil
        print("|cff88ccffTea:|r BasicChatMods is on as well, so Tea stays off. "
            .. "Switch one of them off.")
        return
    end
    for _, cf in ipairs(chatFrames()) do setup(cf) end
    hooksecurefunc("FCF_OpenTemporaryWindow", function()
        for _, cf in ipairs(chatFrames()) do setup(cf) end
    end)
    for _, e in ipairs { "GROUP_ROSTER_UPDATE", "GUILD_ROSTER_UPDATE", "FRIENDLIST_UPDATE",
        "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT" } do
        frame:RegisterEvent(e)
    end
    frame:SetScript("OnEvent", function(_, e)
        if e == "PLAYER_LOGOUT" then save()
        elseif e == "GROUP_ROSTER_UPDATE" then learnGroup()
        elseif e == "GUILD_ROSTER_UPDATE" then learnGuildThrottled()
        elseif e == "FRIENDLIST_UPDATE" then learnFriends()
        elseif e == "PLAYER_TARGET_CHANGED" then learnUnit("target")
        elseif e == "UPDATE_MOUSEOVER_UNIT" then learnUnit("mouseover")
        elseif e == "PLAYER_LEVEL_UP" then C_Timer.After(1, function() learnUnit("player") end)
        end
    end)
    learn(UnitName("player"), UnitLevel("player"))
    learnGroup()
    if IsInGuild() then (C_GuildInfo and C_GuildInfo.GuildRoster or GuildRoster)() end
    C_FriendList.ShowFriends()
    restore()
end)
