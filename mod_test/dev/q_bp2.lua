-- What a blueprint leaves around MPZ.tBp: parts, ground heights on a grid, lakes, habitat barriers. One line, the same in every game.
local Vector3 = require("Vector3")
local W, T = api.world.GetWorldAPIs(), MPZ.tBp
local h = {}
for i = -3, 3 do for j = -3, 3 do
  local id, d = W.voxelterrain:RayCastAll(Vector3:new(T.x + i * 8, 500, T.z + j * 8), Vector3:new(0, -1, 0), 1000)
  h[#h + 1] = id and string.format("%.1f", 500 - tonumber(tostring(d))) or "?"
end end
local nL, sL = 0, ""
local ok, t = pcall(function() return W.gameterrain:GetAllLakes() end)
if ok and type(t) == "table" then
  local r = {}
  for _, id in pairs(t) do nL = nL + 1 local ok2, y = pcall(function() return W.gameterrain:GetLakeSurfaceLevel(id) end) r[#r + 1] = ok2 and string.format("%.2f", tonumber(tostring(y)) or -1) or "?" end
  table.sort(r) sL = table.concat(r, ",")
else nL = "?" end
local nB = "?"
pcall(function() local n = 0 for _ in pairs(W.facilities:GetAllHabitatEntityIDs() or {}) do n = n + 1 end nB = n end)
local sParts = MPZ.Drift and MPZ.Drift.Read() or "?"
return "parts=" .. sParts:match("^[^|]*") .. " habitats=" .. tostring(nB) .. " lakes=" .. tostring(nL) .. "[" .. sL .. "] ground=" .. table.concat(h, " ")
