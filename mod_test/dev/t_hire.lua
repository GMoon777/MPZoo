-- Fake player: hires a staff member with the same calls as the game's hiring tool (StaffPlacementMode),
-- next to the staff member whose key is MPZ.sHireNear. Result in MPZ.sHireState.
local W = api.world.GetWorldAPIs()
local S = W.staff
local e0 = MPZ.StaffSync.Entity(MPZ.sHireNear)
if not e0 then return "unknown staff " .. tostring(MPZ.sHireNear) end
local v = W.transform:CalculateWorldTransform(e0):Pos()
MPZ.sHireState = "creating"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local tok = api.entity.CreateRequestCompletionToken()
  local e = api.entity.InstantiatePrefab(MPZ.sHireType or "Keeper", nil, tok, nil, nil, nil, { CompletionToken = tok, IsPreview = true, Suspended = true })
  while not api.entity.HaveRequestsCompleted(tok) do if api.task.YieldFrame() then return end end
  W.transform:SetPosition(e, v)
  S:SetStaffMemberSuspended(e, false)
  S:IncreasePriorityOfNearestApplicableJobInRange(e)
  MPZ.sHireState = "done " .. tostring(e)
end)
return "queued"
