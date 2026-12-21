local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local T, N, NW = W.transform, W.navigationrequests, W.navigationworld
local g = next(MPZ.Anim.tByGuid)
local an = MPZ.Anim.tByGuid[g]
local nSwim, nDef, nCost = NW:GetNavigationModeFilter("VolumeSwim"), NW:GetNavigationModeFilter("Default"), NW:GetAreaCostsFilterID("Default")
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, e = pcall(function()
    local tgt = Vector3:new(42.1, 6.69, -352.4)
    local function d(ent) return string.format("%.2f", (T:CalculateWorldPosition(ent) - tgt):Length()) end
    local tests = {
      { "DeepSwim vis", function() return N:TravelTo_DeepSwim(an.vis, tgt, MPZ.Anim.nLake, nSwim, true, nil) end },
      { "DeepSwim game", function() return N:TravelTo_DeepSwim(an.id, tgt, MPZ.Anim.nLake, nSwim, true, nil) end },
      { "TravelTo swim vis", function() return N:TravelTo(an.vis, tgt, false, nSwim, nCost) end },
    }
    for _, t in ipairs(tests) do
      -- let it drift away first
      for i = 1, 900 do api.task.YieldFrame() end
      local s = { d(an.vis) }
      local okT, r = pcall(t[2])
      for k = 1, 8 do for i = 1, 250 do api.task.YieldFrame() end s[#s + 1] = d(an.vis) end
      MPZ.log("Z6 " .. t[1] .. " ok=" .. tostring(okT) .. " r=" .. tostring(r) .. " dist: " .. table.concat(s, " "))
    end
    local s = { d(an.vis) }
    for k = 1, 8 do for i = 1, 250 do api.task.YieldFrame() end s[#s + 1] = d(an.vis) end
    MPZ.log("Z6 no order dist: " .. table.concat(s, " "))
  end)
  if not ok then MPZ.log("Z6 error " .. tostring(e)) end
end)
return "queued"
