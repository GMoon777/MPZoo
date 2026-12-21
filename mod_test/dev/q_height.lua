-- Ground height under MPZ.tQH = { x, z }: a ray straight down from y = 500 (same call as the staff placement tool).
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local id, d = W.voxelterrain:RayCastAll(Vector3:new(MPZ.tQH.x, 500, MPZ.tQH.z), Vector3:new(0, -1, 0), 1000)
if not id then return "no ground" end
return string.format("%.3f", 500 - tonumber(tostring(d)))
