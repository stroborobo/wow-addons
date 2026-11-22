-- Déjà-vu: the friend and ignore lists are the same on every character of the
-- account, friend notes included. WoW keeps both per character; Battle.net
-- friends are account-wide already and not touched.
--
-- BoDejaVuDB holds the account's lists. Each character syncs against them
-- whenever its own list reports in (login, and every change after):
--   * on the character, not in the account list: new here, added to it, with
--     this character as its source (kept, so it is known later who met whom)
--   * in the account list, not on the character: added here
--   * gone from the character since its last sync: removed by me, so removed
--     everywhere; the account list keeps it as removed, else the next
--     character would bring it back
--   * a note changed here since the last sync wins; otherwise the account's
--     note is written here
-- Friends are told apart by GUID, so a renamed friend stays the same entry;
-- they are added by name, as AddFriend takes nothing else. The ignore list
-- reports only names.
--
-- Forever only (one realm for everyone, names with surname), so entries
-- carry no realm. TODO(feat): key by realm too if this loads in a client
-- with several realms.
local ADDON = ...

local PREFIX = "|cffbb99ffDéjà-vu:|r "
local PENDING = 30 -- seconds an add of ours may take to show before it is tried again

local db -- BoDejaVuDB: { friends = { [key] = entry }, ignores = { [key] = entry },
         --   seen = { [characterGUID] = { friends = { [key] = notes|true }, ignores = ... } },
         --   options = { friends = bool, ignores = bool } }
         -- entry: { name, notes, source = { guid, name, time }, removed = time }

local function say(msg) print(PREFIX .. msg) end

-- The lists, each read into key -> { name, notes }. read returns nil while
-- the list hasn't reported in yet this session, so an empty answer before
-- the server sent it never counts as "all removed".
local lists = {
    friends = {
        event = "FRIENDLIST_UPDATE",
        read = function()
            local out = {}
            for i = 1, C_FriendList.GetNumFriends() do
                local info = C_FriendList.GetFriendInfoByIndex(i)
                if info and info.guid and info.name then
                    out[info.guid] = { name = info.name, notes = info.notes or "" }
                end
            end
            return out
        end,
        add = function(e) C_FriendList.AddFriend(e.name, e.notes ~= "" and e.notes or nil) end,
        remove = function(e) C_FriendList.RemoveFriend(e.name) end,
        setNotes = function(e) C_FriendList.SetFriendNotes(e.name, e.notes or "") end,
        full = ERR_FRIEND_LIST_FULL,
        label = "friends",
    },
    ignores = {
        event = "IGNORELIST_UPDATE",
        read = function()
            local out = {}
            for i = 1, C_FriendList.GetNumIgnores() do
                local name = C_FriendList.GetIgnoreName(i)
                if name then out[name:lower()] = { name = name } end
            end
            return out
        end,
        add = function(e) C_FriendList.AddIgnore(e.name) end,
        remove = function(e) C_FriendList.DelIgnore(e.name) end,
        full = ERR_IGNORE_FULL,
        label = "ignored players",
    },
}

local reported = {} -- list name -> true once a list event came this session
local own = {}      -- list name -> true once its own event came this session
local pending = { friends = {}, ignores = {} } -- key -> time of our add

local function enabled(name)
    return db.options[name] ~= false
end

local function sync(name)
    local guid = UnitGUID("player")
    if not (db and guid and reported[name] and enabled(name)) then return end
    local list = lists[name]
    local current = list.read()
    local account = db[name]
    db.seen[guid] = db.seen[guid] or {}
    local seen = db.seen[guid][name] -- nil: first sync of this character
    local now = time()
    -- An empty list where the last sync saw entries, before the list's own
    -- event came, is taken as not loaded yet, not as everything removed.
    local loaded = own[name] or next(current) ~= nil or not seen or next(seen) == nil

    for key, here in pairs(current) do
        pending[name][key] = nil
        local entry = account[key]
        local wasHere = seen and seen[key] ~= nil
        if not entry then
            account[key] = { name = here.name, notes = here.notes,
                source = { guid = guid, name = UnitName("player"), time = now } }
        elseif entry.removed and not wasHere then
            entry.removed = nil -- added again by me, here
            entry.name, entry.notes = here.name, here.notes
        elseif entry.removed then
            list.remove(entry)  -- removed on another character
        else
            entry.name = here.name -- follows a rename
            if list.setNotes and here.notes ~= entry.notes then
                if wasHere and seen[key] ~= here.notes then
                    entry.notes = here.notes -- changed here
                else
                    list.setNotes(entry)
                end
            end
        end
    end

    for key, entry in pairs(account) do
        if not current[key] and not entry.removed then
            if seen and seen[key] ~= nil then
                if loaded then entry.removed = now end -- removed by me, here
            elseif not pending[name][key] or now - pending[name][key] > PENDING then
                pending[name][key] = now
                list.add(entry)
            end
        end
    end

    local snapshot = {}
    for key, here in pairs(current) do snapshot[key] = here.notes or true end
    if loaded then db.seen[guid][name] = snapshot end
