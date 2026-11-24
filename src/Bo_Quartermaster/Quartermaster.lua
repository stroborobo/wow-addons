-- Creates and maintains one macro per class spell from Data.lua (generated,
-- rules in data/forever-spells/README.md). A macro is managed only if its
-- name is in Data.lua: hand-made macros with other names are never touched,
-- a managed one is rewritten whenever its body differs.
local ADDON, ns = ...

local ACCOUNT_UP_TO_LEVEL = 10 -- spells learned up to here: account macros
local ICON = 134400 -- question mark: #showtooltip then shows the spell
local PREFIX = "|cff88ccffQuartermaster:|r "

local _, class = UnitClass("player")
local CLASS = ({ WARRIOR = "WA", PALADIN = "PA", ROGUE = "RO", PRIEST = "PR", SHAMAN = "SH",
    MAGE = "MA", WARLOCK = "WL", DRUID = "DR", HUNTER = "HU" })[class]

local ready, pending, queued = false, false, false

-- Names of every spell in the spellbook; General included (harmless: no
-- class spell is there). Lower ranks share the name.
local function knownSpells()
    local names = {}
    local bank = Enum.SpellBookSpellBank.Player
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
        -- nil for a line the spellbook hasn't filled yet (seen once, early)
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if skill then
            for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(index, bank)
                if info and info.spellID and not info.isPassive then
                    names[info.name] = line
                end
            end
        end
    end
    return names
end

ns.knownSpells = knownSpells -- the consumable macros offer conjure spells

local function trim(s)
    return (s or ""):gsub("%s+$", "")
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

-- Off on the options page: no automatic rewrites; /qm still runs by hand.
function ns.enabled()
    return not BoQuartermasterDB or BoQuartermasterDB.enabled ~= false
end

