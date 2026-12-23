-- Plays the local player with several parts at once, as a selection placed or moved in one change:
-- MPZ.tGroup = { sOp = "PLACE"|"MOVE", sName, n, x, y, z, dz }. The parts placed are kept in MPZ.tGroupIds. Result in MPZ.sGroup.
local Vector3, TransformQ, Quaternion = require("Vector3"), require("TransformQ"), require("Quaternion")
local t = MPZ.tGroup
MPZ.sGroup = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, err = pcall(function()
    local Y = api.task.YieldFrame
    local w = api.world.GetWorldAPIs()
    local clh = w.editors:CreateUndoOperationsHierarchy()
    local tok = api.entity.CreateRequestCompletionToken()
    local tC, tObj = {}, {}
    if t.sOp == "PLACE" then
      for i = 1, t.n do tC[i] = clh:CreateNewPart(t.sName, tok) end
    else
      for i, id in ipairs(MPZ.tGroupIds or {}) do if w.placement:GetPartResourceName(id) then tC[#tC + 1] = clh:EditExistingPart(id, 0, tok) end end
    end
    if #tC == 0 then MPZ.sGroup = "nothing to do" return end
    while not api.entity.HaveRequestsCompleted(tok) do Y() end
    local vPos
    for i, c in ipairs(tC) do
      local obj = clh:StartEditingPart_Scenery(c)
      vPos = Vector3:new(t.x + ((i - 1) % 8) * 2, t.y, t.z + math.floor((i - 1) / 8) * 2 + (t.dz or 0))
      obj:SetTransform(TransformQ.FromOrPos(Quaternion.FromYawPitchRoll(Vector3:new(0, 0, 0)), vPos), {})
      tObj[i] = obj
    end
    clh:SetCashPos(vPos)
    while api.undo.IsPreviewingChangeList() do Y() end
    local cl = clh:GetFullUndoChangeList()
    local wt, pt = api.undo.PreviewChangeList(cl)
    while wt == nil or pt == nil do Y() wt, pt = api.undo.PreviewChangeList(cl) end
    while not api.undo.IsOperationComplete(wt) do Y() end
    local b, n = api.undo.CanCommitPreview(pt), 0
    while b == nil and n < 600 do Y() n = n + 1 b = api.undo.CanCommitPreview(pt) end
    if b then
      wt = api.undo.CommitPreview(pt)
      while not api.undo.IsOperationComplete(wt) do Y() end
      api.undo.Checkpoint({})
      if t.sOp == "PLACE" then MPZ.tGroupIds = {} for i, obj in ipairs(tObj) do MPZ.tGroupIds[i] = obj:GetPlacementPartID() end end
      MPZ.sGroup = "done " .. #tObj
    else
      local r = {} for k, v in pairs(api.undo.GetCommitFailReasons(pt) or {}) do if v then r[#r + 1] = tostring(k) end end
      api.undo.CancelPreview(pt)
      MPZ.sGroup = "refused locally: " .. table.concat(r, " ")
    end
  end)
  if not ok then MPZ.sGroup = "error " .. tostring(err) end
end)
return "started"
