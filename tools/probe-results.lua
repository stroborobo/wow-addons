-- Prints the newest Bo_Probe runs of one client from its SavedVariables, then
-- what the long-running probes keep in their stores (BoProbeDB.results).
-- Usage: lua tools/probe-results.lua [flavor] [count]   (default _forever_ 1)
-- The client writes the file only on /reload or logout.
local flavor, count = arg[1] or "_forever_", tonumber(arg[2]) or 1
local wow = os.getenv("WOW_DIR") or "/Applications/World of Warcraft"
local accounts = io.popen('ls "' .. wow .. '/' .. flavor .. '/WTF/Account"'):read("*a")

-- Nested tables as indented "key: value" lines, keys sorted.
local function dump(value, indent)
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        if type(a) == type(b) then return a < b end
        return type(a) == "number"
    end)
    for _, k in ipairs(keys) do
        local v = value[k]
        if type(v) == "table" then
            print(indent .. tostring(k) .. ":")
            dump(v, indent .. "  ")
        else
            print(indent .. tostring(k) .. ": " .. tostring(v))
        end
    end
end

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
        local results = env.BoProbeDB and env.BoProbeDB.results
        if results and next(results) then
            print(string.format("== %s stores", account))
            dump(results, "")
        end
    end
end
if not found then
    io.stderr:write("no Bo_Probe SavedVariables for " .. flavor .. "; is the addon enabled, and did you /reload?\n")
    os.exit(1)
end
