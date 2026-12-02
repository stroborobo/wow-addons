-- Zap's window (/zap or the macro "0P Disenchant"). Built for the
-- controller; frame, sounds, Escape and the cursor come from BoCore.panel:
--   - The card on top glows like a proc: the one button pressed
--     over and over. With nothing ready it casts Disenchant without a
--     target, to pick a new item by hand.
--   - Below, the rest in groups: Next (the listed ones, the card's item
--     first), Available (other weapons and armour from Uncommon up in the
--     bags, so the bags need not be opened at all), Kept (equipment set or
--     /equip line: the first press only arms the row, the second
--     disenchants) and Previously (listed, not in the bags; folded on each
--     open, one press on its header unfolds it). Every listed
--     row has its own X button on the right to remove it; one column for
--     rows, one for the X buttons, so the d-pad steps straight between
--     them.
--   - A footer shows what the latest disenchant gave, as item tiles.
-- Each disenchant button is a secure button that casts onto its bag slot
-- (Zap.lua), so ConsolePort's click counts as a key press. Secure buttons
-- can't change in combat: the window is a secure panel, which closes when
-- combat starts and won't open during it.
local _, ns = ...

local PREFIX, SPELL = ns.PREFIX, ns.SPELL
-- as high as the professions window (Camelot ProfessionsFrame, 594)
local WIDTH, HEIGHT = 400, 594
local PAD = 14 -- inside the inset
local CARD_ICON = 52
local CARD_H = CARD_ICON + 12
-- The list hangs from the inset by numbers: secure buttons may only hang
-- from frames, and an anchor chain that ends at a text fails ("Cannot
-- anchor protected frames to regions").
local LIST_TOP = PAD + CARD_H + 12
-- The tray with the results, docked at the inset's bottom, so the list
-- above never moves when a result comes in.
-- The tray is a section across the inset's whole width, inside its
-- border (EDGE); its tiles line up with the list's icons (PAD).
local TILE, TILE_GAP, TRAY_PAD, EDGE = 40, 8, 10, 3
local FOOT_H = TILE + 2 * TRAY_PAD
local FLASH_TIME, FLOAT_TIME, FLOAT_RISE = 0.7, 1.4, 22
-- The hover of the professions window's recipe list (Blizzard_Professions-
-- RecipeList.xml: HighlightOverlay); the quest title highlight painted a
-- whole row yellow.
local HOVER = "Professions_Recipe_Hover"
local HOVER_ALPHA = 0.5
local ROW_H, HEADER_H, ICON = 36, 24, 30
local X_SIZE, X_GAP = 28, 10
local ARM_TIME = 4 -- seconds a red row stays armed

local frame
-- Every item disenchanting gave since login, in the order it first came,
-- so tiles never swap places; a tile shows how many are in the bags now.
-- One with none left in the bags (banked, sold, used) is left out until
-- some come back.
local results = {} -- { {id, link}, ... }
local gained = {}  -- itemID -> amount not yet shown as "+N"

local function quality(id)
    local q = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    if not q then q = select(3, C_Item.GetItemInfo(id)) end
    return q and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].color
end

-- Icon with the bags' quality frame around it.
local function itemIcon(parent, size)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    local border = parent:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Common\\WhiteIconFrame")
    border:SetAllPoints(icon)
    icon.border = border
    return icon
end

local function showItem(icon, id, absent)
    icon:SetTexture(C_Item.GetItemIconByID(id))
    icon:SetDesaturated(absent)
    local color = quality(id)
    icon.border:SetShown(color ~= nil and not absent)
    if color then icon.border:SetVertexColor(color:GetRGB()) end
end

local function nameText(row, withCount)
    local name = row.name or ("item " .. row.id)
    -- the card's glow covers the icon's count, so it goes behind the name
    if withCount and row.count > 1 then name = name .. " x" .. row.count end
    if row.state == "absent" then return GRAY_FONT_COLOR:WrapTextInColorCode(name) end
    local color = quality(row.id)
    return color and color:WrapTextInColorCode(name) or name
