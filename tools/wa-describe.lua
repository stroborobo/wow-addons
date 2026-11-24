-- Describe WeakAuras as they render, not as they are stored.
--
-- Usage: lua tools/wa-describe.lua <WeakAuras.lua> [--all] [id ...]
--   Without ids: every top-level group with at least one loaded aura, and
--   its children. --all includes auras switched off (load.use_never).
--
-- Writes Markdown to stdout. Every stored field is either interpreted in
-- a section or listed (under "Ignored" next to the filter it belongs to,
-- under "Raw", or in the "False, zero or empty" line), so nothing gets
-- lost in the reading. Colour tables are shown as one "r g b alpha" value.
--
-- The rules below follow the WeakAuras source (RegionTypes/*.lua,
-- SubRegionTypes/*.lua, WeakAuras.lua AnchorFrame / ApplyFrameLevel /
-- ConstructFunction, GenericTrigger.lua ConstructTest, BuffTrigger2.lua,
-- Conditions.lua CreateTestForCondition), read 24 Nov 2026:
-- * A group is a 2 x 2 frame, its selfPoint forced to CENTER (BOTTOMLEFT
--   with information.groupOffset); its scale applies to all children.
-- * A child with anchorFrameType SCREEN inside a group sits on the group's
--   CENTER, whatever its anchorPoint says. MOUSE anchors to the mouse
--   cursor frame (anchorPoint forced to CENTER), UIPARENT to UIParent,
--   SELECTFRAME to the named frame with the stored anchorPoint.
-- * AnchorFrame calls SetParent(anchor frame) for UIPARENT, MOUSE and for
--   every other type unless anchorFrameParent == false (nil counts as
--   true). Such a region leaves its group: it keeps only its own scale, and
--   the group's alpha and strata no longer reach it. SCREEN stays in the
--   group.
-- * frameStrata 1 inherits the strata of the parent frame (the group).
-- * Offsets count in the region's own scale, so on screen they grow by
--   the product of the scales it still inherits.
-- * Frame levels follow controlledChildren order: later children lie on
--   top; sub-region i lies at L + i, the region body at the level of its
--   subbackground (ApplyFrameLevel).
-- * A sub-region in anchor_mode "area" spans its region (aurabar: the
--   anchor_area); its xOffset and yOffset grow it on each side (not shift
--   it), and width/height are ignored. Only anchor_mode "point" uses
--   width, height and offsets as position. A sub-texture never applies its
--   stored scale; only substopmotion does, in area mode.
-- * A missing field takes the region type's default; false values are
--   stored as false and matter (conditions setting a property to false).
-- * Triggers and load: a filter applies only when its use_X is set (the
--   plain value X is inert otherwise). Multiselect: use_X true reads
--   X.single, use_X false reads the keys of X.multi. multiEntry numbers
--   (level) pair X[i] with X_operator[i]. Talents are multiTristate (false
--   = must not have) and multiAll; talent, talent2 and talent3 are
--   alternatives. A "-" prefix in zone strings means not in.
-- * Aurabar: orientation VERTICAL_INVERSE anchors the fill at the bottom
--   (grows upward); without inverse the fill is full at the start of the
--   timer. barColor2 only matters with enableGradient; icon settings only
--   with icon.
-- * Conditions: nested checks (variable AND/OR) are read in full; timer
--   variables (expirationTime) count remaining seconds; a change without
--   a property is ignored; a check without a test never fires.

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

local function set(list)
    local s = {}
    for _, k in ipairs(list) do s[k] = true end
    return s
end

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

-- integers print whole (spell ids must not turn into 2.578e+04)
local function fmt(v)
    if type(v) == "string" then return (string.format("%q", v):gsub("\\\n", "\\n")) end
    if type(v) == "number" then
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
        return (string.format("%.6g", v))
    end
    return tostring(v)
end

local function isSequence(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n == #t
end

local function fmtValue(v)
    if type(v) == "string" and #v > 80 then return fmt(v:sub(1, 80)) .. "…" end
    if type(v) ~= "table" then return fmt(v) end
    local l = {}
    if isSequence(v) then
        for _, x in ipairs(v) do l[#l + 1] = fmtValue(x) end
    else
        for _, k in ipairs(sortedKeys(v)) do l[#l + 1] = tostring(k) .. "=" .. fmtValue(v[k]) end
    end
    return "{" .. table.concat(l, ", ") .. "}"
end

-- a colour table as "r g b alpha a"; a missing alpha counts as 1
local function rgba(c)
    if type(c) ~= "table" then return fmt(c) end
    return string.format("%s %s %s alpha %s", fmt(c[1]), fmt(c[2]), fmt(c[3]), fmt(c[4] or 1))
end

local function isWhite(c)
    return type(c) == "table" and c[1] == 1 and c[2] == 1 and c[3] == 1 and (c[4] == nil or c[4] == 1)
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

local function markAll(t, prefix, used)
    for k in pairs(flatten(t, prefix)) do used[k] = true end
end

local function empty(v)
    if v == nil or v == "" then return true end
    if type(v) ~= "table" then return false end
    for _, x in pairs(v) do
        if not empty(x) then return false end
    end
    return true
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

-- AnchorFrame: does SetParent(anchor frame) take the region out of its group?
local function reparented(d)
    local t = field(d, "anchorFrameType")
    if t == "SCREEN" then return false end
    if t == "UIPARENT" or t == "MOUSE" then return true end
    if t == "SELECTFRAME" and not d.anchorFrameFrame then return false end
    return d.anchorFrameParent ~= false
end

local function scaleOf(d)
    if not isGroup(d) then return 1 end
    local s = d.scale
    return (type(s) == "number" and s > 0 and s <= 10) and s or 1
end

-- the effective scale: the region's own and that of the groups it still sits in
local function effectiveScale(d)
    local s = scaleOf(d)
    local p = d.parent and D[d.parent]
    if p and not reparented(d) then s = s * effectiveScale(p) end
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
    local function addNote(n) note = note and (note .. "; " .. n) or n end
    if t == "SCREEN" then
        if d.parent then
            frame = "group " .. fmt(d.parent)
            if point ~= "CENTER" then addNote("stored anchorPoint " .. point .. " is ignored inside a group") end
            point = "CENTER"
        else
            frame = "UIParent (screen)"
        end
    elseif t == "MOUSE" then
        frame = "the mouse cursor frame"
        if point ~= "CENTER" then addNote("stored anchorPoint " .. point .. " is ignored with MOUSE") end
        point = "CENTER"
    elseif t == "UIPARENT" then
        frame = "UIParent"
    elseif t == "SELECTFRAME" then
        frame = d.anchorFrameFrame or "(none: falls back to the parent)"
    else
        frame = t
    end
    if d.anchorFrameFrame and t ~= "SELECTFRAME" then
        addNote("anchorFrameFrame " .. fmt(d.anchorFrameFrame) .. " is ignored with anchorFrameType " .. t)
    end
    if d.parent and reparented(d) then
        addNote("reparented to the anchor frame: the group's scale, alpha and strata no longer reach it, "
            .. "and its frame level counts inside that frame")
    end
    if isGroup(d) and d.regionType == "group" and d.selfPoint and d.selfPoint ~= self then
        addNote("stored selfPoint " .. d.selfPoint .. " is replaced by " .. self)
    end
    return frame, point, self, note
end

-- position of the aura's own selfPoint relative to the nearest frame that
-- is not a WeakAuras group, when the chain allows summing
local function absolute(d)
    local x, y = 0, 0
    local own = select(3, anchor(d))
    local cur = d
    while cur do
        local s = effectiveScale(cur)
        x = x + field(cur, "xOffset") * s
        y = y + field(cur, "yOffset") * s
        local frame, point, self = anchor(cur)
        if not frame:find("^group ") then
            return string.format("its %s point at %s %s %+.1f, %+.1f (screen units)", own, frame, point, x, y)
        end
        if self ~= "CENTER" and cur ~= d then
            return nil -- a group not anchored by its centre: no simple sum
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

-- strata 1 takes the parent frame's strata, so look up the group chain
local function effectiveStrata(d)
    local st = field(d, "frameStrata")
    if st and st ~= 1 then return STRATA[st] or tostring(st), d.id end
    local p = d.parent and D[d.parent]
    if p and not reparented(d) then return effectiveStrata(p) end
    return nil
end

local function describeAnimation(d, used)
    if not d.animation then return end
    markAll(d.animation, "animation.", used)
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

-- first line of a code string, cut short, with its line count
local function codeSummary(code)
    local _, n = code:gsub("\n", "")
    local first = code:match("[^\n]+") or ""
    return string.format("%d lines, starting %s", n + 1, fmt(first:sub(1, 60)))
end

local function describeActions(d, used)
    if not d.actions then return end
    markAll(d.actions, "actions.", used)
    local parts = {}
    for _, phase in ipairs({ "init", "start", "finish" }) do
        local a = d.actions[phase]
        if type(a) == "table" then
            if a.do_custom and not empty(a.custom) then
                parts[#parts + 1] = phase .. " runs custom code (" .. codeSummary(a.custom) .. ")"
            end
            if a.do_custom_load and not empty(a.customOnLoad) then
                parts[#parts + 1] = phase .. " runs custom on-load code (" .. codeSummary(a.customOnLoad) .. ")"
            end
            if a.do_custom_unload and not empty(a.customOnUnload) then
                parts[#parts + 1] = phase .. " runs custom on-unload code (" .. codeSummary(a.customOnUnload) .. ")"
            end
            if a.do_message and not empty(a.message) then
                parts[#parts + 1] = phase .. " sends message " .. fmtValue(a.message)
            end
            if a.do_sound and a.sound then
                parts[#parts + 1] = phase .. " plays sound " .. fmtValue(a.sound)
            end
            if a.do_glow then
                parts[#parts + 1] = phase .. " glow " .. tostring(a.glow_action) .. " on " .. tostring(a.glow_frame_type)
            end
        end
    end
    if #parts > 0 then w("- Actions: " .. table.concat(parts, "; ")) end
end

-- ---------------------------------------------------------------- sub-regions

-- The box a sub-region area refers to. Icon and texture: the region. Aurabar:
-- "bar" is the whole region, "bg" the bar without its icon (icon square =
-- the shorter side), "fg" the filled part, "icon" the icon square.
local function areaOf(d, area)
    local wd, ht = d.width, d.height
    if d.regionType ~= "aurabar" then return "the region", wd, ht end
    area = area or "bar"
    local icon = math.min(wd or 0, ht or 0)
    if area == "bar" then
        return "the whole bar region", wd, ht
    elseif area == "icon" then
        return "the icon", icon, icon
    elseif area == "fg" then
        return "the filled part of the bar", nil, nil
    elseif area == "bg" then
        if d.icon and wd and ht then
            if tostring(d.orientation or "HORIZONTAL"):find("^VERTICAL") then
                return "the bar background", wd, ht - icon
            end
            return "the bar background", wd - icon, ht
        end
        return "the bar background", wd, ht
    end
    return tostring(area), nil, nil
end

-- "fills <area> W x H, grown by gx/gy on each side = W' x H' (screen ...)"
local function areaText(d, areaName, gx, gy, s)
    local label, rw, rh = areaOf(d, areaName)
    if rw and rh then
        return string.format("fills %s %s x %s, grown by %s/%s on each side = %s x %s (screen %.1f x %.1f)",
            label, fmt(rw), fmt(rh), fmt(gx), fmt(gy), fmt(rw + 2 * gx), fmt(rh + 2 * gy),
            (rw + 2 * gx) * s, (rh + 2 * gy) * s)
    end
    return string.format("fills %s, grown by %s/%s on each side", label, fmt(gx), fmt(gy))
end

-- look of a texture-like sub-region; prefix is "texture" or "stopmotion"
local function lookText(sub, prefix, key, used)
    local function u(k) used[key .. prefix .. k] = true; return sub[prefix .. k] end
    local l = {}
    local c = u("Color")
    if type(c) == "table" then
        for k = 1, 4 do used[key .. prefix .. "Color." .. k] = true end
        if not isWhite(c) then l[#l + 1] = "tint " .. rgba(c) end
    end
    if u("Desaturate") then l[#l + 1] = "desaturated" end
    local blend = u("BlendMode")
    if blend and blend ~= "BLEND" then l[#l + 1] = "blend " .. blend end
    if u("Mirror") then l[#l + 1] = "mirrored" end
    local rot = u("Rotation")
    local canRotate = u("Rotate")
    if rot and rot ~= 0 then
        l[#l + 1] = "rotated " .. fmt(rot) .. " degrees"
            .. (canRotate and " (not shrunk, corners may clip)" or " (shrunk to fit)")
    end
    return l
end

local function describeTextureSub(line, sub, d, s, key, used)
    local function u(k) used[key .. k] = true; return sub[k] end
    local tex = u("textureTexture")
    local mode = u("anchor_mode") or "area"
    line = line .. " " .. fmt(tex)
    if mode == "area" then
        local gx, gy = u("xOffset") or 0, u("yOffset") or 0
        u("width"); u("height"); u("anchor_point"); u("self_point")
        line = line .. ": " .. areaText(d, u("anchor_area"), gx, gy, s)
        u("scale")
        if sub.width or sub.height then
            line = line .. "; stored width/height " .. fmt(sub.width) .. " x " .. fmt(sub.height) .. " ignored"
        end
    else
        u("anchor_area")
        local wd, ht = u("width") or 32, u("height") or 32
        line = line .. string.format(": %s x %s (screen %.1f x %.1f), its %s on region %s %+g, %+g",
            fmt(wd), fmt(ht), wd * s, ht * s, tostring(u("self_point")),
            tostring(u("anchor_point")), u("xOffset") or 0, u("yOffset") or 0)
        local sc = u("scale")
        if sc and sc ~= 1 then line = line .. "; stored scale " .. fmt(sc) .. " is not applied to textures" end
    end
    if u("textureVisible") == false then line = line .. "; hidden by default" end
    for _, x in ipairs(lookText(sub, "texture", key, used)) do line = line .. "; " .. x end
    return line
end

local GLOW_PARAMS = {
    buttonOverlay = { "glowFrequency" },
    Pixel = { "glowLines", "glowFrequency", "glowLength", "glowThickness", "glowXOffset", "glowYOffset", "glowBorder" },
    ACShine = { "glowLines", "glowFrequency", "glowScale", "glowXOffset", "glowYOffset" },
    Proc = { "glowStartAnim", "glowDuration", "glowXOffset", "glowYOffset" },
}
local GLOW_ALL = { "glowLines", "glowFrequency", "glowLength", "glowThickness", "glowScale", "glowBorder",
    "glowXOffset", "glowYOffset", "glowStartAnim", "glowDuration" }

local function describeGlowSub(line, sub, d, key, used)
    local function u(k) used[key .. k] = true; return sub[k] end
    local t = u("glowType")
    local area = u("anchor_area")
    line = line .. " " .. tostring(t) .. (u("glow") and ", on" or ", off by default")
    if d.regionType == "aurabar" then line = line .. ", around " .. (areaOf(d, area)) end
    local params, read = {}, set(GLOW_PARAMS[t] or {})
    for _, k in ipairs(GLOW_PARAMS[t] or {}) do
        if sub[k] ~= nil then params[#params + 1] = k:gsub("^glow", ""):lower() .. " " .. fmt(u(k)) end
    end
    if #params > 0 then line = line .. " (" .. table.concat(params, ", ") .. ")" end
    if u("useGlowColor") then
        for k = 1, 4 do used[key .. "glowColor." .. k] = true end
        line = line .. ", colour " .. rgba(sub.glowColor)
    else
        markAll(sub.glowColor or {}, key .. "glowColor.", used)
    end
    local ignored = {}
    for _, k in ipairs(GLOW_ALL) do
        if sub[k] ~= nil and not read[k] then ignored[#ignored + 1] = k; used[key .. k] = true end
    end
    if #ignored > 0 then line = line .. "; not read by " .. tostring(t) .. ": " .. table.concat(ignored, ", ") end
    return line
end

local function describeBorderSub(line, sub, d, key, used)
    local function u(k) used[key .. k] = true; return sub[k] end
    line = line .. string.format(" %s, size %s, grows its area by %s on each side", tostring(u("border_edge")),
        tostring(u("border_size")), tostring(u("border_offset") or 0))
    if d.regionType == "aurabar" then line = line .. ", around " .. (areaOf(d, u("anchor_area"))) end
    local c = u("border_color")
    if type(c) == "table" then
        for k = 1, 4 do used[key .. "border_color." .. k] = true end
        if not isWhite(c) then line = line .. ", colour " .. rgba(c) end
    end
    if u("border_visible") == false then line = line .. "; hidden by default" end
    return line
end

local function describeStopMotionSub(line, sub, d, s, key, used)
    local function u(k) used[key .. k] = true; return sub[k] end
    local mode = u("anchor_mode") or "area"
    line = line .. " " .. fmt(u("stopmotionTexture"))
    local sc = u("scale") or 1
    if mode == "area" then
        local gx, gy = u("xOffset") or 0, u("yOffset") or 0
        u("width"); u("height"); u("anchor_point"); u("self_point")
        line = line .. ": " .. areaText(d, u("anchor_area"), gx, gy, s)
        if sc ~= 1 then line = line .. "; the animation is drawn at scale " .. fmt(sc) .. " of that area" end
    else
        u("anchor_area")
        local wd, ht = u("width") or 32, u("height") or 32
        line = line .. string.format(": %s x %s (screen %.1f x %.1f), its %s on region %s %+g, %+g",
            fmt(wd), fmt(ht), wd * s, ht * s, tostring(u("self_point")),
            tostring(u("anchor_point")), u("xOffset") or 0, u("yOffset") or 0)
        if sc ~= 1 then line = line .. "; stored scale " .. fmt(sc) .. " is only applied in area mode" end
    end
    line = line .. string.format("; %s at %s frames/s", tostring(u("animationType")), fmt(u("frameRate")))
    if u("inverse") then line = line .. ", reversed" end
    local sp, ep = u("startPercent"), u("endPercent")
    if sp ~= 0 or ep ~= 1 then line = line .. string.format(", frames %s-%s of the sheet", fmt(sp), fmt(ep)) end
    local grid = {}
    for _, k in ipairs({ "customFrames", "customRows", "customColumns", "customFileWidth", "customFileHeight",
        "customFrameWidth", "customFrameHeight" }) do
        if u(k) ~= nil and sub[k] ~= 0 then grid[#grid + 1] = k:gsub("^custom", ""):lower() .. " " .. fmt(sub[k]) end
    end
    if #grid > 0 then line = line .. "; sheet layout (only for textures without a known one): " .. table.concat(grid, ", ") end
    u("barModelClip"); markAll(sub.progressSource or {}, key .. "progressSource.", used)
    if u("stopmotionVisible") == false then line = line .. "; hidden by default" end
    for _, x in ipairs(lookText(sub, "stopmotion", key, used)) do line = line .. "; " .. x end
    return line
end

local TICK_MODES = {
    AtValue = "at the value", AtMissingValue = "at max minus the value",
    AtPercent = "at the percent", ValueOffset = "at the progress plus the offset",
}

local function describeTickSub(line, sub, d, key, used)
    local function u(k) used[key .. k] = true; return sub[k] end
    local mode = u("tick_placement_mode") or "AtValue"
    local places = {}
    for _, p in ipairs(u("tick_placements") or {}) do places[#places + 1] = tostring(p) end
    markAll(sub.tick_placements or {}, key .. "tick_placements.", used)
    line = line .. string.format(" %s of %s (%s)", TICK_MODES[mode] or mode, table.concat(places, ", "),
        tostring(#places) .. " ticks")
    local len = u("automatic_length") and "full bar width" or (fmt(u("tick_length")) .. " long")
    line = line .. ", " .. fmt(u("tick_thickness")) .. " thick, " .. len
    if u("use_texture") then
        line = line .. ", texture " .. fmt(u("tick_texture")) .. ", blend " .. tostring(u("tick_blend_mode"))
        if u("tick_desaturate") then line = line .. ", desaturated" end
        if u("tick_mirror") then line = line .. ", mirrored" end
    else
        line = line .. ", plain colour"
    end
    local c = u("tick_color")
    if type(c) == "table" then
        for k = 1, 4 do used[key .. "tick_color." .. k] = true end
        line = line .. ", colour " .. rgba(c)
    end
    if u("tick_rotation") ~= 0 then line = line .. ", rotated " .. fmt(sub.tick_rotation) .. " degrees" end
    local ox, oy = u("tick_xOffset") or 0, u("tick_yOffset") or 0
    if ox ~= 0 or oy ~= 0 then line = line .. string.format(", nudged %s/%s", fmt(ox), fmt(oy)) end
    if mode == "ValueOffset" then markAll(sub.progressSources or {}, key .. "progressSources.", used) end
    markAll(sub.progressSources or {}, key .. "progressSources.", used)
    if u("tick_visible") == false then line = line .. "; hidden by default" end
    return line
end

local function describeSub(i, sub, d, s, used)
    local key = "subRegions." .. i .. "."
    local t = sub.type
    used[key .. "type"] = true
    local function u(k) used[key .. k] = true; return sub[k] end
    local line = "  " .. i .. ". " .. tostring(t)
    if t == "subtexture" or t == "subcirculartexture" or t == "sublineartexture" then
        line = describeTextureSub(line, sub, d, s, key, used)
    elseif t == "subtext" then
        local txt = u("text_text")
        line = line .. " " .. fmt(txt) .. string.format(", %s %s %s",
            tostring(u("text_font")), tostring(u("text_fontSize")), tostring(u("text_fontType")))
        line = line .. ", at " .. tostring(u("text_anchorPoint") or sub.anchor_point) .. " "
            .. fmt(u("text_anchorXOffset") or 0) .. "," .. fmt(u("text_anchorYOffset") or 0)
        local vis = u("text_visible")
        line = line .. (vis == false and "; hidden by default" or (vis == nil and "; text_visible not stored (default true)" or ""))
    elseif t == "subborder" then
        line = describeBorderSub(line, sub, d, key, used)
    elseif t == "subglow" then
        line = describeGlowSub(line, sub, d, key, used)
    elseif t == "substopmotion" then
        line = describeStopMotionSub(line, sub, d, s, key, used)
    elseif t == "subtick" then
        line = describeTickSub(line, sub, d, key, used)
    end
    w(line)
end

local function describeSubs(d, s, used)
    if not d.subRegions or #d.subRegions == 0 then return end
    local bg
    for i, sub in ipairs(d.subRegions) do
        if sub.type == "subbackground" then bg = i end
    end
    w("- Sub-regions (later ones lie on top; sub-region i at frame level L + i"
        .. (bg and (", the region body at L + " .. bg .. ", the level of its subbackground") or "") .. "):")
    for i, sub in ipairs(d.subRegions) do describeSub(i, sub, d, s, used) end
end

-- ------------------------------------------------------------------- bodies

local function describeSize(d, s, used)
    if d.width and d.height then
        w(string.format("- Size: %s x %s, effective scale %s (screen %.1f x %.1f)", fmt(d.width), fmt(d.height),
            fmt(s), d.width * s, d.height * s))
    end
    used.width = true; used.height = true
end

-- progressSource {n, property}: -1 follows the active trigger; adjusted
-- min/max only count with their use_ switch
local function describeProgress(d, used)
    local ps = d.progressSource
    markAll(d.progressSource or {}, "progressSource.", used)
    if type(ps) == "table" and ps[1] ~= -1 then
        w("- Progress: from trigger " .. fmt(ps[1]) .. (empty(ps[2]) and "" or (", property " .. fmt(ps[2]))))
    end
    local adj = {}
    if d.useAdjustededMin and not empty(d.adjustedMin) then adj[#adj + 1] = "min " .. fmt(d.adjustedMin) end
    if d.useAdjustededMax and not empty(d.adjustedMax) then adj[#adj + 1] = "max " .. fmt(d.adjustedMax) end
    if #adj > 0 then w("- Progress range adjusted: " .. table.concat(adj, ", ")) end
    used.useAdjustededMin = true; used.useAdjustededMax = true
    used.adjustedMin = true; used.adjustedMax = true
end

local function describeTextureRegion(d, used)
    if d.texture then
        local wrap = d.textureWrapMode
        w("- Texture: " .. fmt(d.texture)
            .. ((wrap and wrap ~= "CLAMPTOBLACKADDITIVE") and (", wrap " .. wrap) or ""))
        used.texture = true; used.textureWrapMode = true
    end
    if type(d.color) == "table" then
        w("- Colour: " .. rgba(d.color))
        for k = 1, 4 do used["color." .. k] = true end
    end
    local l = {}
    if d.desaturate then l[#l + 1] = "desaturated" end
    if d.blendMode and d.blendMode ~= "BLEND" then l[#l + 1] = "blend " .. d.blendMode end
    if d.mirror then l[#l + 1] = "mirrored" end
    if d.rotation and d.rotation ~= 0 then
        l[#l + 1] = "rotated " .. fmt(d.rotation) .. " degrees"
            .. (d.rotate and " (not shrunk, corners may clip)" or " (shrunk to fit)")
    end
    if #l > 0 then w("- Look: " .. table.concat(l, ", ")) end
    for _, k in ipairs({ "desaturate", "blendMode", "mirror", "rotation", "rotate" }) do used[k] = true end
end

local function describeIcon(d, used)
    local src = d.iconSource
    local what
    if src == nil or src == -1 then
        what = "the active trigger's icon"
    elseif src == 0 then
        what = "the fixed displayIcon " .. fmt(d.displayIcon)
    else
        what = "the icon of trigger " .. fmt(src)
    end
    w("- Icon: " .. what .. (src == 0 and "" or (", falling back to displayIcon "
        .. ((empty(d.displayIcon) and "(none)") or fmt(d.displayIcon)) .. " or the question mark")))
    used.iconSource = true; used.displayIcon = true
    local l = {}
    if (d.zoom or 0) ~= 0 then
        l[#l + 1] = string.format("zoom %s (shows the central %s%% of the texture)", fmt(d.zoom),
            fmt((1 - 0.5 * d.zoom) * 100))
    end
    if d.keepAspectRatio then l[#l + 1] = "keeps the aspect ratio (crops instead of stretching)" end
    if d.desaturate then l[#l + 1] = "desaturated" end
    if type(d.color) == "table" and not isWhite(d.color) then l[#l + 1] = "tint " .. rgba(d.color) end
    if #l > 0 then w("- Look: " .. table.concat(l, ", ")) end
    markAll(d.color or {}, "color.", used)
    used.zoom = true; used.keepAspectRatio = true; used.desaturate = true
    if d.cooldown == false then
        w("- Cooldown overlay: off (swipe, edge and number settings are not applied)")
    else
        local swipe, edge, hidden = d.cooldownSwipe ~= false, d.cooldownEdge == true, d.cooldownTextDisabled == true
        local what = {}
        what[#what + 1] = swipe and "swipe on" or "swipe off"
        what[#what + 1] = edge and "edge on" or "edge off"
        what[#what + 1] = hidden and "number hidden" or "number shown"
        if not swipe and not edge and not hidden then what[#what + 1] = "so it shows the number only" end
        if not swipe and not edge and hidden then what[#what + 1] = "so it shows nothing" end
        if d.inverse then what[#what + 1] = "reversed" end
        w("- Cooldown overlay: on, " .. table.concat(what, ", "))
    end
    for _, k in ipairs({ "cooldown", "cooldownSwipe", "cooldownEdge", "cooldownTextDisabled", "inverse",
        "useCooldownModRate" }) do used[k] = true end
    describeProgress(d, used)
end

local BAR_EDGE = {
    HORIZONTAL = { "left", "right" }, HORIZONTAL_INVERSE = { "right", "left" },
    VERTICAL = { "top", "bottom" }, VERTICAL_INVERSE = { "bottom", "top" },
}
local BAR_SPARK_HIDDEN = { FULL = "full", EMPTY = "empty", BOTH = "full or empty" }

local function describeBarFill(d, used)
    local o = d.orientation or "HORIZONTAL"
    local e = BAR_EDGE[o]
    local fill = e and string.format("the fill is anchored at the %s edge and grows toward the %s", e[1], e[2])
        or "unknown orientation"
    local timer = d.inverse
        and string.format("inverse: empty at the start of a timer, fills toward the %s as time runs out", e and e[2] or "?")
        or string.format("full at the start of a timer, empties toward the %s edge", e and e[1] or "?")
    w(string.format("- Bar: orientation %s: %s; %s%s", o, fill, timer, d.smoothProgress and "; smooth progress" or ""))
    used.orientation = true; used.inverse = true; used.smoothProgress = true
    local tex = d.textureSource == "Picker" and d.textureInput or d.texture
    w("- Bar texture: " .. fmt(tex) .. (d.textureSource == "Picker" and " (picker)" or " (LibSharedMedia)"))
    used.texture = true; used.textureSource = true; used.textureInput = true
end

local function describeBarColours(d, used)
    local c = "- Bar colour: " .. rgba(d.barColor)
    if d.enableGradient then
        local dir = d.gradientOrientation == "VERTICAL" and "bottom to top" or "left to right"
        c = c .. string.format(", gradient %s to %s (%s)", d.gradientOrientation or "HORIZONTAL", rgba(d.barColor2), dir)
    else
        markAll(d.barColor2 or {}, "barColor2.", used)
    end
    w(c .. ", background " .. rgba(d.backgroundColor))
    markAll(d.barColor or {}, "barColor.", used)
    markAll(d.backgroundColor or {}, "backgroundColor.", used)
    if d.enableGradient then markAll(d.barColor2 or {}, "barColor2.", used) end
    used.enableGradient = true; used.gradientOrientation = true
end

local function describeBarSpark(d, used)
    local keys = { "spark", "sparkBlendMode", "sparkColor", "sparkDesaturate", "sparkHeight", "sparkHidden",
        "sparkMirror", "sparkOffsetX", "sparkOffsetY", "sparkRotation", "sparkRotationMode", "sparkTexture",
        "sparkWidth" }
    if d.spark then
        local hid = BAR_SPARK_HIDDEN[d.sparkHidden]
        w(string.format("- Spark: %s, %s x %s, blend %s, at the fill's leading edge%s", fmt(d.sparkTexture),
            fmt(d.sparkWidth), fmt(d.sparkHeight), tostring(d.sparkBlendMode),
            hid and (", hidden while the bar is " .. hid) or ""))
    else
        w("- Spark: off")
    end
    for _, k in ipairs(keys) do used[k] = true end
    markAll(d.sparkColor or {}, "sparkColor.", used)
end

local function describeBarIcon(d, used)
    if d.icon then
        local size = math.min(d.width or 0, d.height or 0)
        local src = d.iconSource
        local what = (src == nil or src == -1) and "the active trigger's icon"
            or (src == 0 and ("the fixed displayIcon " .. fmt(d.displayIcon))) or ("the icon of trigger " .. fmt(src))
        local l = { what, string.format("%s x %s on the %s", fmt(size), fmt(size), tostring(d.icon_side)) }
        if (d.zoom or 0) ~= 0 then l[#l + 1] = "zoom " .. fmt(d.zoom) end
        if d.desaturate then l[#l + 1] = "desaturated" end
        if not isWhite(d.icon_color) then l[#l + 1] = "tint " .. rgba(d.icon_color) end
        w("- Icon: " .. table.concat(l, ", "))
    else
        w("- Icon: off (icon side, colour, zoom and source are not applied)")
    end
    for _, k in ipairs({ "icon", "iconSource", "displayIcon", "icon_side", "icon_color", "zoom", "desaturate" }) do
        used[k] = true
    end
    markAll(d.icon_color or {}, "icon_color.", used)
end

local function describeBar(d, used)
    describeBarFill(d, used)
    describeBarColours(d, used)
    describeBarSpark(d, used)
    describeBarIcon(d, used)
    describeProgress(d, used)
end

local function describeGenericBody(d, used)
    if d.texture then w("- Texture: " .. fmt(d.texture)); used.texture = true end
    if type(d.color) == "table" then
        w("- Colour: " .. rgba(d.color))
        for k = 1, 4 do used["color." .. k] = true end
    end
end

local function describeBody(d, s, used)
    local rt = d.regionType
    describeSize(d, s, used)
    if rt == "empty" then return end -- no texture and no colour: stored ones are inert
    if rt == "texture" then describeTextureRegion(d, used)
    elseif rt == "icon" then describeIcon(d, used)
    elseif rt == "aurabar" then describeBar(d, used)
    else describeGenericBody(d, used) end
end

-- --------------------------------------------------------------- conditions

local ELAPSED = set({ "activationTime", "initialTime", "refreshTime", "stackGainTime", "stackLostTime" })
local BOOLEAN = set({ "incombat", "hastarget", "attackabletarget", "buffed", "paused" })

local function numberText(v)
    return fmt(tonumber(v) or v)
end

local function who(trigger)
    return trigger == -1 and "global" or ("trigger " .. fmt(trigger))
end

local function leafText(ck)
    local var, op = ck.variable, ck.op
    if not (ck.trigger and var) then return nil end
    local t = who(ck.trigger)
    if var == "show" then
        return t .. (tonumber(ck.value) == 1 and " is active" or " is not active")
    elseif BOOLEAN[var] then
        return string.format("%s %s is %s", t, var, tonumber(ck.value) == 0 and "false" or "true")
    elseif var == "expirationTime" then
        return string.format("%s remaining time %s %s s", t, op or "=", numberText(ck.value))
    elseif ELAPSED[var] then
        return string.format("%s %s: seconds since %s %s", t, var, op or "=", numberText(ck.value))
    end
    return string.format("%s %s %s %s", t, var, op or "=", fmt(ck.value))
end

-- A check as WeakAuras builds it: AND/OR nest their sub-checks; an empty
-- one has no test.
local function checkText(ck)
    if ck.variable == "AND" or ck.variable == "OR" then
        local parts = {}
        for _, sub in ipairs(ck.checks or {}) do
            local text = checkText(sub)
            if text then parts[#parts + 1] = text end
        end
        if #parts == 0 then return nil end
        return "(" .. table.concat(parts, ck.variable == "AND" and " and " or " or ") .. ")"
    end
    return leafText(ck)
end

local function describeConditions(d, used)
    if not d.conditions or #d.conditions == 0 then return end
    w("- Conditions (later ones win):")
    for i, c in ipairs(d.conditions) do
        local cond = checkText(c.check or {}) or "never (the check has no test)"
        if c.linked and i > 1 then cond = "condition " .. (i - 1) .. " is false and " .. cond end
        for _, ch in ipairs(c.changes or {}) do
            if ch.property == nil then
                w(string.format("  %d. if %s: (change without a property: ignored)", i, cond))
            else
                local v = ch.value
                local vs = v == nil and "(value not stored: false or unset)" or fmtValue(v)
                w(string.format("  %d. if %s: %s = %s", i, cond, tostring(ch.property), vs))
            end
        end
    end
    markAll(d.conditions, "conditions.", used)
end

-- ----------------------------------------------------------------- triggers

-- Legacy fields BuffTrigger2 only reads while converting old auras, and
-- generic-trigger fields that an aura trigger never looks at.
local AURA_STALE = set({ "event", "subeventPrefix", "subeventSuffix", "names", "spellIds", "name_info", "name",
    "spellId", "unevent", "custom_hide", "duration", "spellName", "realSpellName", "sourceUnit", "buffShowOn",
    "combineMatches", "use_source", "use_sourceUnit", "use_spellName", "use_spellId", "use_name" })
-- Buff-trigger fields that other trigger types keep from older edits.
local OTHER_STALE = set({ "names", "spellIds", "debuffType" })
-- aura2 switches written useX; the keys they enable (BuffTrigger2.lua)
local CAMEL_GATE = {
    useName = { "auranames" }, useExactSpellId = { "auraspellids" }, useRem = { "rem", "remOperator" },
    useStacks = { "stacks", "stacksOperator" }, useNamePattern = { "namePattern_name", "namePattern_operator" },
    useTotal = { "total", "totalOperator" }, useIgnoreName = { "ignoreAuraNames" },
    useIgnoreExactSpellId = { "ignoreAuraSpellids" }, useGroup_count = { "group_count", "group_countOperator" },
    useMatch_count = { "match_count", "match_countOperator" },
    useMatchPerUnit_count = { "matchPerUnit_count", "matchPerUnit_countOperator" },
    useHostility = { "hostility" }, useUnitName = { "unitName" }, useNpcId = { "npcId" }, useClass = { "class" },
    useGroupRole = { "group_role" }, useRaidRole = { "raid_role" }, useActualSpec = { "actualSpec" },
    useArenaSpec = { "arena_spec" }, useAffected = {}, useCount = { "count", "countOperator" },
}
local SHOW_ON = {
    showOnMissing = "shows while the aura is missing", showOnActive = "shows while the aura is present",
    showOnMatches = "shows while the match count test holds", showAlways = "always shows (states matched or not)",
}

local function multiKeys(m, tristate)
    local l = {}
    for _, k in ipairs(sortedKeys(m or {})) do
        if tristate then
            l[#l + 1] = (m[k] and "has " or "lacks ") .. tostring(k)
        else
            l[#l + 1] = tostring(k) -- the engine reads every key, whatever its value
        end
    end
    return l
end

-- the text for X while its use_X switch is on or off; nil: the value is inert
local function filterText(name, value, on)
    if type(value) == "table" and (value.single ~= nil or value.multi ~= nil or on ~= nil) then
        if on == true then
            if value.single == nil then return name .. " = (no single value stored: matches nothing)" end
            return name .. " = " .. fmt(value.single)
        end
        if type(value.multi) == "table" and next(value.multi) ~= nil then
            return name .. " one of " .. table.concat(multiKeys(value.multi), "/")
        end
        return nil
    end
    return nil
end

-- aura2: ownOnly true = own casts, false = others' only, nil = any
local function auraSpecial(k, v)
    if k == "ownOnly" then return v and "only own casts" or "only casts by others" end
    if k == "matchesShowOn" then return SHOW_ON[v] or ("show on " .. tostring(v)) end
    if k == "debuffClass" then return nil end
end

local function describeAuraTrigger(tt, pre, used, shown, ignored)
    local handled = {}
    for gate, targets in pairs(CAMEL_GATE) do
        if tt[gate] ~= nil then
            handled[gate] = true
            used[pre .. gate] = true
            local present = {}
            for _, k in ipairs(targets) do if tt[k] ~= nil then present[#present + 1] = k end end
            if tt[gate] then
                local text = {}
                for _, k in ipairs(present) do
                    if not k:find("[Oo]perator$") then
                        local op = tt[k .. "Operator"] or tt[k .. "_operator"]
                        text[#text + 1] = k .. (op and (" " .. op) or " =") .. " " .. fmtValue(tt[k])
                        handled[k] = true
                    end
                end
                shown[#shown + 1] = gate .. ": " .. (#text > 0 and table.concat(text, ", ") or "on")
            else
                for _, k in ipairs(present) do ignored[#ignored + 1] = k .. " (" .. gate .. " is off)"; handled[k] = true end
            end
        end
    end
    return handled
end

local function describeTriggerKeys(tt, pre, used)
    local shown, ignored = {}, {}
    local handled = {}
    local isAura = tt.type == "aura2"
    if isAura then handled = describeAuraTrigger(tt, pre, used, shown, ignored) end
    for _, k in ipairs(sortedKeys(tt)) do
        local v = tt[k]
        used[pre .. k] = true
        if type(v) == "table" then markAll(v, pre .. k .. ".", used) end
        local cleuKey = k == "subeventPrefix" or k == "subeventSuffix"
        local stale = (isAura and AURA_STALE[k]) or (not isAura and OTHER_STALE[k])
            or (cleuKey and tt.event ~= "Combat Log")
        if k == "type" or handled[k] then
            -- already printed in the header or by a camelCase gate
        elseif k:find("^use_") then
            local name = k:sub(5)
            local value = tt[name]
            if stale then
                ignored[#ignored + 1] = k
            elseif value == nil then
                shown[#shown + 1] = v and (name .. " required") or (k .. " = false (not " .. name .. " if tristate, else off)")
            else
                local text = v ~= nil and filterText(name, value, v)
                if text then
                    shown[#shown + 1] = text
                elseif v == true then
                    local op = tt[name .. "_operator"] or tt[name .. "Operator"]
                    shown[#shown + 1] = name .. (op and (" " .. op) or " =") .. " " .. fmtValue(value)
                else
                    ignored[#ignored + 1] = name .. " (" .. k .. " is " .. tostring(v) .. ")"
                end
            end
        elseif tt["use_" .. k] ~= nil then
            -- read together with its use_ switch
        elseif k:find("_operator$") or k:find("Operator$") then
            local base = k:gsub("_operator$", ""):gsub("Operator$", "")
            if tt[base] == nil then ignored[#ignored + 1] = k end
        elseif stale then
            ignored[#ignored + 1] = k
        elseif isAura and auraSpecial(k, v) then
            shown[#shown + 1] = auraSpecial(k, v)
        elseif k == "debuffClass" and isAura then
            if tt.use_debuffClass == nil then
                ignored[#ignored + 1] = k .. " (use_debuffClass is not set)"
            end
        elseif not empty(v) or type(v) ~= "table" then
            shown[#shown + 1] = k .. " " .. fmtValue(v)
        else
            ignored[#ignored + 1] = k .. " (empty)"
        end
    end
    -- debuffClass is a plain set in aura triggers: an empty one matches no aura
    if isAura and tt.use_debuffClass then
        local keys = {}
        for _, k in ipairs(sortedKeys(tt.debuffClass or {})) do if tt.debuffClass[k] then keys[#keys + 1] = tostring(k) end end
        if #keys == 0 then
            shown[#shown + 1] = "debuffClass one of (empty set: matches no aura)"
        else
            shown[#shown + 1] = "debuffClass one of " .. table.concat(keys, "/")
        end
    end
    return shown, ignored
end

local function describeTriggers(d, used)
    local tr = d.triggers
    if not tr then return end
    local mode = tr.activeTriggerMode
    local info = (mode == nil or mode == -10) and "dynamic information from the first active trigger"
        or ("dynamic information from trigger " .. fmt(mode))
    w("- Triggers: shown when " .. (tr.disjunctive == "any" and "any trigger is active"
        or (tr.disjunctive == "custom" and "the custom combination holds" or "all triggers are active"))
        .. "; " .. info)
    used["triggers.activeTriggerMode"] = true
    used["triggers.disjunctive"] = true
    used["triggers.customTriggerLogic"] = true
    for i, t in ipairs(tr) do
        local tt = t.trigger or {}
        local pre = "triggers." .. i .. ".trigger."
        local shown, ignored = describeTriggerKeys(tt, pre, used)
        local line = "  " .. i .. ". type " .. tostring(tt.type)
        if #shown > 0 then line = line .. ", " .. table.concat(shown, ", ") end
        if #ignored > 0 then line = line .. "; ignored: " .. table.concat(ignored, ", ") end
        w(line)
    end
end

-- --------------------------------------------------------------------- load

local TRISTATE = set({ "alive", "combat", "dragonriding", "encounter", "engraving", "hardcore", "mounted",
    "petbattle", "pvpmode", "vehicle", "vehicleUi", "warmode" })
local NUMBER_ENTRY = set({ "level", "effectiveLevel", "groupSize" })
local NEGATING_STRING = set({ "zone", "zoneIds", "guildcheck" })
-- talent, talent2 and talent3 form one orConjunctionGroup; the others are
-- single multiselects
local TALENT = { "talent", "talent2", "talent3" }
local TALENT_ALL = set({ "talent", "talent2", "talent3", "herotalent" })

-- "A, -B" -> "in A; not in B" (ParseStringCheck)
local function negatingList(str)
    local pos, neg = {}, {}
    for entry in tostring(str):gmatch("[^,]+") do
        entry = entry:gsub("^%s+", ""):gsub("%s+$", "")
        local n = entry:match("^%-%s*(.*)$")
        if n then neg[#neg + 1] = n else pos[#pos + 1] = entry end
    end
    local l = {}
    if #pos > 0 then l[#l + 1] = "in " .. table.concat(pos, ", ") end
    if #neg > 0 then l[#l + 1] = "not in " .. table.concat(neg, ", ") end
    return table.concat(l, "; ")
end

local function numberEntries(load, name)
    local l = {}
    local values, ops = load[name], load[name .. "_operator"]
    for i, v in ipairs(type(values) == "table" and values or {}) do
        local op = type(ops) == "table" and ops[i] or "=="
        l[#l + 1] = string.format("%s %s %s", name, op, fmt(tonumber(v) or v))
    end
    return #l > 0 and table.concat(l, " and ") or (name .. " has no entries (no test)")
end

-- talents are multiTristate and multiAll; use_X true converts single to multi
local function talentText(load, name)
    local on, val = load["use_" .. name], load[name]
    if on == nil or type(val) ~= "table" then return nil end
    local m = {}
    if on == true then
        if val.single ~= nil then m[val.single] = true end
    else
        m = val.multi or {}
    end
    if next(m) == nil then return nil end
    return table.concat(multiKeys(m, true), " and ")
end

local function loadPart(load, name, on)
    local val = load[name]
    if TRISTATE[name] then
        if on == true then return "only when " .. name end
        if on == false then return "not when " .. name end
    elseif name == "never" then
        return on == true and "never loads" or nil
    elseif NUMBER_ENTRY[name] then
        return on == true and numberEntries(load, name) or nil
    elseif NEGATING_STRING[name] and on == true and type(val) == "string" and val ~= "" then
        return name .. " " .. negatingList(val)
    elseif type(val) == "table" then
        return filterText(name, val, on)
    elseif on == true then
        return val ~= nil and (name .. " = " .. fmt(val)) or ("only when " .. name)
    end
    return nil
end

local function describeLoad(d, used)
    local load = d.load
    if not load then return end
    markAll(load, "load.", used)
    local parts, ignored = {}, {}
    local gated = {}
    for _, k in ipairs(sortedKeys(load)) do
        if type(k) == "string" and k:find("^use_") then
            local name = k:sub(5)
            gated[name] = true
            if not TALENT_ALL[name] then
                local text = loadPart(load, name, load[k])
                if text then parts[#parts + 1] = text
                elseif load[name] ~= nil and not empty(load[name]) then
                    ignored[#ignored + 1] = name .. " (" .. k .. " is " .. tostring(load[k]) .. ")"
                end
            end
        end
    end
    local alt = {}
    for _, name in ipairs(TALENT) do
        local text = talentText(load, name)
        if text then alt[#alt + 1] = name .. ": " .. text end
    end
    if #alt > 0 then parts[#parts + 1] = table.concat(alt, " or ") end
    local herotalent = talentText(load, "herotalent")
    if herotalent then parts[#parts + 1] = "herotalent: " .. herotalent end
    for _, k in ipairs(sortedKeys(load)) do
        local base = type(k) == "string" and (k:gsub("_operator$", ""))
        if type(k) == "string" and not k:find("^use_") and not gated[k] and not gated[base]
            and not empty(load[k]) then
            ignored[#ignored + 1] = k .. " (no use_" .. k .. ")"
        end
    end
    local line = ""
    if #parts > 0 then line = "- Load: " .. table.concat(parts, "; ") end
    if #ignored > 0 then
        line = (line ~= "" and (line .. "; ") or "- Load: ") .. "ignored: " .. table.concat(ignored, ", ")
    end
    if line ~= "" then w(line) end
end

-- --------------------------------------------------------------------- main

local function describeGroup(d, s, used)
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
end

-- Raw entries; colour tables collapse to one "r g b alpha" value so a 0
-- channel is not reported as a zero setting.
local function collectRaw(d, used)
    local raw, channels = {}, {}
    for k, v in pairs(flatten(d, "")) do
        local top = k:match("^[^.]+")
        if not NOISE[top] and not used[k] and not used[top]
            and not k:find("^triggers%.%d+%.untrigger") then
            local base, n = k:match("^(.*[cC]olor2?)%.([1-4])$")
            if base and type(v) == "number" then
                channels[base] = channels[base] or {}
                channels[base][tonumber(n)] = v
            else
                raw[#raw + 1] = k .. " = " .. fmt(v)
            end
        end
    end
    for base, c in pairs(channels) do raw[#raw + 1] = base .. " = " .. rgba(c) end
    table.sort(raw)
    return raw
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
    local strata, from = effectiveStrata(d)
    if strata then
        w("- Strata: " .. strata .. (from ~= d.id and (" (inherited from " .. fmt(from) .. ")") or ""))
    elseif field(d, "frameStrata") == 1 and d.parent and reparented(d) then
        w("- Strata: that of its anchor frame (not the group's)")
    end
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
    if isGroup(d) then describeGroup(d, s, used) else describeBody(d, s, used) end
    describeSubs(d, s, used)
    describeLoad(d, used)
    used.regionType = true
    if d.alpha and d.alpha ~= 1 then w("- Alpha: " .. fmt(d.alpha)) end
    used.alpha = true
    if isGroup(d) then
        -- groups show while any child shows; their own triggers do nothing
        markAll(d.triggers or {}, "triggers.", used)
    else
        describeTriggers(d, used)
    end
    describeConditions(d, used)
    describeActions(d, used)
    describeAnimation(d, used)
    used.sharedFrameLevel = true
    -- everything not read above, so nothing gets lost
    local raw = collectRaw(d, used)
    -- false, empty and the plain defaults in one line, still listed
    local quiet, loud = {}, {}
    for _, r in ipairs(raw) do
        if r:find(" = false$") or r:find(' = "{}"$') or r:find(" = 0$") or r:find(' = ""$') then
            quiet[#quiet + 1] = r:gsub(" = .*", "")
        else
            loud[#loud + 1] = r
        end
    end
    if #quiet > 0 then w("- False, zero or empty: " .. table.concat(quiet, ", ")) end
    if #loud > 0 then
        w("- Raw (not interpreted):")
        for _, r in ipairs(loud) do w("  - `" .. r .. "`") end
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
