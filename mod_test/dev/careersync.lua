-- Career played together. The story of a career zoo (chapters, stages, objectives) is in the save, so every game loads the same
-- one; then each game's own narrative manager would go its own way. The host's decides:
--   NARR|chapter|stage|ids of the objectives finished in that stage     host -> guests, when it changes and every 5 s
--   NARRDONE|chapter|stage|id                                            guest -> host: an objective this player finished,
--                                      of the kinds only a player's own screen can finish (look at something, open a panel,
--                                      take a photo...). The others are judged by the host's game on the shared zoo: a guest's
--                                      word is not taken for them (a guest could otherwise run the host's whole career).
-- A guest behind the host ends its stage with the game's own "complete the stage" (one stage per call, seen on 22/12/2026).
-- On a guest, the events that give something or write the player's own career are left to the host: medals (profile, hub,
-- platform statistics), conservation projects, animals to release, market listings, cash, illnesses, autosave, game speed.
-- WRITTEN WITH ONE GAME (22/12/2026): the story was read and moved on PC 2 alone, never yet with two games.
if MPZ.Career and MPZ.Career.Uninstall then pcall(MPZ.Career.Uninstall) end
local M = { nSent = 0, nRecv = 0, nPushed = 0, nDone = 0, sLast = "" }
MPZ.Career = M
MPZ.nCareerGen = (MPZ.nCareerGen or 0) + 1
local nGen = MPZ.nCareerGen
local function L(s) MPZ.log("CAREER " .. tostring(s)) end
local function env() return api.world.GetScript(api.world.GetActive()).tEnvironment end
local okS, sm = pcall(function() return env():RequireInterface("Interfaces.IScenarioManager") end)
local okN, sn = pcall(function() return env():RequireInterface("Interfaces.IScenarioNarrativeManager") end)
M.bCareer = okS and okN and sm ~= nil and sn ~= nil and select(2, pcall(sm.IsScenarioCareerMode, sm)) == true
local bGuest = MPZ.sCoopPeer and true or false
local function stage() return sn.scenarioNarrative:GetStage(sn.nCurrentChapterIndex, sn.nCurrentStageIndex) end
-- "chapter|stage|id,id,..." : where this game's story is
M.Read = function()
  if not (M.bCareer and sn.bEnabled) then return nil end
  local st, t = stage(), {}
  for _, o in ipairs(st and st.tObjectives or {}) do if o:IsComplete() then t[#t + 1] = tostring(o.nUniqueNarrativeID) end end   -- (succeeded: a failed one is "finished" too)
  table.sort(t)
  return tostring(sn.nCurrentChapterIndex) .. "|" .. tostring(sn.nCurrentStageIndex) .. "|" .. table.concat(t, ",")
end
M.State = function()
  return string.format("career on=%s guest=%s sent=%d recv=%d pushed=%d done=%d noop=%d here=%s host=%s", tostring(M.bCareer), tostring(bGuest), M.nSent, M.nRecv,
    M.nPushed, M.nDone, MPZ.Link and MPZ.Link.nGuarded or 0, tostring(M.bCareer and M.Read() or "-"), M.sLast)
end
-- the objectives a player finishes on its own screen (names of the game's classes, Objectives/Objective*.lua)
local tOwn = { camera = true, openinfopanel = true, selectecosystem = true, selecthabitatpanel = true, takephoto = true, text = true, drivevehicle = true }
local function own(o)
  local s = tostring(o._NAME or ""):lower():match("objective([%w_]+)$") or ""
  return tOwn[s] or s:find("tutorial$") ~= nil
end
local function finish(nId, bOwnOnly)
  local st = stage()
  for _, o in ipairs(st and st.tObjectives or {}) do
    if tostring(o.nUniqueNarrativeID) == tostring(nId) then
      if o:IsFinished() then return "already" end
      if not o:IsStarted() then return "later" end   -- (the game forbids finishing an objective it has not begun)
      if bOwnOnly and not own(o) then return "the host's game decides" end
      local ok, err = pcall(o.Finish, o, true)
      return ok and "done" or ("error " .. tostring(err))
    end
  end
  return "not in this stage"
end

---------------------------------------------------------------- guest: what only the host's game does (link.lua keeps it)
if M.bCareer and bGuest and MPZ.Link and MPZ.Link.CareerGuard then
  local ok, n = pcall(MPZ.Link.CareerGuard, true)
  L("guest: medals, rewards and autosave left to the host -> " .. tostring(ok) .. " " .. tostring(n))
end

---------------------------------------------------------------- messages
local tPush = { n = 0, t = 0 }
MPZ.Coop.H.NARR = function(a)
  M.nRecv = M.nRecv + 1
  if not bGuest then return "OK|NARR" end
  M.sLast = tostring(a[2]) .. "|" .. tostring(a[3]) .. "|" .. tostring(a[4] or "")
  if not (M.bCareer and sn.bEnabled) then return "OK|NARR" end
  local nCh, nSt = tonumber(a[2]), tonumber(a[3])
  if not nCh or not nSt then return "REFUSED|NARR|bad place" end
  local nMyCh, nMySt = sn.nCurrentChapterIndex, sn.nCurrentStageIndex
  local now = api.time.GetTotalTimeUnscaled()
  if nCh > nMyCh or (nCh == nMyCh and nSt > nMySt) then
    -- behind the host: this stage is over. One stage at a time, the game needs a moment to open the next one.
    -- (not before the stage has begun here: its opening dialogue may still be on this player's screen)
    if now >= tPush.t and sn.bCurrentStageStarted then
      local bAll = true
      for _, o in ipairs(stage() and stage().tObjectives or {}) do if not o:IsStarted() and not o:IsFinished() then bAll = false end end
      if bAll then
        tPush.t = now + 3
        M.nPushed = M.nPushed + 1
        local ok, err = pcall(sn._CompleteObjectives, sn, false)
        local sAt = nMyCh .. "." .. nMySt
        if M.sPushedAt ~= sAt then M.sPushedAt = sAt L("behind the host (" .. sAt .. " < " .. nCh .. "." .. nSt .. "): stage ended -> " .. tostring(ok) .. " " .. tostring(err or "")) end
      end
    end
    return "OK|NARR"
  end
  if nCh == nMyCh and nSt == nMySt then
    for sId in tostring(a[4] or ""):gmatch("[^,]+") do
      local r = finish(sId)
      if r == "done" then M.nDone = M.nDone + 1 L("objective " .. sId .. " finished as in the host's game") end
    end
  end
  return "OK|NARR"
end
MPZ.Coop.H.NARRDONE = function(a)
  M.nRecv = M.nRecv + 1
  if bGuest or not (M.bCareer and sn.bEnabled) then return "OK|NARRDONE|ignored" end
  if tonumber(a[2]) ~= sn.nCurrentChapterIndex or tonumber(a[3]) ~= sn.nCurrentStageIndex then return "OK|NARRDONE|another stage" end
  -- one every two seconds at most, whoever asks
  local now = api.time.GetTotalTimeUnscaled()
  if now < (M.tDoneNext or 0) then return "OK|NARRDONE|later" end
  local r = finish(a[4], true)
  if r == "done" then M.tDoneNext = now + 2 M.nDone = M.nDone + 1 L("objective " .. tostring(a[4]) .. " finished by a guest") end
  return "OK|NARRDONE|" .. r
end

---------------------------------------------------------------- the loop
MPZ.tTasks = MPZ.tTasks or {}
if M.bCareer then
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local tNext, tFull, sSent, tTold, tMine, tAll, bEnd = 0, 0, nil, {}, {}, {}, false
    while MPZ.nCareerGen == nGen do
      local t = api.time.GetTotalTimeUnscaled()
      if t >= tNext and not MPZ.bFrozen then
        tNext = t + 1
        local ok, s = pcall(M.Read)
        if not ok then if M.sErr ~= s then M.sErr = s L("error " .. tostring(s)) end
        elseif s and not bGuest then
          if s ~= sSent or t >= tFull then sSent, tFull = s, t + 5 M.nSent = M.nSent + 1 MPZ.Coop.N.send("NARR|" .. s) end
        elseif s and bGuest then
          -- an objective finished here that the host has not: told again every 10 s until the host's story says so. The stage
          -- may already be over here (its last objective was this player's): the ids of the stage the host is in are kept.
          local sCh, sSt, sIds = s:match("^([^|]*)|([^|]*)|(.*)$")
          tMine[sCh .. "." .. sSt] = sIds
          local sHc, sHs, sHostIds = M.sLast:match("^(%d+)|(%d+)|(.*)$")
          local sAt = sHc and tMine[sHc .. "." .. sHs]
          if sAt and sHc == sCh and sHs == sSt or sAt and (tonumber(sCh) > tonumber(sHc) or (sCh == sHc and tonumber(sSt) > tonumber(sHs))) then
            if sHc ~= sCh or sHs ~= sSt then sAt = tAll[sHc .. "." .. sHs] or sAt end   -- past that stage: all of it was finished here
            for sId in sAt:gmatch("[^,]+") do
              local k = sHc .. "." .. sHs .. "." .. sId
              if not ("," .. sHostIds .. ","):find("," .. sId .. ",", 1, true) and t >= (tTold[k] or 0) then
                tTold[k] = t + 10
                M.nSent = M.nSent + 1
                MPZ.Coop.N.send("NARRDONE|" .. sHc .. "|" .. sHs .. "|" .. sId)
              end
            end
          end
          -- every objective of the stage this game is in, for the day it is left
          local tI = {}
          for _, o in ipairs(stage() and stage().tObjectives or {}) do tI[#tI + 1] = tostring(o.nUniqueNarrativeID) end
          tAll[sCh .. "." .. sSt] = table.concat(tI, ",")
        elseif not s and not bGuest and sSent and not bEnd and not sn.bEnabled then
          -- the host's story is over: the guests still on its last stage end theirs
          bEnd = true
          MPZ.Coop.N.send("NARR|9999|1|")
        end
      end
      if api.task.YieldFrame() then return end
    end
  end)
end
M.Uninstall = function()
  MPZ.nCareerGen = MPZ.nCareerGen + 1
  MPZ.Coop.H.NARR = nil
  MPZ.Coop.H.NARRDONE = nil
end
L("module ready: career=" .. tostring(M.bCareer) .. " guest=" .. tostring(bGuest))
return "careersync ready"
