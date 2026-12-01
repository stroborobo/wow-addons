-- Glam's bag bar: Blizzard's bar has a small backpack button and a free slot
-- count in a thin font. This one has a big backpack button with the count in
-- a large outlined font and the other bags as small buttons next to it, which
-- a small arrow folds away (kept per account).
--
-- The buttons are Blizzard's own (MainMenuBarBackpackButton,
-- CharacterBag0..3Slot), moved into our holder frame, so dragging a bag on
-- one, the tooltips, the open-bag highlight and the clicks work as before.
-- Nothing here is protected, so it also holds in combat. Glam writes no keys
-- into Blizzard's tables: the count is our own font string, and Blizzard's
-- own count is only made transparent. Blizzard's bar stays, invisible, since
-- Edit Mode and BagsBar:Layout still manage it; its key ring button stays on
-- it, so the key ring has no button here.
local _, ns = ...
ns = ns or {}

local BIG, SMALL = 1.25, 0.6 -- scale of the backpack button and the others
local GAP = 4
local FONT = "Fonts\\FRIZQT__.TTF"
local COUNT_SIZE = 20 -- points on screen; the button is scaled, the font made up for it
local OVERHANG = 3 -- default position: this far past the right edge of Blizzard's bar

-- Retail's round backpack: Mainline's "bag-main" (highlight
-- "bag-main-highlight", from Mainline's GetSlotAtlases) is the whole
-- backpack art, ring and bag, and Mainline gives the button no icon. Camelot
-- gives it an icon and a square frame instead, so with the ring the icon is
-- hidden. Whether the client has the ring's texture file isn't known
-- (AtlasInfo lists the atlas; a missing file shows green): set RING to nil
-- to keep a round icon without a ring, cut with a classic mask file (used by
-- the portraits).
local RING, RING_HIGHLIGHT = "bag-main", "bag-main-highlight"
local HIGHLIGHT_ALPHA = 0.6 -- Blizzard's 0.4 on a thin glow is faint; this glow covers the bag too, as on Retail
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

-- Free slots of the normal bags: quivers, ammo pouches and profession bags
-- (bag family not 0) hold only their own kind of item, so their free space
-- says nothing about room for loot. The key ring isn't counted either.
local function freeNormalSlots(getFree, lastBag)
    local total = 0
    for bag = 0, lastBag do
        local free, family = getFree(bag)
        if free and family == 0 then total = total + free end
    end
    return total
end
ns.freeNormalSlots = freeNormalSlots

local function build()
    local backpack = MainMenuBarBackpackButton
    if not backpack then return end
    local small = {}
    for i = 0, (NUM_BAG_SLOTS or 4) - 1 do
        local button = _G["CharacterBag" .. i .. "Slot"]
        if button then small[#small + 1] = button end
    end

    local holder = CreateFrame("Frame", "BoGlamBags", UIParent)
    holder:SetSize(45 * BIG, 45 * BIG)
    holder:SetFrameLevel(60)
    holder:SetMovable(true)
    holder:SetClampedToScreen(true)
    local saved = BoGlamDB.point
    if saved then
        holder:SetPoint(saved[1], UIParent, saved[2], saved[3], saved[4])
    elseif BagsBar then
        holder:SetPoint("RIGHT", BagsBar, "RIGHT", OVERHANG, 0)
    else
        holder:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -10, 40)
    end

    local toggle = CreateFrame("Button", nil, holder)
    toggle:SetSize(14, 22)
    toggle:SetFrameLevel(holder:GetFrameLevel() + 2)
    local arrow = toggle:CreateTexture(nil, "ARTWORK")
    arrow:SetAllPoints()
    arrow:SetAtlas("bag-arrow")
    toggle:RegisterForClicks("LeftButtonUp")
    toggle:RegisterForDrag("LeftButton")

    local count = backpack:CreateFontString(nil, "OVERLAY", nil, 7)
    count:SetFont(FONT, COUNT_SIZE / BIG, "THICKOUTLINE")
    count:SetPoint("BOTTOM", backpack, "BOTTOM", 0, 6)

    -- Round: with the ring, Blizzard's own icon and square frame art go
    -- transparent and the ring is the whole look; without it the icon is cut
    -- to a circle. Only alpha, masks and textures of our own, no keys in
    -- Blizzard's tables.
    local ring
    if RING and C_Texture and C_Texture.GetAtlasInfo(RING) then
        ring = backpack:CreateTexture(nil, "OVERLAY", nil, 5)
        ring:SetAllPoints(backpack)
        ring:SetAtlas(RING)
    end
    local mask = backpack:CreateMaskTexture()
    mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetPoint("TOPLEFT", backpack, "TOPLEFT", 2, -2)
    mask:SetPoint("BOTTOMRIGHT", backpack, "BOTTOMRIGHT", -3, 3)
    -- The hover and open-bag highlights are Blizzard's square border glow,
    -- which the circle mask would cut away. With the ring they get Retail's
    -- round highlight instead, drawn above the ring (the open-bag one is
    -- OVERLAY sublevel 6, the ring 5). Without a ring they are masked.
    local hover, open = backpack:GetHighlightTexture(), backpack.SlotHighlightTexture
    if ring and RING_HIGHLIGHT then
        -- Blizzard's UpdateTextures sets the square atlas again whenever it runs
        local function restyle()
            backpack.icon:SetAlpha(0)
            hover:SetAtlas(RING_HIGHLIGHT)
            hover:SetBlendMode("ADD")
            hover:SetAlpha(HIGHLIGHT_ALPHA)
            open:SetAtlas(RING_HIGHLIGHT)
        end
        hooksecurefunc(backpack, "UpdateTextures", restyle)
        restyle()
    else
        backpack.icon:AddMaskTexture(mask)
        hover:AddMaskTexture(mask)
        open:AddMaskTexture(mask)
    end

    -- What stays in Blizzard's invisible bar (the key ring button, the reagent
    -- bag slot, the bar itself) must not take the mouse: invisible, it still
    -- covered other buttons and showed tooltips. Mouse off rather than Hide,
    -- since Edit Mode and BagsBar:Layout manage their visibility. Out of
    -- combat only (these frames may be protected); a Layout in combat leaves
    -- it to the end of combat.
    local mouseDeferred = false
    local function silence(frame)
        frame:EnableMouse(false)
        for _, child in ipairs({ frame:GetChildren() }) do silence(child) end
    end
    local function silenceBlizzardBar()
        if not BagsBar then return end
        if InCombatLockdown() then
            mouseDeferred = true
            return
        end
        mouseDeferred = false
        silence(BagsBar)
    end

    local function layout()
        backpack:SetParent(holder)
        backpack:SetScale(BIG)
        backpack:ClearAllPoints()
        backpack:SetPoint("RIGHT", holder, "RIGHT")
        toggle:ClearAllPoints()
        toggle:SetPoint("RIGHT", backpack, "LEFT", -GAP / BIG, 0)
        local previous, anchor = toggle, "LEFT"
        for _, button in ipairs(small) do
            button:SetParent(holder)
            button:SetScale(SMALL)
            button:ClearAllPoints()
            button:SetPoint("RIGHT", previous, anchor, -GAP / SMALL, 0)
            button:SetShown(not BoGlamDB.collapsed)
            previous, anchor = button, "LEFT"
        end
        if backpack.FreeSlots then backpack.FreeSlots:SetAlpha(0) end
        backpack:GetNormalTexture():SetAlpha(0)
        backpack:GetPushedTexture():SetAlpha(0)
        if BagsBar then BagsBar:SetAlpha(0) end
        silenceBlizzardBar()
        if BoGlamDB.collapsed then arrow:SetTexCoord(1, 0, 0, 1) else arrow:SetTexCoord(0, 1, 0, 1) end
    end

    local function update()
        local free = freeNormalSlots(C_Container.GetContainerNumFreeSlots, NUM_BAG_SLOTS or 4)
        count:SetText(free)
        if free == 0 then count:SetTextColor(1, 0.2, 0.2)
        elseif free <= 5 then count:SetTextColor(1, 0.82, 0)
        else count:SetTextColor(1, 1, 1) end
    end

    toggle:SetScript("OnClick", function()
        BoGlamDB.collapsed = not BoGlamDB.collapsed
        layout()
    end)
    toggle:SetScript("OnDragStart", function() if IsShiftKeyDown() then holder:StartMoving() end end)
    toggle:SetScript("OnDragStop", function()
        holder:StopMovingOrSizing()
        local point, _, relative, x, y = holder:GetPoint()
        BoGlamDB.point = { point, relative, x, y }
    end)
    toggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Other bags")
        GameTooltip:AddLine("Click: show or hide. Shift-drag: move the bar.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Blizzard re-anchors its buttons on every Layout (after a cursor change
    -- too), so put them back right after.
    if BagsBar and BagsBar.Layout then hooksecurefunc(BagsBar, "Layout", layout) end

    local watch = CreateFrame("Frame")
    watch:RegisterEvent("BAG_UPDATE_DELAYED")
    watch:RegisterEvent("PLAYER_ENTERING_WORLD")
    watch:RegisterEvent("PLAYER_REGEN_ENABLED")
    watch:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            if mouseDeferred then silenceBlizzardBar() end
        else
            update()
        end
    end)

    layout()
    update()
    ns.holder, ns.toggle, ns.update = holder, toggle, update
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, addon)
    if event == "ADDON_LOADED" then
        if addon == "Bo_Glam" then BoGlamDB = BoGlamDB or {} end
    else
        self:UnregisterAllEvents()
        build()
    end
end)
