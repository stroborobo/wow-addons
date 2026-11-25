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
local MARGIN, COL_W, GAP = 16, 100, 12
local WIDTH = MARGIN * 2 + COL_W * 4 + GAP * 3
local FULL_W = COL_W * 4 + GAP * 3

-- Rows below the portrait frame's title bar: role tiles in an inset, then
-- the two dropdowns, then the list's own line, each spanning two columns.
local INSET_PAD, ROW_H = 6, 32
local TOP_Y = -64
local SELECT_Y = TOP_Y - 56 - INSET_PAD - 12
local LIST_Y = SELECT_Y - ROW_H - 8
local LIST_W = FULL_W - 24
local PAIR_W = COL_W * 2 + GAP

local function colX(col) return MARGIN + (col - 1) * (COL_W + GAP) end

-- Blizzard's recessed box behind a group of tiles that belong together
-- (roles, play style, category); single toggles stand outside one.
local function inset(parent, y, firstCol, lastCol, height)
    local hasTemplate = C_XMLUtil and C_XMLUtil.GetTemplateInfo
        and C_XMLUtil.GetTemplateInfo("InsetFrameTemplate")
    local box = CreateFrame("Frame", nil, parent, hasTemplate and "InsetFrameTemplate" or nil)
    if not hasTemplate then
        local bg = box:CreateTexture(nil, "BACKGROUND", nil, 3)
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.5)
    end
    box:SetFrameLevel(parent:GetFrameLevel()) -- under the tiles
    box:SetPoint("TOPLEFT", colX(firstCol) - INSET_PAD, y + INSET_PAD)
    box:SetSize(colX(lastCol) + COL_W - colX(firstCol) + INSET_PAD * 2, height + INSET_PAD * 2)
    return box
end

local COLORS = { text = { 1, 0.82, 0 }, selText = { 1, 1, 1 } }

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

-- Blizzard's check box as a picture only: the whole line is the button, so
-- the cursor lands on the line, not on a small box beside its label.
local CHECK_ART = C_Texture.GetAtlasInfo("checkbox-minimal")
    and { box = "checkbox-minimal", check = "checkmark-minimal" }

