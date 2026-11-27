-- Core: what Bo's addons share, so each rule lives in one place. Other
-- addons list it under "## Dependencies: Bo_Core" and use the global BoCore.
-- Keep it small: a bug here breaks every addon that depends on it.
--
-- Windows follow the README's rules for own windows; whatever a tool can
-- hold to, BoCore.panel does, so an addon gets it by using it:
--   - a UI panel: the panel manager places it beside Blizzard's open windows
--     and closes it on Escape, as Blizzard's group finder;
--   - the character window's sounds on open and close;
--   - registered with ConsolePort's cursor;
--   - a window with secure buttons never opens in combat and closes when
--     combat starts (secure buttons can't change while it lasts).
BoCore = BoCore or {}

local OPEN, CLOSE = SOUNDKIT.IG_CHARACTER_INFO_OPEN, SOUNDKIT.IG_CHARACTER_INFO_CLOSE

-- Secure windows that are open now; combat closes them.
local secureOpen = {}

-- A window that builds on first use. spec:
--   name      global frame name (Escape and ConsolePort know it by it)
--   title     title bar text
--   template  "ButtonFrameTemplate" (with inset, the default) or
--             "PortraitFrameTemplate" (no inset)
--   width, height
--   pushable  the panel manager's order among windows on the left; higher
--             is pushed aside first (Blizzard's character window is 0)
--   whileDead true: opens while dead too
--   secure    true: has secure buttons, so not in combat
--   combatText printed when it can't open in combat (secure windows)
--   build     function(frame), called once before the first show; it adds
--             the content. Use HookScript for OnShow and OnHide: the sounds
--             are hooked already.
-- Returns a handle: handle.frame (nil until built), handle:toggle(),
-- handle:show(), handle:hide().
function BoCore.panel(spec)
    local handle = {}

    local function build()
        local f = CreateFrame("Frame", spec.name, UIParent, spec.template or "ButtonFrameTemplate")
        f:Hide() -- before the hooks, so building plays no close sound
        f:SetSize(spec.width, spec.height)
        f:EnableMouse(true)
        -- The layout sits on the frame as attributes; Blizzard's
        -- UIPanelWindows table stays untouched, since writing to it would
        -- taint it.
        f:SetAttribute("UIPanelLayout-defined", true)
        f:SetAttribute("UIPanelLayout-area", "left")
        f:SetAttribute("UIPanelLayout-pushable", spec.pushable or 5)
        if spec.whileDead then f:SetAttribute("UIPanelLayout-whileDead", true) end
        if spec.title then f:SetTitle(spec.title) end
        f:HookScript("OnShow", function(self)
            PlaySound(OPEN)
            if spec.secure then secureOpen[self] = true end
        end)
        f:HookScript("OnHide", function(self)
            PlaySound(CLOSE)
            secureOpen[self] = nil
        end)
        handle.frame = f
        spec.build(f)
        -- after the content, so the cursor finds what build added
        if ConsolePort and ConsolePort.AddInterfaceCursorFrame then
            ConsolePort:AddInterfaceCursorFrame(f)
        end
    end

    local function blocked()
        if spec.secure and InCombatLockdown() then
            if spec.combatText then print(spec.combatText) end
            return true
        end
        return false
    end

    function handle:show()
        if blocked() then return end
        if not handle.frame then build() end
        ShowUIPanel(handle.frame)
    end

    function handle:hide()
        if handle.frame and handle.frame:IsShown() then HideUIPanel(handle.frame) end
    end

    function handle:toggle()
        if handle.frame and handle.frame:IsShown() then handle:hide() else handle:show() end
    end

    return handle
end

-- Combat locks secure buttons: close before the lock sets in.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function()
    for f in pairs(secureOpen) do HideUIPanel(f) end
end)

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
    scroll.boEntries, scroll.boOnClip = opts and opts.entries, opts and opts.onClip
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

-- Options → AddOns → Bo's stuff: one shared page, a section per addon. The
-- first addon to ask creates it; BoStuffSettings keeps it for the others
-- (addons not yet on Core still carry their own copy of these lines). An
-- addon that outgrows its section gets its own subpage.
function BoCore.settingsSection(name)
    if not BoStuffSettings then
        local category, layout = Settings.RegisterVerticalLayoutCategory("Bo's stuff")
        Settings.RegisterAddOnCategory(category)
        BoStuffSettings = { category = category, layout = layout }
    end
    BoStuffSettings.layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(name))
    return BoStuffSettings.category, BoStuffSettings.layout
end

-- Saves only what differs from the default: an untouched setting stays nil,
-- so a changed default still reaches it. Values equal to the default are
-- dropped.
function BoCore.booleanSetting(category, variable, key, tbl, name, default)
    if tbl[key] == default then tbl[key] = nil end
    local function get()
        if tbl[key] == nil then return default end
        return tbl[key]
    end
    local function set(value)
        if value == default then tbl[key] = nil else tbl[key] = value end
    end
    return Settings.RegisterProxySetting(category, variable, Settings.VarType.Boolean, name, default, get, set)
end
