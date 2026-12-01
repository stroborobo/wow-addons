-- Quartermaster's KeepHidden: after an equipment change the mouse cursor stays
-- hidden (gamepad freelook back on) if it was on before, never if it was off
-- before (the mouse is in use), never with an item on the cursor.
-- Usage: direnv exec . lua tools/keephidden-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()
local fire = stubs.frames()
local clock = stubs.clock()
_G.GetTime = function() return clock.now end

local freelook, cursor, calls = true, nil, 0
_G.IsGamePadFreelookEnabled = function() return freelook end
_G.SetGamePadFreeLook = function(on) calls = calls + 1; freelook = on end
_G.GetCursorInfo = function() return cursor end
assert(loadfile("src/Bo_Quartermaster/KeepHidden.lua"))("Bo_Quartermaster", {})

-- /equip: the item is on the cursor, the client switches freelook off, the
-- equipment changes, the cursor empties.
local function equip()
    cursor = "item"; fire("CURSOR_CHANGED"); freelook = false
    cursor = nil; fire("CURSOR_CHANGED")
    fire("PLAYER_EQUIPMENT_CHANGED", 16)
end

clock.advance(1) -- a first sample: freelook on
equip()
check("freelook was on: switched back on", freelook, true)

-- the client switches it off a moment after the event
clock.advance(2)
cursor = "item"; fire("CURSOR_CHANGED")
cursor = nil; fire("CURSOR_CHANGED")
fire("PLAYER_EQUIPMENT_CHANGED", 16)
freelook = false
clock.advance(0.2)
check("switched off after the event: caught by the recheck", freelook, true)

-- the mouse in use: freelook off before the change, left alone
clock.advance(2)
freelook = false
clock.advance(1)
calls = 0
equip()
clock.advance(1)
check("freelook was off before: left alone", calls, 0)

-- an item still on the cursor: nothing
freelook = true
clock.advance(2)
cursor = "item"; fire("CURSOR_CHANGED"); freelook = false
fire("PLAYER_EQUIPMENT_CHANGED", 16)
clock.advance(1)
check("an item on the cursor: left alone", freelook, false)
cursor = nil

-- a change the item on the cursor caused is not a "before" sample
freelook = true
clock.advance(2)
cursor = "item"; fire("CURSOR_CHANGED"); freelook = false
clock.advance(0.6) -- samples run, but the cursor is busy
cursor = nil; fire("CURSOR_CHANGED")
clock.advance(0.6) -- frozen after the cursor event
fire("PLAYER_EQUIPMENT_CHANGED", 16)
check("sampling pauses around the cursor: still brought back", freelook, true)
finish()
