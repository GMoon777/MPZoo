-- Ctrl+Z takes back what this player did, never what another one did since (idea of GMoon777, https://github.com/dkdknight/MPZoo/pull/6).
-- The game has one stack of steps, and undoes the last one, whoever made it. When the last step is another player's, the last step of this
-- player is taken back by a new change that does the opposite: what was placed is taken away, what was moved goes back, what was demolished is
-- built again. The others get it as any change. Done for placed parts only, and only while nobody else touched them since; for the rest
-- (ground, paths, rides, fences) the player is told, and Ctrl+Z pressed again does what it always did: it takes back what the other did too.
-- coop.lua calls this file; the names of the changes and the steps are those of undosync.lua. Tested without the game: ownundo_test.py
if MPZ.OwnUndo and MPZ.OwnUndo.Uninstall then pcall(MPZ.OwnUndo.Uninstall) end
local M = { nMost = 200, nDone = 0, nTold = 0, tOld = {} }
MPZ.OwnUndo = M
local function L(s) MPZ.log("OWNUNDO " .. tostring(s)) end
local function now() return api.time.GetTotalTimeUnscaled() end
local PL = api.world.GetWorldAPIs().placement
local function C() return MPZ.Coop.Own end
-- kept as long as the steps themselves are: from one session to the next in the same zoo
--   tInfo[name of a change of this player] = { bAll = all of it can be taken back, t = its parts }, tInv[name] = the change it is the opposite of,
--   tSpent[name] = taken back so, tBy[part] = the last change that touched it, tNew[part] = its number since it was built again
local function S()
  local US = C().US()
  US.tOwn = US.tOwn or { tInfo = {}, tInv = {}, tSpent = {}, tBy = {}, tNew = {}, tOrder = {} }
  return US.tOwn, US
end
local function resolve(s) return (s:gsub("[\3\5](%d+)[\4\6]", "%1")) end
local function idNow(o, id) for _ = 1, 50 do if not o.tNew[id] then return id end id = o.tNew[id] end return id end

-- A tool of this player takes a part to change it, or to take it away: what it looks like is kept, until something changes it. (Not read at the
-- end: the part is shown then where the tool has it.)
M.Before = function(id, bGone)
  if type(id) ~= "number" or MPZ.bNoOwnUndo then return end
  local x = M.tOld[id]
  if x and x[bGone] ~= nil then return end
  if not x then
    M.nOld = (M.nOld or 0) + 1
    if M.nOld > 2000 then M.tOld, M.nOld = {}, 1 end
    x = {} M.tOld[id] = x
  end
  local ok, s, _, p = pcall(MPZ.Mend.Describe, id, not bGone, { tMemo = {} })
  if ok and s then
    x[bGone] = { s = s, tKeys = {} }
    for _, q in ipairs(p and p.tSets or {}) do x[bGone].tKeys[q.sKey] = true end
  else x[bGone] = false end
end
-- A change this player just made. tNow: { { sKind = "PLACE" or "MOVE", id =, s = name, tSets = settings } }, tDel: { { id =, s = name } }
M.Record = function(sKey, tNow, tDel)
  local o = S()
  local function parts(t) local r = {} for _, p in ipairs(t) do if p.s ~= "PartDataBuildingGroup" then r[#r + 1] = p end end return r end   -- (a group has no place: said with its parts)
  tNow, tDel = parts(tNow), parts(tDel)
  local x = { bAll = #tNow + #tDel <= M.nMost, t = {} }
  for _, p in ipairs(tNow) do
    local i = { sKind = p.sKind, id = p.id, s = p.s, by = o.tBy[p.id] }
    if p.sKind == "MOVE" then
      local w = M.tOld[p.id] and M.tOld[p.id][false]
      if w then i.sOld = w.s for _, q in ipairs(p.tSets or {}) do if not w.tKeys[q.sKey] then x.bAll = false end end   -- (a setting nobody read before)
      else x.bAll = false end
    end
    x.t[#x.t + 1] = i
  end
  for _, p in ipairs(tDel) do
    local w = M.tOld[p.id] and M.tOld[p.id][true]
    if not w then x.bAll = false end
    x.t[#x.t + 1] = { sKind = "DELETE", id = p.id, s = p.s, sOld = w and w.s, by = o.tBy[p.id] }
  end
  if #x.t == 0 then return end
  for _, i in ipairs(x.t) do o.tBy[i.id], M.tOld[i.id] = sKey, nil end
  if not x.bAll then for _, i in ipairs(x.t) do i.sOld = nil end end
  o.tInfo[sKey] = x
  o.tOrder[#o.tOrder + 1] = sKey
  if #o.tOrder > 60 then local k = table.remove(o.tOrder, 1) o.tInfo[k], o.tSpent[k] = nil, nil end   -- (the game keeps 49 steps)
end
-- another player changed these parts (numbers of this game)
M.Theirs = function(sKey, tIds)
  local o = S()
  for _, id in ipairs(tIds) do o.tBy[id], M.tOld[id] = sKey or "?", nil end
end
-- the game undid these changes, or did them again
M.Took = function(sWhat, tNames)
  local o = S()
  M.tOld, M.nOld = {}, 0
  for _, k in ipairs(tNames) do
    local bInv, x = o.tInv[k] ~= nil, o.tInfo[o.tInv[k] or k]
    if x then
      local bBack = (sWhat == "UNDO") ~= bInv   -- the change itself is gone now (else: it is there)
      if bInv then
        o.tSpent[o.tInv[k]] = bBack or nil
        for old, n in pairs(x.tNew or {}) do o.tNew[old] = bBack and n or nil end
      end
      for _, i in ipairs(x.t) do local id = bBack and idNow(o, i.id) or i.id if bBack then o.tBy[id] = i.by else o.tBy[id] = o.tInv[k] or k end end
    end
  end
end

local function owner(US, st)
  local bOther = false
  for k in pairs(st.t) do if k:sub(1, #US.sMe + 1) == US.sMe .. ":" then return "me" end bOther = true end
  return bOther and "other" or "none"
end
local function any(st, t) for k in pairs(st.t) do if t[k] then return true end end return false end
-- the step a Ctrl+Z is about: "top" (the last one: the game does it), its record, or nil: nothing of this player is left
M.Find = function()
  local o, US = S()
  local t, bUnder = US.tSteps, false
  if US.tOpen then
    if owner(US, US.tOpen) ~= "other" then return "top" end
    bUnder = true   -- (another player is in the middle of a stroke)
  end
  for i = #t, 1, -1 do
    local st = t[i]
    if any(st, o.tInv) or any(st, o.tSpent) then bUnder = true
    else
      local w = owner(US, st)
      if w ~= "other" and not bUnder then return "top" end
      if w == "me" then return st end
      if w == "other" then bUnder = true end
    end
  end
  if #t == 0 and not bUnder then return "top" end
  return nil
end
-- can this step be taken back by a change of its own? Its record and its name, or nil and why
M.Can = function(st)
  local o, US = S()
  local sKey
  for k in pairs(st.t) do if not US.tQuiet[k] then if sKey then return nil, "several changes" end sKey = k end end
  local x = sKey and o.tInfo[sKey]
  if not x or not x.bAll or type(US.tKind[sKey]) ~= "table" then return nil, "not only parts" end
  for _, i in ipairs(x.t) do
    local id = idNow(o, i.id)
    local sHere = PL:GetPartResourceName(id)
    if i.sKind == "DELETE" then if sHere ~= nil then return nil, "there again" end
    elseif sHere ~= i.s then return nil, "gone"
    elseif o.tBy[id] ~= sKey then return nil, "changed since" end
  end
  return x, sKey
end
local function say(sFr, sEn) if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, sFr, sEn, true) end end
local function warn(bNone)
  M.nWarned, M.nTold = now(), M.nTold + 1
  if bNone then say("Ctrl+Z : il ne reste rien à vous à annuler. Appuyez encore pour annuler ce qu'un autre joueur a construit.",
    "Ctrl+Z: nothing of yours is left to undo. Press again to undo what another player built.")
  else say("Ctrl+Z : un autre joueur a construit depuis. Appuyez encore pour annuler votre action et ce qu'il a fait après.",
    "Ctrl+Z: another player built something since. Press again to undo your action and what they did after it.") end
end
-- Ctrl+Z was pressed. "game": the game undoes its last step, as ever. nil: nothing is done. Else a token to wait for
M.Ask = function()
  if MPZ.bNoOwnUndo then return "game" end
  local st = M.Find()
  if st == "top" then M.nWarned = nil return "game" end
  local n = M.nWarned and now() - M.nWarned
  if n and n < 0.7 then M.nWarned = now() return nil end   -- (the key is still held down)
  if n and n < 8 then L("asked twice: the last step of the game, whoever made it") M.nWarned = now() - 0.7 return "game" end
  if st == nil then warn(true) return nil end
  local x, sKey = M.Can(st)
  if not x then L("not taken back alone: " .. tostring(sKey)) warn() return nil end
  local w = { n = MPZ.nTicks }
  local q = MPZ.Coop.tInject
  q[#q + 1] = { k = 0, s = "OWNUNDO|" .. sKey }
  M.tWait = w
  return { fnDone = function() return w.bDone or M.tWait ~= w or MPZ.nTicks - w.n > 600 or MPZ.OwnUndo ~= M end }
end
-- Ctrl+Y was pressed. "undo": the last step is such an opposite change, undoing it does again what it took back. nil: nothing. "game": as ever
M.Redo = function()
  if MPZ.bNoOwnUndo then return "game" end
  local o, US = S()
  if US.tOpen then return "game" end
  local st, un = US.tSteps[#US.tSteps], US.tUndone[#US.tUndone]
  if st and any(st, o.tInv) and (not un or any(un, o.tInv)) then return "undo" end
  if un and any(un, o.tInv) then return nil end   -- (what the game would do again is the opposite change)
  return "game"
end
MPZ.Coop.H.OWNUNDO = function(a)
  if MPZ.Coop.From() ~= 0 then return "REFUSED|OWNUNDO" end
  local w = M.tWait
  local function over(s) if w then w.bDone = true end return s end
  C().hands()
  local st = M.Find()
  if type(st) ~= "table" or not st.t[a[2]] then return over("REFUSED|OWNUNDO|another step") end   -- (something came meanwhile)
  local x, sKey = M.Can(st)
  if not x then warn() return over("REFUSED|OWNUNDO|" .. tostring(sKey)) end
  local o, US = S()
  local sNew = US:Key()
  C().keys(sNew)
  local tDel, tItem, tOut = {}, {}, {}
  for _, i in ipairs(x.t) do
    local id = idNow(o, i.id)
    if i.sKind == "PLACE" then tDel[#tDel + 1] = id .. "~" .. i.s tOut[#tOut + 1] = C().pid(id) .. "~" .. i.s
    elseif i.sKind == "MOVE" then tItem[#tItem + 1] = { i = i, s = i.sOld:gsub("^MOVE\29\3%d+\4", "MOVE\29\3" .. id .. "\4") }
    else tItem[#tItem + 1] = { i = i, s = i.sOld } end
  end
  local bOk, bAny, tNew = true, false, {}
  if #tItem > 0 then
    local t, tId = {}, {}
    for n, y in ipairs(tItem) do t[n] = resolve(y.s) end
    local r = tostring(MPZ.Coop.H.PARTS({ "PARTS", table.concat(t, "\30"), sKey = sNew }))
    bOk = r:sub(1, 2) == "OK"
    if bOk then
      bAny = true
      for sOld, sId in r:gmatch("(%d+):(%d+)") do tId[tonumber(sOld)] = math.tointeger(tonumber(sId)) end
      for n, y in ipairs(tItem) do
        t[n] = y.s
        if y.i.sKind == "DELETE" and tId[y.i.id] then   -- (built again: it has a new number)
          tNew[y.i.id] = tId[y.i.id]
          t[n] = y.s:gsub("^PLACE\29%d+", "PLACE\29" .. tId[y.i.id])
        end
      end
      C().out("PARTS|" .. table.concat(t, "\30"), sNew)
    end
  end
  if bOk and #tDel > 0 then
    bOk = tostring(MPZ.Coop.H.DELETE({ "DELETE", table.concat(tDel, ","), sKey = sNew })):sub(1, 2) == "OK"
    if bOk then bAny = true C().out("DELETE|" .. table.concat(tOut, ","), sNew) end
  end
  if bAny then
    x.tNew = tNew
    o.tInv[sNew] = sKey
    M.Took("REDO", { sNew })
    M.nDone, M.nWarned = M.nDone + 1, nil
  else warn() end
  L((bOk and "taken back alone: " or "could not be taken back: ") .. sKey .. ", " .. #x.t .. " parts")
  return over((bOk and "OK" or "REFUSED") .. "|OWNUNDO")
end
M.State = function() return string.format("ownundo done=%d told=%d", M.nDone, M.nTold) end
M.Uninstall = function() if MPZ.Coop and MPZ.Coop.H then MPZ.Coop.H.OWNUNDO = nil end if MPZ.OwnUndo == M then MPZ.OwnUndo = nil end end
return "ownundo ready"
