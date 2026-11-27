-- The disenchant window (/qmde, the macro "0P Disenchant", or the minimap
-- button's right-click menu). Built for the controller, with Rally's window
-- rules:
--   - A UI panel like Blizzard's own: placed beside other open windows,
--     closed by Escape, with the character window's sounds.
--   - The card on top glows like a proc: the one button pressed
--     over and over. With nothing ready it casts Disenchant without a
--     target, to pick a new item by hand.
--   - Below, the rest in groups: Next (the listed ones after the card),
--     Available (other weapons and armour from Uncommon up in the bags,
--     so the bags need not be opened at all), Kept (equipment set, /equip line, worn: the
--     first press only arms the row, the second disenchants) and Not in
--     bags. Every listed row has its own X button on the right to forget
--     it; one column for rows, one for the X buttons, so the d-pad steps
--     straight between them.
--   - A footer shows what the latest disenchant gave, as item tiles.
-- Each disenchant button is a secure button that casts onto its bag slot
-- (Disenchant.lua), so ConsolePort's click counts as a key press. Secure
-- buttons can't change in combat: the window closes when combat starts and
-- won't open during it.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local SPELL = 13262
-- as high as the professions window (Camelot ProfessionsFrame, 594)
local WIDTH, HEIGHT = 400, 594
local PAD = 14 -- inside the inset
local CARD_ICON = 52
local CARD_H = CARD_ICON + 12
-- The list hangs from the inset by numbers: secure buttons may only hang
-- from frames, and an anchor chain that ends at a text fails ("Cannot
-- anchor protected frames to regions", BugSack 27 Nov).
local LIST_TOP = PAD + CARD_H + 12
-- The footer with the results since login, docked at the inset's bottom,
-- so the list above never moves when a result comes in.
local TILE = 40
local FOOT_H = TILE + 24
local TILE_GAP, RUN_GAP = 8, 25 -- between runs: RUN_GAP, the divider centred in it
local ROW_H, HEADER_H, ICON = 36, 24, 30
local X_SIZE, X_GAP = 28, 10
local ARM_TIME = 4 -- seconds a red row stays armed

local frame
-- Results since login in runs, newest first: a run sums the disenchants
-- in a row; another spell while the window is closed, or combat, closes
-- it.
local runs = {} -- { { {id, link, count}, ... }, ... }
local runOpen = false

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

local function nameText(row)
    local name = row.name or ("item " .. row.id)
    if row.state == "absent" then return GRAY_FONT_COLOR:WrapTextInColorCode(name) end
    local color = quality(row.id)
    return color and color:WrapTextInColorCode(name) or name
end

local function tooltip(b)
    local row = b.row
    if not row then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    if row.bag then GameTooltip:SetBagItem(row.bag, row.slot) else GameTooltip:SetItemByID(row.id) end
    GameTooltip:Show()
end

-- Disenchant without a target: the game asks for the item.
local function armByHand(b)
    b:SetAttribute("type1", "spell")
    b:SetAttribute("spell1", SPELL)
    b:SetAttribute("target-bag", nil)
    b:SetAttribute("target-slot", nil)
end

local refresh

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
    c:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    c.icon = itemIcon(c, CARD_ICON)
    c.icon:SetPoint("LEFT", 8, 0)
    c.count = c:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    c.count:SetPoint("BOTTOMRIGHT", c.icon, "BOTTOMRIGHT", -2, 2)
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
    c:SetScript("OnEnter", tooltip)
    c:SetScript("OnLeave", GameTooltip_Hide)
    f.card = c
end

local function showCard(c, row)
    c.row = row
    if row then
        ns.armDisenchant(c, row)
        showItem(c.icon, row.id, false)
        c.count:SetText(row.count > 1 and tostring(row.count) or "")
        c.label:SetText("PRESS TO DISENCHANT")
        c.name:SetText(nameText(row))
    else
        armByHand(c)
        c.icon:SetTexture(C_Spell.GetSpellTexture(SPELL))
        c.icon:SetDesaturated(false)
        c.icon.border:Hide()
        c.count:SetText("")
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
    local scroll = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", PAD, -LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -PAD - 24, PAD + FOOT_H + 10)
    if scroll.ScrollBar then
        scroll.ScrollBar:ClearAllPoints()
        scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, 0)
        scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 0)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1) -- the scroll frame's width, set on refresh
    scroll:SetScrollChild(content)
    f.scroll, f.content = scroll, content
    f.rowPool, f.headerPool, f.placed = {}, {}, {}
    -- As in Rally: rows scrolled out above hide once their middle is gone,
    -- so ConsolePort's cursor doesn't pick a sliver of one.
    scroll:HookScript("OnVerticalScroll", function(self)
        if InCombatLockdown() then return end
        local top = self:GetVerticalScroll()
        for _, p in ipairs(f.placed) do
            p.widget:SetShown(p.y + p.h / 2 >= top)
            if p.x then p.x:SetShown(p.widget:IsShown() and p.widget.row.learned) end
        end
    end)
