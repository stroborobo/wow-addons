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
        local skill = C_SpellBook.GetSpellBookSkillLineInfo(line)
        for index = skill.itemIndexOffset + 1, skill.itemIndexOffset + skill.numSpellBookItems do
            local info = C_SpellBook.GetSpellBookItemInfo(index, bank)
            if info and info.spellID and not info.isPassive then
                names[info.name] = line
            end
        end
    end
    return names
end

local function trim(s)
    return (s or ""):gsub("%s+$", "")
end

local function sync(verbose)
    if not ready then return end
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

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("SPELLS_CHANGED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:SetScript("OnEvent", function(_, event, isLogin, isReload)
    if event == "PLAYER_ENTERING_WORLD" then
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
SlashCmdList.BOQUARTERMASTER = function()
    ready = true
    sync(true)
end
