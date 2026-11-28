-- Lists global function calls in addon code that Forever (or, with --retail,
-- Retail) doesn't have, from the function lists in .wow-resources or
-- .wow-resources-retail (dev shell). The language server's annotations
-- follow Retail only, so they can't tell for Forever.
-- Usage: lua tools/api-check.lua [--retail] [path ...]   (default: src)
-- Exit 1 if anything is unknown; each line says file:line and the name.
--
-- TODO(feat): text scan, not a parser: it sees calls like Foo() and
-- C_Foo.Bar(), not methods (frame:Show()) or functions passed as values,
-- and a local defined in another file of the same addon counts as unknown.
-- Upgrade to a LuaLS plugin or a real parser if that gets in the way.

local args, client, root = {}, "Forever", ".wow-resources/Resources/"
for _, a in ipairs(arg) do
    if a == "--retail" then
        client, root = "Retail", ".wow-resources-retail/Resources/"
    else
        args[#args + 1] = a
    end
end

local function loadList(file)
    local chunk = loadfile(root .. file)
    if not chunk then
        io.stderr:write("missing " .. root .. file .. "; run inside the dev shell (direnv exec . lua ...)\n")
        os.exit(2)
    end
    return chunk()
end

local known = {}
local function addAll(list)
    for _, name in ipairs(list) do
        known[name] = true
    end
end
local api = loadList("GlobalAPI.lua")
addAll(api[1]) -- global API
addAll(api[2]) -- Lua API
local framexml = loadList("FrameXML.lua")
addAll(framexml[1]) -- defined by the UI code at load
addAll(framexml[2]) -- defined by load-on-demand UI addons
for _, kw in ipairs({ "if", "elseif", "while", "until", "return", "and", "or", "not", "function", "local", "in" }) do
    known[kw] = true
end

-- Blanks comments and string literals so their contents aren't read as calls;
-- newlines stay so line numbers still match.
local function strip(src)
    src = src:gsub("%-%-%[(=*)%[.-%]%1%]", function(s) return (s:gsub("[^\n]", " ")) end)
    src = src:gsub("%[(=*)%[.-%]%1%]", function(s) return (s:gsub("[^\n]", " ")) end)
    src = src:gsub("%-%-[^\n]*", "")
    src = src:gsub('"[^"\n]*"', '""'):gsub("'[^'\n]*'", "''")
    return src
end

local function definedNames(src)
    local defined = {}
    for list in src:gmatch("local%s+([%w_,%s]+)") do
        for name in list:gmatch("[%a_][%w_]*") do defined[name] = true end
    end
    for name in src:gmatch("function%s+([%a_][%w_]*)%s*%(") do defined[name] = true end
    for params in src:gmatch("function%s*[%w_.:]*%s*%(([^)]*)%)") do
        for name in params:gmatch("[%a_][%w_]*") do defined[name] = true end
    end
    for name in src:gmatch("\n([%a_][%w_]*)%s*=[^=]") do defined[name] = true end
    for names in src:gmatch("for%s+([%w_,%s]+)%s+in") do
        for name in names:gmatch("[%a_][%w_]*") do defined[name] = true end
    end
    return defined
end

local function check(path, problems)
    local f = assert(io.open(path))
    local src = strip(f:read("*a"))
    f:close()
    local defined = definedNames(src)
    local lineNo = 0
    for line in (src .. "\n"):gmatch("([^\n]*)\n") do
        lineNo = lineNo + 1
        for ns, fn in line:gmatch("(C_[%w_]+)%.([%a_][%w_]*)%s*%(") do
            if not known[ns .. "." .. fn] then
                problems[#problems + 1] = string.format("%s:%d: %s.%s not in " .. client, path, lineNo, ns, fn)
            end
        end
        for before, name in ("\n" .. line):gmatch("([^%w_.:])([%a_][%w_]*)%s*%(") do
            if not known[name] and not defined[name] and not name:match("^C_") then
                problems[#problems + 1] = string.format("%s:%d: %s not in " .. client, path, lineNo, name)
            end
        end
    end
end

local paths = #args > 0 and args or { "src" }
local problems = {}
for _, p in ipairs(paths) do
    for file in io.popen('find "' .. p .. '" -name "*.lua" | sort'):lines() do
        check(file, problems)
    end
end
for _, line in ipairs(problems) do
    print(line)
end
if #problems > 0 then
    print(#problems .. " call(s) " .. client .. " doesn't know; guarded optional calls show up too")
    os.exit(1)
end
print("all global calls exist in " .. client)
