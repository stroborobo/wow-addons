-- Stay's recipe restore against a fake profession window that calls Init
-- the way Blizzard_ProfessionsCrafting does: Init selects a recipe (the one
-- asked for, else the previous one, else the first) and fires
-- OnRecipeSelected; Stay's hook runs after. Blizzard calls Init again on
-- every list update, which must not undo a pick made since.
-- Usage: direnv exec . lua tools/stay-smoke.lua   (exit 0 ok, 1 failed)

local hooks, callbacks, scripts = {}, {}, {}
local PROF = 2871
local recipes = { [1] = "first", [2] = "saved", [3] = "picked", [4] = "toast" }

local list = { selected = nil }
function list:GetPreviousRecipeID() return self.selected end
function list:SelectRecipe(info)
    self.selected = info.recipeID
    for _, cb in ipairs(callbacks) do cb(nil, info, self) end
end

local page = { RecipeList = list }
function page:Init(info)
    self.professionInfo = info
    local id = info.openRecipeID or self.RecipeList:GetPreviousRecipeID() or 1
    self.RecipeList:SelectRecipe({ recipeID = id })
end

_G.ProfessionsFrame = { CraftingPage = page }
function ProfessionsFrame:HookScript(name, fn) scripts[name] = fn end
_G.hooksecurefunc = function(t, name, fn)
    local orig = t[name]
    t[name] = function(...) orig(...); fn(...) end
end
_G.EventRegistry = { RegisterCallback = function(_, _, fn) callbacks[#callbacks + 1] = fn end }
_G.C_TradeSkillUI = { GetRecipeInfo = function(id) return recipes[id] and { recipeID = id } end }
_G.C_AddOns = { IsAddOnLoaded = function(n) return n == "Blizzard_Professions" end }
local onEvent
_G.CreateFrame = function()
    return { RegisterEvent = function() end, SetScript = function(_, _, fn) onEvent = fn end }
end
_G.BoStayDB = { recipe = { [PROF] = 2 }, tracker = { ObjectiveTrackerFrame = true } }

assert(loadfile("src/Bo_Stay/Stay.lua"))("Bo_Stay", {})
onEvent(nil, "ADDON_LOADED", "Bo_Stay")

local failed = false
local function check(what, want)
    local got = list.selected
    print((got == want and "ok   " or "FAIL ") .. what .. ": " .. recipes[got])
    failed = failed or got ~= want
end

-- first opening after /reload, through a "new recipe learned" toast
page:Init({ professionID = PROF, openRecipeID = 4 })
page:Init({ professionID = PROF })
check("toast opens its recipe, a list update keeps it", 4)
assert(BoStayDB.recipe[PROF] == 4, "toast recipe not stored")
scripts.OnHide()
list.selected = nil -- as after /reload: Blizzard picks the first recipe
page:Init({ professionID = PROF })
check("next opening: the saved recipe is back", 4)
list:SelectRecipe({ recipeID = 3 })
page:Init({ professionID = PROF })
check("list update keeps the pick", 3)
assert(BoStayDB.tracker == nil, "tracker state not dropped")
if failed then os.exit(1) end
print("ok")