end

local function newRow(content)
    local b = ns.newDisenchantButton(nil, content)
    b:SetHeight(ROW_H)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.tint = b:CreateTexture(nil, "BACKGROUND")
    b.tint:SetAllPoints()
    b.icon = itemIcon(b, ICON)
    b.icon:SetPoint("LEFT", 3, 0)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -1, 1)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 10, 0)
    b.name:SetPoint("RIGHT", -6, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b:SetScript("OnEnter", tooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:HookScript("PostClick", postClick)
    -- The X: an ordinary button, one column right of every row.
    local x = CreateFrame("Button", nil, content)
    x:SetSize(X_SIZE, X_SIZE)
    x:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    x:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Down")
    x:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
    x:SetScript("OnClick", function()
        if b.row and not InCombatLockdown() then ns.forgetDisenchant(b.row.id) end
    end)
    x:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Forget this item", 1, 1, 1)
        GameTooltip:AddLine("It comes back when you disenchant it by hand.", nil, nil, nil, true)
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
    { state = "kept", title = "Kept: in a set, a macro or worn", color = RED_FONT_COLOR },
    { state = "absent", title = "Not in bags", color = GRAY_FONT_COLOR },
}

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
    t.count = t:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    t.count:SetPoint("BOTTOMRIGHT", -2, 2)
    t:SetScript("OnEnter", function(self)
        if not self.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if type(self.item) == "string" then GameTooltip:SetHyperlink(self.item) else GameTooltip:SetItemByID(self.item) end
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", GameTooltip_Hide)
    return t
end

local function createFooter(f)
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f.Inset, "BOTTOMLEFT", PAD, PAD)
    foot:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -PAD, PAD)
    foot:SetHeight(FOOT_H)
    local line = foot:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 0, 4)
    line:SetPoint("TOPRIGHT", 0, 4)
    line:SetColorTexture(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, 0.4)
    foot.title = foot:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    foot.title:SetPoint("TOPLEFT", 2, -2)
    foot.title:SetText("Since login")
    foot.none = foot:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    foot.none:SetPoint("BOTTOMLEFT", 2, 14)
    foot.none:SetText("What disenchanting gives shows here.")
    foot.tiles, foot.dividers = {}, {}
    f.foot = foot
end

local function divider(foot, i)
    local d = foot.dividers[i]
    if not d then
        d = foot:CreateTexture(nil, "ARTWORK")
        d:SetSize(1, TILE)
        d:SetColorTexture(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, 0.6)
        foot.dividers[i] = d
    end
    return d
end