end

local function tooltip(b)
    local row = b.row
    if not row then return end
    BoCore.showTooltip(b, function(tip)
        local row = b.row -- the button may be reused while the tooltip is up
        if not row then return end
        if row.bag then tip:SetBagItem(row.bag, row.slot) else tip:SetItemByID(row.id) end
    end)
end

-- Disenchant without a target: the game asks for the item.
local function armByHand(b)
    b:SetAttribute("type1", "spell")
    b:SetAttribute("spell1", SPELL)
    b:SetAttribute("target-bag", nil)
    b:SetAttribute("target-slot", nil)
end

local refresh

-- While Disenchant casts, the card shows what is being disenchanted, so a
-- press on a row far down shows its effect at the top. The row comes from
-- the button pressed (PreClick runs before the cast).
local casting -- { row = row or nil, start = ms, finish = ms }
local pressed, pressedAt

-- The bag changes between an update and the refresh after it (sorting,
-- selling), so the slot a button targets may hold another item by now.
-- PreClick runs before the cast, so a refresh here puts the attributes
-- right; in combat refresh does nothing (they can't change), but the window
-- is closed then anyway. If the button shows another item after that, the
-- press does nothing: the player pressed on what they saw, not on what
-- moved under it. The next refresh arms the button again.
local function stillThere(row)
    local info = C_Container.GetContainerItemInfo(row.bag, row.slot)
    return info and info.itemID == row.id
end

local function notePress(b)
    local row = b.row
    if row and row.bag and not stillThere(row) then
        refresh()
        if not InCombatLockdown() and not (b.row and b.row.id == row.id) then
            b:SetAttribute("type1", nil)
            ns.refreshDisenchantWindow()
        end
    end
    pressed, pressedAt = b.row, GetTime()
end

-- After the secure click: a red row arms on its first press.
local function postClick(b)
    local row = b.row
    if not row or InCombatLockdown() or row.state ~= "kept" or b.armed then return end
    b.armed = true
    ns.armDisenchant(b, row)
    b.name:SetText(RED_FONT_COLOR:WrapTextInColorCode("Press again to disenchant"))
    C_Timer.After(ARM_TIME, function()
        if b.armed and b.row == row then refresh() end
    end)
end

-- The card: the first listed item.
local function createCard(f)
    local c = ns.newDisenchantButton(nil, f)
    c:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", PAD, -PAD)
    c:SetPoint("RIGHT", f.Inset, "RIGHT", -PAD, 0)
    c:SetHeight(CARD_H)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.06)
    c:SetHighlightAtlas(HOVER, "BLEND") -- as there, not added
    c:GetHighlightTexture():SetAlpha(HOVER_ALPHA)
    c.icon = itemIcon(c, CARD_ICON)
    c.icon:SetPoint("LEFT", 8, 0)
    -- Blizzard's proc glow, on a frame of its own: the action bars'
    -- alert manager keeps a table addons must not write to.
    c.glow = CreateFrame("Frame", nil, c, "ActionButtonSpellAlertTemplate")
    c.glow:SetSize(CARD_ICON * 1.4, CARD_ICON * 1.4)
    c.glow:SetPoint("CENTER", c.icon)
    c.label = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.label:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 12, -4)
    c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    c.name:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -4)
    c.name:SetPoint("RIGHT", -8, 0)
    c.name:SetJustifyH("LEFT")
    c.name:SetWordWrap(false)
    -- the cast bar of the game's casting bar art, under the name
    c.cast = CreateFrame("StatusBar", nil, c)
    c.cast:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -6)
    c.cast:SetPoint("RIGHT", -12, 0)
    c.cast:SetHeight(10)
    c.cast:SetMinMaxValues(0, 1)
    c.cast:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    local fill = c.cast:GetStatusBarTexture()
    if C_Texture.GetAtlasInfo("ui-castingbar-filling-applyingcrafting") then
        fill:SetAtlas("ui-castingbar-filling-applyingcrafting")
    else
        fill:SetVertexColor(1, 0.7, 0)
    end
    local castBg = c.cast:CreateTexture(nil, "BACKGROUND")
    castBg:SetAllPoints()
    castBg:SetColorTexture(0, 0, 0, 0.5)
    c.cast:Hide()
    c.cast:SetScript("OnUpdate", function(self)
        if not casting then self:Hide() return end
        local span = casting.finish - casting.start
        self:SetValue(span > 0 and (GetTime() * 1000 - casting.start) / span or 1)
    end)
    -- the item drops into the card: it lands a little large and settles
    c.pop = c.icon:CreateAnimationGroup()
    local settle = c.pop:CreateAnimation("Scale")
    if settle.SetScaleFrom then
        settle:SetScaleFrom(1.35, 1.35)
        settle:SetScaleTo(1, 1)
    end
    settle:SetDuration(0.25)
    settle:SetSmoothing("OUT")
    c:SetScript("OnEnter", tooltip)
    c:SetScript("OnLeave", GameTooltip_Hide)
    c:HookScript("PreClick", notePress)
    f.card = c