local function checkLine(parent, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    b.box = b:CreateTexture(nil, "ARTWORK")
    b.check = b:CreateTexture(nil, "OVERLAY")
    if CHECK_ART then
        b.box:SetAtlas(CHECK_ART.box)
        b.check:SetAtlas(CHECK_ART.check)
    else
        b.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
        b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    end
    b.box:SetSize(20, 20)
    b.box:SetPoint("LEFT", 2, 0)
    b.check:SetAllPoints(b.box)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAtlas("Professions_Recipe_Hover")
    hl:SetAllPoints()
    hl:SetAlpha(0.5)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.label:SetPoint("LEFT", b.box, "RIGHT", 6, 0)
    return b
end

-- Tile art from Blizzard's pet list: a dark field with slightly rounded
-- corners, gold glow when selected. Hover is the same glow, fainter (Bo
-- picked this in the Probe gallery, 25 Nov; nothing in Forever is blue).
-- A layer is { atlas, cap, alpha, blend }; cap is the corner width in atlas
-- pixels.
local TILE_LAYERS = {
    normal = { { "petlist-buttonbackground", 14 } },
    hover = { { "petlist-buttonselect", 14, 0.45 } },
    active = { { "petlist-buttonselect", 14 } },
    both = { { "petlist-buttonselect", 14 }, { "petlist-buttonselect", 14, 0.35, "ADD" } },
}

-- One atlas as left cap, middle and right cap, so a tile of any width keeps
-- its corners. Corners scale with the tile's height.
local function cappedTexture(parent, height, layer, sub)
    local atlas, cap, alpha, blend = layer[1], layer[2], layer[3] or 1, layer[4] or "BLEND"
    local info = C_Texture.GetAtlasInfo(atlas)
    if not info then return {} end
    local l, r, t, bottom = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local capU = (r - l) * cap / info.width
    local capW = cap * height / info.height
    local function part(u1, u2)
        local tex = parent:CreateTexture(nil, "ARTWORK", nil, sub)
        tex:SetTexture(info.file or info.filename)
        tex:SetTexCoord(u1, u2, t, bottom)
        tex:SetAlpha(alpha)
        tex:SetBlendMode(blend)
        return tex
    end
    local left, mid, right = part(l, l + capU), part(l + capU, r - capU), part(r - capU, r)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(capW)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(capW)
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
    mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    return { left, mid, right }
end

local function tileState(b)
    if b.on then return b.over and "both" or "active" end
    return b.over and "hover" or "normal"
end

local function showTileState(b)
    local state = tileState(b)
    for key, textures in pairs(b.layers) do
        for _, tex in ipairs(textures) do tex:SetShown(key == state) end
    end
end

-- A selectable tile: normal, hover, active and active+hover. Hover comes
-- from OnEnter/OnLeave, which ConsolePort's cursor fires too.
local function tile(parent, width, height, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    for i, layer in ipairs(TILE_LAYERS.normal) do cappedTexture(b, height, layer, i) end
    b.layers = {}
    for _, state in ipairs({ "hover", "active", "both" }) do
        local textures = {}
        for i, layer in ipairs(TILE_LAYERS[state]) do
            for _, tex in ipairs(cappedTexture(b, height, layer, 3 + i)) do
                textures[#textures + 1] = tex
            end
        end
        b.layers[state] = textures
    end
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.label:SetPoint("CENTER")
    b.label:SetText(text or "")
    b:SetScript("OnEnter", function(self) self.over = true; showTileState(self) end)
    b:SetScript("OnLeave", function(self) self.over = false; showTileState(self) end)
    b:SetScript("OnClick", onClick)
    showTileState(b)
    return b
end

local function setTile(b, selected, enabled)
    if enabled == nil then enabled = true end
    b.on = selected and true or false
    showTileState(b)
    b.label:SetTextColor(unpack(b.on and COLORS.selText or COLORS.text))
    if b.icon then b.icon:SetDesaturated(not b.on) end
    b:SetEnabled(enabled)
    b:SetAlpha(enabled and 1 or 0.4)
end

-- A tile with an icon instead of a label: roles and newcomers.
local function iconTile(parent, col, y, atlas, onClick)
    local b = tile(parent, COL_W, 56, nil, onClick)
    -- Above the tile art, which fills the ARTWORK layer.
    b.icon = b:CreateTexture(nil, "OVERLAY")
    b.icon:SetAtlas(atlas)
    b.icon:SetSize(40, 40)
    b.icon:SetPoint("CENTER")
    b:SetPoint("TOPLEFT", colX(col), y)
    return b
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
            frame.rows[#frame.rows + 1] = { widget = h, header = h }
            y = y + 30
        else
            usedRows = usedRows + 1
            local b = frame.rowPool[usedRows]
            if not b then
                b = checkLine(content, LIST_W, 24)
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
            frame.rows[#frame.rows + 1] = { widget = b, line = b, id = row.id }
            y = y + 26
        end
    end
    content:SetHeight(math.max(y, 1))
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
    local roles = rolesFromTiles()
    for _, b in pairs(frame.roles) do setTile(b, b.selected, b.available) end
    -- Category and play style are fixed once listed, as in Blizzard's finder.
    for _, s in ipairs({ frame.category, frame.playstyle }) do
        s.Dropdown:GenerateMenu()
        s:SetEnabled(not entry)
    end
    setTile(frame.friendly, db.newPlayerFriendly)
    frame.showAll.check:SetShown(db.showAll and true or false)
    frame.selectAll.check:SetShown(allRowsSelected())
    frame.selectAll.label:SetText("All " .. (frame.categoryName or ""))
    for _, row in ipairs(frame.rows) do
        if row.line then row.line.check:SetShown(row.line.selected and true or false) end
        if row.header then row.header.check:SetShown(row.header:AllSelected()) end
    end

    local ids = selectedIDs()
    local ready = #ids > 0 and rolesChosen(roles) and (entry or db.playstyle)
    frame.post:SetText(entry and "Update" or "List")
    frame.post:SetEnabled(ready and true or false)
    frame.delist:SetEnabled(entry and true or false)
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

    frame.cats = cats
    for _, c in ipairs(cats) do
        if c.id == db.category then frame.categoryName = c.name end
    end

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
    -- The rock background alone is light; Blizzard's group finder darkens
    -- it with its own panels.
    local shade = f:CreateTexture(nil, "BACKGROUND", nil, 2)
    shade:SetColorTexture(0, 0, 0, 0.6)
    shade:SetPoint("TOPLEFT", 6, -24)
    shade:SetPoint("BOTTOMRIGHT", -4, 4)
    f:SetPortraitToAsset("Interface\\ICONS\\INV_SideTab_GroupFinder_c60")
    tinsert(UISpecialFrames, f:GetName())

    -- Roles with Blizzard's role icons; the class decides which are open.
    local canTank, canHeal, canDps = UnitGetAvailableRoles("player")
    local available = { tank = canTank, healer = canHeal, dps = canDps }
    f.roles = {}
    for i, key in ipairs({ "tank", "healer", "dps" }) do
        local b = iconTile(f, i, TOP_Y, ROLE_ATLAS[key], function(self)
            self.selected = not self.selected
            refresh()
        end)
        b.available = available[key] and true or false
        f.roles[key] = b
    end

    -- Newcomers welcome: Blizzard's green flag with the newcomer badge, the
    -- flag meaning "I lead the way", not "I am new".
    f.friendly = iconTile(f, 4, TOP_Y, "UI-LFG-RoleIcon-Leader", function()
        db.newPlayerFriendly = not db.newPlayerFriendly
        refresh()
    end)
    local badge = f.friendly:CreateTexture(nil, "OVERLAY", nil, 2)
    badge:SetAtlas("newplayerchat-chaticon-newcomer")
    badge:SetSize(18, 18)
    badge:SetPoint("CENTER", f.friendly.icon, "TOPRIGHT", -4, -4)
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

    -- The list's own line, under the dropdown each belongs to: "All
    -- <category>" ticks every activity, "All levels" is a filter.
    f.selectAll = checkLine(f, PAIR_W, 26)
    f.selectAll:SetPoint("TOPLEFT", colX(1), LIST_Y)
    f.selectAll:SetScript("OnClick", function()
        local all = allRowsSelected()
        for _, row in ipairs(f.rows) do
            if row.line then row.line.selected = not all end
        end
        refresh()
    end)
    f.showAll = checkLine(f, PAIR_W, 26)
    f.showAll:SetPoint("TOPLEFT", colX(3), LIST_Y)
    f.showAll.label:SetText("All levels")
    f.showAll:SetScript("OnClick", function()
        db.showAll = not db.showAll
        buildActivityList(f.scroll:GetScrollChild())
        refresh()
    end)
    inset(f, TOP_Y, 1, 3, 56)

    f.rows = {}

    f.scroll = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", MARGIN, LIST_Y - 30)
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
    -- Blizzard's red panel buttons, as in its own finder.
    local function panelButton(col, text, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(COL_W, 22)
        b:SetPoint("BOTTOMLEFT", colX(col), 16)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    f.delist = panelButton(1, "Delist", function() C_LFGList.RemoveListing() end)
    f.post = panelButton(4, "List", post)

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
