-- The "unit bars" probe against fake frames: it runs only from its menu
-- entry, logs the bar's fill, Glam's counters, and every region and child
-- of the bar and its parent, never a secret value or a font string's text,
-- and says so when a bar or Glam's table is missing.
-- Usage: direnv exec . lua tools/probe-unitbars-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local t = 0
function GetTime() t = t + 0.5; return t end
function GetBuildInfo() return "0.0.0", "0", "stub", 0 end
time = os.time
date = os.date
SlashCmdList = {}
local onEvent
function CreateFrame()
    return { RegisterEvent = function() end, UnregisterAllEvents = function() end,
        UnregisterEvent = function() end, SetScript = function(_, _, f) onEvent = onEvent or f end }
end
function GetNumMacros() return 0, 0 end
function geterrorhandler() return function() end end
C_Timer = { After = function(_, f) f() end, NewTicker = function() return { Cancel = function() end } end }
local secret = setmetatable({}, { __tostring = function() error("printed a secret") end,
    __concat = function() error("joined a secret") end })
_G.issecretvalue = function(v) return rawequal(v, secret) end

-- a region that answers what the probe asks
local function region(kind, answers)
    local r = {}
    local function getter(name, ...)
        local values = { ... }
        r[name] = function() return unpack(values) end
    end
    getter("GetObjectType", kind)
    for name, values in pairs(answers or {}) do getter(name, unpack(values)) end
    return r
end
local function frame(kind, answers, regions, children)
    local f = region(kind, answers)
    f.GetRegions = function() return unpack(regions or {}) end
    f.GetChildren = function() return unpack(children or {}) end
    return f
end

local overlay = region("Texture", { GetDrawLayer = { "OVERLAY", 2 }, GetTexture = { secret }, GetAtlas = { "Some-Atlas" },
    GetVertexColor = { 1, 0.5, 0.25, 1 }, GetBlendMode = { "ADD" }, IsDesaturated = { false }, IsShown = { true }, GetAlpha = { 1 } })
local fill = region("Texture", { GetDrawLayer = { "ARTWORK", 0 }, GetTexture = { "Interface\\AddOns\\Bo_Glam\\media\\Bar.tga" },
    GetVertexColor = { 0, 1, 0, 1 }, IsDesaturated = { false }, IsShown = { true }, GetAlpha = { 1 } })
local text = region("FontString", { GetDrawLayer = { "OVERLAY", 1 }, IsShown = { true } })
function text.GetText() error("the text may be secret: never read it") end
local inner = frame("Frame", { GetFrameLevel = { 7 }, GetFrameStrata = { "MEDIUM" }, IsShown = { true } }, { region("Texture", { GetDrawLayer = { "BACKGROUND", 0 } }) })
local healthBar = frame("StatusBar", { GetFrameLevel = { 5 }, GetFrameStrata = { "MEDIUM" }, IsShown = { true },
    GetStatusBarColor = { 0, 1, 0 }, GetFillStyle = { "STANDARD" } }, {}, { inner })
function healthBar.GetStatusBarTexture() return fill end
local container = frame("Frame", { GetName = { "HealthBarsContainer" }, GetFrameLevel = { 4 }, IsShown = { true } }, { overlay, text }, { healthBar })
container.HealthBar, container.Overlay = healthBar, overlay
healthBar.GetParent = function() return container end
container.GetParent = function() return frame("Frame") end
_G.PlayerFrame = { PlayerFrameContent = { PlayerFrameContentMain = { HealthBarsContainer = container } } }

local ns = {}
assert(loadfile("src/Bo_Probe/Probe.lua"))("Bo_Probe", ns)
assert(loadfile("src/Bo_Probe/Probes.lua"))("Bo_Probe", ns)
local entry
for _, item in ipairs(BoStuffMenu or {}) do
    if item.text == "Probe: unit bars" then entry = item end
end
check("a menu entry \"Probe: unit bars\"", entry ~= nil, true)

onEvent()
local login = BoProbeDB.runs[#BoProbeDB.runs]
local function joined(run) return table.concat(run.lines, "\n") end
check("not run at login", joined(login):find("unitbars", 1, true), nil)

_G.BoGlamUnitBars = { built = true, hooked = 12, applied = 4, already = 9, errors = 0, calls = {} }
entry.func()
local out = joined(BoProbeDB.runs[#BoProbeDB.runs])
check("Glam's counters logged", out:find("applied", 1, true) ~= nil and out:find("hooked", 1, true) ~= nil, true)
check("the fill's texture and colour logged", out:find("Bar.tga", 1, true) ~= nil and out:find("rgba=0.000,1.000,0.000,1.000", 1, true) ~= nil, true)
check("the status bar colour logged", out:find("statusbar color\"  \"0.000,1.000,0.000\"", 1, true) ~= nil, true)
check("an overlay region of the parent is listed with its atlas, blend and layer",
    out:find("atlas=Some-Atlas", 1, true) ~= nil and out:find("blend=ADD", 1, true) ~= nil and out:find("layer=OVERLAY,2.000", 1, true) ~= nil, true)
check("its parentKey is named", out:find("key=Overlay", 1, true) ~= nil, true)
check("a secret texture is logged as secret", out:find("tex=<secret>", 1, true) ~= nil, true)
check("a font string is listed, its text never read", out:find("FontString", 1, true) ~= nil, true)
check("children are followed", out:find("child", 1, true) ~= nil and out:find("level=7", 1, true) ~= nil, true)
check("a bar that is not there is said so", out:find("\"player mana\"  \"bar not found\"", 1, true) ~= nil, true)

_G.BoGlamUnitBars = nil
entry.func()
check("Glam's table missing is said so", joined(BoProbeDB.runs[#BoProbeDB.runs]):find("missing", 1, true) ~= nil, true)

finish()
