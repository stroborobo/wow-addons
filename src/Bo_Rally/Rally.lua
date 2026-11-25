-- Rally: list yourself in Forever's group finder by controller. ConsolePort
-- clicks dropdown items by running their script from addon code: in
-- Blizzard's own finder that taints the play style Blizzard keeps and blocks
-- its search after posting. Rally's dropdowns write only Rally's own saved
-- values, which no Blizzard code reads, so the taint stays here (inferred;
-- check taint.log after a test). ConsolePort's click on an ordinary button
-- is a hardware event, which CreateListing, UpdateListing and RemoveListing
-- need (Probe lfgwindow, 24 Nov). Nothing here writes to Blizzard's frames.
--
-- The comment can't be set: Blizzard's comment box refuses text from addons
-- (SetSecurityDisableSetText), so categories that require one (Custom) are
-- left out.

local db
local frame

local PLAYSTYLES = {
    { value = Enum.LFGEntryGeneralPlaystyle.Learning, name = "Learning" },
    { value = Enum.LFGEntryGeneralPlaystyle.FunRelaxed, name = "Relaxed" },
    { value = Enum.LFGEntryGeneralPlaystyle.FunSerious, name = "Competitive" },
    { value = Enum.LFGEntryGeneralPlaystyle.Expert, name = "Carry Offered" },
}

local function playstyleName(entry)
    return GetGeneralPlaystyleString and GetGeneralPlaystyleString(entry.value) or entry.name
end

