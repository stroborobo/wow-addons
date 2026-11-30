-- Rings: sets up Bo's OPie rings from this repo instead of by hand, through
-- OPie's public API for rings that belong to another addon (SetExternalRing).
-- OPie refuses to overwrite a ring it saved itself, so every ring here has
-- its own name, prefixed "BoRings".
--
-- Data.lua holds the rings. Everything OPie can decide (conditions, unknown
-- spells) stays in the entries OPie reads. This file adds two rules of its
-- own, decided once at login: an entry with `addon = "Name"` stays out when
-- that addon is not loaded, one with `client = { ... }` when the game client
-- is not listed.
-- A ring with a `hotkey` is bound: it is a root, the others are reached
-- through it; every ring has to be nested by some root.
-- A ring with `menu = true` has no entries of its own: the plan makes one
-- macro entry per text of the context's `menu` (the "Bo's stuff" menu), and
-- `/rings menu N` runs the N-th action (the macros of that ring call it).
--
-- The first part is pure (data and context in, rings out) so that
-- tools/rings-describe.lua and the tests run it outside the game; the game's
-- side (login, menu, slash command) is at the end.
local _, ns = ...

local NAME_PREFIX = "BoRings"
local TOKEN_PREFIX = "Bo"
-- Fields of a ring that go to OPie unchanged, besides its name and tokens.
local RING_FIELDS = { "hotkey", "limit" }
-- Fields of an entry that are the addon's own; OPie never sees them.
local OWN_FIELDS = { addon = true, client = true, u = true, opie = true }

---------------------------------------------------------------------- pure

-- The client by its interface number, the way OPie tells it apart: Forever is
-- the range 16001..19999. Nil for any other client.
function ns.clientOf(interface)
    if type(interface) == "number" and interface > 16000 and interface < 20000 then
        return "forever"
    end
end

local function slug(text)
    return (text:lower():gsub("[^%w]", ""))
end

-- A token part OPie can join to the ring's `_u`. It has to stay the same
-- across sessions (OPie keeps rotation state under it), so it comes from what
-- the entry is, not from its position.
local function entryToken(entry)
    if entry.u then return entry.u end
    local kind = entry[1]
    if kind == nil then
        if type(entry.id) == "number" then return "s" .. entry.id end
        return ("m" .. slug(tostring(entry.id))):sub(1, 32)
    end
    return (slug(tostring(kind)) .. slug(tostring(entry[2]))):sub(1, 32)
end

-- One line saying what an entry is, for the left-out list and the tool.
function ns.entryText(entry)
    local text
    if entry[1] then
        text = tostring(entry[1]) .. (entry[2] ~= nil and (" " .. tostring(entry[2])) or "")
    elseif type(entry.id) == "number" then
        text = "spell " .. entry.id
    else
        text = "macro " .. tostring(entry.id):gsub("\r?\n", " | ")
    end
    if entry.label then text = text .. ' "' .. entry.label .. '"' end
    return text
end

