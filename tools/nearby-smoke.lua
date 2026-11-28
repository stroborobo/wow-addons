-- Nearby outside the game: a station in range shows one icon that stays for
-- the hold time after it left, a station of a profession the character lacks
-- stays hidden, stations sharing a label give one icon that doesn't flip
-- between ticks, and switching Nearby off stops the poll until it is on again.
-- Usage: direnv exec . lua tools/nearby-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

-- Icons of the stations under test, as in Nearby.lua
local FIRE, ANVIL, SMELT = 135805, 136241, 135811
local RACK_ID = 9001

local realPairs = pairs
local order = "up" -- which way pairs() walks a table's keys
local function walk(tbl)
    local keys = {}
    for k in realPairs(tbl) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        if order == "up" then return tostring(a) < tostring(b) end
        return tostring(a) > tostring(b)
    end)
    local i = 0
    return function() i = i + 1; return keys[i], tbl[keys[i]] end
end

-- A fresh addon in a fresh world. mine: the character's professions.
local function load(mine, professionsFail)
    local settings = stubs.settings()
    local clock = stubs.clock()
    clock.now = 100
    -- the stub's NewTicker fires once; the game's repeats until cancelled
    C_Timer.NewTicker = function(delay, fn) return C_Timer.NewTimer(delay, fn, math.huge) end
    local frames = {}
    local function noop() end
    _G.CreateFrame = function(_, _, parent)
        local f = setmetatable({ ev = {}, parent = parent, shown = false }, { __index = function() return noop end })
        function f:RegisterEvent(e) self.ev[e] = true end
        function f:SetScript(_, fn) self.fn = fn end
        function f:Show() self.shown = true end
        function f:Hide() self.shown = false end
        function f:CreateTexture()
            return setmetatable({ SetTexture = function(t, v) t.texture = v end }, { __index = function() return noop end })
        end
        function f:CreateFontString() return setmetatable({}, { __index = function() return noop end }) end
        frames[#frames + 1] = f
        return f
    end
    local function fire(e, ...)
        for _, f in ipairs(frames) do if f.ev[e] then f.fn(f, e, ...) end end
    end
    local polls = 0
    _G.GetTime = function() polls = polls + 1; return clock.now end
    _G.UIParent = {}
    _G.SlashCmdList = {}
    _G.wipe = function(t) for k in realPairs(t) do t[k] = nil end return t end
    _G.CreateSettingsButtonInitializer = function() end
    _G.Enum = { RecipeRequirementType = { SpellFocus = 1 } }
    _G.BoStuffSettings = nil
    _G.BoNearbyDB = { stations = {} }

    -- The game: recipe 9001 needs a Tanning Rack, the others the station
    -- their ID belongs to.
    local near, requests = {}, 0
    local names = { [11454] = "Anvil", [460460] = "Black Anvil", [20626] = "Cooking Fire",
        [1213638] = "Forge", [1252346] = "Master Forge", [RACK_ID] = "Tanning Rack" }
    _G.C_TradeSkillUI = {
        GetAllRecipeIDs = function()
            local ids = {}
            for id in realPairs(names) do ids[#ids + 1] = id end
            return ids
        end,
        GetRecipeRequirements = function(id)
            requests = requests + 1
            return { { type = 1, name = names[id], met = near[names[id]] or false } }
        end,
    }
    _G.GetProfessions = function()
        if professionsFail then error("no GetProfessions") end
        local list = {}
        for i = 1, #mine do list[i] = i end
        return unpack(list)
    end
    _G.GetProfessionInfo = function(i) return mine[i] end

    for _, f in ipairs({ "Core.lua", "Settings.lua" }) do
        assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {})
    end
    assert(loadfile("src/Bo_Nearby/Nearby.lua"))("Bo_Nearby", {})
    fire("ADDON_LOADED", "Bo_Nearby")
    fire("PLAYER_LOGIN")

    local world = { near = near, clock = clock, fire = fire, setting = settings.BoNearby_enabled }
    -- the textures of the icon frames on show (only Nearby's icons have a tex)
    function world.icons()
        local out = {}
        for _, f in ipairs(frames) do
            if f.shown and type(f.tex) == "table" then out[#out + 1] = f.tex.texture end
        end
        return out
    end
    function world.tickers()
        local n = 0
        for _, t in ipairs(clock.timers) do if not t.dead then n = n + 1 end end
        return n
    end
    function world.requests() return requests end
    function world.clockReads() return polls end
    return world
end
local function count(t) return #t end

-- A station in range: one icon; it stays for the hold time, then goes.
local w = load({ "Cooking", "Blacksmithing" })
check("nothing near: no icon", count(w.icons()), 0)
w.near["Cooking Fire"] = true
w.clock.advance(1)
check("a met station shows one icon", count(w.icons()), 1)
check("and it is the fire", w.icons()[1], FIRE)
w.near["Cooking Fire"] = false
w.clock.advance(2)
check("the icon stays within the hold time", count(w.icons()), 1)
w.clock.advance(2)
check("and goes after it", count(w.icons()), 0)

-- A profession the character lacks: hidden even in range.
w.near["Tanning Rack"] = true
w.clock.advance(2)
check("the Tanning Rack was collected from the recipe list", BoNearbyDB.stations["Tanning Rack"], RACK_ID)
check("a station of a lacking profession is hidden", count(w.icons()), 0)
w.near["Tanning Rack"] = false

-- collect reads each recipe once, not on every list update.
local before = w.requests()
w.fire("TRADE_SKILL_LIST_UPDATE")
check("a list update rereads no recipe it has read", w.requests(), before)

-- Two stations, one label: one icon, the same on every tick, whatever the
-- order pairs() walks the stations in.
local byDirection = {}
for _, direction in ipairs({ "up", "down" }) do
    order = direction
    _G.pairs = walk
    local v = load({ "Blacksmithing", "Engineering" })
    v.near["Anvil"], v.near["Black Anvil"] = true, true
    v.near["Forge"], v.near["Master Forge"] = true, true
    local seen = {}
    for _ = 1, 3 do
        v.clock.advance(1)
        local shown = v.icons()
        check("Anvil and Forge pairs give two icons (" .. direction .. ")", count(shown), 2)
        seen[#seen + 1] = table.concat(shown, ",")
    end
    _G.pairs = realPairs
    check("the same icons on every tick (" .. direction .. ")", seen[1] == seen[2] and seen[2] == seen[3], true)
    byDirection[direction] = seen[1]
end
check("the same icons whichever way pairs() walks", byDirection.up, byDirection.down)
check("with the Anvil and the Forge icon", byDirection.up, ANVIL .. "," .. SMELT)

-- Off: nothing shown, no poll; on again: shown again.
local d = load({ "Cooking" })
d.near["Cooking Fire"] = true
d.clock.advance(1)
check("on: one live ticker", d.tickers(), 1)
check("on: the fire shows", count(d.icons()), 1)
BoNearbyDB.enabled = false
d.setting.cb()
check("off: nothing shows", count(d.icons()), 0)
check("off: no ticker", d.tickers(), 0)
local reads = d.clockReads()
d.clock.advance(5)
check("off: nothing polls", d.clockReads(), reads)
BoNearbyDB.enabled = nil
d.setting.cb()
check("on again: the fire shows", count(d.icons()), 1)
check("on again: one ticker", d.tickers(), 1)

-- A failing profession call must not keep the bar from polling.
local f = load({ "Cooking" }, true)
check("GetProfessions failing: the ticker still runs", f.tickers(), 1)
f.near["Cooking Fire"] = true
f.clock.advance(1)
check("and the bar works", count(f.icons()), 1)

finish()
