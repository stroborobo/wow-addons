-- Twirl's window (/twirl, the key binding "Open or close Twirl" or the entry
-- "Twirl: button layouts" in the Bo's stuff menu), in Zap's visual
-- vocabulary: flat rows with the recipe list's hover, gold section headers
-- with a line under them, Blizzard's square X button in a column of its own.
--   - tabs under the frame: one per controller (connected, or with a saved
--     profile); a controller that is not connected is grey;
--   - top band: the controller's name and, small and grey, what it is set to;
--   - main page: sections Profiles, Buttons (one row per change: the input
--     zone, an arrow, the output zone, an X) and Controller;
--   - output page (the input's "gives" side): Back, then every binding
--     under a header, two columns;
--   - the capture dialog covers the inset and waits for a button press. Its
--     frame enables the game's gamepad button events, so the press does not
--     reach the game's bindings (as Blizzard's key binding capture does).
--     The raw button comes from polling the controllers (ns.poll).
-- Frame, sounds, Escape and the cursor come from BoCore.panel. Every zone is
-- a button (one cursor stop each) in the same column centres on every row.
local _, ns = ...

local WIDTH, HEIGHT = 400, 480
local PAD = 14
local CONTENT_W = 330
local ROW_H, HEADER_H = 32, 28
local GLYPH_W, GLYPH_H = 30, 22
local X_SIZE = 26
-- rows of the Buttons section: input zone, output zone (with the arrow), X
local LEFT_W, RIGHT_X, RIGHT_W = 140, 144, 156
-- the output page: two columns
local COL_W, COL_X2 = 160, 170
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

local frame, inset, scroll, content, nameText, summaryText, capture, keys
local tabs = {}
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
-- its own); arrow; active (gold, with a check); enabled; action.
local function newCell(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)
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
    b.label:SetJustifyH("LEFT")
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
    b.glyph:SetPoint("LEFT", x, 0)
    b.label:ClearAllPoints()
    if picture then b.label:SetPoint("LEFT", b.glyph, "RIGHT", 4, 0) else b.label:SetPoint("LEFT", x + 2, 0) end
    b.label:SetPoint("RIGHT", b, "RIGHT", spec.active and -26 or -6, 0)
    local text = spec.text
    if spec.enabled == false then text = GREY .. text .. "|r"
    elseif spec.active then text = GOLD .. text .. "|r"
    else text = "|cffffffff" .. text .. "|r" end -- explicit: a reused label must not keep the last colour
    b.label:SetText(text)
    b.check:SetShown(spec.active and true or false)
    b.action = spec.action
    b:SetEnabled(spec.enabled ~= false)
end

-- Blizzard's square icon button with the red X, as Zap's rows have.
local function newX(parent)
    local x = CreateFrame("Button", nil, parent, "SquareIconButtonTemplate")
    x:SetSize(X_SIZE, X_SIZE)
    x:SetAtlas("common-icon-redx")
    x.Icon:SetSize(14, 14)
    -- the template sets the icon a pixel left of centre; this art is centred
    x.Icon:SetPoint("CENTER")
    x:SetScript("OnMouseDown", function(self) self.Icon:SetPoint("CENTER", 1, -1) end)
    x:SetScript("OnMouseUp", function(self) self.Icon:SetPoint("CENTER") end)
    x:SetScript("OnClick", function(self) if self.action then self.action() end end)
    return x
end

local function newHeader()
    local h = CreateFrame("Frame", nil, content)
    h:SetHeight(HEADER_H)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("BOTTOMLEFT", 2, 4)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 1)
    h.line:SetPoint("BOTTOMRIGHT", 0, 1)
    h.line:SetColorTexture(1, 0.82, 0, 0.4)
    return h
end

-- A line of text, with a picture in front when it has one.
local function newText()
    local t = CreateFrame("Frame", nil, content)
    t.glyph = newGlyph(t)
    t.glyph:SetPoint("LEFT", 2, 0)
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    t.label:SetJustifyH("LEFT")
    t.label:SetJustifyV("MIDDLE")
    t.label:SetWordWrap(true)
    return t
