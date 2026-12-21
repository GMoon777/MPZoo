local W = api.world.GetWorldAPIs()
local r = {}
for _, n in ipairs({ "navigationrequests", "navigationworld", "motiongraph", "boids", "boid", "animalbehaviour", "behaviour", "locomotion", "animalnavigation", "swimming", "flock" }) do
  local t = W[n]
  local s = {}
  if t then for k in pairs(t) do s[#s + 1] = k end local mt = getmetatable(t) if type(mt) == "table" and type(mt.__index) == "table" then for k in pairs(mt.__index) do s[#s + 1] = k end end end
  table.sort(s)
  r[#r + 1] = n .. (t and (" [" .. #s .. "]: " .. table.concat(s, " ")) or " = nil")
end
local names = {}
for k in pairs(W) do names[#names + 1] = k end
table.sort(names)
return table.concat(r, "\n") .. "\nAPIS: " .. table.concat(names, " ")
