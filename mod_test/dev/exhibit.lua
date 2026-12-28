-- The animals of the exhibits, kept the same without a load: what the host's exhibits have and this game has not is made here, what the host
-- no longer has goes. Idea and first version: GMoon777 (https://github.com/dkdknight/MPZoo/pull/6). Those of the habitats: twin.lua.
--   EXQ                                          a guest asks, when driftsync.lua saw the same difference twice
--   EXA|id~exhibit~species~sex~contraceptive~name;...|p|id,...   those of the host (p: one could not be named, so none is taken away here) | its dead ones
-- The game gives an animal made here an id of its own: it goes by the host's in every message (MPZ.GuidShared, MPZ.GuidHere: twin.lua).
-- No function of the game sets its age, its colours or its genes: the library writes them (twin.lua). A colony has none that the game shows.
-- Those a guest brought from the hub are made at the host's the same way (twin.lua, NEWA).
if MPZ.Exhibit and MPZ.Exhibit.Uninstall then pcall(MPZ.Exhibit.Uninstall) end
local W = api.world.GetWorldAPIs()
local X = W.exhibits
local M = { tSince = {}, tTry = {}, nMade = 0, nGone = 0, nPaired = 0, nTries = 5 }
MPZ.Exhibit = M
MPZ.nExhibitGen = (MPZ.nExhibitGen or 0) + 1   -- (not the number of the session: this file is read before it changes)
local nGen = MPZ.nExhibitGen
local function L(s) MPZ.log("EXHIBIT " .. tostring(s)) end
local function now() return api.time.GetTotalTimeUnscaled() end
local function each(f)
  for _, x in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do
    for _, a in pairs(X:GetAnimalsInExhibit(x) or {}) do if type(a) == "table" and a.nEntityID then f(a, x) end end
  end
end
-- { [shared id] = { uid = as this game gives it, e = entity, x = exhibit, sp =, sex =, con = } }, whether all could be read (one made in this very frame has no id yet)
M.List = function()
  local r, bAll = {}, true
  each(function(a, x)
    local uid = X:ExhibitAnimalEntityIDToUID(a.nEntityID)
    if uid == nil or tostring(uid) == "" then bAll = false
    else r[MPZ.GuidShared(uid)] = { uid = uid, e = a.nEntityID, x = x, sp = tostring(a.sSpecies), sex = math.floor(tonumber(a.nGender) or 0), con = a.bUsingContraceptive == true } end
  end)
  return r, bAll
end
M.Summary = function(fHash)
  local r, t = {}, M.List()
  for g in pairs(t) do r[#r + 1] = g M.tSince[g] = M.tSince[g] or now() end
  for g in pairs(M.tSince) do if not t[g] then M.tSince[g] = nil end end
  table.sort(r)
  return #r .. "/" .. fHash(table.concat(r, ","))
end
local function text(s) return (tostring(s or ""):gsub("[|~;,%c]", " ")) end
local function describe(g, a)
  local sKey = MPZ.SetSync and MPZ.SetSync.Key(a.x)
  if not sKey or not g:match("^[%w%-]+$") then return nil end
  local ok, s = pcall(X.GetExhibitAnimalName, X, a.e)
  return table.concat({ g, sKey, a.sp, string.format("%d", a.sex), a.con and "1" or "0", text(ok and s or "") }, "~")
end
local function read(s)
  local g, sKey, sp, sex, con, sName = s:match("^([%w%-]+)~([^~]+)~([%w_]+)~([0-2])~([01])~([^~]*)$")
  return g and { g = g, sKey = sKey, sp = sp, sex = tonumber(sex), con = con == "1", sName = sName } or nil
end
local function known(sp) for _, v in pairs(X:GetAnimalDatabaseEntries() or {}) do if v.sSpecies == sp then return true end end return false end
-- -> its entity; nil and why
local function add(d)
  local x, bIs = MPZ.SetSync and MPZ.SetSync.Find(d.sKey), false
  for _, v in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do if v == x then bIs = true end end
  if not x or not bIs then return nil, "no exhibit there" end
  if not known(d.sp) then return nil, "no such species" end   -- (it must not reach the game)
  if ((X:IsColonySpecies(d.sp)) == true) ~= (d.sex == 2) then return nil, "a colony or not" end
  local nT = X:GetExhibitTerrainType(x)
  if nT == nil or not X:ExhibitTerrainTypeSupportsSpecies(nT, d.sp) then return nil, "not an exhibit for it" end
  local e
  if d.sex == 2 then e = X:AddColonyAnimalToExhibit(x, d.sp)
  else
    if (tonumber(X:GetVacantRestingPointCount(x, d.sp)) or 0) <= 0 then return nil, "no resting point left" end
    e = X:AddAnimalToExhibit(x, d.sp, d.sex == 0)   -- (true: a male)
  end
  if type(e) ~= "number" or e == 0 then return nil, "the game made none" end
  return e
end
local function dress(uid, d)   -- (by the game's own functions: nothing is sent)
  if d.sex == 2 then return end
  local t = MPZ.SetSync and MPZ.SetSync.tPrev or {}
  if d.sName ~= "" and #d.sName <= 200 then pcall(t["exhibits:SetExhibitAnimalNameUsingUID"] or X.SetExhibitAnimalNameUsingUID, X, uid, d.sName) end
  pcall(t["exhibits:SetExhibitAnimalUsingContraceptiveUsingUID"] or X.SetExhibitAnimalUsingContraceptiveUsingUID, X, uid, d.con)
end
-- Called by a handler (it waits for the game). -> how many. bNew: another player's, they keep the names of this game (the host's)
local function make(tDo, bNew)
  local tNew, n = {}, 0
  for _, d in ipairs(tDo) do
    local ok, e, sWhy = pcall(add, d)
    if ok and e then tNew[#tNew + 1] = { d = d, e = e } else L(d.g:sub(1, 12) .. " (" .. d.sp .. ") could not be made here: " .. tostring(ok and sWhy or e)) end
  end
  for _ = 1, 120 do
    if #tNew == 0 then break end
    coroutine.yield()
    if MPZ.nExhibitGen ~= nGen then return n end
    local tIs = {}
    each(function(a) tIs[a.nEntityID] = true end)
    for i = #tNew, 1, -1 do
      local x = tNew[i]
      local uid = tIs[x.e] and X:ExhibitAnimalEntityIDToUID(x.e) or nil
      if uid ~= nil and tostring(uid) ~= "" then
        table.remove(tNew, i)
        if bNew then x.d.sNew = tostring(uid) MPZ.Twin.tMade[x.d.sNew] = true
        else MPZ.Twin.Name(tostring(uid), x.d.g) MPZ.Twin.tMade[x.d.g] = true end
        M.tTry[x.d.g] = nil
        dress(uid, x.d)
        n = n + 1
        L(x.d.g:sub(1, 12) .. " (" .. x.d.sp .. ") of " .. (bNew and "a guest's" or "the host's") .. " made here, no load")
      end
    end
  end
  -- (one another player brought, that is not given: it goes as soon as it can be named)
  if bNew and #tNew > 0 then
    MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
      for _ = 1, 3600 do
        if #tNew == 0 or api.task.YieldFrame() or MPZ.nExhibitGen ~= nGen then return end
        local tIs = {}
        each(function(a) tIs[a.nEntityID] = true end)
        for i = #tNew, 1, -1 do
          local uid = tIs[tNew[i].e] and X:ExhibitAnimalEntityIDToUID(tNew[i].e) or nil
          if uid ~= nil and tostring(uid) ~= "" then L("one that came too late goes again") M.Destroy(uid) table.remove(tNew, i) end
        end
      end
    end)
  end
  M.nMade = M.nMade + n
  return n
end
-- one a guest brought (twin.lua): its text, whether it is one, made here -> its entity, its name; nil and why
M.Describe, M.Read = describe, read
M.New = function(d)
  if make({ d }, true) == 0 then return nil, "the exhibit did not take it" end
  local x = M.List()[MPZ.GuidShared(d.sNew)]
  if not x then return nil, "it is gone" end
  return x.e, d.sNew
end
M.Destroy = function(uid) return pcall(X.TryDestroyExhibitAnimalEntity, X, uid) end
-- how many of the host's could not be made here, five times running: its zoo is asked for then, as before
M.Failed = function() local n = 0 for _, k in pairs(M.tTry) do if k >= M.nTries then n = n + 1 end end return n end
MPZ.Coop.H.EXQ = function()
  if MPZ.sCoopPeer then return "REFUSED|EXQ|guest" end
  local t, bAll = M.List()
  local r, d = {}, {}
  for g, a in pairs(t) do local s = describe(g, a) if s then r[#r + 1] = s else bAll = false end end
  table.sort(r)
  pcall(function() for _, g in pairs(X:GetDeadAnimalIDsForUI(nil, true, {}) or {}) do if #d < 200 then d[#d + 1] = MPZ.GuidShared(g) end end end)
  return "EXA|" .. table.concat(r, ";") .. "|" .. (bAll and "" or "p") .. "|" .. table.concat(d, ",")
end
MPZ.Coop.H.EXA = function(a)
  if not MPZ.sCoopPeer then return "REFUSED|EXA|host" end
  if MPZ.Drift and MPZ.Drift.Sharing and MPZ.Drift.Sharing() then return "OK|EXA|0|0" end
  local mine, bAll = M.List()
  if not bAll then return "OK|EXA|later" end
  local bPart, tHost, tMissing, tExtra, tDead = a[3] == "p", {}, {}, {}, {}
  for s in tostring(a[2] or ""):gmatch("[^;]+") do
    local d = read(s)
    if not d then bPart = true else tHost[d.g] = true if not mine[d.g] then tMissing[#tMissing + 1] = d end end
  end
  for g in tostring(a[4] or ""):gmatch("[^,]+") do tDead[g] = true end
  for g, x in pairs(mine) do if not tHost[g] then tExtra[g] = x end end
  -- one too many here and one missing that are alike, in the same exhibit: the same animal, which each game made for itself. It only changes its name
  for i = #tMissing, 1, -1 do
    local d, best = tMissing[i], nil
    for g, x in pairs(tExtra) do if not tDead[g] and x.sp == d.sp and x.sex == d.sex and MPZ.SetSync and MPZ.SetSync.Key(x.x) == d.sKey then best = g break end end
    if best and not bPart then
      MPZ.Twin.Name(tostring(tExtra[best].uid), d.g)
      MPZ.Twin.tMade[d.g] = true   -- (it gets the host's genes too)
      dress(tExtra[best].uid, d)
      M.nPaired = M.nPaired + 1
      L(best:sub(1, 12) .. " here is the host's " .. d.g:sub(1, 12) .. " (" .. d.sp .. ")")
      tExtra[best] = nil
      table.remove(tMissing, i)
    end
  end
  local nOut, bKill = 0, false
  if not bPart then
    for g, x in pairs(tExtra) do
      if M.tSince[g] and now() - M.tSince[g] > 15 then   -- (one this player moved a moment ago: the host may not know yet)
        local ok, r
        M.tKilled = M.tKilled or {}
        -- dead at the host: it dies here too, for its memorial; taken away when it is still there the next time
        if tDead[g] and not M.tKilled[g] then
          -- (a guest's game lets no exhibit animal die: seen in the real game on 28/12/2026, the call does nothing then)
          if not bKill then bKill = true pcall(X.SetDisableExhibitAnimalDeath, X, false) end
          M.tKilled[g] = true ok, r = pcall(X.KillAnimal, X, x.e)
        else ok, r = pcall(X.TryDestroyExhibitAnimalEntity, X, x.uid) end
        nOut = nOut + 1
        L(g:sub(1, 12) .. " (" .. x.sp .. ") " .. (tDead[g] and "died at the host's" or "is no longer in the host's exhibits") .. ", goes here -> " .. tostring(ok) .. " " .. tostring(r))
      end
    end
  end
  M.nGone = M.nGone + nOut
  if nOut > 0 then
    local bGone = true
    for _ = 1, bKill and 60 or 5 do coroutine.yield() if MPZ.nExhibitGen ~= nGen then bGone = false break end end
    if bKill and bGone then pcall(X.SetDisableExhibitAnimalDeath, X, true) end
    if MPZ.nExhibitGen ~= nGen then return "OK|EXA|stopped" end end   -- (their resting points are free then)
  local tDo = {}
  for g in pairs(M.tTry) do if not tHost[g] then M.tTry[g] = nil end end
  for _, d in ipairs(tMissing) do
    if #tDo < 40 and (M.tTry[d.g] or 0) < M.nTries then M.tTry[d.g] = (M.tTry[d.g] or 0) + 1 tDo[#tDo + 1] = d end
  end
  local nMade = make(tDo)
  if MPZ.Drift then MPZ.Drift.tMine = nil end   -- (worked out again before the next comparison)
  return "OK|EXA|" .. nMade .. "|" .. nOut
end
M.State = function() return string.format("exhibits made=%d gone=%d paired=%d failed=%d", M.nMade, M.nGone, M.nPaired, M.Failed()) end
M.Uninstall = function() MPZ.nExhibitGen = MPZ.nExhibitGen + 1 if MPZ.Coop and MPZ.Coop.H then MPZ.Coop.H.EXQ, MPZ.Coop.H.EXA = nil, nil end if MPZ.Exhibit == M then MPZ.Exhibit = nil end end
return "exhibits ready"
