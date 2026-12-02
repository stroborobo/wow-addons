-- The health and mana numbers on the player and target frames, readable the
-- way Glam makes the profession bars: the standard font, two points bigger,
-- thick outline, no shadow (it would cover the shield bar). The three font
-- strings of each bar (centre, left, right) are Blizzard's TextStatusBar texts; Blizzard only changes their
-- text, except that it sets a font object on the focus frame's, so that call
-- is hooked to style them again. Text only, no keys written into Blizzard's
-- tables.
local _, ns = ...

local GROW = 2
local FALLBACK_SIZE = 10 -- TextStatusBarText inherits SystemFont_Outline_Small (GameFonts.xml)
local KEYS = { "TextString", "LeftText", "RightText" }

local hooked = setmetatable({}, { __mode = "k" }) -- font strings we hooked

-- The size comes from the font object the string inherits, never from
-- GetFont of the string itself (secret there, see ns.baseSize); and a
-- font string is styled again on every call, so there is nothing to compare.
local function style(text)
    ns.styleFont(text, ns.baseSize(text, FALLBACK_SIZE, true) + GROW, { shadow = false })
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
    local content = PlayerFrame and PlayerFrame.PlayerFrameContent
    local main = content and content.PlayerFrameContentMain
    local playerHealth = main and main.HealthBarsContainer and main.HealthBarsContainer.HealthBar
    local playerMana = main and main.ManaBarArea and main.ManaBarArea.ManaBar
    local targetContent = TargetFrame and TargetFrame.TargetFrameContent
    local targetMain = targetContent and targetContent.TargetFrameContentMain
    local targetHealth = targetMain and targetMain.HealthBarsContainer and targetMain.HealthBarsContainer.HealthBar
    local targetMana = targetMain and targetMain.ManaBar
    for _, bar in ipairs({ playerHealth or false, playerMana or false, targetHealth or false, targetMana or false }) do
        styleBar(bar or nil)
    end
end

ns.atLogin(build)
