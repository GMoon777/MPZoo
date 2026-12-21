local W = api.world.GetWorldAPIs()
local A, T, N, NW, GT = W.animals, W.transform, W.navigationrequests, W.navigationworld, W.gameterrain
local r = {}
local function try(f, ...) local t = table.pack(pcall(f, ...)) local s = {} for i = 1, t.n do s[#s + 1] = tostring(t[i]) end return table.concat(s, ",") end
for g, an in pairs(MPZ.Anim.tByGuid) do
  local p = T:CalculateWorldPosition(an.vis)
  local lakes = GT:FindLakesWithSphereCheck(p, 4)
  local lake = lakes and select(2, next(lakes))
  an.nLake = lake
  r[#r + 1] = string.format("%s %s id=%d vis=%s lake=%s", g:sub(1, 8), tostring(an.sSpecies), an.id, tostring(an.vis), tostring(lake))
    .. " hasNav(vis)=" .. try(N.HasNavigationRequests, N, an.vis) .. " hasNav(id)=" .. try(N.HasNavigationRequests, N, an.id)
    .. " deep=" .. try(A.DoesAnimalDeepSwim, A, an.id) .. " swim=" .. try(A.DoesAnimalSwim, A, an.id)
    .. " boid=" .. try(A.IsSpeciesABoid, A, an.sSpecies) .. " brain=" .. try(A.GetAnimalBrainType, A, an.id) .. " hasBrain=" .. try(A.HasAnimalBrain, A, an.id)
    .. " rndLake=" .. try(N.GetRandomWaterPoint, N, an.vis, lake) .. " rndPos=" .. try(N.GetRandomWaterPoint, N, an.vis, p)
end
local f = {}
for _, n in ipairs({ "Default", "DeepSwimPreferred", "SurfaceSwimPreferred", "TerrestrialPreferred" }) do f[#f + 1] = n .. "=" .. try(NW.GetAreaCostsFilterID, NW, n) end
for _, n in ipairs({ "Default", "VolumeSwim", "Swim", "SurfaceSwim", "Walk", "Wade", "Fly", "Climb" }) do f[#f + 1] = n .. ":" .. try(NW.GetNavigationModeFilter, NW, n) end
local h = {}
for _, n in ipairs({ "HasNavigationRequests", "GetRandomWaterPoint", "TravelTo_Climbing", "TravelTo_Fly", "TravelTo_Flying", "TravelTo_SurfaceSwim", "TravelTo_Swim", "CancelNavigationRequests", "ClearNavigationRequests", "Stop", "StopTravel", "CancelTravel", "IsTravelling", "GetDestination", "GetTarget", "GetDesiredLocomotionState", "Teleport", "TeleportTo", "SetEnabled", "Cancel", "GetCurrentPath", "GetVelocity", "GetSpeed" }) do if N[n] then h[#h + 1] = n end end
return table.concat(r, "\n") .. "\n" .. table.concat(f, " ") .. "\nhidden nav: " .. table.concat(h, " ")
