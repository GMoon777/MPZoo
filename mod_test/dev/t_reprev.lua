-- test: can the same change list be previewed again after its preview was cancelled?
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local Y = api.task.YieldFrame
  local ok, err = pcall(function()
    local id = MPZ.Coop.ChunkAt(Vector3:new(85.2, 2.2, -445))
    MPZ.log("TRP chunk " .. tostring(id))
    local clh = W.editors:CreateUndoOperationsHierarchy()
    local comp = clh:CreateCompositeObject({})
    clh:BeginVolumeModificationsBlock()
    clh:AddVolumeChunkToCompositeObject(comp, id, false, false)
    clh:EndVolumeModificationsBlock()
    comp:Destroy()
    local cl = clh:GetFullUndoChangeList()
    for round = 1, 3 do
      local wt, pt = api.undo.PreviewChangeList(cl)
      local n = 0
      while (wt == nil or pt == nil) and n < 300 do Y() n = n + 1 wt, pt = api.undo.PreviewChangeList(cl) end
      MPZ.log("TRP round " .. round .. " preview wt=" .. type(wt) .. " pt=" .. type(pt) .. " " .. tostring(pt) .. " after " .. n)
      if pt == nil then return end
      while not api.undo.IsOperationComplete(wt) do Y() end
      local b, k = api.undo.CanCommitPreview(pt), 0
      while b == nil and k < 600 do Y() k = k + 1 b = api.undo.CanCommitPreview(pt) end
      MPZ.log("TRP round " .. round .. " can=" .. tostring(b) .. " previewing=" .. tostring(api.undo.IsPreviewingChangeList()))
      wt = api.undo.CancelPreview(pt)
      MPZ.log("TRP cancel wt=" .. type(wt) .. " same frame previewing=" .. tostring(api.undo.IsPreviewingChangeList()) .. " complete=" .. tostring(api.undo.IsOperationComplete(wt)))
      while not api.undo.IsOperationComplete(wt) do Y() end
      MPZ.log("TRP round " .. round .. " cancelled, chunk still there=" .. tostring(MPZ.Coop.ChunkAt(Vector3:new(85.2, 2.2, -445))))
    end
  end)
  MPZ.log("TRP end " .. tostring(ok) .. " " .. tostring(err))
end)
return "started"
