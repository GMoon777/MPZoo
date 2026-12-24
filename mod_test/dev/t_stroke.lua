-- Fake player: a brush stroke of the terrain tool, as the tool makes it: one small edit at each frame while the button is held
-- (a terrain hierarchy, its flags, the brush, preview, commit), and one step for undo when the button is released.
-- MPZ.tStroke = { x, y, z, n, nStep, nRadius, nStrength, bLake, bTracker, nPaint, bKeep, sBrush = "shrink" | "smooth" | "flatten" | "terrace", xl, zl, nLakeR, nBatch }   Result in MPZ.sStroke.
-- (bKeep: the tracker of the lake is kept in MPZ.oTrk, as the tool keeps its own to offer a cut where the lake got pinched)
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local gt, ed = W.gameterrain, W.editors
local t = MPZ.tStroke
MPZ.sStroke = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local nDone, trk, hB = 0, nil, nil
  local nT0 = api.time.GetTotalTimeUnscaled()
  local ok, err = pcall(function()
    local Y = api.task.YieldFrame
    local nLake
    if t.bLake then
      -- (xl, zl: a point in the lake the tool is tied to, when the stroke starts nearer to another)
      local l = gt:FindLakesWithSphereCheck(Vector3:new(t.xl or t.x, t.y, t.zl or t.z), t.nLakeR or 8)
      nLake = l and l[1]
      if not nLake then error("no lake near") end
      if t.bTracker then
        -- (the tracker a stroke before this one kept is let go first)
        if MPZ.oTrk then pcall(function() MPZ.oTrk:ReleaseContents() end) MPZ.oTrk = nil end
        trk = gt:CreatePinchPointTracker(nLake)
      end
    end
    for i = 0, (t.n or 1) - 1 do
      local v = Vector3:new(t.x + i * (t.nStep or 0), t.y, t.z)
      -- (nBatch: that many edits of the stroke in one change, to see whether the ground comes out as with one change each)
      local bFirst = not hB
      local h = hB or ed:CreateTerrainUndoOperationsHierarchy()
      hB = ((t.nBatch or 1) > 1 and (i + 1) % t.nBatch ~= 0 and i < (t.n or 1) - 1) and h or nil
      local cl, op = h:GetFullUndoChangeList(), h:GetTerrainEditOperation()
      if bFirst then gt:SetTerrainEditOpGridRenderingEnabled(op, false) end
      if t.nPaint and not t.nStrength then
        gt:SetTerrainEditOpCollisionFlags(op, false, false, false, false, false, gt.CheckLakesMode_Off, false)
      else
        if t.sBrush == "shrink" then
          -- (the brush that narrows a lake, with the flags the tool gives an edit tied to a lake: TerrainEditMode, deformation)
          gt:SetTerrainEditOpCollisionFlags(op, true, false, false, false, false, gt.CheckLakesMode_MustCheck, true)
          gt:SetTerrainEditOpAssociatedLake(op, nLake)
          gt:AddShrinkLakeBrushToChangeList(h, trk, nLake, v, t.nRadius or 5, t.nStrength or 0.5, i % 4)
        elseif t.sBrush == "smooth" or t.sBrush == "flatten" or t.sBrush == "terrace" then
          -- (brushes whose result depends on the ground they find: TerrainEditMode, deformation)
          gt:SetTerrainEditOpCollisionFlags(op, true, false, false, false, false, gt.CheckLakesMode_Off, false)
          if t.sBrush == "smooth" then gt:AddSmoothWithLakeSupportToChangeList(h, nLake, v, t.nRadius or 5, t.nStrength or 0.5, i % 4)
          elseif t.sBrush == "flatten" then gt:AddPlaneFlattenWithLakeSupportToChangeList(h, nLake, v, t.nRadius or 5, t.nStrength or 0.5, Vector3:new(0, 1, 0), Vector3:new(t.x, t.yPlane or t.y, t.z), i % 4)
          else gt:AddTerraceWithLakeSupportToChangeList(h, nLake, v, t.nRadius or 5, t.nStrength or 0.5, t.nTerrace or 1, false, i % 4) end
        else
          gt:SetTerrainEditOpCollisionFlags(op, true, false, false, true, false, gt.CheckLakesMode_Off, false)
          if nLake then gt:SetTerrainEditOpAssociatedLake(op, nLake) end
          gt:AddPushPullWithLakeSupportToChangeList(h, trk, nLake, v, t.nRadius or 5, t.nStrength or 0.5, i % 4)
        end
      end
      if t.nPaint then gt:AddPaintVoxelColoursToChangeList(op, v, t.nRadius or 5, 1, 1, t.nPaint, 1, gt.PaintVoxelColoursMode_Lerp, false) end
      if not hB then
      while api.undo.IsPreviewingChangeList() do Y() end
      local wt, pt = api.undo.PreviewChangeList(cl)
      while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
      while not api.undo.IsOperationComplete(wt) do Y() end
      local b, n = api.undo.CanCommitPreview(pt), 0
      while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
      if not b then api.undo.CancelPreview(pt) error("edit " .. i .. " refused here (" .. tostring(b) .. ")") end
      wt = api.undo.CommitPreview(pt)
      while not api.undo.IsOperationComplete(wt) do Y() end
      end
      nDone = nDone + 1
    end
  end)
  if trk and t.bKeep then MPZ.oTrk = trk elseif trk then pcall(function() trk:ReleaseContents() end) end
  if nDone > 0 then pcall(api.undo.Checkpoint, {}) end
  MPZ.nStrokeSec = api.time.GetTotalTimeUnscaled() - nT0   -- (how long the stroke took in this game)
  MPZ.sStroke = ok and ("DONE " .. nDone) or ("ERROR after " .. nDone .. ": " .. tostring(err))
  MPZ.log("STROKE " .. MPZ.sStroke)
end)
return "queued"
