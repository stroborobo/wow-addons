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

local POLL = 1 -- seconds

local TSU = C_TradeSkillUI
local stations   -- BoNearbyDB.stations: station name -> recipe ID that needs it
local inRange = {} -- station name -> true while met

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
    for name, id in pairs(stations) do
        local now = met(name, id)
        if now and not inRange[name] then
            UIErrorsFrame:AddMessage(name .. " in der Nähe", 1, 0.82, 0)
        end
        inRange[name] = now or nil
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
        C_Timer.NewTicker(POLL, check)
    elseif stations then
        collect()
    end
end)
