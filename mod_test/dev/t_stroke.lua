-- Fake player: a brush stroke of the terrain tool, as the tool makes it: one small edit at each frame while the button is held
-- (a terrain hierarchy, its flags, the brush, preview, commit), and one step for undo when the button is released.
-- MPZ.tStroke = { x, y, z, n, nStep, nRadius, nStrength, bLake, bTracker, nPaint }   Result in MPZ.sStroke.
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local gt, ed = W.gameterrain, W.editors
local t = MPZ.tStroke
MPZ.sStroke = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local nDone, trk = 0, nil
  local ok, err = pcall(function()
    local Y = api.task.YieldFrame
    local nLake
    if t.bLake then
      local l = gt:FindLakesWithSphereCheck(Vector3:new(t.x, t.y, t.z), 8)
      nLake = l and l[1]
      if not nLake then error("no lake near") end
      if t.bTracker then trk = gt:CreatePinchPointTracker(nLake) end
    end
    for i = 0, (t.n or 1) - 1 do
      local v = Vector3:new(t.x + i * (t.nStep or 0), t.y, t.z)
      local h = ed:CreateTerrainUndoOperationsHierarchy()
      local cl, op = h:GetFullUndoChangeList(), h:GetTerrainEditOperation()
      gt:SetTerrainEditOpGridRenderingEnabled(op, false)
      if t.nPaint and not t.nStrength then
        gt:SetTerrainEditOpCollisionFlags(op, false, false, false, false, false, gt.CheckLakesMode_Off, false)
      else
        gt:SetTerrainEditOpCollisionFlags(op, true, false, false, true, false, gt.CheckLakesMode_Off, false)
        if nLake then gt:SetTerrainEditOpAssociatedLake(op, nLake) end
        gt:AddPushPullWithLakeSupportToChangeList(h, trk, nLake, v, t.nRadius or 5, t.nStrength or 0.5, i % 4)
      end
      if t.nPaint then gt:AddPaintVoxelColoursToChangeList(op, v, t.nRadius or 5, 1, 1, t.nPaint, 1, gt.PaintVoxelColoursMode_Lerp, false) end
      while api.undo.IsPreviewingChangeList() do Y() end
      local wt, pt = api.undo.PreviewChangeList(cl)
      while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
      while not api.undo.IsOperationComplete(wt) do Y() end
      local b, n = api.undo.CanCommitPreview(pt), 0
      while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
      if not b then api.undo.CancelPreview(pt) error("edit " .. i .. " refused here (" .. tostring(b) .. ")") end
      wt = api.undo.CommitPreview(pt)
      while not api.undo.IsOperationComplete(wt) do Y() end
      nDone = nDone + 1
    end
  end)
  if trk then pcall(function() trk:ReleaseContents() end) end
  if nDone > 0 then pcall(api.undo.Checkpoint, {}) end
  MPZ.sStroke = ok and ("DONE " .. nDone) or ("ERROR after " .. nDone .. ": " .. tostring(err))
  MPZ.log("STROKE " .. MPZ.sStroke)
end)
return "queued"
