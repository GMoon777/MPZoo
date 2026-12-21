local W = api.world.GetWorldAPIs()
local r = {}
local h = W.habitat:GetHabitats()
r[#r + 1] = "habitats=" .. #h
local nA, first = 0, nil
for _, id in ipairs(h) do local a = W.habitat:GetAnimalsInHabitat(id) or {} nA = nA + #a first = first or a[1] end
r[#r + 1] = "animals in habitats=" .. nA .. " first=" .. tostring(first)
for _, n in ipairs({ "wildterritory", "transform", "guests", "staff", "money", "park" }) do
  local t = {} for k, v in pairs(W[n]) do if type(v) == "function" then t[#t + 1] = k end end table.sort(t)
  r[#r + 1] = n .. "(" .. #t .. "): " .. table.concat(t, " ")
end
if first then
  local ok, tr = pcall(function() return W.transform:GetTransform(first) end)
  r[#r + 1] = "transform ok=" .. tostring(ok) .. " " .. tostring(tr and tr.GetPos and tr:GetPos())
end
return table.concat(r, "\n")
