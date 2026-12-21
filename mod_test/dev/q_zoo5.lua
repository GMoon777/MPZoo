local W = api.world.GetWorldAPIs()
local g = next(MPZ.Anim.tByGuid)
local an = MPZ.Anim.tByGuid[g]
local p = W.transform:CalculateWorldPosition(an.vis)
local t = W.gameterrain:FindLakesWithSphereCheck(p, 4)
local r = {}
for k, v in pairs(t or {}) do r[#r + 1] = tostring(k) .. "=" .. tostring(v) end
local _, lake = next(t or {})
MPZ.Anim.nLake = lake
MPZ.Anim.sFishMode = "DeepSwim"
return "lakes: " .. table.concat(r, " ") .. " -> " .. tostring(lake) .. " has=" .. tostring(W.navigationrequests:HasNavigationRequests(an.vis))
