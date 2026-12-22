-- Zoo rating and reputation of the guest held on the host's.
-- The game's ParkRatingManager (Lua) works out reputation and rating every 5 s, then tells the engine how many guests
-- the zoo should have (guests:SetGuestSpawnData). Guest happiness is one of its inputs, and each game has its own guests,
-- so the two games drift apart. Here the host sends its result ("RATING|rating table|reputation table") and the guest
-- writes it over its own right after each calculation: same reputation, same rating, same target number of guests.
-- The guests themselves stay separate people in each game: their count follows the same target but is not equal to the unit.
-- WRITTEN WITH THE GAME CLOSED (20/12/2026): to check on the first run that M.mgr gets set (the class wrapper is reached).
if MPZ.RatingSync and MPZ.RatingSync.Uninstall then pcall(MPZ.RatingSync.Uninstall) end
local PRM = require("Managers.ParkRatingManager")
local W = api.world.GetWorldAPIs()
local M = { nSent = 0, nRecv = 0, nApplied = 0, nPeriod = 2 }
MPZ.RatingSync = M
MPZ.nRatingGen = (MPZ.nRatingGen or 0) + 1
local nGen = MPZ.nRatingGen
local prevCalc = PRM._CalculateRating
M.prevCalc = prevCalc
local function ser(t)
  local r = {}
  for k, v in pairs(t or {}) do
    if type(k) == "string" then
      if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then r[#r + 1] = k .. "=" .. string.format("%.9g", v)
      elseif type(v) == "boolean" then r[#r + 1] = k .. "=" .. (v and "T" or "F") end
    end
  end
  table.sort(r)
  return table.concat(r, ",")
end
local function deser(s)
  local t = {}
  for k, v in (s or ""):gmatch("([^=,]+)=([^,]+)") do
    if v == "T" then t[k] = true elseif v == "F" then t[k] = false else t[k] = tonumber(v) end
  end
  return t
end
local function over(tDst, tSrc) if tDst and tSrc then for k, v in pairs(tSrc) do tDst[k] = v end end end
local function applyHost(self)
  if not M.tRating then return end
  over(self.tZooRating, M.tRating)
  over(self.tZooReputation, M.tRep)
  M.nApplied = M.nApplied + 1
end
rawset(PRM, "_CalculateRating", function(self, ...)
  local r = prevCalc(self, ...)
  if MPZ.nRatingGen == nGen then
    M.mgr = self
    if MPZ.sCoopPeer then local ok, err = pcall(applyHost, self) if not ok then M.sErr = tostring(err) end end
  end
  return r
end)
-- the conservation rating the goals and the challenges read is worked out by the game itself: here too the host's value rules
local fnCons = W and W.park and W.park.GetConservationRating
if MPZ.sCoopPeer and type(fnCons) == "function" then
  M.fnConsSeen = function(self, ...)
    local n = M.tRep and tonumber(M.tRep.nSustainabilityRating)
    if n then return n end
    return fnCons(self, ...)
  end
  rawset(W.park, "GetConservationRating", M.fnConsSeen)
end
MPZ.Coop.H.RATING = function(a)
  M.nRecv = M.nRecv + 1
  M.tRating, M.tRep = deser(a[2]), deser(a[3])
  if M.mgr then applyHost(M.mgr) end   -- at once, so what the screens read does not wait for the next calculation
  return "OK|RATING"
end
M.Frame = function() return "RATING|" .. ser(M.mgr.tZooRating) .. "|" .. ser(M.mgr.tZooReputation) end
M.State = function()
  local m = M.mgr
  if not m then return "ratingsync manager not seen yet" end
  return string.format("ratingsync sent=%d recv=%d applied=%d rating=%.6g reputation=%.6g", M.nSent, M.nRecv, M.nApplied,
    tonumber(tostring(m.tZooRating.nRating)) or -1, tonumber(tostring(m.tZooReputation.nReputation)) or -1)
end
-- what the tests compare: reputation, rating, and the number of guests the engine was told to aim for
M.Read = function()
  local m = M.mgr
  if not m then return "manager not seen yet" end
  local g = api.world.GetWorldAPIs().guests
  return string.format("rep=%.6f rating=%.4f ideal=%s", m.tZooReputation.nReputation, m.tZooRating.nRating, tostring(g:GetIdealNumberOfGuests()))
end
M.Uninstall = function()
  MPZ.nRatingGen = MPZ.nRatingGen + 1
  rawset(PRM, "_CalculateRating", prevCalc)
  if M.fnConsSeen and W.park.GetConservationRating == M.fnConsSeen then rawset(W.park, "GetConservationRating", fnCons) end
  MPZ.Coop.H.RATING = nil
end
if not MPZ.sCoopPeer then
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local tNext = 0
    while MPZ.nRatingGen == nGen do
      local t = api.time.GetTotalTimeUnscaled()
      if t >= tNext and M.mgr and not MPZ.bFrozen then
        tNext = t + M.nPeriod
        local ok, s = pcall(M.Frame)
        if ok then MPZ.Coop.N.send(s) M.nSent = M.nSent + 1 else M.sErr = tostring(s) end
      end
      if api.task.YieldFrame() then return end
    end
  end)
end
return "ratingsync ready"
