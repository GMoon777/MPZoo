-- Watches that the two zoos stay the same, and asks for a full synchronisation (link.lua) when they do not.
-- Every 5 s each game works out a short summary of what must be identical: the placed parts (count and a sum of their
-- names), the animals (their GUIDs), the staff (key and job), the work zones (names). The host sends its own every 10 s as
--   DRIFT|parts|animals|staff|zones
-- and the guest compares. A difference seen once means nothing (an action may be on its way, and the two summaries are
-- not taken at the same instant); the same difference three times in a row (30 s) with neither side changing meanwhile
-- is a real one (while players build, the summaries keep changing and nothing is concluded): the guest then asks the host for its zoo again (RESYNC|ASK), at most once every
-- 2 minutes and 4 times per half hour (a difference that comes back each time is a bug to report, not to loop on).
-- Animals: only the host's game decides births and deaths. The guest's game has mating and death switched off, and
-- when the animal lists differ it asks for the host's list (DRIFTQ -> DRIFTA|guid,guid...): animals the host no longer
-- has (death, escape ended...) are removed here at once; an animal the guest does not have (birth, purchase) cannot be
-- made with the same identity, so it comes with the host's zoo (full synchronisation, no limit per half hour for these).
if MPZ.Drift and MPZ.Drift.Uninstall then pcall(MPZ.Drift.Uninstall) end
local W = api.world.GetWorldAPIs()
local P, A = W.placement, W.animals
local M = { nSent = 0, nRecv = 0, nDiff = 0, nAsked = 0, tMine = nil, tBad = { parts = 0, animals = 0, staff = 0, zones = 0 }, tAsk = {}, sLast = "", tSeenHost = {}, tSeenMine = {} }
if MPZ.Drift then M.tAsk = MPZ.Drift.tAsk or {} M.nAsked = MPZ.Drift.nAsked or 0 end   -- the limit outlives a session restart
MPZ.Drift = M
MPZ.nDriftGen = (MPZ.nDriftGen or 0) + 1
local nGen = MPZ.nDriftGen
M.bAuto = MPZ.bDriftAuto ~= false
M.nMaxPart = 30000
local function L(s) MPZ.log("DRIFT " .. tostring(s)) end
local function hash(s) local h = 0 for i = 1, #s do h = (h * 31 + s:byte(i)) % 1000000007 end return h end
-- parts: spread over several frames, 4000 ids per frame, up to 8000 ids past the last part found. The names are summed
-- without their rank: the ids, and so the order, are not the same in the two games.
local function partsNoOrder(Y)
  local n, sum, id, last = 0, 0, 1, 0
  while id <= M.nMaxPart and id <= last + 8000 do
    for _ = 1, MPZ.nDriftStep or 4000 do
      local x = P:GetPartResourceName(id)
      if x then n = n + 1 last = id sum = (sum + hash(x)) % 1000000007 end
      id = id + 1
    end
    if Y() then return nil end
  end
  return n .. "/" .. sum
