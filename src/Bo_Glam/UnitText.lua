-- The health and mana numbers on the target frame (the player's are drawn by
-- PlayerBars.lua), readable the
-- way Glam makes the profession bars: the standard font, two points bigger,
-- a normal outline, no shadow. The three
-- font strings of each bar (centre, left, right) are Blizzard's
-- TextStatusBar texts; Blizzard only changes their text, except that it sets
-- a font object on the focus frame's, so that call is hooked to style them
-- again. Text only, no keys written into Blizzard's tables.
local _, ns = ...

local GROW = 2
local FALLBACK_SIZE = 10 -- TextStatusBarText inherits SystemFont_Outline_Small (GameFonts.xml)
local KEYS = { "TextString", "LeftText", "RightText" }

local hooked = setmetatable({}, { __mode = "k" }) -- font strings we hooked

-- The size comes from the font object the string inherits, never from
-- GetFont of the string itself (secret there, see ns.baseSize); and a
-- font string is styled again on every call, so there is nothing to compare.
local function style(text)
    ns.styleFont(text, ns.baseSize(text, FALLBACK_SIZE, true) + GROW, { shadow = false, outline = "OUTLINE" })
end

local function styleBar(bar)
    if not bar then return end
    for _, key in ipairs(KEYS) do
        local text = bar[key]
        if text then
            style(text)
            if not hooked[text] then
                hooked[text] = true
                pcall(hooksecurefunc, text, "SetFontObject", function() style(text) end)
            end
        end
    end
end

local function build()
    for _, entry in ipairs(ns.unitBars()) do styleBar(entry.bar) end
end

ns.atLogin(build)
