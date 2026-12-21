-- diagnostic: place a game blueprint by script and report each step
local Vector3, TransformQ, Quaternion = require("Vector3"), require("TransformQ"), require("Quaternion")
local function L(s) MPZ.sBp = tostring(s) MPZ.log("BP " .. tostring(s)) end
local w = api.world.GetWorldAPIs()
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local co = coroutine.create(function()
    local ws = w.worldserialisation
    L("load=" .. tostring(ws:LoadBlueprintFromFile("/run/Blueprints/Aquariums/HAB_Aqua_Fr_01.blueprint")))
    local clh = w.editors:CreateUndoOperationsHierarchy()
    clh:SetPerformTerrainModificationsModifyVolumes(false)
    local n = 0
    while not clh:IsLoadedBlueprintReadyForEditing() do n = n + 1 coroutine.yield() end
    L("ready after " .. n)
    local comp = clh:CreateCompositeObject({})
    clh:AddBlueprintToCompositeObject(comp)
    L("composite pos=" .. MPZ.dump(comp:GetPosition()) .. " empty=" .. tostring(comp:IsEmpty()))
    local vPos = Vector3:new(112.6, 8.28458214, -178.0)
    comp:SetTransform(TransformQ.FromOrPos(Quaternion.FromFU(Vector3:new(0, 0, 1), Vector3:new(0, 1, 0)), vPos), {})
    clh:SetCashPos(vPos)
    while w.scenery_puppets:HasPartsRequiringUpdate() do coroutine.yield() end
    local cl = clh:GetFullUndoChangeList()
    local wt, pt = api.undo.PreviewChangeList(cl)
    while wt == nil or pt == nil do coroutine.yield() wt, pt = api.undo.PreviewChangeList(cl) end
    while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
    for i = 1, 120 do
      while w.scenery_puppets:HasPartsRequiringUpdate() do coroutine.yield() end
      local b = api.undo.CanCommitPreview(pt)
      if b ~= nil then L("CanCommit=" .. tostring(b) .. " at frame " .. i) if b then break end end
      coroutine.yield()
    end
    if api.undo.CanCommitPreview(pt) then
      wt = api.undo.CommitPreview(pt)
      while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
      api.undo.Checkpoint({})
      L("COMMITTED")
    else
      api.undo.CancelPreview(pt)
      L("cancelled")
    end
  end)
  while true do
    local ok, err = coroutine.resume(co)
    if not ok then L("ERROR " .. tostring(err)) break end
    if coroutine.status(co) == "dead" then break end
    if api.task.YieldFrame() then break end
  end
end)
return "bp test started"
