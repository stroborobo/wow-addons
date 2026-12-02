-- Diva: chat by voice and controller in Forever. macOS dictation types into
-- the chat edit box; Diva does the rest:
-- - one binding opens the chat or sends it (no default key: bind it in the
--   key bindings),
-- - the channel follows your group when you join, leave or it turns into a raid,
-- - a keyword at the start ("party, ...", "whisper Kaal ...") picks the
--   channel when the message is sent, not while dictating: dictation types
--   letter by letter and WoW's own slash parsing would cut into it.
-- How dictation types into the box was measured with the Probe addon.
local ADDON, ns = ...

-- Options → AddOns → Bo's stuff: one shared page, a section per addon. The
-- first of these addons to load creates it, the others find it in
-- BoStuffSettings. Diva keeps its own copy of these settings lines on purpose:
-- it will move to its own repository and must not depend on the other addons.
-- An addon that outgrows its section gets its own subpage.
local function settingsSection(name)
    if not BoStuffSettings then
        local category, layout = Settings.RegisterVerticalLayoutCategory("Bo's stuff")
        Settings.RegisterAddOnCategory(category)
        BoStuffSettings = { category = category, layout = layout }
    end
    BoStuffSettings.layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
    return BoStuffSettings.category, BoStuffSettings.layout
end

-- Saves only what differs from the default: an untouched setting stays nil,
-- so a changed default still reaches it. Values equal to the default (which
-- Settings.RegisterAddOnSetting used to write on its own) are dropped.
local function booleanSetting(category, variable, key, tbl, name, default)
    if tbl[key] == default then tbl[key] = nil end
    local function get()
        if tbl[key] == nil then return default end
        return tbl[key]
    end
    local function set(value)
        if value == default then tbl[key] = nil else tbl[key] = value end
    end
    return Settings.RegisterProxySetting(category, variable, Settings.VarType.Boolean, name, default, get, set)
end

local db -- BoDivaDB: { enabled, recent = { whisper partners, newest first }, log = { sends, newest first },
         --   channel = { [characterGUID] = { type, target } } }
local owner = CreateFrame("Frame")
local MAX_RECENT = 20
-- Every send, so a mistake mid-encounter can be looked at later: about
-- 250 bytes each, written to disk only on /reload or logout.
local MAX_LOG = 500
local SURNAME_SEP = Constants.CharacterNameSeparatorConsts
    and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "

local function enabled()
    return db and db.enabled ~= false
end

local function say(msg)
    print("|cffff88ccDiva|r: " .. msg)
end

local function editBox()
    return DEFAULT_CHAT_FRAME.editBox
end

-- Binding: open the chat, or send what is in it (an empty box just closes).
-- No default key: the Diva Mac app sends a real shortcut, which is bound in
-- the key bindings, section "Diva".
BINDING_NAME_BODIVA_CHAT = "Open or send chat"
-- A controller combo that Telekin turns into a shortcut still reaches WoW
-- itself; unbound, CTRL-PADRSTICK falls back to PADRSTICK (jump). Binding
-- the combo to this do-nothing action stops that.
BINDING_NAME_BODIVA_BLOCK = "Block button (does nothing)"
-- When the binding last opened the box: the log keeps it next to the send
-- time, so a session recording can be cut into one clip per sentence. It
-- also marks the text as dictated: keywords and "cancel" apply only then,
-- so a message typed by hand ("party at 8?") goes where the box points.
local openedAt
function BoDiva_Chat()
    local box = ChatFrameUtil.GetActiveWindow()
    if box and box:HasFocus() then
        -- Retail's edit box has no SendMessage; its Enter handler does the same
        if box.SendMessage then box:SendMessage() else box:OnEnterPressed() end
    else
        -- after opening: activating a box closes the one active before,
        -- which clears the mark (below)
        ChatFrameUtil.OpenChat("")
        openedAt = time()
    end