-- Everything wrong with the data, as a list of sentences; empty when fine.
local function validate(data)
    local errors = {}
    local function bad(fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end
    if type(data) ~= "table" or type(data.rings) ~= "table" or #data.rings == 0 then
        return { "the data has no rings" }
    end
    local byKey = {}
    for i, ring in ipairs(data.rings) do
        local key = type(ring) == "table" and ring.key
        if type(key) ~= "string" or not key:match("^%u%w*$") then
            bad("ring #%d: `key` must be letters and digits, starting with a capital", i)
        elseif byKey[key] then
            bad("ring %s: the key is used twice", key)
        else
            byKey[key] = ring
            if type(ring.name) ~= "string" or ring.name == "" then bad("ring %s: no `name`", key) end
        end
    end
    local roots = {}
    for _, ring in ipairs(data.rings) do
        if type(ring) == "table" and ring.hotkey ~= nil then
            if type(ring.hotkey) ~= "string" or ring.hotkey == "" then
                bad("ring %s: `hotkey` must be a binding such as \"CTRL-SHIFT-PADLSHOULDER\"", tostring(ring.key))
            end
            roots[#roots + 1] = ring.key
        end
    end
    if #roots == 0 then bad("no ring has a `hotkey`, so nothing opens any ring") end
    for key, ring in pairs(byKey) do
        local tokens = {}
        for i, entry in ipairs(ring) do
            local where = string.format("ring %s, entry %d", key, i)
            if type(entry) ~= "table" then
                bad("%s: not a table", where)
            else
                if entry.addon ~= nil and type(entry.addon) ~= "string" then
                    bad("%s: `addon` must be an addon name", where)
                end
                if entry.client ~= nil then
                    local ok = type(entry.client) == "table" and #entry.client > 0
                    for _, c in ipairs(ok and entry.client or {}) do ok = ok and type(c) == "string" end
                    if not ok then bad('%s: `client` must be a list of client names, e.g. { "forever" }', where) end
                end
                if entry.u ~= nil and not (type(entry.u) == "string" and entry.u:match("^[%w_=/]+$")) then
                    bad("%s: `u` must be letters, digits, _, = or /", where)
                end
                if entry[1] == nil and entry.id == nil then
                    bad("%s: neither an OPie action nor an `id`", where)
                end
                if entry[1] == "ring" then
                    if type(entry[2]) ~= "string" then
                        bad("%s: a ring entry needs the ring's key", where)
                    elseif not entry.opie and not byKey[entry[2]] then
                        bad("%s: nests ring %s, which does not exist", where, entry[2])
                    end
                end
                local token = entryToken(entry)
                if tokens[token] then
                    bad("ring %s: entries %d and %d both get the token %q; give one a `u`", key, tokens[token], i, token)
                end
                tokens[token] = i
            end
        end
    end
    -- cycles and rings nobody reaches; only meaningful once the rings exist
    if #errors == 0 then
        local state, path = {}, {}
        local function visit(key)
            if state[key] == 2 then return end
            if state[key] == 1 then
                local from = 1
                for j, k in ipairs(path) do if k == key then from = j end end
                local loop = {}
                for j = from, #path do loop[#loop + 1] = path[j] end
                bad("cycle: %s -> %s", table.concat(loop, " -> "), key)
                return
            end
            state[key], path[#path + 1] = 1, key
            for _, entry in ipairs(byKey[key]) do
                if entry[1] == "ring" and not entry.opie then visit(entry[2]) end
            end
            path[#path] = nil
            state[key] = 2
        end
        for _, key in ipairs(roots) do visit(key) end
        for key in pairs(byKey) do
            if not state[key] then bad("ring %s is not reachable from a ring with a hotkey", key) end
        end
    end
    table.sort(errors)
    return errors
end

-- Why the addon's own rules leave an entry out, or nil. `built` has the
-- number of entries each finished ring kept.
local function whyLeftOut(entry, context, built)
    if entry.client then
        local listed = false
        for _, c in ipairs(entry.client) do listed = listed or c == context.client end
        if not listed then
            return string.format("client %s is not one of %s", tostring(context.client), table.concat(entry.client, ", "))
        end
    end
    if entry.addon and not (context.addons and context.addons[entry.addon]) then
        return "addon " .. entry.addon .. " is not loaded"
    end
    if entry[1] == "ring" and not entry.opie and built[entry[2]] == 0 then
        return "ring " .. entry[2] .. " has no entries left"
    end
end

-- The addon's own rules applied to the data. Returns
--   { rings = { { key, name, desc }, ... },   inner rings before the rings
--                                              that nest them (a bound
--                                              ring after its own inner
--                                              rings); empty rings are
--                                              not in it
--     leftOut = { { ring, index, entry, why }, ... },
--     noIcon = { text, ... } }   (menu items that bring no icon)
-- or nil and a list of problems when the data is broken. Fresh tables each
-- call: OPie keeps and changes what it is given. OPie joins a ring's `_u`
-- and an entry's `_u` into the entry's token, so the ring part ends in "_"
-- and the keys have none: tokens are unique across all rings.
-- context = { client = "forever", addons = { [addonName] = true, ... },
--             menu = { { text = ..., icon = ... }, ... } }
--             (menu: nil or empty = no menu; an item without an icon is
--             still a ring entry, and is listed in plan.noIcon)
function ns.plan(data, context)
    local errors = validate(data)
    if #errors > 0 then return nil, errors end
    local byKey = {}
    for _, ring in ipairs(data.rings) do byKey[ring.key] = ring end
    local roots, order, seen = {}, {}, {}
    for _, ring in ipairs(data.rings) do
        if ring.hotkey then roots[#roots + 1] = ring.key end
    end
    local function visit(key)
        if seen[key] then return end
        seen[key] = true
        for _, entry in ipairs(byKey[key]) do
            if entry[1] == "ring" and not entry.opie then visit(entry[2]) end
        end
        order[#order + 1] = key
    end
    for _, key in ipairs(roots) do visit(key) end

    local built, leftOut, kept, descs, noIcon = {}, {}, {}, {}, {}
    for _, key in ipairs(order) do
        local ring = byKey[key]
        local desc = { name = ring.name, _u = TOKEN_PREFIX .. key .. "_" }
        for _, field in ipairs(RING_FIELDS) do desc[field] = ring[field] end
        local entries = ring
        if ring.menu then
            -- the token comes from the index: the text may change or repeat
            entries = {}
            for n, item in ipairs(context.menu or {}) do
                local icon = item.icon
                if icon == nil or icon == "" then
                    icon = nil
                    noIcon[#noIcon + 1] = tostring(item.text)
                end
                entries[n] = { id = "/rings menu " .. n, label = tostring(item.text), u = "m" .. n, icon = icon }
            end
        end
        for i, entry in ipairs(entries) do
            local why = whyLeftOut(entry, context, built)
            if why then
                leftOut[#leftOut + 1] = { ring = key, index = i, entry = ns.entryText(entry), why = why }
            else
                local out = {}
                for k, v in pairs(entry) do
                    if not OWN_FIELDS[k] then out[k] = v end
                end
                if entry[1] == "ring" and not entry.opie then
                    out[2] = NAME_PREFIX .. entry[2]
                    kept[key] = kept[key] or {}
                    kept[key][#kept[key] + 1] = entry[2]
                end
                out._u = entryToken(entry)
                desc[#desc + 1] = out
            end
        end
        built[key] = #desc
        descs[key] = desc
    end
    -- a ring only an entry that was left out nests is not worth setting:
    -- outer rings come before the rings they nest when the order is reversed
    local used, rings = {}, {}
    for _, key in ipairs(roots) do used[key] = true end
    for i = #order, 1, -1 do
        local key = order[i]
        if used[key] and built[key] > 0 then
            for _, inner in ipairs(kept[key] or {}) do used[inner] = true end
            table.insert(rings, 1, { key = key, name = NAME_PREFIX .. key, desc = descs[key] })
        end
    end
    return { rings = rings, leftOut = leftOut, noIcon = noIcon }
end

-- Every spell ID the data names, sorted: plain spell entries and the
-- {{spell:a/b/c}} placeholders in macros.
function ns.spellIds(data)
    local seen, ids = {}, {}
    local function add(id)
        id = tonumber(id)
        if id and not seen[id] then seen[id], ids[#ids + 1] = true, id end
    end
    for _, ring in ipairs(data.rings) do
        for _, entry in ipairs(ring) do
            if type(entry.id) == "number" then add(entry.id) end
            if entry[1] == "spell" then add(entry[2]) end
            if type(entry.id) == "string" then
                for list in entry.id:gmatch("{{spell:([%d/]+)}}") do
                    for id in list:gmatch("%d+") do add(id) end
                end
            end
        end
    end
    table.sort(ids)
    return ids
end

-- The spell IDs in the data that `knows(id)` denies.
function ns.unknownSpells(data, knows)
    local unknown = {}
    for _, id in ipairs(ns.spellIds(data)) do
        if not knows(id) then unknown[#unknown + 1] = id end
    end
    return unknown
end

-- The icons of the entries OPie gets that `knows(icon)` denies, as
-- { { ring, index, icon }, ... }. Only icons given as a path or atlas name
-- are checked; a file ID has no cheap check.
function ns.unknownIcons(plan, knows)
    local unknown = {}
    for _, ring in ipairs(plan.rings) do
        for i, entry in ipairs(ring.desc) do
            local icon = entry.icon
            if type(icon) == "string" and not knows(icon) then
                unknown[#unknown + 1] = { ring = ring.key, index = i, icon = icon }
            end
        end
    end
    return unknown
end

-- The unknown icons as one line each, for the chat.
local function iconLines(unknownIcons)
    local lines = {}
    for _, u in ipairs(unknownIcons) do
        lines[#lines + 1] = string.format("  %s #%d: %s", u.ring, u.index, u.icon)
    end
    return lines
end

-- The left-out list as lines for the chat. `unknownIcons` (optional) is
-- ns.unknownIcons' answer; nil leaves the icon check out of the report.
-- `iconsNotChecked` (optional) is why the check could not run.
function ns.leftOutLines(plan, unknown, unknownIcons, iconsNotChecked)
    local lines = {}
    if #plan.leftOut == 0 then
        lines[1] = "Rings: nothing left out by the addon's own rules"
    else
        lines[1] = "Rings: left out by the addon's own rules (" .. #plan.leftOut .. ")"
        for _, l in ipairs(plan.leftOut) do
            lines[#lines + 1] = string.format("  %s #%d %s: %s", l.ring, l.index, l.entry, l.why)
        end
    end
    for _, text in ipairs(plan.noIcon or {}) do
        lines[#lines + 1] = "Rings: Bo's stuff entry " .. text .. " has no icon"
    end
    lines[#lines + 1] = #unknown == 0 and "Rings: this client knows every spell ID in the data"
        or ("Rings: spell IDs this client does not know: " .. table.concat(unknown, ", "))
    if iconsNotChecked then
        lines[#lines + 1] = "Rings: icons not checked: " .. iconsNotChecked
    elseif unknownIcons then
        if #unknownIcons == 0 then
            lines[#lines + 1] = "Rings: this client knows every icon in the data"
        else
            lines[#lines + 1] = "Rings: icons this client does not know (" .. #unknownIcons .. ")"
            for _, line in ipairs(iconLines(unknownIcons)) do lines[#lines + 1] = line end
        end
    end
    return lines
end

------------------------------------------------------------------- the game

-- What the plan needs to know about this game: the client, the loaded
-- addons and the texts of the "Bo's stuff" menu as it is now.
function ns.context()
    local addons = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(i) then addons[name] = true end
    end
    local menu = {}
    for _, item in ipairs(BoStuffMenu or {}) do menu[#menu + 1] = { text = item.text, icon = item.icon } end
    return { client = ns.clientOf((select(4, GetBuildInfo()))), addons = addons, menu = menu }
end

local function knowsSpell(id)
    return C_Spell.GetSpellName(id) ~= nil
end

-- A path is a file the client has, or an atlas name (OPie takes both).
-- Caution: an atlas listed in AtlasInfo can still point to a texture file the
-- client does not ship (it shows green in game), and GetAtlasInfo answers for
-- it all the same. Prefer atlases and paths Blizzard's UI code itself uses.
local function knowsIcon(icon)
    return GetFileIDFromPath(icon) ~= nil or C_Texture.GetAtlasInfo(icon) ~= nil
end

-- The icon check, or nil and why it cannot run (a client without the two
-- functions; the rings load either way).
local function iconCheck()
    if type(GetFileIDFromPath) ~= "function" then return nil, "GetFileIDFromPath is missing" end
    if not (C_Texture and type(C_Texture.GetAtlasInfo) == "function") then
        return nil, "C_Texture.GetAtlasInfo is missing"
    end
    return knowsIcon
end

-- Hands the rings to OPie, inner first: OPie builds a nested ring's entry
-- only from a ring it already knows. Returns true, or false and why not
-- (naming the ring OPie refused).
function ns.apply(context)
    local keeper = OPie and OPie.CustomRings
    if not (keeper and keeper.SetExternalRing) then
        return false, "this OPie has no SetExternalRing"
    end
    local plan, errors = ns.plan(ns.data, context or ns.context())
    if not plan then return false, "the ring data is broken: " .. table.concat(errors or {}, "; ") end
    for _, ring in ipairs(plan.rings) do
        local ok, err = pcall(keeper.SetExternalRing, keeper, ring.name, ring.desc)
        if not ok then return false, ring.name .. ": " .. tostring(err) end
    end
    return true
end

-- Loud when OPie refuses a ring: the rings are set once, at login, and a
-- failure is fixed in the data or by /reload.
local function report(ok, why)
    if not ok then
        print("|cffff4040Rings: OPie did not take the ring: " .. why .. "|r")
    end
end

local function showLeftOut()
    local plan, errors = ns.plan(ns.data, ns.context())
    if not plan then
        print("|cffff4040Rings: the ring data is broken: " .. table.concat(errors or {}, "; ") .. "|r")
        return
    end
    local check, why = iconCheck()
    local lines = ns.leftOutLines(plan, ns.unknownSpells(ns.data, knowsSpell),
        check and ns.unknownIcons(plan, check) or nil, why)
    for _, line in ipairs(lines) do
        print(line)
    end
    -- Kept in the SavedVariables too, so the report can be read from the
    -- file after a reload instead of from the chat.
    BoRingsDB = { leftOut = { at = date("%Y-%m-%d %H:%M"), lines = lines } }
end

-- Runs the N-th action of the "Bo's stuff" menu, the ones the rings list by
-- number.
local function runMenu(arg)
    local n = tonumber(arg)
    local item = n and BoStuffMenu and BoStuffMenu[n]
    if not (item and item.func) then
        print(arg == "" and "Rings: /rings menu needs the number of a Bo's stuff entry"
            or ("Rings: no entry " .. arg .. " in the Bo's stuff menu"))
        return
    end
    item.func()
end

-- In the Bo's stuff menu, and so in the "Rings: Bo's stuff" ring: the check
-- of a class ring's spell IDs is done per character and needs no typing.
BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, {
    text = "Rings: what is left out", func = showLeftOut,
    icon = "Interface\\Icons\\inv_misc_scrollunrolled01",   -- a list (CommunitiesFrame.xml:421)
})

SLASH_BORINGS1 = "/rings"
SlashCmdList.BORINGS = function(msg)
    local menuArg = msg and msg:lower():match("^%s*menu%s*(%S*)")
    if menuArg then runMenu(menuArg) end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function()
    report(ns.apply())
    -- A missing icon shows as a question mark in the ring: say so at login,
    -- loud, not only in the left-out report.
    local plan = ns.plan(ns.data, ns.context())
    local check, why = iconCheck()
    local badIcons = plan and check and ns.unknownIcons(plan, check) or {}
    if plan and #plan.noIcon > 0 then
        print("|cffff4040Rings: " .. #plan.noIcon .. " Bo's stuff entries have no icon (\"Rings: what is left out\" lists them): "
            .. plan.noIcon[1] .. (#plan.noIcon > 1 and ", ..." or "") .. "|r")
    end
    if not check then
        print("|cffff4040Rings: icons not checked: " .. why .. "|r")
    elseif #badIcons > 0 then
        print("|cffff4040Rings: " .. #badIcons .. " icons this client does not know (\"Rings: what is left out\" lists them): "
            .. badIcons[1].ring .. " #" .. badIcons[1].index .. " " .. badIcons[1].icon .. (#badIcons > 1 and ", ..." or "") .. "|r")
    end
    -- OPie's public API sets no options; its slash command does.
    local opie = SlashCmdList.OPIE
    for _, command in ipairs(ns.data.opie or {}) do
        if opie then
            opie(command)
        else
            print("|cffff4040Rings: OPie has no slash command, not set: " .. command .. "|r")
        end
    end
end)
