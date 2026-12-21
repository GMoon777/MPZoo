-- list of the path chunks (position, volume) around a point: the same on both games when the paths are the same
local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local vol, T, S, PIH = W.volumes, W.transform, W.spatial, W.PlayerInteractionHandler
local c = Vector3:new(MPZ.qx or 60, 2, MPZ.qz or -440)
local res = S:CylinderQuery(c:PlusY(-30), c:PlusY(30), MPZ.qr or 80, S.Flag_Path, 0, 4000)
local seen, t = {}, {}
for _, id in ipairs(res) do
  local e = id
  for _ = 1, 6 do
    local okC, b = pcall(function() return vol:IsEditableChunk(e) end)
    if okC and b then break end
    local okP, par = pcall(function() if PIH:HasParentEntityID(e) then return PIH:GetParentID(e) end return T:GetParent(e) end)
    if not okP or par == nil or par == e then e = nil break end
    e = par
  end
  if e and not seen[e] then
    seen[e] = true
    local p = T:CalculateWorldPosition(e)
    t[#t + 1] = string.format("%.2f,%.2f,%.2f", p:GetX(), p:GetY(), p:GetZ())
  end
end
table.sort(t)
return "chunks=" .. #t .. " raw=" .. #res .. "\n" .. table.concat(t, "\n")
