-- Windows follow the README's rules for own windows; whatever a tool can
-- hold to, BoCore.panel does, so an addon gets it by using it:
--   - a UI panel: the panel manager places it beside Blizzard's open windows
--     and closes it on Escape, as Blizzard's group finder;
--   - the character window's sounds on open and close;
--   - registered with ConsolePort's cursor;
--   - in combat no window opens or closes by its toggle (the game drops
--     that from addon code); it answers with a chat line instead;
--   - a window with secure buttons also closes when combat starts (secure
--     buttons can't change while it lasts).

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
--   secure    true: has secure buttons, so it closes when combat starts
--   combatText printed when toggled in combat, where no window opens or
--             closes by addon code (default: "<title>: not in combat")
--   build     function(frame), called once before the first show; it adds
--             the content. Use HookScript for OnShow and OnHide: the sounds
--             are hooked already.
-- Returns a handle: handle.frame (nil until built), handle:toggle(),
-- handle:show(), handle:hide().
function BoCore.panel(spec)
    local handle = {}
    -- Set while building and left set if it throws: the half-built frame
    -- keeps its global name, so it is neither shown nor built a second time.
    local failed = false

    local function build()
        if failed then
            error(spec.name .. " failed to build earlier (first error above); fix it and /reload", 3)
        end
        failed = true
        local f = CreateFrame("Frame", spec.name, UIParent, spec.template or "ButtonFrameTemplate")
        f:Hide() -- before the hooks, so building plays no close sound
        f:SetSize(spec.width, spec.height)
        -- like Blizzard's windows: clicked or shown, it comes to the front
        -- of its strata (MEDIUM)
        f:SetToplevel(true)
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
        spec.build(f)
        failed = false
        handle.frame = f
        -- after the content, so the cursor finds what build added
        if ConsolePort and ConsolePort.AddInterfaceCursorFrame then
            ConsolePort:AddInterfaceCursorFrame(f)
        end
    end

    -- In combat the panel manager drops ShowUIPanel and HideUIPanel from
    -- addon code without a word, for every window; say it instead. Escape
    -- still closes, since that runs Blizzard's own code.
    local function blocked()
        if not InCombatLockdown() then return false end
        print(spec.combatText or ((spec.title or spec.name) .. ": not in combat"))
        return true
    end

    function handle:show()
        if blocked() then return end
        if not handle.frame then build() end
        ShowUIPanel(handle.frame)
    end

    function handle:hide()
        if handle.frame and handle.frame:IsShown() and not blocked() then HideUIPanel(handle.frame) end
    end

    function handle:toggle()
        if handle.frame and handle.frame:IsShown() then handle:hide() else handle:show() end
    end

    return handle
end

-- Blizzard's group finder art on a panel itself (not on a child frame), so
-- the panel's border stays on top: an inset with the finder's background
-- from opts.insetTop down (a negative offset from the panel's top), and its
-- scroll line at opts.lineY above the list. With opts.bandBottom, also the
-- role band from just under the title bar down to that offset. Same atlases
-- and places as the finder. Returns { insetBg, insetBorder, line[, band] }
-- as a list, to show or hide together, with the fields insetBg,
-- insetBorder, line and band as well.
function BoCore.finderArt(f, opts)
    local art = {}
    if opts.bandBottom then
        art.band = f:CreateTexture(nil, "BACKGROUND", nil, 2)
        art.band:SetAtlas("groupfinder-roles-background")
        art.band:SetPoint("TOPLEFT", 2, -25)
        art.band:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -2, opts.bandBottom)
    end
    art.insetBg = f:CreateTexture(nil, "BACKGROUND", nil, 3)
    art.insetBg:SetAtlas("groupfinder-background")
    art.insetBg:SetPoint("TOPLEFT", 6, opts.insetTop - 3)
    art.insetBg:SetPoint("BOTTOMRIGHT", -5, 6)
    art.insetBorder = f:CreateTexture(nil, "BORDER")
    art.insetBorder:SetAtlas("common-insideframe")
    art.insetBorder:SetPoint("TOPLEFT", 4, opts.insetTop - 1)
    art.insetBorder:SetPoint("BOTTOMRIGHT", -4, 3)
    -- the line between form and list, at the atlas's own height
    art.line = f:CreateTexture(nil, "OVERLAY")
    art.line:SetAtlas("groupfinder-ScrollLine", true)
    art.line:SetPoint("LEFT", f, "TOPLEFT", 7, opts.lineY)
    art.line:SetPoint("RIGHT", f, "TOPRIGHT", -7, opts.lineY)
    for _, key in ipairs({ "band", "insetBg", "insetBorder", "line" }) do
        if art[key] then art[#art + 1] = art[key] end
    end
    return art
end

-- Blizzard's square icon button (the auction house's favourites button) with
-- an atlas as its icon, size x size, the icon 14 wide and centred. The
-- template sets the icon one pixel left of centre (for older art) and moves
-- it back there on every release; this art is centred, so the press
-- shift is redone here. The optional name makes it a global frame. No click handler: the caller sets OnClick and the
-- tooltip. Not secure; to be built outside combat.
function BoCore.squareButton(parent, atlas, size, name)
    local b = CreateFrame("Button", name, parent, "SquareIconButtonTemplate")
    b:SetSize(size, size)
    b:SetAtlas(atlas)
    b.Icon:SetSize(14, 14)
    b.Icon:SetPoint("CENTER")
    b:SetScript("OnMouseDown", function(self) self.Icon:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.Icon:SetPoint("CENTER") end)
    return b
end

-- Combat locks secure buttons: close before the lock sets in.
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:SetScript("OnEvent", function()
    for f in pairs(secureOpen) do HideUIPanel(f) end
end)
