-- WoW API stubs that several offline tests in tools/ need alike. Load from
-- the repo root, as the tests load the addons:
--   local stubs = dofile("tools/stubs.lua")
-- Each function installs its globals fresh, so a test that reloads an addon
-- calls it again for a clean state.
local stubs = {}

-- Settings panel: options register and are kept by variable name, so a test
-- can call a setting's getter, setter and change callback.
function stubs.settings()
    local byVariable = {}
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return {}, { AddInitializer = function() end } end,
        RegisterAddOnCategory = function() end,
        VarType = { Boolean = "boolean", String = "string", Number = "number" },
        RegisterProxySetting = function(_, variable, _, _, default, get, set)
            local s = { get = get, set = set, default = default }
            function s:SetValueChangedCallback(cb) self.cb = cb end
            function s:SetValue(value) set(value) end
            byVariable[variable] = s
            return s
        end,
        CreateCheckbox = function() end,
        CreateDropdown = function() end,
        CreateSliderOptions = function(min, max, rate)
            local o = { min = min, max = max, rate = rate }
            function o:SetLabelFormatter() end
            return o
        end,
        CreateSlider = function(_, setting, options) setting.options = options end,
    }
    _G.CreateSettingsListSectionHeaderInitializer = function() end
    -- the button's click handler is kept on byVariable.buttons[text]
    byVariable.buttons = {}
    _G.CreateSettingsButtonInitializer = function(_, text, onClick) byVariable.buttons[text] = onClick end
    return byVariable
end

-- Event frames: CreateFrame records each frame's events; the returned fire
-- calls every frame registered for an event, in creation order.
function stubs.frames()
    local frames = {}
    _G.CreateFrame = function()
        local f = { ev = {} }
        function f:RegisterEvent(e) self.ev[e] = true end
        f.RegisterUnitEvent = f.RegisterEvent
        function f:UnregisterEvent(e) self.ev[e] = nil end
        function f:SetScript(_, fn) self.fn = fn end
        frames[#frames + 1] = f
        return f
    end
    return function(e, ...) for _, f in ipairs(frames) do if f.ev[e] then f.fn(f, e, ...) end end end
end

-- A manual clock behind C_Timer: nothing runs until the test advances it,
-- so timer races play out the same on every run.
function stubs.clock()
    local clock = { now = 0, timers = {} }
    local function timer(d, fn, n)
        local t = { at = clock.now + d, fn = fn, d = d, n = n or 1 }
        function t:Cancel() self.dead = true end
        clock.timers[#clock.timers + 1] = t
        return t
    end
    _G.C_Timer = { After = function(d, fn) timer(d, fn) end, NewTimer = timer,
        NewTicker = function(d, fn, n) return timer(d, fn, n or math.huge) end }
    function clock.advanceTo(to)
        local timers = clock.timers
        while true do
            table.sort(timers, function(a, b) return a.at < b.at end)
            local t = timers[1]
            if not t or t.at > to then break end
            table.remove(timers, 1); clock.now = t.at
            if not t.dead then
                t.fn(); t.n = t.n - 1
                if t.n > 0 and not t.dead then t.at = clock.now + t.d; timers[#timers + 1] = t end
            end
        end
        clock.now = to
    end
    function clock.advance(seconds) clock.advanceTo(clock.now + seconds) end
    return clock
end

-- check prints ok/FAIL per case and goes on; finish ends the script with
-- exit 1 if any case failed, so a failure further up isn't lost.
function stubs.checker()
    local failed = false
    local function check(what, got, want)
        io.write((got == want and "ok   " or "FAIL ") .. what .. "\n")
        if got ~= want then io.write("  got:  " .. tostring(got) .. "\n  want: " .. tostring(want) .. "\n") end
        failed = failed or got ~= want
    end
    local function finish()
        if failed then os.exit(1) end
        io.write("ok\n")
    end
    return check, finish
end

return stubs
