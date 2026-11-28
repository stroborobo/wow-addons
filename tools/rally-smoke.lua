-- Rally's event handlers after a failed window build: the panel keeps no
-- frame, so a search result or a blocked call must raise nothing. The
-- window itself is covered by tools/sim.sh --test Bo_Rally.
-- Usage: direnv exec . lua tools/rally-smoke.lua   (exit 0 ok, 1 failed)

local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local handler
_G.CreateFrame = function()
    local f = {}
    function f:RegisterEvent() end
    function f:SetScript(_, fn) handler = fn end
    return f
end
_G.Enum = { LFGEntryGeneralPlaystyle = { Learning = 1, FunRelaxed = 2, FunSerious = 3, Expert = 4 } }
_G.SlashCmdList = {}
-- BoCore.panel as Panel.lua does when its build raises: the build has run
-- far enough for Rally to remember its frame, and the handle has none.
local panel
_G.BoCore = { panel = function(spec)
    panel = { build = spec.build }
    function panel:toggle()
        local broken = setmetatable({}, { __index = function() error("broken build") end })
        spec.build(broken)
    end
    return panel
end }

dofile("src/Bo_Rally/Rally.lua")
handler(nil, "ADDON_LOADED", "Bo_Rally")
check("the build fails", pcall(BoRally_Toggle), false)
check("no frame is left", panel.frame, nil)
check("search results raise nothing", pcall(handler, nil, "LFG_LIST_SEARCH_RESULTS_RECEIVED"), true)
check("a failed search raises nothing", pcall(handler, nil, "LFG_LIST_SEARCH_FAILED"), true)
check("a blocked call raises nothing",
    pcall(handler, nil, "ADDON_ACTION_BLOCKED", "Bo_Rally", "Search()"), true)
finish()
