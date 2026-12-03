-- Twirl's window (/twirl, the key binding "Open or close Twirl" or the entry
-- "Twirl: button layouts" in the Bo's stuff menu), in Rally's look (the
-- group finder's art) with Zap's flat rows:
--   - top band (the finder's role band): one card per controller (connected,
--     or with a saved profile); the selected one glows gold, one that is not
--     connected is dimmed;
--   - under it, in the finder's inset: the profile stepper (< Fishing >)
--     with "+" (new profile) and an X (delete the profile); then a row with a
--     status text, the grey "Reset controller" and the red "Add a button";
--   - the list: a header bar "Changes (3)", then one row per change: the
--     input zone, an arrow, the output zone (right-aligned), an X;
--   - the output page (the input's "gives" side) replaces the form and the
--     list: Back, then every binding under a header bar, two columns;
--   - the capture dialog covers the inset and waits for a button press. Its
--     frame enables the game's gamepad button events, so the press does not
--     reach the game's bindings (as Blizzard's key binding capture does).
--     The raw button comes from polling the controllers (ns.poll).
-- Frame, sounds, Escape and the cursor come from BoCore.panel. Every zone is
-- a button (one cursor stop each) in the same column centres on every row.
local _, ns = ...

local WIDTH, HEIGHT = 400, 560
local MARGIN = 16
local LIST_W = 336
local ROW_H, HEADER_H = 32, 28
local GLYPH_W, GLYPH_H = 30, 22
local X_SIZE = 26
-- the finder's role band, and its inset below
local BAND_BOTTOM, INSET_TOP = -127, -118
local CARD_TOP, CARD_H, CARD_GAP, CARD_MAX_W = -64, 52, 8, 118
local STEP_Y = INSET_TOP - 12 -- top of the stepper row
local ACTION_Y = STEP_Y - ROW_H - 6 -- top of the row with the buttons
local BUTTON_H = 28
local ROW_GAP = 6 -- between the two halves of the action row, as the stepper row's buttons
local STEP_W = LIST_W + 20 -- the stepper row from arrow to X; HALF_W: the action row's halves
local HALF_W = math.floor((STEP_W - ROW_GAP) / 2)
local LINE_Y = ACTION_Y - BUTTON_H - 8
local LIST_TOP, OUTPUT_TOP = LINE_Y - 8, INSET_TOP - 14
-- rows of the Changes list: input zone, output zone (with the arrow), X
local LEFT_W, RIGHT_X, RIGHT_W = 140, 144, 162
-- the output page: two columns
local COL_W, COL_X2 = 164, 172
local HOVER, HOVER_ALPHA = "Professions_Recipe_Hover", 0.5
local POLL, LIST_EVERY = 0.05, 20 -- polls between two looks at the controller list
local CAPTURE_SECONDS = 10
local GOLD, GREY = "|cffffd100", "|cff888888"

-- The client's own button pictures (the "Gamepad_*_64" atlases that
-- SetGamepadBindingStrings uses; the sim draws these, not the 32x set) for the
-- bindings it has a clear one for; every other binding gets a chip with short
-- text of the same size.
local PICTURE = {
    PAD1 = "Ltr_A", PAD2 = "Ltr_B", PAD3 = "Ltr_X", PAD4 = "Ltr_Y",
    PADDUP = "Gen_Up", PADDRIGHT = "Gen_Right", PADDDOWN = "Gen_Down", PADDLEFT = "Gen_Left",
    PADLSHOULDER = "Ltr_LShoulder", PADRSHOULDER = "Ltr_RShoulder",
    PADLTRIGGER = "Ltr_LTrigger", PADRTRIGGER = "Ltr_RTrigger",
    PADLSTICK = "Gen_LStickIn", PADRSTICK = "Gen_RStickIn",
    PADFORWARD = "Ltr_Menu", PADBACK = "Ltr_View", PADSYSTEM = "Ltr_System",
}
local CHIP = {
    PAD5 = "5", PAD6 = "6",
    PADPADDLE1 = "P1", PADPADDLE2 = "P2", PADPADDLE3 = "P3", PADPADDLE4 = "P4",
    PADSOCIAL = "Share",
    PADLSTICKUP = "LU", PADLSTICKDOWN = "LD", PADLSTICKLEFT = "LL", PADLSTICKRIGHT = "LR",
    PADRSTICKUP = "RU", PADRSTICKDOWN = "RD", PADRSTICKLEFT = "RL", PADRSTICKRIGHT = "RR",
}

