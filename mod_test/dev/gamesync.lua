-- Marketing campaigns and wild territories.
--   MARKET|START|animal guid|campaign|tier|slot   MARKET|CANCEL|id   MARKET|DONE|id   MARKET|TIER|id|tier   MARKET|RENEW|id|0/1
-- A campaign's id holds the GUID of its animal: the same in every game.
-- The zoo challenges need nothing: this version of the game ships with none (Components.ChallengeManager has empty lists).
if MPZ.GameSync and MPZ.GameSync.Uninstall then pcall(MPZ.GameSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local A = W.animals
local M = { tPrev = {}, nSent = 0, nRecv = 0 }
MPZ.GameSync = M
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
      local K = MPZ.Link
      local sWho = K and K.ArrivalsTaken and K.ArrivalsTaken()
      if sWho then
        if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, sWho .. " fait venir des animaux en ce moment : réessayez dans une minute ou deux.", sWho .. " is bringing animals right now: try again in a minute or two.", true) end
        return
      end
      if K and K.ShareZoo then pcall(K.ShareZoo, "wild territory (" .. sFn .. ")") end
      return prev(self, ...)
    end)
  end
end
M.Uninstall = function()
  for k, p in pairs(M.tPrev) do rawset(mk, k, p.raw) end
  for k, p in pairs(tWild) do rawset(W.wildterritory, k, p) end
  MPZ.Coop.H.MARKET = nil
end
return "gamesync ready, marketing=" .. tostring(mk ~= nil)
