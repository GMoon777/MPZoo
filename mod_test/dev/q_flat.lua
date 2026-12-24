-- Probe: what the game says about the ground under a new part of each kind named in MPZ.tFlatNames (the object's flatten
-- toggle state: editors.FlattenTerrain_LockedAlwaysFlatten 0, _LockedNeverFlatten 1, _Unlocked 2). Each part is made as a
-- placement makes it, in a hierarchy that is never previewed; its name is written before it is tried. Result in MPZ.sFlat.
local W = api.world.GetWorldAPIs()
local ed = W.editors
MPZ.sFlat = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local r = {}
  for _, s in ipairs(MPZ.tFlatNames) do
    MPZ.log("FLAT trying " .. s)
    local ok, st = pcall(function()
      local h = ed:CreateUndoOperationsHierarchy()
      local tok = api.entity.CreateRequestCompletionToken()
      local c = h:CreateNewPart(s, tok)
      local n = 0
      while not api.entity.HaveRequestsCompleted(tok) and n < 600 do if api.task.YieldFrame() then return "stopped" end n = n + 1 end
      local o = h:StartEditingPart_Scenery(c)
      return tostring(o:GetFlattenTerrainToggleState())
    end)
    r[#r + 1] = s .. "=" .. tostring(st):sub(1, 40)
    collectgarbage()
    for _ = 1, 5 do api.task.YieldFrame() end
  end
  MPZ.sFlat = table.concat(r, " ")
  MPZ.log("FLAT " .. MPZ.sFlat)
end)
return "queued"
