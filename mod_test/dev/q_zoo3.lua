local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local T, A = W.transform, W.animals
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, e = pcall(function()
    for _, id in ipairs({ 21510, 21507 }) do
      local v = A:GetAnimalVisual(id)
      local function pos() local p = T:CalculateWorldPosition(v) return string.format("%.2f,%.2f,%.2f", p:GetX(), p:GetY(), p:GetZ()) end
      MPZ.log("Z3 " .. id .. " visual=" .. tostring(v) .. " before " .. pos())
      local t = T:CalculateWorldTransform(v)
      local p = t:GetPos()
      local okS, eS = pcall(function() T:SetTransform(v, t:WithPos(Vector3:new(p:GetX() + 3, p:GetY(), p:GetZ() + 3))) end)
      MPZ.log("Z3 set ok=" .. tostring(okS) .. " " .. tostring(eS) .. " expected " .. string.format("%.2f,%.2f,%.2f", p:GetX() + 3, p:GetY(), p:GetZ() + 3))
      for _, n in ipairs({ 1, 2, 10, 60, 240 }) do
        for i = 1, n do api.task.YieldFrame() end
        MPZ.log("Z3 +" .. n .. " " .. pos())
      end
    end
  end)
  if not ok then MPZ.log("Z3 error " .. tostring(e)) end
end)
return "queued"
