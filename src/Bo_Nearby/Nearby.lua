-- Nearby: a small bar that shows which crafting stations (Cooking Fire,
-- Anvil, Forge) are in range right now, as icons like the buff bar, so
-- finding one doesn't need the professions window open while walking. Only
-- stations of the character's own professions show. A state, not a
-- notification: no sound, no message.
--
-- The game tells only through a recipe's requirements: a recipe that needs a
-- station reports `met` while one is in range, also with the window closed
-- and right after login (seen with a probe in the game). So the addon keeps
-- one recipe per station and checks them once a second.
-- IsNearProfessionSpellFocus would be shorter but flaps at the edge of the
-- range; spell usability, tooltip and soft interact never showed a station
-- (same probe).
--
-- The bar can be dragged while unlocked (the "Unlock bar" option);
-- where it ends up is still being tried out, so it isn't fixed in the code.

local POLL = 1     -- seconds
local HOLD = 3     -- seconds an icon stays after its station left range: the edge flickers (Anvil)
local SIZE = 32    -- icon size
local GAP = 4

-- What Probe collected on 14 Nov, so a station counts from the first login:
-- the client lists recipes at the first login of a session, not after a
-- /reload (inferred: Nearby started empty after a reload and stayed silent).
local KNOWN = {
    ["Anvil"] = 11454, ["Black Anvil"] = 460460, ["Black Forge"] = 14891,
    ["Cooking Fire"] = 20626, ["Forge"] = 1213638, ["Icebellow Anvil"] = 28242,
    ["Iron Oven"] = 1250158, ["Master Forge"] = 1252346,
    ["Molten Foundry"] = 1306126, ["Moonwell"] = 18560,
    ["Radiant Forge"] = 1224633, ["Spinning Wheel"] = 26086,
    ["Loom"] = 18455, ["Crusader's Loom"] = 1224610,
    ["Arcane Forge"] = 1249154,
}

-- How each station shows, and which professions use it. A station serves
-- several professions (the Anvil Blacksmithing and Engineering), so this
-- can't come from the one recipe Nearby checks. Professions from the game
-- data (wago, build 70888: recipes needing the focus, by skill line); icons
-- picked by Bo: the old Basic Campfire spell for fires, Blacksmithing (an
-- anvil) for anvils, Smelting for forges, since most forge recipes smelt.
-- A station not listed here shows with a question mark and no filter.
local FIRE, ANVIL, SMELT, OVEN = 135805, 136241, 135811, 629055
-- Icons of Forever's camping spells that place the station (wago, build
-- 70888: SpellName and SpellMisc, e.g. 1263031 Tanning Rack). Wheel, Loom
-- and Arcane Forge: spells 1263032, 1263080, 1263082 (build 71139). No spell
-- places the Crusader's Loom, so it uses the Loom icon like the Crusader's
-- Tanning Rack uses the rack's.
local RACK, SEWING, LAB, FERMENTER = 4559256, 3622223, 4777830, 3566827
local WHEEL, LOOM, ARCANE_FORGE = 4777839, 2067081, 3622205
local MASTER_FORGE, FOUNDRY = 4374708, 5931157
local STATIONS = {
    ["Cooking Fire"]    = { icon = FIRE,  label = "Fire",    use = { "Cooking" } },
    ["Iron Oven"]       = { icon = OVEN,  label = "Oven",    use = { "Cooking" } },
    ["Anvil"]           = { icon = ANVIL, label = "Anvil",   use = { "Blacksmithing", "Engineering" } },
    ["Black Anvil"]     = { icon = ANVIL, label = "Anvil",   use = { "Blacksmithing", "Engineering" } },
    ["Icebellow Anvil"] = { icon = ANVIL, label = "Anvil",   use = { "Blacksmithing" } },
    ["Forge"]           = { icon = SMELT, label = "Forge",   use = { "Mining", "Engineering" } },
    ["Black Forge"]     = { icon = SMELT, label = "Forge",   use = { "Mining", "Enchanting" } },
    ["Radiant Forge"]   = { icon = SMELT, label = "Forge",   use = { "Blacksmithing" } },
    ["Master Forge"]    = { icon = MASTER_FORGE, label = "Forge",   use = { "Blacksmithing" } },
    ["Molten Foundry"]  = { icon = FOUNDRY, label = "Foundry", use = { "Mining" } },
    ["Tanning Rack"]    = { icon = RACK,  label = "Rack",    use = { "Leatherworking" } },
    ["Crusader's Tanning Rack"] = { icon = RACK, label = "Rack", use = { "Leatherworking" } },
    ["Sewing Machine"]  = { icon = SEWING, label = "Sewing", use = { "Tailoring" } },
    ["Spinning Wheel"]  = { icon = WHEEL, label = "Wheel",   use = { "Tailoring" } },
    ["Loom"]            = { icon = LOOM,  label = "Loom",    use = { "Tailoring" } },
    ["Crusader's Loom"] = { icon = LOOM,  label = "Loom",    use = { "Tailoring" } },
    ["Arcane Forge"]    = { icon = ARCANE_FORGE, label = "Arcane", use = { "Enchanting" } },
    ["Alchemy Lab"]     = { icon = LAB,   label = "Lab",     use = { "Alchemy" } },
    -- Forever's Ghost Dye (an Alchemy recipe, 11473) asks for it
    ["Fermenter"]       = { icon = FERMENTER, label = "Fermenter", use = { "Alchemy" } },
    -- Mooncloth (18560) asks for it; no moonwell icon exists, Bo picked Mana Gain
    ["Moonwell"]        = { icon = 237551, label = "Moonwell", use = { "Tailoring" } },
}

