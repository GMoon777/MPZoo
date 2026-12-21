local W = api.world.GetWorldAPIs()
local A, H, T = W.animals, W.habitat, W.transform
local r = {}
local hs = H:GetHabitats()
local tAll = {}
for _, h in ipairs(hs) do
  local a = H:GetAnimalsInHabitat(h) or {}
  r[#r + 1] = "habitat " .. h .. " aquarium=" .. tostring(H:IsAquarium(h)) .. " animals=" .. #a
  for _, id in ipairs(a) do tAll[#tAll + 1] = id end
end
local ex = W.exhibits:GetAllExhibits()
for _, e in ipairs(ex) do local a = W.exhibits:GetAnimalsInExhibit(e) or {} r[#r + 1] = "exhibit " .. tostring(e) .. " animals=" .. #a end
for i, id in ipairs(tAll) do
  if i > 12 then break end
  local p = T:CalculateWorldPosition(id)
  r[#r + 1] = string.format("%d %s g=%s age=%.3f welfare=%.3f guid=%s pos=%s", id, tostring(A:GetSpecies(id)), tostring(A:GetGender(id)), A:GetAge(id), A:GetWelfare(id), tostring(A:EntityIDToAnimalGUID(id)), tostring(p))
end
r[#r + 1] = "total=" .. #tAll .. " zoo=" .. tostring(W.park:GetParkName()) .. " guests=" .. tostring(W.guests:GetNumGuests()) .. " cash=" .. tostring(W.money:GetCash()) .. " tod=" .. tostring(W.park:GetTimeOfDay())
MPZ.tAnimals = tAll
return table.concat(r, "\n")
