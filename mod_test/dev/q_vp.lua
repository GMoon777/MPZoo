-- Probe: what the paths look like on a grid of vertical rays. MPZ.tVp = { x0, z0, x1, z1, nStep, y (height the rays start from) }.
-- One row per z, rows parted by "/": for each point the height of the path under it and the number of its covering, or ".";
-- then "#" and the names of the coverings.
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local vol, T = W.volumes, MPZ.tVp
local r, tNo, tNames = {}, {}, {}
for z = T.z0, T.z1 + 0.0001, T.nStep or 1 do
  local row = {}
  for x = T.x0, T.x1 + 0.0001, T.nStep or 1 do
    local nD, nV = vol:Raycast(Vector3:new(x, T.y, z), Vector3:new(0, -1, 0))
    if nD and nV then
      local ok, s = pcall(function() return tostring(vol:GetVolumeOutlineRenderName(nV)) end)
      s = ok and s or "?"
      if not tNo[s] then tNames[#tNames + 1] = s tNo[s] = #tNames end
      row[#row + 1] = string.format("%.1f:%d", T.y - nD, tNo[s])
    else row[#row + 1] = "." end
  end
  r[#r + 1] = table.concat(row, " ")
end
return table.concat(r, " / ") .. " #" .. table.concat(tNames, ",")
