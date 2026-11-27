-- Checks wa-describe.lua against the WeakAuras traps that misled the Auren
-- rebuild (23-24 Nov 2026). Each case names the trap it guards.
-- Usage: lua tools/test-wa-describe.lua   (exit 1 on a failure)

local fixture = os.tmpname()
local f = assert(io.open(fixture, "w"))
f:write([[
WeakAurasSaved = { displays = {
  ["Root"] = { id = "Root", regionType = "group", scale = 1.5,
    controlledChildren = { "Shards", "Bars", "Missing" },
    anchorFrameType = "SELECTFRAME", anchorFrameFrame = "PlayerFrame", anchorPoint = "CENTER" },
  ["Shards"] = { id = "Shards", parent = "Root", regionType = "group", scale = 1.2,
    controlledChildren = { "Bowl 2", "Bowl 1" },
    anchorFrameType = "SCREEN", anchorFrameFrame = "PlayerFrame", anchorPoint = "BOTTOM",
    xOffset = -68, yOffset = -40,
    border = false, borderBackdrop = "Blizzard Tooltip", backdropColor = { 1, 1, 1, 0.5 } },
  ["Bowl 1"] = { id = "Bowl 1", parent = "Shards", regionType = "empty", width = 17, height = 22,
    xOffset = 8.5, yOffset = 0, load = { use_class = true, class = { single = "WARLOCK" },
      use_mounted = false, use_alive = true, use_itemtypeequipped = false,
      itemtypeequipped = { multi = { [1030] = true } }, use_spellknown = false },
    subRegions = {
      { type = "subtexture", textureTexture = "Warlock-EmptyShard", anchor_mode = "area",
        width = 32, height = 32 },
      { type = "subtexture", textureTexture = "Warlock-ReadyShard", anchor_mode = "area",
        width = 32, height = 32, xOffset = 1, yOffset = 1 },
      { type = "subtext", text_text = "%p", text_visible = false },
    },
    conditions = { { check = { trigger = 1, variable = "value", op = "<", value = "1" },
      changes = { { property = "sub.2.textureVisible" } } } } },
  ["Bowl 2"] = { id = "Bowl 2", parent = "Shards", regionType = "empty", width = 17, height = 22,
    xOffset = 17.5, yOffset = 0 },
  ["Bars"] = { id = "Bars", parent = "Root", regionType = "group", controlledChildren = { "Bar" } },
  ["Bar"] = { id = "Bar", parent = "Bars", regionType = "aurabar", width = 10, height = 125,
    selfPoint = "BOTTOM", anchorPoint = "TOP", xOffset = 69,
    subRegions = { { type = "subtexture", textureTexture = "Pip", anchor_mode = "point",
      width = 14, height = 16, scale = 1, self_point = "CENTER", anchor_point = "LEFT" } } },
  ["Missing"] = { id = "Missing", parent = "Root", regionType = "dynamicgroup", grow = "LEFT",
    controlledChildren = { "Icon" } },
  ["Icon"] = { id = "Icon", parent = "Missing", regionType = "icon", width = 40, height = 40,
    xOffset = 99, animation = { main = { type = "preset", preset = "alphaPulse" } } },

  -- item 17: a SELECTFRAME child group is reparented to its anchor frame
  ["Outer"] = { id = "Outer", regionType = "group", scale = 2, frameStrata = 2,
    controlledChildren = { "Detached", "Plain" } },
  ["Detached"] = { id = "Detached", parent = "Outer", regionType = "group", scale = 1.5,
    anchorFrameType = "SELECTFRAME", anchorFrameFrame = "TargetFrame",
    controlledChildren = { "DetachedKid" } },
  ["DetachedKid"] = { id = "DetachedKid", parent = "Detached", regionType = "empty", width = 10, height = 10 },
  ["Plain"] = { id = "Plain", parent = "Outer", regionType = "empty", width = 10, height = 10 },

  -- items 1, 2, 3, 4, 5, 14, 7, 9: one aura per trap
  ["Traps"] = { id = "Traps", regionType = "group", controlledChildren = { "Seal", "Creature", "Level", "Empty", "Icon0", "Vert", "Mouse" } },
  ["Seal"] = { id = "Seal", parent = "Traps", regionType = "icon", width = 20, height = 20,
    iconSource = 0, displayIcon = 135971, texture = "Interface\\Stored\\Ignored",
    load = { use_zone = true, zone = "Stormwind, -Elwynn",
      use_talent = false, talent = { multi = { [123] = true, [456] = false } } },
    triggers = { { trigger = { type = "aura2", useExactSpellId = true, auraspellids = { 25780, 1022 },
      useRem = false, rem = "60", remOperator = "<", ownOnly = true, event = "Health" } } },
    conditions = { { check = { trigger = 1, variable = "OR", checks = {
      { trigger = 1, variable = "expirationTime", op = "<=", value = "7" },
      { trigger = 1, variable = "show", value = 0 } } },
      changes = { { property = "sub.1.glow", value = true }, { value = 1 } } } } },
  ["Creature"] = { id = "Creature", parent = "Traps", regionType = "icon", width = 20, height = 20,
    triggers = { { trigger = { type = "unit", unit = "target",
      use_creatureTypeIndex = false, creatureTypeIndex = { multi = { [1] = true, [2] = true } },
      use_character = false, character = "npc", use_x = true, x = { single = 3 } } } } },
  ["Level"] = { id = "Level", parent = "Traps", regionType = "icon", width = 20, height = 20,
    load = { use_level = true, level = { "70" }, level_operator = { "<" } } },
  ["Empty"] = { id = "Empty", parent = "Traps", regionType = "empty", width = 5, height = 5,
    texture = "Interface\\Empty\\Texture", color = { 1, 0, 0, 1 } },
  ["Icon0"] = { id = "Icon0", parent = "Traps", regionType = "icon", width = 5, height = 5 },
  ["Vert"] = { id = "Vert", parent = "Traps", regionType = "aurabar", width = 10, height = 100,
    orientation = "VERTICAL_INVERSE", inverse = false, icon = false, spark = false,
    barColor = { 0, 1, 0, 1 }, barColor2 = { 1, 0, 0, 1 }, backgroundColor = { 0, 0, 0, 0.5 } },
  ["Mouse"] = { id = "Mouse", parent = "Traps", regionType = "empty", width = 5, height = 5,
    anchorFrameType = "MOUSE", anchorPoint = "TOP" },
} }
]])
f:close()

