local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local hb, ed = W.habitatboundary, W.editors
local function hit(id) local b, pan, post = hb:GetBoundaryObjectFromEntity(id) return tostring(b) .. "/" .. tostring(post) end
local co = coroutine.create(function()
  local h = ed:CreateUndoOperationsHierarchy()
  h:SetPerformTerrainModificationsModifyVolumes(false)
  h:BeginVolumeModificationsBlock()
  local bcl = h:GetHabitatBoundaryChangeList()
  local o = hb:CreateNewControlPost()
  o:FillData({ nWorldHeight = 4.234375, sBoundaryType = "Brick_Red", vDir = Vector3:new(0, 0, 1), vPos = Vector3:new(300, 2.234375, -260) })
  MPZ.log("T3 before add id=" .. tostring(o:GetAllData().nEntityID))
  bcl:AddControlPost(o)
  h:EndVolumeModificationsBlock()
  while api.undo.IsPreviewingChangeList() do coroutine.yield() end
  local wt, pt = api.undo.PreviewChangeList(h:GetFullUndoChangeList())
  while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
  h:SetPerformTerrainModificationsModifyVolumes(true)
  local b = api.undo.CanCommitPreview(pt)
  while b == nil do coroutine.yield() b = api.undo.CanCommitPreview(pt) end
  local id1 = o:GetAllData().nEntityID
  MPZ.log("T3 can=" .. tostring(b) .. " preview id=" .. tostring(id1) .. " hit=" .. hit(id1) .. " committed=" .. tostring(hb:IsCommittedControlPost(o)))
  wt = api.undo.CommitPreview(pt)
  while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
  api.undo.Checkpoint({})
  for i = 1, 5 do coroutine.yield() end
  local id2 = o:GetAllData().nEntityID
  MPZ.log("T3 after commit id=" .. tostring(id2) .. " hit(old)=" .. hit(id1) .. " hit(new)=" .. hit(id2) .. " committed=" .. tostring(hb:IsCommittedControlPost(o)))
  local t = bcl:GetAddedControlPosts()
  for k, p in pairs(t) do MPZ.log("T3 added after commit " .. tostring(p:GetAllData().nEntityID) .. " same=" .. tostring(p == o)) end
  -- neighbours ids
  for d = -6, 6 do local b2, pan, post = hb:GetBoundaryObjectFromEntity(id1 + d) if b2 then MPZ.log("T3 hit at " .. (id1 + d) .. " post=" .. tostring(post) .. " " .. (post and MPZ.dump(post:GetAllData()):sub(1, 160) or "")) end end
end)
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  while coroutine.status(co) ~= "dead" do
    local ok, e = coroutine.resume(co) if not ok then MPZ.log("T3 error " .. tostring(e)) end
    if api.task.YieldFrame() then break end
  end
end)
return "queued"
