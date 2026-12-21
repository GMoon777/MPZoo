local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local vol, T, S, PIH = W.volumes, W.transform, W.spatial, W.PlayerInteractionHandler
local r = {}
for _, p in ipairs({ {65.8, 2.17, -453}, {30, 2.17, -440.3}, {31, 2.17, -440.3}, {40, 2.17, -440} }) do
  local v = Vector3:new(p[1], p[2], p[3])
  local res = S:CylinderQuery(v:PlusY(-1), v:PlusY(2), 0.6, S.Flag_Path, 0, 16)
  for i, id in ipairs(res) do
    local e, chain = id, {}
    for n = 1, 6 do
      chain[#chain + 1] = tostring(e)
      local okC, b = pcall(function() return vol:IsEditableChunk(e) end)
      if okC and b then break end
      local okP, par = pcall(function() if PIH:HasParentEntityID(e) then return PIH:GetParentID(e) end return T:GetParent(e) end)
      if not okP or par == nil or par == e then e = nil break end
      e = par
    end
    local s = string.format("(%.1f,%.1f) chain=%s", p[1], p[3], table.concat(chain, ">"))
    if e then
      local wp = T:CalculateWorldPosition(e)
      s = s .. string.format(" chunk=%s vol=%s pos=%.2f,%.2f,%.2f", tostring(e), tostring(vol:GetVolumeIDFromEntityID(e, false, false)), wp:GetX(), wp:GetY(), wp:GetZ())
    end
    r[#r + 1] = s
  end
end
return "\n" .. table.concat(r, "\n")