end

local function showCard(c, row)
    c.row = row
    c.cast:SetShown(casting ~= nil)
    if casting then
        -- the press stays armed for the next item; only the face shows
        -- what is happening
        if row then ns.armDisenchant(c, row) else armByHand(c) end
        local now = casting.row
        if now then
            showItem(c.icon, now.id, false)
            c.name:SetText(nameText(now))
        else
            c.icon:SetTexture(C_Spell.GetSpellTexture(SPELL))
            c.icon:SetDesaturated(false)
            c.icon.border:Hide()
            c.name:SetText("")
        end
        c.label:SetText("DISENCHANTING")
        return
    end
    if row then
        ns.armDisenchant(c, row)
        showItem(c.icon, row.id, false)
        c.label:SetText("PRESS TO DISENCHANT")
        c.name:SetText(nameText(row, true))
    else
        armByHand(c)
        c.icon:SetTexture(C_Spell.GetSpellTexture(SPELL))
        c.icon:SetDesaturated(false)
        c.icon.border:Hide()
        c.label:SetText("NOTHING READY")
        c.name:SetText("Disenchant by hand")
    end
    -- The burst plays when a new item comes up; the loop keeps going.
    local id = row and row.id or 0
    if c.shownId ~= id then
        c.shownId = id
        c.glow.animationPlaying = true
        c.glow:Show()
        c.glow.ProcStartAnim:Play()
    end
end

local function createScroll(f)
    f.rowPool, f.headerPool, f.placed = {}, {}, {}
    -- the content's width is the scroll frame's, set on refresh
    local scroll, content = BoCore.scrollList(f, {
        entries = function() return f.placed end,
        -- the X goes with its row; only listed items have one
        onClip = function(p, shown) if p.x then p.x:SetShown(shown and p.widget.row.learned) end end,
    })
    scroll:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", PAD, -LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -PAD - 24, EDGE + FOOT_H + 8)
    f.scroll, f.content = scroll, content
end