local here = arg[0]:match("^(.*)/") or "."
local function quote(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local p = assert(io.popen("lua " .. quote(here .. "/wa-describe.lua") .. " " .. quote(fixture)))
local text = p:read("*a")
p:close()
os.remove(fixture)
-- a crash prints nothing on stdout (its error goes to stderr): say so once
-- instead of failing every check below
if not text:match("%S") then
    io.stderr:write("FAIL wa-describe printed nothing\n")
    os.exit(1)
end

local failures = 0
local function has(trap, needle)
    if not text:find(needle, 1, true) then
        failures = failures + 1
        io.stderr:write("FAIL " .. trap .. "\n  expected: " .. needle .. "\n")
    end
end
local function hasNot(trap, needle)
    if text:find(needle, 1, true) then
        failures = failures + 1
        io.stderr:write("FAIL " .. trap .. "\n  unexpected: " .. needle .. "\n")
    end
end

has("area sub-texture fills the region, width/height ignored",
    "fills the region 17 x 22, grown by 0/0 on each side = 17 x 22")
has("area offsets grow the texture on each side, not shift it",
    "grown by 1/1 on each side = 19 x 24")
has("scales multiply up the group chain (1.2 x 1.5)", "effective scale 1.8 (screen 30.6 x 39.6)")
has("SCREEN anchor inside a group ignores anchorPoint", "stored anchorPoint BOTTOM is ignored inside a group")
has("SCREEN anchor ignores a leftover anchorFrameFrame", "anchorFrameFrame \"PlayerFrame\" is ignored")
has("offsets count in the region's own scale", "PlayerFrame CENTER -122.4, -72.0")
has("later children lie on top: Bowl 1 is listed last", "child 2 of 2 in its group, frame level 12")
has("a stored border is off unless border = true", "Border: none (border settings stored but unused)")
has("a condition without value sets false", "sub.2.textureVisible = (value not stored: false or unset)")
has("text_visible = false hides the text until a condition shows it", "hidden by default")
has("tristate use_mounted = false means not mounted", "not when mounted")
has("multiselect use_X = false means the multi selection", "itemtypeequipped one of 1030")
hasNot("non-tristate use_X = false is just off", "not when spellknown")
has("selfPoint and anchorPoint both count", "its BOTTOM on group \"Bars\" CENTER")
has("point sub-texture: size only, its stored scale is never applied",
    "14 x 16 (screen 21.0 x 24.0)")

-- item 17: SetParent(anchor frame) takes the region out of its group: it
-- keeps its own scale 1.5, not 2 x 1.5, and loses the group's strata
has("reparented group keeps only its own scale", "- Scale: 1.5\n")
hasNot("reparented group does not inherit the parent scale", "effective 3")
has("reparent is announced", "reparented to the anchor frame")
-- a SCREEN child of the reparented group still inherits from it
has("child of a reparented group", "effective scale 1.5 (screen 15.0 x 15.0)")
has("child in the group keeps the product", "effective scale 2 (screen 20.0 x 20.0)")
has("strata 1 is inherited from the group", "BACKGROUND (inherited from \"Outer\")")
has("a reparented region takes its anchor frame's strata", "that of its anchor frame")

has("dynamic group children ignore their own offsets", "placed by the dynamic group's layout")
-- item 1: nested OR checks are read, timer variables are remaining seconds
has("nested check is read, timer means remaining seconds", "remaining time <= 7 s")
has("nested show check", "trigger 1 is not active")
-- item 15: a change without a property does nothing
has("change without a property is ignored", "change without a property: ignored")
-- item 2: multi under use_X = false, single under use_X = true, inert values
has("use_X false reads the multi keys", "creatureTypeIndex one of 1/2")
has("use_X true reads single", "x = 3")
hasNot("inert plain value under use_character = false", "character = \"npc\"")
has("inert value is listed as ignored", "character (use_character is false)")
-- item 3: multiEntry level pairs with its operator
has("level operator is kept", "level < 70")
-- item 4: talents are multiTristate, false means must not have
has("talent false means lacks", "has 123 and lacks 456")
-- item 5: ids print whole
has("spell ids are not %g-mangled", "auraspellids = {25780, 1022}")
-- item 14: a "-X" zone entry means not in X
has("zone negation", "zone in Stormwind; not in Elwynn")
-- item 6: On screen names the aura's own selfPoint, not the outermost one
has("own selfPoint in On screen", "its BOTTOM point at PlayerFrame CENTER")
-- item 7: empty regions have no texture or colour; icon uses iconSource
hasNot("empty region has no texture", "Interface\\Empty\\Texture")
has("iconSource 0 uses displayIcon, not data.texture", "the fixed displayIcon 135971")
hasNot("data.texture is not an icon", "Interface\\Stored\\Ignored")
-- item 9: VERTICAL_INVERSE anchors the fill at the bottom; barColor2 inert
has("vertical inverse grows upward", "anchored at the bottom edge and grows toward the top")
has("full at the start without inverse", "full at the start of a timer")
-- item 18: MOUSE anchors to the mouse frame, not the group
has("MOUSE anchors to the mouse frame", "its CENTER on the mouse cursor frame CENTER")
has("animations are stated per phase", "start none; main preset alphaPulse; finish none")

if failures > 0 then
    io.stderr:write(failures .. " check(s) failed\n")
    os.exit(1)
end
print("all checks pass")