local function sync(verbose)
    if not ready then return end
    if not verbose and not ns.enabled() then return end
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local account, character = GetNumMacros()
    -- Before the client has loaded the macros, every lookup misses and we
    -- would create duplicates. The account always has macros.
    if account == 0 then
        print(PREFIX .. "macros not loaded yet, nothing done; /qm retries")
        return
    end
    local known = knownSpells()
    local created, updated, full = {}, {}, {}
    local managed = {}
    for _, m in ipairs(ns.macros[CLASS] or {}) do
        managed[m.spell] = true
        if known[m.spell] then
            local index = GetMacroIndexByName(m.name)
            if index and index > 0 then
                if trim(GetMacroBody(index)) ~= m.body then
                    EditMacro(index, nil, nil, m.body)
                    updated[#updated + 1] = m.name
                end
            else
                local perCharacter = m.level > ACCOUNT_UP_TO_LEVEL
                if perCharacter and character >= Constants.MacroConsts.MAX_CHARACTER_MACROS
                    or not perCharacter and account >= Constants.MacroConsts.MAX_ACCOUNT_MACROS then
                    full[#full + 1] = m.name
                else
                    CreateMacro(m.name, ICON, m.body, perCharacter)
                    created[#created + 1] = m.name .. (perCharacter and " (char)" or "")
                    if perCharacter then character = character + 1 else account = account + 1 end
                end
            end
        end
    end
    if #created > 0 then print(PREFIX .. "created " .. table.concat(created, ", ")) end
    if #updated > 0 then print(PREFIX .. "updated " .. table.concat(updated, ", ")) end
    if #full > 0 then print(PREFIX .. "|cffff6666no room for|r " .. table.concat(full, ", ")) end
    if verbose then
        -- Class spells the data doesn't know: new in Forever, or decided
        -- against (spells on others, self-replacing, non-attack abilities).
        local other = {}
        for name, line in pairs(known) do
            if line > 1 and not managed[name] then other[#other + 1] = name end
        end
        table.sort(other)
        print(PREFIX .. #created + #updated .. " changed; not in the data: " .. table.concat(other, ", "))
    end
end

-- SPELLS_CHANGED fires in bursts; one sync a second later covers a burst.
local function queue()
    if queued then return end
    queued = true
    C_Timer.After(1, function()
        queued = false
        sync(false)
    end)
end

local function runByHand()
    ready = true
    sync(true)
    ns.updateConsumables()
end

-- Minimap button: click opens Options → AddOns → Bo's stuff, the settings
-- of all of Bo's addons; drag moves it along the rim (angle saved per
-- account). It lives here only because Quartermaster had it first. Macros
-- update on their own; /qm is left for the rare case the client hadn't
-- loaded them at login. Textures
-- are the ones LibDBIcon uses for the round look.
-- Right click opens a menu of actions Bo's other addons put into the global
-- BoStuffMenu ({ text = ..., func = ... } each), so a command needs no
-- typing: the touchpad reaches the button, the keyboard is out of reach.
BoStuffMenu = BoStuffMenu or {}

local function openMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Bo's stuff")
        if #BoStuffMenu == 0 then
            root:CreateTitle("(no actions)")
        end
        for _, entry in ipairs(BoStuffMenu) do
            root:CreateButton(entry.text, entry.func)
        end
    end)
end

local function minimapButton()
    BoQuartermasterDB = BoQuartermasterDB or {}
    local db = BoQuartermasterDB
    local button = CreateFrame("Button", "BoQuartermasterMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture(136477)
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetTexture(136467)
    background:SetPoint("CENTER")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture(986485) -- INV_Eng_Crate2
    icon:SetPoint("CENTER")
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture(136430)
    border:SetPoint("TOPLEFT")
    local function place()
        local angle = math.rad(db.angle or 225)
        local radius = Minimap:GetWidth() / 2 + 5
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
    end
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            db.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
            place()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then return openMenu(self) end
        if BoStuffSettings then Settings.OpenToCategory(BoStuffSettings.category:GetID()) end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Bo's stuff")
        GameTooltip:AddLine("Click: settings of Bo's addons", 1, 1, 1)
        GameTooltip:AddLine("Right click: actions", 1, 1, 1)
        GameTooltip:AddLine("Drag: move", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    place()
end

-- Weapons macro: two weapon sets in one macro, Bo's template style
-- (/equip lines, no conditions): two-hander first, then one-hander, then
-- shield or off-hand. Clicking it swaps between the sets: the client works
-- the lines in order and the items still moving block the later lines.
-- The button stores what is equipped into the matching set and keeps the
-- other one, so saving with the one-hander keeps the two-hander and back.
-- The sets live in BoQuartermasterDB per character, not in the macro text.
local WEAPONS_MACRO = "0B Weapons"

-- Account macros come first and GetMacroIndexByName returns the first
-- match, so look among the character macros only.
local function characterMacroIndex(name)
    local _, character = GetNumMacros()
    local base = Constants.MacroConsts.MAX_ACCOUNT_MACROS
    for index = base + 1, base + character do
        if GetMacroInfo(index) == name then return index end
    end
end

local function equipped(slot)
    local link = GetInventoryItemLink("player", slot)
    if not link then return end
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
    return link:match("%[(.-)%]"), equipLoc
end

local function weaponSets()
    return ns.characterStore("weapons") or {}
end

local function weaponsBody(sets)
    local lines = { "#showtooltip" }
    if sets.twoHand then lines[#lines + 1] = "/equip " .. sets.twoHand end
    if sets.mainHand then lines[#lines + 1] = "/equip " .. sets.mainHand end
    -- equipslot: a second one-hand weapon would otherwise go to the main hand
    if sets.offHand then lines[#lines + 1] = "/equipslot 17 " .. sets.offHand end
    return table.concat(lines, "\n")
end

local function rememberWeapons()
    if InCombatLockdown() then
        print(PREFIX .. "not in combat; try again after the fight")
        return
    end
    local main, mainLoc = equipped(16)
    local off = equipped(17)
    if not main and not off then
        print(PREFIX .. "no weapon equipped, " .. WEAPONS_MACRO .. " unchanged")
        return
    end
    local sets = weaponSets()
    if mainLoc == "INVTYPE_2HWEAPON" then
        sets.twoHand = main
    else
        sets.mainHand, sets.offHand = main, off
    end
    local body = weaponsBody(sets)
    local index = characterMacroIndex(WEAPONS_MACRO)
    if index then
        EditMacro(index, nil, nil, body)
    else
        local _, character = GetNumMacros()
        if character >= Constants.MacroConsts.MAX_CHARACTER_MACROS then
            print(PREFIX .. "|cffff6666no room for|r " .. WEAPONS_MACRO)
            return
        end
        CreateMacro(WEAPONS_MACRO, ICON, body, true)
    end
    local function show(name) return name or "-" end
    print(PREFIX .. WEAPONS_MACRO .. ": two-hand " .. show(sets.twoHand)
        .. "; one-hand " .. show(sets.mainHand) .. " + " .. show(sets.offHand))
end

-- Left of the main hand slot at the bottom of the character frame.
local function weaponsButton()
    local slot = CharacterMainHandSlot
    if not slot then return end
    local button = CreateFrame("Button", "BoQuartermasterWeaponsButton", slot:GetParent())
    button:SetSize(27, 27)
    button:SetPoint("RIGHT", slot, "LEFT", -12, 0)
    button:SetNormalTexture(986485) -- INV_Eng_Crate2
    button:SetPushedTexture(986485)
    button:GetPushedTexture():SetVertexColor(0.6, 0.6, 0.6)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnClick", rememberWeapons)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Remember weapons")
        GameTooltip:AddLine("Writes the equipped weapons into the macro " .. WEAPONS_MACRO, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("SPELLS_CHANGED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, isLogin, isReload)
    if event == "ADDON_LOADED" then
        if isLogin == ADDON then -- first arg: the addon's name
            minimapButton()
            weaponsButton()
            local category = settingsSection("Quartermaster")
            local enabled = booleanSetting(category, "BoQuartermaster_enabled", "enabled",
                BoQuartermasterDB, "Update macros automatically", true)
            Settings.CreateCheckbox(category, enabled,
                "Off: Quartermaster no longer changes macros on its own; /qm still updates them by hand.")
                    end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not (isLogin or isReload) then return end
        C_Timer.After(2, function()
            ready = true
            sync(false)
        end)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending then sync(false) end
    else
        queue()
    end
end)

SLASH_BOQUARTERMASTER1 = "/qm"
SLASH_BOQUARTERMASTER2 = "/quartermaster"
SlashCmdList.BOQUARTERMASTER = runByHand
