-- Fake player: a terrain stamp placed as the game's stamp tools place it (TerrainShapeStampMode, TerrainHeightStampMode over
-- SingleFeatureUndoablePlacementModeBase): hierarchy, terrain flags, the stamp object, preview, move, commit.
-- MPZ.tStamp = { sKind = "shape" | "height", sId, x, y, z, bFill }   Result in MPZ.sStamp.
local Vector3, Vector2, TransformQ, Quaternion = require("Vector3"), require("Vector2"), require("TransformQ"), require("Quaternion")
local W = api.world.GetWorldAPIs()
local gt, ed = W.gameterrain, W.editors
local t = MPZ.tStamp
MPZ.sStamp = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local pkg, pvw
  local ok, r = pcall(function()
    local Y = api.task.YieldFrame
    while api.undo.IsPreviewingChangeList() do Y() end
    local h = ed:CreateUndoOperationsHierarchy()
    h:SetPerformTerrainModificationsModifyVolumes(false)
    local op = h:GetTerrainEditOperation()
    local mo
    if t.sKind == "shape" then
      gt:SetTerrainEditOpCollisionFlags(op, true, false, false, false, false, gt.CheckLakesMode_MustCheck, false)
      gt:SetTerrainEditOpGridRenderingEnabled(op, false)
      local vSize, bFill, nWedge = api.gamevolatileconfig.GetTerrainShapeStampConfig()
      if t.bFill ~= nil then bFill = t.bFill end
      mo = h:CreateTerrainShapeStamp(t.sId or "cube", vSize, bFill, nWedge)
    else
      gt:SetTerrainEditOpCollisionFlags(op, true, false, false, false, false, gt.CheckLakesMode_Off, false)
      gt:SetTerrainEditOpGridRenderingEnabled(op, false)
      pkg = gt:CreateHeightStampPackage(t.sId or "BS_Rounded_Medium_Stamp")
      local n = 0
      while pkg ~= nil and pkg:AdvanceLoading() and n < 1200 do Y() n = n + 1 end
      if pkg == nil or not pkg:IsReady() then return "REFUSED package not loaded" end
      pvw = gt:CreateHeightStampEditPreview(W.voxelterrain:GetPrimaryVoxelTerrainEntityID())
      local nH = math.min(t.nHeight or 12, pkg:GetHeight())
      if pkg:GetMode() == gt.HeightStampMode_Inverted then nH = -nH end
      mo = gt:CreateMoveObjectHeightStamp(h, pkg, pvw, Vector2:new(1, 1), nH, false, false, true)
    end
    if mo == nil then return "REFUSED no stamp made" end
    local cl = h:GetFullUndoChangeList()
    local wt, pt = api.undo.PreviewChangeList(cl)
    while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
    while not api.undo.IsOperationComplete(wt) do Y() end
    local v = Vector3:new(t.x, t.y, t.z)
    for _ = 1, 30 do   -- (the tool moves it at every frame)
      h:BeginVolumeModificationsBlock()
      mo:SetTransform(TransformQ.FromOrPos(Quaternion.Identity, v), {})
      h:SetCashPos(v)
      h:EndVolumeModificationsBlock()
      Y()
    end
    h:BeginVolumeModificationsBlock()
    h:SetPerformTerrainModificationsModifyVolumes(true)
    if t.sKind ~= "shape" then   -- TerrainHeightStampMode.OnTryCommitCheck
      while gt:AreMoveObjectTerrainEditOpsBusy(mo) do Y() end
      gt:BuildLakeHighLevelChangeListsForMoveObject(mo)
      local tok = gt:BuildVoxelChangeListsForMoveObject(mo)
      while tok ~= nil and not api.undo.IsOperationComplete(tok) do Y() end
    end
    h:EndVolumeModificationsBlock()
    local b, n = api.undo.CanCommitPreview(pt), 0
    while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
    if not b then
      local okR, s = pcall(function() local x = {} for k, y in pairs(api.undo.GetCommitFailReasons(pt)) do if y then x[#x + 1] = tostring(k) end end return table.concat(x, ",") end)
      api.undo.CancelPreview(pt)
      return "REFUSED can=" .. tostring(b) .. " " .. tostring(s):sub(1, 120)
    end
    wt = api.undo.CommitPreview(pt)
    while not api.undo.IsOperationComplete(wt) do Y() end
    api.undo.Checkpoint({ sMode = t.sKind == "shape" and "TerrainShapeStampMode" or "TerrainHeightStampMode" })
    return "DONE"
  end)
  if pvw then pcall(function() pvw:ReleaseContents() end) end
  if pkg then pcall(function() pkg:ReleaseContents() end) end
  MPZ.sStamp = ok and tostring(r) or ("ERROR " .. tostring(r))
  MPZ.log("STAMP " .. tostring(t.sKind) .. " " .. MPZ.sStamp)
end)
return "queued"
