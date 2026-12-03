-- Twirl's window (/twirl, the key binding "Open or close Twirl" or the entry
-- "Twirl: controller mappings" in the Bo's stuff menu), in Rally's look (the
-- group finder's art) with Zap's flat rows. A mode is global (every
-- controller is in the same one); the window shows one controller's mappings
-- in it:
--   - top band (the finder's role band): the selected controller's picture
--     (Twirl's own drawings, by vendor and product) and, as text on the
--     band, its name and whether it is connected;
--   - under it, in the finder's inset: the mode's stepper (it lists only
--     modes), a gear button with the menu "Rename...", "Delete..." (off on
--     Default), and the controller's stepper (not there while only one is
--     known); then a row with the red "New mode" and "Add mapping";
--   - the list: one row per mapping: the input (a plain label), an arrow,
--     the output zone (right-aligned), an X; under the list the small red
--     "Reset controller";
--   - the output page (the input's "gives" side) replaces the form and the
--     list: a red "Back" button, then every binding under a header bar, two
--     columns;
--   - the capture dialog covers the inset and waits for a button press. Its
--     frame enables the game's gamepad button events, so the press does not
--     reach the game's bindings (as Blizzard's key binding capture does).
--     The raw button comes from polling the controllers (ns.poll).
-- Frame, sounds, Escape and the cursor come from BoCore.panel. Every zone
-- that does something is a button (one cursor stop each) in the same column
-- centres on every row; a mapping's input is a plain label.
local _, ns = ...

local WIDTH, HEIGHT = 400, 560
local MARGIN = 16
local LIST_W = 336
local ROW_H, HEADER_H = 32, 28
local GLYPH_W, GLYPH_H = 30, 22
local X_SIZE = 26
-- the finder's role band, and its inset below
local BAND_BOTTOM, INSET_TOP = -127, -118
local PIC_X, PIC_SIZE = 96, 64 -- the controller's picture in the band, right of the portrait ring
local CARD_LEFT, CARD_TOP, CARD_H = PIC_X + PIC_SIZE + 6, -52, 52 -- the text right of the picture
local STEP_Y = INSET_TOP - 12 -- top of the stepper row
local BUTTON_H = 28
local ROW_GAP = 6 -- between the two halves of a row
local STEP_W = LIST_W + 20 -- a row from edge to edge
local HALF_W = math.floor((STEP_W - ROW_GAP) / 2) -- its halves
local GEAR = 28 -- the mode menu's button, between the two steppers
local STEPPER_W = math.floor((STEP_W - GEAR - 2 * ROW_GAP) / 2) -- the mode's and the controller's
local ACTION_Y = STEP_Y - ROW_H - 6 -- top of the row "New mode" / "Add mapping"
local LINE_Y = ACTION_Y - BUTTON_H - 8
local BACK_Y, BACK_W, BACK_H = INSET_TOP - 10, 70, 24 -- the output page's Back button
local LIST_TOP, OUTPUT_TOP = LINE_Y - 8, BACK_Y - BACK_H - 6
local RESET_W, RESET_H, RESET_Y = 130, 24, 22 -- the small button under the list, right-aligned, clear of the inset's border
local LIST_BOTTOM = RESET_Y + RESET_H + 8
-- rows of the Mappings list: input zone, output zone (with the arrow), X
local LEFT_W, RIGHT_X, RIGHT_W = 140, 144, 162
-- the output page: two columns
local COL_W, COL_X2 = 164, 172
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

local frame, scroll, content, capture, art, picture, gearButton, backButton
local modeStepper, controllerStepper, newModeButton, addButton, resetButton
local card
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

local say = ns.say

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
-- spec: text; binding (its picture) or atlas (a picture of
-- its own); arrow; rightAlign (picture and text at the right edge); active
-- (gold bar, gold text, check); enabled; action.
local function newCell(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)
    b.bar = BoCore.listHighlight(b, true)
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
    local picture = spec.binding or spec.atlas
    if spec.binding then showBinding(b.glyph, spec.binding)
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

-- The X of a changed row: it runs the action its row sets.
local function newX()
    local x = BoCore.squareButton(content, "common-icon-redx", X_SIZE)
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
    t.glyph:SetPoint("LEFT", 6, 0)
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
    -- a line of text, with a picture in front when it has one, at x, y
    local function placeText(item, x, w)
        local t = pools.text:take()
        local h = item.h or 24
        t:SetHeight(h)
        t.label:SetFontObject(item.font or GameFontDisable)
        t.label:SetJustifyH("LEFT") -- the font object resets it
        t.label:SetWordWrap(not item.nowrap)
        t.label:ClearAllPoints()
        if item.binding or item.chip then
            if item.chip then showChip(t.glyph, item.chip) else showBinding(t.glyph, item.binding) end
            t.label:SetPoint("LEFT", t.glyph, "RIGHT", 4, 0)
            t.label:SetPoint("RIGHT", t, "RIGHT", -4, 0)
        else
            t.glyph:Hide()
            t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 4, 0)
            t.label:SetWidth(w - 8) -- a width of its own, so the text wraps
        end
        t.label:SetHeight(h)
        -- explicit colour: a reused label must not keep the last one
        t.label:SetText(item.color and (item.color .. item.text .. "|r") or item.text)
        add(t, x, h, w)
    end
    for _, item in ipairs(items) do
        if item.kind == "header" then
            local h = pools.header:take()
            h.text:SetText(item.text)
            add(h, 0, HEADER_H, LIST_W)
            y = y + HEADER_H + 4
        elseif item.kind == "text" then
            placeText(item, 0, LIST_W)
            y = y + (item.h or 24)
        elseif item.kind == "row" then
            cell(item, 0, item.remove and (LIST_W - X_SIZE - 4) or LIST_W)
            if item.remove then addX(item.remove) end
            y = y + ROW_H
        elseif item.kind == "pair" then
            local left = item.left
            placeText({ text = left.text, binding = left.binding, chip = left.chip, h = ROW_H, nowrap = true,
                font = GameFontHighlight, color = left.enabled == false and GREY or "|cffffffff" }, 0, LEFT_W)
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
    if #rows == 0 then
        items[#items + 1] = { kind = "text", text = "No mappings yet. Every button works as usual.", h = 36 }
    end
    for _, r in ipairs(rows) do
        items[#items + 1] = {
            kind = "pair",
            left = {
                text = r.default and ns.bindingName(r.default) or ("Button " .. r.rawIndex .. " (raw)"),
                binding = r.default, chip = (not r.default) and tostring(r.rawIndex) or nil,
                enabled = c.connected and not locked,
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
        {
            kind = "text", h = 28, font = GameFontNormal,
            binding = default, chip = (not default) and tostring(editRaw) or nil,
            text = (default and ns.bindingName(default) or ("Button " .. tostring(editRaw) .. " (raw)")) .. " acts as",
        },
    }
    if default then
        items[#items + 1] = {
            kind = "row", text = ns.bindingName(default) .. " (default)", binding = default,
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

-- What the card says under the controller's name.
local function cardNote(c)
    local state = c.connected and "Connected" or "Not connected"
    if c.foreign then return state .. " · Set by another addon: read-only" end
    return state
end

-- A controller's name in the stepper: "(not connected)" in grey where it applies.
local function controllerText(c)
    if c.connected then return c.name end
    return GREY .. c.name .. " (not connected)|r"
end

------------------------------------------------------------------------
-- The controller card and the steppers

-- The band's one card: the selected controller's live state, as text on the
-- band's art (nothing here is clickable, so no frame or fill), centred in the
-- band's free space right of the portrait ring.
local function newCard()
    local b = CreateFrame("Frame", "BoTwirlFrameCard", frame)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    b.name:SetPoint("TOPLEFT", 0, -4)
    b.name:SetPoint("TOPRIGHT", 0, -4)
    b.name:SetWordWrap(false)
    b.note = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.note:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -6)
    b.note:SetPoint("TOPRIGHT", b.name, "BOTTOMRIGHT", 0, -6)
    b.note:SetWordWrap(false)
    b:SetSize(WIDTH - CARD_LEFT - MARGIN, CARD_H)
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", CARD_LEFT, CARD_TOP)
    return b
end

local function layoutCard()
    local c = current()
    if not picture then
        picture = frame:CreateTexture(nil, "ARTWORK")
        picture:SetSize(PIC_SIZE, PIC_SIZE)
        picture:SetPoint("TOPLEFT", frame, "TOPLEFT", PIC_X, CARD_TOP - (CARD_H - PIC_SIZE) / 2)
    end
    card = card or newCard()
    card.name:SetText(c and c.name or "No controller")
    card.note:SetText(c and cardNote(c) or "Connect a controller")
    card:SetAlpha(c and c.connected and 1 or 0.55)
    picture:SetTexture(ns.picture(c and c.vendorID, c and c.productID))
    picture:SetAlpha(c and c.connected and 1 or 0.55)
end

-- Blizzard's own steppers, as Rally's: the mode and the controller are
-- Twirl's own choice, which no Blizzard code reads.
local function newSteppers()
    modeStepper = BoCore.stepper(frame, STEPPER_W, ROW_H, "Mode",
        function()
            local items = { { text = "Default", value = "Default" } }
            for _, name in ipairs(ns.modes()) do items[#items + 1] = { text = name, value = name } end
            return items
        end,
        function(name) return name == (ns.activeMode() or "Default") end,
        function(name)
            ns.activate(name ~= "Default" and name or nil)
            ns.refresh(true)
        end)
    modeStepper:SetPoint("TOPLEFT", frame, "TOPLEFT", MARGIN, STEP_Y)
    controllerStepper = BoCore.stepper(frame, STEPPER_W, ROW_H, "Controller",
        function()
            local items = {}
            for _, c in ipairs(controllers) do items[#items + 1] = { text = controllerText(c), value = c.key } end
            return items
        end,
        function(key) return key == selected end,
        function(key)
            selected, view, editRaw, message = key, "main", nil, nil
            ns.refresh(true)
        end)
    gearButton = BoCore.squareButton(frame, "questlog-icon-setting", GEAR, "BoTwirlFrameModes")
    gearButton:SetPoint("LEFT", modeStepper, "RIGHT", ROW_GAP, 0)
    gearButton:SetScript("OnClick", function()
        MenuUtil.CreateContextMenu(gearButton, function(_, root)
            local mode = ns.activeMode()
            root:CreateButton("Rename…", function() StaticPopup_Show("BOTWIRL_RENAME_MODE", nil, nil, mode) end)
            root:CreateButton("Delete…", function() StaticPopup_Show("BOTWIRL_DELETE_MODE", mode, nil, mode) end)
        end)
    end)
    gearButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Modes", 1, 1, 1)
        GameTooltip:Show()
    end)
    gearButton:SetScript("OnLeave", GameTooltip_Hide)
    controllerStepper:SetPoint("LEFT", gearButton, "RIGHT", ROW_GAP, 0)
    -- the list says "(not connected)"; the closed dropdown has room for the name, grey, only
    controllerStepper.Dropdown:SetSelectionTranslator(function(selection)
        for _, c in ipairs(controllers) do
            if c.key == selection.data then return c.connected and c.name or (GREY .. c.name .. "|r") end
        end
        return ""
    end)
end

local function updateSteppers(c)
    local several = #controllers > 1
    BoCore.stepperWidth(modeStepper, several and STEPPER_W or (STEP_W - GEAR - ROW_GAP)) -- alone, the mode takes the row
    BoCore.updateStepper(modeStepper, true)
    gearButton:SetEnabled(ns.activeMode() ~= nil) -- Default has no name and nothing to delete
    modeStepper.Dropdown:SetDefaultText(ns.activeMode() or "Default")
    BoCore.updateStepper(controllerStepper, several)
    controllerStepper.Dropdown:SetDefaultText(c and c.name or "")
end

-- What of the form and the list shows: the main page without a capture.
local function layoutPage()
    local main = view == "main" and not capture.active
    local parts = { modeStepper, gearButton, newModeButton, addButton, resetButton }
    for _, part in ipairs(parts) do part:SetShown(main) end
    controllerStepper:SetShown(main and #controllers > 1)
    art.line:SetShown(view == "main")
    backButton:SetShown(view == "output" and not capture.active)
    scroll:SetShown(not capture.active)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", MARGIN, view == "main" and LIST_TOP or OUTPUT_TOP)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -MARGIN - 24, view == "main" and LIST_BOTTOM or 12)
end

-- Brings the window up to date; does nothing when nothing changed.
function ns.refresh(force)
    if not frame then return end
    -- the capture dialog covers the page; nothing changes under it
    if capture and capture.active and not force then return end
    controllers = ns.controllers()
    if not current() then
        -- another controller: the output page was for the old one
        view, editRaw = "main", nil
        selected = nil
        -- the controller pressed last, else the first connected one
        for _, c in ipairs(controllers) do
            if ns.target and c.key == ns.target.key then selected = c.key end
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
        parts[#parts + 1] = other.key .. (other.connected and "+" or "-") .. other.changes .. (other.foreign and "f" or "")
    end
    if c then
        for _, r in ipairs(ns.rows(c.key)) do parts[#parts + 1] = r.rawIndex .. "," .. tostring(r.default) .. "," .. tostring(r.target) end
    end
    parts[#parts + 1] = tostring(ns.activeMode()) .. "|" .. table.concat(ns.modes(), ",")
    local signature = table.concat(parts, ";")
    if signature == lastSignature and not force then return end
    lastSignature = signature

    layoutCard()
    updateSteppers(c)
    local locked = c == nil or c.foreign ~= nil
    addButton:SetEnabled(c ~= nil and c.connected and not locked)
    resetButton:SetEnabled(c ~= nil and not locked and ns.hasChanges(c.key))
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
end

------------------------------------------------------------------------
-- Capture

local function endCapture()
    capture.active = nil
    pcall(capture.EnableGamePadButton, capture, false)
    capture:EnableKeyboard(false)
    capture:Hide()
    capture:UnregisterEvent("PLAYER_REGEN_DISABLED")
    layoutPage()
end

local function cancelCapture(text)
    if not capture.active then return end
    endCapture()
    message = text
    ns.refresh(true)
end

-- Waits for a button press on any connected controller; it becomes the raw
-- button of a new row.
function startCapture()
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
    -- the press that opened the capture (a cursor click fires on button-down)
    -- may still be in the last poll: look once before listening
    ns.poll()
    capture.active = true
    capture.deadline = GetTime() + CAPTURE_SECONDS
    capture.bar:SetValue(CAPTURE_SECONDS)
    capture.secs:SetText(CAPTURE_SECONDS .. " s")
    capture:EnableKeyboard(true)
    capture:RegisterEvent("PLAYER_REGEN_DISABLED")
    layoutPage()
    capture:Show()
end

local function captureTick(pressed)
    local remaining = capture.deadline - GetTime()
    if remaining <= 0 then return cancelCapture("Nothing pressed: cancelled.") end
    capture.bar:SetValue(remaining)
    capture.secs:SetText(math.ceil(remaining) .. " s")
    if not (pressed and ns.target) then return end
    endCapture()
    selected, editRaw, view, message = ns.target.key, pressed, "output", nil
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
    capture.hint:SetText("Any connected controller. Until you press, controller buttons do nothing in the game.")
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
    capture.foot:SetText("Escape: cancel")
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

-- Makes the mode a popup asked for; "Add mapping" on Default goes on to the capture.
local function acceptMode(text, data)
    -- the name asked for on the way to a capture may be a mode that exists: use it
    local ok, err
    if data and data.thenCapture then ok, err = ns.useMode(text) else ok, err = ns.newMode(text) end
    message = (not ok) and err or nil
    view = "main"
    if ok and data and data.thenCapture then startCapture() else ns.refresh(true) end
end

StaticPopupDialogs["BOTWIRL_NEW_MODE"] = {
    text = "%s",
    button1 = ACCEPT, button2 = CANCEL,
    hasEditBox = 1, maxLetters = 24,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
    OnAccept = function(self, data)
        local box = self.EditBox or self.editBox
        acceptMode(box and box:GetText(), data)
    end,
    EditBoxOnEnterPressed = function(box)
        local popup = box:GetParent()
        acceptMode(box:GetText(), popup.data)
        popup:Hide()
    end,
}

-- Renames the mode a popup was opened for.
local function acceptRename(text, mode)
    local ok, err = ns.renameMode(mode, text)
    message = (not ok) and err or nil
    ns.refresh(true)
end

StaticPopupDialogs["BOTWIRL_RENAME_MODE"] = {
    text = "New name of the mode",
    button1 = ACCEPT, button2 = CANCEL,
    hasEditBox = 1, maxLetters = 24,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
    OnShow = function(self, mode)
        local box = self.EditBox or self.editBox
        if box and mode then box:SetText(mode); box:HighlightText() end
    end,
    OnAccept = function(self, mode)
        local box = self.EditBox or self.editBox
        acceptRename(box and box:GetText(), mode)
    end,
    EditBoxOnEnterPressed = function(box)
        local popup = box:GetParent()
        acceptRename(box:GetText(), popup.data)
        popup:Hide()
    end,
}

StaticPopupDialogs["BOTWIRL_DELETE_MODE"] = {
    text = "Delete the mode %s and its mappings on every controller?",
    button1 = ACCEPT, button2 = CANCEL,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
    OnAccept = function(_, mode)
        message = nil
        ns.deleteMode(mode)
        ns.refresh(true)
    end,
}

StaticPopupDialogs["BOTWIRL_RESET"] = {
    text = "Reset %s? This removes its mappings in every mode.",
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

local function panelButton(name, template, text, width, point)
    local b = CreateFrame("Button", name, frame, template)
    b:SetSize(width, BUTTON_H)
    b:SetPoint(unpack(point))
    b:SetText(text)
    return b
end

local function build(f)
    frame = f
    art = BoCore.finderArt(f, { insetTop = INSET_TOP, lineY = LINE_Y, bandBottom = BAND_BOTTOM })
    -- the generic controller picture in the ring; the client's own radial menu
    -- atlas for it does not draw in the game
    f:SetPortraitToAsset(ns.picture())

    newSteppers()
    newModeButton = panelButton("BoTwirlFrameNewMode", "UIPanelButtonTemplate", "New mode", HALF_W,
        { "TOPLEFT", f, "TOPLEFT", MARGIN, ACTION_Y })
    newModeButton:SetScript("OnClick", function()
        StaticPopup_Show("BOTWIRL_NEW_MODE", "Name the new mode:")
    end)
    addButton = panelButton("BoTwirlFrameAdd", "UIPanelButtonTemplate", "Add mapping", HALF_W,
        { "LEFT", newModeButton, "RIGHT", ROW_GAP, 0 })
    addButton:SetScript("OnClick", function()
        -- on Default nothing can change: a mode first, then the capture
        if ns.activeMode() == nil then
            StaticPopup_Show("BOTWIRL_NEW_MODE", "Mappings live in a mode. Name the new mode:", nil, { thenCapture = true })
        else
            startCapture()
        end
    end)
    backButton = panelButton("BoTwirlFrameBack", "UIPanelButtonTemplate", "Back", BACK_W,
        { "TOPLEFT", f, "TOPLEFT", MARGIN, BACK_Y })
    backButton:SetHeight(BACK_H)
    backButton:SetScript("OnClick", function()
        view, editRaw, message = "main", nil, nil
        ns.refresh(true)
    end)
    resetButton = panelButton("BoTwirlFrameReset", "UIPanelButtonTemplate", "Reset controller", RESET_W,
        { "BOTTOMRIGHT", f, "BOTTOMRIGHT", -(WIDTH - MARGIN - STEP_W), RESET_Y })
    resetButton:SetHeight(RESET_H)
    resetButton:SetScript("OnClick", function()
        local c = current()
        if c then StaticPopup_Show("BOTWIRL_RESET", c.name, nil, c.key) end
    end)

    scroll, content = BoCore.scrollList(f, { entries = entries })
    content:SetWidth(LIST_W)
    pools.header = newPool(newHeader)
    pools.text = newPool(newText)
    pools.cell = newPool(function() return newCell(content) end)
    pools.x = newPool(newX)

    buildCapture()

    f:HookScript("OnShow", function(self)
        if self.ticker then self.ticker:Cancel() end
        view, editRaw, message, selected = "main", nil, nil, nil
        ns.refresh(true)
        self.ticker = C_Timer.NewTicker(POLL, function()
            local ok, err = pcall(tick)
            if not ok then
                self.ticker:Cancel()
                self.ticker = nil
                say("stopped watching the controllers: " .. tostring(err))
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
    text = "Twirl: controller mappings", func = function() ns.window:toggle() end,
    icon = "Interface\\Icons\\INV_Misc_Wrench_01",
})
