-- Glam: Blizzard's UI made up where it is hard to read. For now the text on
-- the profession skill bars: white on a bright yellow fill, too small and
-- too thin. Glam only restyles text (SetFont, SetShadow); it writes no keys
-- into Blizzard's tables, so nothing Blizzard reads later is tainted.
local GROW = 2 -- points added to Blizzard's size; the crafting bar is 18 high
-- Blizzard's narrow number font is hard to read on the bright fills; the
-- standard face with a thick outline holds up on any color.
local FONT, OUTLINE = "Fonts\\FRIZQT__.TTF", "THICKOUTLINE"

local done = setmetatable({}, { __mode = "k" }) -- font strings already styled

local function style(text)
    if not text or done[text] then return end
    local font, size = text:GetFont()
    if not font then return end
    done[text] = true
    text:SetFont(FONT, size + GROW, OUTLINE)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    text:SetHeight(0) -- the crafting bar's text is fixed at 9 high; let it grow
end

-- For our own windows that show Blizzard's bars (Quartermaster's
-- disenchant window); our own table, so no taint.
BoGlam = { styleText = style }

-- The profession overview: one status bar per profession. In Forever
-- (Blizzard's Camelot templates) it is a page of the profession window
-- (ProfessionsFrame.BookPage) with the same rank bar as the recipe page;
-- Mainline has a separate ProfessionsBookFrame whose bar has a rankText.
local function styleOverview(page)
    local content = page and page.ProfessionsContentFrame
    if not content then return end
    for _, child in ipairs({ content:GetChildren() }) do
        local bar = child.StatusBar
        style(bar and (bar.rankText or bar.Rank and bar.Rank.Text))
    end
end

-- The profession window: the bar above the recipes, also in crafting orders.
local function styleBook() styleOverview(ProfessionsBookFrame) end

local function styleProfessions()
    local frame = ProfessionsFrame
    if not frame then return end
    styleOverview(frame.BookPage)
    local crafting = frame.CraftingPage and frame.CraftingPage.RankBar
    style(crafting and crafting.Rank and crafting.Rank.Text)
    local orders = frame.OrdersPage and frame.OrdersPage.OrderView and frame.OrdersPage.OrderView.RankBar
    style(orders and orders.Rank and orders.Rank.Text)
end

local hooked = {}
local function hook(addon)
    if hooked[addon] then return end
    if addon == "Blizzard_ProfessionsBook" and ProfessionsBookFrame then
        hooked[addon] = true
        ProfessionsBookFrame:HookScript("OnShow", styleBook)
        styleBook()
    elseif addon == "Blizzard_Professions" and ProfessionsFrame then
        hooked[addon] = true
        ProfessionsFrame:HookScript("OnShow", styleProfessions)
        styleProfessions()
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, addon) hook(addon) end)
for _, addon in ipairs({ "Blizzard_ProfessionsBook", "Blizzard_Professions" }) do
    if C_AddOns.IsAddOnLoaded(addon) then hook(addon) end
end