local function newRow(content)
    local b = ns.newDisenchantButton(nil, content)
    b:SetHeight(ROW_H)
    b:SetHighlightAtlas(HOVER, "BLEND") -- as there, not added
    b:GetHighlightTexture():SetAlpha(HOVER_ALPHA)
    b.tint = b:CreateTexture(nil, "BACKGROUND")
    b.tint:SetAllPoints()
    b.icon = itemIcon(b, ICON)
    b.icon:SetPoint("LEFT", 3, 0)
    b.count = BoCore.countText(b)
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -1, 1)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 10, 0)
    b.name:SetPoint("RIGHT", -6, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b:SetScript("OnEnter", tooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:HookScript("PostClick", postClick)
    b:HookScript("PreClick", notePress)
    -- The remove button, one column right of every row: Blizzard's square
    -- icon button (the auction house's favourites button) with the red X
    -- Blizzard's own frames use. Both are art this client ships; an atlas
    -- tried before showed no frame in game.
    local x = CreateFrame("Button", nil, content, "SquareIconButtonTemplate")
    x:SetSize(X_SIZE, X_SIZE)
    x:SetAtlas("common-icon-redx")
    x.Icon:SetSize(14, 14)
    -- The template sets the icon one pixel left of centre (for older art)
    -- and moves it there on every release; this frame art is centred.
    x.Icon:SetPoint("CENTER")
    x:SetScript("OnMouseDown", function(self) self.Icon:SetPoint("CENTER", 1, -1) end)
    x:SetScript("OnMouseUp", function(self) self.Icon:SetPoint("CENTER") end)
    x:SetScript("OnClick", function()
        if b.row and not InCombatLockdown() then ns.forgetDisenchant(b.row.id) end
    end)
    -- What the press does to this row, in one line: an item in Next drops
    -- to Available (it stays disenchantable); the others leave the list.
    x:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local state = b.row and b.row.state
        GameTooltip:SetText(state == "ok" and "Remove from Next"
            or state == "absent" and "Remove from Previously"
            or "Remove from the list", 1, 1, 1)
        GameTooltip:Show()
    end)
    x:SetScript("OnLeave", GameTooltip_Hide)
    b.x = x
    return b
end

local function fillRow(b, row)
    b.row, b.armed = row, false
    showItem(b.icon, row.id, row.state == "absent")
    b.count:SetText(row.count > 1 and tostring(row.count) or "")
    b.name:SetText(nameText(row))
    if row.state == "kept" then
        b.tint:SetColorTexture(0.8, 0.1, 0.1, 0.15)
    else
        b.tint:SetColorTexture(0, 0, 0, 0)
    end
    local free = row.state == "ok" or row.state == "other"
    ns.armDisenchant(b, free and row or nil)
    b:SetEnabled(row.state ~= "absent")
end

local GROUPS = {
    { state = "ok", title = "Next", color = NORMAL_FONT_COLOR },
    { state = "other", title = "Available", color = NORMAL_FONT_COLOR },
    { state = "kept", title = "Kept: in a set or a macro", color = RED_FONT_COLOR },
    -- folded on every open: nothing there disenchants, and each row would
    -- be one more cursor stop between the card and the rest
    { state = "absent", title = "Previously", color = GRAY_FONT_COLOR, foldable = true },
}
local FOLD_H = 36

-- The foldable header as in Blizzard's group finder (LFGBrowseSearchEntry-
-- GroupingTemplate, rebuilt here: that template lives in the load-on-demand
-- group finder addon, and loading it from Zap could taint Blizzard's search).
local function foldHeader(f)
    if f.fold then return f.fold end
    local h = CreateFrame("Button", nil, f.content)
    h:SetHeight(FOLD_H)
    local bg = h:CreateTexture(nil, "BACKGROUND")
    bg:SetAtlas("common-button-list-collapseExpand")
    -- flush with the rows below; Blizzard's 3 px inset matches its own
    -- entries, not Zap's
    bg:SetPoint("TOPLEFT", 0, -8)
    bg:SetPoint("BOTTOMRIGHT", 0, 0)
    h.label = h:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h.label:SetPoint("LEFT", 12, -4)
    h.label:SetJustifyH("LEFT")
    h.expand = h:CreateTexture(nil, "ARTWORK")
    h.expand:SetAtlas("common-button-list-plus", true)
    h.expand:SetPoint("RIGHT", -12, -5)
    h.collapse = h:CreateTexture(nil, "ARTWORK")
    h.collapse:SetAtlas("common-button-list-minus", true)
    h.collapse:SetPoint("RIGHT", -12, -5)
    local hl = h:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAtlas("common-button-list-collapseExpand")
    hl:SetBlendMode("ADD")
    hl:SetPoint("TOPLEFT", 0, -7)
    hl:SetPoint("BOTTOMRIGHT", 0, -1)
    h:SetScript("OnClick", function()
        f.unfolded = not f.unfolded
        ns.refreshDisenchantWindow()
    end)
    f.fold = h
    return h
end

local function header(f, i)
    local h = f.headerPool[i]
    if not h then
        h = CreateFrame("Frame", nil, f.content)
        h:SetHeight(HEADER_H)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h.text:SetPoint("BOTTOMLEFT", 2, 4)
        h.line = h:CreateTexture(nil, "ARTWORK")
        h.line:SetHeight(1)
        h.line:SetPoint("BOTTOMLEFT", 0, 1)
        h.line:SetPoint("BOTTOMRIGHT", 0, 1)
        f.headerPool[i] = h
    end
    return h
end

-- A big item tile as in the bags: icon, quality frame, count, tooltip.
local function newTile(parent)
    local t = CreateFrame("Button", nil, parent)
    t:SetSize(TILE, TILE)
    t.icon = itemIcon(t, TILE)
    t.icon:SetAllPoints()
    t.count = BoCore.countText(t)
    t.count:SetPoint("BOTTOMRIGHT", -2, 2)
    t:SetScript("OnEnter", function(self)
        if not self.item then return end
        BoCore.showTooltip(self, function(tip) tip:SetHyperlink(self.item) end)
    end)
    t:SetScript("OnLeave", GameTooltip_Hide)

    -- A new result: the tile lights up and "+N" rises from it.
    local flash = t:CreateTexture(nil, "OVERLAY", nil, 7)
    flash:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    flash:SetBlendMode("ADD")
    flash:SetAllPoints()
    flash:SetAlpha(0)
    t.flashAnim = flash:CreateAnimationGroup()
    local up = t.flashAnim:CreateAnimation("Alpha")
    up:SetFromAlpha(0) up:SetToAlpha(1) up:SetDuration(0.15) up:SetOrder(1)
    local down = t.flashAnim:CreateAnimation("Alpha")
    down:SetFromAlpha(1) down:SetToAlpha(0) down:SetDuration(FLASH_TIME) down:SetOrder(2)

    t.plus = t:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    t.plus:SetPoint("BOTTOM", t, "TOP", 0, -10)
    -- white and large with a thick outline: it reads over any icon
    local font, size = t.plus:GetFont()
    if font then t.plus:SetFont(font, size + 4, "THICKOUTLINE") end
    t.plus:SetTextColor(1, 1, 1)
    t.plus:SetAlpha(0)
    t.floatAnim = t.plus:CreateAnimationGroup()
    local rise = t.floatAnim:CreateAnimation("Translation")
    rise:SetOffset(0, FLOAT_RISE) rise:SetDuration(FLOAT_TIME)
    local fade = t.floatAnim:CreateAnimation("Alpha")
    fade:SetFromAlpha(1) fade:SetToAlpha(0) fade:SetDuration(FLOAT_TIME)
    return t
end

local function tileX(i) return PAD - EDGE + (i - 1) * (TILE + TILE_GAP) end

local function createFooter(f)
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", EDGE, EDGE)
    foot:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -EDGE, EDGE)
    foot:SetHeight(FOOT_H)
    -- "+N" rises above the tray, over the list's last row.
    foot:SetFrameLevel(f:GetFrameLevel() + 20)
    -- Picked from candidates (tools/atlas-sheet.py, then in the game).
    foot.art = foot:CreateTexture(nil, "BACKGROUND")
    foot.art:SetAllPoints()
    foot.art:SetAtlas("weeklyrewards-background-currency-unlocked")
    -- the gold line under the list's group headers, along the top edge
    foot.edge = foot:CreateTexture(nil, "ARTWORK")
    foot.edge:SetPoint("TOPLEFT") foot.edge:SetPoint("TOPRIGHT")
    foot.edge:SetHeight(1)
    foot.edge:SetColorTexture(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, 0.6)
    foot.tiles = {}
    f.foot = foot
end

local function tileCount(foot)
    return math.max(1, math.floor((foot:GetWidth() - 2 * (PAD - EDGE) + TILE_GAP) / (TILE + TILE_GAP)))
end

local function itemCount(id)
    local count = C_Item.GetItemCount and C_Item.GetItemCount(id) or GetItemCount(id)
    return count or 0
end

local function showResults(f)
    local foot = f.foot
    for _, t in ipairs(foot.tiles) do t:Hide() end
    local i = 0
    for _, r in ipairs(results) do
        local n = itemCount(r.id)
        if n == 0 then
            gained[r.id] = nil -- its "+N" is old news once it comes back
        elseif i < tileCount(foot) then
            i = i + 1
            local t = foot.tiles[i] or newTile(foot)
            foot.tiles[i] = t
            t:SetPoint("BOTTOMLEFT", tileX(i), TRAY_PAD)
            t.item = r.link
            showItem(t.icon, r.id, false)
            t.count:SetText(n > 1 and tostring(n) or "")
            t:Show()
            if gained[r.id] then
                t.plus:SetText("+" .. gained[r.id])
                gained[r.id] = nil
                t.flashAnim:Stop() t.flashAnim:Play()
                t.floatAnim:Stop() t.floatAnim:Play()
            end
        end
    end
end

function refresh()
    local f = frame
    if not f or not f:IsShown() or InCombatLockdown() then return end
    local rows = ns.disenchantRows()
    local first = rows[1] and rows[1].state == "ok" and rows[1] or nil
    showCard(f.card, first)
    showResults(f)
    for _, b in ipairs(f.rowPool) do b:Hide() b.x:Hide() end
    for _, h in ipairs(f.headerPool) do h:Hide() end
    if f.fold then f.fold:Hide() end
    wipe(f.placed)
    -- Widths from the scroll frame itself: the inset is narrower than the
    -- window, and rows sized from the window ran into the scroll bar.
    local w = f.scroll:GetWidth()
    f.content:SetWidth(w)
    f.empty:SetWidth(w - 8)
    local y, used, headers = 0, 0, 0
    for _, g in ipairs(GROUPS) do
        local members = {}
        for _, row in ipairs(rows) do
            if row.state == g.state then members[#members + 1] = row end
        end
        if #members > 0 and g.foldable then
            local h = foldHeader(f)
            -- gold as in the group finder; the rows below stay gray
            h.label:SetText(g.title .. " (" .. #members .. ")")
            h.expand:SetShown(not f.unfolded)
            h.collapse:SetShown(f.unfolded and true or false)
            h:SetPoint("TOPLEFT", 0, -y)
            h:SetWidth(w)
            h:Show()
            f.placed[#f.placed + 1] = { widget = h, y = y, h = FOLD_H }
            y = y + FOLD_H + 2
            if not f.unfolded then members = {} end
        elseif #members > 0 then
            headers = headers + 1
            local h = header(f, headers)
            h.text:SetText(g.color:WrapTextInColorCode(g.title))
            h.line:SetColorTexture(g.color.r, g.color.g, g.color.b, 0.4)
            h:SetPoint("TOPLEFT", 0, -y)
            h:SetWidth(w)
            h:Show()
            y = y + HEADER_H + 2
        end
        if #members > 0 then
            for _, row in ipairs(members) do
                used = used + 1
                local b = f.rowPool[used] or newRow(f.content)
                f.rowPool[used] = b
                fillRow(b, row)
                b:SetPoint("TOPLEFT", 0, -y)
                b:SetWidth(w - X_SIZE - X_GAP)
                b.x:SetPoint("LEFT", b, "RIGHT", X_GAP, 0)
                b:Show()
                -- only listed items have something to forget
                b.x:SetShown(row.learned)
                f.placed[#f.placed + 1] = { widget = b, x = b.x, y = y, h = ROW_H }
                y = y + ROW_H + 2
            end
            y = y + 6
        end
    end
    f.content:SetHeight(math.max(y, 1))
    f.empty:SetShown(#rows == 0)
end

-- One rebuild per frame at most: a disenchant brings a burst of events
-- (bags, loot, cast, sets) and a rebuild reads every bag slot and macro.
local scheduled
local function requestRefresh()
    if scheduled or not (frame and frame:IsShown()) then return end
    scheduled = true
    C_Timer.After(0, function()
        scheduled = false
        refresh()
    end)
end
ns.refreshDisenchantWindow = requestRefresh

-- Enchanting's skill bar under the title, as in the crafting window
-- (Camelot Blizzard_ProfessionsCrafting): Blizzard's rank bar in its own
-- art, only narrower, fed the way the professions book feeds its bars.
local ENCHANTING = 333 -- skill line
local ATTIC = 72 -- inset top: 12 more than the template's, room for the bar
local RANK_W = 300
local RANK_H = 18 -- the bar as it shows; the frame art's shadow hangs below

local function createRankBar(f)
    if C_AddOns and not C_AddOns.IsAddOnLoaded("Blizzard_ProfessionsTemplates") then
        C_AddOns.LoadAddOn("Blizzard_ProfessionsTemplates")
    end
    if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo("ProfessionsRankBarTemplate")) then return end
    if FrameTemplate_SetAtticHeight then FrameTemplate_SetAtticHeight(f, ATTIC) end
    local bar = CreateFrame("Frame", nil, f, "ProfessionsRankBarTemplate")
    bar.overrideWidth = RANK_W
    -- The frame's caps shrink with the width (451 -> 300), so the fill's
    -- inset of 5 shrinks with them; otherwise it starts after the cap.
    bar.overrideFillAnchorLeft = 3
    bar.overrideMaskRightOffset = -7 -- and ends inside the right cap
    bar.ownerManagesEvents = true -- the window updates it
    bar:OnLoad() -- again, now with the settings above
    bar.ExpansionDropdownButton:Hide()
    -- the same readable text as the crafting window's bar, if Glam is on
    if BoGlam then BoGlam.styleText(bar.Rank.Text) end
    -- under the title's middle, halfway between the title bar and the inset
    local title = f.TitleContainer
    local below = ATTIC + select(5, title:GetPoint(1)) - title:GetHeight()
    bar:SetPoint("TOP", title, "BOTTOM", 0, -math.floor((below - RANK_H) / 2))
    -- The template sits in the BACKGROUND strata, behind the window's art;
    -- the book lifts its bars the same way.
    bar:SetFrameStrata(f:GetFrameStrata())
    bar:SetFrameLevel(f:GetFrameLevel() + 10)
    f.rank = bar
end

local enchantingInfo -- the API's last answer for Enchanting

local function updateRankBar(f)
    local bar = f.rank
    if not bar then return end
    local found
    for i = 1, 5 do
        local index = select(i, GetProfessions())
        if index then
            local name, _, rank, maxRank, _, _, skillLine, modifier = GetProfessionInfo(index)
            if skillLine == ENCHANTING then found = { rank, maxRank, modifier, name } end
        end
    end
    bar:SetShown(found ~= nil)
    if not found then return end
    -- The API's table brings Enchanting's fill art. While a crafting
    -- window is open it answers for that profession whatever line is asked
    -- (Tailoring), so keep its last answer for Enchanting;
    -- without one the bar shows Blizzard's default fill.
    local asked = C_TradeSkillUI.GetProfessionInfoBySkillLineID
        and C_TradeSkillUI.GetProfessionInfoBySkillLineID(ENCHANTING)
    if asked and asked.professionName == found[4] then enchantingInfo = asked end
    local info = CopyTable(enchantingInfo or { professionName = found[4] })
    -- the levels from the spell book: current, and known outside the
    -- crafting window too
    info.skillLevel, info.maxSkillLevel, info.skillModifier = found[1], found[2], found[3]
    bar:Update(info)
end

local function build(f)
    frame = f
    -- no buttons below the inset, so no empty bar either
    if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(f) end
    f:SetPortraitToAsset(C_Spell.GetSpellTexture(SPELL) or 132871)
    createRankBar(f)
    createCard(f)
    createFooter(f)
    createScroll(f)
    f.empty = f.content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOPLEFT", 4, -8)
    f.empty:SetJustifyH("LEFT")
    f.empty:SetText("Nothing learned yet. Disenchant an item by hand with the card above: it joins the list.")
    f:HookScript("OnShow", function()
        f.unfolded = false
        updateRankBar(f)
        refresh()
    end)
end

local window = BoCore.panel({
    name = "BoZapFrame",
    title = "Disenchant",
    template = "ButtonFrameTemplate",
    width = WIDTH,
    height = HEIGHT,
    pushable = 5,
    secure = true,
    combatText = PREFIX .. "not in combat",
    build = build,
})

-- Without Enchanting there is nothing to disenchant with; the macro isn't
-- written then either (Zap.lua).
BINDING_NAME_BOZAP_TOGGLE = "Open or close Zap"
function ns.toggleDisenchantWindow()
    if not IsPlayerSpell(SPELL) then
        print(PREFIX .. "needs Enchanting")
        return
    end
    window:toggle()
end

-- Results: the loot lines right after a disenchant.
local LOOT_WINDOW = 5 -- seconds after the cast that count as its loot

local castAt

local function addLoot(link, count)
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    gained[id] = (gained[id] or 0) + count
    for _, r in ipairs(results) do
        if r.id == id then return end
    end
    results[#results + 1] = { id = id, link = link }
end

local events = CreateFrame("Frame")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("UI_ERROR_MESSAGE")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
events:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if c == SPELL then
            castAt = GetTime()
            if casting then ns.noteSpent(casting.row) end
            casting = nil
            requestRefresh()
        end
    elseif event == "UNIT_SPELLCAST_START" then
        if c ~= SPELL then return end
        local _, _, _, start, finish = UnitCastingInfo("player")
        local row = pressedAt and GetTime() - pressedAt < 1 and pressed or nil
        casting = { row = row, start = start or GetTime() * 1000, finish = finish or GetTime() * 1000 }
        requestRefresh()
        if frame and frame:IsShown() then frame.card.pop:Restart() end
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if c == SPELL and casting then
            casting = nil
            requestRefresh()
        end
    elseif event == "CHAT_MSG_LOOT" then
        if not castAt or GetTime() - castAt > LOOT_WINDOW then return end
        local link, count = BoCore.ownLoot(a)
        if not link then return end
        addLoot(link, count)
        requestRefresh()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        requestRefresh()
    elseif event == "UI_ERROR_MESSAGE" then
        -- (errorType, message): a refusal right after a press on a row
        -- belongs to that row's item. A refusal for too low a skill has
        -- its own text and teaches nothing.
        local refusal = b == ERR_CANT_BE_DISENCHANTED or b == SPELL_FAILED_CANT_BE_DISENCHANTED
        if refusal and pressed and pressedAt and GetTime() - pressedAt < 1 then
            ns.refuseDisenchant(pressed.id)
        end
    elseif event == "SKILL_LINES_CHANGED" then
        if frame and frame:IsShown() then updateRankBar(frame) end
    end
end)
