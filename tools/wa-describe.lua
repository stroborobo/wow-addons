-- Describe WeakAuras as they render, not as they are stored.
--
-- Usage: lua tools/wa-describe.lua <WeakAuras.lua> [--all] [id ...]
--   Without ids: every top-level group with at least one loaded aura, and
--   its children. --all includes auras switched off (load.use_never).
--
-- Writes Markdown to stdout. Every stored field is either interpreted in
-- a section or listed under "Raw" with its value, false included, so
-- nothing gets lost in the reading.
--
-- The rules below follow the WeakAuras source (RegionPrototype.lua,
-- Group.lua, DynamicGroup.lua, SubRegionTypes/*.lua, WeakAuras.lua
-- AnchorFrame and FixGroupChildrenOrderImpl), read 24 Nov 2026:
-- * A group is a 2 x 2 frame, its selfPoint forced to CENTER (BOTTOMLEFT
--   with information.groupOffset); its scale applies to all children.
-- * A child with anchorFrameType SCREEN (or MOUSE) inside a group sits on
--   the group's CENTER, whatever its anchorPoint says; SELECTFRAME uses the
--   named frame and the stored anchorPoint; UIPARENT uses UIParent.
-- * Offsets count in the region's own scale, so on screen they grow by
--   the product of all scales above and including it.
-- * Frame levels follow controlledChildren order: later children lie on
--   top; within a region, later sub-regions lie on top.
-- * A sub-region in anchor_mode "area" spans its region; its xOffset and
--   yOffset grow it on each side (not shift it), and width/height are
--   ignored. Only anchor_mode "point" uses width, height and offsets as
--   position.
-- * A missing field takes the region type's default; false values are
--   stored as false and matter (conditions setting a property to false).

local path = arg[1]
if not path then
    io.stderr:write("usage: lua tools/wa-describe.lua <WeakAuras.lua> [--all] [id ...]\n")
    os.exit(2)
end
local ok, err = pcall(dofile, path)
if not ok or type(WeakAurasSaved) ~= "table" or type(WeakAurasSaved.displays) ~= "table" then
    io.stderr:write("cannot read WeakAurasSaved.displays from " .. path .. ": " .. tostring(err) .. "\n")
    os.exit(1)
end
local D = WeakAurasSaved.displays

local all, wanted = false, {}
for i = 2, #arg do
    if arg[i] == "--all" then all = true else wanted[#wanted + 1] = arg[i] end
end

-- fields that carry no meaning for the look or behaviour
local NOISE = {
    uid = true, internalVersion = true, tocversion = true, semver = true, url = true,
    preferToUpdate = true, version = true, source = true, wagoID = true,
    authorOptions = true, config = true, id = true, parent = true,
    controlledChildren = true, thumbnailIcon = true, desc = true,
}

local function fmt(v)
    if type(v) == "string" then return (string.format("%q", v):gsub("\\\n", "\\n")) end
    if type(v) == "number" then return (string.format("%.4g", v)) end
    return tostring(v)
end

-- flat key list of a table, keeping false and empty strings
local function flatten(t, prefix, out)
    out = out or {}
    for k, v in pairs(t) do
        local key = prefix .. tostring(k)
        if type(v) == "table" then
            if next(v) == nil then out[key] = "{}" else flatten(v, key .. ".", out) end
        else
            out[key] = v
        end
    end
    return out
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

-- region type defaults that change the reading when a field is missing
local DEFAULTS = {
    group = { anchorPoint = "CENTER", anchorFrameType = "SCREEN", xOffset = 0, yOffset = 0,
        scale = 1, frameStrata = 1, border = false },
    dynamicgroup = { anchorPoint = "CENTER", anchorFrameType = "SCREEN", xOffset = 0, yOffset = 0,
        selfPoint = "TOP", grow = "DOWN", align = "CENTER", space = 2, stagger = 0,
        sort = "none", border = false, scale = 1 },
    other = { anchorPoint = "CENTER", selfPoint = "CENTER", anchorFrameType = "SCREEN",
        xOffset = 0, yOffset = 0, frameStrata = 1 },
}

local function field(d, key)
    if d[key] ~= nil then return d[key] end
    local def = DEFAULTS[d.regionType] or DEFAULTS.other
    return def[key]
end

local function isGroup(d) return d.regionType == "group" or d.regionType == "dynamicgroup" end

local function scaleOf(d)
    if not isGroup(d) then return 1 end
    local s = d.scale
    return (type(s) == "number" and s > 0 and s <= 10) and s or 1
end

-- the effective scale: product of the scales of the region and its groups
local function effectiveScale(d)
    local s = scaleOf(d)
    local p = d.parent and D[d.parent]
    while p do
        s = s * scaleOf(p)
        p = p.parent and D[p.parent]
    end
    return s
end

local function loaded(d)
    return not (d.load and d.load.use_never)
end

local function anyLoaded(d)
    if loaded(d) and not isGroup(d) then return true end
    for _, c in ipairs(d.controlledChildren or {}) do
        if D[c] and anyLoaded(D[c]) then return true end
    end
    return false
end

-- Anchor as WeakAuras resolves it. Returns frame, anchorPoint, selfPoint, note.
local function anchor(d)
    local t = field(d, "anchorFrameType")
    local self = isGroup(d) and d.regionType == "group"
        and ((d.information and d.information.groupOffset) and "BOTTOMLEFT" or "CENTER")
        or field(d, "selfPoint")
    local point = field(d, "anchorPoint")
    local frame, note
    if t == "SCREEN" or t == "MOUSE" then
        if d.parent then
            frame = "group " .. fmt(d.parent)
            if point ~= "CENTER" then note = "stored anchorPoint " .. point .. " is ignored inside a group" end
            point = "CENTER"
        else
            frame = "UIParent (screen)"
        end
        if d.anchorFrameFrame then
            note = (note and note .. "; " or "") .. "anchorFrameFrame " .. fmt(d.anchorFrameFrame)
                .. " is ignored with anchorFrameType " .. t
        end
    elseif t == "UIPARENT" then
        frame = "UIParent"
    elseif t == "SELECTFRAME" then
        frame = d.anchorFrameFrame or "(none: falls back to the parent)"
    else
        frame = t
    end
    if isGroup(d) and d.regionType == "group" and d.selfPoint and d.selfPoint ~= self then
        note = (note and note .. "; " or "") .. "stored selfPoint " .. d.selfPoint .. " is replaced by " .. self
    end
    return frame, point, self, note
end

-- position of the region's anchor point relative to the nearest frame
-- that is not a WeakAuras group, when the chain allows summing
local function absolute(d)
    local x, y, chain = 0, 0, {}
    local cur = d
    while cur do
        local s = effectiveScale(cur)
        x = x + field(cur, "xOffset") * s
        y = y + field(cur, "yOffset") * s
        local frame, point, self = anchor(cur)
        chain[#chain + 1] = (cur.id or "?")
        if not frame:find("^group ") then
            return string.format("%s %s of the outermost region at %s %s %+.1f, %+.1f (screen units)",
                self, "point", frame, point, x, y), chain
        end
        if self ~= "CENTER" and cur ~= d then
            return nil, chain -- a group not anchored by its centre: no simple sum
        end
        cur = cur.parent and D[cur.parent]
    end
end

local out = {}
local function w(s) out[#out + 1] = s or "" end

-- Frame levels as FixGroupChildrenOrderImpl assigns them: each child 4
-- above the one before (0 with sharedFrameLevel), groups recursively.
local LEVEL = {}
local function assignLevels(d, level)
    LEVEL[d.id] = level
    local step = d.sharedFrameLevel and 0 or 4
    for _, c in ipairs(d.controlledChildren or {}) do
        local cd = D[c]
        if cd then
            level = level + step
            if isGroup(cd) then
                local stop = assignLevels(cd, level)
                if not d.sharedFrameLevel then level = stop end
            else
                LEVEL[c] = level
            end
        end
    end
    return level
end
for id, d in pairs(D) do
    if not d.parent then d.id = d.id or id; assignLevels(d, 0) end
end

local STRATA = { "inherited", "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG",
    "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }

local function describeAnimation(d, used)
    if not d.animation then return end
    for k in pairs(flatten(d.animation, "animation.")) do used[k] = true end
    local parts = {}
    for _, phase in ipairs({ "start", "main", "finish" }) do
        local a = d.animation[phase]
        local t = a and a.type or "none"
        if t == "preset" then
            parts[#parts + 1] = phase .. " preset " .. tostring(a.preset)
        elseif t == "custom" then
            local l = { phase .. " custom" }
            for _, k in ipairs({ "duration", "duration_type", "use_alpha", "alpha", "use_scale",
                "scalex", "scaley", "use_translate", "x", "y", "use_color", "colorType", "easeType" }) do
                if a[k] ~= nil then l[#l + 1] = k .. " " .. fmt(a[k]) end
            end
            parts[#parts + 1] = table.concat(l, ", ")
        else
            parts[#parts + 1] = phase .. " none"
        end
    end
    w("- Animation: " .. table.concat(parts, "; "))
end

local function describeSub(i, sub, d, s, used)
    local key = "subRegions." .. i .. "."
    local t = sub.type
    used[key .. "type"] = true
    local function u(k) used[key .. k] = true; return sub[k] end
    local line = "  " .. i .. ". " .. tostring(t)
    if t == "subtexture" or t == "subcirculartexture" or t == "sublineartexture" then
        local tex = u("textureTexture")
        local mode = u("anchor_mode") or "area"
        line = line .. " " .. fmt(tex)
        if mode == "area" then
            local gx, gy = u("xOffset") or 0, u("yOffset") or 0
            u("width"); u("height"); u("anchor_area"); u("anchor_point"); u("self_point")
            local rw, rh = d.width, d.height
            if rw and rh then
                line = line .. string.format(": fills the region %s x %s, grown by %s/%s on each side = %s x %s (screen %.1f x %.1f)",
                    fmt(rw), fmt(rh), fmt(gx), fmt(gy), fmt(rw + 2 * gx), fmt(rh + 2 * gy),
                    (rw + 2 * gx) * s, (rh + 2 * gy) * s)
            else
                line = line .. ": fills the region, grown by " .. fmt(gx) .. "/" .. fmt(gy) .. " on each side"
            end
            if sub.width or sub.height then
                line = line .. "; stored width/height " .. fmt(sub.width) .. " x " .. fmt(sub.height) .. " ignored"
            end
        else
            local wd, ht, sc = u("width") or 32, u("height") or 32, u("scale") or 1
            line = line .. string.format(": %s x %s at scale %s (screen %.1f x %.1f), its %s on region %s %+g, %+g",
                fmt(wd), fmt(ht), fmt(sc), wd * sc * s, ht * sc * s, tostring(u("self_point")),
                tostring(u("anchor_point")), u("xOffset") or 0, u("yOffset") or 0)
        end
        local vis = u("textureVisible")
        line = line .. (vis == false and "; hidden by default" or "")
        local c = sub.textureColor
        if c then
            for k = 1, 4 do used[key .. "textureColor." .. k] = true end
            if not (c[1] == 1 and c[2] == 1 and c[3] == 1 and c[4] == 1) then
                line = line .. string.format("; tint %s %s %s alpha %s", fmt(c[1]), fmt(c[2]), fmt(c[3]), fmt(c[4]))
            end
        end
    elseif t == "subtext" then
        local txt = u("text_text")
        line = line .. " " .. fmt(txt) .. string.format(", %s %s %s",
            tostring(u("text_font")), tostring(u("text_fontSize")), tostring(u("text_fontType")))
        line = line .. ", at " .. tostring(u("text_anchorPoint") or sub.anchor_point) .. " "
            .. fmt(u("text_anchorXOffset") or 0) .. "," .. fmt(u("text_anchorYOffset") or 0)
        local vis = u("text_visible")
        line = line .. (vis == false and "; hidden by default" or (vis == nil and "; text_visible not stored (default true)" or ""))
    elseif t == "subborder" then
        line = line .. string.format(" %s, size %s, offset %s", tostring(u("border_edge")),
            tostring(u("border_size")), tostring(u("border_offset")))
        local vis = u("border_visible")
        line = line .. (vis == false and "; hidden by default" or "")
    elseif t == "subglow" then
        line = line .. " " .. tostring(u("glowType")) .. (u("glow") and ", on" or ", off by default")
    end
    w(line)
end

local function describeConditions(d, used)
    if not d.conditions or #d.conditions == 0 then return end
    w("- Conditions (later ones win):")
    for i, c in ipairs(d.conditions) do
        local ck = c.check or {}
        local cond
        if ck.trigger == -2 then
            cond = "any/all of nested checks"
        else
            cond = string.format("trigger %s %s %s %s", tostring(ck.trigger), tostring(ck.variable),
                tostring(ck.op or "="), fmt(ck.value))
        end
        for _, ch in ipairs(c.changes or {}) do
            local v = ch.value
            local vs = v == nil and "(value not stored: false or unset)" or fmt(v)
            if type(v) == "table" then vs = "{" .. table.concat((function()
                local t = {} for _, x in ipairs(v) do t[#t + 1] = fmt(x) end return t end)(), ", ") .. "}" end
            w(string.format("  %d. if %s: %s = %s", i, cond, tostring(ch.property), vs))
        end
    end
    for k in pairs(flatten(d.conditions, "conditions.")) do used[k] = true end
end

local function describeTriggers(d, used)
    local tr = d.triggers
    if not tr then return end
    w("- Triggers: mode " .. tostring(tr.activeTriggerMode) .. ", " .. (tr.disjunctive or "all"))
    used["triggers.activeTriggerMode"] = true
    used["triggers.disjunctive"] = true
    for i, t in ipairs(tr) do
        local tt = t.trigger or {}
        local pre = "triggers." .. i .. ".trigger."
        used[pre .. "type"] = true
        local parts = { "type " .. tostring(tt.type) }
        local keys = {}
        for _, k in ipairs(sortedKeys(tt)) do
            local cleu = k == "subeventPrefix" or k == "subeventSuffix"
            if k ~= "type" and not (cleu and tt.event ~= "Combat Log") then keys[#keys + 1] = k end
            if cleu then used[pre .. k] = true end
        end
        for _, k in ipairs(keys) do
            local v = tt[k]
            if v ~= nil then
                if type(v) == "table" then
                    local l = {}
                    for _, x in ipairs(v) do l[#l + 1] = fmt(x) end
                    v = "{" .. table.concat(l, ", ") .. "}"
                elseif type(v) == "string" and #v > 80 then
                    v = fmt(v:sub(1, 80)) .. "…"
                else
                    v = fmt(v)
                end
                parts[#parts + 1] = k .. " " .. v
                used[pre .. k] = true
                if type(tt[k]) == "table" then
                    for kk in pairs(flatten(tt[k], pre .. k .. ".")) do used[kk] = true end
                end
            end
        end
        w("  " .. i .. ". " .. table.concat(parts, ", "))
    end
end

local LOAD_SKIP = { talent = true, talent2 = true, talent3 = true }
-- Only tristate options read use_X = false as "not X" (Prototypes.lua,
-- load_prototype); for the others false means switched off, or for a
-- multiselect the multi mode with the values in X.multi.
local TRISTATE = { alive = true, combat = true, dragonriding = true, encounter = true,
    engraving = true, hardcore = true, mounted = true, petbattle = true, pvpmode = true,
    vehicle = true, vehicleUi = true, warmode = true }

local function describeLoad(d, used)
    if not d.load then return end
    local parts = {}
    for _, k in ipairs(sortedKeys(d.load)) do
        local v = d.load[k]
        if not LOAD_SKIP[k] and type(k) == "string" and k:find("^use_") then
            local name = k:sub(5)
            if v == true then
                local val = d.load[name]
                if type(val) == "table" then
                    val = val.single or (function()
                        local l = {}
                        for kk, vv in pairs(val.multi or {}) do if vv then l[#l + 1] = tostring(kk) end end
                        table.sort(l)
                        return table.concat(l, "/")
                    end)()
                end
                parts[#parts + 1] = val ~= nil and (name .. " = " .. fmt(val)) or ("only when " .. name)
            elseif v == false and TRISTATE[name] then
                parts[#parts + 1] = "not when " .. name
            elseif v == false and type(d.load[name]) == "table" and d.load[name].multi then
                local l = {}
                for kk, vv in pairs(d.load[name].multi) do if vv then l[#l + 1] = tostring(kk) end end
                table.sort(l)
                if #l > 0 then parts[#parts + 1] = name .. " one of " .. table.concat(l, "/") end
            end
        end
    end
    for k in pairs(flatten(d.load, "load.")) do used[k] = true end
    if #parts > 0 then w("- Load: " .. table.concat(parts, "; ")) end
end

local function describe(id, depth, order, siblings)
    local d = D[id]
    if not d then w("- missing aura " .. fmt(id)); return end
    if not all and not anyLoaded(d) then return end
    local used = {}
    local s = effectiveScale(d)
    local hashes = string.rep("#", math.min(depth + 2, 6))
    w(hashes .. " " .. id)
    w()
    w("- Type: " .. tostring(d.regionType) .. (loaded(d) and "" or " (switched off: load.use_never)"))
    if order then
        w(string.format("- Stacking: child %d of %d in its group, frame level %s (higher lies on top)",
            order, siblings, tostring(LEVEL[id])))
    end
    local strata = field(d, "frameStrata")
    if strata and strata ~= 1 then w("- Strata: " .. tostring(STRATA[strata] or strata)) end
    local frame, point, self, note = anchor(d)
    local inDynamic = d.parent and D[d.parent] and D[d.parent].regionType == "dynamicgroup"
    if inDynamic then
        w("- Anchor: placed by the dynamic group's layout, in controlledChildren order; own anchor fields unused")
    else
        w(string.format("- Anchor: its %s on %s %s, offset %s, %s (stored units)", self, frame, point,
            fmt(field(d, "xOffset")), fmt(field(d, "yOffset"))))
        if note then w("  - Note: " .. note) end
    end
    for _, k in ipairs({ "anchorFrameType", "anchorFrameFrame", "anchorPoint", "selfPoint", "xOffset", "yOffset",
        "anchorFrameParent", "frameStrata" }) do used[k] = true end
    local abs = not inDynamic and absolute(d)
    if abs and d.parent then w("- On screen: " .. abs) end
    if isGroup(d) then
        w("- Scale: " .. fmt(scaleOf(d)) .. (s ~= scaleOf(d) and (", effective " .. fmt(s)) or ""))
        used.scale = true
        if d.regionType == "dynamicgroup" then
            w(string.format("- Layout: grow %s, align %s, space %s, stagger %s, sort %s",
                tostring(field(d, "grow")), tostring(field(d, "align")), tostring(field(d, "space")),
                tostring(field(d, "stagger")), tostring(field(d, "sort"))))
            for _, k in ipairs({ "grow", "align", "space", "stagger", "sort", "animate" }) do used[k] = true end
        end
        if d.border then
            w(string.format("- Border: %s size %s, offset %s, backdrop %s", tostring(d.borderEdge),
                tostring(d.borderSize), tostring(d.borderOffset), tostring(d.borderBackdrop)))
        else
            w("- Border: none (border settings stored but unused)")
        end
        for k in pairs(d) do if type(k) == "string" and k:find("^border") or k == "backdropColor" then used[k] = true end end
    else
        if d.width and d.height then
            w(string.format("- Size: %s x %s, effective scale %s (screen %.1f x %.1f)", fmt(d.width), fmt(d.height),
                fmt(s), d.width * s, d.height * s))
        end
        used.width = true; used.height = true
        if d.texture then w("- Texture: " .. fmt(d.texture)); used.texture = true end
        if d.color then
            local c = d.color
            w(string.format("- Colour: %s %s %s alpha %s", fmt(c[1]), fmt(c[2]), fmt(c[3]), fmt(c[4])))
            for k = 1, 4 do used["color." .. k] = true end
        end
    end
    if d.subRegions and #d.subRegions > 0 then
        w("- Sub-regions (later ones lie on top):")
        for i, sub in ipairs(d.subRegions) do describeSub(i, sub, d, s, used) end
    end
    describeLoad(d, used)
    used.regionType = true
    if d.alpha and d.alpha ~= 1 then w("- Alpha: " .. fmt(d.alpha)) end
    used.alpha = true
    if isGroup(d) then
        -- groups show while any child shows; their own triggers do nothing
        for k in pairs(flatten(d.triggers or {}, "triggers.")) do used[k] = true end
    else
        describeTriggers(d, used)
    end
    describeConditions(d, used)
    describeAnimation(d, used)
    used.sharedFrameLevel = true
    -- everything not read above, so nothing gets lost
    local raw = {}
    for k, v in pairs(flatten(d, "")) do
        local top = k:match("^[^.]+")
        if not NOISE[top] and not used[k] and not used[top]
            and not k:find("^triggers%.%d+%.untrigger") then
            raw[#raw + 1] = k .. " = " .. fmt(v)
        end
    end
    table.sort(raw)
    -- false, empty and the plain defaults in one line, still listed
    local quiet, loud = {}, {}
    for _, r in ipairs(raw) do
        if r:find(" = false$") or r:find(' = "{}"$') or r:find(" = 0$") then
            quiet[#quiet + 1] = r:gsub(" = .*", "")
        else
            loud[#loud + 1] = r
        end
    end
    raw = loud
    if #quiet > 0 then w("- False, zero or empty: " .. table.concat(quiet, ", ")) end
    if #raw > 0 then
        w("- Raw (not interpreted):")
        for _, r in ipairs(raw) do w("  - `" .. r .. "`") end
    end
    w()
    local kids = d.controlledChildren or {}
    for i, c in ipairs(kids) do describe(c, depth + 1, i, #kids) end
end

local roots = wanted
if #roots == 0 then
    for _, id in ipairs(sortedKeys(D)) do
        if not D[id].parent and (all or anyLoaded(D[id])) then roots[#roots + 1] = id end
    end
end
w("# WeakAuras as rendered")
w()
w("Source: `" .. path .. "`. Units are WeakAuras' stored units unless marked as screen units (stored × effective scale).")
w()
for _, id in ipairs(roots) do describe(id, 0) end
io.write(table.concat(out, "\n"), "\n")
