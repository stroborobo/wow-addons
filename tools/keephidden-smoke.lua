-- Quartermaster's KeepHidden: after an equipment change gamepad cursor control
-- is switched off again if it was off before, never if it was on before (the
-- cursor is in use), never with an item on the cursor.
-- Usage: direnv exec . lua tools/keephidden-smoke.lua   (exit 0 ok, 1 failed)
local stubs = dofile("tools/stubs.lua")
local check, finish = stubs.checker()
local fire = stubs.frames()
local clock = stubs.clock()
_G.GetTime = function() return clock.now end

local control, cursor, calls = false, nil, 0
_G.IsGamePadCursorControlEnabled = function() return control end
_G.SetGamePadCursorControl = function(on) calls = calls + 1; control = on end
_G.GetCursorInfo = function() return cursor end
assert(loadfile("src/Bo_Quartermaster/KeepHidden.lua"))("Bo_Quartermaster", {})

-- /equip: the item is on the cursor, the equipment changes, the client turns
-- cursor control on (right away, or after `late` seconds).
local function equip(late)
    cursor = "item"; fire("CURSOR_CHANGED")
    cursor = nil; fire("CURSOR_CHANGED")
    fire("PLAYER_EQUIPMENT_CHANGED", 16)
    if late then clock.advance(late) end
    control = true
end

clock.advance(1) -- a first sample: control off
equip()
fire("PLAYER_EQUIPMENT_CHANGED", 16) -- the event lands after the flip
check("on right after the change: switched off", control, false)

clock.advance(2)
equip(0.3)
clock.advance(0.3)
check("on 0.3 s later: caught by a recheck", control, false)

-- the cursor in use: control on before the change, left alone
clock.advance(2)
control = true
clock.advance(1)
calls = 0
equip()
fire("PLAYER_EQUIPMENT_CHANGED", 16)
clock.advance(1)
check("control was on before: left alone", calls, 0)

-- an item still on the cursor: nothing
control = false
clock.advance(2)
cursor = "item"; fire("CURSOR_CHANGED"); control = true
fire("PLAYER_EQUIPMENT_CHANGED", 16)
clock.advance(1)
check("an item on the cursor: left alone", control, true)
cursor = nil

-- a change the item on the cursor caused is not a "before" sample
control = false
clock.advance(2)
cursor = "item"; fire("CURSOR_CHANGED"); control = true
clock.advance(0.6) -- samples run, but the cursor is busy
cursor = nil; fire("CURSOR_CHANGED")
clock.advance(0.6) -- frozen after the cursor event
fire("PLAYER_EQUIPMENT_CHANGED", 16)
check("sampling pauses around the cursor: still switched off", control, false)
finish()
