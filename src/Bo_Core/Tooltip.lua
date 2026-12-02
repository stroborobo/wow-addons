-- A tooltip that follows the modifier keys. Blizzard's item buttons refill
-- their tooltip when Shift or Ctrl changes (addons like AllTheThings show
-- more while one is held); a tooltip filled once in OnEnter doesn't.
-- BoCore.showTooltip(owner, fill) shows it and remembers the owner; one
-- shared frame refills it on MODIFIER_STATE_CHANGED for as long as
-- GameTooltip still belongs to that owner.
local active -- { owner, fill } of the tooltip shown last
local watcher

local function show(owner, fill)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    fill(GameTooltip)
    GameTooltip:Show()
end

local function onModifier()
    if not active then return end
    if GameTooltip:IsShown() and GameTooltip:GetOwner() == active.owner then
        show(active.owner, active.fill)
    else
        active = nil
    end
end

-- fill(tooltip) puts the content on the tooltip, after SetOwner.
function BoCore.showTooltip(owner, fill)
    if not watcher then
        watcher = CreateFrame("Frame")
        watcher:RegisterEvent("MODIFIER_STATE_CHANGED")
        watcher:SetScript("OnEvent", onModifier)
    end
    active = { owner = owner, fill = fill }
    show(owner, fill)
end
