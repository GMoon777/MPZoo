-- Fake player: the water tool and the panel of a lake, through the calls the game makes (TerrainEditMode water mode,
-- LakeInfoPopUp): fill a hollow with water, empty a lake, change its colours.
-- MPZ.tWater = { sDo = "add" | "del" | "mod", x, y, z, sPreset }   Result in MPZ.sWater.
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local gt = W.gameterrain
local t = MPZ.tWater
MPZ.sWater = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, r = pcall(function()
    local Y = api.task.YieldFrame
    local function commit(cl, fnCan)
      while api.undo.IsPreviewingChangeList() do Y() end
      local wt, pt = api.undo.PreviewChangeList(cl)
      local n = 0
      while (wt == nil or pt == nil) and n < 600 do Y() n = n + 1 wt, pt = api.undo.PreviewChangeList(cl) end
      if pt == nil then return "REFUSED no preview" end
      while not api.undo.IsOperationComplete(wt) do Y() end
      local b = api.undo.CanCommitPreview(pt)
      n = 0
      while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
      if not b or (fnCan and not fnCan()) then api.undo.CancelPreview(pt) return "REFUSED can=" .. tostring(b) end
      wt = api.undo.CommitPreview(pt)
      while not api.undo.IsOperationComplete(wt) do Y() end
      return "DONE"
    end
    local v = Vector3:new(t.x, t.y, t.z)
    local LP = require("Components.UI.LakeInfoPopUp")
    if t.sDo == "add" then
      local tP = LP.GetLakePresetData(t.sPreset or "clear", false)
      local vS = gt:SnapLakeFillPoint(v)
      gt:ResetPreviewLakeAddition()
      gt:PreviewLakeAddition(vS, "Lake", "CalmWaterSurface", "CalmWaterUnderside", 1, nil, tP, tP)
      local n = 0
      while not gt:IsPreviewLakeAdditionDone() and n < 1800 do Y() n = n + 1 end
      if not gt:IsPreviewLakeAdditionCommitableInTheory() then gt:ResetPreviewLakeAddition() return "REFUSED no water can be put there (" .. n .. " frames)" end
      local cl = gt:CreateLakeAddOperationFromLakePreview(false)
      if cl == nil then gt:ResetPreviewLakeAddition() return "REFUSED no list" end
      local s = commit(cl, function() return gt:IsPreviewLakeAdditionCommitableInPractice() end)
      gt:ResetPreviewLakeAddition()
      if s == "DONE" then api.undo.Checkpoint({}) end
      return s .. " after " .. n .. " frames"
    end
    local l = gt:FindLakesWithSphereCheck(v, t.nR or 8)
    local id = l and l[1]
    if not id then return "REFUSED no lake near" end
    local cl
    if t.sDo == "del" then cl = gt:CreateLakeRemoveOperation(id)
    else
      local tP, tSet = LP.GetLakePresetData(t.sPreset or "muddy", false), {}
      for k, x in pairs(tP) do if k ~= "id" and k ~= "label" then tSet[k] = x end end
      cl = gt:CreateLakeModifyOperation(id, tSet)
    end
    if cl == nil then return "REFUSED no list" end
    local s = commit(cl)
    if s == "DONE" then api.undo.Checkpoint({}) end
    return s
  end)
  MPZ.sWater = ok and tostring(r) or ("ERROR " .. tostring(r))
  MPZ.log("WATER " .. tostring(t.sDo) .. " " .. MPZ.sWater)
end)
return "queued"
