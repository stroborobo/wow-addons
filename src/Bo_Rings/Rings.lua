-- Rings: sets up Bo's OPie rings from this repo instead of by hand, through
-- OPie's public API for rings that belong to another addon. OPie refuses to
-- overwrite a ring it saved itself, so every ring here has its own name.
--
-- Spike: two rings with fixed entries, to learn what OPie does with them in
-- the game: a ring nested in a ring (one set by this addon, one of OPie's own:
-- RaidSymbols), an entry hidden by a `[known:SPELLID]` condition and one
-- hidden by an unknown `{{spell:ID}}` placeholder. The
-- Bo's stuff minimap menu (or /rings) sets them again.
local _, ns = ...

local OUTER, INNER = "BoRingsSpike", "BoRingsSpikeInner"
-- Where the class ring goes later; free in Forever until then.
local HOTKEY = "CTRL-SHIFT-PADRSHOULDER"

-- The rings as OPie wants them, inner first: OPie builds a nested ring's entry
-- only from a ring it already knows. Fresh tables each time: OPie keeps and
-- changes what it is given. OPie joins the ring's `_u` and each entry's `_u`
-- into the entry's token, which has to stay the same across sessions and be
-- unique across both rings (the nested ring entries live in the outer one).
function ns.describe()
    return {
        { name = INNER, desc = {
            name = "Rings: Spike inner",
            _u = "BoRI",
            { "uipanel", "spellbook", _u = "spellbook" },
            { id = "/cheer", label = "Cheer", _u = "cheer" },
        } },
        { name = OUTER, desc = {
            name = "Rings: Spike",
            hotkey = HOTKEY,
            _u = "BoRS",
            { "uipanel", "character", _u = "character" },
            { id = "/dance", label = "Dance", _u = "dance" },
            { "ring", INNER, _u = "inner" },
            { "ring", "RaidSymbols", _u = "symbols" },
            -- Auto Attack: every character knows it, so this one shows.
            { id = "/say known works", label = "Known: shown", show = "[known:6603]", _u = "knownyes" },
            { id = "/say known is broken", label = "Known: should be hidden", show = "[known:999999]", _u = "knownno" },
            -- OPie expands {{spell:ID}} in any macro entry: the spell's name if
            -- known, else nothing; a macro left empty is hidden, no `show` needed.
            { id = "/cast {{spell:6603}}", label = "Placeholder: shown", _u = "phyes" },
            { id = "/cast {{spell:999999}}", label = "Placeholder: should be hidden", _u = "phno" },
        } },
    }
end

-- Hands the rings to OPie. Returns true, or false and why not (naming the
-- ring OPie refused).
function ns.apply()
    local keeper = OPie and OPie.CustomRings
    if not (keeper and keeper.SetExternalRing) then
        return false, "this OPie has no SetExternalRing"
    end
    for _, ring in ipairs(ns.describe()) do
        local ok, err = pcall(keeper.SetExternalRing, keeper, ring.name, ring.desc)
        if not ok then return false, ring.name .. ": " .. tostring(err) end
    end
    return true
end

local function report(ok, why, done)
    if ok then
        if done then print("Rings: " .. done) end
    else
        print("|cffff4040Rings: OPie did not take the ring: " .. why .. "|r")
    end
end

local function again()
    if InCombatLockdown() then
        print("Rings: not in combat")
        return
    end
    local ok, why = ns.apply()
    report(ok, why, "spike rings set again")
end

-- In the Bo's stuff minimap menu (Quartermaster), so it needs no typing.
BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, { text = "Rings: set the spike ring again", func = again })

SLASH_BORINGS1 = "/rings"
SlashCmdList.BORINGS = again

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    report(ns.apply())
end)
