-- Marketing campaigns and zoo challenges.
--   MARKET|START|animal guid|campaign|tier|slot   MARKET|CANCEL|id   MARKET|DONE|id   MARKET|TIER|id|tier   MARKET|RENEW|id|0/1
-- A campaign's id holds the GUID of its animal: the same in every game.
--   CHAL|LIST|text     host: its challenges (index, type, complete, the data the game saves), when they change and every 30 s
--   CHAL|CLAIM|index   a guest took the reward of a challenge or gave it up: the host does it, its cash comes back to all
-- Only the host's game makes challenges and decides that one failed; the guest's shows them and follows their progress.
if MPZ.GameSync and MPZ.GameSync.Uninstall then pcall(MPZ.GameSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local A = W.animals
local M = { tPrev = {}, nSent = 0, nRecv = 0 }
MPZ.GameSync = M
MPZ.nGameGen = (MPZ.nGameGen or 0) + 1
local nGen = MPZ.nGameGen
local bApply = false
local function L(s) MPZ.log("GAME " .. tostring(s)) end
local function send(s) M.nSent = M.nSent + 1 L("send " .. s:sub(1, 160) .. " -> " .. tostring(MPZ.Coop.N.send(s))) end
local function clean(s) return (tostring(s):gsub("[|%c]", "/")) end

---------------------------------------------------------------- marketing
local mk
do
  local ok, m = pcall(function() return api.world.GetScript(api.world.GetActive()).tEnvironment:RequireInterface("Interfaces.IMarketingManager") end)
  if ok and type(m) == "table" then mk = m else L("no marketing manager: " .. tostring(m)) end
end
local function wrap(sFn, fnMsg)
  local prev = mk and mk[sFn]
  if type(prev) ~= "function" then if mk then L("no function " .. sFn) end return end
  M.tPrev[sFn] = { prev = prev, raw = rawget(mk, sFn) }
  rawset(mk, sFn, function(self, ...)
    local s
    if not bApply then local ok, r = pcall(fnMsg, ...) if ok then s = r else L("record error " .. sFn .. " " .. tostring(r)) end end
    local tR = table.pack(prev(self, ...))
    if s then send(s) end
    return table.unpack(tR, 1, tR.n)
  end)
end
wrap("StartMarketingCampaign", function(sName, nAnimal, nTier, nSlot)
  local g = A:EntityIDToAnimalGUID(tonumber(nAnimal))
  return g and "MARKET|START|" .. clean(g) .. "|" .. clean(sName) .. "|" .. tostring(nTier) .. "|" .. tostring(nSlot or "")
end)
wrap("CancelMarketingCampaign", function(id) return "MARKET|CANCEL|" .. clean(id) end)
wrap("CompleteMarketingCampaign", function(id) return "MARKET|DONE|" .. clean(id) end)
wrap("ChangeTierForMarketingCampaign", function(id, n) return "MARKET|TIER|" .. clean(id) .. "|" .. tostring(n) end)
wrap("SetAutoRenewState", function(id, b) return "MARKET|RENEW|" .. clean(id) .. "|" .. (b and "1" or "0") end)
local function call(sFn, ...)
  local p = M.tPrev[sFn]
  if not p then return "REFUSED|MARKET|no manager" end
  bApply = true
  local ok, err = pcall(p.prev, mk, ...)
  bApply = false
  return ok and "OK|MARKET|" .. sFn or "ERROR|MARKET|" .. tostring(err)
end
MPZ.Coop.H.MARKET = function(a)
  M.nRecv = M.nRecv + 1
  if not mk then return "REFUSED|MARKET|no manager" end
  local c, id = a[2], a[3]
  if c == "START" then
    local e
    for _, x in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if tostring(A:EntityIDToAnimalGUID(x)) == id then e = x break end end
    if not e then return "REFUSED|MARKET|unknown animal " .. tostring(id) end
    if not (mk:GetAvailableCampaigns() or {})[a[4]] and not (mk.tMarketingData or {})[a[4]] then return "REFUSED|MARKET|unknown campaign" end
    if (mk:GetCurrentCampaigns() or {})[id .. "_marketing"] then return "OK|MARKET|running already" end
    return call("StartMarketingCampaign", a[4], e, tonumber(a[5]), tonumber(a[6]))
  end
  if not (mk:GetCurrentCampaigns() or {})[id] then return "OK|MARKET|over already" end   -- it may have ended here a moment earlier
  if c == "CANCEL" then return call("CancelMarketingCampaign", id)
  elseif c == "DONE" then return call("CompleteMarketingCampaign", id)
  elseif c == "TIER" and tonumber(a[4]) then return call("ChangeTierForMarketingCampaign", id, tonumber(a[4]))
  elseif c == "RENEW" then return call("SetAutoRenewState", id, a[4] == "1") end
  return "REFUSED|MARKET|" .. tostring(c)
end
M.Market = function()   -- for the tests
  local r = {}
  for id, t in pairs(mk and mk:GetCurrentCampaigns() or {}) do r[#r + 1] = id:sub(1, 8) .. ":" .. tostring(t.nMarketingTier) .. ":" .. tostring(t.bAutoRenew) end
  table.sort(r)
  return #r .. " " .. table.concat(r, " ")
end

---------------------------------------------------------------- wild territories
-- A territory comes with its herd, whose animals get an identity in this game only: the zoo is shared once it is placed or removed.
local tWild = {}
for _, sFn in ipairs({ "CommitWildTerritoryPreview", "DeleteWildTerritory" }) do
  local prev = W.wildterritory and W.wildterritory[sFn]
  if type(prev) == "function" then
    tWild[sFn] = prev
    rawset(W.wildterritory, sFn, function(self, ...)
      if MPZ.Link and MPZ.Link.ShareZoo then pcall(MPZ.Link.ShareZoo, "wild territory (" .. sFn .. ")") end
      return prev(self, ...)
    end)
  end
end
---------------------------------------------------------------- challenges
local CM
do local ok, m = pcall(require, "Components.ChallengeManager") if ok and type(m) == "table" then CM = m else L("no challenge manager: " .. tostring(m)) end end
local cm                  -- the zoo's own manager, seen at its first Advance
local tGone = {}          -- guest: challenges the player closed here, until the host's list no longer has them
local tMine = {}          -- guest: the host's challenges shown here
if CM then
  for _, k in ipairs({ "Advance", "GenerateChallenge", "_AwardOrDiscardChallenge" }) do M.tPrev["CM:" .. k] = CM[k] end
  rawset(CM, "Advance", function(self, ...) cm = self return M.tPrev["CM:Advance"](self, ...) end)
  if MPZ.sCoopPeer then
    rawset(CM, "GenerateChallenge", function() end)
    -- called here when a challenge fails in this game: the host decides that. The panel's buttons keep the game's own function
    -- (it took it when the zoo was loaded), so a click still closes the challenge here, and Watch() tells the host.
    rawset(CM, "_AwardOrDiscardChallenge", function() end)
  end
end
local function list()
  local t = {}
  for n, o in pairs(cm.tChallenges or {}) do t[#t + 1] = { n = n, s = o._NAME, c = o:IsComplete() and true or false, d = o:GetSave() } end
  table.sort(t, function(x, y) return x.n < y.n end)
  return t
end
local function shape(t) local r = {} for i, x in ipairs(t) do r[i] = x.n .. x.s .. tostring(x.c) end return table.concat(r, ";") end
M.Challenges = function() if not cm then return "not seen yet" end return shape(list()) end
local function show(x, tSave)
  local oType = (cm.tChallengeTypes or {})[x.s]
  if not oType or type(tSave) ~= "table" then return false end
  local o = oType:new()
  o:Init(cm.tWorldAPIs, cm.tWorldEnvironment, tSave)
  cm.nNextChallengeID = x.n
  cm:_AddChallenge(o)
  return true
end
local function hide(n) local o = cm.tChallenges[n] cm:_RemoveChallenge(n) if o then pcall(o.Shutdown, o) end end
MPZ.Coop.H.CHAL = function(a)
  M.nRecv = M.nRecv + 1
  if a[2] == "CLAIM" and not MPZ.sCoopPeer then
    local n = tonumber(a[3])
    if not cm or not n or not cm.tChallenges[n] then return "OK|CHAL|over already" end
    M.tPrev["CM:_AwardOrDiscardChallenge"](cm, n)
    pcall(cm._UpdateChallengesUI, cm)
    M.sLast = nil   -- the new list goes out at once
    return "OK|CHAL|CLAIM"
  elseif a[2] == "LIST" and MPZ.sCoopPeer then
    if not cm or not cm.bEnabled or cm.tChallengeCoolDownTimers == nil then return "OK|CHAL|not here" end
    M.Watch()
    local ok, t = pcall(MPZ.CoopSer.deser, table.concat(a, "|", 3), 1)
    if not ok or type(t) ~= "table" then return "REFUSED|CHAL|text" end
    local tHost, bChanged = {}, false
    for _, x in ipairs(t) do if type(x) == "table" and math.type(x.n) == "integer" and type(x.s) == "string" then tHost[x.n] = x end end
    for n in pairs(tGone) do if not tHost[n] then tGone[n] = nil end end
    local tHere = {}
    for n in pairs(cm.tChallenges) do tHere[#tHere + 1] = n end
    for _, n in ipairs(tHere) do
      local x, o = tHost[n], cm.tChallenges[n]
      if not x or x.s ~= o._NAME or x.c ~= (o:IsComplete() and true or false) then hide(n) bChanged = true end
    end
    for _, x in ipairs(t) do
      if tHost[x.n] and not cm.tChallenges[x.n] and not tGone[x.n] then
        local okS, r = pcall(show, x, x.d)
        if not okS then L("challenge " .. tostring(x.s) .. " not shown: " .. tostring(r)) end
        bChanged = true
      end
    end
    tMine = {}
    for n in pairs(cm.tChallenges) do tMine[n] = true end
    if bChanged then pcall(cm._UpdateChallengesUI, cm) end
    return "OK|CHAL"
  end
  return "REFUSED|CHAL|" .. tostring(a[2])
end
-- guest: a challenge that is no longer shown here was closed by this player (reward or discard)
M.Watch = function()
  if not cm or not cm.tChallenges then return end
  for n in pairs(tMine) do if not cm.tChallenges[n] then tMine[n] = nil tGone[n] = true send("CHAL|CLAIM|" .. n) end end
end
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local tNext, tFull = 0, 0
  while MPZ.nGameGen == nGen do
    local t = api.time.GetTotalTimeUnscaled()
    if t >= tNext and cm and cm.bEnabled and not MPZ.bFrozen then
      tNext = t + 1
      local ok, err = pcall(function()
        if MPZ.sCoopPeer then M.Watch()
        else
          local l = list()
          local s = shape(l)
          if s ~= M.sLast or t >= tFull then M.sLast, tFull = s, t + 30 MPZ.Coop.N.send("CHAL|LIST|" .. MPZ.CoopSer.ser(l)) end
        end
      end)
      if not ok and M.sErr ~= err then M.sErr = err L("challenge error " .. tostring(err)) end
    end
    if api.task.YieldFrame() then return end
  end
end)
M.Uninstall = function()
  MPZ.nGameGen = MPZ.nGameGen + 1
  for k, p in pairs(M.tPrev) do
    if type(p) == "table" then rawset(mk, k, p.raw) else rawset(CM, k:sub(4), p) end
  end
  for k, p in pairs(tWild) do rawset(W.wildterritory, k, p) end
  MPZ.Coop.H.MARKET, MPZ.Coop.H.CHAL = nil, nil
end
return "gamesync ready, marketing=" .. tostring(mk ~= nil) .. " challenges=" .. tostring(CM ~= nil)
