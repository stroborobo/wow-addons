-- Rule 7 of "Working with Bo" (README.md): "gamepad", never "pad". Fails
-- when our own text says "pad" for the gamepad, and prints file:line.
-- Scans the tracked text files: README.md, CLAUDE.md, data/*.md (whole
-- lines, code spans included), the comments and string literals of Lua
-- files, the comments and quoted strings of shell scripts. Code itself is
-- not scanned, so a layout variable `pad` or `PAD` passes. Not a hit: the
-- words d-pad, gamepad, touchpad (no word break before "pad"), identifiers
-- and key names (`PADLSHOULDER`, `C_GamePad`: letters around "pad").
-- Third-party and generated folders (.wow-*, testdata/, patches/,
-- plugins/) are not tracked text of ours and are skipped.
-- Usage: lua tools/test-pad-word.lua   (exit 1 on a hit)

-- Leftovers that are not the gamepad. `contains` is a plain substring of
-- the line; each entry needs a reason.
local ALLOW = {
    { file = "src/Bo_Probe/Probes.lua", contains = 'find("PAD")',
      reason = "binding key names contain PAD (PADLSHOULDER); not prose" },
    { file = "src/Bo_Zap/Window.lua", contains = "icons (PAD)",
      reason = "names the layout constant PAD (padding)" },
    { file = "tools/gamepad.sh", contains = "wow-pad",
      reason = "temp folder name of the virtual gamepad; file names are not prose" },
    { file = "tools/gamepad.sh", contains = 'pad.fifo',
      reason = "file name" },
    { file = "tools/gamepad.sh", contains = 'pad.pid',
      reason = "file name" },
    { file = "README.md", contains = 'no "pad" for the gamepad',
      reason = "the rule quotes the word it forbids" },
    { file = "README.md", contains = 'never "pad"',
      reason = "the rule quotes the word it forbids" },
    { file = "README.md", contains = 'fails for "pad"',
      reason = "the rule quotes the word it forbids" },
}

local root = (arg[0]:match("^(.*)/tools/[^/]*$")) or "."

local function lines(path)
    local f = assert(io.open(root .. "/" .. path))
    local t = {}
    for l in f:lines() do t[#t + 1] = l end
    f:close()
    return t
end

local tracked = {}
do
    local p = assert(io.popen("cd '" .. root .. "' && git ls-files -z"))
    local all = p:read("*a")
    p:close()
    for path in all:gmatch("([^%z]+)") do tracked[#tracked + 1] = path end
end

-- true when `text` has "pad" as a word of its own, not part of d-pad
local function hasPad(text)
    local low = text:lower()
    local init = 1
    while true do
        local s, e = low:find("pads?", init)
        if not s then return false end
        local before, after = low:sub(s - 1, s - 1), low:sub(e + 1, e + 1)
        local wordBefore = before:match("[%w_]") ~= nil
        local wordAfter = after:match("[%w_]") ~= nil
        local dpad = low:sub(s - 2, s - 1) == "d-"
        if not (wordBefore or wordAfter or dpad) then return true end
        init = e + 1
    end
end

-- The prose of a Lua line: comment text and string literals. `state` carries
-- an open long string or long comment over lines.
local function luaProse(src)
    local out, state = {}, nil
    for n, l in ipairs(src) do
        local prose = {}
        local i = 1
        while i <= #l do
            if state then
                local e = l:find("]" .. state .. "]", i, true)
                prose[#prose + 1] = l:sub(i, e and e - 1 or #l)
                if e then i = e + #state + 2; state = nil else i = #l + 1 end
            else
                local c = l:sub(i, i)
                if l:sub(i, i + 1) == "--" then
                    local eq = l:match("^%-%-%[(=*)%[", i)
                    if eq then
                        state = eq; i = i + 4 + #eq
                    else
                        prose[#prose + 1] = l:sub(i + 2); i = #l + 1
                    end
                elseif c == '"' or c == "'" then
                    local j = i + 1
                    while j <= #l and l:sub(j, j) ~= c do
                        if l:sub(j, j) == "\\" then j = j + 1 end
                        j = j + 1
                    end
                    prose[#prose + 1] = l:sub(i + 1, j - 1); i = j + 1
                elseif c == "[" and l:match("^%[=*%[", i) then
                    state = l:match("^%[(=*)%[", i); i = i + 2 + #state
                else
                    i = i + 1
                end
            end
        end
        if state then prose[#prose + 1] = "" end
        out[n] = table.concat(prose, " ")
    end
    return out
end

-- Shell: a `#` comment (at line start or after a space) and quoted strings.
local function shellProse(src)
    local out = {}
    for n, l in ipairs(src) do
        local prose = {}
        local c = l:match("^%s*#(.*)$") or l:match("%s#(.*)$")
        if c then prose[#prose + 1] = c end
        for q in l:gmatch('"([^"]*)"') do prose[#prose + 1] = q end
        for q in l:gmatch("'([^']*)'") do prose[#prose + 1] = q end
        out[n] = table.concat(prose, " ")
    end
    return out
end

local function allowed(path, line)
    for _, a in ipairs(ALLOW) do
        if a.file == path and line:find(a.contains, 1, true) then return true end
    end
    return false
end

local hits, scanned = {}, 0
for _, path in ipairs(tracked) do
    local kind
    if path == "README.md" or path == "CLAUDE.md" or path:match("^data/[^/]*%.md$") then
        kind = "md"
    elseif path:match("%.lua$") and not path:match("^testdata/") then
        kind = "lua"
    elseif path:match("%.sh$") then
        kind = "sh"
    end
    -- this file spells out the word it looks for
    if kind and path ~= "tools/test-pad-word.lua" then
        scanned = scanned + 1
        local src = lines(path)
        local prose = kind == "md" and src or kind == "lua" and luaProse(src) or shellProse(src)
        for n, text in ipairs(prose) do
            if hasPad(text) and not allowed(path, src[n]) then
                hits[#hits + 1] = string.format("%s:%d: %s", path, n, src[n]:match("^%s*(.-)%s*$"))
            end
        end
    end
end

-- Self-check of the matcher, so a broken scanner cannot pass for a clean repo.
assert(hasPad("press the pad button") and hasPad("Pad."), "matcher misses pad")
assert(not hasPad("d-pad, gamepad, touchpad, PADLSHOULDER, C_GamePad, padding"), "matcher flags non-hits")
assert(scanned > 20, "scanned only " .. scanned .. " files")

if #hits > 0 then
    io.stderr:write("\"pad\" for the gamepad (README.md, Working with Bo, rule 7): say gamepad\n")
    for _, h in ipairs(hits) do io.stderr:write("  " .. h .. "\n") end
    os.exit(1)
end
print("pad word: " .. scanned .. " files clean")
