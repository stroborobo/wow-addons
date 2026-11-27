-- Stay: Blizzard windows keep their state across /reload, per character.
-- One rule per window. Each rule records what Blizzard's own code does
-- (hooksecurefunc, never replacing a function) and puts it back once.
--
-- Taint: putting state back calls Blizzard methods from addon code, which
-- taints the values they set. So a rule only fits a window whose later
-- updates never touch protected or secret data. The objective tracker
-- failed that: its restored collapse state tainted every later tracker
-- update, which then hit secret auras (BugSack 26 Nov, ShouldShowMawBuffs).

local db
local RESTORE_PLAYSTYLE = false

-- Professions: the recipe last selected in each profession. Blizzard
-- forgets it on /reload and on switching professions (it then picks the
-- first recipe).
local function professionKey(info)
    return info and info.professionID
end

-- TODO(chore): diagnosis for the recipe memory (27 Nov: a pick after the
-- stone macro seemed lost); drop once it behaves in the game.
local function debug(msg) print("|cff88ccffStay:|r " .. msg) end
local function recipeName(id)
    local info = id and C_TradeSkillUI.GetRecipeInfo(id)
    return (info and info.name or "?") .. " (" .. tostring(id) .. ")"
end

local function hookProfessions()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if not page then return end

    -- Restore once per profession per opening of the window. Blizzard calls
    -- Init again on every list update (learning a recipe, a filter); a
    -- restore there would undo what was picked since.
    local restoredKey
    -- A recipe someone asked for (a toast, a link, Quartermaster's stone
    -- macro) is shown but not remembered: only Bo's own pick is. Blizzard
    -- selects it again on each list update, so it stays known until another
    -- recipe is picked.
    local askedID
    ProfessionsFrame:HookScript("OnHide", function() restoredKey, askedID = nil, nil end)

    -- Blizzard's own pick in the first Init (the first recipe) comes before
    -- the restore below: storing it would overwrite the recipe we want back.
    EventRegistry:RegisterCallback("ProfessionsRecipeListMixin.Event.OnRecipeSelected",
        function(_, recipeInfo, recipeList)
            if recipeList ~= page.RecipeList or not (recipeInfo and recipeInfo.recipeID) then return end
            local info = page.professionInfo
            local key = professionKey(info)
            local id = recipeInfo.recipeID
            if not key or key ~= restoredKey then
                debug("not remembered, before restore: " .. recipeName(id))
                return
            end
            if id == askedID or id == info.openRecipeID then
                debug("not remembered, asked for: " .. recipeName(id))
                return
            end
            askedID = nil
            db.recipe[key] = id
            debug("remembered: " .. recipeName(id))
        end, "Bo_Stay")

    hooksecurefunc(page, "Init", function(self, professionInfo)
        local key = professionKey(professionInfo)
        if not key or key == restoredKey then return end
        restoredKey = key
        -- A recipe was asked for: that wins.
        askedID = professionInfo.openRecipeID
        if askedID then
            debug("opened " .. key .. ", asked for " .. recipeName(askedID) .. ", no restore")
            return
        end
        local wanted = db.recipe[key]
        debug("opened " .. key .. ", restore " .. recipeName(wanted))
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
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == "Bo_Stay" then
            BoStayDB = BoStayDB or {}
            db = BoStayDB
            db.tracker = nil -- the dropped tracker rule's state
            db.recipe = db.recipe or {}
            if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then hookProfessions() end
            if C_AddOns.IsAddOnLoaded("Blizzard_GroupFinder_VanillaStyle") then hookGroupFinder() end
        elseif name == "Blizzard_Professions" and db then
            hookProfessions()
        elseif name == "Blizzard_GroupFinder_VanillaStyle" and db then
            hookGroupFinder()
        end
    end
end)
