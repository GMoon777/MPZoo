local Vector3 = require("Vector3")
local W = api.world.GetWorldAPIs()
local vol, T = W.volumes, W.transform
local r = {}
for _, p in ipairs({ {66.4, -430.85}, {65.8, -453}, {83.7, -430.5}, {30, -440.3} }) do
  local vS = Vector3:new(p[1], 30, p[2])
  local ok1, part, pos = pcall(function() return vol:GetNavPartFromRay(vS, -Vector3.YAxis) end)
  local ok2, d, v, e = pcall(function() return vol:Raycast(vS, -Vector3.YAxis) end)
  local s = string.format("(%.1f,%.1f) nav=%s %s %s | ray=%s dist=%s vol=%s edge=%s", p[1], p[2], tostring(ok1), tostring(part), tostring(pos), tostring(ok2), tostring(d), tostring(v), tostring(e))
  if ok1 and type(part) == "number" then
    local ok3, wp = pcall(function() return T:CalculateWorldPosition(part) end)
    local ok4, vid = pcall(function() return vol:GetVolumeIDFromEntityID(part, false, false) end)
    s = s .. " | partpos=" .. (ok3 and wp and string.format("%.1f,%.1f,%.1f", wp:GetX(), wp:GetY(), wp:GetZ()) or tostring(wp)) .. " volOfPart=" .. tostring(vid)
  end
  r[#r + 1] = s
end
return "\n" .. table.concat(r, "\n")
