-- Bo_Core outside the game: the settings that save only what differs, the
-- list rows clipped above the top, the per-character store and the macro
-- keeper, each against stubs of the WoW API.
-- Usage: direnv exec . lua tools/core-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

-- The pieces need no frames at load time; Panel.lua does and is left to
-- the simulator test (sim/tests/Bo_Core).
local settings = stubs.settings()
local fire = stubs.frames()
for _, f in ipairs({ "Core.lua", "List.lua", "Settings.lua", "Loot.lua", "Tooltip.lua", "Store.lua", "Macros.lua" }) do
    assert(loadfile("src/Bo_Core/" .. f))("Bo_Core", {})
end

-- booleanSetting
do
    local db = { on = true, off = true }
    BoCore.booleanSetting({}, "T_on", "on", db, "On", true)
    check("a stored value equal to the default is dropped", db.on, nil)
    local s = settings.T_on
    check("an untouched setting reads the default", s.get(), true)
    s.set(false)
    check("a changed value is stored", db.on, false)
    s.set(true)
    check("setting it back to the default stores nothing", db.on, nil)
    BoCore.booleanSetting({}, "T_off", "off", db, "Off", false)
    check("a value that differs from the default stays", db.off, true)
end

-- scrollList and clipRows
do
    local ok, err = pcall(BoCore.scrollList, {}, {})
    check("scrollList without entries fails", ok, false)
    check("and says what is missing", tostring(err):find("opts.entries", 1, true) ~= nil, true)

    _G.InCombatLockdown = function() return false end
    local function widget(h)
        local w = { h = h, shown = true }
        function w:GetHeight() return self.h end
        function w:SetShown(v) self.shown = v end
        function w:IsProtected() return false end
        return w
    end
    local above, edge, below = widget(20), widget(20), widget(20)
    local clipped = {}
    local scroll = {
        boEntries = function()
            return { { widget = above, y = 0 }, { widget = edge, y = 20, h = 20 }, { widget = below, y = 60 } }
        end,
        boOnClip = function(entry, shown) clipped[#clipped + 1] = tostring(entry.y) .. "=" .. tostring(shown) end,
        GetVerticalScroll = function() return 30 end,
    }
    BoCore.clipRows(scroll)
    check("a row with its middle above the top hides", above.shown, false)
    check("a row with its middle at the top stays", edge.shown, true)
    check("a row below stays", below.shown, true)
    check("onClip hears every row", table.concat(clipped, " "), "0=false 20=true 60=true")
end

-- characterStore
do
    local guid
    _G.UnitGUID = function() return guid end
    _G.UnitName = function() return "Player" end
    _G.GetRealmName = function() return "Realm" end
    local db = { weapons = {
        ["Player-"] = { a = "empty realm", b = "only here" },
        ["Player-Realm"] = { a = "full realm" },
        ["Other-Realm"] = { a = "someone else" },
    } }
    check("nil before the character has a GUID", BoCore.characterStore(db, "weapons"), nil)
    check("and nothing created then", db.weapons["Player-1"], nil)
    guid = "Player-1"
    local store = BoCore.characterStore(db, "weapons")
    check("created under the GUID", db.weapons["Player-1"], store)
    check("the full realm wins over the empty one", store.a, "full realm")
    check("entries of the empty realm move too", store.b, "only here")
    check("the old keys are gone", db.weapons["Player-"] == nil and db.weapons["Player-Realm"] == nil, true)
    check("other characters stay", db.weapons["Other-Realm"].a, "someone else")
    store.c = 1
    check("created once, then the same table", BoCore.characterStore(db, "weapons"), store)
    check("a new section starts empty", next(BoCore.characterStore(db, "other")), nil)
    check("a missing db fails loudly", pcall(BoCore.characterStore, nil, "weapons"), false)
end

-- ensureMacro, against a macro list kept like the client's: account macros
-- at 1..MAX_ACCOUNT, character macros after them.
do
    local MAX_ACCOUNT, MAX_CHARACTER = 4, 2
    _G.Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = MAX_ACCOUNT, MAX_CHARACTER_MACROS = MAX_CHARACTER } }
    local accountMacros, characterMacros, combat, calls
    local function reset(account, character)
        accountMacros, characterMacros, combat, calls = account, character, false, {}
    end
    local function at(index)
        if index > MAX_ACCOUNT then return characterMacros[index - MAX_ACCOUNT] end
        return accountMacros[index]
    end
    _G.InCombatLockdown = function() return combat end
    _G.GetNumMacros = function() return #accountMacros, #characterMacros end
    _G.GetMacroInfo = function(i) local m = at(i) if m then return m.name, m.icon, m.body end end
    _G.GetMacroBody = function(i) return at(i).body end
    _G.GetMacroIndexByName = function(name)
        for i, m in ipairs(accountMacros) do if m.name == name then return i end end
        for i, m in ipairs(characterMacros) do if m.name == name then return MAX_ACCOUNT + i end end
        return 0
    end
    _G.EditMacro = function(i, _, icon, body)
        local m = at(i)
        calls[#calls + 1] = "edit " .. m.name
        if icon then m.icon = icon end
        m.body = body
    end
    _G.CreateMacro = function(name, icon, body, perCharacter)
        calls[#calls + 1] = "create " .. name
        table.insert(perCharacter and characterMacros or accountMacros, { name = name, icon = icon, body = body })
    end
    local function status(spec) local s, r = BoCore.ensureMacro(spec) return tostring(s) .. (r and " " .. r or "") end

    reset({ { name = "Other", body = "x", icon = 1 } }, {})
    check("creates a missing macro", status({ name = "A", body = "/a", icon = 7 }), "created")
    check("as an account macro", accountMacros[2].name .. " " .. accountMacros[2].icon, "A 7")
    check("leaves an equal body (trailing space ignored)", status({ name = "A", body = "/a\n", icon = 7 }), "ok")
    check("without writing", #calls, 1)
    accountMacros[2].body, accountMacros[2].icon = "/old  ", 99
    check("updates a drifted body", status({ name = "A", body = "/a", icon = 7 }), "updated")
    check("with the icon", accountMacros[2].body .. " " .. accountMacros[2].icon, "/a 7")
    accountMacros[2].body, accountMacros[2].icon = "/old", 99
    check("keepIcon updates the body only", status({ name = "A", body = "/a", icon = 7, keepIcon = true }), "updated")
    check("and keeps the icon", accountMacros[2].icon, 99)
    check("rewrite writes an equal body", status({ name = "A", body = "/a", icon = 8, rewrite = true }), "updated")
    check("to reset the icon", accountMacros[2].icon, 8)

    combat = true
    check("refuses in combat", status({ name = "B", body = "/b", icon = 7 }), "false combat")
    combat = false
    check("and wrote nothing", #accountMacros, 2)

    reset({}, {})
    check("refuses before the macros are loaded", status({ name = "B", body = "/b", icon = 7 }),
        "false macros not loaded")
    check("and created nothing", #calls, 0)
    reset({}, { { name = "C", body = "/c" } })
    check("a character macro alone shows they are loaded", BoCore.macrosLoaded(), true)
    reset({}, {})
    fire("UPDATE_MACROS")
    check("an account without macros gets its first once the client announced them",
        status({ name = "B", body = "/b", icon = 7 }), "created")

    reset({ { name = "1" }, { name = "2" }, { name = "3" }, { name = "4" } }, {})
    check("reports no free account slot", status({ name = "B", body = "/b", icon = 7 }), "false no free slot")
    check("a character macro still fits", status({ name = "B", body = "/b", icon = 7, scope = "character" }),
        "created")
    check("among the character's macros", characterMacros[1].name, "B")

    reset({ { name = "W", body = "/account", icon = 1 } }, { { name = "C", body = "/c" }, { name = "D", body = "/d" } })
    check("character scope finds an account macro of the name",
        status({ name = "W", body = "/new", icon = 7, scope = "character" }), "updated")
    check("and keeps it there", accountMacros[1].body, "/new")
    check("characterOnly never takes the account macro",
        status({ name = "W", body = "/mine", icon = 7, scope = "characterOnly" }), "false no free slot")
    table.remove(characterMacros)
    check("characterOnly creates its own", status({ name = "W", body = "/mine", icon = 7, scope = "characterOnly" }),
        "created")
    check("beside the untouched account one", accountMacros[1].body .. " " .. characterMacros[2].body, "/new /mine")
    check("and finds its own next time", status({ name = "W", body = "/mine2", icon = 7, scope = "characterOnly" }),
        "updated")
    check("written to the character macro", characterMacros[2].body .. " " .. accountMacros[1].body, "/mine2 /new")

    reset({ { name = "Other", body = "x" } }, { { name = "C", body = "/c", icon = 1 } })
    check("character scope finds a macro among the character's",
        status({ name = "C", body = "/c2", icon = 7, scope = "character" }), "updated")
    check("and writes it in place", characterMacros[1].body .. " " .. #accountMacros .. " " .. #characterMacros,
        "/c2 1 1")
    check("character scope creates among the character's while the account has room",
        status({ name = "N", body = "/n", icon = 7, scope = "character" }), "created")
    check("not in the account", #accountMacros .. " " .. characterMacros[2].name, "1 N")
    check("character scope reports a full character", status({ name = "M", body = "/m", icon = 7, scope = "character" }),
        "false no free slot")
    check("a macro that exists is still updated when all slots are full",
        status({ name = "N", body = "/n2", icon = 7, scope = "character" }), "updated")
    reset({ { name = "S", body = "/account" } }, { { name = "S", body = "/character" } })
    check("the same name in both: character scope takes the account's, as the client does",
        status({ name = "S", body = "/new", icon = 7, scope = "character" }) .. " " .. accountMacros[1].body
            .. " " .. characterMacros[1].body, "updated /new /character")
    check("a stored body with trailing space equals a clean one", (function()
        accountMacros[1].body = "/new \n"
        return status({ name = "S", body = "/new", icon = 7 })
    end)(), "ok")

    -- Each rejected input must reach ensureMacro's own error, not crash
    -- somewhere on the way.
    for what, spec in pairs({
        ["no table"] = "x",
        ["a missing name"] = { body = "/a", icon = 7 },
        ["an empty name"] = { name = "", body = "/a", icon = 7 },
        ["a body that is no string"] = { name = "A", body = 1, icon = 7 },
        ["a missing icon"] = { name = "A", body = "/a" },
        ["a bad scope"] = { name = "A", body = "/a", icon = 7, scope = "x" },
    }) do
        local ok, err = pcall(BoCore.ensureMacro, spec)
        check(what .. " fails with ensureMacro's message", not ok and tostring(err):find("needs a name", 1, true) ~= nil,
            true)
    end
    check("a bad scope fails loudly", pcall(BoCore.ensureMacro, { name = "A", body = "/a", icon = 7, scope = "x" }),
        false)
    check("a missing icon fails loudly", pcall(BoCore.ensureMacro, { name = "A", body = "/a" }), false)
end

-- ownLoot: only the player's own lines count, with or without a count
do
    local link, n = BoCore.ownLoot("You receive loot: |cff|Hitem:10940::|h[Strange Dust]|h|rx2.")
    check("own line with a count", tostring(link) .. " " .. tostring(n),
        "|cff|Hitem:10940::|h[Strange Dust]|h|r 2")
    link, n = BoCore.ownLoot("You receive loot: |Hitem:10978::|h[Shard]|h|r.")
    check("own line without a count", n, 1)
    check("someone else's line", BoCore.ownLoot("Mate receives loot: |Hitem:10978::|h[Shard]|h|r."), nil)
end

-- showTooltip: refilled on a modifier change while GameTooltip is still the
-- owner's, left alone once it isn't.
do
    local owner, shown, fills = nil, false, 0
    _G.GameTooltip = {
        SetOwner = function(_, o) owner = o end,
        GetOwner = function() return owner end,
        IsShown = function() return shown end,
        Show = function() shown = true end,
    }
    local a, b = {}, {}
    BoCore.showTooltip(a, function() fills = fills + 1 end)
    check("filled once on show", fills, 1)
    fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
    check("refilled when a modifier changes", fills, 2)
    check("the owner stays", owner, a)
    owner = b -- another frame took the tooltip
    fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
    check("not refilled for someone else's tooltip", fills, 2)
    owner = a
    fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
    check("stopped for good once the owner was lost", fills, 2)
    BoCore.showTooltip(a, function() fills = fills + 1 end)
    shown = false -- hidden: the mouse left
    fire("MODIFIER_STATE_CHANGED", "LCTRL", 0)
    check("not refilled once hidden", fills, 3)
end

finish()