-- Categories a listing can be made for without a comment.
local function categories()
    local list = {}
    for _, id in ipairs(C_LFGList.GetAvailableCategories() or {}) do
        local info = C_LFGList.GetLfgCategoryInfo(id)
        if info and not info.autoChooseActivity then
            list[#list + 1] = { id = id, name = info.name }
        end
    end
    return list
end

local function fitsLevel(info, level)
    return not ((info.minLevelSuggestion > 0 and info.minLevelSuggestion > level)
        or (info.maxLevelSuggestion > 0 and info.maxLevelSuggestion < level))
end

-- Rows for a category: a header per activity group, then its activities,
-- filtered by level as Blizzard does unless all are shown. Activities of the
-- active listing always stay visible.
local function activityRows(categoryID, showAll, keep)
    local level = UnitLevel("player")
    local rows = {}
    local function addActivities(groupID, header)
        local ids = C_LFGList.GetAvailableActivities(categoryID, groupID) or {}
        local entries = {}
        for _, id in ipairs(ids) do
            local info = C_LFGList.GetActivityInfoTable(id)
            if info and (showAll or keep[id] or fitsLevel(info, level)) then
                entries[#entries + 1] = {
                    id = id,
                    name = info.shortName ~= "" and info.shortName or info.fullName,
                    minLevel = info.minLevelSuggestion,
                    maxLevel = info.maxLevelSuggestion,
                    order = info.orderIndex or 0,
                }
            end
        end
        table.sort(entries, function(a, b)
            if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
            return a.name < b.name
        end)
        if #entries > 0 and header then rows[#rows + 1] = { header = header } end
        for _, e in ipairs(entries) do rows[#rows + 1] = e end
    end
    addActivities(0)
    for _, groupID in ipairs(C_LFGList.GetAvailableActivityGroups(categoryID) or {}) do
        addActivities(groupID, (C_LFGList.GetActivityGroupInfo(groupID)))
    end
    -- A lone group line would do what the list's "All" box does.
    local headers = {}
    for i, row in ipairs(rows) do if row.header then headers[#headers + 1] = i end end
    if #headers == 1 then table.remove(rows, headers[1]) end
    return rows
end

local function levelText(row)
    if row.minLevel == 0 and row.maxLevel == 0 then return "" end
    if row.maxLevel == 0 or row.minLevel == row.maxLevel then return "(" .. row.minLevel .. ")" end
    return "(" .. row.minLevel .. " - " .. row.maxLevel .. ")"
end

local function activeEntry()
    return C_LFGList.HasActiveEntryInfo() and C_LFGList.GetActiveEntryInfo() or nil
end

-- What is ticked: the active listing's activities while listed, otherwise
-- the ones last listed in this category.
local function selectedSet()
    local set = {}
    local entry = activeEntry()
    if entry then
        for _, id in ipairs(entry.activityIDs or {}) do set[id] = true end
    else
        for _, id in ipairs(db.activities[db.category] or {}) do set[id] = true end
    end
    return set
end

local function selectedIDs()
    local ids = {}
    for _, row in ipairs(frame.rows) do
        if row.line and row.line.selected then ids[#ids + 1] = row.id end
    end
    return ids
end

local function rolesChosen(roles)
    return roles and (roles.tank or roles.healer or roles.dps)
end

local refresh

-- Layout: a grid of four equal columns. ConsolePort's cursor moves by d-pad
-- and prefers the node in the straightest line, so every row's tiles share
-- the same column centres; nodes off the grid are hard to reach. Activity
-- rows leave room on the right for the scroll bar.
-- 458 wide in all, as Blizzard's group finder, so the panel manager lines
-- both up the same way.
local MARGIN, COL_W, GAP = 16, 98, 10
local WIDTH = MARGIN * 2 + COL_W * 4 + GAP * 3
local FULL_W = COL_W * 4 + GAP * 3

-- Rows below the portrait frame's title bar: role buttons, then the two
-- dropdowns, then the list's own line, each spanning two columns.
local ROW_H, ROLE_SIZE = 32, 64
-- The role row starts just under the title bar; its round icons leave the
-- portrait's corner free.
local TOP_Y = -42
-- Blizzard's finder: a role band down to -127 over its own art, then an
-- inset with the finder's background for everything below.
local ROLES_BOTTOM, INSET_TOP = -127, -118
local SELECT_Y = INSET_TOP - 12
-- Role buttons sit closer than the grid columns, centred in the window,
-- which keeps them clear of the portrait (Bo, 25 Nov).
local ROLE_PITCH = 90
-- One row above the list holds four cells: Select all, My level, Delist,
-- List. Buttons below the list sat behind a long list, and ConsolePort's
-- cursor fell into the list's wide rows when stepping from one far-apart
-- button to the other; neighbours of one column each step cleanly (Bo,
-- 25 Nov).
local LIST_Y = SELECT_Y - ROW_H - 8
-- Gap between the list's line and the scrolled list.
local LIST_GAP = 36
local LIST_W = FULL_W - 24
local PAIR_W = COL_W * 2 + GAP

local function colX(col) return MARGIN + (col - 1) * (COL_W + GAP) end

-- Blizzard's check box as a picture only, as its own finder draws it:
-- the button it belongs to is bigger (a whole line, a role icon), so the
-- cursor lands there, not on a small box. Hover lights the box from inside
-- (OnEnter, which ConsolePort's cursor fires too).
local function fakeCheck(owner, size)
    local box = owner:CreateTexture(nil, "ARTWORK")
    box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    box:SetSize(size, size)
    local check = owner:CreateTexture(nil, "OVERLAY")
    check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    check:SetAllPoints(box)
    local glow = owner:CreateTexture(nil, "OVERLAY", nil, 1)
    glow:SetTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
    glow:SetBlendMode("ADD")
    glow:SetAllPoints(box)
    glow:Hide()
    owner.box, owner.check = box, check
    owner:HookScript("OnEnter", function(self) glow:SetShown(self:IsEnabled()) end)
    owner:HookScript("OnLeave", function() glow:Hide() end)
    return box
end

-- Blizzard's settings dropdown with arrows, without its label (Bo picked it
-- from the Settings, 25 Nov). items() gives { text, value } at open time.
local function stepper(parent, col, y, defaultText, items, isSelected, select)
    local s = CreateFrame("Frame", nil, parent, "Metal2DropdownWithSteppersAndLabelTemplate")
    s.Label:Hide()
    s:SetSize(PAIR_W, ROW_H)
    s:SetPoint("TOPLEFT", colX(col), y)
    -- Room for the arrow buttons (26 wide) and their offsets on both sides.
    s.Dropdown:SetWidth(PAIR_W - 62)
    s.Dropdown:SetDefaultText(defaultText)
    s.Dropdown:SetupMenu(function(_, root)
        for _, item in ipairs(items()) do
            root:CreateRadio(item.text, isSelected, select, item.value)
        end
    end)
    return s
end

local function updateStepper(s, enabled)
    s.Dropdown:GenerateMenu()
    s:SetEnabled(enabled)
end

-- A line with a check box in front; the whole line is the button.
local function checkLine(parent, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    fakeCheck(b, 26):SetPoint("LEFT", -2, 0)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.label:SetPoint("LEFT", b.box, "RIGHT", 2, 0)
    return b
end

-- A role button as in Blizzard's finder: the round icon, its check box at
-- the lower left, its tooltip on hover. The four sit centred in the window.
local function roleButton(parent, index, atlas, background, tooltip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(ROLE_SIZE, ROLE_SIZE)
    local left = (WIDTH - ROLE_PITCH * 3 - ROLE_SIZE) / 2
    b:SetPoint("TOPLEFT", left + (index - 1) * ROLE_PITCH, TOP_Y)
    -- Disabled roles still explain themselves, as Blizzard's do.
    b:SetMotionScriptsWhileDisabled(true)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tooltip, nil, nil, nil, nil, true)
        if not self:IsEnabled() then
            GameTooltip:AddLine(CLASS_ROLE_NOT_RECOMMENDED, RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    if background then
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAtlas(background, true)
        bg:SetPoint("CENTER")
    end
    b.icon = b:CreateTexture(nil, "ARTWORK", nil, -1)
    b.icon:SetAtlas(atlas, true)
    b.icon:SetPoint("CENTER")
    fakeCheck(b, 24):SetPoint("BOTTOMLEFT", -5, -5)
    b:SetScript("OnClick", onClick)
    return b
end

local function setRole(b, checked, enabled)
    b.check:SetShown(checked and true or false)
    b:SetEnabled(enabled)
    b.icon:SetDesaturated(not enabled)
    b:SetAlpha(enabled and 1 or 0.5)
end

-- Blizzard's colours by level: grey below the player, red-orange above.
local function difficultyFont(row)
    local level = UnitLevel("player")
    if row.maxLevel ~= 0 and row.maxLevel < level then return LFGActivityEntryTrivial end
    if row.minLevel ~= 0 and row.minLevel > level then return LFGActivityEntryDifficult end
    return LFGActivityEntry
end

local function rolesFromButtons()
    return {
        tank = frame.roles.tank.selected or false,
        healer = frame.roles.healer.selected or false,
        dps = frame.roles.dps.selected or false,
    }
end

-- ConsolePort's cursor also picks a list row scrolled up out of sight but
-- for a sliver, instead of the controls above (Bo, 25 Nov). Rows above the
-- top hide once their middle is out of sight. Rows at the bottom stay: the
-- cursor scrolls down by reaching the partly visible one.
local function clipRows()
    local top = frame.scroll:GetVerticalScroll()
    for _, row in ipairs(frame.rows) do
        row.widget:SetShown(row.y + row.widget:GetHeight() / 2 >= top)
    end
end

local function post()
    local ids = selectedIDs()
    if #ids == 0 then return end
    -- Roles go to the server only here: SetRoles on every tap got throttled
    -- ("You are doing that too often") and GetRoles lags behind it.
    C_LFGListRoles.SetRoles(rolesFromButtons())
    db.activities[db.category] = ids
    if activeEntry() then
        C_LFGList.UpdateListing({ activityIDs = ids, newPlayerFriendly = db.newPlayerFriendly })
    else
        C_LFGList.CreateListing({
            activityIDs = ids,
            newPlayerFriendly = db.newPlayerFriendly,
            generalPlaystyle = db.playstyle,
        })
    end
end

local function buildActivityList(content)
    for _, row in ipairs(frame.rows or {}) do row.widget:Hide() end
    frame.rows = {}
    frame.rowPool = frame.rowPool or {}
    frame.headerPool = frame.headerPool or {}
    local usedRows, usedHeaders = 0, 0
    local selected = selectedSet()
    local y = 0
    local header
    for _, row in ipairs(activityRows(db.category, db.showAll, selected)) do
        if row.header then
            usedHeaders = usedHeaders + 1
            local h = frame.headerPool[usedHeaders]
            if not h then
                -- Blizzard's group line: ticks every activity of the group.
                h = checkLine(content, LIST_W, 26)
                h:SetScript("OnClick", function(self)
                    local all = self:AllSelected()
                    for _, child in ipairs(self.children) do child.selected = not all end
                    refresh()
                end)
                h.AllSelected = function(self)
                    for _, child in ipairs(self.children) do
                        if not child.selected then return false end
                    end
                    return #self.children > 0
                end
                frame.headerPool[usedHeaders] = h
            end
            h:SetPoint("TOPLEFT", 0, -y)
            h.label:SetText(row.header)
            h.children = {}
            h:Show()
            header = h
            frame.rows[#frame.rows + 1] = { widget = h, header = h, y = y }
            y = y + 26
        else
            usedRows = usedRows + 1
            local b = frame.rowPool[usedRows]
            if not b then
                b = checkLine(content, LIST_W, 22)
                -- The profession list's gold bar behind a ticked row.
                b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
                b.selectedTex:SetAtlas("Professions_Recipe_Active")
                b.selectedTex:SetAllPoints()
                b.level = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                b.level:SetPoint("RIGHT", -10, 0)
                b:SetScript("OnClick", function(self)
                    self.selected = not self.selected
                    refresh()
                end)
                frame.rowPool[usedRows] = b
            end
            -- Under a group line, indented like Blizzard's list.
            local indent = header and 20 or 0
            b:SetPoint("TOPLEFT", indent, -y)
            b:SetWidth(LIST_W - indent)
            b.label:SetText(row.name)
            b.level:SetText(levelText(row))
            b.label:SetFontObject(difficultyFont(row))
            b.level:SetFontObject(difficultyFont(row))
            if header then header.children[#header.children + 1] = b end
            b.selected = selected[row.id] or false
            b:Show()
            frame.rows[#frame.rows + 1] = { widget = b, line = b, id = row.id, y = y }
            y = y + 22
        end
    end
    content:SetHeight(math.max(y, 1))
    clipRows()
end

local function allRowsSelected()
    local any = false
    for _, row in ipairs(frame.rows) do
        if row.line then
            if not row.line.selected then return false end
            any = true
        end
    end
    return any
end

refresh = function()
    if not frame or not frame:IsShown() then return end
    local entry = activeEntry()
    local roles = rolesFromButtons()
    for _, b in pairs(frame.roles) do setRole(b, b.selected, b.available) end
    -- Category and play style are fixed once listed, as in Blizzard's finder.
    for _, s in ipairs({ frame.category, frame.playstyle }) do updateStepper(s, not entry) end
    setRole(frame.friendly, db.newPlayerFriendly, true)
    frame.myLevel.check:SetShown(not db.showAll)
    frame.selectAll.check:SetShown(allRowsSelected())
    for _, row in ipairs(frame.rows) do
        if row.line then
            local on = row.line.selected and true or false
            row.line.check:SetShown(on)
            if row.line.selectedTex then row.line.selectedTex:SetShown(on) end
        end
        if row.header then row.header.check:SetShown(row.header:AllSelected()) end
    end

    local ids = selectedIDs()
    local ready = #ids > 0 and rolesChosen(roles)
    frame.post:SetText(entry and "Update" or "List")
    frame.post:SetEnabled(ready and true or false)
    frame.delist:SetEnabled(entry and true or false)
    local listed = entry and true or false
    if frame.eyeListed ~= listed then
        frame.eyeListed = listed
        frame.eye:SetStaticMode(not listed)
        if listed then frame.eye:StartInitialAnimation() else frame.eye:StopAnimating() end
    end
    -- Whether Rally is listed shows in the eye and the button's name; what
    -- is missing shows in the grey button's tooltip, as in Blizzard's finder.
    if not rolesChosen(roles) then
        frame.post.hint = "Pick a role"
    elseif #ids == 0 then
        frame.post.hint = "Tick an activity"
    else
        frame.post.hint = nil
    end
end


local function rebuild()
    if not frame or not frame:IsShown() then return end
    local cats = categories()
    local valid = false
    for _, c in ipairs(cats) do if c.id == db.category then valid = true end end
    local entry = activeEntry()
    if entry and entry.activityIDs and entry.activityIDs[1] then
        local info = C_LFGList.GetActivityInfoTable(entry.activityIDs[1])
        if info and info.categoryID then db.category, valid = info.categoryID, true end
    end
    if not valid then db.category = cats[1] and cats[1].id end

    frame.cats = cats
    for _, c in ipairs(cats) do
        if c.id == db.category then frame.categoryName = c.name end
    end

    if db.category then buildActivityList(frame.scroll:GetScrollChild()) end
    refresh()
end

local ROLE_ID = { tank = "TANK", healer = "HEALER", dps = "DAMAGER" }
local ROLE_ATLAS = { tank = "UI-LFG-RoleIcon-Tank", healer = "UI-LFG-RoleIcon-Healer", dps = "UI-LFG-RoleIcon-DPS" }

local function createFrame()
    -- Blizzard's portrait frame, as the group finder uses it.
    local f = CreateFrame("Frame", "BoRallyFrame", UIParent, "PortraitFrameTemplate")
    frame = f
    f:SetSize(WIDTH, 600)
    f:EnableMouse(true)
    -- A UI panel like Blizzard's finder: the panel manager places it on the
    -- left beside other open windows and closes it on Escape. The layout
    -- sits on Rally's own frame as attributes; Blizzard's UIPanelWindows
    -- table stays untouched, since writing to it would taint it.
    f:SetAttribute("UIPanelLayout-defined", true)
    f:SetAttribute("UIPanelLayout-area", "left")
    f:SetAttribute("UIPanelLayout-pushable", 7)
    f:SetAttribute("UIPanelLayout-whileDead", true)
    f:SetTitle("Rally")
    -- Blizzard's finder art: the role band, then an inset with the finder's
    -- background and a divider where they meet (same atlases and places).
    local band = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    band:SetAtlas("groupfinder-roles-background")
    band:SetPoint("TOPLEFT", 2, -25)
    band:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, ROLES_BOTTOM)
    local insetBg = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    insetBg:SetAtlas("groupfinder-background")
    insetBg:SetPoint("TOPLEFT", 6, INSET_TOP - 3)
    insetBg:SetPoint("BOTTOMRIGHT", -5, 6)
    local insetBorder = f:CreateTexture(nil, "BORDER")
    insetBorder:SetAtlas("common-insideframe")
    insetBorder:SetPoint("TOPLEFT", 4, INSET_TOP - 1)
    insetBorder:SetPoint("BOTTOMRIGHT", -4, 3)
    -- The divider atlas is upright; Blizzard turns it by 90 degrees in XML.
    -- Turned here through the texture coordinates, which needs no region
    -- rotation, on its own frame above everything as in Blizzard's finder.
    local dividerInfo = C_Texture.GetAtlasInfo("common-framedivider")
    if dividerInfo then
        local holder = CreateFrame("Frame", nil, f)
        holder:SetFrameLevel(f:GetFrameLevel() + 50)
        holder:SetSize(WIDTH - 4, 11)
        holder:SetPoint("CENTER", f, "TOP", 0, INSET_TOP)
        local divider = holder:CreateTexture(nil, "OVERLAY")
        divider:SetAllPoints()
        divider:SetTexture(dividerInfo.file)
        local l, r = dividerInfo.leftTexCoord, dividerInfo.rightTexCoord
        local t, b = dividerInfo.topTexCoord, dividerInfo.bottomTexCoord
        -- Upper left, lower left, upper right, lower right: the source's
        -- top edge becomes the left edge.
        divider:SetTexCoord(r, t, l, t, r, b, l, b)
    end
    -- Blizzard's finder eye as portrait: still while not listed, it looks
    -- around once listed. Same size and place as in its finder.
    f:SetPortraitShown(false)
    -- Only the animation, not Blizzard's hover and click: a mouse-enabled
    -- eye would be one more stop for ConsolePort's cursor.
    f.eye = CreateFrame("Frame", nil, f, "LFGEyeBigTemplate")
    f.eye:SetSize(64, 64)
    f.eye:SetPoint("CENTER", f, "TOPLEFT", 25, -22)
    f.eye:SetFrameLevel(f:GetFrameLevel() + 10)
    f.eye:EnableMouse(false)
    f.eye:OnLoad()
    f.eye:SetScript("OnUpdate", f.eye.OnUpdate)
    f.eye:Show()

    -- Roles with Blizzard's role icons; the class decides which are open.
    local canTank, canHeal, canDps = UnitGetAvailableRoles("player")
    local available = { tank = canTank, healer = canHeal, dps = canDps }
    f.roles = {}
    for i, key in ipairs({ "tank", "healer", "dps" }) do
        local b = roleButton(f, i, ROLE_ATLAS[key], ROLE_ATLAS[key] .. "-Background",
            _G["ROLE_DESCRIPTION_" .. ROLE_ID[key]], function(self)
            self.selected = not self.selected
            refresh()
        end)
        b.available = available[key] and true or false
        f.roles[key] = b
    end

    -- Newcomers welcome: Blizzard's green flag with the newcomer badge, the
    -- flag meaning "I lead the way", not "I am new".
    f.friendly = roleButton(f, 4, "UI-LFG-RoleIcon-Leader", nil,
        LFG_LIST_NEW_PLAYER_FRIENDLY_TOOLTIP, function()
        db.newPlayerFriendly = not db.newPlayerFriendly
        refresh()
    end)
    local badge = f.friendly:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetAtlas("newplayerchat-chaticon-newcomer")
    badge:SetSize(20, 20)
    badge:SetPoint("TOPRIGHT", 4, 4)

    -- Category first, as in Blizzard's finder: it decides the list below.
    f.category = stepper(f, 1, SELECT_Y, "Category",
        function()
            local items = {}
            for _, c in ipairs(f.cats or {}) do items[#items + 1] = { text = c.name, value = c.id } end
            return items
        end,
        function(id) return id == db.category end,
        function(id)
            db.category = id
            for _, c in ipairs(f.cats or {}) do
                if c.id == id then f.categoryName = c.name end
            end
            buildActivityList(f.scroll:GetScrollChild())
            refresh()
        end)
    f.playstyle = stepper(f, 3, SELECT_Y, "Play style",
        function()
            local items = {}
            for _, p in ipairs(PLAYSTYLES) do items[#items + 1] = { text = playstyleName(p), value = p.value } end
            return items
        end,
        function(value) return value == db.playstyle end,
        function(value)
            db.playstyle = value
            refresh()
        end)

    -- "Select all" ticks every activity; "My level" is the level filter,
    -- ticked by default as Blizzard filters by default.
    f.selectAll = checkLine(f, COL_W, 26)
    f.selectAll:SetPoint("TOPLEFT", colX(1), LIST_Y)
    f.selectAll.label:SetText("Select all")
    f.selectAll:SetScript("OnClick", function()
        local all = allRowsSelected()
        for _, row in ipairs(f.rows) do
            if row.line then row.line.selected = not all end
        end
        refresh()
    end)
    f.myLevel = checkLine(f, COL_W, 26)
    f.myLevel:SetPoint("TOPLEFT", colX(2), LIST_Y)
    f.myLevel.label:SetText("My level")
    f.myLevel:SetScript("OnClick", function()
        db.showAll = not db.showAll
        buildActivityList(f.scroll:GetScrollChild())
        refresh()
    end)

    f.rows = {}

    f.scroll = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", MARGIN, LIST_Y - LIST_GAP)
    f.scroll:SetPoint("BOTTOMRIGHT", -MARGIN - 24, 12)
    -- The template hangs its bar outside the frame; keep it inside.
    if f.scroll.ScrollBar then
        f.scroll.ScrollBar:ClearAllPoints()
        f.scroll.ScrollBar:SetPoint("TOPLEFT", f.scroll, "TOPRIGHT", 8, 0)
        f.scroll.ScrollBar:SetPoint("BOTTOMLEFT", f.scroll, "BOTTOMRIGHT", 8, 0)
    end
    f.scroll:HookScript("OnVerticalScroll", clipRows)
    f.scroll:HookScript("OnSizeChanged", clipRows)
    local content = CreateFrame("Frame", nil, f.scroll)
    content:SetSize(LIST_W, 1)
    f.scroll:SetScrollChild(content)

    -- Blizzard's red panel buttons, as in its own finder.
    local function panelButton(col, text, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        -- Side by side in columns 3 and 4: close neighbours, so stepping
        -- left and right goes from button to button, not into the rows
        -- above and below. Blizzard's height, a column's width plus a bit.
        b:SetSize(COL_W + 4, 28)
        b:SetPoint("LEFT", f, "TOPLEFT", colX(col) - 2, LIST_Y - 13)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    f.delist = panelButton(3, "Delist", function() C_LFGList.RemoveListing() end)
    f.post = panelButton(4, "List", post)
    f.post:SetMotionScriptsWhileDisabled(true)
    f.post:SetScript("OnEnter", function(self)
        if self:IsEnabled() or not self.hint then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.hint, 1, 1, 1)
        GameTooltip:Show()
    end)
    f.post:SetScript("OnLeave", GameTooltip_Hide)

    -- Blizzard's finder plays the character window's sounds.
    f:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    f:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        local saved = C_LFGListRoles.GetRoles() or {}
        for key, b in pairs(f.roles) do b.selected = b.available and saved[key] or false end
        C_LFGList.RequestAvailableActivities()
        rebuild()
    end)
    if ConsolePort and ConsolePort.AddInterfaceCursorFrame then
        ConsolePort:AddInterfaceCursorFrame(f)
    end
end

function BoRally_Toggle()
    if not db then return end
    if not frame then createFrame() frame:Hide() end
    if frame:IsShown() then HideUIPanel(frame) else ShowUIPanel(frame) end
end

BINDING_NAME_BORALLY_TOGGLE = "Open or close Rally"
SLASH_BORALLY1 = "/rally"
SlashCmdList.BORALLY = BoRally_Toggle

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
events:RegisterEvent("LFG_LIST_AVAILABILITY_UPDATE")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name ~= "Bo_Rally" then return end
        BoRallyDB = BoRallyDB or {}
        db = BoRallyDB
        db.activities = db.activities or {}
        if db.newPlayerFriendly == nil then db.newPlayerFriendly = false end
        -- Blizzard asks for a play style every time; Rally starts with the
        -- first one (Bo, 25 Nov), so the arrows always have a value to step.
        db.playstyle = db.playstyle or PLAYSTYLES[1].value
    elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
        refresh()
    else
        rebuild()
    end
end)
