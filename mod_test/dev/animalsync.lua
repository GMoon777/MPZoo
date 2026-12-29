-- Player actions on one animal, done in the zoo (not in the hub), replicated as they are made:
--   ANIMAL|api|fn|animal guid|args
-- An animal is named by its GUID, which is the same in both games (already used by anim.lua), never by its entity id.
-- Sent: send to the trade centre, quick sale, release to the wild, rehome, quarantine, move inside its habitat.
-- Seen but not sent (the destination is an entity id of this game only): transport to another habitat / exhibit, boxing.
-- Not covered: everything done in the hub (market, storage), which goes through api.planetHub and, in franchise mode, a server.
-- WRITTEN WITH THE GAME CLOSED (20/12/2026): nothing here has run yet.
if MPZ.AnimalSync and MPZ.AnimalSync.Uninstall then pcall(MPZ.AnimalSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local A = W.animals
-- (an animal made here in place of the host's goes by the host's GUID, driftsync.lua)
local function guidOf(id) local g = A:EntityIDToAnimalGUID(id) return g ~= nil and MPZ.tTwin and MPZ.tTwin[tostring(g)] or g end
local Vector3 = require("Vector3")
local M = { tPrev = {}, nSent = 0, nRecv = 0, nNotSent = 0 }
MPZ.AnimalSync = M
local tApi = { animals = A, exhibits = W.exhibits }
local bApply = false
local function L(s) MPZ.log("ANIMAL " .. tostring(s)) end
local function enc(v)
  local ty = type(v)
  if ty == "number" then return "n" .. string.format("%.9g", v) end
  if ty == "boolean" then return v and "b1" or "b0" end
  if ty == "string" then return "s" .. v:gsub("[|~]", "/") end
  if ty == "nil" then return "z" end
  local ok, s = pcall(function() return string.format("v%.4f,%.4f,%.4f", v:GetX(), v:GetY(), v:GetZ()) end)
  return ok and s or nil
end
local function dec(s)
  local c, r = s:sub(1, 1), s:sub(2)
  if c == "n" then return tonumber(r) end
  if c == "b" then return r == "1" end
  if c == "s" then return r end
  if c == "v" then local x, y, z = r:match("([^,]+),([^,]+),([^,]+)") return Vector3:new(tonumber(x), tonumber(y), tonumber(z)) end
  if c == "k" then return MPZ.SetSync and MPZ.SetSync.Find and MPZ.SetSync.Find(r) end   -- a habitat or a facility, by the key every game gives it
  return nil
end
-- first argument: "e" = animal entity id (sent as its GUID), "g" = already a GUID / UID; "et": an animal, then the habitat or
-- facility it goes to (sent as its key: its entity id differs between games for one built during the game)
local tCalls = {
  animals = { AttemptToSendToTradeCentre = "e", InstantlySellAnimal = "e", ReleaseAnimalIntoWild = "e", RehomeAnimal = "e",
    RequestTransportToQuarantine = "e", AttemptRequestToTransportAnimalToPosition = "e", AttemptRequestToTransportAnimalToTarget = "et",
    BoxAnimal = "e", UnboxAnimal = "e", RequestTransportToAssignedHabitat = "e",
    EmergencyCaptureAnimal = "e",   -- (the button of an animal that got out)
    -- a memorial: the game is told which dead animal the next one placed is for, then the memorial is placed as any other part
    -- ("m": the dead animal's id, "c": nothing). WRITTEN WITHOUT THE GAME (22/12/2026).
    SetAnimalGUIDForNextMemorial = "m", ClearNextMemorialAnimal = "c" },
  exhibits = { SetAnimalIDForNextMemorial = "m", AttemptToSendToTradeCentre = "g", ReleaseAnimalIntoWild = "g", SellAnimalFromExhibit = "x", SellAnimalFromTradeCentre = "g" },   -- "x": the entity of an exhibit animal
}
local tWatch = { animals = { "RemoveAnimal" }, exhibits = {} }
local function wrap(sApi, sFn, fnAfter, bBefore)
  local o = tApi[sApi]
  local prev = o and o[sFn]
  if type(prev) ~= "function" then L("no function " .. sApi .. ":" .. sFn) return end
  M.tPrev[sApi .. ":" .. sFn] = prev
  rawset(o, sFn, function(self, ...)
    -- the message is built before the call: a sold or released animal has no GUID left afterwards
    local sMsg
    if not bApply then
      local ok, r = pcall(fnAfter, select("#", ...), ...)
      if ok then sMsg = r else L("record error " .. sFn .. " " .. tostring(r)) end
    end
    local tR = table.pack(prev(self, ...))
    -- (which animals are being carried to a habitat: the zoo is not shared before they are in it, see link.lua. One sold or sent away is not waited for)
    if not bApply and sApi == "animals" and MPZ.Link and MPZ.Link.Took and (tCalls.animals[sFn] == "et" or sFn == "InstantlySellAnimal" or sFn == "ReleaseAnimalIntoWild" or sFn == "RehomeAnimal" or sFn == "AttemptToSendToTradeCentre" or sFn == "RequestTransportToQuarantine") then
      local g = sMsg and sMsg:match("^ANIMAL|[^|]*|[^|]*|([^|]*)")
      if g and not (MPZ.IsTwin and MPZ.IsTwin(g)) then pcall(MPZ.Link.Took, g, tCalls.animals[sFn] == "et" and tR[1] ~= false) end
    end
    if sMsg then
      M.nSent = M.nSent + 1
      L("send " .. sMsg .. " -> " .. tostring(MPZ.Coop.N.send(sMsg)) .. " result=" .. tostring(tR[1]))
    end
    return table.unpack(tR, 1, tR.n)
  end)
end
for sApi, t in pairs(tCalls) do
  for sFn, sKind in pairs(t) do
    wrap(sApi, sFn, function(n, x, ...)
      local g = x
      if sKind == "e" or sKind == "et" then g = guidOf(x) end
      if sKind == "x" then g = W.exhibits:ExhibitAnimalEntityIDToUID(x) end
      -- (an exhibit animal goes by the name the host knows it by, exhibit.lua)
      if sApi == "exhibits" and MPZ.Exhibit and g ~= nil then
        if tostring(g) ~= "" then g = MPZ.Exhibit.Name(g) end
        if sFn == "AttemptToSendToTradeCentre" then MPZ.Exhibit.Store(g) end
      end
      if sKind == "c" then g = "-" end
      if g ~= nil and tostring(g) == "" then g = nil end   -- (no animal at all)
      if g == nil then M.nNotSent = M.nNotSent + 1 L("NOT SENT " .. sFn .. ": no guid for " .. tostring(x)) return nil end
      local a = {}
      for i = 1, n - 1 do
        local v = select(i, ...)
        local s
        if sKind == "et" and i == 1 then   -- the destination
          local sKey = MPZ.SetSync and MPZ.SetSync.Key and MPZ.SetSync.Key(v)
          if not sKey then M.nNotSent = M.nNotSent + 1 L("NOT SENT " .. sFn .. ": destination " .. tostring(v) .. " has no key") return nil end
          s = "k" .. sKey
          local okN, sName = pcall(function() return api.ui2.GetEntityName(v) end)
          local sHost = MPZ.SetSync.tHostName and MPZ.SetSync.tHostName[sKey]
          L(tostring(g):sub(1, 8) .. " is sent to " .. tostring(okN and sName) .. " (" .. sKey .. ")" .. (sHost and sHost ~= sName and ", which the host calls " .. sHost or ""))
          -- (which habitats the game's tool offered: animals sent to another habitat than the one they were meant for, 28/12/2026, left no trace of why)
          pcall(function()
            local m, r = W.ModeHelperComponent:GetCurrentMode(require("Editors.Shared.BaseEditMode").GetModeHelperEntity()), {}
            if type(m) ~= "table" or type(m.tValidDestinations) ~= "table" then return end
            for e in pairs(m.tValidDestinations) do r[#r + 1] = tostring(api.ui2.GetEntityName(e)) end
            table.sort(r)
            local s = #r .. " offered: " .. table.concat(r, ", ")
            if s ~= M.sOffered then M.sOffered = s L(s) end
          end)
          -- (the game's tool takes the first wall on the line of sight, and the ground under the cursor only where there is no wall: a habitat clicked
          -- across another one's wall would be the other one. Seen in its code only; the log tells whether that is what happens, 28/12/2026)
          pcall(function()
            local m = W.ModeHelperComponent:GetCurrentMode(require("Editors.Shared.BaseEditMode").GetModeHelperEntity())
            if type(m) ~= "table" or type(m.SpatialRayCast) ~= "function" or type(m.PhysicsRayCast) ~= "function" then return end
            local t = {}
            t.RayStart, t.RayDir = require("Helpers.RaycastUtils").GetCursorRaycast(m.inputManagerAPI, m.cameraModeManager, false)
            if not t.RayStart then return end
            local w, p = m:SpatialRayCast(t), m:PhysicsRayCast(t)
            local eWall = w and W.habitatboundary:GetHabitatEntityFromBoundarySpatialEntity(w)
            local eGround = p and W.habitat:GetHabitatContainingPoint(p, true)
            local function name(e) return e and tostring(api.ui2.GetEntityName(e)) or "none" end
            local s = "clicked: wall of " .. name(eWall) .. ", ground of " .. name(eGround) .. (eWall and eGround and eWall ~= eGround and " (NOT THE SAME)" or "")
            if s ~= M.sClicked then M.sClicked = s L(s) end
          end)
        else s = enc(v) end
        if not s then M.nNotSent = M.nNotSent + 1 L("NOT SENT " .. sFn .. ": argument " .. i .. " is a " .. type((select(i, ...)))) return nil end
        a[i] = s
      end
      return "ANIMAL|" .. sApi .. "|" .. sFn .. "|" .. tostring(g) .. "|" .. table.concat(a, "~")
    end)
  end
end
for sApi, t in pairs(tWatch) do
  for _, sFn in ipairs(t) do
    wrap(sApi, sFn, function(n, ...)
      local a = {}
      for i = 1, n do a[i] = tostring((select(i, ...))) end
      M.nNotSent = M.nNotSent + 1
      L("NOT SENT " .. sApi .. ":" .. sFn .. "(" .. table.concat(a, ", ") .. ")")
      return nil
    end)
  end
end
-- Some species live in exhibits and in habitats. One that leaves an exhibit for a habitat is first made a habitat animal, in
-- storage, from its own id (AnimalMovementEditMode.HandleMixedMove); the carrying then goes on as for any other animal.
-- Runs in the coroutine of the message.
M.FromExhibit = function(sGuid)
  local X, F = W.exhibits, W.facilities
  local okD, bIs = pcall(function() return X:AnimalDataExists(sGuid) and X:IsAnimalUIDAlive(sGuid) end)
  if not okD or bIs ~= true then return nil end
  local okS, bHab, bExh = pcall(function() return A:GetSpeciesPlacementOptions(A:GetSpeciesFromGUID(sGuid)) end)
  if not okS or not bHab or not bExh then return nil end
  local nSess = MPZ.nSess
  local tok = api.entity.CreateRequestCompletionToken()
  local ok, id = pcall(F.CreateAnimalInTradeCentreFromGUID, F, sGuid, tok)
  local n, bDone = 0, api.entity.HaveRequestsCompleted(tok)
  while not bDone and n < 600 do
    n = n + 1
    if coroutine.yield() or M.bStopped or MPZ.nSess ~= nSess then return nil end
    bDone = api.entity.HaveRequestsCompleted(tok)
  end
  if not bDone then L("exhibit animal " .. tostring(sGuid) .. ": the habitat animal is not ready") return nil end
  if not ok or not id or id == 0 then L("exhibit animal " .. tostring(sGuid) .. " not made a habitat animal: " .. tostring(id)) return nil end
  return id
end
MPZ.Coop.H.ANIMAL = function(a)
  M.nRecv = M.nRecv + 1
  local sApi, sFn, sGuid = a[2], a[3], a[4]
  local sKind = tCalls[sApi] and tCalls[sApi][sFn]
  local prev = M.tPrev[tostring(sApi) .. ":" .. tostring(sFn)]
  if not sKind or not prev then return "REFUSED|ANIMAL|" .. tostring(sFn) .. "|not allowed" end
  local x, bMixed = sGuid, false
  -- (the destination first: an exhibit animal is not turned into a habitat animal for a habitat that is not here)
  local function target() return dec((tostring(a[5] or "") .. "~"):match("^(.-)~")) end
  if sKind == "et" and target() == nil then return "REFUSED|ANIMAL|" .. sFn .. "|no destination" end
  if sKind == "e" or sKind == "et" then
    x = nil
    -- the GUID travels as text; find the animal whose GUID reads the same
    for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do
      if tostring(guidOf(id)) == sGuid then x = id break end
    end
    -- An animal a guest brought from the hub is another one here, under a GUID of its own (NEWA, driftsync.lua). The guest's hub gave it out a second
    -- time after a load, for another habitat: its old GUID was unknown here, and the animal stayed where it had been put first (27/12/2026).
    local sHere = not x and not MPZ.sCoopPeer and MPZ.Link and MPZ.Link.tGot and MPZ.Link.tGot[sGuid]
    if sHere then
      for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do
        if tostring(guidOf(id)) == sHere then x = id break end
      end
      if x then L(sGuid:sub(1, 8) .. " of a guest is " .. sHere:sub(1, 8) .. " here") sGuid, a[4] = sHere, sHere end   -- (a[4]: what the other guests are told)
    end
    if not x and sKind == "et" then
      x = M.FromExhibit(sGuid) bMixed = x ~= nil
      if x and target() == nil then return "REFUSED|ANIMAL|" .. sFn .. "|the destination is gone" end
    end
    if not x then return "REFUSED|ANIMAL|" .. sFn .. "|unknown animal " .. tostring(sGuid) end
  end
  local E = sApi == "exhibits" and MPZ.Exhibit
  if E and sFn == "AttemptToSendToTradeCentre" then E.Store(sGuid) end
  if sApi == "exhibits" and tonumber(x) then x = tonumber(x) end   -- (a number in the game)
  -- (as this game knows it: in an exhibit, in storage, or dead)
  if E then local uid = E.Here(sGuid) if uid == nil then uid = E.Stored(sGuid) end if uid == nil then uid = E.Back(sGuid) end if uid ~= nil then x = uid end end
  if sKind == "m" or sKind == "c" then
    M.nMem = (M.nMem or 0) + 1
    local nMine = M.nMem
    if sKind == "c" then
      -- the memorial itself may arrive after this: the animal is kept a few seconds, unless another one was chosen meanwhile
      MPZ.tTasks = MPZ.tTasks or {}
      local nSess = MPZ.nSess
      MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
        local nAt = api.time.GetTotalTimeUnscaled() + 5
        -- (never once the session has stopped: the zoo this would speak to is being replaced)
        while api.time.GetTotalTimeUnscaled() < nAt do if api.task.YieldFrame() or MPZ.nSess ~= nSess or M.bStopped then return end end
        if M.nMem == nMine and MPZ.AnimalSync == M and MPZ.nSess == nSess and not M.bStopped then pcall(prev, tApi[sApi]) end
      end)
      return "OK|ANIMAL|" .. sFn .. "|later"
    end
    -- an animal this game does not know must never reach the game (it can crash, even under pcall): here the animal may have
    -- been taken away instead of dying, the memorial is then placed without its name
    if sApi == "animals" then   -- the GUID travels as text: the game's own value is found in its list of dead animals
      x = nil
      local okL, tL = pcall(A.GetDeadAnimalGUIDsForUI, A, M.sMemSort, true, {})
      if okL and type(tL) == "table" then for _, g in pairs(tL) do if (MPZ.tTwin and MPZ.tTwin[tostring(g)] or tostring(g)) == sGuid then x = g break end end end
      if x == nil then return "REFUSED|ANIMAL|" .. sFn .. "|unknown dead animal " .. tostring(sGuid) end
    else
      local okD, bIs = pcall(W.exhibits.AnimalDataExists, W.exhibits, x)
      if not (okD and bIs) then return "REFUSED|ANIMAL|" .. sFn .. "|unknown dead animal " .. tostring(sGuid) end
    end
    local ok, r = pcall(prev, tApi[sApi], x)
    return (ok and "OK" or "ERROR") .. "|ANIMAL|" .. sFn .. "|" .. tostring(sGuid) .. "|" .. tostring(r)
  end
  if sKind == "g" then   -- an animal sold or gone meanwhile must not reach the game
    local okD, bIs = pcall(W.exhibits.AnimalDataExists, W.exhibits, x)
    if okD and not bIs then return "REFUSED|ANIMAL|" .. sFn .. "|unknown animal " .. tostring(sGuid) end
  end
  if sKind == "x" and E then
    x = select(2, E.Here(sGuid))
    if not x then return "REFUSED|ANIMAL|" .. sFn .. "|unknown animal " .. tostring(sGuid) end
  elseif sKind == "x" then
    local bHere = false
    for _, e in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do for _, u in pairs(W.exhibits:GetAnimalsInExhibit(e) or {}) do if (type(u) == "table" and tostring(W.exhibits:ExhibitAnimalEntityIDToUID(u.nEntityID)) or tostring(u)) == sGuid then bHere = true end end end   -- (the game lists tables { nEntityID, ... })
    x = bHere and W.exhibits:ExhibitAnimalUIDToEntityID(x) or nil
    if not x then return "REFUSED|ANIMAL|" .. sFn .. "|unknown animal " .. tostring(sGuid) end
  end
  if sFn == "EmergencyCaptureAnimal" then   -- (caught already in this game, or dead: nothing to ask it)
    local okE, bOut = pcall(function() return A:IsAlive(x) and A:IsEscaped(x) and not A:IsAnimalBoxed(x) end)
    if not okE or not bOut then return "OK|ANIMAL|" .. sFn .. "|" .. sGuid .. "|not out here" end
  end
  local t, n = {}, 0
  if a[5] and a[5] ~= "" then for part in (a[5] .. "~"):gmatch("(.-)~") do n = n + 1 t[n] = dec(part) end end
  -- a destination this game does not have must not reach it: it was called with nothing instead
  if sKind == "et" and t[1] == nil then return "REFUSED|ANIMAL|" .. sFn .. "|no destination " .. tostring(a[5]):sub(1, 60) end
  -- boxing and carrying are reserved first, as the game's own screens do; two players on the same animal: the second is refused
  if sFn == "BoxAnimal" or sFn == "UnboxAnimal" or sKind == "et" or sFn == "AttemptRequestToTransportAnimalToPosition" then
    local okC, bMine = pcall(A.ClaimBoxing, A, x)
    if (sFn == "BoxAnimal" or sFn == "UnboxAnimal") and not (okC and bMine) then return "REFUSED|ANIMAL|" .. sFn .. "|taken by another player" end
  end
  bApply = true
  local ok, r = pcall(prev, tApi[sApi], x, table.unpack(t, 1, n))
  bApply = false
  if bMixed and ok and r then pcall(W.exhibits.TryDestroyExhibitAnimalEntity, W.exhibits, sGuid) end   -- (as the game does, once it is on its way)
  if not ok then return "ERROR|ANIMAL|" .. sFn .. "|" .. tostring(r) end
  return "OK|ANIMAL|" .. sFn .. "|" .. sGuid .. "|" .. tostring(r)
end
-- for the tests: the GUIDs of the animals in the habitats, sorted
M.List = function()
  local r = {}
  for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do r[#r + 1] = tostring(guidOf(id)) end
  table.sort(r)
  return #r .. ":" .. table.concat(r, ",")
end
M.First = function() for _, h in ipairs(W.habitat:GetHabitats()) do local t = W.habitat:GetAnimalsInHabitat(h) or {} if t[1] then return t[1] end end end
M.State = function() return string.format("animalsync sent=%d recv=%d notsent=%d", M.nSent, M.nRecv, M.nNotSent) end
M.Uninstall = function()
  M.bStopped = true
  for sName, prev in pairs(M.tPrev) do local sApi, sFn = sName:match("([^:]+):(.+)") rawset(tApi[sApi], sFn, prev) end
  MPZ.Coop.H.ANIMAL = nil
end
return "animalsync ready"
