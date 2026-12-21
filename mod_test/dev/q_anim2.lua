local function dump(v, d) d = d or 0 if type(v) ~= "table" then return tostring(v) end if d > 2 then return "{..}" end local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. "=" .. dump(x, d + 1) end return "{" .. table.concat(r, ", ") .. "}" end MPZ.dump = MPZ.dump or dump
local W = api.world.GetWorldAPIs()
local a, id = W.animals, 108284
local r = { "GetSpecies=" .. tostring(a.GetSpecies), "CreateAnimalInHabitat=" .. tostring(W.facilities.CreateAnimalInHabitat) }
local mt = getmetatable(a)
r[#r + 1] = "mt=" .. tostring(mt) .. " index=" .. tostring(mt and type(mt.__index))
if mt and type(mt.__index) == "table" then local n = 0 for k in pairs(mt.__index) do n = n + 1 end r[#r + 1] = "index entries=" .. n end
for _, f in ipairs({ "GetSpecies", "GetGender", "GetAge", "IsAlive", "GetWelfare", "EntityIDToAnimalGUID", "GetCurrentLocationType", "IsInHabitat" }) do
  local ok, v = pcall(function() return a[f](a, id) end)
  r[#r + 1] = f .. "=" .. (ok and MPZ.dump(v):sub(1, 200) or ("ERR " .. tostring(v):sub(1, 80)))
end
return table.concat(r, "\n")
