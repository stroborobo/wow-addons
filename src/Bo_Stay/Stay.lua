-- Stay: Blizzard windows keep their state across /reload, per character.
-- One rule per window. Each rule records what Blizzard's own code does
-- (hooksecurefunc, never replacing a function) and puts it back once.
--
-- Taint: putting state back calls Blizzard methods from addon code, which
-- taints the values they set. Done only out of combat; if the tracker's
-- quest item buttons get blocked in combat, this is the cause (accepted).

local db
local RESTORE_PLAYSTYLE = false

-- Objective tracker: the whole tracker and each of its sections.
local TRACKER_MODULES = {
    "ScenarioObjectiveTracker", "UIWidgetObjectiveTracker",
    "CampaignQuestObjectiveTracker", "QuestObjectiveTracker",
    "AdventureObjectiveTracker", "AchievementObjectiveTracker",
    "MonthlyActivitiesObjectiveTracker", "InitiativeTasksObjectiveTracker",
    "BonusObjectiveTracker", "WorldQuestObjectiveTracker",
}

local function trackerFrames()
    local frames = { ObjectiveTrackerFrame = ObjectiveTrackerFrame }
    for _, name in ipairs(TRACKER_MODULES) do
        frames[name] = _G[name]
    end
    return frames
end

local function restoreTracker()
    local saved = db.tracker
    for name, frame in pairs(trackerFrames()) do
        if saved[name] ~= nil and frame.SetCollapsed
            and frame:IsCollapsed() ~= saved[name] then
            frame:SetCollapsed(saved[name])
        end
    end
    -- Hooks only after restoring: Blizzard's own expand calls before this
    -- point (a scenario starting at login) must not overwrite the saved state.
    for name, frame in pairs(trackerFrames()) do
        if frame.SetCollapsed then
            hooksecurefunc(frame, "SetCollapsed", function(_, collapsed)
                db.tracker[name] = collapsed and true or false
            end)
        end
    end
end

-- Professions: the recipe last selected in each profession. Blizzard
-- forgets it on /reload and on switching professions (it then picks the
-- first recipe).
local function professionKey(info)
    return info and info.professionID
end

local function hookProfessions()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if not page then return end

    -- The first selection after opening a profession is Blizzard's own pick
    -- (the first recipe), made inside Init before the restore below runs:
    -- storing it would overwrite the recipe we want back.
    local seenKey
    EventRegistry:RegisterCallback("ProfessionsRecipeListMixin.Event.OnRecipeSelected",
        function(_, recipeInfo, recipeList)
            if recipeList ~= page.RecipeList then return end
            local key = professionKey(page.professionInfo)
            if key ~= seenKey then
                seenKey = key
                return
            end
            if key and recipeInfo and recipeInfo.recipeID then
                db.recipe[key] = recipeInfo.recipeID
            end
        end, "Bo_Stay")

    hooksecurefunc(page, "Init", function(self, professionInfo)
        -- A linked or recrafted recipe was asked for: that wins.
        if not professionInfo or professionInfo.openRecipeID then return end
        local wanted = db.recipe[professionKey(professionInfo)]
        if not wanted or self.RecipeList:GetPreviousRecipeID() == wanted then return end
        local info = C_TradeSkillUI.GetRecipeInfo(wanted)
        if info then
            -- Finds nothing (and changes nothing) if a filter hides it.
            self.RecipeList:SelectRecipe(info, true)
        end
    end)
end

-- Group finder (Forever's vanilla-style LFG): the required play style of a
-- new listing. Blizzard keeps it only until /reload.
local function hookGroupFinder()
    local view = LFGListingFrame and LFGListingFrame.ActivityView
    if not view or not view.PlayStyleDropdown then return end

    hooksecurefunc("LFGListingActivityView_OnPlayStyleSelectedInternal", function(_, playstyle)
        db.playstyle = playstyle
    end)

    -- Off: the value Stay writes taints Blizzard's auto-search after posting
    -- (Search() blocked, browser hangs; taint.log 24 Nov). Kept for a decision
    -- once the ConsolePort test shows whether picking by controller taints too.
    if not RESTORE_PLAYSTYLE then return end
    -- OnShow is bound by name in the XML, so hook the script, not the global.
    view:HookScript("OnShow", function(self)
        if self.generalPlaystyle or not db.playstyle then return end
        LFGListingActivityView_OnPlayStyleSelectedInternal(self, db.playstyle)
        self.PlayStyleDropdown:GenerateMenu()
    end)
end

local f = CreateFrame("Frame")
local trackerDone = false

local function tryTracker()
    if trackerDone or not ObjectiveTrackerFrame then return end
    if InCombatLockdown() then
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    trackerDone = true
    f:UnregisterEvent("PLAYER_REGEN_ENABLED")
    restoreTracker()
end

f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == "Bo_Stay" then
            BoStayDB = BoStayDB or {}
            db = BoStayDB
            db.tracker = db.tracker or {}
            db.recipe = db.recipe or {}
            if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then hookProfessions() end
            if C_AddOns.IsAddOnLoaded("Blizzard_GroupFinder_VanillaStyle") then hookGroupFinder() end
        elseif name == "Blizzard_Professions" and db then
            hookProfessions()
        elseif name == "Blizzard_GroupFinder_VanillaStyle" and db then
            hookGroupFinder()
        end
    else
        tryTracker()
    end
end)