end

-- Settings: Options → AddOns → Bo's stuff, one section per addon (the same
-- few lines are in each of Bo's addons; they share no library).
local function settingsSection(sectionName)
    if not BoStuffSettings then
        local category, layout = Settings.RegisterVerticalLayoutCategory("Bo's stuff")
        Settings.RegisterAddOnCategory(category)
        BoStuffSettings = { category = category, layout = layout }
    end
    BoStuffSettings.layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(sectionName))
    return BoStuffSettings.category, BoStuffSettings.layout
end

-- Saves only what differs from the default: an untouched setting stays nil,
-- so a changed default still reaches it.
local function booleanSetting(category, variable, key, tbl, label, default)
    if tbl[key] == default then tbl[key] = nil end
    local function get()
        if tbl[key] == nil then return default end
        return tbl[key]
    end
    local function set(value)
        if value == default then tbl[key] = nil else tbl[key] = value end
    end
    return Settings.RegisterProxySetting(category, variable, Settings.VarType.Boolean, label, default, get, set)
end

local function options()
    local category = settingsSection("Déjà-vu")
    for _, item in ipairs({
        { "friends", "Share friends", "Friends and their notes are the same on every character." },
        { "ignores", "Share ignore list", "Ignored players are the same on every character." },
    }) do
        local key, label, tooltip = item[1], item[2], item[3]
        local setting = booleanSetting(category, "BoDejaVu_" .. key, key, db.options, label, true)
        Settings.CreateCheckbox(category, setting, tooltip)
        -- switched off: this character's next sync starts fresh, so what
        -- changed meanwhile is taken as new, not as removed
        setting:SetValueChangedCallback(function(_, value)
            local guid = UnitGUID("player")
            if not value and guid and db.seen[guid] then db.seen[guid][key] = nil end
            if value then sync(key) end
        end)
    end
end

-- A full list drops what doesn't fit; say which, as it won't show otherwise.
local function listFull(name)
    local missing = {}
    local current = lists[name].read()
    for key, entry in pairs(db[name]) do
        if not entry.removed and not current[key] then missing[#missing + 1] = entry.name end
    end
    table.sort(missing)
    say(string.format("|cffff6666%s list full|r, missing here: %s", lists[name].label,
        table.concat(missing, ", ")))
end

local warned = {}
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("FRIENDLIST_UPDATE")
frame:RegisterEvent("IGNORELIST_UPDATE")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        BoDejaVuDB = type(BoDejaVuDB) == "table" and BoDejaVuDB or {}
        db = BoDejaVuDB
        for _, key in ipairs({ "friends", "ignores", "seen", "options" }) do
            db[key] = type(db[key]) == "table" and db[key] or {}
        end
        options()
    elseif event == "PLAYER_LOGIN" then
        C_FriendList.ShowFriends() -- asks the server for both lists
    elseif event == "CHAT_MSG_SYSTEM" then
        for name, list in pairs(lists) do
            if arg1 == list.full and not warned[name] then
                warned[name] = true
                C_Timer.After(1, function() listFull(name) end)
            end
        end
    else
        -- FRIENDLIST_UPDATE may bring the ignore list as well (whether
        -- IGNORELIST_UPDATE comes at login is unknown), so it counts for both
        for name, list in pairs(lists) do
            if list.event == event or event == "FRIENDLIST_UPDATE" then
                reported[name] = true
                own[name] = own[name] or list.event == event
                sync(name)
            end
        end
    end
end)
