-- test: holds a preview like an open tool does (through the hooked api.undo), so that a peer action has to suspend it.
-- MPZ.tPrevTest.bStop = true ends it. Result in MPZ.tPrevTest.
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
MPZ.tPrevTest = { sState = "starting" }
local R = MPZ.tPrevTest
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local Y = api.task.YieldFrame
  local ok, err = pcall(function()
    local id = MPZ.Coop.ChunkAt(Vector3:new(97.2, 2.2, MPZ.qzPrev or -445))
    local clh = W.editors:CreateUndoOperationsHierarchy()
    local comp = clh:CreateCompositeObject({})
    clh:BeginVolumeModificationsBlock()
    clh:AddVolumeChunkToCompositeObject(comp, id, false, false)
    clh:EndVolumeModificationsBlock()
    comp:Destroy()
    local cl = clh:GetFullUndoChangeList()
    local wt, pt = api.undo.PreviewChangeList(cl)
    while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
    R.sState = "previewing" R.nNil = 0 R.nTrue = 0
    while not R.bStop do
      local b = api.undo.CanCommitPreview(pt)
      if b == nil then R.nNil = R.nNil + 1 elseif b then R.nTrue = R.nTrue + 1 end
      R.bLast = b
      if Y() then return end
    end
    local wc = api.undo.CancelPreview(pt)
    while not api.undo.IsOperationComplete(wc) do Y() end
    R.sState = "cancelled"
  end)
  if not ok then R.sState = "error " .. tostring(err) end
end)
return "started"
