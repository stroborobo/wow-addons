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

-- Mutes sound files (by file ID) while the situation holds and gives them back
-- when it ends. MuteSoundFile is client-wide and any addon can undo it with
-- UnmuteSoundFile (immersion addons do, see Hush), so the mutes are applied
-- again on every target change while the situation lasts. The IDs wait in
-- BoReflexDB.muted[id] until the end, so a /reload mid-situation leaves
-- nothing muted: ns.restoreLeftovers() unmutes them at the next load, and a
-- situation that still holds mutes them again.
function ns.actions.muteSounds(id, fileIDs)
    local retarget = CreateFrame("Frame")
    retarget:SetScript("OnEvent", function()
        for _, fileID in ipairs(fileIDs) do MuteSoundFile(fileID) end
    end)
    return function(on)
        local muted = BoReflexDB.muted
        if on then
            for _, fileID in ipairs(fileIDs) do MuteSoundFile(fileID) end
            muted[id] = { unpack(fileIDs) }
            retarget:RegisterEvent("PLAYER_TARGET_CHANGED")
        else
            retarget:UnregisterEvent("PLAYER_TARGET_CHANGED")
            for _, fileID in ipairs(muted[id] or fileIDs) do UnmuteSoundFile(fileID) end
            muted[id] = nil
        end
    end
end

function ns.restoreLeftovers()
    for id, old in pairs(BoReflexDB.saved) do
        for cvar, value in pairs(old) do C_CVar.SetCVar(cvar, value) end
        BoReflexDB.saved[id] = nil
    end
    for id, fileIDs in pairs(BoReflexDB.muted) do
        for _, fileID in ipairs(fileIDs) do UnmuteSoundFile(fileID) end
        BoReflexDB.muted[id] = nil
    end
end
