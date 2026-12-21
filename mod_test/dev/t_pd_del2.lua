-- test: a fake local player demolishes two chunks of path A (brush) then removes path B whole (path tool), through the hooked game functions
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local vol, ed = W.volumes, W.editors
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local Y = api.task.YieldFrame
  local function commit(clh, what)
    local cl = clh:GetFullUndoChangeList()
    local wt, pt = api.undo.PreviewChangeList(cl)
    while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
    while not api.undo.IsOperationComplete(wt) do Y() end
    local b, n = api.undo.CanCommitPreview(pt), 0
    while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
    if not b then MPZ.log("TPD " .. what .. " cannot commit " .. tostring(b)) api.undo.CancelPreview(pt) return end
    wt = api.undo.CommitPreview(pt)
    while not api.undo.IsOperationComplete(wt) do Y() end
    api.undo.Checkpoint({})
    MPZ.log("TPD " .. what .. " committed")
  end
  local ok, err = pcall(function()
    -- 1. brush demolition of the chunks of path A found at two points
    local ids, seen = {}, {}
    for _, z in ipairs({ MPZ.qz2 or -460 }) do
      local id, d = MPZ.Coop.ChunkAt(Vector3:new(85.2, 2.2, z))
      MPZ.log("TPD chunk at z=" .. z .. " -> " .. tostring(id) .. " d=" .. tostring(d))
      if id and not seen[id] then seen[id] = true ids[#ids + 1] = id end
    end
    local clh = ed:CreateUndoOperationsHierarchy()
    local comp = clh:CreateCompositeObject({})
    clh:BeginVolumeModificationsBlock()
    for _, id in ipairs(ids) do clh:AddVolumeChunkToCompositeObject(comp, id, false, false) end
    clh:EndVolumeModificationsBlock()
    comp:Destroy()
    commit(clh, "brush")
  end)
  if not ok then MPZ.log("TPD error " .. tostring(err)) end
end)
return "started"
