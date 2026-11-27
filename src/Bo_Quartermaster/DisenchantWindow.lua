-- The disenchant window (/qmde, or the minimap button's right-click menu):
-- the learned items, one row each, in the order the macro takes them.
--   - A free item (white, the first marked "next"): a press disenchants it.
--   - A kept item (red: equipment set, /equip line, worn): the first press
--     only arms the row ("press again"), the second disenchants.
--   - An item not in the bags (grey): nothing to disenchant.
--   - Right click (ConsolePort's second button) takes a row off the list.
-- Each row is a secure button that casts Disenchant onto its bag slot
-- (Disenchant.lua), so ConsolePort's click on it counts as a key press.
-- Secure buttons can't be changed in combat: the window closes when combat
-- starts and won't open during it.
local _, ns = ...

local PREFIX = "|cff88ccffQuartermaster:|r "
local ROWS = 14
local ROW_H = 36
local WIDTH = 340
local ARM_TIME = 4 -- seconds a red row stays armed

local frame

local function rowTooltip(b)
    local row = b.row
    if not row then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    if row.bag then GameTooltip:SetBagItem(row.bag, row.slot) else GameTooltip:SetItemByID(row.id) end
    GameTooltip:Show()
end

local function setRow(b, row, isNext)
    b.row, b.armed = row, false
    b:SetShown(row ~= nil)
    if not row then return end
    b.icon:SetTexture(C_Item.GetItemIconByID(row.id))
    b.icon:SetDesaturated(row.state == "absent")
    local name = row.name or ("item " .. row.id)
    local color = row.state == "ok" and HIGHLIGHT_FONT_COLOR
        or row.state == "kept" and RED_FONT_COLOR or GRAY_FONT_COLOR
    b.name:SetText(color:WrapTextInColorCode(name))
    local note = row.state == "kept" and "kept: set, macro or worn"
        or row.state == "absent" and "not in the bags"
        or isNext and "next" or (row.bound and "soulbound" or "")
    b.note:SetText(note)
    b.count:SetText(row.count > 1 and row.count or "")
    ns.armDisenchant(b, row.state == "ok" and row or nil)
end

local function refresh()
    if not frame or not frame:IsShown() or InCombatLockdown() then return end
    local rows = ns.disenchantRows()
    for i, b in ipairs(frame.rows) do setRow(b, rows[i], i == 1 and rows[i] and rows[i].state == "ok") end
    frame.empty:SetShown(#rows == 0)
    frame.more:SetText(#rows > ROWS and ("+ " .. (#rows - ROWS) .. " more") or "")
end
ns.refreshDisenchantWindow = refresh

-- After the secure click: arm a red row, or take a row off the list.
local function postClick(b, button)
    local row = b.row
    if not row or InCombatLockdown() then return end
    if button == "RightButton" then
        ns.forgetDisenchant(row.id)
    elseif row.state == "kept" and not b.armed then
        b.armed = true
        ns.armDisenchant(b, row)
        b.note:SetText(RED_FONT_COLOR:WrapTextInColorCode("press again to disenchant"))
        C_Timer.After(ARM_TIME, function()
            if b.armed and b.row == row then refresh() end
        end)
    end
end

local function newRow(parent, i)
    local b = ns.newDisenchantButton(nil, parent)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetSize(WIDTH - 24, ROW_H)
    b:SetPoint("TOPLEFT", 12, -60 - (i - 1) * ROW_H)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(ROW_H - 4, ROW_H - 4)
    b.icon:SetPoint("LEFT", 2, 0)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", -1, 1)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -2)
    b.name:SetPoint("RIGHT", -4, 0)
    b.name:SetJustifyH("LEFT")
    b.note = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.note:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 8, 2)
    b:SetScript("OnEnter", rowTooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:HookScript("PostClick", postClick)
    return b
end

local function create()
    local f = CreateFrame("Frame", "BoQuDisenchantFrame", UIParent, "PortraitFrameTemplate")
    frame = f
    f:SetSize(WIDTH, 80 + ROWS * ROW_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetTitle("Disenchant")
    f:SetPortraitToAsset(C_Spell.GetSpellTexture(13262) or 132871)
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", 70, -34)
    hint:SetText("Press: disenchant  ·  Right click: forget")
    f.rows = {}
    for i = 1, ROWS do f.rows[i] = newRow(f, i) end
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOP", 0, -80)
    f.empty:SetText("Nothing learned yet: disenchant an item by hand.")
    f.more = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.more:SetPoint("BOTTOM", 0, 10)
    f:SetScript("OnShow", refresh)
    table.insert(UISpecialFrames, "BoQuDisenchantFrame")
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
    frame:SetShown(not frame:IsShown())
end

-- Combat locks secure buttons: close before the lock sets in.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function()
    if frame and frame:IsShown() then frame:Hide() end
end)

BoStuffMenu = BoStuffMenu or {}
table.insert(BoStuffMenu, { text = "Disenchant", func = ns.toggleDisenchantWindow })
