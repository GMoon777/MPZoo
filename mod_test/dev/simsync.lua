-- Keeps the simulation of the guest on the host's: game clock (date, season, hour), weather, cash, conservation credits.
-- The game has no function to set its clock, so a guest runs faster or slower until its clock matches: only once the two are M.nFar seconds
-- apart, and only at speeds the game itself knows (half, 1x, 2x, 5x). Its sound follows the speed: PlanetZoo2.exe has a sound state for each of
-- those and for no other. Before, the speed was set again every second to something like 1.07, and two guests lost the sound of the animals and the
-- visitors again and again until they loaded the zoo, the host, whose speed is never touched, never did (29/12/2026). Seen in the program and in
-- the log of the host, not proven in the game yet.
-- Host: sends "SIM|clock|weather|cash|unlimited|cc|unlimitedcc" every second. Guest: H.SIM applies it.
if MPZ.SimSync and MPZ.SimSync.Stop then pcall(MPZ.SimSync.Stop) end
local W = api.world.GetWorldAPIs()
local M = { nFar = 3, nVeryFar = 10, nNear = 1, nCatch = 0, nCatchTime = 0, nPeak = 1, nErr = 0, nMaxErr = 0, nFrames = 0, nWeatherSet = 0, nCashSet = 0, nRate = 1 }
MPZ.SimSync = M
MPZ.nSimGen = (MPZ.nSimGen or 0) + 1
local nGen = MPZ.nSimGen
local function num(x) return tonumber(tostring(x)) end
-- seconds of game time since year 0
local function clock()
  local t = W.park:GetTimeOfMonth()
  return ((num(t:Year()) * 12 + num(t:Month())) + num(t:Prop())) * num(W.park:GetMonthDurationInSeconds())
end
M.Clock = clock
local function frame()
  local w = W.weather:GetHUDData()
  return string.format("SIM|%.3f|%s|%.2f|%d|%.2f|%d", clock(), tostring(w), num(W.money:GetCash()) - (MPZ.nCashLoan or 0), W.money:HasUnlimitedCash() and 1 or 0,
    num(W.money:GetConservationCredits()), select(4, W.money:GetHUDData()) and 1 or 0)
end
M.Frame = frame
M.Stop = function()
  MPZ.nSimGen = MPZ.nSimGen + 1
  if M.ts then pcall(api.time.SetTimeScaler, M.ts, 1) pcall(api.time.ReleaseTimeScaler, M.ts) M.ts = nil end
  if M.nWeather then pcall(function() W.weather:ClearWeatherOverride() end) M.nWeather = nil end
