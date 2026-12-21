-- Removes every recorder/co-op wrapper installed so far (back to the game's own functions).
MPZ.bCoopStop = true
local n = 0
for k, f in pairs(MPZ.tUndoOrig or {}) do rawset(api.undo, k, f) n = n + 1 end
if MPZ.fnOrigCreateHierarchy then rawset(api.world.GetWorldAPIs().editors, "CreateUndoOperationsHierarchy", MPZ.fnOrigCreateHierarchy) end
MPZ.bCoop = nil
return "reset " .. n .. " undo functions"
