local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local T, N, NW = W.transform, W.navigationrequests, W.navigationworld
local g = "9f138506-b13d-4cd6-b0da-de773be3b9d5"
local an = MPZ.Anim.tByGuid[g]
local nLake = select(2, next(W.gameterrain:FindLakesWithSphereCheck(T:CalculateWorldPosition(an.vis), 4)))
local nSwim, nDef, nCost = NW:GetNavigationModeFilter("VolumeSwim"), NW:GetNavigationModeFilter("Default"), NW:GetAreaCostsFilterID("Default")
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, e = pcall(function()
    local tgt = Vector3:new(41.0, 6.4, -343.0)
    local function d(ent) local p = T:CalculateWorldPosition(ent) return string.format("%.1f(y%.1f)", (p - tgt):Length(), p:GetY()) end
    local tests = {
      { "no order", function() end },
      { "TravelTo swim vis", function() return N:TravelTo(an.vis, tgt, false, nSwim, nCost) end },
      { "no order", function() end },
      { "DeepSwim vis", function() return N:TravelTo_DeepSwim(an.vis, tgt, nLake, nSwim, true, nil) end },
      { "no order", function() end },
      { "DeepSwim game", function() return N:TravelTo_DeepSwim(an.id, tgt, nLake, nSwim, true, nil) end },
    }
    for _, t in ipairs(tests) do
      -- let it drift away first
      for i = 1, 300 do api.task.YieldFrame() end
      local s = { d(an.vis) }
      local okT, r = pcall(t[2])
      for k = 1, 8 do for i = 1, 200 do api.task.YieldFrame() end s[#s + 1] = d(an.vis) end
      MPZ.log("Z8 " .. t[1] .. " ok=" .. tostring(okT) .. " r=" .. tostring(r) .. " dist: " .. table.concat(s, " "))
    end
  end)
  if not ok then MPZ.log("Z8 error " .. tostring(e)) end
end)
return "queued"
