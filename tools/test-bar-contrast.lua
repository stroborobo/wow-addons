-- Can white numbers be read on Glam's unit bars? Takes the generated
-- src/Bo_Glam/media/Bar.tga, tints it as UnitBars.lua does, and computes the
-- WCAG 2 contrast ratio of white text against the lightest pixel in the
-- region where a number sits: the last quarter for the number on the right
-- (needs 4.5:1, fails below), the first quarter for the percentage on the
-- left (3:1 wanted, a warning only).
-- Usage: direnv exec . lua tools/test-bar-contrast.lua   (exit 0 ok, 1 failed)

-- The tints are UnitBars.lua's HEALTH and MANA; the other power types use
-- Blizzard's colours, which are brighter than these.
local TINTS = { health = { 0, 156 / 255, 0 }, mana = { 0.06, 0.47, 1 } }
local NEEDED, WANTED = 4.5, 3

local f = assert(io.open("src/Bo_Glam/media/Bar.tga", "rb"))
local head, data = f:read(18), f:read("*a")
f:close()
assert(head:byte(3) == 2 and head:byte(17) == 32, "Bar.tga: uncompressed 32 bit TGA expected")
local width, height = head:byte(13) + head:byte(14) * 256, head:byte(15) + head:byte(16) * 256

-- gray of a pixel (the file is grayscale: any colour channel will do)
local function gray(column, row) return data:byte((row * width + column) * 4 + 1) end

-- WCAG 2 relative luminance of an sRGB colour given as 0..1 channels
local function linear(c) return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
local function luminance(r, g, b) return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b) end
local WHITE = luminance(1, 1, 1)

-- Worst case in a region: the lightest bar pixel (the rows in the middle,
-- where the text sits; the 1 px edge lines are lighter and not under it).
local function contrast(tint, from, to)
    local lightest = 0
    for row = 2, height - 3 do
        for column = from, to do lightest = math.max(lightest, gray(column, row)) end
    end
    local g = lightest / 255
    local bar = luminance(tint[1] * g, tint[2] * g, tint[3] * g)
    return (WHITE + 0.05) / (bar + 0.05)
end

local quarter = math.floor(width / 4)
local failed = false
for _, name in ipairs({ "health", "mana" }) do
    local right = contrast(TINTS[name], width - quarter, width - 1)
    local left = contrast(TINTS[name], 0, quarter - 1)
    local ok = right >= NEEDED
    local t = TINTS[name]
    local function rgb(column) local g = gray(column, 8) return string.format("(%d,%d,%d)", t[1] * g + 0.5, t[2] * g + 0.5, t[3] * g + 0.5) end
    io.write(string.format("     %s bar: left end %s, middle %s, right end %s\n", name, rgb(0), rgb(math.floor(width / 2)), rgb(width - 1)))
    io.write(string.format("%s %s right number %.1f:1 (needs %.1f), left %.1f:1 (wanted %.1f)%s\n",
        ok and "ok  " or "FAIL", name, right, NEEDED, left, WANTED, left < WANTED and "  WARNING: below wanted" or ""))
    failed = failed or not ok
end
os.exit(failed and 1 or 0)
