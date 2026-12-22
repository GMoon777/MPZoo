-- probe: health functions of one land animal (MPZ.sProbe = step)
local W = api.world.GetWorldAPIs() local A = W.animals
local ids = {}
for _, h in ipairs(W.habitat:GetHabitats()) do for _, e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do ids[#ids + 1] = { tostring(A:EntityIDToAnimalGUID(e)), e } end end
table.sort(ids, function(a, b) return a[1] < b[1] end)
local function show(v) if type(v) == "table" then local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. "=" .. show(x) end return "{" .. table.concat(r, ",") .. "}" end return tostring(v) end
local function try(f, ...) local a = { ... } local r = table.pack(pcall(function() return A[f](A, table.unpack(a)) end)) local t = {} for i = 1, r.n do t[i] = show(r[i]) end return f .. "=" .. table.concat(t, "/") end
local out = {}
for i, x in ipairs(ids) do
  local e = x[2]
  out[#out + 1] = x[1]:sub(1, 6) .. " " .. table.concat({ try("GetSpecies", e), try("IsAnimalInfected", e), try("GetAnimalDisease", e), try("GetAnimalDiseaseStage", e), try("IsAnimalDiseaseIdentified", e), try("IsAnimalInjured", e), try("IsEscaped", e), try("GetWelfare", e), try("GetNeed", e, 1) }, " ")
end
if ids[1] then out[#out + 1] = try("GetDiseasesForSpecies", A:GetSpecies(ids[1][2])) end
return table.concat(out, " ## ")
