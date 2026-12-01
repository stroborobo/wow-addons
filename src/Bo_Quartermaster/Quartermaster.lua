-- Creates and maintains one macro per class spell from Data.lua (generated,
-- rules in data/forever-spells/README.md) and Bo's other macros from
-- Fixed.lua. A macro is managed only if its name is in one of them:
-- hand-made macros with other names are never touched, a managed one is
-- rewritten whenever its body differs.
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

-- Off on the options page: no automatic rewrites at all.
function ns.enabled()
    return not BoQuartermasterDB or BoQuartermasterDB.enabled ~= false
end

local sync -- below

local function resumeSync() sync() end

function sync()
    if not ready then return end
    if not ns.enabled() then return end
    if ns.deferWhileMacroWindowOpen(resumeSync) then return end
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    -- Before the client has loaded the macros, every lookup misses and we
    -- would create duplicates.
    if not ns.macrosLoadedOrRetry(resumeSync) then return end
    local known = knownSpells()
    local created, updated, full = {}, {}, {}
    local function write(name, body, icon, perCharacter)
        -- "character", not "characterOnly": a macro moved to the
        -- account by hand stays the one kept.
        local status, reason = BoCore.ensureMacro({ name = name, body = body, icon = icon,
            scope = perCharacter and "character" or "account", keepIcon = true })
        if status == "updated" then
            updated[#updated + 1] = name
        elseif status == "created" then
            created[#created + 1] = name .. (perCharacter and " (char)" or "")
        elseif reason == "no free slot" then
            full[#full + 1] = name
        end
    end
    for _, m in ipairs(ns.macros[CLASS] or {}) do
        if known[m.spell] then
            write(m.name, m.body, ICON, m.level > ACCOUNT_UP_TO_LEVEL)
        end
    end
    for _, m in ipairs(ns.fixedMacros) do
        local wanted = m.class == nil or m.class == CLASS
        for _, spell in ipairs(m.needs or {}) do
            wanted = wanted and known[spell] ~= nil
        end
        if wanted then write(m.name, m.body, m.icon, false) end
    end
    if #created > 0 then print(PREFIX .. "created " .. table.concat(created, ", ")) end
    if #updated > 0 then print(PREFIX .. "updated " .. table.concat(updated, ", ")) end
    local unsaid = {}
    for _, name in ipairs(full) do
        if ns.firstNoRoom(name) then unsaid[#unsaid + 1] = name end
    end
    if #unsaid > 0 then print(PREFIX .. "|cffff6666no room for|r " .. table.concat(unsaid, ", ")) end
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

-- Minimap button: click opens Options → AddOns → Bo's stuff, the settings
-- of all of Bo's addons; drag moves it along the rim (angle saved per
-- account). It lives here only because Quartermaster had it first. Macros
-- update on their own. Textures
-- are the ones LibDBIcon uses for the round look.
-- Right click opens a menu of actions Bo's other addons put into the global
-- BoStuffMenu ({ text = ..., func = ..., icon = ... } each), so a command needs no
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

-- Weapons macro: two weapon sets in one macro, in the template style
-- (/equip lines, no conditions): two-hander first, then one-hander, then
-- shield or off-hand. Clicking it swaps between the sets: the client works
-- the lines in order and the items still moving block the later lines.
-- The button stores what is equipped into the matching set and keeps the
-- other one, so saving with the one-hander keeps the two-hander and back.
-- The sets live in BoQuartermasterDB per character, not in the macro text.
local WEAPONS_MACRO = "0B Weapons"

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
    if ns.deferWhileMacroWindowOpen(rememberWeapons) then
        print(PREFIX .. "macro window open, " .. WEAPONS_MACRO .. " follows when it closes")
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
    -- characterOnly: the sets differ per character, so an account macro of
    -- the same name is never the one written.
    local status, reason = BoCore.ensureMacro({ name = WEAPONS_MACRO, body = weaponsBody(sets),
        icon = ICON, scope = "characterOnly", keepIcon = true })
    if reason == "no free slot" then
        print(PREFIX .. "|cffff6666no room for|r " .. WEAPONS_MACRO)
        return
    elseif not status then
        print(PREFIX .. WEAPONS_MACRO .. " unchanged: " .. reason)
        return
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

-- A spell dropped on an action slot becomes its macro. Only the slot Bo
-- just dropped on: the cursor says which spell is carried, the slot change
-- that follows says where it landed. No sweep over existing bars.
--   1. A macro (any, also hand-made) casting exactly this rank, i.e. its
--      only cast target is "Name(Rank N)" and that resolves to the dropped
--      spell ID. Several: the lowest macro index (account macros first).
--   2. Else Quartermaster's own macro for the spell name, if it exists.
--   3. Else the spell stays.
local function castTargets(body)
    local targets, count = {}, 0
    for line in body:gmatch("[^\r\n]+") do
        local command, rest = line:match("^%s*(/%a+)%s*(.*)$")
        command = command and command:lower()
        if command == "/castsequence" then return nil end -- several spells by design
        if command == "/cast" then
            rest = rest:gsub("%b[]", "") -- conditionals decide whether, not what
            for target in rest:gmatch("[^;]+") do
                target = target:match("^%s*(.-)%s*$")
                if target ~= "" and not targets[target] then
                    targets[target] = true
                    count = count + 1
                end
            end
        end
    end
    return targets, count
end

function ns.dropMacro(spellId)
    local name = C_Spell.GetSpellName(spellId)
    if not name then return nil end
    local account, character = GetNumMacros()
    local indexes = {}
    for i = 1, account do indexes[#indexes + 1] = i end
    local base = Constants.MacroConsts.MAX_ACCOUNT_MACROS -- as BoCore.ensureMacro
    for i = 1, character do indexes[#indexes + 1] = base + i end
    for _, index in ipairs(indexes) do
        local body = GetMacroBody(index)
        local targets, count = castTargets(body or "")
        if targets and count == 1 then
            local target = next(targets)
            if target:find("%(Rank %d+%)$")
                and C_Spell.GetSpellIDForSpellIdentifier(target) == spellId then
                return index
            end
        end
    end
    for _, m in ipairs(ns.macros[CLASS] or {}) do
        if m.spell == name then
            local index = GetMacroIndexByName(m.name)
            if index and index > 0 then return index end
        end
    end
end

-- Dropping on an occupied slot leaves the displaced action on the cursor.
-- It is picked up again after the replacement; a kind that can't be picked
-- up again (mounts, pet actions, ...) means the replacement is skipped.
local pickupAgain = {
    spell = function(_, _, _, spellId) PickupSpell(spellId) end,
    macro = function(_, index) PickupMacro(index) end,
    item = function(_, itemId) PickupItem(itemId) end,
}

local carried, carriedGeneration = nil, 0
local function dropEnabled()
    return not BoQuartermasterDB or BoQuartermasterDB.dropMacro ~= false
end

local function dropWatcher()
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("CURSOR_CHANGED")
    watcher:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
    watcher:SetScript("OnEvent", function(_, event, slot)
        if event == "CURSOR_CHANGED" then
            local kind, _, _, spellId = GetCursorInfo()
            carriedGeneration = carriedGeneration + 1
            if kind == "spell" then
                carried = spellId
            else
                -- The slot change may come just before or after the cursor
                -- empties; forget the spell shortly after.
                local generation = carriedGeneration
                C_Timer.After(1, function()
                    if generation == carriedGeneration then carried = nil end
                end)
            end
        elseif carried and slot and slot > 0 and dropEnabled() and not InCombatLockdown()
            then
            local kind, id = GetActionInfo(slot)
            if kind ~= "spell" or id ~= carried then return end
            local displaced = { GetCursorInfo() }
            local restore = pickupAgain[displaced[1]]
            if displaced[1] and not restore then return end -- carried stays: nothing is lost
            local index = ns.dropMacro(id)
            carried = nil
            if index then
                PickupMacro(index)
                PlaceAction(slot)
                ClearCursor()
                if restore then restore(unpack(displaced)) end
            end
        end
    end)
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
            dropWatcher()
            BoQuartermasterDB = BoQuartermasterDB or {}
            local category = BoCore.settingsSection("Quartermaster")
            local enabled = BoCore.booleanSetting(category, "BoQuartermaster_enabled", "enabled",
                BoQuartermasterDB, "Update macros automatically", true)
            Settings.CreateCheckbox(category, enabled,
                "Off: Quartermaster no longer changes macros.")
            local drop = BoCore.booleanSetting(category, "BoQuartermaster_dropMacro", "dropMacro",
                BoQuartermasterDB, "Spells dropped on an action bar become their macro", true)
            Settings.CreateCheckbox(category, drop,
                "Out of combat, a spell dropped on an action slot is replaced by a macro that casts it, "
                .. "if there is one: your own macro for that exact rank, else Quartermaster's.")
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