-- Newest run left; older runs follow behind a divider while they fit.
local function showRuns(f)
    local foot = f.foot
    for _, t in ipairs(foot.tiles) do t:Hide() end
    for _, d in ipairs(foot.dividers) do d:Hide() end
    foot.none:SetShown(#runs == 0 or #runs[1] == 0)
    local width = foot:GetWidth()
    local x, used, dividers = 0, 0, 0
    for r, run in ipairs(runs) do
        if r > 1 and #run > 0 then
            if x + RUN_GAP + TILE > width then break end
            dividers = dividers + 1
            local d = divider(foot, dividers)
            -- x already holds a TILE_GAP; the 1-pixel line goes in the middle
            d:SetPoint("BOTTOMLEFT", x - TILE_GAP + (RUN_GAP - 1) / 2, 0)
            d:Show()
            x = x + RUN_GAP - TILE_GAP
        end
        for _, g in ipairs(run) do
            if x + TILE > width then break end
            used = used + 1
            local t = foot.tiles[used] or newTile(foot)
            foot.tiles[used] = t
            t:SetPoint("BOTTOMLEFT", x, 0)
            t.item = g.link
            showItem(t.icon, g.link, false)
            t.count:SetText(g.count > 1 and tostring(g.count) or "")
            t:Show()
            x = x + TILE + TILE_GAP
        end
    end
end

function refresh()
    local f = frame
    if not f or not f:IsShown() or InCombatLockdown() then return end
    local rows = ns.disenchantRows()
    local first = rows[1] and rows[1].state == "ok" and rows[1] or nil
    showCard(f.card, first)
    showRuns(f)
    for _, b in ipairs(f.rowPool) do b:Hide() b.x:Hide() end
    for _, h in ipairs(f.headerPool) do h:Hide() end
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
        if #members > 0 then
            headers = headers + 1
            local h = header(f, headers)
            h.text:SetText(g.color:WrapTextInColorCode(g.title))
            h.line:SetColorTexture(g.color.r, g.color.g, g.color.b, 0.4)
            h:SetPoint("TOPLEFT", 0, -y)
            h:SetWidth(w)
            h:Show()
            y = y + HEADER_H + 2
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
ns.refreshDisenchantWindow = refresh

local function create()
    local f = CreateFrame("Frame", "BoQuDisenchantFrame", UIParent, "ButtonFrameTemplate")
    frame = f
    f:SetSize(WIDTH, HEIGHT)
    f:EnableMouse(true)
    -- A UI panel as in Rally: the panel manager places it beside other
    -- windows and closes it on Escape; Blizzard's UIPanelWindows table
    -- stays untouched (writing to it would taint it).
    f:SetAttribute("UIPanelLayout-defined", true)
    f:SetAttribute("UIPanelLayout-area", "left")
    f:SetAttribute("UIPanelLayout-pushable", 5)
    f:SetTitle("Disenchant")
    -- no buttons below the inset, so no empty bar either
    if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(f) end
    f:SetPortraitToAsset(C_Spell.GetSpellTexture(SPELL) or 132871)
    createCard(f)
    createFooter(f)
    createScroll(f)
    f.empty = f.content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOPLEFT", 4, -8)
    f.empty:SetJustifyH("LEFT")
    f.empty:SetText("Nothing learned yet. Disenchant an item by hand with the card above: it joins the list.")
    f:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        refresh()
    end)
    f:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    if ConsolePort and ConsolePort.AddInterfaceCursorFrame then
        ConsolePort:AddInterfaceCursorFrame(f)
    end
end

function ns.toggleDisenchantWindow()
    if InCombatLockdown() then
        print(PREFIX .. "the disenchant window opens after combat")
        return
    end
    if not frame then create() frame:Hide() end
    if frame:IsShown() then HideUIPanel(frame) else ShowUIPanel(frame) end
end

-- Results: the loot lines right after a disenchant.
local function lootPattern(fmt)
    local p = fmt:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
    p = p:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
    -- The game's strings end with or without a full stop (Forever's
    -- LOOT_ITEM_SELF_MULTIPLE has none); accept either.
    p = p:gsub("%%%.$", "")
    return "^" .. p .. "%.?$"
end
local LOOT_MULTI = lootPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local LOOT_ONE = lootPattern(LOOT_ITEM_SELF or "You receive loot: %s.")
local LOOT_WINDOW = 5 -- seconds after the cast that count as its loot

local castAt

local function addLoot(link, count)
    local run = runs[1]
    local id = tonumber(link:match("item:(%d+)"))
    for _, g in ipairs(run) do
        if g.id == id then g.count = g.count + count return end
    end
    run[#run + 1] = { id = id, link = link, count = count }
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:SetScript("OnEvent", function(_, event, a, _, c)
    if event == "PLAYER_REGEN_DISABLED" then
        -- Combat locks secure buttons: close before the lock sets in.
        runOpen = false
        if frame and frame:IsShown() then HideUIPanel(frame) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if c == SPELL then
            castAt = GetTime()
            if not runOpen then table.insert(runs, 1, {}) end
            runOpen = true
        elseif not (frame and frame:IsShown()) then
            -- With the window open, crafting in between keeps the run going.
            runOpen = false
        end
    elseif event == "CHAT_MSG_LOOT" then
        if not castAt or GetTime() - castAt > LOOT_WINDOW or not runs[1] then return end
        local link, count = a:match(LOOT_MULTI)
        if not link then link, count = a:match(LOOT_ONE), 1 end
        if not link then return end
        addLoot(link, tonumber(count) or 1)
        refresh()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        refresh()
    end
end)

BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, { text = "Disenchant", func = ns.toggleDisenchantWindow })
