-- Twirl's window (/twirl, the key binding "Open or close Twirl" or the entry
-- "Twirl: button layouts" in the Bo's stuff menu).
--   - left: the controllers (connected, or with a saved profile), one button
--     each, with a dot for "connected";
--   - top band: the controller's name, the profile button and "+" (a new
--     row);
--   - main area, one of three pages: the rows (one per changed button: the
--     input on the left, the binding it gives now on the right, both
--     buttons, in the same two columns on every row), the list of bindings
--     (choose what a row gives), the list of profiles;
--   - the capture dialog: it waits for a button press. Its frame enables the
--     game's gamepad button events, so the press does not reach the game's
--     bindings (as Blizzard's key binding capture does). The raw button
--     comes from polling the controllers (ns.poll).
-- Frame, sounds, Escape and the cursor come from BoCore.panel.
local _, ns = ...

local WIDTH, HEIGHT = 480, 500 -- about Zap's window
local SIDE_W, ROW_H, GAP = 130, 40, 8
local POLL, LIST_EVERY = 0.05, 20 -- polls between two looks at the controller list
local CAPTURE_SECONDS = 10
local GOLD = "|cffffd100"

local frame, main, side, scroll, content, notice, nameText, profileButton, addButton
local backButton, resetButton, capture, keys
local sideButtons, pool, placed = {}, {}, {}
local selected                 -- key of the controller shown
local view = "rows"            -- "rows", "bindings" or "profiles"
local editRaw                  -- the raw button whose binding the bindings page sets
local message                  -- one line from the last action, until the next
local controllers = {}
local lastSignature, ticks = nil, 0

local function contentWidth() return WIDTH - SIDE_W - 76 end

local function current()
    for _, c in ipairs(controllers) do if c.key == selected then return c end end
end

local function say(text) print("|cff88ccffTwirl|r: " .. text) end

------------------------------------------------------------------------
-- Buttons

local function largeText(button)
    local fs = button.GetFontString and button:GetFontString()
    if fs then fs:SetFontObject(GameFontHighlightLarge) end
end

-- An ordinary button (a click from the cursor counts as a hardware event).
local function newButton(parent, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height)
    largeText(b)
    b:SetScript("OnClick", function(self) if self.action then self.action() end end)
    return b
end

local function bindingLabel(binding, raw)
    if binding then return ns.bindingText(binding) end
    return "Raw " .. tostring(raw)
end

------------------------------------------------------------------------
-- Pages

local function entries() return placed end

local function pairRow(i)
    local row = pool[i]
    if not row then
        row = CreateFrame("Frame", nil, content)
        row:SetSize(contentWidth(), ROW_H)
        local w = (contentWidth() - GAP) / 2
        row.left = newButton(row, w, ROW_H - 4)
        row.left:SetPoint("LEFT")
        row.right = newButton(row, w, ROW_H - 4)
        row.right:SetPoint("RIGHT")
        pool[i] = row
    end
    return row
end

-- items: { { text, action }, ... } placed two to a row, in the same two
-- columns as the rows page; single: one wide button per row (list pages).
local function placeItems(items, single)
    placed = {}
    local per = single and 1 or 2
    local lines = math.ceil(#items / per)
    for i = 1, lines do
        local row = pairRow(i)
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * ROW_H)
        row.left:SetWidth(single and contentWidth() or (contentWidth() - GAP) / 2)
        for side, button in ipairs({ row.left, row.right }) do
            local item = items[(i - 1) * per + side]
            button:SetShown(item ~= nil and (side == 1 or not single))
            if item then
                button:SetText(item.text)
                button.action = item.action
                button:SetEnabled(item.enabled ~= false)
            end
        end
        placed[#placed + 1] = { widget = row, y = (i - 1) * ROW_H, h = ROW_H }
    end
    for i = lines + 1, #pool do pool[i]:Hide() end
    content:SetHeight(math.max(1, lines * ROW_H))
    BoCore.clipRows(scroll)
end

local startCapture

local function itemsForRows(c)
    local items = {}
    local locked = c.foreign ~= nil
    for _, r in ipairs(ns.rows(c.key)) do
        items[#items + 1] = {
            text = bindingLabel(r.default, r.rawIndex), enabled = c.connected and not locked,
            action = function() startCapture({ mode = "move", raw = r.rawIndex }) end,
        }
        items[#items + 1] = {
            text = bindingLabel(r.target), enabled = not locked,
            action = function() editRaw, view = r.rawIndex, "bindings"; ns.refresh(true) end,
        }
    end
    return items
end

local function itemsForBindings(c)
    local layout = ns.layout(c.key)
    local now = ns.buttonsOf(c.key)[editRaw]
    local default = layout and layout.defaults[editRaw]
    local items = {}
    local function choose(binding)
        return function()
            ns.setButton(c.key, editRaw, binding)
            view, editRaw = "rows", nil
            ns.refresh(true)
        end
    end
    if default then
        items[#items + 1] = { text = "Default: " .. ns.bindingText(default), action = choose(default) }
    end
    for _, binding in ipairs(ns.bindings()) do
        local text = ns.bindingText(binding)
        items[#items + 1] = { text = binding == now and (GOLD .. text .. "|r") or text, action = choose(binding) }
    end
    return items
end

local function itemsForProfiles(c)
    local items = {}
    local function use(name)
        return function()
            ns.activate(c.key, name)
            view = "rows"
            ns.refresh(true)
        end
    end
    local active = ns.active(c.key)
    items[1] = { text = active == nil and (GOLD .. "Default|r") or "Default", action = use(nil) }
    for _, name in ipairs(ns.profiles(c.key)) do
        items[#items + 1] = { text = name == active and (GOLD .. name .. "|r") or name, action = use(name) }
    end
    items[#items + 1] = {
        text = "New profile...",
        action = function() StaticPopup_Show("BOTWIRL_NEW_PROFILE", nil, nil, c.key) end,
    }
    return items
end

-- What the notice line says: the last action, else what is wrong.
local function noticeText(c)
    if message then return message end
    if not c then return "No controller found. Connect one." end
    if c.foreign then
        return "This controller has a config Twirl did not write (" .. tostring(c.foreign.name or "no name")
            .. "). It is shown as it is; Twirl leaves it alone."
    end
    local status = ns.status[c.key]
    if status then return status end
    if view == "bindings" then
        local layout = ns.layout(c.key)
        return "Choose what " .. bindingLabel(layout and layout.defaults[editRaw], editRaw) .. " gives."
    elseif view == "profiles" then
        return "Choose a profile. It is written to the controller at once."
    elseif c.changes == 0 then
        if c.active == nil then return "Default is the plain controller. + changes a button." end
        return "No button changed in this profile. + changes one."
    end
    return ""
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
    if not c then view, editRaw = "rows", nil end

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

    -- sidebar
    for i, entry in ipairs(controllers) do
        local b = sideButtons[i]
        if not b then
            b = newButton(side, SIDE_W - 4, 44)
            b:SetPoint("TOPLEFT", 0, -(i - 1) * 48)
            b.dot = b:CreateTexture(nil, "OVERLAY")
            b.dot:SetSize(8, 8)
            b.dot:SetPoint("TOPRIGHT", -6, -6)
            b.dot:SetColorTexture(0.25, 1, 0.25, 1)
            sideButtons[i] = b
        end
        b:Show()
        b:SetText(entry.key == selected and (GOLD .. entry.name .. "|r") or entry.name)
        b.dot:SetShown(entry.connected)
        b.action = function() selected, view, editRaw, message = entry.key, "rows", nil, nil; ns.refresh(true) end
    end
    for i = #controllers + 1, #sideButtons do sideButtons[i]:Hide() end

    -- top band
    nameText:SetText(c and c.name or "")
    profileButton:SetShown(c ~= nil)
    profileButton:SetText("Profile: " .. (c and c.active or "Default"))
    profileButton:SetEnabled(c ~= nil and not c.foreign)
    addButton:SetShown(c ~= nil)
    addButton:SetEnabled(c ~= nil and c.connected and not c.foreign and view == "rows")

    -- main area
    notice:SetText(noticeText(c))
    backButton:SetShown(view ~= "rows")
    resetButton:SetShown(view == "rows" and c ~= nil)
    resetButton:SetEnabled(c ~= nil and not c.foreign and (c.active ~= nil or next(ns.profiles(c.key)) ~= nil))
    local items = {}
    if c then
        items = (view == "bindings" and itemsForBindings(c)) or (view == "profiles" and itemsForProfiles(c)) or itemsForRows(c)
    end
    placeItems(items, view ~= "rows")
    keys:EnableKeyboard(view ~= "rows")
end

local function goBack()
    view, editRaw, message = "rows", nil, nil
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
    scroll:Show()
    notice:Show()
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
    notice:Hide()
    resetButton:Hide()
    backButton:Hide()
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
        view, editRaw = "rows", nil
    else
        endCapture()
        selected, editRaw, view, message = ns.target.key, pressed, "bindings", nil
    end
    ns.refresh(true)
end

local function buildCapture()
    capture = CreateFrame("Frame", nil, main)
    capture:SetAllPoints(main)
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
    capture.question:SetPoint("TOP", capture.title, "BOTTOM", 0, -28)
    capture.question:SetText("|cff999999?|r")
    capture.hint = capture:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    capture.hint:SetPoint("TOPLEFT", capture.title, "BOTTOMLEFT", 0, -80)
    capture.hint:SetPoint("TOPRIGHT", capture.title, "BOTTOMRIGHT", 0, -80)
    capture.hint:SetText("On any connected controller. Until then, its buttons do nothing in the game.")
    capture.bar = CreateFrame("StatusBar", nil, capture)
    capture.bar:SetPoint("BOTTOMLEFT", 40, 70)
    capture.bar:SetPoint("BOTTOMRIGHT", -40, 70)
    capture.bar:SetHeight(10)
    capture.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    capture.bar:SetStatusBarColor(1, 0.82, 0)
    capture.bar:SetMinMaxValues(0, CAPTURE_SECONDS)
    local barBg = capture.bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(0.2, 0.2, 0.2, 1)
    capture.foot = capture:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    capture.foot:SetPoint("BOTTOMLEFT", 40, 40)
    capture.foot:SetText("Escape or wait: cancel")
    capture.secs = capture:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    capture.secs:SetPoint("BOTTOMRIGHT", -40, 40)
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
        view = "rows"
        ns.refresh(true)
    end,
    EditBoxOnEnterPressed = function(box)
        local popup = box:GetParent()
        local ok, err = ns.newProfile(popup.data, box:GetText())
        message = (not ok) and err or nil
        view = "rows"
        ns.refresh(true)
        popup:Hide()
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
    if f.SetPortraitToAsset then f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Wrench_01") end
    local inset = f.Inset or f

    -- top band: the empty title area under the title text
    nameText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    nameText:SetPoint("TOPLEFT", f, "TOPLEFT", 76, -38)
    nameText:SetPoint("RIGHT", f, "RIGHT", -220, 0)
    nameText:SetJustifyH("LEFT")
    addButton = newButton(f, 36, 28)
    addButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -32)
    addButton:SetText("+")
    addButton.action = function() startCapture({ mode = "new" }) end
    profileButton = newButton(f, 150, 28)
    profileButton:SetPoint("RIGHT", addButton, "LEFT", -8, 0)
    profileButton.action = function() view, editRaw, message = "profiles", nil, nil; ns.refresh(true) end

    side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -10)
    side:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 8, 10)
    side:SetWidth(SIDE_W)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.4, 0.4, 0.4, 0.6)
    line:SetWidth(1)
    line:SetPoint("TOPLEFT", inset, "TOPLEFT", SIDE_W + 14, -8)
    line:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", SIDE_W + 14, 8)

    main = CreateFrame("Frame", nil, f)
    main:SetPoint("TOPLEFT", inset, "TOPLEFT", SIDE_W + 24, -8)
    main:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 8)
    notice = main:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    notice:SetPoint("TOPLEFT", main, "TOPLEFT", 4, -4)
    notice:SetPoint("RIGHT", main, "RIGHT", -4, 0)
    notice:SetHeight(34)
    notice:SetJustifyH("LEFT")
    notice:SetJustifyV("TOP")
    scroll, content = BoCore.scrollList(main, { entries = entries })
    scroll:SetPoint("TOPLEFT", notice, "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -32, 40)
    content:SetWidth(contentWidth())

    -- Reset stays small and out of the way; Back only on the list pages
    resetButton = CreateFrame("Button", nil, main, "UIPanelButtonTemplate")
    resetButton:SetSize(150, 24)
    resetButton:SetPoint("BOTTOMLEFT", main, "BOTTOMLEFT", 4, 4)
    resetButton:SetText("Reset this controller")
    resetButton:SetScript("OnClick", function()
        local c = current()
        if c then StaticPopup_Show("BOTWIRL_RESET", c.name, nil, c.key) end
    end)
    backButton = newButton(main, 120, 30)
    backButton:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -4, 4)
    backButton:SetText("Back")
    backButton.action = goBack

    -- Escape (and Back) leave a list page without closing the window
    keys = CreateFrame("Frame", nil, f)
    keys:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and view ~= "rows" then
            self:SetPropagateKeyboardInput(false)
            goBack()
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
    buildCapture()

    f:HookScript("OnShow", function(self)
        if self.ticker then self.ticker:Cancel() end
        view, editRaw, message = "rows", nil, nil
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
