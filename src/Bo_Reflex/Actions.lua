-- Actions: what happens when a situation starts and ends. An action is a
-- function act(on): on = true when its situation starts, false when it ends.
-- Tracking.lua adds one more.
local _, ns = ...

ns.actions = {}

-- Sets console variables while the situation holds and puts the old values
-- back when it ends. The old values wait in BoReflexDB.saved[id] until then,
-- so a disconnect or /reload mid-situation doesn't leave them changed:
-- ns.restoreLeftovers() puts them back at the next load. A cvar the client
-- doesn't have is skipped. A slider moved meanwhile is overwritten by the
-- restore.
--
-- TODO(fix): two rules on the same cvar would restore each other's value;
-- none overlap yet. Keep one saved value per cvar if that changes.
function ns.actions.cvars(id, values)
    return function(on)
        local saved = BoReflexDB.saved
        if on then
            if saved[id] then return end -- already set
            local old = {}
            for cvar, value in pairs(values) do
                local current = C_CVar.GetCVar(cvar)
                if current ~= nil then
                    old[cvar] = current
                    C_CVar.SetCVar(cvar, value)
                end
            end
            saved[id] = old
        elseif saved[id] then
            for cvar, value in pairs(saved[id]) do C_CVar.SetCVar(cvar, value) end
            saved[id] = nil
        end
    end
end

function ns.restoreLeftovers()
    for id, old in pairs(BoReflexDB.saved) do
        for cvar, value in pairs(old) do C_CVar.SetCVar(cvar, value) end
        BoReflexDB.saved[id] = nil
    end
end
