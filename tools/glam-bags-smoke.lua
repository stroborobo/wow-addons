-- Glam's bag bar against fake frames: the count adds up the free slots of the
-- normal bags only, the buttons move into the holder, the arrow folds the
-- small bags and the state is kept, Blizzard's re-layout is undone, and a
-- shift-drag saves the position.
-- Usage: direnv exec . lua tools/glam-bags-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

-- A fake region: remembers what the addon set, ignores the rest.
local function fake(name)
    local f = { name = name, shown = true, alpha = 1, scripts = {}, events = {} }
    local noop = function() end
    setmetatable(f, { __index = function(_, k)
        if k:match("^Set") or k:match("^Register") or k:match("^Clear") then return noop end
        return nil
    end })
    function f:SetParent(p) self.parent = p end
    function f:SetScale(s) self.scale = s end
    function f:SetShown(s) self.shown = s end
    function f:SetAlpha(a) self.alpha = a end
    function f:SetText(t) self.text = t end
    function f:SetTextColor(...) self.color = { ... } end
    function f:SetTexCoord(...) self.coord = { ... } end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterAllEvents() self.events = {} end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:CreateFontString() return fake("count") end
    function f:CreateTexture() return fake("tex") end
    function f:CreateMaskTexture() local m = fake("mask"); self.mask = m; return m end
    function f:AddMaskTexture(m) self.masked = m end
    function f:SetTexture(...) self.texture = { ... } end
    function f:SetAtlas(a) self.atlas = a end
    function f:GetNormalTexture() self.normal = self.normal or fake("normal"); return self.normal end
    function f:GetPushedTexture() self.pushed = self.pushed or fake("pushed"); return self.pushed end
    function f:GetHighlightTexture() self.highlight = self.highlight or fake("highlight"); return self.highlight end
    function f:SetBlendMode(b) self.blend = b end
    function f:SetFont(...) self.font = { ... } end
    function f:GetFrameLevel() return 1 end
    function f:SetPoint(...) self.point = { ... } end
    function f:GetPoint() return "TOPLEFT", nil, "TOPLEFT", 12, -34 end
    function f:EnableMouse(on) self.mouse = on end
    function f:GetChildren() return unpack(self.children or {}) end
    function f:StartMoving() self.moving = true end
    function f:StopMovingOrSizing() self.moving = false end
    return f
end

