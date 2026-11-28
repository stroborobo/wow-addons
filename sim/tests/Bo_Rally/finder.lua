-- Rally's lists and browser against a stubbed group finder: the simulator's
-- C_LFGList has no data of its own, so the finder answers with three
-- dungeons and the results each test hands it. Search is recorded, never
-- run: Rally may only call it inside a click or when its window opens.
-- Run: tools/sim.sh --test Bo_Rally

local DUNGEONS = { 101, 102, 103 }

-- Runs fn with the stubs in place, then puts the simulator's own back.
-- calls counts what the tests watch; results is what the finder holds.
local function withFinder(fn)
    local real, realRoles = {}, _G.C_LFGListRoles
    local calls = { search = 0, info = 0, active = 0 }
    local results = {}
    local stub = {
        GetAvailableCategories = function() return { 1 } end,
        GetLfgCategoryInfo = function() return { name = "Dungeons", autoChooseActivity = false } end,
        GetAvailableActivities = function(_, group) return group == 0 and DUNGEONS or {} end,
        GetAvailableActivityGroups = function() return {} end,
        GetActivityInfoTable = function(id)
            return { shortName = "D" .. id, fullName = "Dungeon " .. id, categoryID = 1, maxNumPlayers = 5,
                minLevelSuggestion = 0, maxLevelSuggestion = 0 }
        end,
        HasActiveEntryInfo = function()
            if debug.getinfo(2, "S").source:find("Rally", 1, true) then calls.active = calls.active + 1 end
            return false
        end,
        RequestAvailableActivities = function() end,
        Search = function() calls.search = calls.search + 1 end,
        GetFilteredSearchResults = function() return #results, results end,
        GetSearchResultInfo = function(id)
            -- Blizzard's finder, loaded in the simulator, asks too
            if debug.getinfo(2, "S").source:find("Rally", 1, true) then calls.info = calls.info + 1 end
            return { numMembers = 1, activityIDs = { 101 }, leaderName = "Leader" .. id,
                isDelisted = false, hasSelf = false, newPlayerFriendly = false }
        end,
        GetSearchResultPlayerInfo = function() return { classFilename = "WARRIOR", level = 60, lfgRoles = {} } end,
        GetSearchResultLeaderInfo = function() return { classFilename = "WARRIOR" } end,
        GetSearchResultMemberCounts = function() return {} end,
    }
    for k, v in pairs(stub) do real[k] = C_LFGList[k]; C_LFGList[k] = v end
    _G.C_LFGListRoles = { GetRoles = function() return {} end, SetRoles = function() end }
    local ok, err = pcall(fn, calls, results)
    for k in pairs(stub) do C_LFGList[k] = real[k] end
    _G.C_LFGListRoles = realRoles
    if not ok then error(err, 0) end
end

local function click(widget) widget:GetScript("OnClick")(widget) end

-- The browser searches on open only when its last search is old.
local function openAt(tab)
    BoRallyDB.tab = tab
    if _G.BoRallyFrame then _G.BoRallyFrame.browser.searchedAt = nil end
    BoRally_Toggle()
    return _G.BoRallyFrame
end

local function close()
    if _G.BoRallyFrame:IsShown() then BoRally_Toggle() end
end

local function ticked(f)
    local ids = {}
    for _, row in ipairs(f.rows) do
        if row.line and row.line.selected then ids[#ids + 1] = row.id end
    end
    return ids
end

test("the listing's rows are clipped once scrolled out above", function()
    withFinder(function()
        local f = openAt(1)
        local scroll = f.scroll
        assertEquals(3, #f.rows)
        -- the scroll stops at the content's end, so make room to scroll
        local content = scroll:GetScrollChild()
        local height = content:GetHeight()
        content:SetHeight(scroll:GetHeight() + 100)
        -- rows are 22 high from y 0: a scroll of 30 puts the first one's
        -- middle (11) above the top, the second one's (33) not
        scroll:SetVerticalScroll(30)
        local first, second, third = f.rows[1].widget, f.rows[2].widget, f.rows[3].widget
        local shown = { first:IsShown(), second:IsShown(), third:IsShown() }
        scroll:SetVerticalScroll(0)
        content:SetHeight(height)
        close()
        assertTrue(f.browser.scroll.boEntries ~= nil)
        assertEquals(false, shown[1])
        assertEquals(true, shown[2])
        assertEquals(true, shown[3])
    end)
end)

test("My level and the level events keep the ticks set now", function()
    withFinder(function()
        local f = openAt(1)
        BoRallyDB.activities = {}
        BoRallyDB.showAll = false
        close()
        f = openAt(1)
        assertEquals(0, #ticked(f))
        click(f.rows[1].widget) -- ticks 101, unsaved
        assertEquals(1, #ticked(f))
        click(f.myLevel)
        assertEquals(1, #ticked(f))
        assertEquals(101, ticked(f)[1])
        A_Admin.FireEvent("LFG_LIST_AVAILABILITY_UPDATE")
        assertEquals(1, #ticked(f))
        A_Admin.FireEvent("PLAYER_LEVEL_UP")
        assertEquals(1, #ticked(f))
        assertEquals(101, ticked(f)[1])
        BoRallyDB.showAll = false
        close()
    end)
end)

test("results arriving while the window is closed lay out nothing", function()
    withFinder(function(calls, results)
        local f = openAt(2)
        local b = f.browser
        assertEquals(1, calls.search)
        close()
        assertTrue(not b:IsVisible())
        results[1], results[2] = 1, 2
        calls.info = 0
        A_Admin.FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        assertEquals(0, calls.info)
        assertEquals(0, #b.rows)
        assertEquals(1, calls.search) -- and no search of its own
    end)
end)

test("results of a search Rally did not start are not shown", function()
    withFinder(function(calls, results)
        local f = openAt(2)
        local b = f.browser
        -- Rally's own search ends with its results
        results[1], results[2] = 1, 2
        calls.info = 0
        A_Admin.FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        assertEquals(3, #b.rows) -- a section header and two players
        assertEquals(2, calls.info) -- one lookup per result
        -- Blizzard's finder searches: nothing is laid out, the next open searches
        calls.info, calls.active = 0, 0
        results[3] = 3
        A_Admin.FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        assertEquals(0, calls.info)
        assertTrue(b.stale)
        assertEquals(1, calls.search)
        close()
        openAt(2)
        assertEquals(2, calls.search)
        assertTrue(not b.stale)
        close()
    end)
end)

test("the active listing is read once per layout", function()
    withFinder(function(calls, results)
        local f = openAt(2)
        results[1], results[2], results[3] = 1, 2, 3
        calls.active = 0
        A_Admin.FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        assertEquals(1, calls.active)
        close()
    end)
end)

test("a blocked Search is reported whatever the client calls it", function()
    withFinder(function()
        local b = openAt(2).browser
        assertTrue(b.searching)
        -- another addon's blocked call is none of Rally's
        A_Admin.FireEvent("ADDON_ACTION_BLOCKED", "Other", "Search()")
        assertTrue(b.searching)
        A_Admin.FireEvent("ADDON_ACTION_BLOCKED", "Bo_Rally", "C_LFGList.Search()")
        assertTrue(b.blocked and not b.searching)
        close()
    end)
end)
