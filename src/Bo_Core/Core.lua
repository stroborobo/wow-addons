-- Core: what Bo's addons share, so each rule lives in one place. Other
-- addons list it under "## Dependencies: Bo_Core" and use the global BoCore.
-- Keep it small: a bug here breaks every addon that depends on it.
--
-- One file per topic, listed in Bo_Core.toc; this one comes first and
-- creates the global the others fill.
BoCore = BoCore or {}
