local W = api.world.GetWorldAPIs()
local T = W.transform
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, e = pcall(function()
    for s = 1, 8 do
      local r = {}
      for _, id in ipairs(MPZ.tAnimals) do local v = W.animals:GetAnimalVisual(id) local p = T:CalculateWorldPosition(v) r[#r + 1] = string.format("%d:%.2f,%.2f,%.2f", id, p:GetX(), p:GetY(), p:GetZ()) end
      MPZ.log("Z2 " .. table.concat(r, " "))
      for i = 1, 300 do api.task.YieldFrame() end
    end
  end)
  if not ok then MPZ.log("Z2 error " .. tostring(e)) end
end)
return "queued"
