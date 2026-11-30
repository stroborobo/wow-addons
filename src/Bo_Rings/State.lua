-- What the Menu ring shows depends on the game's state: the one "what fits
-- now" action (leave vehicle or taxi, enter or leave the dungeon, leave the
-- party) and the Guild entry. OPie decides that from conditionals; this file
-- keeps two of them current through Kindred (OPie's condition library):
--   bostate  "leave" | "dungeonout" | "dungeonin" | "party" | ""
--            used as show = "[bostate:leave]"
--   boguild  true while the character is in a guild, used as show = "[boguild]"
local _, ns = ...

-- Which state action fits: the first match wins, in the order of
-- ConsolePort's menu (a vehicle or taxi before the dungeon before the party).
-- `s` is plain data, so this runs outside the game.
function ns.menuState(s)
    if s.onTaxi or s.canExitVehicle then return "leave" end
    if s.inLFGDungeon and not s.lfgComplete then return "dungeonout" end
    if s.partyLFG and not s.lfgComplete then return "dungeonin" end
    if s.inGroup then return "party" end
    return ""
end

-- The game's answers; a function this client lacks counts as false.
local function ask(name, ...)
    local f = _G[name]
    return type(f) == "function" and f(...) and true or false
end

local function readState()
    return {
        onTaxi = ask("UnitOnTaxi", "player"),
        canExitVehicle = ask("CanExitVehicle"),
        inLFGDungeon = ask("IsInLFGDungeon"),
        partyLFG = ask("IsPartyLFG"),
        lfgComplete = ask("IsLFGComplete"),
        inGroup = ask("IsInGroup"),
    }
end

-- OPie's Kindred, or nil and why. Rings.lua depends on OPie, so it is loaded.
local function kindred()
    local book = OPie and OPie.ActionBook
    if not (book and book.compatible) then return nil, "OPie has no ActionBook" end
    local ok, KR = pcall(book.compatible, book, "Kindred", 1, 33)
    if not (ok and KR and KR.SetStateConditionalValue) then
        return nil, "OPie's Kindred is missing or too old"
    end
    return KR
end

local KR, problem = kindred()
local last = {}

-- Kindred defers a change made in combat and applies it afterwards.
local function set(name, value)
    if not KR or last[name] == value then return end
    last[name] = value
    KR:SetStateConditionalValue(name, value)
end

local function refresh()
    set("bostate", ns.menuState(readState()))
    set("boguild", ask("IsInGuild"))
end

-- Register first so a ring that reads them finds both from its first use.
if KR then refresh() end

local frame = CreateFrame("Frame")
-- Names as the game documents them; the vehicle and taxi events are the ones
-- Blizzard's own leave button listens to.
for _, event in ipairs({
    "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE",
    "GROUP_ROSTER_UPDATE", "LFG_UPDATE", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
    "UNIT_ENTERED_VEHICLE", "UNIT_EXITED_VEHICLE", "UPDATE_BONUS_ACTIONBAR", "VEHICLE_UPDATE",
}) do
    frame:RegisterEvent(event)
end
frame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" and problem then
        print("|cffff4040Rings: the menu's state entries stay hidden: " .. problem .. "|r")
    end
    refresh()
end)
