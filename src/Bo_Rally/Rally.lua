-- Rally: list yourself in Forever's group finder by controller. Own buttons
-- only, no Blizzard dropdowns: ConsolePort clicks dropdown items by running
-- their script from addon code, which taints the play style Blizzard keeps
-- and blocks its search after posting. Its click on an ordinary button is a
-- hardware event, which CreateListing, UpdateListing and RemoveListing need
-- (Probe lfgwindow, 24 Nov). Nothing here writes to Blizzard's frames.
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
        if row.tile and row.tile.selected then ids[#ids + 1] = row.id end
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
local MARGIN, COL_W, GAP = 16, 100, 8
local WIDTH = MARGIN * 2 + COL_W * 4 + GAP * 3
local FULL_W = COL_W * 4 + GAP * 3

-- Rows below the portrait frame's title bar; the side tabs set the first
-- row's height.
local TOP_Y, PLAYSTYLE_Y, CATEGORY_Y = -64, -136, -176
local LIST_W = FULL_W - 24

local function colX(col) return MARGIN + (col - 1) * (COL_W + GAP) end

local COLORS = {
    bg = { 0.05, 0.05, 0.05, 0.85 }, edge = { 0.45, 0.45, 0.45, 1 }, text = { 1, 0.82, 0 },
    selBg = { 0.3, 0.22, 0.02, 0.9 }, selEdge = { 1, 0.82, 0, 1 }, selText = { 1, 1, 1 },
}

-- A tile in the look of WoW's tooltips: dark field, tooltip border, gold
-- label. Selected means gold border, warm background, white label and a
-- small check mark in the corner; hovering glows like a quest log line.
local function tile(parent, width, height, text, onClick)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width, height)
    b:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.label:SetPoint("CENTER")
    b.label:SetText(text or "")
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b.check:SetSize(16, 16)
    b.check:SetPoint("TOPRIGHT", -2, -2)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    hl:SetPoint("TOPLEFT", 4, -4)
    hl:SetPoint("BOTTOMRIGHT", -4, 4)
    hl:SetAlpha(0.5)
    b:SetScript("OnClick", onClick)
    return b
end

local function setTile(b, selected, enabled)
    if enabled == nil then enabled = true end
    local bg, edge, text = COLORS.bg, COLORS.edge, COLORS.text
    if selected then bg, edge, text = COLORS.selBg, COLORS.selEdge, COLORS.selText end
    b:SetBackdropColor(unpack(bg))
    b:SetBackdropBorderColor(unpack(edge))
    if not b.keepColor then b.label:SetTextColor(unpack(text)) end
    b.check:SetShown(selected and true or false)
    b:SetEnabled(enabled)
    b:SetAlpha(enabled and 1 or 0.4)
end

-- A segmented control: one bordered strip over columns firstCol..lastCol,
-- one segment per column, thin dividers between. Each segment still spans
-- its own column, so the ConsolePort grid holds. Selected means a gold fill
-- and a white label.
local function segmentedBox(parent, y, firstCol, lastCol, height)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetPoint("TOPLEFT", colX(firstCol), y)
    box:SetSize(colX(lastCol) + COL_W - colX(firstCol), height)
    box:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box:SetBackdropColor(unpack(COLORS.bg))
    box:SetBackdropBorderColor(unpack(COLORS.edge))
    box.firstCol, box.lastCol = firstCol, lastCol
    return box
end

local function segment(box, col, text, onClick)
    local left = col == box.firstCol and 3 or colX(col) - colX(box.firstCol) - GAP / 2
    local right = col == box.lastCol and box:GetWidth() - 3
        or colX(col) - colX(box.firstCol) + COL_W + GAP / 2
    local b = CreateFrame("Button", nil, box)
    b:SetPoint("TOPLEFT", left, -3)
    b:SetSize(right - left, box:GetHeight() - 6)
    b.fill = b:CreateTexture(nil, "BACKGROUND")
    b.fill:SetAllPoints()
    b.fill:SetColorTexture(1, 0.82, 0, 0.3)
    if col ~= box.firstCol then
        local divider = b:CreateTexture(nil, "BORDER")
        divider:SetColorTexture(unpack(COLORS.edge))
        divider:SetPoint("TOPLEFT", 0, -2)
        divider:SetPoint("BOTTOMLEFT", 0, 2)
        divider:SetWidth(1)
    end
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.label:SetPoint("CENTER")
    b.label:SetText(text or "")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    hl:SetAllPoints()
    hl:SetAlpha(0.5)
    b:SetScript("OnClick", onClick)
    return b
end

local function setSegment(b, selected, enabled)
    if enabled == nil then enabled = true end
    b.fill:SetShown(selected and true or false)
    b.label:SetTextColor(unpack(selected and COLORS.selText or COLORS.text))
    b:SetEnabled(enabled)
    b:SetAlpha(enabled and 1 or 0.4)
end