-- The output page's groups, in order; a binding in none of them goes last.
local GROUPS = {
    { "D-pad", { "PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT" } },
    { "Face buttons", { "PAD1", "PAD2", "PAD3", "PAD4", "PAD5", "PAD6" } },
    { "Shoulders and triggers", { "PADLSHOULDER", "PADRSHOULDER", "PADLTRIGGER", "PADRTRIGGER" } },
    { "Sticks", { "PADLSTICK", "PADRSTICK", "PADLSTICKUP", "PADLSTICKRIGHT", "PADLSTICKDOWN", "PADLSTICKLEFT",
        "PADRSTICKUP", "PADRSTICKRIGHT", "PADRSTICKDOWN", "PADRSTICKLEFT" } },
    { "Paddles", { "PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4" } },
    { "Menu buttons", { "PADFORWARD", "PADBACK", "PADSYSTEM", "PADSOCIAL" } },
}

local frame, scroll, content, capture, keys, art
local stepper, newButton, deleteButton, addButton, resetButton
local cards = {}
local pools, placed = {}, {}
local selected                 -- key of the controller shown
local view = "main"            -- "main" or "output"
local editRaw                  -- the raw button whose output the output page sets
local message                  -- one line from the last action, until the next
local controllers = {}
local lastSignature, ticks = nil, 0

local function current()
    for _, c in ipairs(controllers) do if c.key == selected then return c end end
end

local function say(text) print("|cff88ccffTwirl|r: " .. text) end

------------------------------------------------------------------------
-- Pieces

local function newPool(create)
    local pool = { items = {}, used = 0 }
    function pool:take()
        self.used = self.used + 1
        local item = self.items[self.used] or create()
        self.items[self.used] = item
        item:ClearAllPoints()
        item:Show()
        return item
    end
    function pool:finish()
        for i = self.used + 1, #self.items do self.items[i]:Hide() end
        self.used = 0
    end
    return pool
end

-- A button picture, or a chip with short text, in one slot of one size.
local function newGlyph(parent)
    local g = CreateFrame("Frame", nil, parent)
    g:SetSize(GLYPH_W, GLYPH_H)
    g.icon = g:CreateTexture(nil, "ARTWORK")
    g.icon:SetPoint("CENTER")
    g.chip = CreateFrame("Frame", nil, g, "BackdropTemplate")
    g.chip:SetSize(GLYPH_W - 2, 18)
    g.chip:SetPoint("CENTER")
    g.chip:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    g.chip:SetBackdropColor(0.12, 0.12, 0.12, 0.9)
    g.chip:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    g.chip.text = g.chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    g.chip.text:SetPoint("CENTER")
    return g
end

local function showChip(g, text)
    g.icon:Hide()
    g.chip.text:SetText(text)
    g.chip:Show()
    g:Show()
end

local function showPicture(g, atlas, size)
    g.icon:SetAtlas(atlas)
    g.icon:SetSize(size, size)
    g.icon:Show()
    g.chip:Hide()
    g:Show()
end

local function showBinding(g, binding)
    if PICTURE[binding] then
        showPicture(g, "Gamepad_" .. PICTURE[binding] .. "_64", GLYPH_H)
    else
        showChip(g, CHIP[binding] or "?")
    end
end

-- A flat zone: optional arrow, picture or chip, text, optional check.
-- spec: text; binding (its picture) or chip (text) or atlas (a picture of
-- its own); arrow; rightAlign (picture and text at the right edge); active
-- (gold bar, gold text, check); enabled; action.
local function newCell(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)
    b.bar = b:CreateTexture(nil, "BACKGROUND") -- the profession list's gold bar of the chosen row
    b.bar:SetAtlas("Professions_Recipe_Active")
    b.bar:SetAllPoints()
    b:SetHighlightAtlas(HOVER, "BLEND") -- as the professions window's recipes
    local hl = b:GetHighlightTexture()
    if hl then hl:SetAlpha(HOVER_ALPHA) end
    b.arrow = b:CreateTexture(nil, "ARTWORK")
    b.arrow:SetAtlas("common-icon-forwardarrow")
    b.arrow:SetSize(10, 10)
    b.arrow:SetPoint("LEFT", 4, 0)
    b.arrow:SetDesaturated(true)
    b.arrow:SetVertexColor(0.65, 0.65, 0.65)
    b.glyph = newGlyph(b)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.label:SetWordWrap(false)
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetAtlas("common-icon-checkmark")
    b.check:SetSize(16, 16)
    b.check:SetPoint("RIGHT", -6, 0)
    b:SetScript("OnClick", function(self) if self.action then self.action() end end)
    return b
end

