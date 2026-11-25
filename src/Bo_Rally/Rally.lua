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

-- A tick list (the listing's activities, the browser's Edit) is a table
-- with its scroll frame, its rows and pools, and onChange, called after
-- every tick.
local function tickedIDs(list)
    local ids = {}
    for _, row in ipairs(list.rows) do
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
-- The action row's buttons end 27 below LIST_Y; the scroll line sits 8
-- below them and the list as far below the line, the gap used between
-- the other rows.
local LINE_Y = LIST_Y - 35
local LIST_GAP = 44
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
local function clipRows(scroll, rows)
    local top = scroll:GetVerticalScroll()
    for _, row in ipairs(rows) do
        row.widget:SetShown(row.y + row.widget:GetHeight() / 2 >= top)
    end
end

-- Blizzard's red panel buttons, as in its own finder.
local function panelButton(parent, col, centerY, text, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    -- Side by side in columns 3 and 4: close neighbours, so stepping
    -- left and right goes from button to button, not into the rows
    -- above and below. Blizzard's height, a column's width plus a bit.
    b:SetSize(COL_W + 4, 28)
    b:SetPoint("LEFT", parent, "TOPLEFT", colX(col) - 2, centerY)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- A scrolled list from topY down to the window's bottom.
local function listScroll(parent, topY)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", MARGIN, topY)
    scroll:SetPoint("BOTTOMRIGHT", -MARGIN - 24, 12)
    -- The template hangs its bar outside the frame; keep it inside.
    if scroll.ScrollBar then
        scroll.ScrollBar:ClearAllPoints()
        scroll.ScrollBar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, 0)
        scroll.ScrollBar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 0)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(LIST_W, 1)
    scroll:SetScrollChild(content)
    return scroll, content
end

local function post()
    local ids = tickedIDs(frame)
    if #ids == 0 then return end
    -- Roles go to the server only here: SetRoles on every tap got throttled
    -- ("You are doing that too often") and GetRoles lags behind it.
    C_LFGListRoles.SetRoles(rolesFromButtons())
    db.activities[db.category] = ids
    -- The browser looks for what I list (Bo, 25 Nov).
    db.browse.category, db.browse.pick = db.category, "listing"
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