end
local function animals()
  local r = {}
  for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do r[#r + 1] = tostring(A:EntityIDToAnimalGUID(id)) end
  table.sort(r)
  return #r .. "/" .. hash(table.concat(r, ","))
end
local function staff()
  if not (MPZ.StaffSync and MPZ.StaffSync.Roster) then return "-" end
  local r = {}
  for s in MPZ.StaffSync.Roster():gmatch("[^;]+") do r[#r + 1] = (s:match("^([^:]*:[^:]*)") or s) end
  table.sort(r)
  return #r .. "/" .. hash(table.concat(r, ";"))
end
local function compute(Y)
  local t = {}
  t.parts = partsNoOrder(Y)
  if not t.parts then return nil end
  local ok, a = pcall(animals) t.animals = ok and a or "?"
  local ok2, s = pcall(staff) t.staff = ok2 and s or "?"
  t.zones = "-"
  if MPZ.ZoneSync and MPZ.ZoneSync.Summary then local ok3, z = pcall(MPZ.ZoneSync.Summary) t.zones = ok3 and z or "?" end
  t.nTime = api.time.GetTotalTimeUnscaled()
  return t
end
M.Read = function() local t = M.tMine if not t then return "nothing yet" end return t.parts .. "|" .. t.animals .. "|" .. t.staff .. "|" .. t.zones end
M.State = function()
  return string.format("drift sent=%d recv=%d diff=%d asked=%d auto=%s bad=%d/%d/%d/%d last=%s mine=%s", M.nSent, M.nRecv, M.nDiff, M.nAsked, tostring(M.bAuto),
    M.tBad.parts, M.tBad.animals, M.tBad.staff, M.tBad.zones, M.sLast, M.Read())
end
local function ask(sWhy)
  local now = api.time.GetTotalTimeUnscaled()
  local t = {}
  for _, x in ipairs(M.tAsk) do if now - x < 1800 then t[#t + 1] = x end end
  M.tAsk = t
  if #t > 0 and now - t[#t] < (sWhy:find("^animals") and 45 or 120) then return end
  if #t >= 4 and not sWhy:find("^animals") then if not M.bGaveUp then M.bGaveUp = true L("NOT ASKED: 4 synchronisations in half an hour already, the difference keeps coming back: " .. sWhy) end return end
  M.bGaveUp = false
  t[#t + 1] = now
  M.nAsked = M.nAsked + 1
  L("the zoos differ (" .. sWhy .. "), asking the host for its zoo")
  -- (not while this guest's animals from the hub wait to be shared: the host's zoo would erase them)
  local K = MPZ.Link
  if K and K.sRole == "guest" and not K.tArrivalWait and not K.bHandoffPending and not K.sHandoff and not K.tShareAt then K.Resync() end
end
MPZ.Coop.H.DRIFT = function(a)
  M.nRecv = M.nRecv + 1
  local mine = M.tMine
  if not mine then return "OK|DRIFT" end
  local tHost, tWhy = { parts = a[2], animals = a[3], staff = a[4], zones = a[5] or "-" }, {}
  for _, k in ipairs({ "parts", "animals", "staff", "zones" }) do
    local bStill = tHost[k] == M.tSeenHost[k] and mine[k] == M.tSeenMine[k]   -- neither side changed since the last comparison
    M.tSeenHost[k], M.tSeenMine[k] = tHost[k], mine[k]
    if tHost[k] ~= mine[k] and tHost[k] ~= "?" and mine[k] ~= "?" and tHost[k] ~= "-" and mine[k] ~= "-" then
      M.tBad[k] = bStill and (M.tBad[k] + 1) or 1
      M.nDiff = M.nDiff + 1
      if k == "animals" and M.tBad[k] == 2 then MPZ.Coop.N.send("DRIFTQ") end
      if M.tBad[k] >= 3 then tWhy[#tWhy + 1] = k .. " host " .. tostring(tHost[k]) .. " here " .. tostring(mine[k]) end
    else M.tBad[k] = 0 end
  end
  if #tWhy > 0 then
    M.sLast = table.concat(tWhy, ", ")
    if M.bAuto then ask(M.sLast) end
  end
  return "OK|DRIFT"
end
local function guids()
  local t = {}
  for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do t[tostring(A:EntityIDToAnimalGUID(id))] = id end
  return t
end
MPZ.Coop.H.DRIFTQ = function()
  local r = {}
  for g in pairs(guids()) do r[#r + 1] = g end
  return "DRIFTA|" .. table.concat(r, ",")
end
-- this player's new animals (hub) are not in the host's zoo yet: neither removed here, nor a reason to ask for the host's zoo
local function sharing() local K = MPZ.Link return K and K.sRole == "guest" and (K.tArrivalWait or K.bHandoffPending or K.sHandoff or K.tShareAt) and true or false end
MPZ.Coop.H.DRIFTA = function(a)
  if sharing() then return "OK|DRIFTA" end
  local tHost, nHost = {}, 0
  for g in (a[2] or ""):gmatch("[^,]+") do tHost[g] = true nHost = nHost + 1 end
  local mine, tExtra, nMissing = guids(), {}, 0
  for g, id in pairs(mine) do if not tHost[g] then tExtra[#tExtra + 1] = { g, id } end end
  for g in pairs(tHost) do if not mine[g] then nMissing = nMissing + 1 end end
  L("animal lists: host " .. nHost .. ", only here " .. #tExtra .. ", missing here " .. nMissing)
  if nMissing == 0 and #tExtra > 0 then
    local fRemove = (MPZ.AnimalSync and MPZ.AnimalSync.tPrev and MPZ.AnimalSync.tPrev["animals:RemoveAnimal"]) or A.RemoveAnimal
    for _, x in ipairs(tExtra) do
      local ok, err = pcall(fRemove, A, x[2])
      L("animal " .. x[1] .. " is no longer in the host's zoo, removed here -> " .. tostring(ok) .. " " .. tostring(err or ""))
      M.nRemoved = (M.nRemoved or 0) + 1
    end
    M.tBad.animals = 0
    M.tMine = nil   -- worked out again before the next comparison
  elseif nMissing > 0 and M.bAuto then
    M.sLast = "animals: " .. nMissing .. " of the host's missing here"
    ask(M.sLast)
  end
  return "OK|DRIFTA"
end
M.Uninstall = function()
  MPZ.nDriftGen = MPZ.nDriftGen + 1
  MPZ.Coop.H.DRIFT, MPZ.Coop.H.DRIFTQ, MPZ.Coop.H.DRIFTA = nil, nil, nil
end
-- An animal gets out here because it did in the host's zoo (anim.lua, fencesync.lua). With escapes off the game puts an animal that is
-- outside straight back at the gate, and forgets that a caught one had got out (seen on 22/12/2026): they are off only while no animal of
-- the host's is out. Before the host's first word, the zoo just loaded (the host's own) tells.
M.Escapes = function()
  local bOn = (M.nHostOut or 0) > 0
  if not M.nHostOut then
    for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if A:IsAlive(id) and A:IsEscaped(id) then bOn = true end end
  end
  A:SetEnableEscapes(bOn)
  M.bEscapes = bOn
end
M.HostOut = function(n)
  if not MPZ.sCoopPeer then return end
  local bSame = M.nHostOut ~= nil and (M.nHostOut > 0) == (n > 0)
  M.nHostOut = n
  if bSame then return end
  L("the host has " .. n .. " animal(s) out")
  M.Escapes()
end
-- the guest's game never decides a birth or a death by itself (the zoo it loaded carries the host's own settings)
M.GuestRules = function()
  if not MPZ.sCoopPeer then return end
  A:SetDisableMating(true) W.exhibits:SetDisableMating(true) A:SetDisableDeath(true) A:SetDisableAgeDeath(true)
  M.Escapes()
  A:SetDisableInfection(true) A:SetDisableInjury(true)   -- the host's diseases come by healthsync.lua
end
if MPZ.sCoopPeer then
  local ok, err = pcall(M.GuestRules)
  L("guest: mating and death left to the host -> " .. tostring(ok) .. " " .. tostring(err or ""))
end
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  -- the work is spread over several frames: it ends at once when the session stops, because the zoo it reads is then being
  -- replaced (reading on crashed the game, 21/12/2026)
  local Y = function() return api.task.YieldFrame() or MPZ.nDriftGen ~= nGen end
  local tNext, tSend = api.time.GetTotalTimeUnscaled() + 5, 0
  while MPZ.nDriftGen == nGen do
    local t = api.time.GetTotalTimeUnscaled()
    if t >= tNext and not MPZ.bFrozen then
      local ok, r = pcall(compute, Y)
      if MPZ.nDriftGen ~= nGen then return end
      if ok and r then M.tMine = r elseif not ok then M.sErr = tostring(r) end
      tNext = api.time.GetTotalTimeUnscaled() + 5
      if not MPZ.sCoopPeer and M.tMine and t >= tSend and not (MPZ.Link and MPZ.Link.bHostSyncing) then
        tSend = t + 10
        MPZ.Coop.N.send("DRIFT|" .. M.Read())
        M.nSent = M.nSent + 1
      end
    end
    if Y() then return end
  end
end)
return "driftsync ready"
