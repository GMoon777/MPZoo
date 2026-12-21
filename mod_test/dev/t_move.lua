-- Fake player: moves staff member MPZ.sMoveKey next to staff member MPZ.sMoveNear the way the move tool does
-- (lifted, placed a few frames later, released). Result in MPZ.sMoveState.
local W = api.world.GetWorldAPIs()
local S = W.staff
local e, e0 = MPZ.StaffSync.Entity(MPZ.sMoveKey), MPZ.StaffSync.Entity(MPZ.sMoveNear)
if not e or not e0 then return "unknown staff" end
local v = W.transform:CalculateWorldTransform(e0):Pos()
MPZ.sMoveState = "moving"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  S:SetStaffMemberSuspended(e, true)
  for i = 1, 5 do if api.task.YieldFrame() then return end end
  W.transform:SetPosition(e, v)
  for i = 1, 2 do if api.task.YieldFrame() then return end end
  S:SetStaffMemberSuspended(e, false)
  MPZ.sMoveState = "done"
end)
return "queued"
