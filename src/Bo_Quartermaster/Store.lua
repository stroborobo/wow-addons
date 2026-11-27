-- Per-character tables in BoQuartermasterDB; the rule and the move from
-- the old name-realm keys are BoCore.characterStore's.
local _, ns = ...

-- The character's table in BoQuartermasterDB[section]; nil before the
-- character has a GUID.
function ns.characterStore(section)
    BoQuartermasterDB = BoQuartermasterDB or {}
    return BoCore.characterStore(BoQuartermasterDB, section)
end
