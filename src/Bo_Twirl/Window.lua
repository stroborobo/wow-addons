-- Twirl's window (/twirl, the key binding "Open or close Twirl" or the entry
-- "Twirl: button layouts" in the Bo's stuff menu). It edits the controller
-- whose button was pressed last: a row per raw button seen, with what the
-- default gives for it and a dropdown with the binding it should give
-- instead. Pressing a button on the controller lights and scrolls to its
-- row. Frame, sounds, Escape and the cursor come from BoCore.panel.
local _, ns = ...

local WIDTH, HEIGHT = 640, 600
local ROW_H, LABEL_W, DEFAULT_W = 46, 90, 250
local POLL = 0.05
local FLASH = 0.6

local frame, scroll, content, header, notice, resetButton
local pool = {}
local placed = {}
local lastSignature

local function newRow()
    local row = CreateFrame("Frame", nil, content)
    row:SetSize(WIDTH - 96, ROW_H)
    row.flash = row:CreateTexture(nil, "BACKGROUND")
    row.flash:SetAllPoints()
    row.flash:SetColorTexture(1, 0.82, 0, 0.35)
    row.flash:Hide()
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    row.label:SetPoint("LEFT", 8, 0)
    row.label:SetWidth(LABEL_W)
    row.label:SetJustifyH("LEFT")
    row.default = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.default:SetPoint("LEFT", row.label, "RIGHT", 4, 0)
    row.default:SetWidth(DEFAULT_W)
    row.default:SetJustifyH("LEFT")
    row.dropdown = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
    row.dropdown:SetSize(230, 30)
    row.dropdown:SetPoint("RIGHT", -4, 0)
    row.dropdown:SetupMenu(function(_, root)
        local data = row.data
        if not data or not ns.target then return end
        local function selected(value) return (data.target or "") == value end
        local function choose(value)
            ns.setButton(ns.target.key, data.rawIndex, value)
            ns.refresh(true)
        end
        root:CreateRadio("Unchanged", selected, choose, "")
        for _, binding in ipairs(ns.bindings()) do
            root:CreateRadio(ns.bindingText(binding), selected, choose, binding)
        end
    end)
    return row
end

local function entries() return placed end

-- Brings the window up to date; does nothing when nothing changed.
function ns.refresh(force)
    if not frame then return end
    local target = ns.target
    local rows = target and ns.rows(target.key) or {}
    local foreign = target and ns.foreign[target.key]
    local status = target and ns.status[target.key] or ""
    local parts = { target and target.key or "-", foreign and "f" or "o", status }
    for _, r in ipairs(rows) do parts[#parts + 1] = r.rawIndex .. "," .. tostring(r.default) .. "," .. tostring(r.target) end
    local signature = table.concat(parts, ";")
    if signature == lastSignature and not force then return end
    lastSignature = signature

    header:SetText(target and (target.name .. "   " .. target.key) or "Press a button on the controller you want to change.")
    if foreign then
        notice:SetText("This controller has a config Twirl did not write (" .. tostring(foreign.name or "no name")
            .. "). It is shown here as it is; Twirl leaves it alone.")
    elseif status ~= "" then
        notice:SetText(status)
    else
        notice:SetText(target and "Pick a binding for a button. It applies at once." or "")
    end
    resetButton:SetEnabled(target ~= nil and not foreign)

    placed = {}
    for i, data in ipairs(rows) do
        local row = pool[i] or newRow()
        pool[i] = row
        row.data = data
        row:Show()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * ROW_H)
        row.label:SetText("Raw " .. data.rawIndex)
        row.default:SetText("Default: " .. (data.default and ns.bindingText(data.default) or "not learned yet"))
        row.dropdown:GenerateMenu()
        row.dropdown:SetEnabled(not foreign)
        placed[#placed + 1] = { widget = row, y = (i - 1) * ROW_H, h = ROW_H }
    end
    for i = #rows + 1, #pool do pool[i]:Hide(); pool[i].data = nil end
    content:SetHeight(math.max(1, #rows * ROW_H))
    BoCore.clipRows(scroll)
end

-- Lights the row of a raw button and scrolls to it.
local function flash(rawIndex)
    for i, row in ipairs(pool) do
        if row.data and row.data.rawIndex == rawIndex and row:IsShown() then
            local y = (i - 1) * ROW_H
            local top = scroll:GetVerticalScroll()
            local viewport = scroll:GetHeight()
            if y < top or y + ROW_H > top + viewport then
                scroll:SetVerticalScroll(math.max(0, y - ROW_H))
            end
            row.flash:Show()
            row.flashUntil = GetTime() + FLASH
            C_Timer.After(FLASH, function()
                if row.flashUntil and GetTime() >= row.flashUntil then row.flash:Hide() end
            end)
            return
        end
    end
end

local function tick()
    local pressed = ns.poll()
    ns.refresh(false)
    if pressed then flash(pressed) end
end

local function build(f)
    frame = f
    local inset = f.Inset or f
    header = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    header:SetPoint("TOPLEFT", inset, "TOPLEFT", 12, -12)
    header:SetPoint("RIGHT", inset, "RIGHT", -12, 0)
    header:SetJustifyH("LEFT")
    notice = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    notice:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -8)
    notice:SetPoint("RIGHT", inset, "RIGHT", -12, 0)
    notice:SetHeight(40)
    notice:SetJustifyH("LEFT")
    notice:SetJustifyV("TOP")
    scroll, content = BoCore.scrollList(f, { entries = entries })
    scroll:SetPoint("TOPLEFT", notice, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -36, 52)
    content:SetWidth(WIDTH - 96)
    resetButton = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetButton:SetSize(200, 32)
    resetButton:SetPoint("BOTTOM", inset, "BOTTOM", 0, 12)
    resetButton:SetText("Reset this controller")
    if resetButton.GetFontString and resetButton:GetFontString() then
        resetButton:GetFontString():SetFontObject(GameFontHighlightLarge)
    end
    resetButton:SetScript("OnClick", function()
        if ns.target then ns.reset(ns.target.key) end
        ns.refresh(true)
    end)
    f:HookScript("OnShow", function(self)
        if self.ticker then self.ticker:Cancel() end
        if ns.target then ns.refreshForeign(ns.target.key) end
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
    end)
end

ns.window = BoCore.panel({ name = "BoTwirlFrame", title = "Twirl", width = WIDTH, height = HEIGHT, build = build })

BINDING_NAME_BOTWIRL_TOGGLE = "Open or close Twirl"

BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, {
    text = "Twirl: button layouts", func = function() ns.window:toggle() end,
    icon = "Interface\\Icons\\INV_Misc_Wrench_01",
})