end

------------------------------------------------------------------------
-- Placing what a page lists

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
        x:SetPoint("TOPLEFT", content, "TOPLEFT", CONTENT_W - X_SIZE, -(y + (ROW_H - X_SIZE) / 2))
        placed[#placed + 1] = { widget = x, y = y + (ROW_H - X_SIZE) / 2, h = X_SIZE }
    end
    local function cell(spec, x, w)
        local b = pools.cell:take()
        fillCell(b, spec)
        add(b, x, ROW_H, w)
    end
    for _, item in ipairs(items) do
        if item.kind == "header" then
            local h = pools.header:take()
            h.text:SetText(item.text)
            add(h, 0, HEADER_H, CONTENT_W)
            y = y + HEADER_H + 2
        elseif item.kind == "text" then
            local t = pools.text:take()
            local h = item.h or 24
            t:SetHeight(h)
            t.label:SetFontObject(item.font or GameFontDisable)
            t.label:SetJustifyH("LEFT") -- the font object resets it
            t.label:SetWordWrap(true)
            t.label:SetNonSpaceWrap(false)
            t.label:ClearAllPoints()
            if item.binding or item.chip then
                if item.chip then showChip(t.glyph, item.chip) else showBinding(t.glyph, item.binding) end
                t.label:SetPoint("LEFT", t.glyph, "RIGHT", 4, 0)
            else
                t.glyph:Hide()
                t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 4, 0) -- two top anchors: the text wraps
            end
            if item.binding or item.chip then t.label:SetPoint("RIGHT", t, "RIGHT", -4, 0)
            else t.label:SetWidth(CONTENT_W - 8) end -- a width of its own, so the text wraps
            t.label:SetHeight(h)
            t.label:SetText(item.text)
            add(t, 0, h, CONTENT_W)
            y = y + h
        elseif item.kind == "row" then
            cell(item, 0, item.remove and (CONTENT_W - X_SIZE - 4) or CONTENT_W)
            if item.remove then addX(item.remove) end
            y = y + ROW_H
        elseif item.kind == "pair" then
            cell(item.left, 0, LEFT_W)
            item.right.arrow = true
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
    local note = message or ns.status[c.key]
    if note then items[#items + 1] = { kind = "text", text = note, h = 34, font = GameFontHighlight } end

    items[#items + 1] = { kind = "header", text = "Profiles" }
    items[#items + 1] = {
        kind = "row", text = "Default", active = c.active == nil, enabled = not locked,
        action = refreshAfter(function() ns.activate(c.key, nil) end),
    }
    for _, name in ipairs(ns.profiles(c.key)) do
        items[#items + 1] = {
            kind = "row", text = name, active = name == c.active, enabled = not locked,
            action = refreshAfter(function() ns.activate(c.key, name) end),
            remove = (not locked) and function()
                StaticPopup_Show("BOTWIRL_DELETE_PROFILE", name, nil, { key = c.key, name = name })
            end or nil,
        }
    end
    items[#items + 1] = {
        kind = "row", text = "New profile", atlas = "common-button-list-plus", enabled = not locked,
        action = function() StaticPopup_Show("BOTWIRL_NEW_PROFILE", nil, nil, c.key) end,
        after = 8,
    }

    items[#items + 1] = { kind = "header", text = "Buttons" }
    local rows = ns.rows(c.key)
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
    items[#items + 1] = {
        kind = "row", text = "Add a button", atlas = "common-button-list-plus",
        enabled = c.connected and not locked,
        action = function() startCapture({ mode = "new" }) end,
        after = 8,
    }

    items[#items + 1] = { kind = "header", text = "Controller" }
    items[#items + 1] = {
        kind = "row", text = "Reset this controller", atlas = "common-icon-undo",
        enabled = not locked and (c.active ~= nil or #ns.profiles(c.key) > 0),
        action = function() StaticPopup_Show("BOTWIRL_RESET", c.name, nil, c.key) end,
    }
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
            kind = "row", text = "Default (what it gives by default)", binding = default,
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

local function summary(c)
    if not c then return "Connect one" end
    if c.foreign then return "Set by another addon: read-only" end
    if c.active == nil then return "Default layout" end
    return c.changes .. (c.changes == 1 and " change" or " changes") .. " · profile " .. c.active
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

    -- tabs: one per controller
    for i, entry in ipairs(controllers) do
        local tab = tabs[i]
        if not tab then
            tab = CreateFrame("Button", "BoTwirlFrameTab" .. i, frame, "PanelTabButtonTemplate")
            tab:SetID(i)
            if i == 1 then tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2)
            else tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", 3, 0) end
            tab:SetScript("OnClick", function(self)
                if capture.active then return end
                selected, view, editRaw, message = self.key, "main", nil, nil
                ns.refresh(true)
            end)
            tabs[i] = tab
        end
        tab.key = entry.key
        tab:SetText(entry.connected and entry.name or (GREY .. entry.name .. "|r"))
        PanelTemplates_TabResize(tab, 0)
        tab:Show()
    end
    for i = #controllers + 1, #tabs do tabs[i]:Hide() end
    if #controllers > 0 then
        PanelTemplates_SetNumTabs(frame, #controllers)
        for i, entry in ipairs(controllers) do
            if entry.key == selected then PanelTemplates_SetTab(frame, i) end
        end
    end

    -- top band
    nameText:SetText(c and c.name or "No controller")
    summaryText:SetText(summary(c))

    local items
    if not c then
        items = { { kind = "text", text = "No controller found. Connect one.", h = 24 } }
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

local function setTabsEnabled(enabled)
    for _, tab in ipairs(tabs) do tab:SetEnabled(enabled) end
end

local function endCapture()
    capture.active = nil
    pcall(capture.EnableGamePadButton, capture, false)
    capture:EnableKeyboard(false)
    capture:Hide()
    capture:UnregisterEvent("PLAYER_REGEN_DISABLED")
    scroll:Show()
    setTabsEnabled(true)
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
    scroll:Hide()
    setTabsEnabled(false)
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
    capture:SetAllPoints(inset)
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

local function build(f)
    frame = f
    inset = f.Inset or f
    -- the client has a controller atlas, but the sim cannot show it, so the wrench stays
    if f.SetPortraitToAsset then f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Wrench_01") end
    -- no buttons below the inset, so no empty bar either
    if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(f) end

    -- top band: the empty title area under the title text
    nameText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    nameText:SetPoint("LEFT", f, "TOPLEFT", 76, -43)
    nameText:SetWidth(130)
    nameText:SetJustifyH("LEFT")
    nameText:SetWordWrap(false)
    summaryText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    summaryText:SetPoint("RIGHT", f, "TOPRIGHT", -16, -43)
    summaryText:SetWidth(170)
    summaryText:SetJustifyH("RIGHT")
    summaryText:SetWordWrap(false)

    scroll, content = BoCore.scrollList(f, { entries = entries })
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", PAD, -8)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -PAD - 24, 8)
    content:SetWidth(CONTENT_W)
    pools.header = newPool(newHeader)
    pools.text = newPool(newText)
    pools.cell = newPool(function() return newCell(content) end)
    pools.x = newPool(function() return newX(content) end)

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

ns.window = BoCore.panel({ name = "BoTwirlFrame", title = "Twirl", width = WIDTH, height = HEIGHT, build = build })

BINDING_NAME_BOTWIRL_TOGGLE = "Open or close Twirl"

BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, {
    text = "Twirl: button layouts", func = function() ns.window:toggle() end,
    icon = "Interface\\Icons\\INV_Misc_Wrench_01",
})
