-- Characterization test for Glam's combat displays (the Auren part): loads
-- every file listed in src/Bo_Glam/Bo_Glam.toc, in order, against recording
-- fake frames and checks per class which frames and aura containers get
-- built, what they hang on, and that building waits for the end of combat.
-- Coarse on purpose: it fails when a restructure drops or moves an element,
-- not when a pixel offset changes. The fake client dispatches events to
-- every frame that registered for them, so it doesn't care which file owns
-- the bootstrap.
-- Usage: direnv exec . lua tools/glam-auren-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local created, containers
local world -- the scenario: what the fake client has and lacks
local errors -- what reached the error handler

-- A fake region: records what the addon sets and ignores the rest. A method
-- the fake doesn't know returns a fresh fake, which is what CreateAnimation
-- and friends need.
local function new(kind, name, parent, template)
    local f = { kind = kind, name = name, parent = parent, template = template, shown = true,
        alpha = 1, level = 1, points = {}, events = {}, scripts = {}, children = {} }
    setmetatable(f, { __index = function(_, k)
        if type(k) == "string" and k:match("^%u%l") then
            return function() return new("sub") end
        end
    end })
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:GetNumPoints() return #self.points end
    -- GetPoint may return secret values, which SetPoint refuses: never read
    function f:GetPoint() error("GetPoint must not be read back") end
    function f:SetParent(p) self.parent = p end
    function f:ClearAllPoints() self.points = {} end
    function f:SetAllPoints(rel) self.allPoints = rel or self.parent end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:GetSize() return self.w or 0, self.h or 0 end
    function f:SetWidth(w) self.w = w end
    function f:SetHeight(h) self.h = h end
    function f:SetScale(s) self.scale = s end
    function f:SetAlpha(a) self.alpha = a end
    function f:GetAlpha() return self.alpha end
    function f:SetShown(s) self.shown = s and true or false end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    function f:SetFrameStrata(s) self.strata = s end
    function f:SetFrameLevel(l) self.level = l end
    function f:GetFrameLevel() return self.level end
    function f:SetEnabled(e) self.enabled = e end
    function f:SetUnit(u) self.unit = u end
    function f:SetAtlas(a) self.atlas = a end
    function f:SetTexture(t) self.texture = t end
    function f:GetTexture() return self.texture end
    function f:SetText(t) self.text = t end
    function f:SetIcon(i) self.icon = i end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    function f:HookScript(n, fn) self.scripts[n] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:RegisterUnitEvent(e, u) self.events[e] = u end
    function f:UnregisterAllEvents() self.events = {} end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:GetStatusBarTexture() self.fill = self.fill or new("Texture"); return self.fill end
    function f:SetStatusBarTexture(t)
        self.statusTexture = t
        self.fill = self.fill or new("Texture")
        -- a file the fake client doesn't have loads as nothing
        if world and world.missing and world.missing[t] then self.fill.texture = nil else self.fill.texture = t end
    end
    function f:SetStatusBarColor(...) self.color = { ... } end
    function f:SetReverseFill(r) self.reverse = r end
    function f:SetMinMaxValues(a, b) self.min, self.max = a, b end
    function f:SetValue(v) self.value = v end
    function f:SetDurationBar(bar) self.durationBar = bar end
    function f:SetApplicationBar(bar, opts) self.applicationBar, self.applicationMax = bar, opts and opts.maxApplications end
    function f:CreateTexture()
        local t = new("Texture", nil, self)
        self.textures = self.textures or {}
        self.textures[#self.textures + 1] = t
        return t
    end
    function f:CreateMaskTexture() return new("Mask", nil, self) end
    function f:AddMaskTexture(m) self.masks = self.masks or {}; self.masks[#self.masks + 1] = m end
    function f:CreateFontString() return new("FontString", nil, self) end
    function f:GetChildren() return unpack(self.children) end
    if kind == "FontString" then
        f.font = { "Fonts\\ARIALN.TTF", 10, "OUTLINE" }
        function f:GetFont() return unpack(self.font) end
        function f:SetFont(...) self.font = { ... } end
    end
    if template == "ActionButtonSpellAlertTemplate" then
        f.ProcStartFlipbook, f.ProcLoop = new("sub"), new("sub")
    end
    if kind == "AuraContainer" then
        containers[#containers + 1] = f
        f.auras = {}
        local function add(mode, _, _, opts)
            local button = new("Button", nil, f)
            f.auras[#f.auras + 1] = { mode = mode, ids = opts.candidateFilters and opts.candidateFilters.includeSpellIDs,
                button = button }
            if opts.initializeFrame then opts.initializeFrame(button) end
        end
        function f:AddAuraSlot(...) add("slot", ...) end
        function f:AddAuraGroup(...) add("group", ...) end
    end
    return f
end

-- The client: frames made by CreateFrame, events dispatched to all of them.
local function install()
    created, containers = {}, {}
    _G.CreateFrame = function(kind, name, parent, template)
        local f = new(kind, name, parent, template)
        created[#created + 1] = f
        if parent and parent.children then parent.children[#parent.children + 1] = f end
        if name then _G[name] = f end
        return f
    end
end
local function fire(event, ...)
    for _, f in ipairs({ unpack(created) }) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

local function named(name) return _G[name] end
local function point(f, i) return f and f.points[i or 1] or {} end
local function count(list, pred)
    local n = 0
    for _, x in ipairs(list) do if pred(x) then n = n + 1 end end
    return n
end
local function hasId(set, id) return set and set[id] and true or false end

-- the world around the addon, per scenario
local function setup(opts)
    world = opts
    install()
    for _, name in ipairs({ "BoAurenTracked", "BoAurenSeal", "BoAurenShards", "BoAurenCreature", "BoGlamBags", "BoGlamAbsorb", "BoGlamAbsorbText" }) do
        _G[name] = nil
    end
    _G.BoGlamDB = nil
    local bars = new("Frame", "HealthBarsContainer")
    -- the health numbers: font strings of the container, anchored to it
    bars.HealthBar = new("StatusBar", "HealthBar", bars)
    bars.HealthBarMask = new("Mask", "HealthBarMask", bars)
    -- Blizzard's own shield display and the heal prediction on the health bar
    bars.HealthBar.TotalAbsorbBar = new("Frame", "TotalAbsorbBar", bars.HealthBar)
    bars.HealthBar.OverAbsorbGlow = new("Texture", "OverAbsorbGlow", bars.HealthBar)
    bars.HealthBar.MyHealPredictionBar = new("Frame", "MyHealPredictionBar", bars.HealthBar)
    for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do
        local text = new("FontString", key, bars)
        text:SetPoint("CENTER", bars, "CENTER", 0, 0)
        bars.HealthBar[key] = text
    end
    local portrait = new("Texture", "PlayerPortrait")
    _G.PlayerFrame = new("Frame", "PlayerFrame")
    PlayerFrame.PlayerFrameContent = { PlayerFrameContentMain = { HealthBarsContainer = bars } }
    PlayerFrame.PlayerFrameContainer = { PlayerPortrait = portrait }
    _G.bars, _G.portrait = bars, portrait
    _G.TargetFrame = new("Frame", "TargetFrame")
    TargetFrame.TargetFrameContainer = { Portrait = new("Texture", "TargetPortrait") }
    TargetFrame.TargetFrameContent = {}
    _G.StanceBar = new("Frame", "StanceBar")
    _G.UIParent = new("Frame", "UIParent")
    _G.GameTooltip = new("Frame", "GameTooltip")
    _G.C_AddOns = { IsAddOnLoaded = function() return false end }
    _G.hooksecurefunc = function() end
    _G.C_Texture = { GetAtlasInfo = function() return {} end }
    _G.UnitPowerType = function() return 0, "MANA" end
    _G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
    _G.CreateColor = function() return {} end
    _G.tContains = function(list, v)
        for _, x in ipairs(list) do if x == v then return true end end
        return false
    end
    _G.issecretvalue = function() return false end
    _G.Enum = { SpellBookSpellBank = { Player = 0 }, StatusBarTimerDirection = { RemainingTime = 1 } }
    _G.CustomAuraContainerAuraProcessingPolicy = { None = 0 }
    _G.C_Texture = { GetAtlasInfo = function() return {} end }
    _G.C_Spell = { GetSpellTexture = function(id) return "tex" .. id end }
    _G.C_Item = { GetItemIconByID = function(id) return "item" .. id end, GetItemCount = function() return 0 end }
    _G.C_Timer = { After = function() end }
    _G.UnitClass = function() return world.class, world.class end
    _G.InCombatLockdown = function() return world.combat or false end
    _G.UnitIsDeadOrGhost = function() return false end
    _G.IsMounted = function() return false end
    _G.UnitOnTaxi = function() return false end
    _G.GetRealZoneText = function() return "Elwynn Forest" end
    _G.UnitExists = function() return world.target or false end
    _G.UnitIsDead = function() return false end
    errors = {}
    _G.geterrorhandler = function() return function(e) errors[#errors + 1] = e end end
    _G.UnitGetTotalAbsorbs = function() return 0 end
    _G.UnitHealthMax = function() return 1000 end
    _G.GetFileIDFromPath = nil
    _G.UnitCreatureType = function() return world.creature end
    _G.RegisterStateDriver = function(frame, state, rule) world.driver = { frame = frame, state = state, rule = rule } end
    _G.C_SpellBook = {
        GetNumSpellBookSkillLines = function() return 1 end,
        GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #world.book } end,
        GetSpellBookItemInfo = function(i) return world.book[i] end,
    }
end

-- every file of the toc, in order, with one shared ns
local function loadAddon()
    assert(loadfile("src/Bo_Core/Core.lua"))("Bo_Core", {})
    local ns = {}
    for line in io.lines("src/Bo_Glam/Bo_Glam.toc") do
        local file = line:match("^(%S+%.lua)%s*$")
        if file then assert(loadfile("src/Bo_Glam/" .. file))("Bo_Glam", ns) end
    end
    return ns
end

local function login()
    fire("ADDON_LOADED", "Bo_Glam")
    fire("PLAYER_LOGIN")
end

local function spells(...)
    local book = {}
    for _, s in ipairs({ ... }) do book[#book + 1] = { name = s[1], spellID = s[2] } end
    return book
end

-- Paladin: tracked bars, seal background, missing buffs, aura glow, stance bar
setup({ class = "PALADIN", book = spells({ "Seal of Righteousness", 25742 }, { "Seal of Wisdom", 20357 },
    { "Devotion Aura", 10293 }, { "Righteous Fury", 25780 }, { "Blessing of Might", 25291 },
    { "Holy Shield", 20928 }) })
loadAddon()
login()
local tracked = named("BoAurenTracked")
check("paladin: tracked group exists", tracked ~= nil, true)
check("paladin: tracked group hangs on the PlayerFrame", tracked.parent, PlayerFrame)
check("paladin: tracked group is scaled", tracked.scale, 0.8)
check("paladin: tracked group anchored to the health bars", point(tracked)[2], _G.bars)
local trackedContainers = {}
for _, bar in ipairs(tracked.children) do
    for _, c in ipairs(bar.children) do if c.kind == "AuraContainer" then trackedContainers[#trackedContainers + 1] = c end end
end
check("paladin: four timer bars (seals, Holy Shield, Redoubt, Reckoning)", #trackedContainers, 4)
check("paladin: a timer bar for Redoubt", count(trackedContainers, function(c) return hasId(c.auras[1].ids, 20128) end), 1)
check("paladin: a timer bar for Reckoning", count(trackedContainers, function(c) return hasId(c.auras[1].ids, 20182) end), 1)
check("paladin: every timer bar has a duration bar", count(trackedContainers, function(c) return c.auras[1].button.durationBar ~= nil end), 4)
local pips = {}
for _, c in ipairs(trackedContainers) do
    if c.auras[1].button.applicationMax then pips[#pips + 1] = c.auras[1].button.applicationMax end
end
table.sort(pips)
check("paladin: stack pips on three bars", table.concat(pips, ","), "4,5,8")
local seal = named("BoAurenSeal")
check("paladin: seal background exists", seal ~= nil, true)
check("paladin: seal background hangs on the PlayerFrame", seal.parent, PlayerFrame)
check("paladin: seal background is behind", seal.strata, "BACKGROUND")
check("paladin: seal background anchored to the health bars", point(seal)[2], _G.bars)
local sealContainers = 0
for _, c in ipairs(seal.children) do if c.kind == "AuraContainer" then sealContainers = sealContainers + 1 end end
check("paladin: one seal slot per known seal", sealContainers, 2)
local cells = {}
for _, f in ipairs(PlayerFrame.children) do
    if not f.name then cells[#cells + 1] = f end
end
check("paladin: missing-buff cells (Righteous Fury, a blessing)", #cells, 2)
check("paladin: cells are scaled", cells[1].scale, 0.8)
check("paladin: cells are anchored to the health bars", point(cells[1])[2], _G.bars)
check("paladin: cells hide when quiet", count(cells[1].children, function(c) return c.events.PLAYER_DEAD end), 1)
check("paladin: nine aura containers in all", #containers, 9)
check("paladin: the aura glow sits at the stance bar", count(created, function(f)
    return f.parent == UIParent and point(f)[2] == StanceBar end), 1)
check("paladin: the stance bar follows [nostance]", world.driver and world.driver.rule, "[nostance] none; on")
local badge = named("BoAurenCreature")
check("paladin: creature badge on the TargetFrame", badge and badge.parent, TargetFrame)
check("paladin: no shard row", named("BoAurenShards"), nil)

-- the badge follows the target
check("badge: hidden without a target", badge.shown, false)
world.target, world.creature = true, "Beast"
fire("PLAYER_TARGET_CHANGED")
check("badge: shown for a beast", badge.shown, true)
world.creature = "Critter"
fire("PLAYER_TARGET_CHANGED")
check("badge: hidden for a type without an icon", badge.shown, false)

-- Warlock: shards, and missing buffs of three kinds
setup({ class = "WARLOCK", book = spells({ "Demon Armor", 11735 }, { "Create Healthstone", 5699 },
    { "Summon Imp", 688 }) })
loadAddon()
login()
local shards = named("BoAurenShards")
check("warlock: shard row exists", shards ~= nil, true)
check("warlock: shard row hangs on the PlayerFrame", shards.parent, PlayerFrame)
check("warlock: shard row anchored to the portrait", point(shards)[2], _G.portrait)
check("warlock: shard row follows the bags", shards.events.BAG_UPDATE_DELAYED, true)
cells = {}
for _, f in ipairs(PlayerFrame.children) do
    if not f.name then cells[#cells + 1] = f end
end
check("warlock: three missing-buff cells (armor, healthstone, pet)", #cells, 3)
check("warlock: only the armor is a buff container", #containers, 1)
check("warlock: a check listens to the bags", count(created, function(f)
    return f.events.BAG_UPDATE_DELAYED and f ~= shards and f.parent and f.parent.parent == PlayerFrame end), 1)
check("warlock: a check listens to the pet", count(created, function(f) return f.events.UNIT_PET == "player" end), 1)
check("warlock: no tracked bars", named("BoAurenTracked"), nil)
check("warlock: creature badge too", named("BoAurenCreature") ~= nil, true)

-- Mage: missing buffs only
setup({ class = "MAGE", book = spells({ "Arcane Intellect", 10157 }, { "Frost Armor", 7301 }) })
loadAddon()
login()
cells = {}
for _, f in ipairs(PlayerFrame.children) do
    if not f.name then cells[#cells + 1] = f end
end
check("mage: two missing-buff cells", #cells, 2)
check("mage: two containers", #containers, 2)
check("mage: no shards", named("BoAurenShards"), nil)
check("mage: no seal background", named("BoAurenSeal"), nil)

-- The other classes with missing-buff data: how many places each gets
local function placesFor(class, book)
    setup({ class = class, book = book })
    loadAddon()
    login()
    local n = 0
    for _, f in ipairs(PlayerFrame.children) do if not f.name then n = n + 1 end end
    return n
end
check("priest: Fortitude and Inner Fire", placesFor("PRIEST", spells({ "Power Word: Fortitude", 10938 }, { "Inner Fire", 10952 })), 2)
check("druid: Mark of the Wild", placesFor("DRUID", spells({ "Mark of the Wild", 9885 })), 1)
check("hunter: an aspect and the pet", placesFor("HUNTER", spells({ "Aspect of the Hawk", 25296 }, { "Call Pet", 883 })), 2)
check("shaman: a weapon imbue check", placesFor("SHAMAN", spells({ "Rockbiter Weapon", 10399 })), 1)
check("rogue: a poison check", placesFor("ROGUE", spells({ "Poisons", 2842 })), 1)
check("priest without the spells: no places", placesFor("PRIEST", spells()), 0)

-- Warrior: nothing to remind of, only the badge
setup({ class = "WARRIOR", book = spells() })
loadAddon()
login()
check("warrior: no reminders on the PlayerFrame", count(PlayerFrame.children, function(f) return f.name ~= "BoGlamAbsorb" end), 0)
check("warrior: no containers", #containers, 0)
check("warrior: creature badge", named("BoAurenCreature") ~= nil, true)

-- The shield bar: reverse fill over the health bar, secret values only
-- handed through, a plain fill if the client lacks Blizzard's texture
local secretAbsorb = setmetatable({}, { __tostring = function() error("secret") end })
setup({ class = "WARRIOR", book = spells() })
_G.issecretvalue = function(v) return v == secretAbsorb end
_G.UnitGetTotalAbsorbs = function() return secretAbsorb end
loadAddon()
login()
local shield = named("BoGlamAbsorb")
check("shield: bar exists on the PlayerFrame", shield and shield.parent, PlayerFrame)
check("shield: covers the health bar itself, not the container", shield.allPoints, _G.bars.HealthBar)
check("shield: fill cut by the health bar's mask", shield.fill.masks and shield.fill.masks[1], _G.bars.HealthBarMask)
check("shield: pattern cut by it too", shield.textures[1].masks and shield.textures[1].masks[1], _G.bars.HealthBarMask)
check("shield: fills from the right", shield.reverse, true)
check("shield: our own fill", shield.statusTexture, "Interface\\AddOns\\Bo_Glam\\media\\Shield.tga")
check("shield: tinted shield blue", table.concat(shield.color, ","), "0.7,0.85,1")
check("shield: tiled pattern on top of the fill", shield.textures and shield.textures[1].texture, "Interface\\RaidFrame\\Shield-Overlay")
check("shield: the texture carries the alpha, the bar is opaque", shield.alpha, 1)
local numbers = named("BoGlamAbsorbText")
check("shield: the numbers have a frame of their own", numbers and numbers.parent, _G.bars)
check("shield: that frame is above the shield", numbers.level > shield.level, true)
for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do
    check("shield: " .. key .. " lifted onto it", _G.bars.HealthBar[key].parent, numbers)
    check("shield: " .. key .. " anchored to the container", point(_G.bars.HealthBar[key])[2], _G.bars)
end
local anchors = {}
for _, key in ipairs({ "TextString", "LeftText", "RightText" }) do
    local p = point(_G.bars.HealthBar[key])
    anchors[#anchors + 1] = table.concat({ p[1], p[3], p[4], p[5] }, ",")
end
check("shield: the numbers sit where Blizzard's XML puts them", table.concat(anchors, " "), "CENTER,CENTER,0,0 LEFT,LEFT,2,0 RIGHT,RIGHT,-2,0")
check("Blizzard's own shield bar is invisible", _G.bars.HealthBar.TotalAbsorbBar.alpha, 0)
check("Blizzard's over-shield glow is invisible", _G.bars.HealthBar.OverAbsorbGlow.alpha, 0)
check("heal prediction is left alone", _G.bars.HealthBar.MyHealPredictionBar.alpha, 1)
check("shield: nothing went to the error handler", #errors, 0)
check("shield: range is the max health", shield.max, 1000)
check("shield: the secret value goes to the bar as it is", shield.value, secretAbsorb)
check("shield: no mouse", shield.mouse ~= true, true)
local watcher = shield.children[1]
check("shield: follows absorb changes of the player", watcher.events.UNIT_ABSORB_AMOUNT_CHANGED, "player")
check("shield: follows max health changes of the player", watcher.events.UNIT_MAXHEALTH, "player")
_G.UnitHealthMax = function() return 1200 end
fire("UNIT_MAXHEALTH", "player")
check("shield: a new max reaches the bar", shield.max, 1200)

setup({ class = "WARRIOR", book = spells(), missing = { ["Interface\\AddOns\\Bo_Glam\\media\\Shield.tga"] = true } })
loadAddon()
login()
shield = named("BoGlamAbsorb")
check("shield: if our file does not load, a plain fill", shield.statusTexture, "Interface\\Buttons\\WHITE8X8")

setup({ class = "WARRIOR", book = spells() })
_G.UnitGetTotalAbsorbs = nil
loadAddon()
login()
check("shield: no absorb function, no bar", named("BoGlamAbsorb"), nil)

-- A caught error goes to the error handler too, so BugSack records it
setup({ class = "WARRIOR", book = spells() })
local ns = loadAddon()
ns.atLogin(function() error("boom") end)
login()
check("a failing start-up function reaches the error handler", errors[1] and errors[1]:find("boom", 1, true) ~= nil, true)
setup({ class = "MAGE", book = spells({ "Frost Armor", 7301 }) })
_G.C_Spell = { GetSpellTexture = function() error("no texture") end }
loadAddon()
login()
check("a failing Auren part reaches the error handler", errors[1] and errors[1]:find("no texture", 1, true) ~= nil, true)

-- Combat at login: nothing is built until combat ends, and then only once
setup({ class = "PALADIN", combat = true, book = spells({ "Righteous Fury", 25780 }) })
loadAddon()
login()
check("combat: no badge yet", named("BoAurenCreature"), nil)
check("combat: no containers yet", #containers, 0)
world.combat = false
fire("PLAYER_REGEN_ENABLED")
check("combat over: badge built", named("BoAurenCreature") ~= nil, true)
check("combat over: containers built", #containers > 0, true)
local built = #containers
fire("PLAYER_REGEN_ENABLED")
check("a second end of combat builds nothing again", #containers, built)

finish()
