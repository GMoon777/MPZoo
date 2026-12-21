local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local vol, T, S, PIH = W.volumes, W.transform, W.spatial, W.PlayerInteractionHandler
local r = { "Flag_Path=" .. tostring(S.Flag_Path) }
for _, p in ipairs({ {65.8, 2.17, -453}, {30, 2.17, -440.3} }) do
  local v = Vector3:new(p[1], p[2], p[3])
  local ok, res = pcall(function() return S:CylinderQuery(v:PlusY(-1), v:PlusY(2), 0.6, S.Flag_Path, 0, 16) end)
  r[#r + 1] = string.format("(%.1f,%.1f) query=%s n=%s", p[1], p[3], tostring(ok), type(res) == "table" and #res or tostring(res))
  if ok and type(res) == "table" then
    for i, id in ipairs(res) do
      local e = id
      local okP, par = pcall(function() if PIH:HasParentEntityID(e) then return PIH:GetParentID(e) end end)
      local okC, bChunk = pcall(function() return vol:IsEditableChunk(e) end)
      local okW, wp = pcall(function() return T:CalculateWorldPosition(e) end)
      local okV, vid = pcall(function() return vol:GetVolumeIDFromEntityID(e, false, false) end)
      r[#r + 1] = string.format("  id=%s parent=%s chunk=%s vol=%s pos=%s", tostring(e), tostring(par), tostring(bChunk), tostring(vid),
        okW and wp and string.format("%.2f,%.2f,%.2f", wp:GetX(), wp:GetY(), wp:GetZ()) or tostring(wp))
    end
  end
end
return "\n" .. table.concat(r, "\n")
