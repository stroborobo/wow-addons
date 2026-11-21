-- Fluffy: per character, remember the summoned companion pet and summon it
-- again when it went missing (zoning, death, taxi, stealth). A pet Bo
-- dismisses stays dismissed until they summon one again.

local THROTTLE = 3        -- seconds between restore attempts
local ZONING_GRACE = 10   -- seconds after a loading screen in which a lost pet counts as lost, not dismissed

local state             -- BoFluffyDB[characterGUID]: { guid = petGUID|nil, dismissed = bool }
local current           -- pet GUID out right now, as of the last check
local dismissIntent     -- set by the dismiss hooks before the pet vanishes
local restoring         -- our own SummonPetByGUID call is running
local lastAttempt = 0
local lastLoading = 0

-- The pet went away without Bo dismissing it: the game took it.
local function lostByGame()
    return GetTime() - lastLoading < ZONING_GRACE
        or UnitOnTaxi("player") or UnitIsDeadOrGhost("player")
        or IsStealthed() or IsMounted()
        or UnitHasVehicleUI("player") or IsPossessBarVisible()
        or HasVehicleActionBar()
end

local function canSummon()
    return not (InCombatLockdown() or IsMounted() or IsFlying() or IsFalling()
        or UnitOnTaxi("player") or UnitIsDeadOrGhost("player") or IsStealthed()
        or UnitHasVehicleUI("player") or IsPossessBarVisible()
        or HasVehicleActionBar()
        or UnitCastingInfo("player") or UnitChannelInfo("player"))
end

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

local function check()
    local now = C_PetJournal.GetSummonedPetGUID()
    if now then
        state.guid, state.dismissed = now, false
    elseif current then
        -- Action-bar clicks on a pet bypass the Lua hooks, so a vanish the
        -- game doesn't explain counts as a dismiss: a wrong guess costs one
        -- manual summon, the other way round would summon against Bo's will.
        if dismissIntent or not lostByGame() then state.dismissed = true end
    end
    current, dismissIntent = now, nil
end

local function restore()
    if BoFluffyDB.enabled == false then return end -- off on the options page; tracking goes on
    if not state.guid or state.dismissed or current then return end
    if GetTime() - lastAttempt < THROTTLE or not canSummon() then return end
    if not C_PetJournal.PetIsSummonable(state.guid) then return end
    lastAttempt = GetTime()
    restoring = true
    C_PetJournal.SummonPetByGUID(state.guid)
    restoring = false
end

hooksecurefunc(C_PetJournal, "DismissSummonedPet", function() dismissIntent = true end)
hooksecurefunc(C_PetJournal, "SummonPetByGUID", function(guid)
    -- Summoning the pet that is out toggles it off (journal menu, /dismisspet).
    if not restoring and guid and guid == current then dismissIntent = true end
end)

-- Keyed by the character's GUID, not name and realm: Forever's UnitName gives
-- only the first name, and GetRealmName is empty early in the login, which
-- split one character into "Gelmni-" and "Gelmni-<realm>". The old entry
-- moves over once, the one with the full realm first. Stays nil until the
-- character has a GUID.
local function loadState()
    local guid = UnitGUID("player")
    if not guid then return end
    if not BoFluffyDB[guid] then
        local name = UnitName("player")
        for _, old in ipairs({ name .. "-" .. GetRealmName(), name .. "-" }) do
            if old ~= guid and type(BoFluffyDB[old]) == "table" then
                BoFluffyDB[guid] = BoFluffyDB[guid] or BoFluffyDB[old]
                BoFluffyDB[old] = nil
            end
        end
    end
    BoFluffyDB[guid] = BoFluffyDB[guid] or { dismissed = false }
    state = BoFluffyDB[guid]
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("LOADING_SCREEN_DISABLED")
f:RegisterEvent("COMPANION_UPDATE")
f:RegisterEvent("PLAYER_STARTED_MOVING")
f:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" then
        if arg ~= "Bo_Fluffy" then return end
        BoFluffyDB = BoFluffyDB or {}
        loadState()
        -- Options → AddOns → Fluffy; account-wide, next to the per-character keys
        local category = settingsSection("Fluffy")
        local enabled = booleanSetting(category, "BoFluffy_enabled", "enabled",
            BoFluffyDB, "Enabled", true)
        Settings.CreateCheckbox(category, enabled, "Brings back the companion pet you summoned last.")
            elseif not state and (loadState() or not state) then
        return
    elseif event == "PLAYER_ENTERING_WORLD" or event == "LOADING_SCREEN_DISABLED" then
        lastLoading = GetTime()
        current = C_PetJournal.GetSummonedPetGUID()
    elseif event == "COMPANION_UPDATE" then
        if arg == nil or arg == "CRITTER" then
            -- The summoned GUID can lag the event; read it a moment later.
            C_Timer.After(0.5, check)
        end
    elseif event == "PLAYER_STARTED_MOVING" then
        restore()
    end
end)

SLASH_BOFLUFFY1 = "/fluffy"
SlashCmdList.BOFLUFFY = function()
    if not state then return end
    local name = state.guid and select(8, C_PetJournal.GetPetInfoByPetID(state.guid))
    print(("Fluffy: %s%s"):format(name or "no pet remembered",
        state.dismissed and " (dismissed, stays away)" or ""))
end
