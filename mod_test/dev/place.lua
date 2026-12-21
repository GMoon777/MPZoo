-- Places one scenery part by script, the way SubModePlacement does it.
local function L(s) MPZ.sReplay = tostring(s) MPZ.log("REPLAY " .. tostring(s)) end
local function run()
  local Vector3 = require("Vector3")
  local TransformQ = require("TransformQ")
  local Quaternion = require("Quaternion")
  local w = api.world.GetWorldAPIs()
  local sName = MPZ.tPlace.sName
  L("part=" .. tostring(sName))
  local clh = w.editors:CreateUndoOperationsHierarchy()
  local tok = api.entity.CreateRequestCompletionToken()
  local createObj = clh:CreateNewPart(sName, tok)
  while not api.entity.HaveRequestsCompleted(tok) do coroutine.yield() end
  local obj = clh:StartEditingPart_Scenery(createObj)
  L("obj=" .. tostring(obj))
  local vPos = Vector3:new(MPZ.tPlace.x, MPZ.tPlace.y, MPZ.tPlace.z)
  local tr = TransformQ.FromOrPos(Quaternion.FromYawPitchRoll(Vector3:new(0, 0, 0)), vPos)
  local okT, eT = pcall(function() obj:SetTransform(tr, MPZ.moveCtx) end)
  L("SetTransform " .. tostring(okT) .. " " .. tostring(eT))
  local function P(tag) local ok1, p = pcall(function() return obj:GetPosition() end) local ok2, id = pcall(function() return obj:GetPlacementPartID() end) L(tag .. " pos=" .. MPZ.dump(p) .. " partID=" .. tostring(id)) end
  P("afterSet")
  clh:SetCashPos(vPos)
  local nW = 0
  while api.undo.IsPreviewingChangeList() do nW = nW + 1 MPZ.sReplay = "waiting for free preview " .. nW coroutine.yield() end
  L("preview free after " .. nW .. " frames")
  local cl = clh:GetFullUndoChangeList()
  L("got changelist " .. tostring(cl))
  local wt, pt = api.undo.PreviewChangeList(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = api.undo.PreviewChangeList(cl) end
  L("preview requested")
  while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
  L("preview complete")
  local b = api.undo.CanCommitPreview(pt)
  local n = 0
  while b == nil and n < 600 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  L("CanCommit=" .. tostring(b))
  if b then
    wt = api.undo.CommitPreview(pt)
    while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
    api.undo.Checkpoint({})
    P("afterCommit")
    L("COMMITTED canUndo=" .. tostring(api.undo.CanUndo()))
  else
    wt = api.undo.CancelPreview(pt)
    L("cancelled")
  end
end
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local co = coroutine.create(run)
  while true do
    local ok, err = coroutine.resume(co)
    if not ok then L("ERROR " .. tostring(err)) break end
    if coroutine.status(co) == "dead" then break end
    if api.task.YieldFrame() then L("task cancelled") break end
  end
end)
return "replay started"