local TSU = C_TradeSkillUI
local db          -- BoNearbyDB: { stations = {name -> recipe ID}, point = {...} or nil: default place }
local lastSeen = {} -- station name -> GetTime() of the last check that found it in range
local scanned = {}  -- recipe IDs collect() has read; a recipe's requirements don't change
local unlocked = false

local function collect()
    local ok, ids = pcall(TSU.GetAllRecipeIDs or TSU.GetFilteredRecipeIDs)
    if not ok or type(ids) ~= "table" then return end
    for _, id in ipairs(ids) do
        if not scanned[id] then
            local okR, reqs = pcall(TSU.GetRecipeRequirements, id)
            if okR and type(reqs) == "table" then
                scanned[id] = true
                for _, r in ipairs(reqs) do
                    if r.type == Enum.RecipeRequirementType.SpellFocus and not db.stations[r.name] then
                        db.stations[r.name] = id
                    end
                end
            end
        end
    end
end

-- true or false; nil when the recipe gives no answer
local function met(name, id)
    local ok, reqs = pcall(TSU.GetRecipeRequirements, id)
    for _, r in ipairs(ok and reqs or {}) do
        if r.name == name then return r.met end
    end
end

-- The character's professions by name. Recomputed on SKILL_LINES_CHANGED.
local own = {}
local function readProfessions()
    wipe(own)
    for _, index in pairs({ GetProfessions() }) do
        local name = GetProfessionInfo(index)
        if name then own[name] = true end
    end
end

-- Whether this character has a use for the station. An empty profession
-- list (GetProfessions is in the UI source for this client but untested
-- in the game) counts as yes: showing too much
-- beats an empty bar.
local function useful(info)
    if not info or next(own) == nil then return true end
    for _, prof in ipairs(info.use) do
        if own[prof] then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Bar

local bar = CreateFrame("Frame", "BoNearbyBar", UIParent)
bar:SetSize(SIZE, SIZE)
bar:SetMovable(true)
bar:SetClampedToScreen(true)
bar:RegisterForDrag("LeftButton")
bar:SetScript("OnDragStart", function(self) if unlocked then self:StartMoving() end end)
bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    db.point = { point, relPoint, x, y }
end)
local backdrop = bar:CreateTexture(nil, "BACKGROUND")
backdrop:SetAllPoints()
backdrop:SetColorTexture(0, 0.6, 1, 0.3)
backdrop:Hide()

