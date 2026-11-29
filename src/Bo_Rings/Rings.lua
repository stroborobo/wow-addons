-- Rings: sets up Bo's OPie rings from this repo instead of by hand, through
-- OPie's public API for rings that belong to another addon. OPie refuses to
-- overwrite a ring it saved itself, so every ring here has its own name.
--
-- Spike: one ring with fixed entries, to learn what OPie does with such a
-- ring on the controller, across /reload and when it is set again after
-- login. The Bo's stuff minimap menu (or /rings) sets it again with one
-- entry more or less.
local _, ns = ...

local RING = "BoRingsSpike"
-- Where the class ring goes later; free in Forever until then.
local HOTKEY = "CTRL-SHIFT-PADRSHOULDER"

-- The ring as OPie wants it. A fresh table each time: OPie keeps and changes
-- what it is given. OPie joins the ring's `_u` and each entry's `_u` into the
-- entry's token, which has to stay the same across sessions.
function ns.describe(extra)
    local desc = {
        name = "Rings: Spike",
        hotkey = HOTKEY,
        _u = "BoRS",
        { "uipanel", "character", _u = "character" },
        { id = "/dance", label = "Dance", _u = "dance" },
    }
    if extra then
        desc[#desc + 1] = { "uipanel", "spellbook", _u = "spellbook" }
    end
    return desc
end

-- Hands the ring to OPie. Returns true, or false and why not.
function ns.apply(extra)
    local keeper = OPie and OPie.CustomRings
    if not (keeper and keeper.SetExternalRing) then
        return false, "this OPie has no SetExternalRing"
    end
    local ok, err = pcall(keeper.SetExternalRing, keeper, RING, ns.describe(extra))
    if not ok then return false, tostring(err) end
    return true
end

local function report(ok, why, done)
    if ok then
        if done then print("Rings: " .. done) end
    else
        print("|cffff4040Rings: OPie did not take the ring: " .. why .. "|r")
    end
end

local extra = false
local function again()
    if InCombatLockdown() then
        print("Rings: not in combat")
        return
    end
    extra = not extra
    local ok, why = ns.apply(extra)
    report(ok, why, "ring set again with " .. (extra and 3 or 2) .. " entries")
end

-- In the Bo's stuff minimap menu (Quartermaster), so it needs no typing.
BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, { text = "Rings: set the spike ring again", func = again })

SLASH_BORINGS1 = "/rings"
SlashCmdList.BORINGS = again

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    report(ns.apply(false))
end)
