-- Nearby: a small bar that shows which crafting stations (Cooking Fire,
-- Anvil, Forge) are in range right now, as icons like the buff bar, so
-- finding one doesn't need the professions window open while walking. Only
-- stations of the character's own professions show. A state, not a
-- notification: no sound, no message.
--
-- The game tells only through a recipe's requirements: a recipe that needs a
-- station reports `met` while one is in range, also with the window closed
-- and right after login (Probe, 14 Nov). So the addon keeps one recipe per
-- station and checks them once a second. IsNearProfessionSpellFocus would be
-- shorter but flaps at the edge of the range; spell usability, tooltip and
-- soft interact never showed a station (same probe).
--
-- The bar can be dragged while unlocked ("/nearby unlock", "/nearby lock");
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
    ["Molten Foundry"] = 1306126, ["Radiant Forge"] = 1224633,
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
-- 70888: SpellName and SpellMisc, e.g. 1263031 Tanning Rack)
local RACK, SEWING, LAB, FERMENTER = 4559256, 3622223, 4777830, 3566827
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
    ["Alchemy Lab"]     = { icon = LAB,   label = "Lab",     use = { "Alchemy" } },
    -- Forever's Ghost Dye (an Alchemy recipe, 11473) asks for it
    ["Fermenter"]       = { icon = FERMENTER, label = "Fermenter", use = { "Alchemy" } },
}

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

local TSU = C_TradeSkillUI
local db          -- BoNearbyDB: { stations = {name -> recipe ID}, point = {...} }
local lastSeen = {} -- station name -> GetTime() of the last check that found it in range
local unlocked = false

local function collect()
    local ok, ids = pcall(TSU.GetAllRecipeIDs or TSU.GetFilteredRecipeIDs)
    if not ok or type(ids) ~= "table" then return end
    for _, id in ipairs(ids) do
        local okR, reqs = pcall(TSU.GetRecipeRequirements, id)
        for _, r in ipairs(okR and reqs or {}) do
            if r.type == Enum.RecipeRequirementType.SpellFocus and not db.stations[r.name] then
                db.stations[r.name] = id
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
-- list (the call untested on Forever) counts as yes: showing too much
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
    for name, id in pairs(db.stations) do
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
    local category, layout = settingsSection("Nearby")
    local enabled = booleanSetting(category, "BoNearby_enabled", "enabled", db, "Enabled", true)
    enabled:SetValueChangedCallback(function() check() end)
    Settings.CreateCheckbox(category, enabled, "Shows which crafting stations of your professions are in range.")
    -- not saved: the bar is locked again after every login
    local movable = Settings.RegisterProxySetting(category, "BoNearby_movable", Settings.VarType.Boolean,
        "Unlock bar", false, function() return unlocked end, setUnlocked)
    Settings.CreateCheckbox(category, movable, "While unlocked, the bar can be dragged (same as /nearby unlock).")
    layout:AddInitializer(CreateSettingsButtonInitializer("Position", "Reset", function()
        db.point = nil
        place()
    end, "Moves the bar back to its default place at the top right.", true))
    end

SLASH_BONEARBY1 = "/nearby"
SlashCmdList.BONEARBY = function(msg)
    local word = msg:match("^%s*(%a+)")
    if word == "unlock" or word == "lock" then
        setUnlocked(word == "unlock")
        print("|cff88ccffNearby|r: " .. (unlocked and "unlocked; /nearby lock when done" or "locked"))
    else
        print("|cff88ccffNearby|r: /nearby unlock, /nearby lock")
    end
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
        readProfessions()
        collect()
        C_Timer.NewTicker(POLL, check)
    elseif event == "SKILL_LINES_CHANGED" then
        readProfessions()
    else
        collect()
    end
end)
