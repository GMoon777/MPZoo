-- Prints a comparable summary of the zoo state (one "ST key=value" line per item) for compare.py.
local W = api.world.GetWorldAPIs()
local A, H, T = W.animals, W.habitat, W.transform
local function try(f, ...) local ok, r = pcall(f, ...) if ok then return r end return "ERR" end
local o = {}
local function put(k, v) o[#o + 1] = "ST " .. k .. "=" .. tostring(v) end
put("version", dofile("H:/Planete zoo 2/mod_test/dev/version.lua"))
put("park", try(W.park.GetParkName, W.park))
put("cash", try(W.money.GetCash, W.money))
put("guests", try(W.guests.GetNumGuests, W.guests))
put("timeofday", string.format("%.2f", tonumber(try(W.park.GetTimeOfDay, W.park)) or -1))
put("totaltime", string.format("%.1f", api.time.GetTotalTime()))
local habs = try(H.GetHabitats, H)
put("habitats", type(habs) == "table" and #habs or habs)
local n = 0
if type(habs) == "table" then
  for _, h in ipairs(habs) do
    for _, id in ipairs(H:GetAnimalsInHabitat(h) or {}) do
      n = n + 1
      local g = tostring(A:EntityIDToAnimalGUID(id))
      local p = T:CalculateWorldPosition(A:GetAnimalVisual(id))
      put("animal." .. g, string.format("%s age=%.2f welfare=%.2f alive=%s pos=%.1f,%.1f,%.1f", tostring(A:GetSpecies(id)), tonumber(try(A.GetAge, A, id)) or -1, tonumber(try(A.GetWelfare, A, id)) or -1, tostring(try(A.IsAlive, A, id)), p:GetX(), p:GetY(), p:GetZ()))
    end
  end
end
put("animals", n)
local ex = try(W.exhibits.GetAllExhibits, W.exhibits)
put("exhibits", type(ex) == "table" and #ex or ex)
-- scenery: number of placed parts and a checksum of their names (ids of parts built after loading differ between games)
local P, nParts, nSum, nMax = W.placement, 0, 0, 0
for id = 1, 20000 do
  local s = P:GetPartResourceName(id)
  if s then nParts = nParts + 1 nMax = id for i = 1, #s do nSum = (nSum + s:byte(i) * i) % 1000000007 end end
end
put("parts", nParts) put("parts.namesum", nSum)
if MPZ.Coop and MPZ.Coop.tStats then local c = MPZ.Coop.tStats put("coop.sent+recv", c.nSent + c.nRecv) end
return "\n" .. table.concat(o, "\n")