end
-- A box closed without sending (Escape, a click elsewhere) is over: the
-- next message typed by hand must not count as dictated. A send reads the
-- mark first, WoW closes the box after it.
if ChatFrameUtil.DeactivateChat then
    hooksecurefunc(ChatFrameUtil, "DeactivateChat", function() openedAt = nil end)
end

-- Names to whisper, most relevant first: who I whispered with lately, my
-- group, friends, Battle.net friends' characters, guild.
local function fullUnitName(unit)
    local name, surname = UnitName(unit)
    if not name or issecretvalue(name) or issecretvalue(surname) then return nil end
    return (surname and surname ~= "") and (name .. SURNAME_SEP .. surname) or name
end

-- Players I targeted, soft-targeted or moused over, my target's target, who
-- buffed me, or who wrote in Say, Yell, emotes or a channel lately, newest
-- first, this session only: strangers I might whisper. Targeting counts
-- because friendly nameplates are usually off; the combat log would show
-- more, but Forever keeps it from addons.
local MAX_SPEAKERS = 100
local speakers = {}

local function pushFront(list, name, max)
    -- unit names can be secret for addons (instances, combat); comparing one fails
    if not name or issecretvalue(name) or name == "" then return end
    for i = #list, 1, -1 do
        if list[i] == name then table.remove(list, i) end
    end
    table.insert(list, 1, name)
    while #list > max do table.remove(list) end
end

-- Nameplates only exist for players in sight whose plates are shown (friendly
-- player plates are off by default in WoW).
local MAX_NAMEPLATES = 40

local function candidates()
    local list, seen = {}, {}
    local function add(name)
        if name and name ~= "" and not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end
    for _, name in ipairs(db.recent) do add(name) end
    -- never yourself: a whisper to yourself goes nowhere
    local function addUnit(unit)
        local me = UnitIsUnit(unit, "player")
        if issecretvalue(me) or not me then add(fullUnitName(unit)) end
    end
    if UnitIsPlayer("target") then addUnit("target") end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do addUnit(prefix .. i) end
    for i = 1, MAX_NAMEPLATES do
        local unit = "nameplate" .. i
        if UnitExists(unit) and UnitIsPlayer(unit) then addUnit(unit) end
    end
    for _, name in ipairs(speakers) do add(name) end
    for i = 1, C_FriendList.GetNumFriends() do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        add(info and info.name)
    end
    for i = 1, BNGetNumFriends() do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        local game = info and info.gameAccountInfo
        add(game and game.characterName)
    end
    if IsInGuild() then
        for i = 1, GetNumGuildMembers() do
            local name, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
            if online then add(name) end
        end
    end
    return list
end

-- Zone and continent names, fold -> name, for correcting dictated spellings.
-- Built once at login. TODO(perf): walks map IDs up to MAX_MAP_ID once; fine
-- at login, raise the bound if a client adds maps beyond it.
local MAX_MAP_ID = 3000
local terms = {}
local function buildTerms()
    for id = 1, MAX_MAP_ID do
        local info = C_Map.GetMapInfo(id)
        if info and info.name and info.name ~= ""
            and (info.mapType == Enum.UIMapType.Zone or info.mapType == Enum.UIMapType.Continent) then
            terms[ns.fold(info.name)] = info.name
        end
    end
end

-- Names for correcting what dictation hears as other words: names in my
-- active quests' titles and objectives, and NPCs I targeted, moused over or
-- talked to (newest first, this session). Quest names are rebuilt on the
-- next send after the quest log changed.
local MAX_NPCS = 50
local npcs = {}
local questNames, questsChanged = {}, true

