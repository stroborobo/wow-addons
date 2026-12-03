-- A scrolled list for the controller. ConsolePort's cursor also picks a row
-- scrolled up out of sight but for a sliver, instead of the controls above
-- (Bo, 25 Nov): rows above the top hide once their middle is out of sight.
-- Rows at the bottom stay: the cursor scrolls down by reaching the partly
-- visible one.
--
-- opts.entries: function returning the rows placed now, each
--   { widget = frame, y = offset from the content's top, h = height or nil
--   for the widget's own }.
-- opts.onClip: function(entry, shown), optional, after a row is shown or
--   hidden (for widgets that go with it).
-- Returns scroll, content. The caller places the scroll frame (its bar sits
-- 8 to the right, inside 24 more), sets the content's width and height, and
-- calls BoCore.clipRows(scroll) after placing rows.
function BoCore.scrollList(parent, opts)
    -- Without entries clipRows would do nothing, and rows scrolled out above
    -- would quietly stay in the cursor's way.
    if type(opts) ~= "table" or type(opts.entries) ~= "function" then
        error("BoCore.scrollList: opts.entries must be a function returning the rows placed now", 2)
    end
    local scroll = CreateFrame("ScrollFrame", nil, parent, "ScrollFrameTemplate")
    -- The template hangs its bar outside the frame; keep it inside.
    if scroll.ScrollBar then
        scroll.ScrollBar:ClearAllPoints()
        scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, 0)
        scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 0)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll.boEntries, scroll.boOnClip = opts.entries, opts.onClip
    scroll:HookScript("OnVerticalScroll", BoCore.clipRows)
    scroll:HookScript("OnSizeChanged", BoCore.clipRows)
    return scroll, content
end

function BoCore.clipRows(scroll)
    local rows = scroll.boEntries and scroll.boEntries()
    if not rows then return end
    local top = scroll:GetVerticalScroll()
    -- secure rows can't show or hide in combat
    local locked = InCombatLockdown()
    for _, row in ipairs(rows) do
        local w = row.widget
        if not (locked and w:IsProtected()) then
            local shown = row.y + (row.h or w:GetHeight()) / 2 >= top
            w:SetShown(shown)
            if scroll.boOnClip then scroll.boOnClip(row, shown) end
        end
    end
end

-- Blizzard's settings dropdown with arrows, without its label; the caller
-- places it. items() gives { text, value } radios at open time, or
-- { text, action } for a button entry (not a stop of the arrows);
-- isSelected(value) and select(value) are the radio callbacks. The arrows
-- step through the radios and grey out at the ends by themselves.
function BoCore.stepper(parent, width, height, defaultText, items, isSelected, select)
    local s = CreateFrame("Frame", nil, parent, "Metal2DropdownWithSteppersAndLabelTemplate")
    s.Label:Hide()
    s:SetHeight(height)
    BoCore.stepperWidth(s, width)
    s.Dropdown:SetDefaultText(defaultText)
    s.Dropdown:SetupMenu(function(_, root)
        for _, item in ipairs(items()) do
            if item.action then
                root:CreateButton(item.text, item.action)
            else
                root:CreateRadio(item.text, isSelected, select, item.value)
            end
        end
    end)
    return s
end

-- Room for the arrow buttons (26 wide) and their offsets on both sides.
function BoCore.stepperWidth(s, width)
    s:SetWidth(width)
    s.Dropdown:SetWidth(width - 62)
end

-- Rebuilds the menu (so the arrows know the selection) and sets the enabled state.
function BoCore.updateStepper(s, enabled)
    s.Dropdown:GenerateMenu()
    s:SetEnabled(enabled)
end

-- The profession list's look for a row button: the recipe hover (blended,
-- not added, at half strength) and, with withSelectedBar, the gold bar of a
-- chosen row behind the content, returned hidden for the caller to show.
-- Only textures and the button's highlight are set, so it works on a secure
-- button, but only outside combat (build time).
function BoCore.listHighlight(button, withSelectedBar)
    button:SetHighlightAtlas("Professions_Recipe_Hover", "BLEND")
    local highlight = button:GetHighlightTexture()
    if highlight then highlight:SetAlpha(0.5) end
    if not withSelectedBar then return nil end
    local bar = button:CreateTexture(nil, "BACKGROUND")
    bar:SetAtlas("Professions_Recipe_Active")
    bar:SetAllPoints()
    bar:Hide()
    return bar
end
