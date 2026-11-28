-- Stay: Blizzard windows keep their state across /reload, per character.
-- One rule per window. Each rule records what Blizzard's own code does
-- (hooksecurefunc, never replacing a function) and puts it back once.
--
-- Taint: putting state back calls Blizzard methods from addon code, which
-- taints the values they set. So a rule only fits a window whose later
-- updates never touch protected or secret data. The objective tracker
-- failed that: its restored collapse state tainted every later tracker
-- update, which then hit secret auras (BugSack 26 Nov, ShouldShowMawBuffs). The
-- group finder's play style failed it too: the restored value tainted
-- Blizzard's search after posting (taint.log 24 Nov).

local db

-- Professions: the recipe last selected in each profession. Blizzard
-- forgets it on /reload and on switching professions (it then picks the
-- first recipe).
--
-- Keyed by the base profession: a recipe opened by a toast or the stone
-- macro opens its expansion's skill line (Blacksmithing 2938, Probe 27
-- Nov), the profession button the base line (164). Same idiom as
-- Blizzard's Crafting page (parentProfessionID or professionID).
local function professionKey(info)
    return info and (info.parentProfessionID or info.professionID)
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
            if not key or key ~= restoredKey then return end
            if id == askedID or id == info.openRecipeID then return end
            askedID = nil
            db.recipe[key] = id
        end, "Bo_Stay")

    hooksecurefunc(page, "Init", function(self, professionInfo)
        local key = professionKey(professionInfo)
        if not key or key == restoredKey then return end
        restoredKey = key
        -- A recipe was asked for: that wins.
        askedID = professionInfo.openRecipeID
        if askedID then return end
        local wanted = db.recipe[key]
        if not wanted or self.RecipeList:GetPreviousRecipeID() == wanted then return end
        local info = C_TradeSkillUI.GetRecipeInfo(wanted)
        if info then
            -- Finds nothing (and changes nothing) if a filter hides it.
            self.RecipeList:SelectRecipe(info, true)
        end
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == "Bo_Stay" then
            BoStayDB = BoStayDB or {}
            db = BoStayDB
            db.tracker, db.playstyle = nil, nil -- state of the two dropped rules
            db.recipe = db.recipe or {}
            if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then hookProfessions() end
        elseif name == "Blizzard_Professions" and db then
            hookProfessions()
        end
    end
end)
