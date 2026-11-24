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
} }
]])
f:close()

local here = arg[0]:match("^(.*)/") or "."
local p = assert(io.popen("lua " .. here .. "/wa-describe.lua " .. fixture))
local text = p:read("*a")
p:close()
os.remove(fixture)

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
has("point sub-texture keeps its own size", "14 x 16 at scale 1 (screen 21.0 x 24.0)")
has("dynamic group children ignore their own offsets", "placed by the dynamic group's layout")
has("animations are stated per phase", "start none; main preset alphaPulse; finish none")

if failures > 0 then
    io.stderr:write(failures .. " check(s) failed\n")
    os.exit(1)
end
print("all checks pass")
