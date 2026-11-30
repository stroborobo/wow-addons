-- Per-character tables in BoQuartermasterDB; the rule and the move from
-- the old name-realm keys are BoCore.characterStore's. Also what the
-- macro-writing files share: when macros may be written, and the "no room"
-- notice.
local _, ns = ...

-- The character's table in BoQuartermasterDB[section]; nil before the
-- character has a GUID.
function ns.characterStore(section)
    BoQuartermasterDB = BoQuartermasterDB or {}
    return BoCore.characterStore(BoQuartermasterDB, section)
end

-- The client loads the macro list some time after login, and a pass that
-- finds it empty would create duplicates. Returns true when the macros are
-- loaded; otherwise `retry` runs again in RETRY_EVERY seconds, RETRIES times,
-- then one red line says nothing was done (nothing else retries it).
local RETRIES, RETRY_EVERY = 15, 2
local tries = 0

function ns.macrosLoadedOrRetry(retry)
    if BoCore.macrosLoaded() then
        tries = 0
        return true
    end
    tries = tries + 1
    if tries < RETRIES then
        C_Timer.After(RETRY_EVERY, retry)
    elseif tries == RETRIES then
        print("|cff88ccffQuartermaster:|r |cffff6666the client never loaded the macros, nothing done|r; /reload tries again")
    end
    return false
end

-- The macro window saves its text on close and reloads on UPDATE_MACROS, so a
-- macro written while it is open replaces unsaved text. BoCore.ensureMacro
-- leaves that to the caller; every writer here asks first. While the window
-- is open `resume` waits (once, however often it is asked) and runs when the
-- window hides. Returns true when it is waiting, and the caller writes nothing.
local waiting = {}

function ns.deferWhileMacroWindowOpen(resume)
    if not (MacroFrame and MacroFrame:IsShown()) then return false end
    waiting[resume] = true
    return true
end

-- MacroFrame is load-on-demand; the hook goes on when its addon loads.
local hooked = false
local function watchMacroFrame()
    if MacroFrame and not hooked then
        hooked = true
        MacroFrame:HookScript("OnHide", function()
            local run = waiting
            waiting = {}
            for resume in pairs(run) do resume() end
        end)
    end
end
EventUtil.ContinueOnAddOnLoaded("Blizzard_MacroUI", watchMacroFrame)

-- Passes repeat all session (bags, spells), so a full macro list would say so
-- every time: true the first time a name is asked, false after.
local full = {}

function ns.firstNoRoom(name)
    if full[name] then return false end
    full[name] = true
    return true
end
