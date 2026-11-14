-- Nearby: a short message at the top of the screen when a crafting station
-- (Cooking Fire, Anvil, Forge) comes in range, so finding one doesn't need
-- the professions window open while walking.
--
-- The game tells only through a recipe's requirements: a recipe that needs a
-- station reports `met` while one is in range, also with the window closed
-- and right after login (Probe, 14 Nov). So the addon keeps one recipe per
-- station, collected whenever the client lists recipes (it does at login
-- too), and checks them once a second. IsNearProfessionSpellFocus would be
-- shorter but flaps at the edge of the range; spell usability, tooltip and
-- soft interact never showed a station (same probe).

local POLL = 1   -- seconds
local QUIET = 60 -- seconds a station must be out of range before it is announced again

-- What Probe collected on 14 Nov, so a station counts from the first login:
-- the client lists recipes at the first login of a session, not after a
-- /reload (inferred: Nearby started empty after a reload and stayed silent).
local KNOWN = {
    ["Anvil"] = 11454, ["Black Anvil"] = 460460, ["Black Forge"] = 14891,
    ["Cooking Fire"] = 20626, ["Forge"] = 1213638, ["Icebellow Anvil"] = 28242,
    ["Iron Oven"] = 1250158, ["Master Forge"] = 1252346,
    ["Molten Foundry"] = 1306126, ["Radiant Forge"] = 1224633,
}

local TSU = C_TradeSkillUI
local stations   -- BoNearbyDB.stations: station name -> recipe ID that needs it
-- station name -> GetTime() of the last check that found it in range. The
-- range edge flips in and out within seconds (Anvil, walking in circles),
-- so only a station gone for QUIET seconds counts as new.
local lastSeen = {}

local function collect()
    local ok, ids = pcall(TSU.GetAllRecipeIDs or TSU.GetFilteredRecipeIDs)
    if not ok or type(ids) ~= "table" then return end
    for _, id in ipairs(ids) do
        local okR, reqs = pcall(TSU.GetRecipeRequirements, id)
        for _, r in ipairs(okR and reqs or {}) do
            if r.type == Enum.RecipeRequirementType.SpellFocus and not stations[r.name] then
                stations[r.name] = id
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

local function check()
    local now = GetTime()
    for name, id in pairs(stations) do
        if met(name, id) then
            if not lastSeen[name] or now - lastSeen[name] > QUIET then
                UIErrorsFrame:AddMessage(name .. " in der Nähe", 1, 0.82, 0)
            end
            lastSeen[name] = now
        end
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
frame:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon ~= "Bo_Nearby" then return end
        BoNearbyDB = type(BoNearbyDB) == "table" and BoNearbyDB or {}
        BoNearbyDB.stations = type(BoNearbyDB.stations) == "table" and BoNearbyDB.stations or {}
        stations = BoNearbyDB.stations
        for name, id in pairs(KNOWN) do
            stations[name] = stations[name] or id
        end
        collect()
        C_Timer.NewTicker(POLL, check)
    elseif stations then
        collect()
    end
end)