local function fillCell(b, spec)
    local x = spec.arrow and 18 or 6
    b.arrow:SetShown(spec.arrow and true or false)
    local picture = spec.binding or spec.chip or spec.atlas
    if spec.chip then showChip(b.glyph, spec.chip)
    elseif spec.binding then showBinding(b.glyph, spec.binding)
    elseif spec.atlas then showPicture(b.glyph, spec.atlas, 14)
    else b.glyph:Hide() end
    b.glyph:ClearAllPoints()
    b.label:ClearAllPoints()
    if spec.rightAlign then
        -- value column: glyph first, then the name, the pair right-aligned
        b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        b.label:SetJustifyH("RIGHT")
        b.glyph:SetPoint("RIGHT", b.label, "LEFT", -4, 0)
        b.rightFit = true
    else
        b.glyph:SetPoint("LEFT", x, 0)
        if picture then b.label:SetPoint("LEFT", b.glyph, "RIGHT", 4, 0) else b.label:SetPoint("LEFT", x + 2, 0) end
        b.label:SetPoint("RIGHT", b, "RIGHT", spec.active and -26 or -6, 0)
        b.label:SetJustifyH("LEFT")
    end
    local text = spec.text
    if spec.enabled == false then text = GREY .. text .. "|r"
    elseif spec.active then text = GOLD .. text .. "|r"
    else text = "|cffffffff" .. text .. "|r" end -- explicit: a reused label must not keep the last colour
    b.label:SetText(text)
    if spec.rightAlign then
        -- the label is as wide as its text, so the glyph sits right before it
        local room = spec.width - 6 - (picture and (GLYPH_W + 4) or 0) - x
        b.label:SetWidth(math.min(b.label:GetStringWidth() or room, room))
    end
    b.check:SetShown(spec.active and true or false)
    b.bar:SetShown(spec.active and true or false)
    b.action = spec.action
    b:SetEnabled(spec.enabled ~= false)
end

-- Blizzard's square icon button, as Zap's rows have (name: for tests only).
local function newSquare(parent, name, atlas)
    local x = CreateFrame("Button", name, parent, "SquareIconButtonTemplate")
    x:SetSize(X_SIZE, X_SIZE)
    x:SetAtlas(atlas)
    x.Icon:SetSize(14, 14)
    -- the template sets the icon a pixel left of centre; this art is centred
    x.Icon:SetPoint("CENTER")
    x:SetScript("OnMouseDown", function(self) self.Icon:SetPoint("CENTER", 1, -1) end)
    x:SetScript("OnMouseUp", function(self) self.Icon:SetPoint("CENTER") end)
    x:SetScript("OnClick", function(self) if self.action then self.action() end end)
    return x
end

-- The finder's list header bar ("Groups (17)"): a brown bar with a gold
-- edge. Drawn here: the atlas of Blizzard's bar is a nine-slice piece that
-- does not stretch on its own.
local function newHeader()
    local h = CreateFrame("Frame", nil, content, "BackdropTemplate")
    h:SetHeight(HEADER_H)
    h:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    h:SetBackdropColor(0.22, 0.14, 0.05, 0.9)
    h:SetBackdropBorderColor(0.85, 0.65, 0.15, 1)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("LEFT", 10, 0)
    return h
end

-- A line of text, with a picture in front when it has one.
local function newText()
    local t = CreateFrame("Frame", nil, content)
    t.glyph = newGlyph(t)
    t.glyph:SetPoint("LEFT", 2, 0)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    t.label:SetJustifyV("MIDDLE")
    return t
end

------------------------------------------------------------------------
-- Placing what the list shows

local function entries() return placed end

