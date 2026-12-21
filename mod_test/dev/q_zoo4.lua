local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local T, A, N, NW = W.transform, W.animals, W.navigationrequests, W.navigationworld
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, e = pcall(function()
    local id = 21507
    local v = A:GetAnimalVisual(id)
    local function pos() local p = T:CalculateWorldPosition(v) return string.format("%.2f,%.2f,%.2f", p:GetX(), p:GetY(), p:GetZ()) end
    local nMode, nCost = NW:GetNavigationModeFilter("Default"), NW:GetAreaCostsFilterID("Default")
    MPZ.log("Z4 mode=" .. tostring(nMode) .. " cost=" .. tostring(nCost) .. " TravelTo=" .. tostring(N.TravelTo) .. " has(v)=" .. tostring(N:HasNavigationRequests(v)) .. " before " .. pos())
    local p = T:CalculateWorldPosition(v)
    local target = Vector3:new(p:GetX() - 5, p:GetY(), p:GetZ() - 3)
    for _, ent in ipairs({ v, id }) do
      local okT, r = pcall(function() return N:TravelTo(ent, target, false, nMode, nCost) end)
      MPZ.log("Z4 TravelTo(" .. ent .. ") ok=" .. tostring(okT) .. " r=" .. tostring(r))
      for _, n in ipairs({ 60, 200, 400, 600 }) do
        for i = 1, n do api.task.YieldFrame() end
        MPZ.log("Z4 +" .. n .. " " .. pos() .. " target " .. string.format("%.2f,%.2f", target:GetX(), target:GetZ()))
      end
    end
  end)
  if not ok then MPZ.log("Z4 error " .. tostring(e)) end
end)
return "queued"
