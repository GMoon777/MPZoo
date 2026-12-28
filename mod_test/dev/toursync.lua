-- Guided tours: name, fee, start, end, stops (their order, kind and habitat), colours.
-- Every second each game compares its tours with what the others know. A tour that changed is sent whole, so the order in which
-- the game's screens make their calls does not matter, nor does a call this file does not know:
--   TOUR|SET|uid|name|fee|start|end|stop;stop...|tag=r,g,b;...|stamp       a stop: place^kind^habitat's place
--   TOUR|DEL|uid
--   TOUR|ASK    a guest whose session starts      TOUR|ALL|n|uid|name|fee|start|end|stops|colours|uid|...   the host's answer
-- Stops are named by where they stand, tours by a uid the host's game or a guest's gives: "h<n>", "g<tag>-<n>". A guest first asks
-- for the host's list (uid and contents) and pairs its own tours with it by what they hold: the zoo file it loaded may be a
-- moment older than the host's zoo, so counting on both sides would not do. Until then it neither sends nor applies anything.
-- The host has the last word: once it applied a guest's change it sends the result to everybody, with that change's stamp. A guest
-- that waits for the answer to its latest change ignores what comes before it, so an older state never undoes a newer edit.
-- WRITTEN WITHOUT THE GAME (22/12/2026): tests in tours_test.py, still to be run on two PCs.
if MPZ.TourSync and MPZ.TourSync.Uninstall then pcall(MPZ.TourSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local V = W.tours
local Vector3 = require("Vector3")
local M = { tId = {}, tUid = {}, tLast = {}, tWait = {}, tAwait = {}, tDying = {}, nSent = 0, nRecv = 0, nStamp = 0, bReady = not MPZ.sCoopPeer }
MPZ.TourSync = M
MPZ.nTourGen = (MPZ.nTourGen or 0) + 1
local nGen = MPZ.nTourGen
local bApply = false
local function L(s) MPZ.log("TOUR " .. tostring(s)) end
local function clean(s)
  s = tostring(s or ""):gsub("[|~;%^%c]", "/")
  local n = 80
  if #s > n then while n > 0 and (s:byte(n + 1) & 0xC0) == 0x80 do n = n - 1 end s = s:sub(1, n) end   -- never in the middle of a letter
  return s
end
local function pos(e)
  local ok, p = pcall(function() return W.transform:CalculateWorldPosition(e) end)
  return ok and p and string.format("%.2f,%.2f,%.2f", p:GetX(), p:GetY(), p:GetZ()) or nil
end
-- a tour this player deletes goes through here as well: known at once, while the game still lists it
local fnDestroy = api.entity.DestroyEntity
local function destroySeen(e, ...)
  if e ~= nil and MPZ.nTourGen == nGen and M.tUid[e] then M.tDying[e] = true end
  return fnDestroy(e, ...)
end
rawset(api.entity, "DestroyEntity", destroySeen)
-- the tours that exist, without those being destroyed (the game still lists them for a while)
local function tours()
  local t, r, tSeen = V:GetAllTours(), {}, {}
  for _, e in pairs(type(t) == "table" and t or {}) do tSeen[e] = true if not M.tDying[e] then r[#r + 1] = e end end
  for e in pairs(M.tDying) do if not tSeen[e] then M.tDying[e] = nil end end
  return r
end
-- a function of the game called on a tour that is gone crashes it: every use starts here
local function alive(e) if e == nil then return false end for _, x in ipairs(tours()) do if x == e then return true end end return false end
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
local function forget(sUid) local e = M.tId[sUid] M.tId[sUid] = nil M.tLast[sUid] = nil M.tWait[sUid] = nil M.tAwait[sUid] = nil if e then M.tUid[e] = nil end end
local function register(sUid, e) M.tId[sUid] = e M.tUid[e] = sUid end
local function send(s) M.nSent = M.nSent + 1 L("send " .. s .. " -> " .. tostring(MPZ.Coop.N.send(s))) end
local function tag()   -- so that two guests never make the same uid
  local h, s = 0, tostring(MPZ.Lobby and MPZ.Lobby.Name and MPZ.Lobby.Name() or "") .. tostring(api.time.GetTotalTimeUnscaled())
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 1679616 end
  return string.format("%x", h)
end
local sTag = MPZ.sCoopPeer and tag() or "h"
local sPrefix, nNew = MPZ.sCoopPeer and ("g" .. sTag .. "-") or "h", 0
local tStart = {}   -- a guest: the tours of the zoo it loaded
for _, e in ipairs(tours()) do
  if MPZ.sCoopPeer then tStart[e] = true else nNew = nNew + 1 register(sPrefix .. nNew, e) M.tLast[sPrefix .. nNew] = read(e) end
end
local function sendTour(sUid, s, sStamp)
  M.tLast[sUid] = s
  if MPZ.sCoopPeer then M.nStamp = M.nStamp + 1 sStamp = sTag .. M.nStamp M.tAwait[sUid] = { s = sStamp, t = api.time.GetTotalTimeUnscaled() } end
  send("TOUR|SET|" .. sUid .. "|" .. s .. "|" .. (sStamp or ""))
end
-- the player may have that tour open: its screen reads the tour at every frame and only watches its stops. It is closed first.
local function closeScreens(e)
  for _ = 1, 120 do
    local ok, bOpen = pcall(function()
      local E = require("Editors.Shared.BaseEditMode")
      local m = W.ModeHelperComponent:GetCurrentMode(E.GetModeHelperEntity())
      if type(m) ~= "table" or (m.nTourEntityID ~= e and m.nTourEntity ~= e) then return false end
      E.SetNewMode("Select")
      return true
    end)
    if not ok or not bOpen then return end
    coroutine.yield()
    if MPZ.nTourGen ~= nGen then return end
  end
end
local function destroy(e)
  closeScreens(e)
  if MPZ.nTourGen == nGen and alive(e) then M.tDying[e] = true fnDestroy(e) end
end
-- makes the tour what the message says; false when a stop is not there yet (it may still be on its way)
local function apply(sUid, a)
  local sName, nFee, sPick, sDrop, sStops, sCol = clean(a[4]), tonumber(a[5]), a[6], a[7], a[8] or "", a[9] or ""
  if not nFee or nFee ~= nFee or nFee < 0 or nFee > 1e6 then nFee = 0 end
  local bAll, tStops = true, {}
  local function find(s) if s == "-" or s == nil then return nil end local e = stopAt(s) if not e then bAll = false end return e end
  local ePick, eDrop = find(sPick), find(sDrop)
  for s in sStops:gmatch("[^;]+") do
    if #tStops >= 100 then break end
    local sPos, sKind, sHab = s:match("^([^%^]*)%^([^%^]*)%^(.*)$")
    local e = sPos and find(sPos)
    if e then tStops[#tStops + 1] = { e = e, nKind = tonumber(sKind), eHab = sHab ~= "-" and MPZ.SetSync and MPZ.SetSync.Find and MPZ.SetSync.Find(sHab) or nil } end
  end
  if not bAll then return false end
  local e = M.tId[sUid]
  if not e then
    local tok = api.entity.CreateRequestCompletionToken()
    e = api.entity.InstantiatePrefab("VIPTour_Tour", nil, tok)
    local n = 0
    while not api.entity.HaveRequestsCompleted(tok) do
      n = n + 1
      coroutine.yield()
      if MPZ.nTourGen ~= nGen then return true end   -- the zoo was replaced meanwhile
      if n > 900 then error("the game did not create the tour") end
    end
    if not e then error("the game did not create the tour") end
    register(sUid, e)
  end
  api.ui2.SetEntityName(e, sName)
  if V:GetTourFee(e) ~= nFee then V:SetTourFee(e, nFee) end
  -- a stop has one role in one tour: it leaves the others first
  local tWant, tPlan, tNow = {}, {}, V:GetStops(e) or {}
  if ePick then tWant[ePick] = true end
  if eDrop then tWant[eDrop] = true end
  for i, x in ipairs(tStops) do tWant[x.e] = true tPlan[i] = x.e end
  for _, o in ipairs(tours()) do
    if o ~= e then
      if tWant[V:GetPickupPoint(o) or false] then V:SetPickupPoint(o, nil) end
      if tWant[V:GetDropoffPoint(o) or false] then V:SetDropoffPoint(o, nil) end
      for k = #(V:GetStops(o) or {}), 1, -1 do if tWant[V:GetStops(o)[k]] then V:RemoveStop(o, k) end end
    end
  end
  if V:GetPickupPoint(e) ~= nil and V:GetPickupPoint(e) ~= ePick then V:SetPickupPoint(e, nil) end
  if V:GetDropoffPoint(e) ~= nil and V:GetDropoffPoint(e) ~= eDrop then V:SetDropoffPoint(e, nil) end
  local bSame = #tNow == #tPlan
  for i, x in ipairs(tPlan) do if tNow[i] ~= x then bSame = false end end
  if not bSame then V:SetStops(e, tPlan) end
  if ePick and V:GetPickupPoint(e) ~= ePick then V:SetPickupPoint(e, ePick) end
  if eDrop and V:GetDropoffPoint(e) ~= eDrop then V:SetDropoffPoint(e, eDrop) end
  for _, s in ipairs(tStops) do
    if s.nKind and V:GetActivityType(s.e) ~= s.nKind then V:SetActivityType(s.e, s.nKind) end
    if s.eHab and V:GetActivity(s.e) ~= s.eHab then V:SetActivity(s.e, s.eHab) end
  end
  local sNow = read(e):match("[^|]*$")
  if sCol ~= sNow then
    for sTag, x, y, z in sCol:gmatch("([^=;]+)=([^,;]+),([^,;]+),([^,;]+)") do
      -- the game rounds colours: a difference nobody can see is left alone, or the colour would drift with every message
      local x0, y0, z0 = (";" .. sNow):match(";" .. sTag:gsub("%p", "%%%0") .. "=([^,;]+),([^,;]+),([^,;]+)")
      local function far(p, q) return math.abs((tonumber(p) or 9) - (tonumber(q) or 9)) > 0.02 end
      if not x0 or far(x, x0) or far(y, y0) or far(z, z0) then
        V:SetTourFlexiColour(e, tonumber(sTag) or sTag, Vector3:new(tonumber(x), tonumber(y), tonumber(z)))
      end
    end
  end
  return true
end
-- one message is applied at a time, always by the session's pump (coop.lua); bApply keeps Look out meanwhile
local function applySafe(sUid, a)
  bApply = true
  local ok, r = pcall(apply, sUid, a)
  bApply = false
  if not ok then L("apply error " .. tostring(r)) return nil, tostring(r) end
  if MPZ.nTourGen == nGen and r and M.tId[sUid] then M.tLast[sUid] = read(M.tId[sUid]) end
  return r
end
local function remove(sUid)
  local e = M.tId[sUid]
  if e then M.tDead[sUid] = true end
  forget(sUid)
  if e and alive(e) then bApply = true pcall(destroy, e) bApply = false end
  return e ~= nil
end
M.tDead = {}
-- a guest: the host's tours, with their uids. Its own are paired with them by contents, then by start, then by name.
local function takeAll(a)
  local tHost, tFree, tPair = {}, {}, {}
  for i = 0, (tonumber(a[3]) or 0) - 1 do
    local b = { "TOUR", "SET" }
    for k = 1, 7 do b[k + 2] = a[3 + i * 7 + k] end
    if not b[9] or i >= 200 then break end
    tHost[#tHost + 1] = b
  end
  for _, e in ipairs(tours()) do if tStart[e] then tFree[e] = read(e) end end
  local function part(s, n) local k = 0 for x in (s .. "|"):gmatch("(.-)|") do k = k + 1 if k == n then return x end end end
  for _, f in ipairs({ function(b, s) return table.concat(b, "|", 4, 9) == s end, function(b, s) return b[6] ~= "-" and b[6] == part(s, 3) end, function(b, s) return b[4] == part(s, 1) end }) do
    for _, b in ipairs(tHost) do if not tPair[b] then for e, s in pairs(tFree) do if f(b, s) then tPair[b] = e tFree[e] = nil break end end end end
  end
  for b, e in pairs(tPair) do register(tostring(b[3]), e) end
  for e in pairs(tFree) do bApply = true pcall(destroy, e) bApply = false if MPZ.nTourGen ~= nGen then return end end   -- the host has it no more
  for _, b in ipairs(tHost) do
    if tostring(b[3]):match("^[hg][%w%-]+$") and applySafe(b[3], b) == false then M.tWait[b[3]] = { a = b, n = 0, k = MPZ.Coop.From and MPZ.Coop.From() } end
    if MPZ.nTourGen ~= nGen then return end
  end
  M.bReady = true
  L("paired with the host's " .. #tHost .. " tours")
end
MPZ.Coop.H.TOUR = function(a)
  M.nRecv = M.nRecv + 1
  local c, sUid, bHost = a[2], tostring(a[3]), not MPZ.sCoopPeer
  if c == "ASK" and bHost then
    M.Look()
    local r = {}
    for u, e in pairs(M.tId) do if alive(e) then r[#r + 1] = u .. "|" .. read(e) end end
    return "TOUR|ALL|" .. #r .. (#r > 0 and "|" or "") .. table.concat(r, "|")
  elseif c == "ALL" and not bHost then
    if not M.bReady then takeAll(a) end
    return "OK|TOUR|ALL"
  end
  if not sUid:match("^[hg][%w%-]+$") or #sUid > 24 then return "REFUSED|TOUR|uid" end
  if not M.bReady then return "OK|TOUR|before the host's list" end
  if c == "DEL" then
    if remove(sUid) and bHost then send("TOUR|DEL|" .. sUid) end
    return "OK|TOUR|DEL|" .. sUid
  elseif c == "SET" and #a >= 9 then
    if M.tDead[sUid] or (M.tId[sUid] and not alive(M.tId[sUid])) then   -- deleted here: nobody brings it back
      M.Look()
      if bHost then send("TOUR|DEL|" .. sUid) end
      return "OK|TOUR|deleted|" .. sUid
    end
    local sStamp, w = a[10] or "", M.tAwait[sUid]
    if w and w.s ~= sStamp and api.time.GetTotalTimeUnscaled() - w.t < 25 then return "OK|TOUR|older|" .. sUid end
    M.tAwait[sUid] = nil
    if M.tId[sUid] and read(M.tId[sUid]) ~= M.tLast[sUid] then   -- this player just changed it as well: that goes first
      sendTour(sUid, read(M.tId[sUid]), sStamp)
      return "OK|TOUR|changed here|" .. sUid
    end
    local r, err = applySafe(sUid, a)
    if MPZ.nTourGen ~= nGen then return "OK|TOUR|over" end
    if r == nil then return "ERROR|TOUR|" .. err end
    if not r then
      local n = M.tWait[sUid] and M.tWait[sUid].n or 0
      M.tWait[sUid] = { a = a, n = n, k = MPZ.Coop.From and MPZ.Coop.From() }
      return "OK|TOUR|waiting for its stops|" .. sUid
    end
    M.tWait[sUid] = nil
    if bHost and M.tId[sUid] then sendTour(sUid, M.tLast[sUid], sStamp) end   -- the host's word, to everybody
    return "OK|TOUR|SET|" .. sUid
  end
  return "REFUSED|TOUR|" .. tostring(c)
end
-- what this player changed since the last look
M.Look = function()
  if bApply or not M.bReady then return end
  local tHere = {}
  for _, e in ipairs(tours()) do
    tHere[e] = true
    local sUid = M.tUid[e]
    if not sUid then nNew = nNew + 1 sUid = sPrefix .. nNew register(sUid, e) end
    local s = read(e)
    if s ~= M.tLast[sUid] and not M.tWait[sUid] then sendTour(sUid, s) end
  end
  local tGone = {}
  for sUid, e in pairs(M.tId) do if not tHere[e] then tGone[#tGone + 1] = sUid end end
  for _, sUid in ipairs(tGone) do M.tDead[sUid] = true forget(sUid) send("TOUR|DEL|" .. sUid) end
end
-- a tour that came before its stops: handed to the pump again every second, for 20 s
M.Retry = function()
  if bApply then return end
  for sUid, w in pairs(M.tWait) do
    w.n = w.n + 1
    if w.n > 20 then
      M.tWait[sUid] = nil L("given up: a stop of tour " .. sUid .. " never came")
      if not MPZ.sCoopPeer then if M.tId[sUid] and alive(M.tId[sUid]) then sendTour(sUid, read(M.tId[sUid]), w.a[10]) else send("TOUR|DEL|" .. sUid) end end
    elseif MPZ.Coop.tInject then MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = w.k or 1, s = table.concat(w.a, "|") } end
    return   -- one at a time: the table changed
  end
end
M.List = function() local r = {} for _, e in pairs(tours()) do r[#r + 1] = read(e) end table.sort(r) return #r .. " " .. table.concat(r, " // ") end
M.Uninstall = function()
  if api.entity.DestroyEntity == destroySeen then rawset(api.entity, "DestroyEntity", fnDestroy) end
  MPZ.nTourGen = MPZ.nTourGen + 1 MPZ.Coop.H.TOUR = nil end
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local tNext, tAsk = 0, 0
  while MPZ.nTourGen == nGen do
    local t = api.time.GetTotalTimeUnscaled()
    if t >= tNext and not MPZ.bFrozen then
      tNext = t + 1
      if not M.bReady and t >= tAsk then tAsk = t + 3 MPZ.Coop.N.send("TOUR|ASK") end
      local ok, err = pcall(function() M.Look() M.Retry() end)
      if not ok and M.sErr ~= err then M.sErr = err L("look error " .. tostring(err)) end
    end
    if api.task.YieldFrame() then return end
  end
end)
return "toursync ready, " .. #tours() .. " tours"
