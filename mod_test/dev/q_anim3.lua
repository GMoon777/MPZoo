local Vector3, TransformQ = require("Vector3"), require("TransformQ")
local W = api.world.GetWorldAPIs()
local T, id = W.transform, 108284
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function() local okT, eT = pcall(function()
  local t0 = T:CalculateWorldTransform(id)
  local p0 = t0:GetPos()
  MPZ.log("A3 start " .. tostring(p0))
  for i = 1, 60 do api.task.YieldFrame() end
  MPZ.log("A3 after 60 frames idle " .. tostring(T:CalculateWorldTransform(id):GetPos()))
  local ok, err = pcall(function() T:SetTransform(id, t0:WithPos(Vector3:new(p0:GetX() + 4, p0:GetY(), p0:GetZ()))) end)
  MPZ.log("A3 set ok=" .. tostring(ok) .. " " .. tostring(err))
  for _, n in ipairs({ 1, 5, 30, 120 }) do
    for i = 1, n do api.task.YieldFrame() end
    MPZ.log("A3 +" .. n .. " frames " .. tostring(T:CalculateWorldTransform(id):GetPos()))
  end
end) if not okT then MPZ.log("A3 error " .. tostring(eT)) end end)
return "queued"
