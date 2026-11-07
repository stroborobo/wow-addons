-- The probes an agent changes between runs. Each ns.add(name, fn) runs at
-- login and on /probe; log(...) writes one line into BoProbeDB.
local _, ns = ...

ns.add("client", function(log)
    log("build", GetBuildInfo())
    log("project", WOW_PROJECT_ID, "gamepad", C_GamePad and C_GamePad.IsEnabled and C_GamePad.IsEnabled())
end)
