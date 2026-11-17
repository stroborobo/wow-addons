-- Diva: chat by voice and controller in Forever. macOS dictation types into
-- the chat edit box; Diva does the rest:
-- - one binding opens the chat or sends it (RT + right stick click by default),
-- - the channel follows my group when I join, leave or it turns into a raid,
-- - a keyword at the start ("party, ...", "whisper Kaal ...") picks the
--   channel when the message is sent, not while dictating: dictation types
--   letter by letter and WoW's own slash parsing would cut into it.
-- Measured with Probe on 15 November (Diva note in the vault).
local ADDON, ns = ...

-- Options → AddOns → Bo's stuff: one shared page, a section per addon. The
-- first of Bo's addons to load creates it, the others find it in
-- BoStuffSettings. The same few lines are in each of Bo's addons; they share
-- no library. An addon that outgrows its section gets its own subpage.
local function settingsSection(name)
    if not BoStuffSettings then
        local category, layout = Settings.RegisterVerticalLayoutCategory("Bo's stuff")
        Settings.RegisterAddOnCategory(category)
        BoStuffSettings = { category = category, layout = layout }
    end
    BoStuffSettings.layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
    return BoStuffSettings.category, BoStuffSettings.layout
end

local db -- BoDivaDB: { enabled, remindRecording, recent = { whisper partners, newest first }, log = { sends, newest first } }
local owner = CreateFrame("Frame")
local DEFAULT_KEY = "CTRL-PADRSTICK" -- RT is Ctrl in Bo's ConsolePort setup; unbound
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
BINDING_HEADER_BODIVA = "Diva"
BINDING_NAME_BODIVA_CHAT = "Open or send chat"
-- When the binding last opened the box: the log keeps it next to the send
-- time, so a session recording can be cut into one clip per sentence.
local openedAt
function BoDiva_Chat()
    local box = ChatFrameUtil.GetActiveWindow()
    if box and box:HasFocus() then
        box:SendMessage()
    else
        openedAt = time()
        ChatFrameUtil.OpenChat("")
    end
end

-- The default button is an override: not saved in my bindings, gone when
-- Diva is off. Overrides can't change in combat, so it waits for the end.
local pendingBinding = false
local function applyBinding()
    if InCombatLockdown() then
        pendingBinding = true
        return
    end
    pendingBinding = false
    ClearOverrideBindings(owner)
    if enabled() then
        SetOverrideBinding(owner, true, DEFAULT_KEY, "BODIVA_CHAT")
    end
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
    if UnitIsPlayer("target") then add(fullUnitName("target")) end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do add(fullUnitName(prefix .. i)) end
    for i = 1, MAX_NAMEPLATES do
        local unit = "nameplate" .. i
        if UnitExists(unit) and UnitIsPlayer(unit) then add(fullUnitName(unit)) end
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

local function seeNpc(unit)
    if UnitExists(unit) and not UnitIsPlayer(unit) then pushFront(npcs, UnitName(unit), MAX_NPCS) end
end

local function generalChannel()
    for i = 1, 20 do
        local id, name = GetChannelName(i)
        if id and id > 0 and name and name:lower():find("^general") then return id end
    end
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
    local text = ns.repairJoins(original)
    local kind, rest = ns.parse(text)
    local function correct(message)
        return ns.correctNames(ns.correctTerms(message, terms), worldNames())
    end
    local function refuse(why)
        say(why .. " Not sent: " .. original)
        box:SetText("")
        entry.refused = why
    end
    entry.keyword = kind
    if ns.cancelled(text) then
        box:SetText("")
        entry.refused = "cancelled"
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
        local target, message
        local toTarget = ns.targetMessage(rest)
        if toTarget then
            if not UnitIsPlayer("target") then return refuse("Your target is no player.") end
            target, message = fullUnitName("target"), toTarget
        else
            local known = candidates()
            target, message = ns.resolveName(rest, known)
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

local function options()
    local category = settingsSection("Diva")
    local setting = Settings.RegisterAddOnSetting(category, "BoDiva_enabled", "enabled", db,
        Settings.VarType.Boolean, "Enabled", true)
    setting:SetValueChangedCallback(applyBinding)
    Settings.CreateCheckbox(category, setting,
        "Keywords pick the channel, the channel follows your group, RT + right stick opens or sends the chat.")
    local remind = Settings.RegisterAddOnSetting(category, "BoDiva_remindRecording", "remindRecording", db,
        Settings.VarType.Boolean, "Remind to record", true)
    Settings.CreateCheckbox(category, remind,
        "At login, remind me to start tools/diva-live.sh record, which collects test audio for speech recognizers.")
end

-- Test audio is recorded outside the game (tools/diva-live.sh); easy to
-- forget, so login says it loudly, in the middle of the screen and in chat.
-- Delayed: right at login the screen is still busy loading.
local REMIND_DELAY = 8
local function remindRecording()
    if not enabled() or db.remindRecording == false then return end
    C_Timer.After(REMIND_DELAY, function()
        local text = "Diva: start the recording - tools/diva-live.sh record"
        RaidWarningUtil.AddMessage(text, ChatTypeInfo.RAID_WARNING, 15)
        say("|cffffff00Recording reminder:|r start |cffffff00tools/diva-live.sh record|r now, "
            .. "after playing /reload, then cut and review. Off: Options, Bo's stuff, Diva.")
    end)
end

local function seePlayer(unit)
    if UnitIsPlayer(unit) and not UnitIsUnit(unit, "player") then
        pushFront(speakers, fullUnitName(unit), MAX_SPEAKERS)
    else
        seeNpc(unit)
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
        applyBinding()
        followGroup()
        buildTerms()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingBinding then applyBinding() end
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
    elseif event == "PLAYER_ENTERING_WORLD" then
        if arg1 then remindRecording() end -- initial login, not /reload or zoning
        followGroup()
    else
        followGroup()
    end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE",
    "PLAYER_ENTERING_WORLD", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "CHAT_MSG_SAY", "CHAT_MSG_YELL",
    "CHAT_MSG_EMOTE", "CHAT_MSG_CHANNEL", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
    "PLAYER_SOFT_FRIEND_CHANGED", "QUEST_LOG_UPDATE", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE",
    "QUEST_GREETING", "GOSSIP_SHOW" }) do
    frame:RegisterEvent(event)
end
frame:RegisterUnitEvent("UNIT_TARGET", "target")
frame:RegisterUnitEvent("UNIT_AURA", "player")
