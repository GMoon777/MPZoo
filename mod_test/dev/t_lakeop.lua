-- Fake player: a lake joined to its neighbour, or cut in two where it is pinched, through the calls the game's terrain tool
-- makes when the player clicks the mark it shows (TerrainEditMode.AsyncOpenLakeJoin / AsyncCloseLakePinchPoint).
-- MPZ.tLo = { sDo = "join" | "split", x, y, z [, x2, z2] [, bLook] [, nReach] }   (x, z: in the lake; x2, z2: towards the other lake)
-- Result in MPZ.sLo.
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local gt, ed = W.gameterrain, W.editors
local t = MPZ.tLo
MPZ.sLo = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local pt
  local ok, r = pcall(function()
    local Y = api.task.YieldFrame
    local function v3(v) return v and string.format("%.2f,%.2f,%.2f", v:GetX(), v:GetY(), v:GetZ()) or "nil" end
    local v = Vector3:new(t.x, t.y, t.z)
    local l = gt:FindLakesWithSphereCheck(v, t.nR or 6)
    local id = l and l[1]
    if not id then return "REFUSED no lake near" end
    local vFill = gt:GetLakeFillPoint(id)
    local rem, op, fnAdd
    local sWhat
    if t.sDo == "join" then
      -- (MoveLakeJoinTracker: the point of this lake nearest to where the player points, the lake within 4 m of it)
      local vSurf = Vector3:new(t.x2 or t.x, vFill:GetY(), t.z2 or t.z)
      local vSrc0 = gt:FindLakeJoinPoint(id, vSurf)
      if not vSrc0 then return "REFUSED no join point on this lake" end
      local dst
      for _, n in pairs(gt:FindLakesWithSphereCheck(vSrc0, t.nReach or 4) or {}) do if n ~= id then dst = n end end
      if not dst then return "REFUSED no other lake within " .. (t.nReach or 4) .. " m of " .. v3(vSrc0) end
      local vDst = gt:FindLakeJoinPoint(dst, vSrc0)
      local vSrc = vDst and gt:FindLakeJoinPoint(id, vDst)
      if not vSrc or not vDst then return "REFUSED no join points" end
      sWhat = "from " .. v3(vSrc) .. " to " .. v3(vDst)
      if t.bLook then return "LOOK " .. sWhat end
      rem = gt:CreateLakeRemoveHighLevelChangeList({ id, dst })
      op = gt:CreateLakeJoinHighLevelChangeList(id, dst)
      fnAdd = function(h) gt:AddOpenLakeJoinToChangeList(h, vSrc, vDst) end
    else
      -- (the tracker that followed the brush stroke which pinched the lake, when a stroke kept one)
      local trk = MPZ.oTrk or gt:CreatePinchPointTracker(id)
      MPZ.oTrk = nil
      local info, n = nil, 0
      while not info and n < (t.nWait or 120) do info = trk:GetValidatedInfo() if not info then Y() n = n + 1 end end
      local vBest
      pcall(function() vBest = trk:GetBestPoint() end)
      if not info then pcall(function() trk:ReleaseContents() end) return "REFUSED no pinch point (best " .. v3(vBest) .. ")" end
      sWhat = "at " .. v3(info.vClosePoint) .. " lake " .. tostring(info.nLakeEntityID == id)
      pcall(function() trk:ReleaseContents() end)
      if t.bLook then return "LOOK " .. sWhat end
      rem = gt:CreateLakeRemoveHighLevelChangeList(info.nLakeEntityID)
      op = gt:CreateLakeSplitHighLevelChangeList(info.nLakeEntityID)
      fnAdd = function(h) gt:AddCloseLakePinchPointToChangeList(h, info.vClosePoint) end
    end
    while api.undo.IsBusy() or api.undo.IsPreviewingChangeList() do Y() end
    local h = ed:CreateTerrainUndoOperationsHierarchy()
    -- (TerrainEditMode.SetSplitJoinTerrainEditOpCollisionFlags, scenery lock off)
    gt:SetTerrainEditOpCollisionFlags(h:GetTerrainEditOperation(), true, false, false, false, false, gt.CheckLakesMode_Off, false)
    gt:AddLakeGenericOperationToInitialCompositeOperation(h, rem)
    fnAdd(h)
    gt:AddLakeGenericOperationToLastCompositeOperation(h, op)
    local cl = h:GetFullUndoChangeList()
    local wt
    wt, pt = api.undo.PreviewChangeList(cl)
    local n = 0
    while (wt == nil or pt == nil) and n < 600 do Y() n = n + 1 wt, pt = api.undo.PreviewChangeList(cl) end
    if pt == nil then return "REFUSED no preview" end
    while not api.undo.IsOperationComplete(wt) do Y() end
    local b = api.undo.CanCommitPreview(pt)
    n = 0
    while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
    if not b then local p = pt pt = nil api.undo.CancelPreview(p) return "REFUSED can=" .. tostring(b) .. " " .. sWhat end
    local p = pt
    pt = nil
    wt = api.undo.CommitPreview(p)
    while not api.undo.IsOperationComplete(wt) do Y() end
    api.undo.Checkpoint({ sMode = "TerrainEditMode" })
    return "DONE " .. sWhat
  end)
  -- (a preview left open would hold every later change of this game)
  if not ok and pt ~= nil then pcall(api.undo.CancelPreview, pt) end
  MPZ.sLo = ok and tostring(r) or ("ERROR " .. tostring(r))
  MPZ.log("LAKEOP " .. tostring(t.sDo) .. " " .. MPZ.sLo)
end)
return "queued"
