-- A tooltip that follows the modifier keys. Blizzard's item buttons (and
-- Baganator's, which copies them) refill their tooltip when Shift or Ctrl
-- changes, so addons like AllTheThings can show more while one is held. The
-- game does this by polling: GameTooltip_OnUpdate calls owner:UpdateTooltip()
-- every fraction of a second. A tooltip filled once in OnEnter misses it.
-- BoCore.showTooltip(owner, fill) shows the tooltip and gives the owner that
-- method.
local function show(owner, fill)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    fill(GameTooltip)
    GameTooltip:Show()
end

-- fill(tooltip) puts the content on the tooltip, after SetOwner.
function BoCore.showTooltip(owner, fill)
    owner.UpdateTooltip = function() show(owner, fill) end
    show(owner, fill)
end
