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

local db -- BoDivaDB: { enabled = bool, recent = { full names, newest first } }
local owner = CreateFrame("Frame")
local DEFAULT_KEY = "CTRL-PADRSTICK" -- RT is Ctrl in Bo's ConsolePort setup; unbound
local MAX_RECENT = 20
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
function BoDiva_Chat()
    local box = ChatFrameUtil.GetActiveWindow()
    if box and box:HasFocus() then
        box:SendMessage()
    else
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
    if not name then return nil end
    return (surname and surname ~= "") and (name .. SURNAME_SEP .. surname) or name
end

local function candidates()
    local list, seen = {}, {}
    local function add(name)
        if name and name ~= "" and not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end
    for _, name in ipairs(db.recent) do add(name) end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do add(fullUnitName(prefix .. i)) end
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
        for i = 1, GetNumGuildMembers() do add((GetGuildRosterInfo(i))) end
    end
    return list
end

local function remember(name)
    if not name or name == "" then return end
    for i = #db.recent, 1, -1 do
        if db.recent[i] == name then table.remove(db.recent, i) end
    end
    table.insert(db.recent, 1, name)
    while #db.recent > MAX_RECENT do table.remove(db.recent) end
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
    if not enabled() then return end
    local original = box:GetText()
    local text = ns.repairJoins(original)
    local kind, rest = ns.parse(text)
    local function refuse(why)
        say(why .. " Not sent: " .. original)
        box:SetText("")
    end
    if not kind then
        if text ~= original then box:SetText(text) end
    elseif kind == "GENERAL" then
        local id = generalChannel()
        if not id then return refuse("You're not in General.") end
        box:SetChatType("CHANNEL")
        box:SetChannelTarget(id)
        box:SetText(rest)
    elseif kind == "WHISPER" then
        local target, message = ns.resolveName(rest, candidates())
        if not target then return refuse("Whom to whisper? No known name fits.") end
        box:SetChatType("WHISPER")
        box:SetTellTarget(target)
        box:SetText(message)
    elseif kind == "REPLY" then
        local target, tellType = ChatFrameUtil.GetLastTellTarget()
        if not target then return refuse("Nobody to reply to.") end
        box:SetChatType(tellType or "WHISPER")
        box:SetTellTarget(target)
        box:SetText(rest)
    else
        box:SetChatType(kind)
        box:SetText(rest)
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
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        BoDivaDB = type(BoDivaDB) == "table" and BoDivaDB or {}
        db = BoDivaDB
        db.recent = type(db.recent) == "table" and db.recent or {}
        options()
        EventRegistry:RegisterCallback("ChatFrame.OnEditBoxPreSendText", beforeSend, owner)
    elseif event == "PLAYER_LOGIN" then
        applyBinding()
        followGroup()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingBinding then applyBinding() end
    elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_WHISPER_INFORM" then
        remember(arg2)
    else
        followGroup()
    end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE",
    "PLAYER_ENTERING_WORLD", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM" }) do
    frame:RegisterEvent(event)
end
