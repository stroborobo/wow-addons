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
        if row.check and row.check:GetChecked() then ids[#ids + 1] = row.id end
    end
    return ids
end

local function rolesChosen(roles)
    return roles and (roles.tank or roles.healer or roles.dps)
end

local refresh

local function checkButton(parent, label, onClick)
    local b = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    b:SetSize(26, 26)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.label:SetPoint("LEFT", b, "RIGHT", 2, 0)
    b.label:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function pushButton(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function saveRoles()
    C_LFGListRoles.SetRoles({
        tank = frame.roles.tank:GetChecked(),
        healer = frame.roles.healer:GetChecked(),
        dps = frame.roles.dps:GetChecked(),
    })
    refresh()
end

local function post()
    local ids = selectedIDs()
    if #ids == 0 then return end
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
    for _, row in ipairs(frame.rows or {}) do
        (row.check or row.text):Hide()
        if row.level then row.level:Hide() end
    end
    frame.rows = {}
    frame.checkPool = frame.checkPool or {}
    frame.headerPool = frame.headerPool or {}
    local usedChecks, usedHeaders = 0, 0
    local selected = selectedSet()
    local y = 0
    for _, row in ipairs(activityRows(db.category, db.showAll, selected)) do
        if row.header then
            usedHeaders = usedHeaders + 1
            local text = frame.headerPool[usedHeaders]
            if not text then
                text = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                frame.headerPool[usedHeaders] = text
            end
            text:SetPoint("TOPLEFT", 4, -y - 4)
            text:SetText(row.header)
            text:Show()
            frame.rows[#frame.rows + 1] = { text = text }
            y = y + 22
        else
            usedChecks = usedChecks + 1
            local b = frame.checkPool[usedChecks]
            if not b then
                b = checkButton(content, "", function() refresh() end)
                b.level = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                b.level:SetPoint("RIGHT", content, "RIGHT", -6, 0)
                frame.checkPool[usedChecks] = b
            end
            b:SetPoint("TOPLEFT", 10, -y)
            b.label:SetText(row.name)
            b.level:SetPoint("TOP", b, "TOP", 0, -6)
            b.level:SetText(levelText(row))
            b.level:Show()
            b:SetChecked(selected[row.id] or false)
            b:Show()
            frame.rows[#frame.rows + 1] = { check = b, level = b.level, id = row.id }
            y = y + 26
        end
    end
    content:SetHeight(math.max(y, 1))
end

refresh = function()
    if not frame or not frame:IsShown() then return end
    local entry = activeEntry()
    local roles = C_LFGListRoles.GetRoles()
    for key, b in pairs(frame.roles) do b:SetChecked(roles and roles[key] or false) end

    for _, b in ipairs(frame.playstyleButtons) do
        if b.value == db.playstyle then b:LockHighlight() else b:UnlockHighlight() end
        b:SetEnabled(not entry)
    end
    for _, b in ipairs(frame.categoryButtons) do
        if b.id == db.category then b:LockHighlight() else b:UnlockHighlight() end
        b:SetEnabled(not entry)
    end
    frame.friendly:SetChecked(db.newPlayerFriendly)
    frame.showAll:SetChecked(db.showAll)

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

    for i, c in ipairs(cats) do
        local b = frame.categoryButtons[i]
        if not b then
            b = pushButton(frame, "", 100, nil)
            b:SetPoint("TOPLEFT", 14 + (i - 1) * 104, -128)
            frame.categoryButtons[i] = b
        end
        b.id = c.id
        b:SetText(c.name)
        b:SetScript("OnClick", function()
            db.category = c.id
            buildActivityList(frame.scroll:GetScrollChild())
            refresh()
        end)
        b:Show()
    end
    for i = #cats + 1, #frame.categoryButtons do frame.categoryButtons[i]:Hide() end

    if db.category then buildActivityList(frame.scroll:GetScrollChild()) end
    refresh()
end

local function createFrame()
    local f = CreateFrame("Frame", "BoRallyFrame", UIParent, "BasicFrameTemplateWithInset")
    frame = f
    f:SetSize(440, 520)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.TitleText:SetText("Rally")
    tinsert(UISpecialFrames, f:GetName())

    -- Roles, only those the class can take.
    local canTank, canHeal, canDps = UnitGetAvailableRoles("player")
    f.roles = {}
    local x = 14
    for _, r in ipairs({ { "tank", "Tank", canTank }, { "healer", "Healer", canHeal }, { "dps", "DPS", canDps } }) do
        local b = checkButton(f, r[2], saveRoles)
        b:SetPoint("TOPLEFT", x, -32)
        b:SetEnabled(r[3] and true or false)
        if not r[3] then b.label:SetTextColor(0.5, 0.5, 0.5) end
        f.roles[r[1]] = b
        x = x + 100
    end

    f.playstyleButtons = {}
    for i, p in ipairs(PLAYSTYLES) do
        local b = pushButton(f, playstyleName(p), 100, function()
            db.playstyle = p.value
            refresh()
        end)
        b.value = p.value
        b:SetPoint("TOPLEFT", 14 + (i - 1) * 104, -64)
        f.playstyleButtons[i] = b
    end

    f.friendly = checkButton(f, "New player friendly", function(self)
        db.newPlayerFriendly = self:GetChecked() and true or false
        refresh()
    end)
    f.friendly:SetPoint("TOPLEFT", 14, -94)
    f.showAll = checkButton(f, "All levels", function(self)
        db.showAll = self:GetChecked() and true or false
        buildActivityList(f.scroll:GetScrollChild())
        refresh()
    end)
    f.showAll:SetPoint("TOPLEFT", 230, -94)

    f.categoryButtons = {}
    f.rows = {}

    f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", 14, -160)
    f.scroll:SetPoint("BOTTOMRIGHT", -34, 50)
    local content = CreateFrame("Frame", nil, f.scroll)
    content:SetSize(380, 1)
    f.scroll:SetScrollChild(content)

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.status:SetPoint("BOTTOM", 0, 20)
    f.delist = pushButton(f, "Delist", 100, function() C_LFGList.RemoveListing() end)
    f.delist:SetPoint("BOTTOMLEFT", 14, 14)
    f.post = pushButton(f, "List", 100, post)
    f.post:SetPoint("BOTTOMRIGHT", -14, 14)

    f:SetScript("OnShow", function()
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