local created = {}
_G.CreateFrame = function(_, name)
    local f = fake(name)
    created[#created + 1] = f
    if name then _G[name] = f end
    return f
end
_G.UIParent = fake("UIParent")
_G.GameTooltip = fake("GameTooltip")
_G.NUM_BAG_SLOTS = 4
_G.MainMenuBarBackpackButton = fake("backpack")
MainMenuBarBackpackButton.FreeSlots = fake("freeslots")
MainMenuBarBackpackButton.icon = fake("icon")
MainMenuBarBackpackButton.SlotHighlightTexture = fake("slothighlight")
local atlases = { ["bag-main"] = true }
_G.C_Texture = { GetAtlasInfo = function(a) return atlases[a] and {} end }
for i = 0, 3 do _G["CharacterBag" .. i .. "Slot"] = fake("bag" .. i) end
_G.BagsBar = fake("bar")
BagsBar.Layout = function() end
-- what stays in Blizzard's bar: the key ring button (with a child), the reagent slot
local keyring, reagent, keyringChild = fake("keyring"), fake("reagent"), fake("keyringchild")
keyring.children = { keyringChild }
BagsBar.children = { keyring, reagent }
BagsBar.mouse, keyring.mouse, reagent.mouse, keyringChild.mouse = true, true, true, true
local combat = false
_G.InCombatLockdown = function() return combat end
local countText = fake("count")
MainMenuBarBackpackButton.CreateFontString = function() return countText end
local relayout
local blizzardUpdateTextures
_G.hooksecurefunc = function(t, name, fn)
    if t == BagsBar and name == "Layout" then relayout = fn end
    if t == MainMenuBarBackpackButton and name == "UpdateTextures" then blizzardUpdateTextures = fn end
end
local shift = false
_G.IsShiftKeyDown = function() return shift end

-- bags: backpack 7 free, bag 1 has 5, bag 2 is a quiver (family 1) with 9, bag 3 empty slot, bag 4 full
local bags = { [0] = { 7, 0 }, [1] = { 5, 0 }, [2] = { 9, 1 }, [3] = { 0, 0 }, [4] = {} }
_G.C_Container = { GetContainerNumFreeSlots = function(b) return unpack(bags[b]) end }

local ns = {}
check("normal bags only", (function()
    assert(loadfile("src/Bo_Glam/Glam.lua"))("Bo_Glam", ns) -- the base: font, mask, saved table
    assert(loadfile("src/Bo_Glam/Bags.lua"))("Bo_Glam", ns)
    return ns.freeNormalSlots(C_Container.GetContainerNumFreeSlots, 4)
end)(), 12)

-- the client's events go to every frame that asked for them
local function fire(event, ...)
    for _, f in ipairs({ unpack(created) }) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
_G.BoGlamDB = nil
fire("ADDON_LOADED", "Bo_Other")
check("another addon's load starts nothing", BoGlamDB, nil)
fire("ADDON_LOADED", "Bo_Glam")
check("saved table made", type(BoGlamDB), "table")
fire("PLAYER_LOGIN")

check("backpack is big", MainMenuBarBackpackButton.scale, 1.25)
check("count font makes up for the scale", math.floor(countText.font[2] * 1.25 + 0.5), 20)
local mask = MainMenuBarBackpackButton.mask
check("round mask is the portrait mask", mask.texture[1], "Interface\\CharacterFrame\\TempPortraitAlphaMask")
check("own icon hidden under the ring", MainMenuBarBackpackButton.icon.alpha, 0)
check("no mask needed then", MainMenuBarBackpackButton.icon.masked, nil)
check("hover highlight is the round one", MainMenuBarBackpackButton:GetHighlightTexture().atlas, "bag-main-highlight")
check("hover highlight visible", MainMenuBarBackpackButton:GetHighlightTexture().alpha, 0.6)
check("hover highlight adds light", MainMenuBarBackpackButton:GetHighlightTexture().blend, "ADD")
check("hover highlight not masked", MainMenuBarBackpackButton:GetHighlightTexture().masked, nil)
check("open-bag highlight is the round one", MainMenuBarBackpackButton.SlotHighlightTexture.atlas, "bag-main-highlight")
-- Blizzard's UpdateTextures puts the square atlas back; ours follows it
MainMenuBarBackpackButton:GetHighlightTexture():SetAtlas("square")
MainMenuBarBackpackButton:GetHighlightTexture():SetAlpha(0.4)
MainMenuBarBackpackButton.SlotHighlightTexture:SetAtlas("square")
blizzardUpdateTextures()
check("hover highlight restored after UpdateTextures", MainMenuBarBackpackButton:GetHighlightTexture().atlas, "bag-main-highlight")
check("hover alpha restored", MainMenuBarBackpackButton:GetHighlightTexture().alpha, 0.6)
MainMenuBarBackpackButton.icon:SetAlpha(1)
blizzardUpdateTextures()
check("icon hidden again after UpdateTextures", MainMenuBarBackpackButton.icon.alpha, 0)
check("open-bag highlight restored", MainMenuBarBackpackButton.SlotHighlightTexture.atlas, "bag-main-highlight")
check("Blizzard's square frame transparent", MainMenuBarBackpackButton:GetNormalTexture().alpha, 0)
check("pushed square frame transparent", MainMenuBarBackpackButton:GetPushedTexture().alpha, 0)
check("default place: just past the bar's right edge", table.concat({ ns.holder.point[1], ns.holder.point[3], ns.holder.point[4], ns.holder.point[5] }, ","), "RIGHT,RIGHT,3,0")
check("backpack moved into the holder", MainMenuBarBackpackButton.parent, ns.holder)
check("small bags are small", CharacterBag2Slot.scale, 0.6)
check("small bags moved into the holder", CharacterBag3Slot.parent, ns.holder)
check("Blizzard's own count made transparent", MainMenuBarBackpackButton.FreeSlots.alpha, 0)
check("Blizzard's bar invisible", BagsBar.alpha, 0)
check("small bags shown", CharacterBag0Slot.shown, true)

check("count: free normal slots, quiver left out", countText.text, 12)
check("count white with room", table.concat(countText.color, ","), "1,1,1")
bags[1] = { 0, 0 }; bags[0] = { 3, 0 }
ns.update()
check("count follows the bags", countText.text, 3)
bags[0] = { 0, 0 }
ns.update()
check("count shows 0 when full", countText.text, 0)
check("count red when full", countText.color[2], 0.2)

-- Blizzard's invisible bar takes no mouse: not the bar, not what stays in it
check("bar itself takes no mouse", BagsBar.mouse, false)
check("key ring button takes no mouse", keyring.mouse, false)
check("reagent slot takes no mouse", reagent.mouse, false)
check("a child of a child takes no mouse", keyringChild.mouse, false)

-- Blizzard lays out again and gives them the mouse back; in combat we wait
BagsBar.mouse, keyring.mouse, reagent.mouse = true, true, true
relayout()
check("re-layout turns the mouse off again", tostring(keyring.mouse) .. tostring(reagent.mouse), "falsefalse")
BagsBar.mouse, keyring.mouse, reagent.mouse = true, true, true
combat = true
relayout()
check("in combat nothing is touched", tostring(keyring.mouse) .. tostring(BagsBar.mouse), "truetrue")
local watch
for _, f in ipairs(created) do if f.events.PLAYER_REGEN_ENABLED then watch = f end end
combat = false
watch.scripts.OnEvent(watch, "PLAYER_REGEN_ENABLED")
check("end of combat turns the mouse off", tostring(keyring.mouse) .. tostring(reagent.mouse) .. tostring(BagsBar.mouse), "falsefalsefalse")
keyring.mouse = true
watch.scripts.OnEvent(watch, "PLAYER_REGEN_ENABLED")
check("nothing pending: left alone", keyring.mouse, true)

-- fold and unfold
ns.toggle.scripts.OnClick()
check("folded: small bags hidden", CharacterBag0Slot.shown, false)
check("folded state kept", BoGlamDB.collapsed, true)
CharacterBag0Slot.shown = true
relayout() -- Blizzard laid its bar out again
check("re-layout keeps them folded", CharacterBag0Slot.shown, false)
check("re-layout puts the backpack back", MainMenuBarBackpackButton.parent, ns.holder)
ns.toggle.scripts.OnClick()
check("unfolded: shown again", CharacterBag1Slot.shown, true)
check("unfolded state kept", BoGlamDB.collapsed, false)

-- shift-drag saves the position
ns.toggle.scripts.OnDragStart()
check("a plain drag moves nothing", ns.holder.moving, nil)
shift = true
ns.toggle.scripts.OnDragStart()
check("shift-drag moves the holder", ns.holder.moving, true)
ns.toggle.scripts.OnDragStop()
check("position saved", table.concat({ BoGlamDB.point[1], BoGlamDB.point[2], BoGlamDB.point[3], BoGlamDB.point[4] }, ","), "TOPLEFT,TOPLEFT,12,-34")

finish()
