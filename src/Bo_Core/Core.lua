-- Core: what Bo's addons share, so each rule lives in one place. Other
-- addons list it under "## Dependencies: Bo_Core" and use the global BoCore.
-- Keep it small: a bug here breaks every addon that depends on it.
--
-- One file per topic, listed in Bo_Core.toc; this one comes first and
-- creates the global the others fill.
BoCore = BoCore or {}

-- Is this value secret (Forever hides combat data from addons as "secret
-- values", which can't be compared, computed with or turned into text)? A
-- client without the concept has none. The global is read at call time.
function BoCore.isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) or false
end
