-- The height of the ground along a line and 3 m on each side of it. MPZ.tLine = { x0, z0, x1, z1, n }. One line of numbers.
local Vector3 = require("Vector3")
local W, T = api.world.GetWorldAPIs(), MPZ.tLine
local r, n = {}, T.n or 30
local dx, dz = T.x1 - T.x0, T.z1 - T.z0
local l = math.sqrt(dx * dx + dz * dz)
local px, pz = -dz / l, dx / l
for i = 0, n do for _, s in ipairs({ -3, 0, 3 }) do
  local x, z = T.x0 + dx * i / n + px * s, T.z0 + dz * i / n + pz * s
  local id, d = W.voxelterrain:RayCastAll(Vector3:new(x, 500, z), Vector3:new(0, -1, 0), 1000)
  r[#r + 1] = id and string.format("%.2f", 500 - tonumber(tostring(d))) or "?"
end end
return table.concat(r, " ")
