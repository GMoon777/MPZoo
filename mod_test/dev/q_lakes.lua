-- The lakes of this game, for a comparison with the other: where each is filled from, its level, its colours. Sorted.
local gt = api.world.GetWorldAPIs().gameterrain
local r = {}
for _, id in ipairs(gt:GetAllLakes() or {}) do
  local s = ""
  pcall(function() local v = gt:GetLakeFillPoint(id) s = string.format("%.1f,%.1f,%.1f", v:GetX(), v:GetY(), v:GetZ()) end)
  pcall(function() s = s .. string.format(" level %.2f", gt:GetLakeSurfaceLevel(id)) end)
  pcall(function()
    local c = gt:GetLakeColourData(id)
    local k = {} for n in pairs(c) do k[#k + 1] = n end table.sort(k)
    for _, n in ipairs(k) do
      local x = c[n]
      if type(x) == "number" then s = s .. string.format(" %s=%.2f", n, x)
      elseif type(x) == "vector3" then s = s .. string.format(" %s=%.2f/%.2f/%.2f", n, x:GetX(), x:GetY(), x:GetZ())
      elseif type(x) == "string" or type(x) == "boolean" then s = s .. " " .. n .. "=" .. tostring(x) end
    end
  end)
  r[#r + 1] = s
end
table.sort(r)
return #r .. " lake(s): " .. table.concat(r, " | ")
