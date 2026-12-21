-- Reads the simulation state that the mod has to keep identical on both games (one "SIM key=value" line per item).
-- MPZ.SimRead() returns a flat table key -> string; dofile returns the printable text.
local W = api.world.GetWorldAPIs()
local function num(x) local n = tonumber(tostring(x)) return n end
local function f(x, d) local n = num(x) if not n then return tostring(x) end return string.format("%." .. (d or 2) .. "f", n) end
local function flat(o, k, v, depth)
  if type(v) == "table" and (depth or 0) < 3 then
    local keys = {} for kk in pairs(v) do keys[#keys + 1] = kk end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, kk in ipairs(keys) do flat(o, k .. "." .. tostring(kk), v[kk], (depth or 0) + 1) end
  elseif type(v) == "number" then o[k] = f(v, 3)
  elseif type(v) ~= "function" and type(v) ~= "userdata" then o[k] = tostring(v) end
end
MPZ.SimRead = function()
  local o = {}
  local function try(k, fn) if MPZ.bSimTrace then MPZ.log("SIMSTEP " .. k) end local ok, a, b, c, d = pcall(fn) if not ok then o[k] = "ERR " .. tostring(a):sub(1, 90) end return ok, a, b, c, d end
  -- 1 visitors
  try("guests.total", function() o["guests.total"] = tostring(W.guests:GetNumGuests()) end)
  try("guests.inside", function() o["guests.inside"] = tostring(W.guests:GetNumGuestsInsidePark()) end)
  try("guests.season", function() local a, b, c, d = W.park:GetParkVisitorSeasonStats() o["guests.lastseason"] = tostring(a) o["guests.lifetime"] = tostring(c) o["guests.thisseason"] = tostring(d) end)
  try("park.open", function() o["park.open"] = tostring(W.park:IsParkOpenForGuests()) end)
  -- 2 money, 9 conservation credits
  try("money", function() local c, bU, cc, bUcc = W.money:GetHUDData() o["money.cash"] = f(c) o["money.unlimited"] = tostring(bU) o["cc.credits"] = f(cc) o["cc.unlimited"] = tostring(bUcc) end)
  -- 3 time and seasons
  try("time.ofday", function() o["time.ofday"] = f(W.park:GetTimeOfDay(), 3) end)
  try("time.month", function()
    local t = W.park:GetTimeOfMonth()
    for _, m in ipairs({ "Year", "Season", "Month", "Day", "SeasonProp", "Prop" }) do
      local ok, v = pcall(function() return t[m](t) end)
      o["time." .. m:lower()] = ok and f(v, 4) or "ERR"
    end
  end)
  try("time.total", function() o["time.total"] = f(api.time.GetTotalTime(), 1) end)
  -- 4 staff
  try("staff", function()
    local S = W.staff
    for _, k in ipairs({ "Keeper", "Vet", "Mechanic", "Janitor", "Vendor", "Presenter" }) do
      local e = S["StaffType_" .. k]
      if e ~= nil then o["staff." .. k:lower()] = tostring(S:GetEmployedCount(e)) end
    end
  end)
  -- 6 objectives / challenges
  try("objectives", function()
    local M = W.ObjectiveManager
    if M then flat(o, "objectives.completion", M:GetCompletion()) local t = M:GetObjectives() o["objectives.count"] = type(t) == "table" and tostring(#t) or tostring(t) end
  end)
  -- 7 trade centre and storage
  try("trade", function()
    o["trade.animals"] = tostring(W.park:GetNumberOfAnimalsInTradeCentre()) o["trade.capacity"] = tostring(W.park:GetTradeCentreMaxCapacity())
    o["trade.exhibit"] = tostring(W.park:GetNumberOfAnimalsInExhibitTradeCentre())
    o["trade.nextspawn"] = f(W.park:GetTimeUntilNextExchangeSpawn(), 1)
  end)
  -- 8 research
  try("research", function()
    local R = W.research
    o["research.inprogress"] = tostring(R:GetTotalInProgressResearchTopics())
    o["research.completedtiers"] = tostring(R:GetCompletedTierCount(R.ResearchedBy_Count))
  end)
  -- 10 reputation and ratings
  try("reputation", function()
    local m = W.environment:RequestInterface("Interfaces.IParkRatingManager")
    o["reputation.value"] = f(m:GetReputation(), 4)
    flat(o, "reputation.cat", m:GetReputationCategories())
  end)
  try("rating", function()
    o["rating.conservation"] = f(W.park:GetConservationRating(), 4) o["rating.education"] = f(W.park:GetEducationRating(), 4)
    o["rating.accreditation"] = tostring(W.park:GetCurrentAccreditationTier())
  end)
  -- 11 average guest needs
  try("needs", function() flat(o, "needs", W.guests:GetGlobalAverageNeeds()) end)
  try("needs.happiness", function() o["needs.avghappiness"] = f(W.guests:GetGuestAverageHappiness(), 4) end)
  -- 12 temperature and weather
  try("weather", function()
    local w = W.weather
    o["weather.temperature"] = f(w:GetExposedTemperature(), 2) o["weather.water"] = f(w:GetWaterAmbientTemperature(), 2)
    local a, b = w:GetHUDData() o["weather.current"] = tostring(a) o["weather.next"] = tostring(b)
    o["weather.state"] = tostring(w:GetCurrentStateName()) o["weather.target"] = tostring(w:GetTargetStateName())
  end)
  -- 13 habitat upkeep
  try("habitat", function()
    local H = W.habitat
    local t = H:GetHabitats()
    table.sort(t)
    for i, h in ipairs(t) do o["habitat." .. tostring(h) .. ".clean"] = f(H:GetCleanlinessRating(h), 4) end
  end)
  return o
end
-- outside a loaded zoo some of these calls never return (game hang, 20/12/2026 20:11)
if not MPZ.bCoop then return "SIM refused: no co-op session running in this game" end
local o = MPZ.SimRead()
local keys = {} for k in pairs(o) do keys[#keys + 1] = k end
table.sort(keys)
local t = {} for _, k in ipairs(keys) do t[#t + 1] = "SIM " .. k .. "=" .. o[k] end
return "\n" .. table.concat(t, "\n")
