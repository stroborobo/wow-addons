-- The Warlock's displays: missing-buff reminders (armor, healthstone, pet)
-- and the soul shards under the portrait.
local _, ns = ...

local idsOf = ns.idsOf

ns.addRanks({
    ["Demon Skin"] = { 687, 696, 20798 },
    ["Demon Armor"] = { 706, 1086, 11733, 11734, 11735, 12956, 13787 },
    ["Fel Armor"] = { 403619 },
})

-- item IDs, from the WeakAuras and from memory
local HEALTHSTONES = { 5512, 5511, 5509, 5510, 9421, 22103, 22104, 22105,
    19004, 19005, 19006, 19007, 19008, 19009, 19010, 19011, 19012, 19013 }

-- Soul shards as five bowls under the portrait, as the TBC WeakAura had
-- them: bowl i is full with at least i shards, the first one shows the
-- count above five. Shards are items in Forever, so the count stays
-- readable in combat.
local SOUL_SHARD = 6265

local function soulShards()
    local portrait = PlayerFrame.PlayerFrameContainer and PlayerFrame.PlayerFrameContainer.PlayerPortrait
    local row = CreateFrame("Frame", "BoAurenShards", PlayerFrame)
    row:SetSize(4 * 11 + 20, 26)
    if portrait then
        row:SetPoint("CENTER", portrait, "BOTTOM", -1, -20)
    else
        row:SetPoint("CENTER", PlayerFrame, "BOTTOMLEFT", 58, 0)
    end
    row:SetFrameLevel(PlayerFrame:GetFrameLevel() + 10)
    -- the atlas the WeakAura used; the item icon if this client lacks it
    local atlas = C_Texture.GetAtlasInfo("Warlock-ReadyShard") ~= nil
    local full = {}
    for i = 1, 5 do
        local x = (i - 3) * 11
        -- the left bowl lies on top, so the full ones cover the empty ones
        local layer = (5 - i) * 2 - 4
        local empty = row:CreateTexture(nil, "ARTWORK", nil, layer)
        local fill = row:CreateTexture(nil, "ARTWORK", nil, layer + 1)
        if atlas then
            -- the WeakAura stretched the atlas to 17 x 22 at scale 1.2
            empty:SetAtlas("Warlock-EmptyShard")
            fill:SetAtlas("Warlock-ReadyShard")
            empty:SetSize(20, 26)
            -- its offset 1 grows the full bowl on each side (area anchoring)
            fill:SetSize(22, 29)
        else
            local icon = C_Item.GetItemIconByID(SOUL_SHARD)
            empty:SetTexture(icon)
            empty:SetDesaturated(true)
            empty:SetVertexColor(0.3, 0.3, 0.3)
            fill:SetTexture(icon)
            empty:SetSize(11, 11)
            fill:SetSize(11, 11)
        end
        empty:SetPoint("CENTER", row, "CENTER", x, 0)
        fill:SetPoint("CENTER", row, "CENTER", x, 0)
        full[i] = fill
    end
    local count = row:CreateFontString(nil, "OVERLAY")
    count:SetFont(STANDARD_TEXT_FONT, 15, "THICKOUTLINE")
    count:SetPoint("CENTER", full[1], "CENTER", 0, 2)
    local function update()
        local n = C_Item.GetItemCount(SOUL_SHARD)
        for i = 1, 5 do full[i]:SetShown(n >= i) end
        count:SetText(n)
        count:SetShown(n > 5)
    end
    row:RegisterEvent("BAG_UPDATE_DELAYED")
    row:RegisterEvent("PLAYER_ENTERING_WORLD")
    row:SetScript("OnEvent", update)
    update()
end

ns.classes.WARLOCK = {
    missing = function(m)
        m.buff(idsOf(m.known, "Demon Skin", "Demon Armor", "Fel Armor"))
        if m.knowsAny("Create Healthstone") then m.check(ns.noneInBags(HEALTHSTONES)) end
        local summon = m.knowsAny("Summon Imp", "Summon Voidwalker", "Summon Succubus",
            "Summon Felhunter", "Summon Felguard")
        if summon then m.check(ns.noPet(m.texture(summon))) end
    end,
    extras = function(run) run("soul shards", soulShards) end,
}
