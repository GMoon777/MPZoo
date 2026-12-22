-- Guided tours: name, fee, start, end, stops (their order, kind and habitat), colours.
-- Every second each game compares its tours with what the others know. A tour that changed is sent whole, so the order in which
-- the game's screens make their calls does not matter, nor does a call this file does not know:
--   TOUR|SET|uid|name|fee|start|end|stop;stop...|tag=r,g,b;...       a stop: place^kind^habitat's place
--   TOUR|DEL|uid
-- Stops are named by where they stand, tours by a uid: "s<rank>" for those of the loaded zoo (sorted by their contents), "h<n>"
-- for those the host creates in this session, "g<tag>-<n>" for a guest's. The host has the last word: once it applied a guest's
-- change it sends the result to everybody, so two players who change the same tour at once end up with the same one.
-- WRITTEN WITHOUT THE GAME (22/12/2026): tests in tours_test.py, still to be run on two PCs.
if MPZ.TourSync and MPZ.TourSync.Uninstall then pcall(MPZ.TourSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local V = W.tours
local Vector3 = require("Vector3")
local M = { tId = {}, tUid = {}, tLast = {}, tWait = {}, nSent = 0, nRecv = 0 }
MPZ.TourSync = M
MPZ.nTourGen = (MPZ.nTourGen or 0) + 1
local nGen = MPZ.nTourGen
local bApply = false
local function L(s) MPZ.log("TOUR " .. tostring(s)) end
local function clean(s) return (tostring(s or ""):gsub("[|~;%^%c]", "/"):sub(1, 80)) end
local function pos(e)
  local ok, p = pcall(function() return W.transform:CalculateWorldPosition(e) end)
  return ok and p and string.format("%.2f,%.2f,%.2f", p:GetX(), p:GetY(), p:GetZ()) or nil
end
local function tours() local t = V:GetAllTours() return type(t) == "table" and t or {} end
local function stopAt(sPos) for _, e in pairs(V:GetAllStops() or {}) do if pos(e) == sPos then return e end end end
local function habKey(e) return e and MPZ.SetSync and MPZ.SetSync.Key and MPZ.SetSync.Key(e) or "-" end
-- the whole tour as text, the same in every game
local function read(e)
  local r = {}
  for _, s in ipairs(V:GetStops(e) or {}) do r[#r + 1] = (pos(s) or "?") .. "^" .. tostring(V:GetActivityType(s)) .. "^" .. habKey(V:GetActivity(s)) end
  local c = {}
  for sTag, tUses in pairs(V:GetTourFlexiColours(e) or {}) do
    for _, u in pairs(tUses) do
      if not u.bIsPattern and u.vColour then c[#c + 1] = string.format("%s=%.3f,%.3f,%.3f", tostring(sTag), u.vColour:GetX(), u.vColour:GetY(), u.vColour:GetZ()) break end
    end
  end
  table.sort(c)
  local p, d = V:GetPickupPoint(e), V:GetDropoffPoint(e)
  return table.concat({ clean(api.ui2.GetEntityName(e)), string.format("%.9g", V:GetTourFee(e) or 0), p and pos(p) or "-", d and pos(d) or "-", table.concat(r, ";"), table.concat(c, ";") }, "|")
end
local function forget(sUid) local e = M.tId[sUid] M.tId[sUid] = nil M.tLast[sUid] = nil M.tWait[sUid] = nil if e then M.tUid[e] = nil end end
local function register(sUid, e) M.tId[sUid] = e M.tUid[e] = sUid end
local function send(s) M.nSent = M.nSent + 1 L("send " .. s .. " -> " .. tostring(MPZ.Coop.N.send(s))) end
local function tag()   -- so that two guests never make the same uid
  local h, s = 0, tostring(MPZ.Lobby and MPZ.Lobby.Name and MPZ.Lobby.Name() or "") .. tostring(api.time.GetTotalTimeUnscaled())
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 1679616 end
  return string.format("%x", h)
end
local sPrefix, nNew = MPZ.sCoopPeer and ("g" .. tag() .. "-") or "h", 0
do   -- the tours of the loaded zoo: known to everybody already
  local t = {}
  for _, e in pairs(tours()) do t[#t + 1] = { e = e, s = read(e) } end
  table.sort(t, function(a, b) return a.s < b.s end)
  for i, x in ipairs(t) do register("s" .. i, x.e) M.tLast["s" .. i] = x.s end
  M.nStart = #t
end
-- makes the tour what the message says; false when a stop is not there yet (it may still be on its way)
local function apply(sUid, a)
  local sName, nFee, sPick, sDrop, sStops, sCol = a[4], tonumber(a[5]) or 0, a[6], a[7], a[8] or "", a[9] or ""
  local bAll, tStops = true, {}
  local function find(s) if s == "-" or s == nil then return nil end local e = stopAt(s) if not e then bAll = false end return e end
  local ePick, eDrop = find(sPick), find(sDrop)
  for s in sStops:gmatch("[^;]+") do
    local sPos, sKind, sHab = s:match("^([^%^]*)%^([^%^]*)%^(.*)$")
    local e = sPos and find(sPos)
    if e then tStops[#tStops + 1] = { e = e, nKind = tonumber(sKind), eHab = sHab ~= "-" and MPZ.SetSync and MPZ.SetSync.Find and MPZ.SetSync.Find(sHab) or nil } end
  end
  if not bAll then return false end
  local e = M.tId[sUid]
  if not e then
    local tok = api.entity.CreateRequestCompletionToken()
    e = api.entity.InstantiatePrefab("VIPTour_Tour", nil, tok)
    while not api.entity.HaveRequestsCompleted(tok) do coroutine.yield() end
    if MPZ.nTourGen ~= nGen then return true end   -- the zoo was replaced meanwhile
    register(sUid, e)
  end
  api.ui2.SetEntityName(e, sName)
  if V:GetTourFee(e) ~= nFee then V:SetTourFee(e, nFee) end
  if V:GetPickupPoint(e) ~= ePick then V:SetPickupPoint(e, ePick) end
  if V:GetDropoffPoint(e) ~= eDrop then V:SetDropoffPoint(e, eDrop) end
  -- the game lets a stop belong to one tour only
  local tPlan, tNow, bSame = {}, V:GetStops(e) or {}, true
  for i, s in ipairs(tStops) do
    local eOther = V:GetTour(s.e)
    if eOther and eOther ~= e then for k, x in ipairs(V:GetStops(eOther) or {}) do if x == s.e then V:RemoveStop(eOther, k) break end end end
    tPlan[i] = s.e
    if tNow[i] ~= s.e then bSame = false end
  end
  if not bSame or #tNow ~= #tPlan then V:SetStops(e, tPlan) end
  for _, s in ipairs(tStops) do
    if s.nKind and V:GetActivityType(s.e) ~= s.nKind then V:SetActivityType(s.e, s.nKind) end
    if s.eHab and V:GetActivity(s.e) ~= s.eHab then V:SetActivity(s.e, s.eHab) end
  end
  local sNow = read(e):match("[^|]*$")
  if sCol ~= sNow then
    for sTag, x, y, z in sCol:gmatch("([^=;]+)=([^,;]+),([^,;]+),([^,;]+)") do
      if not (";" .. sNow .. ";"):find(";" .. sTag .. "=" .. x .. "," .. y .. "," .. z .. ";", 1, true) then
        V:SetTourFlexiColour(e, tonumber(sTag) or sTag, Vector3:new(tonumber(x), tonumber(y), tonumber(z)))
      end
    end
  end
  return true
end
local function applySafe(sUid, a)
  bApply = true
  local ok, r = pcall(apply, sUid, a)
  bApply = false
  if not ok then L("apply error " .. tostring(r)) return nil, tostring(r) end
  if MPZ.nTourGen ~= nGen then return true end
  if r and M.tId[sUid] then
    M.tLast[sUid] = read(M.tId[sUid])
    if not MPZ.sCoopPeer then send("TOUR|SET|" .. sUid .. "|" .. M.tLast[sUid]) end   -- the host's word, to everybody
  end
  return r
end
MPZ.Coop.H.TOUR = function(a)
  M.nRecv = M.nRecv + 1
  local c, sUid = a[2], tostring(a[3])
  if not sUid:match("^[shg][%w%-]+$") then return "REFUSED|TOUR|uid" end
  if c == "DEL" then
    local e = M.tId[sUid]
    forget(sUid)
    if e then for _, x in pairs(tours()) do if x == e then api.entity.DestroyEntity(e) break end end end
    if e and not MPZ.sCoopPeer then send("TOUR|DEL|" .. sUid) end
    return "OK|TOUR|DEL|" .. sUid
  elseif c == "SET" and #a >= 9 then
    M.tWait[sUid] = nil
    local r, err = applySafe(sUid, a)
    if r == nil then return "ERROR|TOUR|" .. err end
    if not r then M.tWait[sUid] = { a = a, n = 0 } return "OK|TOUR|waiting for its stops|" .. sUid end
    return "OK|TOUR|SET|" .. sUid
  end
  return "REFUSED|TOUR|" .. tostring(c)
end
-- what this player changed since the last look
M.Look = function()
  if bApply then return end
  local tHere = {}
  for _, e in pairs(tours()) do
    tHere[e] = true
    local sUid = M.tUid[e]
    if not sUid then nNew = nNew + 1 sUid = sPrefix .. nNew register(sUid, e) end
    local s = read(e)
    if s ~= M.tLast[sUid] and not M.tWait[sUid] then M.tLast[sUid] = s send("TOUR|SET|" .. sUid .. "|" .. s) end
  end
  local tGone = {}
  for sUid, e in pairs(M.tId) do if not tHere[e] then tGone[#tGone + 1] = sUid end end
  for _, sUid in ipairs(tGone) do forget(sUid) send("TOUR|DEL|" .. sUid) end
end
-- a tour that came before its stops: tried again, for 20 s
M.Retry = function()
  for sUid, w in pairs(M.tWait) do
    w.n = w.n + 1
    if w.n > 20 then M.tWait[sUid] = nil L("given up: a stop of tour " .. sUid .. " never came")
    elseif applySafe(sUid, w.a) ~= false then M.tWait[sUid] = nil end
    return   -- one at a time: the table changed
  end
end
M.List = function() local r = {} for _, e in pairs(tours()) do r[#r + 1] = read(e) end table.sort(r) return #r .. " " .. table.concat(r, " // ") end
M.Uninstall = function() MPZ.nTourGen = MPZ.nTourGen + 1 MPZ.Coop.H.TOUR = nil end
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local tNext = 0
  while MPZ.nTourGen == nGen do
    local t = api.time.GetTotalTimeUnscaled()
    if t >= tNext and not MPZ.bFrozen then
      tNext = t + 1
      local ok, err = pcall(function() M.Retry() M.Look() end)
      if not ok and M.sErr ~= err then M.sErr = err L("look error " .. tostring(err)) end
    end
    if api.task.YieldFrame() then return end
  end
end)
return "toursync ready, " .. M.nStart .. " tours"
