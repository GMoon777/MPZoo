-- The hour, the season and the weather a player chooses in the small panel of the clock. They are not the game's own clock (simsync.lua
-- keeps that one): the sun, the light, the season's look and the weather follow what is chosen there, and each game had its own.
--   SKY|minutes of the day or -1|season 0..4 or -1|weather chosen      -1: not chosen, the zoo's own clock
--   "=" instead of a value: this guest did not touch it (two players may change two things at once)
-- A guest that changes one sends it to the host; the host sends its own to everybody when it changes, and every 5 s.
-- The weather itself comes with the clock (SIM): here only what was chosen, so that a guest's choice becomes the host's.
if MPZ.SkySync and MPZ.SkySync.Uninstall then pcall(MPZ.SkySync.Uninstall) end
local W = api.world.GetWorldAPIs()
local M = { nSent = 0, nRecv = 0, nSet = 0, nWait = 1.5 }
MPZ.SkySync = M
MPZ.nSkyGen = (MPZ.nSkyGen or 0) + 1
local nGen = MPZ.nSkyGen
local bHost = not MPZ.sCoopPeer
local function L(s) MPZ.log("SKY " .. tostring(s)) end
local function num(x) return tonumber(tostring(x)) end
local function now() return api.time.GetTotalTimeUnscaled() end
local tKnown = { shuffle = true, clear = true, rain = true, cloudy = true, snow = true }
local function hud()
  local ok, h = pcall(function() return api.world.GetScript(api.world.GetActive()):GetHUD() end)
  return ok and type(h) == "table" and h or nil
end
local function state()
  local h = hud()
  if not h then return nil end
  local x = { tod = -1, season = -1, sky = tKnown[h.sSelectedWeather] and h.sSelectedWeather or "shuffle" }
  if W.park:IsApparentTimeOfDayOverridden() then
    local nH, nM = W.park:GetApparentTimeOfDay()
    x.tod = math.floor(num(nH)) * 60 + math.floor(num(nM))
  end
  if W.park:IsApparentTimeOfMonthOverridden() then
    local o = W.park:GetApparentTimeOfMonth()
    x.season = math.max(0, math.min(4, num(o:Season()) + num(o:SeasonProp())))
  end
  return x
end
M.State = state
local function sameTod(a, b) return a.tod == b.tod end
local function sameSeason(a, b) return (a.season < 0) == (b.season < 0) and math.abs(a.season - b.season) < 0.03 end
local function same(a, b) return sameTod(a, b) and sameSeason(a, b) and a.sky == b.sky end
local function text(x) return string.format("SKY|%d|%.3f|%s", x.tod, x.season, x.sky) end
local tLater   -- the newest message left aside while this player was changing something
local tLast, tLocal, tSent = nil, -100, -100   -- what both games are known to have; when this player changed something; when it was sent
local function send(x)
  local s = text(x)
  if not bHost and tLast then
    s = string.format("SKY|%s|%s|%s", sameTod(x, tLast) and "=" or x.tod, sameSeason(x, tLast) and "=" or string.format("%.3f", x.season), x.sky == tLast.sky and "=" or x.sky)
  end
  tLast, tSent = x, now()
  M.nSent = M.nSent + 1
  MPZ.Coop.N.send(s)
end
-- the panel's own functions: its sliders and buttons show what was chosen by the other player
local function apply(x)
  local h, me = hud(), state()
  if not h or not me then return false end
  if not sameTod(x, me) then
    h.bApparentEnabled = x.tod >= 0
    if x.tod >= 0 then h.nApparentHour, h.nApparentMinute = x.tod // 60, x.tod % 60 end
    h:_UpdateApparentTimeOverride()
    M.nSet = M.nSet + 1
  end
  if not sameSeason(x, me) then
    h.bApparentSeasonEnabled = x.season >= 0
    if x.season >= 0 then h.nApparentSeason = x.season end
    h:_UpdateApparentSeasonOverride()
    M.nSet = M.nSet + 1
  end
  if x.sky ~= me.sky then
    if bHost then h:OnWeatherControl_Select(x.sky .. "Weather") else h.sSelectedWeather = x.sky end   -- (a guest's weather is the host's, see SIM)
    M.nSet = M.nSet + 1
  end
  return true
end
MPZ.Coop.H.SKY = function(a)
  local me = bHost and state()
  local function of(s, v) if s == "=" and me then return v end return s end
  local nT, nS, sW = tonumber(of(a[2], me and me.tod)), tonumber(of(a[3], me and me.season)), of(a[4], me and me.sky)
  if not nT or not nS or nT ~= nT or nS ~= nS or nT < -1 or nT > 1439 or nS > 4 or not tKnown[sW] then return "REFUSED|SKY|text" end
  M.nRecv = M.nRecv + 1
  -- (this player is moving a slider: what comes now is older than what is seen here, and would pull it back)
  local x = { tod = math.floor(nT), season = nS < 0 and -1 or nS, sky = sW }
  if not bHost and now() - tLocal < M.nWait then tLater = x return "OK|SKY" end
  tLater = nil
  if apply(x) then
    x = state()
    if bHost then L("chosen by a guest: " .. text(x)) send(x)
    else
      if not tLast or not same(x, tLast) then L("the host has: " .. text(x)) end
      tLast = x
    end
  end
  return "OK|SKY"
end
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local tNext = 0
  while MPZ.nSkyGen == nGen do
    local t = now()
    if t >= tNext and not MPZ.bFrozen then
      tNext = t + 0.25   -- (a slider that moves is sent four times a second, not at every frame)
      local ok, err = pcall(function()
        local x = state()
        if not x or not bHost and not tLast then return end   -- (a guest says nothing before it knows what the host has)
        if tLast and not same(x, tLast) then
          tLocal = t
          if not bHost and x.sky ~= tLast.sky and MPZ.SimSync then MPZ.SimSync.nWeather, MPZ.SimSync.tHold = nil, t + M.nWait end
          send(x)
        elseif bHost and t - tSent >= 5 then send(x)
        elseif tLater and t - tLocal >= M.nWait then
          local y = tLater
          tLater = nil
          if apply(y) then tLast = state() end
        end
      end)
      if not ok and M.sErr ~= err then M.sErr = err L("error " .. tostring(err)) end
    end
    if api.task.YieldFrame() then return end
  end
end)
M.Uninstall = function()
  MPZ.nSkyGen = MPZ.nSkyGen + 1
  MPZ.Coop.H.SKY = nil
end
return "skysync ready"
