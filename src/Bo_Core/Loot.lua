-- The player's own loot lines in chat (CHAT_MSG_LOOT). The sender
-- argument is no help: in game it does not match UnitName("player") for
-- the player's own lines, so the line's wording decides, built from the
-- game's own strings (LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE).
local function pattern(fmt)
    local p = fmt:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
    p = p:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
    -- The game's strings end with or without a full stop (Forever's
    -- LOOT_ITEM_SELF_MULTIPLE has none); accept either.
    p = p:gsub("%%%.$", "")
    return "^" .. p .. "%.?$"
end
local MULTI = pattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local ONE = pattern(LOOT_ITEM_SELF or "You receive loot: %s.")

-- "You receive loot: |c..|Hitem:2589::|h[Linen Cloth]|h|rx2." -> link, 2;
-- someone else's line or no loot line -> nil.
function BoCore.ownLoot(message)
    local link, count = message:match(MULTI)
    if link then return link, tonumber(count) or 1 end
    link = message:match(ONE)
    if link then return link, 1 end
end
