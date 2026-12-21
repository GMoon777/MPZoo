-- Fake player: one stroke of the terrain push/pull brush at MPZ.tTer = { x, y, z }, through the same (recorded) calls as the
-- game's terrain tool: a terrain hierarchy, collision flags, gameterrain:AddPushPullWithLakeSupportToChangeList, preview, commit.
-- Result in MPZ.sTerState.
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local gt, ed = W.gameterrain, W.editors
local t = MPZ.tTer
local v = Vector3:new(t.x, t.y, t.z)
MPZ.sTerState = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, err = pcall(function()
    local Y = api.task.YieldFrame
    local h = ed:CreateTerrainUndoOperationsHierarchy()
    local op = h:GetTerrainEditOperation()
    gt:SetTerrainEditOpCollisionFlags(op, true, false, false, true, true, gt.CheckLakesMode_WhenTerrainCollisionEnabled, false)
    gt:SetTerrainEditOpGridRenderingEnabled(op, false)
    gt:AddPushPullWithLakeSupportToChangeList(h, nil, nil, v, t.nRadius or 5, t.nStrength or 0.5, 3)
    local cl = h:GetFullUndoChangeList()
    while api.undo.IsPreviewingChangeList() do Y() end
    local wt, pt = api.undo.PreviewChangeList(cl)
    while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
    while not api.undo.IsOperationComplete(wt) do Y() end
    local b, n = api.undo.CanCommitPreview(pt), 0
    while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
    if b then
      wt = api.undo.CommitPreview(pt)
      while not api.undo.IsOperationComplete(wt) do Y() end
      api.undo.Checkpoint({})
      MPZ.sTerState = "committed"
    else
      wt = api.undo.CancelPreview(pt)
      MPZ.sTerState = "refused locally"
    end
  end)
  if not ok then MPZ.sTerState = "error " .. tostring(err) end
  MPZ.log("TER " .. MPZ.sTerState)
end)
return "queued"
