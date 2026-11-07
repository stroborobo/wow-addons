-- Prints the newest Bo_Probe runs of one client from its SavedVariables.
-- Usage: lua tools/probe-results.lua [flavor] [count]   (default _retail_ 1)
-- The client writes the file only on /reload or logout.
local flavor, count = arg[1] or "_retail_", tonumber(arg[2]) or 1
local wow = os.getenv("WOW_DIR") or "/Applications/World of Warcraft"
local accounts = io.popen('ls "' .. wow .. '/' .. flavor .. '/WTF/Account"'):read("*a")

local found = false
for account in accounts:gmatch("[^\n]+") do
    local path = string.format("%s/%s/WTF/Account/%s/SavedVariables/Bo_Probe.lua", wow, flavor, account)
    local chunk = loadfile(path)
    if chunk then
        found = true
        local env = {}
        setfenv(chunk, env)()
        local runs = env.BoProbeDB and env.BoProbeDB.runs or {}
        for i = math.max(1, #runs - count + 1), #runs do
            local run = runs[i]
            print(string.format("== %s run %d: %s, %s, build %s, project %s",
                account, i, run.trigger, os.date("%Y-%m-%d %H:%M:%S", run.time), run.build, tostring(run.project)))
            for _, l in ipairs(run.lines) do
                print(l)
            end
        end
    end
end
if not found then
    io.stderr:write("no Bo_Probe SavedVariables for " .. flavor .. "; is the addon enabled, and did you /reload?\n")
    os.exit(1)
end
