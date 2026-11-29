-- Fluffy: per character, remember the summoned companion pet and summon it
-- again when it went missing (zoning, death, taxi, stealth). A pet Bo
-- dismisses stays dismissed until they summon one again.

local THROTTLE = 3        -- seconds between restore attempts
local ZONING_GRACE = 10   -- seconds after a loading screen in which a lost pet counts as lost, not dismissed

local state             -- this character's entry: { guid = petGUID|nil, dismissed = bool }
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

-- BoFluffyDB: enabled (false when switched off, account-wide) and
-- characters, one entry per character (BoCore.characterStore). The entries
-- used to sit at the top level beside enabled, so every table found there
-- is one and moves over once.
local function moveCharacters(db)
    db.characters = type(db.characters) == "table" and db.characters or {}
    for key, value in pairs(db) do
        if key ~= "characters" and type(value) == "table" then
            db.characters[key] = db.characters[key] or value
            db[key] = nil
        end
    end
end

-- Stays nil until the character has a GUID.
local function loadState()
    state = BoCore.characterStore(BoFluffyDB, "characters")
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
        BoFluffyDB = type(BoFluffyDB) == "table" and BoFluffyDB or {}
        moveCharacters(BoFluffyDB)
        loadState()
        local category = BoCore.settingsSection("Fluffy")
        local enabled = BoCore.booleanSetting(category, "BoFluffy_enabled", "enabled",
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

local function printStatus()
    local name = state.guid and select(8, C_PetJournal.GetPetInfoByPetID(state.guid))
    print(("Fluffy: %s%s"):format(name or "no pet remembered",
        state.dismissed and " (dismissed, stays away)" or ""))
end

-- By hand, for when the game's own vanish was read as a dismiss: no pet out
-- summons the remembered one and lets restore() keep it; a pet out is
-- dismissed through the journal, so the hooks record the intent.
local function togglePet()
    local out = C_PetJournal.GetSummonedPetGUID()
    if out then
        C_PetJournal.DismissSummonedPet(out) -- the pet's GUID is required
    elseif not state.guid then
        print("Fluffy: no pet remembered")
    elseif not (canSummon() and C_PetJournal.PetIsSummonable(state.guid)) then
        print("Fluffy: cannot summon the pet right now")
    else
        state.dismissed = false
        restoring = true -- our own summon, not a toggle-off of the pet that is out
        C_PetJournal.SummonPetByGUID(state.guid)
        restoring = false
    end
end

SLASH_BOFLUFFY1 = "/fluffy"
SlashCmdList.BOFLUFFY = function(arg)
    if not state then return end
    if arg == "pet" then togglePet() else printStatus() end
end
