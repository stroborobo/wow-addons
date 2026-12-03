-- Rings outside the game: the data in src/Bo_Rings/Data.lua goes to OPie at
-- login as ring descriptions (inner rings first, the root bound to the
-- left shoulder, tokens OPie accepts and keeps unique), the addon's own
-- rules (`addon`, `client`) leave entries out and say so, everything else is
-- passed through unchanged; a `menu` ring has one macro entry per action of
-- the Bo's stuff menu, /rings menu N runs that action; the menu entry "Rings:
-- what is left out" reports what is left out and which spells the client lacks;
-- an OPie without the API, one that refuses and broken data are reported, not
-- ignored.
-- Usage: direnv exec . lua tools/rings-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local fire = stubs.frames()
_G.SlashCmdList = {}
-- OPie's slash command, as the game has it once OPie is loaded
local opieCommands = {}
SlashCmdList.OPIE = function(args) opieCommands[#opieCommands + 1] = args end
_G.date = function() return "2026-01-01 12:00" end
local printed = {}
_G.print = function(s) printed[#printed + 1] = s end

local loaded, interface = { AllTheThings = true, ForeverDungeonJournal = true, Bo_Zap = true, RXPGuides = true, Bo_Fluffy = true, Bo_Twirl = true }, 16001
_G.C_AddOns = {
    GetNumAddOns = function() return 7 end,
    GetAddOnInfo = function(i) return ({ "OPie", "AllTheThings", "ForeverDungeonJournal", "Bo_Zap", "RXPGuides", "Bo_Fluffy", "Bo_Twirl" })[i] end,
    IsAddOnLoaded = function(i) return loaded[({ "OPie", "AllTheThings", "ForeverDungeonJournal", "Bo_Zap", "RXPGuides", "Bo_Fluffy", "Bo_Twirl" })[i]] or i == 1 end,
}
_G.GetBuildInfo = function() return "1.60.1", "1", "Jan 1 2026", interface end
local unknownSpell = {}
-- icons the client knows: every path, except the ones a test names
local unknownIcon = {}
_G.GetFileIDFromPath = function(path) return not unknownIcon[path] and 1 or nil end
_G.C_Texture = { GetAtlasInfo = function() return nil end }
_G.C_Spell = { GetSpellName = function(id) return not unknownSpell[id] and ("Spell " .. id) or nil end }

local calls, refuse = {}, nil
_G.OPie = { CustomRings = {
    SetExternalRing = function(self, name, desc)
        if refuse then error(refuse) end
        calls[#calls + 1] = { self = self, name = name, desc = desc }
    end,
} }

local ns = {}
assert(loadfile("src/Bo_Rings/Data.lua"))("Bo_Rings", ns)
assert(loadfile("src/Bo_Rings/Rings.lua"))("Bo_Rings", ns)
check("nothing is set before login", #calls, 0)
fire("PLAYER_LOGIN")
check("login sets every ring, the Bo's stuff ring with its one entry", #calls, 38)
check("through OPie's keeper", calls[1].self, OPie.CustomRings)
check("a quiet login", #printed, 0)
check("login gives OPie its settings through its slash command", table.concat(opieCommands, "; "), "set-gamepad-switch always")
local stuffAtLogin
for _, c in ipairs(calls) do if c.name == "BoRingsBoStuff" then stuffAtLogin = c.desc end end
check("the menu ring is set at login with one entry", stuffAtLogin and #stuffAtLogin, 1)
check("whose macro runs the Rings menu entry", stuffAtLogin and stuffAtLogin[1].id, "/rings menu 1")
check("labelled with the entry's text", stuffAtLogin and stuffAtLogin[1].label, "Rings: what is left out")

local byName, index = {}, {}
for i, c in ipairs(calls) do byName[c.name], index[c.name] = c.desc, i end
local root = byName.BoRingsRoot
local order = {}
for i, c in ipairs(calls) do order[c.name] = i end
check("the state ring is set before Quest Items embeds it", order.BoRingsState < order.BoRingsQuestItems, true)
check("the root has its binding", root.hotkey, "CTRL-SHIFT-PADLSHOULDER")
local hotkeys = 0
for _, c in ipairs(calls) do if c.desc.hotkey then hotkeys = hotkeys + 1 end end
check("only the root and the class ring are bound", hotkeys, 2)
-- the window entries of Panels: every tab one entry, conditions only on what
-- State.lua keeps current, macros short enough for a macro
local function labels(ring)
    local t = {}
    for _, e in ipairs(ring) do t[#t + 1] = e.label or e[2] end
    return table.concat(t, ",")
end
check("Root has six entries, no menu ring", #root, 6)
check("Panels has six slots in a fixed order", labels(byName.BoRingsPanels),
    "Collections,BoRingsAllTheThings,BoRingsKnowledge,Calendar,BoRingsLegacy,BoRingsSocial")
check("Knowledge holds the two addon windows", labels(byName.BoRingsKnowledge), "Dungeon Journal,RXP Guide")
check("System holds reload, OPie Settings, then the Twirl entries", labels(byName.BoRingsSystem), "Reload,OPie Settings,Twirl,Twirl: Fishing,Twirl: Default")
check("Bo's stuff is in Util", labels(byName.BoRingsUtil), "Fluffy: pet,BoRingsSystem,BoRingsBoStuff")
check("the state ring is embedded in Quest Items", byName.BoRingsQuestItems[#byName.BoRingsQuestItems].embed, true)
check("the state ring", labels(byName.BoRingsState), "Leave Vehicle / Taxi,Leave Dungeon,Enter Dungeon,Leave Party")
check("the social tabs", labels(byName.BoRingsSocial), "Friends,Recent Allies,Friend Requests,Raid,Guild")
check("the legacy tabs", labels(byName.BoRingsLegacy), "Rewards,Challenges,Trees")
local conditionsOk, longest = true, 0
for _, name in ipairs({ "BoRingsPanels", "BoRingsState", "BoRingsSocial", "BoRingsLegacy" }) do
    for _, e in ipairs(byName[name]) do
        if e.show and not (e.show:match("^%[bostate:%a+%]$") or e.show == "[boguild]" or e.show == "[alliance]" or e.show == "[horde]") then conditionsOk = false end
        if e.id and #e.id > longest then longest = #e.id end
    end
end
check("window conditions are ones State.lua sets", conditionsOk, true)
check("every window macro fits in 255 characters", longest <= 255, true)
check("Guild shows only in a guild", byName.BoRingsSocial[5].show, "[boguild]")
check("the class ring has its own binding", byName.BoRingsClass.hotkey, "CTRL-SHIFT-PADRSHOULDER")
check("the class ring keeps its name", byName.BoRingsClass.name, "Rings: Class")
check("the root keeps its name", root.name, "Rings: Root")

-- every nested ring of ours exists and was set before the ring that nests it;
-- OPie's own ring is passed on by its own name
local nestedOk, sawOpie = true, false
for _, c in ipairs(calls) do
    for _, e in ipairs(c.desc) do
        if e[1] == "ring" then
            if e[2] == "RaidSymbols" then
                sawOpie = true
            else
                nestedOk = nestedOk and index[e[2]] ~= nil and index[e[2]] < index[c.name]
            end
        end
    end
end
check("inner rings are set before the rings that nest them", nestedOk, true)
check("OPie's own Target Markers ring is nested by its own name", sawOpie, true)
check("the quest items ring nests it", byName.BoRingsQuestItems[5][1] .. " " .. byName.BoRingsQuestItems[5][2], "ring RaidSymbols")

-- OPie's rule for a token: ring prefix plus entry part, letters first, valid
-- characters; unique across all rings (the nested ring entries live in the
-- parent ring).
local seen, good = {}, true
for _, c in ipairs(calls) do
    check(c.name .. " has a token prefix", type(c.desc._u), "string")
    for _, e in ipairs(c.desc) do
        local token = c.desc._u .. e._u
        good = good and token:match("^[A-Za-z][A-Za-z0-9_=/]*$") ~= nil and not seen[token]
        seen[token] = true
    end
end
check("every entry has its own valid token", good, true)

-- entries OPie decides on pass through unchanged
local util, trade = byName.BoRingsUtil, byName.BoRingsTradeSkills
check("a plain spell stays a spell entry", byName.BoRingsTeleports[3].id, 556)
check("the Fluffy entry is a slash command with its icon", util[1].id .. " " .. util[1].icon, "/fluffy pet Interface\\Icons\\INV_Box_PetCarrier_01")
check("it comes before the System ring", util[2][2], "BoRingsSystem")
check("the mount entry is gone", util[1][1], nil)
check("a macro with ranks stays as written", trade[2].id, "/cast {{spell:3908/3909/3910/12180}}")
check("an own spell entry hides itself through the placeholder", trade[12].id .. tostring(trade[12].show), "/cast {{spell:818}}nil")
check("a texture path is an icon OPie takes as it is", trade[2].icon, "Interface\\Icons\\Trade_Tailoring")
local allIcons = true
for _, e in ipairs(trade) do allIcons = allIcons and e.icon ~= nil end
check("every Trade Skills entry has its own icon", allIcons, true)
check("an OPie condition is passed through", byName.BoRingsQuestItems[1].show, "[nodupeab]")
check("the extension entry is written as OPie reads it", byName.BoRingsQuestItems[2][1] .. " " .. byName.BoRingsQuestItems[2][2], "opie.ext xact")
check("embed stays", root[3].embed, false)
local panels = byName.BoRingsPanels
check("the addon rule is the addon's own: OPie never sees it", panels[2].addon, nil)
check("nor the token source", panels[2].u, nil)
check("nor the OPie flag", byName.BoRingsQuestItems[5].opie, nil)
check("the Knowledge slot has its icon", panels[3].icon, "UI-HUD-MicroMenu-AdventureGuide-Up")

-- the class ring: one embedded ring per class, each limited to its class
local class = byName.BoRingsClass
check("the class ring nests one ring per class", #class, 5)
for i, want in ipairs({ { "Warlock", "WARLOCK", 6 }, { "Paladin", "PALADIN", 6 }, { "Mage", "MAGE", 5 },
    { "Shaman", "SHAMAN", 6 }, { "Priest", "PRIEST", 1 } }) do
    local e, ring = class[i], byName["BoRingsClass" .. want[1]]
    check(want[1] .. ": nested by its own name", e[1] .. " " .. e[2], "ring BoRingsClass" .. want[1])
    check(want[1] .. ": embedded in the class ring", e.embed, true)
    check(want[1] .. ": limited to its class", ring.limit, want[2])
    check(want[1] .. ": entries", #ring, want[3])
end
check("Warlock demons open as a sub-ring", byName.BoRingsClassWarlock[1].embed, false)
check("a plain spell entry for the Mage", byName.BoRingsClassMage[1].id, 5504)
check("Shaman: imbues first, then four element sub-rings, open as sub-rings", (function()
    local keys = {}
    for i = 1, 5 do
        local e = byName.BoRingsClassShaman[i]
        keys[i] = e[2] .. tostring(e.embed)
    end
    return table.concat(keys, " ")
end)(), "BoRingsClassShamanImbuesfalse BoRingsClassShamanEarthfalse BoRingsClassShamanFirefalse BoRingsClassShamanWaterfalse BoRingsClassShamanAirfalse")
check("Shaman: Water Walking last", byName.BoRingsClassShaman[6].id, 546)
for _, want in ipairs({ { "Earth", 5, 8071 }, { "Fire", 4, 3599 }, { "Water", 6, 5394 }, { "Air", 6, 8177 }, { "Imbues", 4, 8017 } }) do
    local ring = byName["BoRingsClassShaman" .. want[1]]
    check("Shaman " .. want[1] .. ": entries", #ring, want[2])
    check("Shaman " .. want[1] .. ": starts with the rank-1 spell", ring[1].id, want[3])
    check("Shaman " .. want[1] .. ": no class limit of its own", ring.limit, nil)
end
check("Priest: Shadowform", byName.BoRingsClassPriest[1].id, 15473)
check("a spell with ranks is a macro with the placeholder", byName.BoRingsClassWarlock[2].id, "/cast {{spell:6201/6202/5699/11729/11730}}")
check("the Soulstone macro keeps its show condition", byName.BoRingsClassWarlock[3].show, "[known:693]")
check("no [mod] condition anywhere in the class rings", (function()
    for name, desc in pairs(byName) do
        if name:find("^BoRingsClass") then
            for _, e in ipairs(desc) do
                if tostring(e.id):find("mod", 1, true) or tostring(e.show):find("mod", 1, true) then return false end
            end
        end
    end
    return true
end)(), true)

-- plan: pure, rules by context
local data = ns.data
local plan = ns.plan(data, { client = "forever", addons = { AllTheThings = true, ForeverDungeonJournal = true, Bo_Zap = true, RXPGuides = true, Bo_Fluffy = true, Bo_Twirl = true } })
check("all addons, no menu: only the empty menu ring's entry is left out", #plan.leftOut, 1)
check("all addons, no menu: 37 rings", #plan.rings, 37)
local menuPlan = ns.plan(data, { client = "forever", addons = { AllTheThings = true, ForeverDungeonJournal = true, Bo_Zap = true, RXPGuides = true, Bo_Fluffy = true, Bo_Twirl = true },
    menu = { { text = "Probe: one", icon = "Interface\\Icons\\One" }, { text = "Probe: two", icon = 123 } } })
check("a menu of two: nothing left out", #menuPlan.leftOut, 0)
check("a menu of two: 38 rings", #menuPlan.rings, 38)
local stuff
for _, r in ipairs(menuPlan.rings) do if r.key == "BoStuff" then stuff = r.desc end end
check("the menu ring has one entry per text", #stuff, 2)
check("each entry is a macro for its index", stuff[1].id .. "|" .. stuff[2].id, "/rings menu 1|/rings menu 2")
check("labelled with the text", stuff[1].label .. "|" .. stuff[2].label, "Probe: one|Probe: two")
check("tokens come from the index", stuff[1]._u .. "|" .. stuff[2]._u, "m1|m2")
check("the addon's own menu field is not passed on", stuff.menu, nil)
check("each entry gets its item's icon", stuff[1].icon .. "|" .. stuff[2].icon, "Interface\\Icons\\One|123")
check("every item brought an icon", #menuPlan.noIcon, 0)
local noIconPlan = ns.plan(data, { client = "forever", addons = {},
    menu = { { text = "Probe: one", icon = "x" }, { text = "Probe: bare" }, { text = "Probe: empty", icon = "" } } })
check("items without an icon are listed", table.concat(noIconPlan.noIcon, "|"), "Probe: bare|Probe: empty")
local noIconStuff
for _, r in ipairs(noIconPlan.rings) do if r.key == "BoStuff" then noIconStuff = r.desc end end
check("and still are ring entries", noIconStuff and #noIconStuff, 3)
local reported = ns.leftOutLines(noIconPlan, {})
local sayings = {}
for _, l in ipairs(reported) do if l:find("has no icon", 1, true) then sayings[#sayings + 1] = l end end
check("the report says so, one line each", table.concat(sayings, "|"),
    "Rings: Bo's stuff entry Probe: bare has no icon|Rings: Bo's stuff entry Probe: empty has no icon")
plan = ns.plan(data, { client = "forever", addons = {} })
check("no addons: ten entries left out", #plan.leftOut, 10)
check("the ATT ring says why", plan.leftOut[9].why, "addon AllTheThings is not loaded")
check("no menu: the nesting entry is left out, with the reason", plan.leftOut[5].entry .. ": " .. plan.leftOut[5].why, "ring BoStuff: ring BoStuff has no entries left")
check("no addons: Knowledge is dropped from Panels and reported, not set empty", plan.leftOut[10].entry .. ": " .. plan.leftOut[10].why, "ring Knowledge: ring Knowledge has no entries left")
check("no addons: the ATT sub-ring is not set", #plan.rings, 35)
local panelsDesc
for _, r in ipairs(plan.rings) do if r.key == "Panels" then panelsDesc = r.desc end end
check("no addons: Panels drops the empty Knowledge slot", #panelsDesc .. panelsDesc[#panelsDesc][2], "4BoRingsSocial")

local tiny = {
    rings = {
        { key = "A", name = "A", hotkey = "CTRL-X",
            { id = "/one", client = { "forever" } },
            { id = "/two", client = { "retail" } },
            { id = "/three", client = { "retail", "forever" }, addon = "X" },
            { "ring", "B" },
            { "ring", "C" },
        },
        { key = "B", name = "B", { id = "/b", client = { "retail" } } },
        { key = "C", name = "C", { id = "/c" } },
    },
}
plan = ns.plan(tiny, { client = "forever", addons = { X = true } })
check("client rule: listed client stays, others go", #plan.rings[#plan.rings].desc, 3)
check("client rule names the client", plan.leftOut[2].why, "client forever is not one of retail")
check("a ring left empty is left out, with its nesting entry", plan.leftOut[3].why, "ring B has no entries left")
check("the empty ring is not set", #plan.rings, 2)
plan = ns.plan(tiny, { client = "forever", addons = {} })
check("addon and client rules are both checked", plan.leftOut[3].why, "addon X is not loaded")
plan = ns.plan(tiny, { client = nil, addons = {} })
check("an unknown client keeps no client-ruled entry", #plan.rings[#plan.rings].desc, 1)
local again = ns.plan(tiny, { client = "forever", addons = { X = true } })
local first = ns.plan(tiny, { client = "forever", addons = { X = true } })
check("each call gets fresh tables", again.rings[1].desc ~= first.rings[1].desc, true)

-- every ring with a hotkey is a root; hotkey and limit reach OPie unchanged
local two = ns.plan({ rings = {
    { key = "A", name = "A", hotkey = "CTRL-A", { "ring", "AI" } },
    { key = "AI", name = "AI", limit = "MAGE", { id = "/a" } },
    { key = "B", name = "B", hotkey = "CTRL-B", { "ring", "AI" }, { "ring", "BI" } },
    { key = "BI", name = "BI", { id = "/b" } },
} }, { client = "forever", addons = {} })
local keys = {}
for _, r in ipairs(two.rings) do keys[#keys + 1] = r.key end
check("two roots: inner rings first, each root after its own", table.concat(keys, " "), "AI A BI B")
check("two roots: both are bound", two.rings[2].desc.hotkey .. " " .. two.rings[4].desc.hotkey, "CTRL-A CTRL-B")
check("a ring limit reaches OPie", two.rings[1].desc.limit, "MAGE")
check("an unlimited ring has none", two.rings[3].desc.limit, nil)

-- broken data is refused, with what is wrong
local function broken(rings)
    local r, errors = ns.plan({ rings = rings }, { client = "forever", addons = {} })
    return r, errors and table.concat(errors, " | ") or nil
end
local r, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { "ring", "Nope" } } })
check("a missing nested ring is refused", r, nil)
check("and named", why, "ring A, entry 1: nests ring Nope, which does not exist")
_, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { "ring", "B" } }, { key = "B", name = "B", { "ring", "A" } } })
check("a cycle is refused", why, "cycle: A -> B -> A")
_, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { id = "/x" }, { id = "/x", label = "again" } } })
check("a duplicate token is refused", why:find("both get the token", 1, true) ~= nil, true)
_, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { id = "/x" }, { id = "/x", u = "other" } } })
check("a hand-set token resolves it", why, nil)
_, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { id = "/x" } }, { key = "B", name = "B", { id = "/y" } } })
check("a ring nobody reaches is refused", why, "ring B is not reachable from a ring with a hotkey")
_, why = broken({ { key = "A", name = "A", { id = "/x" } } })
check("data without a bound ring is refused", why, "no ring has a `hotkey`, so nothing opens any ring")
_, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { id = "/x" } }, { key = "B", name = "B", hotkey = "", { id = "/y" } } })
check("an empty hotkey is refused", why, "ring B: `hotkey` must be a binding such as \"CTRL-SHIFT-PADLSHOULDER\"")
_, why = broken({ { key = "A", name = "A", hotkey = "CTRL-X", { id = "/x", client = "forever" } } })
check("a client rule must be a list", why:find("`client` must be a list", 1, true) ~= nil, true)
_, why = broken({ { key = "a_b", name = "A" } }, "a_b")
check("a key with an underscore is refused", why:find("`key` must be letters", 1, true) ~= nil, true)

-- the client
check("Forever by its interface number", ns.clientOf(16001), "forever")
check("OPie's range for it ends below 20000", ns.clientOf(19999), "forever")
check("not Classic Era", ns.clientOf(11509), nil)
check("not TBC Classic", ns.clientOf(20506), nil)
check("not Retail", ns.clientOf(120105), nil)
check("not the number just below the range", ns.clientOf(16000), nil)
check("not a missing number", ns.clientOf(nil), nil)

-- spells
local ids = ns.spellIds(data)
local have = {}
for _, id in ipairs(ids) do have[id] = true end
check("spell IDs come from plain spells", have[18960], true)
check("and from every rank in a placeholder", have[12180] and have[3908], true)
local several = ns.spellIds({ rings = { { key = "A", name = "A", { id = "/cast {{spell:7}}; {{spell:8}}" } } } })
check("and from a macro with several placeholders", several[1] .. "," .. several[2], "7,8")
check("the list is sorted", ids[1] < ids[#ids], true)
check("exactly those", table.concat(ns.unknownSpells({ rings = { { key = "A", name = "A", hotkey = "CTRL-X",
    { id = "/cast {{spell:1/2}}" }, { id = 3 } } } }, function(id) return id == 2 end), ","), "1,3")

-- menu entry
check("one entry in the Bo's stuff menu", #BoStuffMenu, 1)
check("it reports what is left out", BoStuffMenu[1].text, "Rings: what is left out")
check("and brings its own icon", BoStuffMenu[1].icon, "Interface\\Icons\\inv_misc_scrollunrolled01")
ns.apply()
check("applying again sets every ring again", #calls, 76)
check("the class ring last again", calls[#calls].name, "BoRingsClass")

printed = {}
loaded, unknownSpell = {}, { [3909] = true, [818] = true }
BoStuffMenu[1].func()
check("left out: the heading counts", printed[1], "Rings: left out by the addon's own rules (9)")
check("left out: Twirl", printed[2], '  System #3 macro /twirl "Twirl": addon Bo_Twirl is not loaded')
check("left out: Twirl: Fishing", printed[3], '  System #4 macro /twirl profile Fishing "Twirl: Fishing": addon Bo_Twirl is not loaded')
check("left out: Twirl: Default", printed[4], '  System #5 macro /twirl profile Default "Twirl: Default": addon Bo_Twirl is not loaded')
check("left out: Fluffy", printed[5], '  Util #1 macro /fluffy pet "Fluffy: pet": addon Bo_Fluffy is not loaded')
check("left out: Zap", printed[6], '  TradeSkills #8 macro /zap "Zap": addon Bo_Zap is not loaded')
check("left out: the Dungeon Journal entry", printed[7], '  Knowledge #1 macro /dj "Dungeon Journal": addon ForeverDungeonJournal is not loaded')
check("left out: the RXP entry", printed[8], '  Knowledge #2 macro /rxp toggle "RXP Guide": addon RXPGuides is not loaded')
check("left out: the ATT ring", printed[9], "  Panels #2 ring AllTheThings: addon AllTheThings is not loaded")
check("left out: the empty Knowledge ring", printed[10], "  Panels #3 ring Knowledge: ring Knowledge has no entries left")
check("left out: spells the client lacks", printed[11], "Rings: spell IDs this client does not know: 818, 3909")
check("the report is kept for the SavedVariables, with its time", BoRingsDB.leftOut.at, "2026-01-01 12:00")
check("line for line as printed", BoRingsDB.leftOut.lines[11], printed[11])
printed = {}
loaded, unknownSpell = { AllTheThings = true, ForeverDungeonJournal = true, Bo_Zap = true, RXPGuides = true, Bo_Fluffy = true, Bo_Twirl = true }, {}
BoStuffMenu[1].func()
check("the entry reports too: nothing left out with the menu entry", printed[1], "Rings: nothing left out by the addon's own rules")
check("and finds every spell", printed[2], "Rings: this client knows every spell ID in the data")

-- the Bo's stuff menu: the rings take its texts when they are set
local ran = {}
_G.BoStuffMenu = {
    { text = "Probe: one", func = function() ran[#ran + 1] = 1 end, icon = "Interface\\Icons\\One" },
    { text = "Probe: two", func = function() ran[#ran + 1] = 2 end, icon = 123 },
}
local before = #calls
printed = {}
ns.apply()
check("with a menu the rings are 38", #calls - before, 38)
local setStuff
for i = before + 1, #calls do if calls[i].name == "BoRingsBoStuff" then setStuff = calls[i].desc end end
check("the menu ring is set with both entries", setStuff and #setStuff, 2)
SlashCmdList.BORINGS("menu 2")
check("/rings menu 2 runs the second action", table.concat(ran, ","), "2")
printed = {}
SlashCmdList.BORINGS("menu 9")
check("/rings menu 9 reports", printed[1], "Rings: no entry 9 in the Bo's stuff menu")
SlashCmdList.BORINGS("menu")
check("/rings menu without a number reports", printed[2], "Rings: /rings menu needs the number of a Bo's stuff entry")
check("and nothing ran", table.concat(ran, ","), "2")
_G.BoStuffMenu = nil
calls = {}

-- icons the client does not know: said loud at login, and in the report
unknownIcon["ui-hud-minimap-calendar-button"] = true
unknownIcon["friends-icon-tab-raid"] = true
printed = {}
fire("PLAYER_LOGIN")
local iconLine
for _, line in ipairs(printed) do if line:find("icons this client does not know", 1, true) then iconLine = line end end
check("login says how many icons are unknown", iconLine and iconLine:find("2 icons this client does not know", 1, true) ~= nil, true)
check("and names the first", iconLine and iconLine:find("Social #4 friends-icon-tab-raid", 1, true) ~= nil, true)
printed = {}
local reportPlan = ns.plan(ns.data, { client = "forever", addons = {} })
local bad = ns.unknownIcons(reportPlan, function(icon) return not unknownIcon[icon] end)
check("the check finds both icons", #bad, 2)
local report = ns.leftOutLines(reportPlan, {}, bad)
check("the report has the icon heading", report[#report - 2], "Rings: icons this client does not know (2)")
check("and one line per icon", report[#report - 1] .. "|" .. report[#report],
    "  Social #4: friends-icon-tab-raid|  Panels #2: ui-hud-minimap-calendar-button")
check("a number is not checked", #ns.unknownIcons({ rings = { { key = "X", desc = { { icon = 1 } } } } }, function() return false end), 0)
unknownIcon = {}
check("no unknown icons: the report says so", ns.leftOutLines(reportPlan, {}, {})[#ns.leftOutLines(reportPlan, {}, {})], "Rings: this client knows every icon in the data")
check("without the icon check the report has no icon line", ns.leftOutLines(reportPlan, {})[#ns.leftOutLines(reportPlan, {})]:find("icon", 1, true), nil)
calls = {}

-- a client without the icon functions: said once, loud; the rings still load
-- and the report names the reason instead of failing
local savedFile = _G.GetFileIDFromPath
_G.GetFileIDFromPath = nil
printed = {}
fire("PLAYER_LOGIN")
check("without GetFileIDFromPath the rings still load", #calls, 37)
local notChecked = 0
for _, line in ipairs(printed) do if line:find("icons not checked: GetFileIDFromPath is missing", 1, true) then notChecked = notChecked + 1 end end
check("and login says so once", notChecked, 1)
local notCheckedLines = ns.leftOutLines(reportPlan, {}, nil, "GetFileIDFromPath is missing")
check("the report says why icons were not checked", notCheckedLines[#notCheckedLines], "Rings: icons not checked: GetFileIDFromPath is missing")
_G.GetFileIDFromPath = savedFile
_G.C_Texture = nil
printed = {}
fire("PLAYER_LOGIN")
check("without C_Texture too", printed[#printed]:find("C_Texture.GetAtlasInfo is missing", 1, true) ~= nil, true)
_G.C_Texture = { GetAtlasInfo = function() return nil end }
calls = {}

-- failures are reported
printed = {}
refuse = "A ring with this name already exists and cannot be modified"
fire("PLAYER_LOGIN")
local last = printed[#printed]
check("a refusal is reported", last:find("OPie did not take the ring", 1, true) ~= nil, true)
check("with OPie's reason", last:find("cannot be modified", 1, true) ~= nil, true)
check("and the ring's name", last:find("BoRingsSystem", 1, true) ~= nil, true)
refuse = nil

local saved = ns.data
ns.data = { rings = { { key = "A", name = "A", hotkey = "CTRL-X", { "ring", "Nope" } } } }
local ok, reason = ns.apply()
check("broken data is not handed to OPie", tostring(ok) .. " " .. tostring(reason):sub(1, 25), "false the ring data is broken: ")
check("and nothing was set", #calls, 0)
ns.data = saved

OPie.CustomRings = {}
ok, reason = ns.apply()
check("an OPie without the API is reported", tostring(ok) .. " " .. tostring(reason), "false this OPie has no SetExternalRing")

finish()