local icons = {}
local function icon(i)
    if not icons[i] then
        local f = CreateFrame("Frame", nil, bar)
        f:SetSize(SIZE, SIZE)
        f:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -(i - 1) * (SIZE + GAP), 0)
        f.tex = f:CreateTexture(nil, "ARTWORK")
        f.tex:SetAllPoints()
        f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.label:SetPoint("TOP", f, "BOTTOM", 0, -2)
        icons[i] = f
    end
    return icons[i]
end

-- shown: list of { name, icon }
local function render(shown)
    for i, s in ipairs(shown) do
        local f = icon(i)
        f.tex:SetTexture(s.icon)
        f.label:SetText(s.name)
        f:Show()
    end
    for i = #shown + 1, #icons do icons[i]:Hide() end
    -- the bar spans all icons, so any of them can be dragged
    bar:SetWidth(math.max(1, #shown) * (SIZE + GAP) - GAP)
end

local function check()
    local now = GetTime()
    local shown = {}
    if db.enabled == false then return render(shown) end
    local byLabel = {} -- Anvil and Black Anvil in range show one Anvil
    -- sorted, so of two stations with one label the same one wins every tick
    local names = {}
    for name in pairs(db.stations) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local id = db.stations[name]
        local info = STATIONS[name]
        if useful(info) then
            if met(name, id) then lastSeen[name] = now end
            local label = info and info.label or name:match("(%S+)$")
            if lastSeen[name] and now - lastSeen[name] <= HOLD and not byLabel[label] then
                byLabel[label] = true
                shown[#shown + 1] = { name = label, icon = info and info.icon or 134400 }
            end
        end
    end
    table.sort(shown, function(a, b) return a.name < b.name end)
    if unlocked and #shown == 0 then
        shown[1] = { name = "Unlocked", icon = 134400 } -- stand-in while unlocked and empty
    end
    render(shown)
end

local ticker
local loggedIn = false
-- The poll runs only while the addon is on.
local function sync()
    local on = db.enabled ~= false
    if on and loggedIn and not ticker then
        ticker = C_Timer.NewTicker(POLL, check)
    elseif not on and ticker then
        ticker:Cancel()
        ticker = nil
    end
    check()
end

local function setUnlocked(on)
    unlocked = on
    bar:EnableMouse(unlocked)
    backdrop:SetShown(unlocked)
    check()
end

local DEFAULT_POINT = { "TOPRIGHT", "TOPRIGHT", -220, -160 }
local function place()
    local p = type(db.point) == "table" and db.point or DEFAULT_POINT
    bar:ClearAllPoints()
    bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

-- Options → AddOns → Nearby: on/off, movable, position reset.
local function options()
    local category, layout = BoCore.settingsSection("Nearby")
    local enabled = BoCore.booleanSetting(category, "BoNearby_enabled", "enabled", db, "Enabled", true)
    enabled:SetValueChangedCallback(sync)
    Settings.CreateCheckbox(category, enabled, "Shows which crafting stations of your professions are in range.")
    -- not saved: the bar is locked again after every login
    local movable = Settings.RegisterProxySetting(category, "BoNearby_movable", Settings.VarType.Boolean,
        "Unlock bar", false, function() return unlocked end, setUnlocked)
    Settings.CreateCheckbox(category, movable, "While unlocked, the bar can be dragged.")
    layout:AddInitializer(CreateSettingsButtonInitializer("Position", "Reset", function()
        db.point = nil
        place()
    end, "Moves the bar back to its default place at the top right.", true))
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
frame:RegisterEvent("SKILL_LINES_CHANGED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "Bo_Nearby" then return end
        BoNearbyDB = type(BoNearbyDB) == "table" and BoNearbyDB or {}
        db = BoNearbyDB
        db.stations = type(db.stations) == "table" and db.stations or {}
        for name, id in pairs(KNOWN) do
            db.stations[name] = db.stations[name] or id
        end
        place()
        options()
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        loggedIn = true
        sync() -- first, so a failing call below can't keep the bar from polling
        pcall(readProfessions)
        pcall(collect)
    elseif event == "SKILL_LINES_CHANGED" then
        readProfessions()
    else
        collect()
    end
end)