end
-- guest side
MPZ.Coop.H.SIM = function(a)
  if MPZ.bNoSimApply then return "OK|SIM" end   -- this game's zoo is being handed to the host: its own money stays
  M.nFrames = M.nFrames + 1
  -- A clock that waited behind other actions before it was read (coop.lua says so) is older than it looks: compared with
  -- this game's clock of now, it made the simulation nearly stop, then run to catch up. It sets no speed: the simulation
  -- goes at its ordinary speed (with what this PC lacks, learnt below) until a clock read as it arrives says more.
  local bLate = M.bLate
  M.bLate = nil
  if bLate then M.nLate = (M.nLate or 0) + 1 M.nWay = nil
  else
    local e = tonumber(a[2]) - clock()   -- > 0: this game is behind the host
    M.nErr = e
    if M.nFrames > 5 and math.abs(e) > M.nMaxErr then M.nMaxErr = math.abs(e) end
    -- (below 15 frames a second the game itself slows down, it caps its time step: such a PC catches up again and again)
    if M.nWay and e * M.nWay <= M.nNear then M.nWay = nil end
    if not M.nWay and math.abs(e) > M.nFar then M.nWay = e > 0 and 1 or -1 M.nCatch = M.nCatch + 1 end
    if M.nWay == 2 and e < M.nVeryFar / 2 then M.nWay = 1 elseif M.nWay == 1 and e > M.nVeryFar then M.nWay = 2 end   -- (just after loading the zoo, which went on meanwhile)
  end
  -- the speed the players chose, and what this game is to run at now: k makes the one out of the other
  local nIdx = MPZ.Speed and MPZ.Speed.hud and MPZ.Speed.hud.nTimeScaleIndex or 1
  local nBase = ({ 1, 2, 5 })[nIdx] or 1
  local nTo = nBase
  if M.nWay == -1 then nTo = ({ 0.5, 1, 2 })[nIdx] or 0.5
  elseif M.nWay == 1 then nTo = nBase == 1 and 2 or 5
  elseif M.nWay == 2 then nTo = 5 end
  local k = nTo / nBase
  if k ~= 1 then M.nCatchTime = M.nCatchTime + 1 end   -- (one clock a second)
  if math.abs(k - 1) > math.abs(M.nPeak - 1) then M.nPeak = k end
  if not M.ts then M.ts = api.time.AcquireTimeScaler() end
  if k ~= M.nRate then api.time.SetTimeScaler(M.ts, k) M.nRate = k end
  local w = tonumber(a[3])
  -- (tHold: this player has just chosen another weather in the panel, the host does not know yet; skysync.lua)
  -- (not overridden any more: "random weather" was pressed here, which gives this game a weather of its own)
  if w and (w ~= M.nWeather or W.weather.IsWeatherOverriden and not W.weather:IsWeatherOverriden()) and not (M.tHold and api.time.GetTotalTimeUnscaled() < M.tHold) then W.weather:SetWeatherOverride(w) M.nWeather = w M.nWeatherSet = M.nWeatherSet + 1 end
  local bU = a[5] == "1"
  if W.money:HasUnlimitedCash() ~= bU then W.money:SetUnlimitedCash(bU) end
  local c = tonumber(a[4])
  if c then c = c + (MPZ.nCashLoan or 0) end   -- (lent for the time of an action: see HD.lend, coop.lua)
  if c and math.abs(num(W.money:GetCash()) - c) > 0.5 then W.money:SetCash(c) M.nCashSet = M.nCashSet + 1 end
  -- (unlimited credits: sent since the first version, never applied)
  if a[7] and W.money.SetUnlimitedCCs and select(4, W.money:GetHUDData()) ~= (a[7] == "1") then W.money:SetUnlimitedCCs(a[7] == "1") end
  local cc = tonumber(a[6])
  if cc and math.abs(num(W.money:GetConservationCredits()) - cc) > 0.5 then W.money:SetConservationCredits(cc) end
  return "OK|SIM"
end
M.State = function()
  return string.format("simsync frames=%d err=%.3f s maxerr=%.3f s rate=%.3f weatherset=%d cashset=%d", M.nFrames, M.nErr, M.nMaxErr, M.nRate, M.nWeatherSet, M.nCashSet)
end
-- what the log says every 30 s (session.lua): how fast this game runs, and how far its clock is from the host's
M.Say = function()
  local s = string.format("clock off by %.2f s, game speed set to %.2f, corrected for %d s in %d time(s), furthest %.2f", M.nErr, M.nRate, M.nCatchTime, M.nCatch, M.nPeak)
  M.nCatchTime, M.nCatch, M.nPeak = 0, 0, 1
  return s
end
-- host side
if not MPZ.sCoopPeer then
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local tNext = 0
    while MPZ.nSimGen == nGen do
      local t = api.time.GetTotalTimeUnscaled()
      if t >= tNext and not MPZ.bFrozen then
        tNext = t + (M.nPeriod or 1)
        local ok, s = pcall(frame)
        if ok then MPZ.Coop.N.send(s) M.nFrames = M.nFrames + 1 else M.sErr = tostring(s) end
      end
      if api.task.YieldFrame() then return end
    end
  end)
end
return "simsync ready"
