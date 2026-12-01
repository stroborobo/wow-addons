-- Hush outside the game: the sounds are muted at login and again on every
-- target change, switching it off gives them back, and off stays off.
-- Usage: direnv exec . lua tools/hush-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()

local settings = stubs.settings()
local fire = stubs.frames()
local muted = {}
local function count() local n = 0 for _ in pairs(muted) do n = n + 1 end return n end
_G.MuteSoundFile = function(id) muted[id] = true end
_G.UnmuteSoundFile = function(id) muted[id] = nil end

_G.BoHushDB = nil
assert(loadfile("src/Bo_Hush/Hush.lua"))("Bo_Hush", {})
fire("ADDON_LOADED", "Bo_Other")
check("another addon's load starts nothing", BoHushDB, nil)
fire("ADDON_LOADED", "Bo_Hush")
check("nothing muted before login", count(), 0)
fire("PLAYER_LOGIN")
check("three sounds muted at login", count(), 3)
check("the big cat yawn is Reflex's now", muted[562388], nil)

muted = {} -- another addon gave them back
fire("PLAYER_TARGET_CHANGED")
check("muted again on a target change", count(), 3)

local enabled = settings.BoHush_enabled
enabled.set(false); enabled.cb(nil, false)
check("switching off gives the sounds back", count(), 0)
check("and is saved", BoHushDB.enabled, false)
fire("PLAYER_TARGET_CHANGED")
check("off stays off", count(), 0)
enabled.set(true); enabled.cb(nil, true)
check("switching on mutes right away", count(), 3)
check("the default is not saved", BoHushDB.enabled, nil)

finish()