local function rebuildQuestNames()
    questNames, questsChanged = {}, false
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        if info and not info.isHeader and info.questID then
            for _, name in ipairs(ns.namesIn(info.title or "")) do questNames[#questNames + 1] = name end
            for _, objective in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
                for _, name in ipairs(ns.namesIn(objective.text or "")) do questNames[#questNames + 1] = name end
            end
        end
    end
end

local function worldNames()
    if questsChanged then rebuildQuestNames() end
    local list = {}
    for _, name in ipairs(questNames) do list[#list + 1] = name end
    for _, name in ipairs(npcs) do list[#list + 1] = name end
    return list
end

-- In combat the game answers questions about some units ("targettarget")
-- with secret values; testing one raises an error, so such a unit is skipped.
local function seeNpc(unit, isPlayer)
    if not UnitExists(unit) then return end
    if isPlayer == nil then isPlayer = UnitIsPlayer(unit) end
    local name = UnitName(unit)
    if issecretvalue(isPlayer) or issecretvalue(name) then return end
    if not isPlayer then pushFront(npcs, name, MAX_NPCS) end
end

local function generalChannel()
    for i = 1, 20 do
        local id, name = GetChannelName(i)
        if id and id > 0 and name and name:lower():find("^general") then return id end
    end
end

-- The emote words the client itself knows (the ones /wave, /dance ... take):
-- hash_EmoteTokenList, filled when the chat frame is set up. Read once it
-- has entries.
local emoteWords
local function emoteTokens()
    if not emoteWords then
        local words = ns.emoteWords(hash_EmoteTokenList or {})
        if next(words) then emoteWords = words end
        return words
    end
    return emoteWords
end

-- Right before WoW sends: rewrite text and channel. Emptying the text makes
-- WoW send nothing, which is how a message Diva can't place stays unsent;
-- it is printed so nothing dictated is lost.
local function beforeSend(_, box)
    local original = box:GetText()
    if not enabled() then return end
    -- opened: when the binding opened the box, if it did; said: as dictated;
    -- keyword: what Diva recognized; sent, channel, to: what left, or
    -- refused: why nothing did. Filled in below, the table is shared.
    local entry = { time = time(), opened = openedAt, said = original }
    openedAt = nil
    -- Empty: the binding just closes the box. Logged when the binding had
    -- opened it, as dictation then typed nothing: the recording keeps a clip
    -- of what it missed.
    if original == "" and not entry.opened then return end
    table.insert(db.log, 1, entry)
    while #db.log > MAX_LOG do table.remove(db.log) end
    if original == "" then
        entry.refused = "empty"
        return
    end
    -- Links and colour codes are sent as they are: repairing "joined words"
    -- would cut into "|cnIQ4:...", and any rewrite could break the escape.
    if ns.hasEscape(original) then
        entry.sent, entry.channel = original, box:GetChatType()
        return
    end
    local text = ns.repairJoins(original)
    local dictated = entry.opened ~= nil
    local kind, rest
    if dictated then kind, rest = ns.parse(text) end
    local emote = dictated and ns.parseEmote(text, emoteTokens())
    if emote and emote.text then kind, rest = "EMOTE", emote.text end
    local function correct(message)
        return ns.correctNames(ns.correctTerms(message, terms), worldNames())
    end
    local function refuse(why)
        say(why .. " Not sent: " .. original)
        box:SetText("")
        entry.refused = why
    end
    entry.keyword = kind
    if dictated and ns.cancelled(text) then
        say("Cancelled. Not sent: " .. original)
        box:SetText("")
        entry.refused = "cancelled"
        return
    end
    if emote and emote.empty then return refuse("Emote what?") end
    if emote and emote.token then
        -- As the chat box does for /wave (ChatFrameEditBox.lua): the real
        -- emote at the target. The box parsed its text before this hook, so
        -- a "/wave" set here would go out as plain text; the box is emptied
        -- so nothing is sent. Its return value is "restricted".
        entry.keyword = "EMOTE"
        entry.sent, entry.channel = "/" .. emote.token:lower(), box:GetChatType()
        local perform = C_ChatInfo and C_ChatInfo.PerformEmote or DoEmote
        box:SetText("")
        if not perform then return refuse("This client has no emote function.") end
        if perform(emote.token, "") then return refuse("The emote is restricted now.") end
        return
    end
    if not kind then
        text = correct(text)
        if text ~= original then box:SetText(text) end
    elseif kind == "GENERAL" then
        local id = generalChannel()
        if not id then return refuse("You're not in General.") end
        box:SetChatType("CHANNEL")
        box:SetChannelTarget(id)
        box:SetText(correct(rest))
    elseif kind == "WHISPER" then
        local target, message, tiedA, tiedB
        local toTarget = ns.targetMessage(rest)
        if toTarget then
            if not UnitIsPlayer("target") then return refuse("Your target is no player.") end
            target, message = fullUnitName("target"), toTarget
        else
            local known = candidates()
            target, message, tiedA, tiedB = ns.resolveName(rest, known)
            if tiedA then
                entry.candidates = #known
                return refuse("Two names fit: " .. tiedA .. " and " .. tiedB .. ".")
            end
            if not target then
                -- for the log: was the name unknown, or known but too far off?
                entry.candidates = #known
                entry.nearest, entry.distance = ns.nearestName(rest, known)
            end
        end
        if not target then return refuse("Whom to whisper? No known name fits.") end
        box:SetChatType("WHISPER")
        box:SetTellTarget(target)
        box:SetText(correct(message))
    elseif kind == "REPLY" then
        local target, tellType = ChatFrameUtil.GetLastTellTarget()
        if not target then return refuse("Nobody to reply to.") end
        box:SetChatType(tellType or "WHISPER")
        box:SetTellTarget(target)
        box:SetText(correct(rest))
    else
        box:SetChatType(kind)
        box:SetText(correct(rest))
    end
    local final = ns.dropFinalPeriod(box:GetText())
    if final ~= box:GetText() then box:SetText(final) end
    entry.sent = box:GetText()
    entry.channel = box:GetChatType()
    if entry.channel == "WHISPER" or entry.channel == "BN_WHISPER" then
        entry.to = box:GetTellTarget()
    elseif entry.channel == "CHANNEL" then
        entry.to = box:GetChannelTarget()
    end
end

-- The channel follows my environment only: joining, leaving, the group
-- turning into a raid, entering an instance group. Others joining keep
-- whatever I picked. Leaving needs nothing: WoW falls back to Say itself.
local lastGroup
local function groupChannel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return "SAY"
end

local function followGroup()
    local channel = groupChannel()
    if channel == lastGroup then return end
    local first = lastGroup == nil
    lastGroup = channel
    if first or not enabled() then return end -- login is no change of mine
    local box = editBox()
    box:SetStickyType(channel)
    if not box:HasFocus() then
        box:SetChatType(channel)
        box:UpdateHeader()
    end
end

-- WoW starts every login and /reload in Say. So the channel is saved at
-- logout (which a /reload also fires) per character, by GUID (Forever's
-- UnitName gives only the first name), and set again at login. Unless the
-- group changed meanwhile: a saved group channel I'm no longer in gives way
-- to the one that fits now. Guild and channels aren't checked, as they may
-- not be known yet at login; a wrong one says so on send.
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true, SAY = true }

local function saveChannel()
    local guid = UnitGUID("player")
    if not (db and guid) then return end
    local box = editBox()
    local chatType = box:GetChatType()
    local saved = { type = chatType }
    if chatType == "WHISPER" or chatType == "BN_WHISPER" then
        saved.target = box:GetTellTarget()
    elseif chatType == "CHANNEL" then
        saved.target = box:GetChannelTarget()
    end
    db.channel = type(db.channel) == "table" and db.channel or {}
    db.channel[guid] = saved
end

local function restoreChannel()
    local saved = db.channel and db.channel[UnitGUID("player")]
    local chatType = saved and saved.type
    local isTell = chatType == "WHISPER" or chatType == "BN_WHISPER"
    -- a whisper saved without its partner has nobody to restore
    if not chatType or (isTell and not saved.target)
        or (GROUP_CHANNELS[chatType] and chatType ~= groupChannel()) then
        chatType = groupChannel()
        isTell = false
    end
    local box = editBox()
    box:SetChatType(chatType)
    box:SetStickyType(chatType)
    if isTell then
        box:SetTellTarget(saved.target)
    elseif chatType == "CHANNEL" then
        box:SetChannelTarget(saved.target)
    end
    box:UpdateHeader()
end

local function options()
    local category = settingsSection("Diva")
    local setting = booleanSetting(category, "BoDiva_enabled", "enabled", db, "Enabled", true)
    Settings.CreateCheckbox(category, setting,
        "Keywords pick the channel, the channel follows your group.")
end

local function seePlayer(unit)
    local isPlayer, isMe = UnitIsPlayer(unit), UnitIsUnit(unit, "player")
    if issecretvalue(isPlayer) or issecretvalue(isMe) then return end
    if isPlayer and not isMe then
        pushFront(speakers, fullUnitName(unit), MAX_SPEAKERS)
    else
        seeNpc(unit, isPlayer)
    end
end

-- Event -> units whose player, if any, I've now seen.
local SEEN_UNITS = {
    PLAYER_TARGET_CHANGED = { "target", "targettarget" },
    UNIT_TARGET = { "targettarget" }, -- registered for my target only
    UPDATE_MOUSEOVER_UNIT = { "mouseover" },
    PLAYER_SOFT_FRIEND_CHANGED = { "softfriend" },
}

-- Who cast a buff on me. The caster is only known when the game has a unit
-- for them (group, target, ...). While auras are secret (combat) an addon
-- reading them raises an error instead of getting a secret value, so it
-- skips then; pcall catches a single aura that is secret anyway.
local MAX_BUFFS = 40
local function seeBuffers()
    if C_Secrets.ShouldAurasBeSecret() then return end
    for i = 1, MAX_BUFFS do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or not aura then return end
        local source = aura.sourceUnit
        if source and not issecretvalue(source) then seePlayer(source) end
    end
end

-- Talking to an NPC: "npc" is whoever the quest or gossip window belongs to.
local NPC_EVENTS = { QUEST_DETAIL = true, QUEST_PROGRESS = true, QUEST_COMPLETE = true,
    QUEST_GREETING = true, GOSSIP_SHOW = true }

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        BoDivaDB = type(BoDivaDB) == "table" and BoDivaDB or {}
        db = BoDivaDB
        db.recent = type(db.recent) == "table" and db.recent or {}
        db.log = type(db.log) == "table" and db.log or {}
        options()
        EventRegistry:RegisterCallback("ChatFrame.OnEditBoxPreSendText", beforeSend, owner)
    elseif event == "PLAYER_LOGIN" then
        followGroup()
        buildTerms()
        -- a frame later, in case the chat frames set up their own Say after us
        if enabled() then C_Timer.After(0, restoreChannel) end
    elseif event == "PLAYER_LOGOUT" then
        saveChannel()
    elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_WHISPER_INFORM" then
        pushFront(db.recent, arg2, MAX_RECENT)
    elseif event:find("^CHAT_MSG_") then
        pushFront(speakers, arg2, MAX_SPEAKERS)
    elseif SEEN_UNITS[event] then
        for _, unit in ipairs(SEEN_UNITS[event]) do seePlayer(unit) end
    elseif event == "UNIT_AURA" then
        seeBuffers()
    elseif event == "QUEST_LOG_UPDATE" then
        questsChanged = true
    elseif NPC_EVENTS[event] then
        seeNpc("npc")
    else
        followGroup()
    end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "GROUP_ROSTER_UPDATE",
    "PLAYER_ENTERING_WORLD", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_SAY", "CHAT_MSG_YELL",
    "CHAT_MSG_EMOTE", "CHAT_MSG_CHANNEL", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
    "PLAYER_SOFT_FRIEND_CHANGED", "QUEST_LOG_UPDATE", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE",
    "QUEST_GREETING", "GOSSIP_SHOW" }) do
    frame:RegisterEvent(event)
end
frame:RegisterUnitEvent("UNIT_TARGET", "target")
frame:RegisterUnitEvent("UNIT_AURA", "player")