-- items, top to bottom:
--   { kind = "header", text }
--   { kind = "text", text, h, binding/chip, font }
--   { kind = "row", <cell spec>, remove = function }          one wide zone
--   { kind = "pair", left = <spec>, right = <spec>, remove }  input -> output
--   { kind = "grid", cells = { <spec>, ... } }                two columns
local function place(items)
    placed = {}
    local y = 0
    local function add(widget, x, h, w)
        widget:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
        if w then widget:SetWidth(w) end
        placed[#placed + 1] = { widget = widget, y = y, h = h }
    end
    local function addX(action)
        local x = pools.x:take()
        x.action = action
        x:SetPoint("TOPLEFT", content, "TOPLEFT", LIST_W - X_SIZE, -(y + (ROW_H - X_SIZE) / 2))
        placed[#placed + 1] = { widget = x, y = y + (ROW_H - X_SIZE) / 2, h = X_SIZE }
    end
    local function cell(spec, x, w)
        local b = pools.cell:take()
        b:SetWidth(w)
        spec.width = w
        fillCell(b, spec)
        add(b, x, ROW_H, w)
    end
    for _, item in ipairs(items) do
        if item.kind == "header" then
            local h = pools.header:take()
            h.text:SetText(item.text)
            add(h, 0, HEADER_H, LIST_W)
            y = y + HEADER_H + 4
        elseif item.kind == "text" then
            local t = pools.text:take()
            local h = item.h or 24
            t:SetHeight(h)
            t.label:SetFontObject(item.font or GameFontDisable)
            t.label:SetJustifyH("LEFT") -- the font object resets it
            t.label:SetWordWrap(true)
            t.label:ClearAllPoints()
            if item.binding or item.chip then
                if item.chip then showChip(t.glyph, item.chip) else showBinding(t.glyph, item.binding) end
                t.label:SetPoint("LEFT", t.glyph, "RIGHT", 4, 0)
                t.label:SetPoint("RIGHT", t, "RIGHT", -4, 0)
            else
                t.glyph:Hide()
                t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 4, 0)
                t.label:SetWidth(LIST_W - 8) -- a width of its own, so the text wraps
            end
            t.label:SetHeight(h)
            t.label:SetText(item.text)
            add(t, 0, h, LIST_W)
            y = y + h
        elseif item.kind == "row" then
            cell(item, 0, item.remove and (LIST_W - X_SIZE - 4) or LIST_W)
            if item.remove then addX(item.remove) end
            y = y + ROW_H
        elseif item.kind == "pair" then
            cell(item.left, 0, LEFT_W)
            item.right.arrow = true
            item.right.rightAlign = true
            cell(item.right, RIGHT_X, RIGHT_W)
            if item.remove then addX(item.remove) end
            y = y + ROW_H
        elseif item.kind == "grid" then
            for i, spec in ipairs(item.cells) do
                local column = (i - 1) % 2
                cell(spec, column == 0 and 0 or COL_X2, COL_W)
                if column == 1 or i == #item.cells then y = y + ROW_H end
            end
        end
        if item.after then y = y + item.after end
    end
    for _, pool in pairs(pools) do pool:finish() end
    content:SetHeight(math.max(1, y))
    BoCore.clipRows(scroll)
end

------------------------------------------------------------------------
-- Pages

local startCapture

local function refreshAfter(action)
    return function() action(); ns.refresh(true) end
end

local function mainItems(c)
    local items = {}
    local locked = c.foreign ~= nil
    local rows = ns.rows(c.key)
    local note = message or ns.status[c.key]
    if note then items[#items + 1] = { kind = "text", text = note, h = 34, font = GameFontHighlight } end
    items[#items + 1] = { kind = "header", text = "Changes (" .. #rows .. ")" }
    if #rows == 0 then
        items[#items + 1] = { kind = "text", text = "Nothing changed yet. Add a button to give it another binding.", h = 36 }
    end
    for _, r in ipairs(rows) do
        items[#items + 1] = {
            kind = "pair",
            left = {
                text = r.default and ns.bindingName(r.default) or ("Raw " .. r.rawIndex),
                binding = r.default, chip = (not r.default) and tostring(r.rawIndex) or nil,
                enabled = c.connected and not locked,
                action = function() startCapture({ mode = "move", raw = r.rawIndex }) end,
            },
            right = {
                text = ns.bindingName(r.target), binding = r.target, enabled = not locked,
                action = refreshAfter(function() editRaw, view = r.rawIndex, "output" end),
            },
            remove = (not locked) and refreshAfter(function() ns.setButton(c.key, r.rawIndex, "") end) or nil,
        }
    end
    return items
end

local function outputItems(c)
    local layout = ns.layout(c.key)
    local default = layout and layout.defaults[editRaw]
    local now = ns.buttonsOf(c.key)[editRaw]
    local function choose(binding)
        return function()
            ns.setButton(c.key, editRaw, binding)
            view, editRaw = "main", nil
            ns.refresh(true)
        end
    end
    local items = {
        { kind = "row", text = "Back", atlas = "common-icon-backarrow", action = refreshAfter(function() view, editRaw, message = "main", nil, nil end) },
        {
            kind = "text", h = 28, font = GameFontNormal,
            binding = default, chip = (not default) and tostring(editRaw) or nil,
            text = (default and ns.bindingName(default) or ("Raw " .. tostring(editRaw))) .. " gives:",
        },
    }
    if default then
        items[#items + 1] = {
            kind = "row", text = "Default: " .. ns.bindingName(default), binding = default,
            active = now == nil, action = choose(default), after = 4,
        }
    end
    local groupOf = {}
    for gi, g in ipairs(GROUPS) do for _, b in ipairs(g[2]) do groupOf[b] = gi end end
    local buckets = {}
    for _, b in ipairs(ns.bindings()) do
        local gi = groupOf[b] or (#GROUPS + 1)
        buckets[gi] = buckets[gi] or {}
        buckets[gi][#buckets[gi] + 1] = b
    end
    for gi = 1, #GROUPS + 1 do
        local list = buckets[gi]
        if list then
            items[#items + 1] = { kind = "header", text = GROUPS[gi] and GROUPS[gi][1] or "Other" }
            local cells = {}
            for _, b in ipairs(list) do
                cells[#cells + 1] = { text = ns.bindingName(b), binding = b, active = b == now, action = choose(b) }
            end
            items[#items + 1] = { kind = "grid", cells = cells, after = 6 }
        end
    end
    return items
end

-- What a card says under the controller's name.
local function cardNote(c)
    if not c.connected then return "not connected" end
    if c.foreign then return "read-only" end
    if c.active == nil then return "Default layout" end
    return c.active .. " · " .. c.changes .. (c.changes == 1 and " change" or " changes")
end

------------------------------------------------------------------------
-- Controller cards and the stepper

local function newCard(i)
    local b = CreateFrame("Button", "BoTwirlFrameCard" .. i, frame, "BackdropTemplate")
    b:SetID(i)
    b:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    b.glow = b:CreateTexture(nil, "BORDER") -- the gold bar of a chosen row, lit behind the name
    b.glow:SetAtlas("Professions_Recipe_Active")
    b.glow:SetPoint("TOPLEFT", 3, -3)
    b.glow:SetPoint("BOTTOMRIGHT", -3, 3)
    b:SetHighlightAtlas(HOVER, "BLEND")
    local hl = b:GetHighlightTexture()
    if hl then hl:SetAlpha(HOVER_ALPHA) end
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", 8, -10)
    b.name:SetPoint("TOPRIGHT", -8, -10)
    b.name:SetWordWrap(false)
    b.note = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.note:SetPoint("BOTTOMLEFT", 8, 9)
    b.note:SetPoint("BOTTOMRIGHT", -8, 9)
    b.note:SetWordWrap(false)
    b:SetScript("OnClick", function(self)
        if capture.active then return end
        selected, view, editRaw, message = self.key, "main", nil, nil
        ns.refresh(true)
    end)
    return b
end

local function layoutCards()
    local n = #controllers
    local w = math.min(CARD_MAX_W, math.floor((WIDTH - 2 * MARGIN + CARD_GAP - n * CARD_GAP) / math.max(n, 1)))
    local left = (WIDTH - (n * w + (n - 1) * CARD_GAP)) / 2
    for i, entry in ipairs(controllers) do
        local card = cards[i] or newCard(i)
        cards[i] = card
        card.key = entry.key
        card:ClearAllPoints()
        card:SetSize(w, CARD_H)
        card:SetPoint("TOPLEFT", frame, "TOPLEFT", left + (i - 1) * (w + CARD_GAP), CARD_TOP)
        local chosen = entry.key == selected
        card.name:SetText(entry.name)
        card.note:SetText((chosen and "|cffffffff" or GREY) .. cardNote(entry) .. "|r")
        card.glow:SetShown(chosen)
        card:SetBackdropColor(0.05, 0.05, 0.05, chosen and 0.95 or 0.8)
        if chosen then card:SetBackdropBorderColor(1, 0.82, 0, 1) else card:SetBackdropBorderColor(0.5, 0.5, 0.5, 1) end
        card:SetAlpha(entry.connected and 1 or 0.55)
        card:Show()
    end
    for i = n + 1, #cards do cards[i]:Hide() end
end

local function setCardsEnabled(enabled)
    for _, card in ipairs(cards) do card:SetEnabled(enabled) end
end

local function newStepper()
    local s = {}
    s.prev = CreateFrame("Button", "BoTwirlFramePrev", frame, "SteppersDecrementButtonTemplate")
    s.next = CreateFrame("Button", "BoTwirlFrameNext", frame, "SteppersIncrementButtonTemplate")
    s.shown = CreateFrame("Frame", nil, frame) -- the value: not a button, no cursor stop
    s.bg = s.shown:CreateTexture(nil, "BACKGROUND")
    s.bg:SetAtlas("common-dropdown-c-button")
    s.bg:SetAllPoints()
    s.text = s.shown:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    s.text:SetPoint("CENTER")
    local centre = STEP_Y - ROW_H / 2
    s.prev:SetSize(26, 26)
    s.prev:SetPoint("CENTER", frame, "TOPLEFT", MARGIN + 13, centre)
    s.next:SetSize(26, 26)
    s.shown:SetSize(STEP_W - 126, 28) -- 126: the four buttons and their gaps
    s.shown:SetPoint("LEFT", s.prev, "RIGHT", 4, 0)
    s.next:SetPoint("LEFT", s.shown, "RIGHT", 4, 0)
    newButton = newSquare(frame, "BoTwirlFrameNew", "common-button-list-plus")
    newButton:SetPoint("LEFT", s.next, "RIGHT", 8, 0)
    newButton:SetScript("OnClick", function()
        local c = current()
        if c then StaticPopup_Show("BOTWIRL_NEW_PROFILE", nil, nil, c.key) end
    end)
    deleteButton = newSquare(frame, "BoTwirlFrameDelete", "common-icon-redx")
    deleteButton:SetPoint("LEFT", newButton, "RIGHT", 6, 0)
    deleteButton:SetScript("OnClick", function()
        local c = current()
        if c and c.active then
            StaticPopup_Show("BOTWIRL_DELETE_PROFILE", c.active, nil, { key = c.key, name = c.active })
        end
    end)
    local function step(by)
        return function()
            local c = current()
            if not c then return end
            local names = ns.profiles(c.key)
            local at = 0
            for i, name in ipairs(names) do if name == c.active then at = i end end
            local to = at + by
            if to < 0 or to > #names then return end
            ns.activate(c.key, to > 0 and names[to] or nil)
            ns.refresh(true)
        end
    end
    s.prev:SetScript("OnClick", step(-1))
    s.next:SetScript("OnClick", step(1))
    return s
end

local function updateStepper(c)
    local locked = c == nil or c.foreign ~= nil
    local names = c and ns.profiles(c.key) or {}
    local at = 0
    for i, name in ipairs(names) do if c and name == c.active then at = i end end
    stepper.text:SetText(c and (c.active or "Default") or "")
    stepper.prev:SetEnabled(not locked and at > 0)
    stepper.next:SetEnabled(not locked and at < #names)
    newButton:SetEnabled(not locked)
    deleteButton:SetEnabled(not locked and c.active ~= nil)
end

-- What of the form and the list shows: the main page without a capture.
local function layoutPage()
    local main = view == "main" and not capture.active
    local parts = { stepper.prev, stepper.next, stepper.shown, newButton, deleteButton, addButton, resetButton }
    for _, part in ipairs(parts) do part:SetShown(main) end
    art.line:SetShown(view == "main")
    scroll:SetShown(not capture.active)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", MARGIN, view == "main" and LIST_TOP or OUTPUT_TOP)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -MARGIN - 24, 12)
end

-- Brings the window up to date; does nothing when nothing changed.
function ns.refresh(force)
    if not frame then return end
    -- the capture dialog covers the page; nothing changes under it
    if capture and capture.active and not force then return end
    controllers = ns.controllers()
    if not current() then
        selected = nil
        for _, c in ipairs(controllers) do
            if c.connected and c.active ~= nil then selected = c.key; break end
        end
        for _, c in ipairs(controllers) do
            if not selected and c.connected then selected = c.key end
        end
        selected = selected or (controllers[1] and controllers[1].key)
    end
    local c = current()
    if not c then view, editRaw = "main", nil end

    local parts = { tostring(selected), view, tostring(editRaw), tostring(message), tostring(c and ns.status[c.key]) }
    for _, other in ipairs(controllers) do
        parts[#parts + 1] = other.key .. (other.connected and "+" or "-") .. tostring(other.active) .. other.changes .. (other.foreign and "f" or "")
    end
    if c then
        for _, r in ipairs(ns.rows(c.key)) do parts[#parts + 1] = r.rawIndex .. "," .. tostring(r.default) .. "," .. tostring(r.target) end
        for _, name in ipairs(ns.profiles(c.key)) do parts[#parts + 1] = name end
    end
    local signature = table.concat(parts, ";")
    if signature == lastSignature and not force then return end
    lastSignature = signature

    layoutCards()
    updateStepper(c)
    local locked = c == nil or c.foreign ~= nil
    addButton:SetEnabled(c ~= nil and c.connected and not locked)
    resetButton:SetEnabled(c ~= nil and not locked and (c.active ~= nil or #ns.profiles(c.key) > 0))
    layoutPage()

    local items
    if not c then
        items = {}
    elseif view == "output" then
        items = outputItems(c)
    else
        items = mainItems(c)
    end
    place(items)
    keys:EnableKeyboard(view == "output")
end

local function goBack()
    view, editRaw, message = "main", nil, nil
    ns.refresh(true)
end

------------------------------------------------------------------------
-- Capture

local function endCapture()
    capture.active = nil
    pcall(capture.EnableGamePadButton, capture, false)
    capture:EnableKeyboard(false)
    capture:Hide()
    capture:UnregisterEvent("PLAYER_REGEN_DISABLED")
    setCardsEnabled(true)
    layoutPage()
end

local function cancelCapture(text)
    if not capture.active then return end
    endCapture()
    message = text
    ns.refresh(true)
end
ns.cancelCapture = cancelCapture

-- spec: { mode = "new" } or { mode = "move", raw = the row's raw button }
function startCapture(spec)
    if InCombatLockdown() then
        message = "Not in combat."
        ns.refresh(true)
        return
    end
    local ok, err = pcall(capture.EnableGamePadButton, capture, true)
    if not ok then
        say("could not capture a button: " .. tostring(err))
        return
    end
    message = nil
    capture.active = spec
    capture.deadline = GetTime() + CAPTURE_SECONDS
    capture.bar:SetValue(CAPTURE_SECONDS)
    capture.secs:SetText(CAPTURE_SECONDS .. " s")
    capture:EnableKeyboard(true)
    capture:RegisterEvent("PLAYER_REGEN_DISABLED")
    -- the page goes while the dialog waits: no cursor stop under it
    setCardsEnabled(false)
    layoutPage()
    capture:Show()
end

local function captureTick(pressed)
    local spec = capture.active
    local remaining = capture.deadline - GetTime()
    if remaining <= 0 then return cancelCapture("Nothing pressed: cancelled.") end
    capture.bar:SetValue(remaining)
    capture.secs:SetText(math.ceil(remaining) .. " s")
    if not (pressed and ns.target) then return end
    if spec.mode == "move" then
        if ns.target.key ~= selected then return end -- another controller: keep waiting
        endCapture()
        local _, err = ns.moveButton(selected, spec.raw, pressed)
        message = err
        view, editRaw = "main", nil
    else
        endCapture()
        selected, editRaw, view, message = ns.target.key, pressed, "output", nil
    end
    ns.refresh(true)
end

local function buildCapture()
    capture = CreateFrame("Frame", nil, frame)
    capture:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, INSET_TOP - 3)
    capture:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -5, 6)
    capture:SetFrameStrata("DIALOG")
    capture:EnableMouse(true)
    capture:Hide()
    local dim = capture:CreateTexture(nil, "BACKGROUND")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, 0.92)
    capture.title = capture:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    capture.title:SetPoint("TOPLEFT", 24, -50)
    capture.title:SetPoint("TOPRIGHT", -24, -50)
    capture.title:SetText("Press a button")
    capture.question = capture:CreateFontString(nil, "OVERLAY", "GameFontHighlightHuge")
    capture.question:SetPoint("TOP", capture.title, "BOTTOM", 0, -24)
    local file = GameFontHighlightHuge and GameFontHighlightHuge:GetFont()
    if file then capture.question:SetFont(file, 72, "") end
    capture.question:SetText("|cff999999?|r")
    capture.hint = capture:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    capture.hint:SetPoint("TOPLEFT", capture.title, "BOTTOMLEFT", 0, -130)
    capture.hint:SetPoint("TOPRIGHT", capture.title, "BOTTOMRIGHT", 0, -130)
    capture.hint:SetText("On any connected controller. Until then, its buttons do nothing in the game.")
    capture.bar = CreateFrame("StatusBar", nil, capture)
    capture.bar:SetPoint("BOTTOMLEFT", 30, 70)
    capture.bar:SetPoint("BOTTOMRIGHT", -30, 70)
    capture.bar:SetHeight(10)
    capture.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    capture.bar:SetStatusBarColor(1, 0.82, 0)
    capture.bar:SetMinMaxValues(0, CAPTURE_SECONDS)
    local barBg = capture.bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(0.2, 0.2, 0.2, 1)
    capture.foot = capture:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    capture.foot:SetPoint("BOTTOMLEFT", 30, 40)
    capture.foot:SetText("Escape or wait: cancel")
    capture.secs = capture:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    capture.secs:SetPoint("BOTTOMRIGHT", -30, 40)
    -- The game's own button event: handling it keeps the press from the
    -- bindings. The binding it names is what the default gives for the raw
    -- button polling sees.
    capture:SetScript("OnGamePadButtonDown", function(_, button) ns.noteButton(button) end)
    capture:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            cancelCapture("Cancelled.")
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
    capture:SetScript("OnEvent", function() cancelCapture("Cancelled: combat started.") end)
end

------------------------------------------------------------------------

StaticPopupDialogs["BOTWIRL_NEW_PROFILE"] = {
    text = "Name of the new profile",
    button1 = ACCEPT, button2 = CANCEL,
    hasEditBox = 1, maxLetters = 24,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
    OnAccept = function(self, key)
        local box = self.EditBox or self.editBox
        local ok, err = ns.newProfile(key, box and box:GetText())
        message = (not ok) and err or nil
        view = "main"
        ns.refresh(true)
    end,
    EditBoxOnEnterPressed = function(box)
        local popup = box:GetParent()
        local ok, err = ns.newProfile(popup.data, box:GetText())
        message = (not ok) and err or nil
        view = "main"
        ns.refresh(true)
        popup:Hide()
    end,
}

StaticPopupDialogs["BOTWIRL_DELETE_PROFILE"] = {
    text = "Delete the profile %s?",
    button1 = ACCEPT, button2 = CANCEL,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
    OnAccept = function(_, data)
        message = nil
        ns.deleteProfile(data.key, data.name)
        ns.refresh(true)
    end,
}

StaticPopupDialogs["BOTWIRL_RESET"] = {
    text = "Delete all profiles of %s and Twirl's config for it?",
    button1 = ACCEPT, button2 = CANCEL,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
    OnAccept = function(_, key)
        message = nil
        ns.reset(key)
        ns.refresh(true)
    end,
}

local function tick()
    ticks = ticks + 1
    local pressed = ns.poll()
    if capture.active then captureTick(pressed) end
    if ticks % LIST_EVERY == 0 then ns.refresh(false) end
end

-- Blizzard's finder art on the window itself, so the window's border stays
-- on top (as Rally does): the role band, an inset with the finder's
-- background, and its scroll line above the list.
local function buildArt(f)
    local band = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    band:SetAtlas("groupfinder-roles-background")
    band:SetPoint("TOPLEFT", 2, -25)
    band:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, BAND_BOTTOM)
    local insetBg = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    insetBg:SetAtlas("groupfinder-background")
    insetBg:SetPoint("TOPLEFT", 6, INSET_TOP - 3)
    insetBg:SetPoint("BOTTOMRIGHT", -5, 6)
    local insetBorder = f:CreateTexture(nil, "BORDER")
    insetBorder:SetAtlas("common-insideframe")
    insetBorder:SetPoint("TOPLEFT", 4, INSET_TOP - 1)
    insetBorder:SetPoint("BOTTOMRIGHT", -4, 3)
    local line = f:CreateTexture(nil, "OVERLAY")
    line:SetAtlas("groupfinder-ScrollLine", true)
    line:SetPoint("LEFT", f, "TOPLEFT", 7, LINE_Y)
    line:SetPoint("RIGHT", f, "TOPRIGHT", -7, LINE_Y)
    return { band = band, bg = insetBg, border = insetBorder, line = line }
end

local function panelButton(name, template, text, width, point)
    local b = CreateFrame("Button", name, frame, template)
    b:SetSize(width, BUTTON_H)
    b:SetPoint(unpack(point))
    b:SetText(text)
    return b
end

local function build(f)
    frame = f
    art = buildArt(f)
    -- the client's controller picture (an Xbox gamepad, in the radial menu's art); the wrench where it is missing
    local container = f.PortraitContainer
    local portrait = type(container) == "table" and container.portrait
    if not (portrait and pcall(portrait.SetAtlas, portrait, "gamepad-radial-icon-controllermap-up")) then
        if f.SetPortraitToAsset then f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Wrench_01") end
    end

    stepper = newStepper()
    -- the two halves of the stepper row's width, with its gap
    resetButton = panelButton("BoTwirlFrameReset", "UIPanelButtonGrayTemplate", "Reset controller", HALF_W,
        { "TOPLEFT", f, "TOPLEFT", MARGIN, ACTION_Y })
    addButton = panelButton("BoTwirlFrameAdd", "UIPanelButtonTemplate", "Add a button", HALF_W,
        { "LEFT", resetButton, "RIGHT", ROW_GAP, 0 })
    addButton:SetScript("OnClick", function() startCapture({ mode = "new" }) end)
    resetButton:SetScript("OnClick", function()
        local c = current()
        if c then StaticPopup_Show("BOTWIRL_RESET", c.name, nil, c.key) end
    end)

    scroll, content = BoCore.scrollList(f, { entries = entries })
    content:SetWidth(LIST_W)
    pools.header = newPool(newHeader)
    pools.text = newPool(newText)
    pools.cell = newPool(function() return newCell(content) end)
    pools.x = newPool(function() return newSquare(content, nil, "common-icon-redx") end)

    -- Escape leaves the output page without closing the window
    keys = CreateFrame("Frame", nil, f)
    keys:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and view == "output" then
            self:SetPropagateKeyboardInput(false)
            goBack()
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
    buildCapture()

    f:HookScript("OnShow", function(self)
        if self.ticker then self.ticker:Cancel() end
        view, editRaw, message = "main", nil, nil
        ns.refresh(true)
        self.ticker = C_Timer.NewTicker(POLL, function()
            local ok, err = pcall(tick)
            if not ok then
                self.ticker:Cancel()
                self.ticker = nil
                print("|cff88ccffTwirl|r: stopped watching the controllers: " .. tostring(err))
            end
        end)
    end)
    f:HookScript("OnHide", function(self)
        if self.ticker then self.ticker:Cancel(); self.ticker = nil end
        if capture.active then endCapture() end
    end)
end

ns.window = BoCore.panel({ name = "BoTwirlFrame", title = "Twirl", template = "PortraitFrameTemplate",
    width = WIDTH, height = HEIGHT, build = build })

BINDING_NAME_BOTWIRL_TOGGLE = "Open or close Twirl"

BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, {
    text = "Twirl: button layouts", func = function() ns.window:toggle() end,
    icon = "Interface\\Icons\\INV_Misc_Wrench_01",
})