-- A side tab in the look of the profession and group finder tabs: the
-- selected one glows inward, hovering brightens. Centred in its column.
local function sideTab(parent, col, y, atlas, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAtlas("common-sidetab", true)
    b.bg:SetPoint("CENTER")
    b:SetSize(b.bg:GetSize())
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAtlas(atlas)
    b.icon:SetSize(40, 40)
    b.icon:SetPoint("CENTER", -3, 0)
    b.selectedTex = b:CreateTexture(nil, "OVERLAY")
    b.selectedTex:SetAtlas("common-sidetab-selected", true)
    b.selectedTex:SetPoint("CENTER")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAtlas("common-sidetab-hover", true)
    hl:SetPoint("CENTER")
    b:SetPoint("TOP", parent, "TOPLEFT", colX(col) + COL_W / 2, y)
    b:SetScript("OnClick", onClick)
    return b
end

local function setTab(b, selected, enabled)
    if enabled == nil then enabled = true end
    b.selectedTex:SetShown(selected and true or false)
    b.icon:SetDesaturated(not selected)
    b:SetEnabled(enabled)
    b:SetAlpha(enabled and 1 or 0.4)
end

-- Blizzard's colours by level: grey below the player, red-orange above.
local function difficultyFont(row)
    local level = UnitLevel("player")
    if row.maxLevel ~= 0 and row.maxLevel < level then return LFGActivityEntryTrivial end
    if row.minLevel ~= 0 and row.minLevel > level then return LFGActivityEntryDifficult end
    return LFGActivityEntry
end

local function rolesFromTiles()
    return {
        tank = frame.roles.tank.selected or false,
        healer = frame.roles.healer.selected or false,
        dps = frame.roles.dps.selected or false,
    }
end

local function post()
    local ids = selectedIDs()
    if #ids == 0 then return end
    -- Roles go to the server only here: SetRoles on every tap got throttled
    -- ("You are doing that too often") and GetRoles lags behind it.
    C_LFGListRoles.SetRoles(rolesFromTiles())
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
                -- Blizzard's group line: a check box that ticks every
                -- activity of the group.
                -- The profession list's category bar; its check mark on the
                -- right replaces the collapse sign.
                h = CreateFrame("Button", nil, content, "ListHeaderVisualTemplate")
                h:SetSize(LIST_W, 28)
                if h.CollapseButton then h.CollapseButton:Hide() end
                h.label = h.ButtonText
                h.label:ClearAllPoints()
                h.label:SetPoint("LEFT", 10, 0)
                h.check = h:CreateTexture(nil, "OVERLAY")
                h.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
                h.check:SetSize(22, 22)
                h.check:SetPoint("RIGHT", -8, 0)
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
            frame.rows[#frame.rows + 1] = { widget = h, header = h }
            y = y + 32
        else
            usedRows = usedRows + 1
            local b = frame.rowPool[usedRows]
            if not b then
                -- A recipe line: plain text, the selected one carries the
                -- profession list's gold bar, hovering its faint one.
                b = CreateFrame("Button", nil, content)
                b:SetSize(LIST_W, 24)
                b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
                b.selectedTex:SetAtlas("Professions_Recipe_Active")
                b.selectedTex:SetAllPoints()
                local hl = b:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAtlas("Professions_Recipe_Hover")
                hl:SetAllPoints()
                hl:SetAlpha(0.5)
                b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                b.label:SetPoint("LEFT", 20, 0)
                b.level = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                b.level:SetPoint("RIGHT", -10, 0)
                b:SetScript("OnClick", function(self)
                    self.selected = not self.selected
                    refresh()
                end)
                frame.rowPool[usedRows] = b
            end
            b:SetPoint("TOPLEFT", 0, -y)
            b.label:SetText(row.name)
            b.level:SetText(levelText(row))
            b.label:SetFontObject(difficultyFont(row))
            b.level:SetFontObject(difficultyFont(row))
            if header then header.children[#header.children + 1] = b end
            b.selected = selected[row.id] or false
            b:Show()
            frame.rows[#frame.rows + 1] = { widget = b, tile = b, id = row.id }
            y = y + 26
        end
    end
    content:SetHeight(math.max(y, 1))
end

refresh = function()
    if not frame or not frame:IsShown() then return end
    local entry = activeEntry()
    local roles = rolesFromTiles()
    for _, b in pairs(frame.roles) do setTab(b, b.selected, b.available) end
    for _, b in ipairs(frame.playstyleButtons) do setSegment(b, b.value == db.playstyle, not entry) end
    for _, b in ipairs(frame.categoryButtons) do setSegment(b, b.id == db.category, not entry) end
    setTab(frame.friendly, db.newPlayerFriendly)
    setTile(frame.showAll, db.showAll)
    for _, row in ipairs(frame.rows) do
        if row.tile then row.tile.selectedTex:SetShown(row.tile.selected and true or false) end
        if row.header then row.header.check:SetShown(row.header:AllSelected()) end
    end

    local ids = selectedIDs()
    local ready = #ids > 0 and rolesChosen(roles) and (entry or db.playstyle)
    frame.post.label:SetText(entry and "Update" or "List")
    setTile(frame.post, false, ready and true or false)
    setTile(frame.delist, false, entry and true or false)
    if entry then
        frame.status:SetText("|cff00ff00Listed|r")
    elseif not rolesChosen(roles) then
        frame.status:SetText("Pick a role")
    elseif not db.playstyle then
        frame.status:SetText("Pick a play style")
    elseif #ids == 0 then
        frame.status:SetText("Tick an activity")
    else
        frame.status:SetText("Not listed")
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

    for i, c in ipairs(cats) do
        local b = frame.categoryButtons[i]
        if not b and i <= 3 then
            b = segment(frame.categoryBox, i)
            frame.categoryButtons[i] = b
        end
        if b then
            b.id = c.id
            b.label:SetText(c.name)
            b:SetScript("OnClick", function()
                db.category = c.id
                buildActivityList(frame.scroll:GetScrollChild())
                refresh()
            end)
            b:Show()
        end
    end
    for i = #cats + 1, #frame.categoryButtons do frame.categoryButtons[i]:Hide() end

    if db.category then buildActivityList(frame.scroll:GetScrollChild()) end
    refresh()
end

local ROLE_ATLAS = { tank = "UI-LFG-RoleIcon-Tank", healer = "UI-LFG-RoleIcon-Healer", dps = "UI-LFG-RoleIcon-DPS" }

local function createFrame()
    -- Blizzard's portrait frame, as the group finder uses it.
    local f = CreateFrame("Frame", "BoRallyFrame", UIParent, "PortraitFrameTemplate")
    frame = f
    f:SetSize(WIDTH, 600)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetTitle("Rally")
    f:SetPortraitToAsset("Interface\\ICONS\\INV_SideTab_GroupFinder_c60")
    tinsert(UISpecialFrames, f:GetName())

    -- Roles with Blizzard's role icons; the class decides which are open.
    local canTank, canHeal, canDps = UnitGetAvailableRoles("player")
    local available = { tank = canTank, healer = canHeal, dps = canDps }
    f.roles = {}
    for i, key in ipairs({ "tank", "healer", "dps" }) do
        local b = sideTab(f, i, TOP_Y, ROLE_ATLAS[key], function(self)
            self.selected = not self.selected
            refresh()
        end)
        b.available = available[key] and true or false
        f.roles[key] = b
    end

    f.playstyleButtons = {}
    local playstyleBox = segmentedBox(f, PLAYSTYLE_Y, 1, 4, 32)
    for i, p in ipairs(PLAYSTYLES) do
        local b = segment(playstyleBox, i, playstyleName(p), function()
            db.playstyle = p.value
            refresh()
        end)
        b.value = p.value
        f.playstyleButtons[i] = b
    end

    -- Newcomers welcome: Blizzard's green flag with the newcomer badge, the
    -- flag meaning "I lead the way", not "I am new".
    f.friendly = sideTab(f, 4, TOP_Y, "UI-LFG-RoleIcon-Leader", function()
        db.newPlayerFriendly = not db.newPlayerFriendly
        refresh()
    end)
    local badge = f.friendly:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetAtlas("newplayerchat-chaticon-newcomer")
    badge:SetSize(18, 18)
    badge:SetPoint("CENTER", f.friendly.icon, "TOPRIGHT", -4, -4)
    f.showAll = tile(f, COL_W, 28, "All levels", function()
        db.showAll = not db.showAll
        buildActivityList(f.scroll:GetScrollChild())
        refresh()
    end)
    f.showAll:SetHeight(32)
    f.showAll:SetPoint("TOPLEFT", colX(4), CATEGORY_Y)

    f.categoryButtons = {}
    f.categoryBox = segmentedBox(f, CATEGORY_Y, 1, 3, 32)
    f.rows = {}

    f.scroll = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", MARGIN, CATEGORY_Y - 40)
    f.scroll:SetPoint("BOTTOMRIGHT", -MARGIN - 24, 52)
    -- The template hangs its bar outside the frame; keep it inside.
    if f.scroll.ScrollBar then
        f.scroll.ScrollBar:ClearAllPoints()
        f.scroll.ScrollBar:SetPoint("TOPLEFT", f.scroll, "TOPRIGHT", 8, 0)
        f.scroll.ScrollBar:SetPoint("BOTTOMLEFT", f.scroll, "BOTTOMRIGHT", 8, 0)
    end
    local content = CreateFrame("Frame", nil, f.scroll)
    content:SetSize(LIST_W, 1)
    f.scroll:SetScrollChild(content)

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.status:SetPoint("BOTTOM", 0, 22)
    f.delist = tile(f, COL_W, 28, "Delist", function() C_LFGList.RemoveListing() end)
    f.delist:SetPoint("BOTTOMLEFT", colX(1), 14)
    f.post = tile(f, COL_W, 28, "List", post)
    f.post:SetPoint("BOTTOMLEFT", colX(4), 14)

    f:SetScript("OnShow", function()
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
    frame:SetShown(not frame:IsShown())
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
    elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
        refresh()
    else
        rebuild()
    end
end)