local function buildTickList(list, categoryID, showAll, selected)
    local content = list.scroll:GetScrollChild()
    for _, row in ipairs(list.rows or {}) do row.widget:Hide() end
    list.rows = {}
    list.rowPool = list.rowPool or {}
    list.headerPool = list.headerPool or {}
    local usedRows, usedHeaders = 0, 0
    local y = 0
    local header
    for _, row in ipairs(activityRows(categoryID, showAll, selected)) do
        if row.header then
            usedHeaders = usedHeaders + 1
            local h = list.headerPool[usedHeaders]
            if not h then
                -- Blizzard's group line: ticks every activity of the group.
                h = checkLine(content, LIST_W, 26)
                h:SetScript("OnClick", function(self)
                    local all = self:AllSelected()
                    for _, child in ipairs(self.children) do child.selected = not all end
                    list.onChange()
                end)
                h.AllSelected = function(self)
                    for _, child in ipairs(self.children) do
                        if not child.selected then return false end
                    end
                    return #self.children > 0
                end
                list.headerPool[usedHeaders] = h
            end
            h:SetPoint("TOPLEFT", 0, -y)
            h.label:SetText(row.header)
            h.children = {}
            h:Show()
            header = h
            list.rows[#list.rows + 1] = { widget = h, header = h, y = y }
            y = y + 26
        else
            usedRows = usedRows + 1
            local b = list.rowPool[usedRows]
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
                    list.onChange()
                end)
                list.rowPool[usedRows] = b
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
            list.rows[#list.rows + 1] = { widget = b, line = b, id = row.id, y = y }
            y = y + 22
        end
    end
    content:SetHeight(math.max(y, 1))
    clipRows(list.scroll, list.rows)
end

local function allTicked(list)
    local any = false
    for _, row in ipairs(list.rows) do
        if row.line then
            if not row.line.selected then return false end
            any = true
        end
    end
    return any
end

local function paintTicks(list)
    for _, row in ipairs(list.rows) do
        if row.line then
            local on = row.line.selected and true or false
            row.line.check:SetShown(on)
            if row.line.selectedTex then row.line.selectedTex:SetShown(on) end
        end
        if row.header then row.header.check:SetShown(row.header:AllSelected()) end
    end
end

refresh = function()
    if not frame or not frame:IsShown() then return end
    -- The eye shows the listing on both tabs.
    local listed = activeEntry() and true or false
    if frame.eyeListed ~= listed then
        frame.eyeListed = listed
        frame.eye:SetStaticMode(not listed)
        if listed then frame.eye:StartInitialAnimation() else frame.eye:StopAnimating() end
    end
    if not frame.listing:IsShown() then return end
    local entry = activeEntry()
    local roles = rolesFromButtons()
    for _, b in pairs(frame.roles) do setRole(b, b.selected, b.available) end
    -- Category and play style are fixed once listed, as in Blizzard's finder.
    for _, s in ipairs({ frame.category, frame.playstyle }) do updateStepper(s, not entry) end
    setRole(frame.friendly, db.newPlayerFriendly, true)
    frame.myLevel.check:SetShown(not db.showAll)
    frame.selectAll.check:SetShown(allTicked(frame))
    paintTicks(frame)

    local ids = tickedIDs(frame)
    local ready = #ids > 0 and rolesChosen(roles)
    frame.post:SetText(entry and "Update" or "List")
    frame.post:SetEnabled(ready and true or false)
    frame.delist:SetEnabled(entry and true or false)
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
    if not frame or not frame:IsShown() or not frame.listing:IsShown() then return end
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

    if db.category then buildTickList(frame, db.category, db.showAll, selectedSet()) end
    refresh()
end

-- Group browser: Blizzard's result rows and tooltip in Rally's own frame,
-- with Rally's steppers as the search form. The row templates come from
-- Blizzard's finder, but their own scripts reach into Blizzard's browse
-- frame (its selection, its filter dropdown, its delist button), so Rally
-- replaces them and fills the rows itself; nothing here writes to
-- Blizzard's frames except its result tooltip, which only displays.

local BROWSER_ADDON = "Blizzard_GroupFinder_VanillaStyle"
-- The form starts below the portrait eye, which reaches down to about -54.
local B_INSET_TOP = -58
local B_ROW1_Y = B_INSET_TOP - 10
local B_ROW2_Y = B_ROW1_Y - ROW_H - 8
local B_LINE_Y = B_ROW2_Y - ROW_H - 8
local B_LIST_Y = B_LINE_Y - 9
-- Opening the browser searches again only if the last search is older.
local SEARCH_FRESH = 30
local DELISTED_COLOR = { r = 0.3, g = 0.3, b = 0.3 }
local ANY_STYLE = 0

-- The community's own short names where the initials differ.
-- TODO(feat): names only, English client; add Forever's dungeons once
-- Bo knows how players call them.
local ABBREVIATIONS = {
    ["Ragefire Chasm"] = "RFC", ["Shadowfang Keep"] = "SFK",
    ["Blackfathom Deeps"] = "BFD", ["Gnomeregan"] = "Gnomer",
    ["Razorfen Kraul"] = "RFK", ["Razorfen Downs"] = "RFD",
    ["Uldaman"] = "Ulda", ["Zul'Farrak"] = "ZF", ["Maraudon"] = "Mara",
    ["Blackrock Depths"] = "BRD", ["Stratholme"] = "Strat",
    ["Scholomance"] = "Scholo",
    -- Dire Maul's wings come out as DME, DMW and DMN, so the plain DM stays
    -- free for the Deadmines, as players use it.
    ["Deadmines"] = "DM", ["The Deadmines"] = "DM",
    ["Lower Blackrock Spire"] = "LBRS", ["Upper Blackrock Spire"] = "UBRS",
}

local function abbreviation(name)
    if ABBREVIATIONS[name] then return ABBREVIATIONS[name] end
    local out = {}
    for word in name:gmatch("[^%s%-]+") do
        local lower = word:lower()
        if lower == "of" then
            out[#out + 1] = "o"
        elseif lower ~= "the" then
            out[#out + 1] = word:sub(1, 1):upper()
        end
    end
    return table.concat(out)
end

local function activityName(id)
    local info = C_LFGList.GetActivityInfoTable(id)
    if not info then return "" end
    return info.shortName ~= "" and info.shortName or info.fullName
end

-- A set of activities as the stepper shows it: the short names while they
-- fit, the count otherwise (Bo, 25 Nov).
local function setText(ids)
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = abbreviation(activityName(id)) end
    local text = table.concat(names, ", ")
    if #text > 18 then return #ids .. " dungeons" end
    return text
end

local function levelActivities(categoryID)
    local list = {}
    if not categoryID then return list end
    for _, row in ipairs(activityRows(categoryID, false, {})) do
        if row.id then list[#list + 1] = row end
    end
    return list
end

local function listingCategory(entry)
    local info = entry and entry.activityIDs and entry.activityIDs[1]
        and C_LFGList.GetActivityInfoTable(entry.activityIDs[1])
    return info and info.categoryID
end

-- What the dungeon stepper stands for: the listing, the last own choice,
-- everything at my level, or one activity.
local function pickIDs()
    local pick = db.browse.pick
    if pick == "listing" then
        local entry = activeEntry()
        return entry and entry.activityIDs or {}
    elseif pick == "custom" then
        return db.browse.custom and db.browse.custom.ids or {}
    elseif type(pick) == "number" then
        return { pick }
    end
    local ids = {}
    for _, a in ipairs(levelActivities(db.browse.category)) do ids[#ids + 1] = a.id end
    return ids
end

local function pickItems()
    local items = {}
    if activeEntry() then items[#items + 1] = { text = "My listing", value = "listing" } end
    -- The last Edit choice belongs to the category it was made in.
    local custom = db.browse.custom
    if custom and custom.category == db.browse.category and #custom.ids > 0 then
        items[#items + 1] = { text = setText(custom.ids), value = "custom" }
    end
    items[#items + 1] = { text = "My level", value = "level" }
    for _, a in ipairs(levelActivities(db.browse.category)) do
        items[#items + 1] = { text = a.name, value = a.id }
    end
    return items
end

local layoutResults

local function search()
    local b = frame.browser
    local ids = pickIDs()
    if #ids == 0 or not db.browse.category then
        b.searching, b.failed, b.blocked, b.searchedAt = false, false, false, nil
        layoutResults()
        return
    end
    b.searching, b.failed, b.blocked, b.stale, b.searchedAt = true, false, false, false, GetTime()
    -- Same arguments as Blizzard's own search button.
    C_LFGList.Search(db.browse.category, 0, 0, nil, false, nil, ids)
    layoutResults()
end

-- Search needs a hardware event: a click on a stepper's arrow or a button
-- has one, a pick in the opened dropdown list does not when ConsolePort
-- clicks it (ADDON_ACTION_BLOCKED, 25 Nov). Changes from the list only
-- mark the results as stale until Refresh.
local function searchIfClicked()
    local b = frame.browser
    if b.arrowClick then
        search()
    else
        b.stale = true
        layoutResults()
    end
end

-- Blizzard's row update, without its browse frame: the activity shown is
-- the one matching my listing, as in Blizzard's finder.
local function updateEntry(w)
    local info = C_LFGList.GetSearchResultInfo(w.resultID)
    if not info then w:Hide() return end
    local isSolo = info.numMembers == 1
    local soloRoles
    if isSolo then
        w.PartyIcon:Hide()
        w.ClassIcon:Show()
        w.Level:Show()
        local member = C_LFGList.GetSearchResultPlayerInfo(w.resultID, 1)
        if member and member.classFilename and member.level then
            w.Level:SetText(LEVEL_ABBR .. " " .. member.level)
            w.ClassIcon:SetAtlas("groupfinder-icon-class-" .. member.classFilename:lower(), false)
        else
            w.Level:Hide()
            w.ClassIcon:Hide()
        end
        w.Name:SetPoint("TOPLEFT", w.PartyIcon, "TOPLEFT", w.NameSoloOffsetX, w.NameSoloOffsetY)
        w.NewPlayerFriendlyIcon:SetPoint("LEFT", w.ClassIcon, "RIGHT", 2, 0)
        soloRoles = member and member.lfgRoles
    else
        w.PartyIcon:Show()
        w.Level:Hide()
        w.ClassIcon:Hide()
        w.Name:SetPoint("TOPLEFT", w.PartyIcon, "TOPRIGHT", w.NameGroupOffsetX, w.NameGroupOffsetY)
        w.NewPlayerFriendlyIcon:SetPoint("LEFT", w.DiscordIcon or w.Name, "RIGHT", 2, 0)
    end

    local entry = activeEntry()
    local matching = {}
    for _, id in ipairs(entry and entry.activityIDs or {}) do
        if tContains(info.activityIDs, id) then matching[#matching + 1] = id end
    end
    local shown = #matching > 0 and matching or info.activityIDs
    local activityText
    if info.hasSelf then
        activityText = LFG_SELF_LISTING
    elseif #shown == 1 then
        activityText = activityName(shown[1])
    else
        local format = #matching > 0 and LFGBROWSE_ACTIVITY_MATCHING_COUNT or LFGBROWSE_ACTIVITY_COUNT
        activityText = string.format(format, #shown)
    end

    local leader = C_LFGList.GetSearchResultLeaderInfo(w.resultID)
    local nameColor = leader and leader.classFilename and RAID_CLASS_COLORS[leader.classFilename]
        or NORMAL_FONT_COLOR
    local levelColor, activityColor = GRAY_FONT_COLOR, GRAY_FONT_COLOR
    if info.isDelisted then
        nameColor, levelColor, activityColor = DELISTED_COLOR, DELISTED_COLOR, DELISTED_COLOR
    elseif info.hasSelf then
        activityColor = LIGHTGREEN_FONT_COLOR
    elseif #matching > 0 then
        activityColor = BRIGHTBLUE_FONT_COLOR
    end

    w.Name:SetWidth(0)
    w.Name:SetText(info.leaderName or "")
    w.Name:SetTextColor(nameColor.r, nameColor.g, nameColor.b)
    local nameMaxWidth = w.NameMaxWidth
    if w.DiscordIcon then
        local discord = info.voiceMode == Enum.LFGEntryVoiceMode.Discord
        w.DiscordIcon:SetShown(discord)
        w.DiscordIcon:SetDesaturated(info.isDelisted)
        if discord then
            nameMaxWidth = nameMaxWidth - w.DiscordIcon:GetWidth() - 4
            w.Level:SetPoint("BOTTOMLEFT", w.DiscordIcon, "BOTTOMRIGHT", 4, 0)
        else
            w.Level:SetPoint("BOTTOMLEFT", w.Name, "BOTTOMRIGHT", 4, 0)
        end
    end
    w.Level:SetTextColor(levelColor.r, levelColor.g, levelColor.b)
    w.ClassIcon:SetDesaturated(info.isDelisted)
    w.ActivityName:SetText(activityText)
    w.ActivityName:SetTextColor(activityColor.r, activityColor.g, activityColor.b)
    if w.PlaystyleLabel then
        w.PlaystyleLabel:SetText(info.generalPlaystyle and GetGeneralPlaystyleString(info.generalPlaystyle) or "")
    end
    w.NewPlayerFriendlyIcon:SetShown(info.newPlayerFriendly and true or false)
    if info.newPlayerFriendly then
        nameMaxWidth = nameMaxWidth - w.NewPlayerFriendlyIcon:GetWidth() - 1
    end
    w.NewPlayerFriendlyIcon:SetDesaturated(info.isDelisted)
    if w.Name:GetWidth() > nameMaxWidth then w.Name:SetWidth(nameMaxWidth) end

    local counts = C_LFGList.GetSearchResultMemberCounts(w.resultID)
    local displayType, maxPlayers = LFGBrowseUtil_GetBestDisplayTypeForActivityIDs(info.activityIDs)
    LFGBrowseGroupDataDisplay_Update(w.DataDisplay, displayType, maxPlayers, counts,
        info.isDelisted, isSolo, soloRoles, info.comment, info.hasSelf)
end

-- A row's actions in a menu of Rally's own: whisper the leader, invite a
-- player. A menu, not an action on the row itself, so a press on the
-- controller never invites by accident.
local function entryMenu(w)
    local info = C_LFGList.GetSearchResultInfo(w.resultID)
    if not info or info.isDelisted or info.hasSelf or not info.leaderName then return end
    local name = info.leaderName
    MenuUtil.CreateContextMenu(w, function(_, root)
        root:CreateTitle(name)
        root:CreateButton(WHISPER, function() ChatFrameUtil.SendTell(name) end)
        local canInvite = not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
        if info.numMembers == 1 and canInvite then
            root:CreateButton(INVITE, function() C_PartyInfo.InviteUnit(name) end)
        end
    end)
end

local function initEntry(w)
    -- Rally's frame has its own Delist button; the row's small one would
    -- be one more stop for the cursor and calls into Blizzard's frames.
    w.DataDisplay.showDelistButton = false
    w:SetScript("OnEvent", function(self, event, id)
        if event == "LFG_LIST_SEARCH_RESULT_UPDATED" and id == self.resultID then updateEntry(self) end
    end)
    w:SetScript("OnClick", entryMenu)
    w:SetScript("OnEnter", function(self)
        local tip = LFGBrowseSearchEntryTooltip
        if tip then
            LFGBrowseSearchEntryTooltip_UpdateAndShow(tip, self.resultID)
            tip:ClearAllPoints()
            tip:SetPoint("TOPLEFT", self, "TOPRIGHT", 8, 38)
        end
        self.Highlight:Show()
    end)
    w:SetScript("OnLeave", function(self)
        if LFGBrowseSearchEntryTooltip then LFGBrowseSearchEntryTooltip:Hide() end
        self.Highlight:Hide()
    end)
end

local TEMPLATES = {
    own = "LFGBrowseSearchEntryTemplate",
    entry = "LFGBrowseNestedSearchEntryTemplate",
    header = "LFGBrowseSearchEntryGroupingTemplate",
}

local function acquire(b, kind)
    local pool = b.pools[kind]
    b.used[kind] = b.used[kind] + 1
    local w = pool[b.used[kind]]
    if not w then
        w = CreateFrame("Button", nil, b.content, TEMPLATES[kind])
        pool[b.used[kind]] = w
        if kind == "header" then
            w:SetScript("OnClick", function(self)
                b.collapsed[self.key] = not b.collapsed[self.key]
                layoutResults()
            end)
        else
            initEntry(w)
        end
    end
    w:ClearAllPoints()
    w:SetWidth(LIST_W)
    return w
end

-- Results as in Blizzard's finder: my own listing on top, then groups and
-- players in collapsible sections, in Blizzard's order. The play style is
-- filtered here: the search itself has no such filter.
local function sortedResults()
    local _, results = C_LFGList.GetFilteredSearchResults()
    results = results or {}
    LFGBrowseUtil_SortSearchResults(results)
    local own, groups, players = {}, {}, {}
    for _, id in ipairs(results) do
        local info = C_LFGList.GetSearchResultInfo(id)
        if info then
            if info.hasSelf then
                own[#own + 1] = id
            elseif db.browse.playstyle == ANY_STYLE or info.generalPlaystyle == db.browse.playstyle then
                if info.numMembers <= 1 then players[#players + 1] = id else groups[#groups + 1] = id end
            end
        end
    end
    return own, groups, players
end

layoutResults = function()
    local b = frame and frame.browser
    if not b or not b:IsShown() then return end
    for kind, pool in pairs(b.pools) do
        b.used[kind] = 0
        for _, w in ipairs(pool) do w:Hide() end
    end
    b.rows = {}
    local y = 0
    local function place(w, height)
        w:SetPoint("TOPLEFT", 0, -y)
        w:Show()
        b.rows[#b.rows + 1] = { widget = w, y = y }
        y = y + height
    end
    local function entries(kind, ids, height)
        for _, id in ipairs(ids) do
            local w = acquire(b, kind)
            w.resultID = id
            place(w, height)
            updateEntry(w)
        end
    end

    local status
    if b.stale then
        status = "Press Refresh to search"
    elseif b.searching then
        status = SEARCHING or "Searching..."
    elseif b.blocked then
        status = "Search blocked, press Refresh"
    elseif b.failed then
        status = LFG_LIST_SEARCH_FAILED
    elseif b.searchedAt then
        local own, groups, players = sortedResults()
        entries("own", own, 52)
        local sections = { { key = "groups", label = LFG_LIST_CATEGORY_GROUPS, ids = groups },
            { key = "players", label = LFG_LIST_CATEGORY_SOLO_PLAYERS, ids = players } }
        -- Blizzard's order: in a group, players first; alone, groups first.
        if IsInGroup() then sections[1], sections[2] = sections[2], sections[1] end
        for _, section in ipairs(sections) do
            if #section.ids > 0 then
                local h = acquire(b, "header")
                h.key = section.key
                h.CategoryLabel:SetText(section.label .. " (" .. #section.ids .. ")")
                h.ExpandIcon:SetShown(b.collapsed[section.key] and true or false)
                h.CollapseIcon:SetShown(not b.collapsed[section.key])
                place(h, 36)
                if not b.collapsed[section.key] then entries("entry", section.ids, 72) end
            end
        end
        if #own + #groups + #players == 0 then status = LFG_LIST_NO_RESULTS_FOUND end
    end
    b.status:SetText(status or "")
    b.content:SetHeight(math.max(y, 1))
    clipRows(b.scroll, b.rows)
end

local function browserRefresh()
    local b = frame and frame.browser
    if not b or not b:IsShown() then return end
    if db.browse.pick == "listing" and not activeEntry() then db.browse.pick = "level" end
    local custom = db.browse.custom
    if db.browse.pick == "custom" and not (custom and custom.category == db.browse.category) then
        db.browse.pick = "level"
    end
    for _, s in ipairs({ b.category, b.playstyle, b.pick }) do updateStepper(s, true) end
end

-- Edit: the listing's tick list in place of the results; Search makes
-- the ticked activities the dungeon stepper's own entry.
local function editRefresh()
    local b = frame.browser
    local list = b.editList
    paintTicks(list)
    b.selectAll.check:SetShown(allTicked(list))
    b.myLevel.check:SetShown(not b.editShowAll)
    b.search:SetEnabled(#tickedIDs(list) > 0)
end

local function buildEdit(selected)
    local b = frame.browser
    buildTickList(b.editList, db.browse.category, b.editShowAll, selected)
    editRefresh()
end

local function setEditing(on)
    local b = frame.browser
    b.editing = on
    for _, w in ipairs({ b.pick, b.edit, b.refresh, b.scroll, b.status }) do w:SetShown(not on) end
    for _, w in ipairs({ b.selectAll, b.myLevel, b.cancel, b.search, b.editList.scroll }) do w:SetShown(on) end
    if on then
        local selected = {}
        for _, id in ipairs(pickIDs()) do selected[id] = true end
        b.editShowAll = false
        buildEdit(selected)
    end
end

local function createBrowser(f)
    if not C_AddOns.IsAddOnLoaded(BROWSER_ADDON) then
        -- Loads Blizzard's finder for its templates and helpers; Blizzard's
        -- own code in it still runs as Blizzard's (inferred).
        C_AddOns.LoadAddOn(BROWSER_ADDON)
    end
    local b = CreateFrame("Frame", nil, f)
    f.browser = b
    b:SetAllPoints()
    b.pools = { own = {}, entry = {}, header = {} }
    b.used = { own = 0, entry = 0, header = 0 }
    b.collapsed = {}
    b.rows = {}

    b.category = stepper(b, 1, B_ROW1_Y, "Category",
        function()
            local items = {}
            for _, c in ipairs(categories()) do items[#items + 1] = { text = c.name, value = c.id } end
            return items
        end,
        function(id) return id == db.browse.category end,
        function(id)
            db.browse.category = id
            db.browse.pick = "level"
            browserRefresh()
            if b.editing then buildEdit({}) else searchIfClicked() end
        end)
    b.playstyle = stepper(b, 3, B_ROW1_Y, "Play style",
        function()
            local items = { { text = "Any style", value = ANY_STYLE } }
            for _, p in ipairs(PLAYSTYLES) do items[#items + 1] = { text = playstyleName(p), value = p.value } end
            return items
        end,
        function(value) return value == db.browse.playstyle end,
        function(value)
            db.browse.playstyle = value
            layoutResults()
        end)
    b.pick = stepper(b, 1, B_ROW2_Y, "Dungeons", pickItems,
        function(value) return value == db.browse.pick end,
        function(value)
            if value == "listing" then
                db.browse.category = listingCategory(activeEntry()) or db.browse.category
            end
            db.browse.pick = value
            browserRefresh()
            searchIfClicked()
        end)

    for _, s in ipairs({ b.category, b.pick }) do
        for _, arrow in ipairs({ s.IncrementButton, s.DecrementButton }) do
            arrow:HookScript("PreClick", function() b.arrowClick = true end)
            arrow:HookScript("PostClick", function() b.arrowClick = false end)
        end
    end

    b.edit = panelButton(b, 3, B_ROW2_Y - ROW_H / 2, "Edit", function() setEditing(true) end)

    -- Edit's row: the listing's "Select all" and "My level", then Cancel
    -- and Search in the buttons' places.
    b.selectAll = checkLine(b, COL_W, 26)
    b.selectAll:SetPoint("LEFT", b, "TOPLEFT", colX(1), B_ROW2_Y - ROW_H / 2)
    b.selectAll.label:SetText("Select all")
    b.selectAll:SetScript("OnClick", function()
        local all = allTicked(b.editList)
        for _, row in ipairs(b.editList.rows) do
            if row.line then row.line.selected = not all end
        end
        editRefresh()
    end)
    b.myLevel = checkLine(b, COL_W, 26)
    b.myLevel:SetPoint("LEFT", b, "TOPLEFT", colX(2), B_ROW2_Y - ROW_H / 2)
    b.myLevel.label:SetText("My level")
    b.myLevel:SetScript("OnClick", function()
        local selected = {}
        for _, id in ipairs(tickedIDs(b.editList)) do selected[id] = true end
        b.editShowAll = not b.editShowAll
        buildEdit(selected)
    end)
    b.cancel = panelButton(b, 3, B_ROW2_Y - ROW_H / 2, CANCEL or "Cancel", function() setEditing(false) end)
    b.search = panelButton(b, 4, B_ROW2_Y - ROW_H / 2, SEARCH or "Search", function()
        db.browse.custom = { category = db.browse.category, ids = tickedIDs(b.editList) }
        db.browse.pick = "custom"
        setEditing(false)
        browserRefresh()
        search()
    end)
    b.editList = { rows = {}, onChange = editRefresh }
    b.editList.scroll = listScroll(b, B_LIST_Y)
    b.editList.scroll:HookScript("OnVerticalScroll", function() clipRows(b.editList.scroll, b.editList.rows) end)
    b.refresh = panelButton(b, 4, B_ROW2_Y - ROW_H / 2, REFRESH or "Refresh", search)

    b.scroll, b.content = listScroll(b, B_LIST_Y)
    b.scroll:HookScript("OnVerticalScroll", function() clipRows(b.scroll, b.rows) end)
    b.status = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.status:SetPoint("TOP", b.scroll, "TOP", 0, -40)
    -- Blizzard's "no groups found" text is long: wrap it inside the list.
    b.status:SetWidth(LIST_W - 40)
    b.status:SetWordWrap(true)
    setEditing(false)
    return b
end

local function browserShown()
    local b = frame.browser
    if b.editing then return end
    db.browse.category = db.browse.category or db.category or (categories()[1] or {}).id
    browserRefresh()
    if not b.searchedAt or GetTime() - b.searchedAt > SEARCH_FRESH then
        search()
    else
        layoutResults()
    end
end

local ROLE_ID = { tank = "TANK", healer = "HEALER", dps = "DAMAGER" }
local ROLE_ATLAS = { tank = "UI-LFG-RoleIcon-Tank", healer = "UI-LFG-RoleIcon-Healer", dps = "UI-LFG-RoleIcon-DPS" }

-- Blizzard's finder art on the window itself, so the window's border
-- stays on top: an inset with the finder's background from insetTop down,
-- and its scroll line above the list. Returns the textures, shown per tab.
local function finderArt(f, insetTop, lineY)
    local insetBg = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    insetBg:SetAtlas("groupfinder-background")
    insetBg:SetPoint("TOPLEFT", 6, insetTop - 3)
    insetBg:SetPoint("BOTTOMRIGHT", -5, 6)
    local insetBorder = f:CreateTexture(nil, "BORDER")
    insetBorder:SetAtlas("common-insideframe")
    insetBorder:SetPoint("TOPLEFT", 4, insetTop - 1)
    insetBorder:SetPoint("BOTTOMRIGHT", -4, 3)
    -- The line between form and list, as above the activity list in
    -- Blizzard's finder (its ScrollLine, at the atlas's own height).
    local line = f:CreateTexture(nil, "OVERLAY")
    line:SetAtlas("groupfinder-ScrollLine", true)
    line:SetPoint("LEFT", f, "TOPLEFT", 7, lineY)
    line:SetPoint("RIGHT", f, "TOPRIGHT", -7, lineY)
    return { insetBg, insetBorder, line }
end

-- Blizzard's side tabs, as on its finder: icon tabs right of the window.
-- A Button with the tab's art, so a click is an ordinary button click for
-- ConsolePort too.
local function sideTab(f, icon, tooltip, onClick)
    local t = CreateFrame("Button", nil, f, "LargeSideTabButtonTemplate")
    t:OnLoad()
    t.Icon:SetTexture(icon)
    -- Filled to the tab's mask, as the character and bank tabs show their
    -- icons; Blizzard's finder shrinks them to 30, which Bo found too small.
    t.Icon:SetSize(t.Mask:GetSize())
    t:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
        onClick()
    end)
    t:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tooltip, 1, 1, 1)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", GameTooltip_Hide)
    return t
end

local function createListing(f)
    local L = CreateFrame("Frame", nil, f)
    f.listing = L
    L:SetAllPoints()
    -- Roles with Blizzard's role icons; the class decides which are open.
    local canTank, canHeal, canDps = UnitGetAvailableRoles("player")
    local available = { tank = canTank, healer = canHeal, dps = canDps }
    f.roles = {}
    for i, key in ipairs({ "tank", "healer", "dps" }) do
        local b = roleButton(L, i, ROLE_ATLAS[key], ROLE_ATLAS[key] .. "-Background",
            _G["ROLE_DESCRIPTION_" .. ROLE_ID[key]], function(self)
            self.selected = not self.selected
            refresh()
        end)
        b.available = available[key] and true or false
        f.roles[key] = b
    end

    -- Newcomers welcome: Blizzard's green flag with the newcomer badge, the
    -- flag meaning "I lead the way", not "I am new".
    f.friendly = roleButton(L, 4, "UI-LFG-RoleIcon-Leader", nil,
        LFG_LIST_NEW_PLAYER_FRIENDLY_TOOLTIP, function()
        db.newPlayerFriendly = not db.newPlayerFriendly
        refresh()
    end)
    local badge = f.friendly:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetAtlas("newplayerchat-chaticon-newcomer")
    badge:SetSize(20, 20)
    badge:SetPoint("TOPRIGHT", 4, 4)

    -- Category first, as in Blizzard's finder: it decides the list below.
    f.category = stepper(L, 1, SELECT_Y, "Category",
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
            buildTickList(f, db.category, db.showAll, selectedSet())
            refresh()
        end)
    f.playstyle = stepper(L, 3, SELECT_Y, "Play style",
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
    f.selectAll = checkLine(L, COL_W, 26)
    f.selectAll:SetPoint("TOPLEFT", colX(1), LIST_Y)
    f.selectAll.label:SetText("Select all")
    f.selectAll:SetScript("OnClick", function()
        local all = allTicked(f)
        for _, row in ipairs(f.rows) do
            if row.line then row.line.selected = not all end
        end
        refresh()
    end)
    f.myLevel = checkLine(L, COL_W, 26)
    f.myLevel:SetPoint("TOPLEFT", colX(2), LIST_Y)
    f.myLevel.label:SetText("My level")
    f.myLevel:SetScript("OnClick", function()
        db.showAll = not db.showAll
        buildTickList(f, db.category, db.showAll, selectedSet())
        refresh()
    end)

    f.rows = {}
    f.onChange = refresh
    f.scroll = listScroll(L, LIST_Y - LIST_GAP)
    f.scroll:HookScript("OnVerticalScroll", function() clipRows(f.scroll, f.rows) end)
    f.scroll:HookScript("OnSizeChanged", function() clipRows(f.scroll, f.rows) end)

    f.delist = panelButton(L, 3, LIST_Y - 13, "Delist", function() C_LFGList.RemoveListing() end)
    f.post = panelButton(L, 4, LIST_Y - 13, "List", post)
    f.post:SetMotionScriptsWhileDisabled(true)
    f.post:SetScript("OnEnter", function(self)
        if self:IsEnabled() or not self.hint then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.hint, 1, 1, 1)
        GameTooltip:Show()
    end)
    f.post:SetScript("OnLeave", GameTooltip_Hide)
end

local function setTab(index)
    local f = frame
    db.tab = index
    f.listing:SetShown(index == 1)
    f.browser:SetShown(index == 2)
    for _, t in ipairs(f.listingArt) do t:SetShown(index == 1) end
    for _, t in ipairs(f.browserArt) do t:SetShown(index == 2) end
    f.tabs[1]:SetChecked(index == 1)
    f.tabs[2]:SetChecked(index == 2)
    if index == 1 then rebuild() else browserShown() refresh() end
end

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
    -- Listing: Blizzard's role band, then the inset (same atlases and
    -- places as its finder). Browser: the inset right below the eye.
    local band = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    band:SetAtlas("groupfinder-roles-background")
    band:SetPoint("TOPLEFT", 2, -25)
    band:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, ROLES_BOTTOM)
    f.listingArt = finderArt(f, INSET_TOP, LINE_Y)
    table.insert(f.listingArt, band)
    f.browserArt = finderArt(f, B_INSET_TOP, B_LINE_Y)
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

    createListing(f)
    createBrowser(f)
    f.tabs = {
        sideTab(f, "Interface\\ICONS\\INV_SideTab_GroupFinder_c60", LFG_LIST_TAB_1 or "Create Listing",
            function() setTab(1) end),
        sideTab(f, "Interface\\ICONS\\INV_SideTab_GroupBrowsing_c60", LFG_LIST_TAB_2 or "Group Browser",
            function() setTab(2) end),
    }
    f.tabs[1]:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -60)
    f.tabs[2]:SetPoint("TOPLEFT", f.tabs[1], "BOTTOMLEFT", 0, -2)
    -- The tabs hang outside the window; counting them in its width keeps
    -- the next window to the right from covering them. Blizzard's own
    -- finder and character window don't, so theirs get covered.
    f:SetAttribute("UIPanelLayout-extraWidth", f.tabs[1]:GetWidth())

    -- Blizzard's finder plays the character window's sounds.
    f:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    f:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        local saved = C_LFGListRoles.GetRoles() or {}
        for key, b in pairs(f.roles) do b.selected = b.available and saved[key] or false end
        C_LFGList.RequestAvailableActivities()
        setTab(db.tab)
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
events:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
events:RegisterEvent("LFG_LIST_SEARCH_FAILED")
-- A blocked Search sends no result event, so without this the list would
-- say "Searching..." for good.
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:SetScript("OnEvent", function(_, event, name, func)
    if event == "ADDON_LOADED" then
        if name ~= "Bo_Rally" then return end
        BoRallyDB = BoRallyDB or {}
        db = BoRallyDB
        db.activities = db.activities or {}
        if db.newPlayerFriendly == nil then db.newPlayerFriendly = false end
        -- Blizzard asks for a play style every time; Rally starts with the
        -- first one (Bo, 25 Nov), so the arrows always have a value to step.
        db.playstyle = db.playstyle or PLAYSTYLES[1].value
        db.browse = db.browse or {}
        db.browse.playstyle = db.browse.playstyle or ANY_STYLE
        db.browse.pick = db.browse.pick or "level"
        db.tab = db.tab or 1
    elseif event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" or event == "LFG_LIST_SEARCH_FAILED" then
        if not frame then return end
        frame.browser.searching = false
        frame.browser.failed = event == "LFG_LIST_SEARCH_FAILED"
        layoutResults()
    elseif event == "ADDON_ACTION_BLOCKED" then
        if not frame or name ~= "Bo_Rally" or func ~= "Search()" then return end
        frame.browser.searching, frame.browser.blocked = false, true
        layoutResults()
    elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
        refresh()
        browserRefresh()
    else
        rebuild()
        browserRefresh()
    end
end)
