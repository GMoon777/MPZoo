-- The settings of a placed part: colours, text and font of a sign, animal memorial, light, pose, shop front, seats, targets.
-- In the game they are all calls on the part's edit object, made between StartEditingPart_Scenery and the commit of the change:
--   object:SetColour(tag, colour), object:ResetCustomisation(tag)            (also on a composite object: all of its parts)
--   <api>:<function>(object, ...)                                            (the closed list below)
-- They are kept with the edited part (coop.lua's record p) and travel at the end of its PLACE or MOVE message, so that a part arrives
-- with its settings and one undo takes everything back:   ...|part ids|settings
-- Files of the player (own pictures and sounds) are not sent: they do not exist on the other PCs.
if MPZ.PartSet and MPZ.PartSet.Uninstall then pcall(MPZ.PartSet.Uninstall) end
local W = api.world.GetWorldAPIs()
local M = { tPrev = {}, nSent = 0, nApplied = 0 }
MPZ.PartSet = M
local ser, deser = MPZ.CoopSer.ser, MPZ.CoopSer.deser
local function L(s) MPZ.log("PART " .. tostring(s)) end
local weakK = { __mode = "k" }
local tPartOf = setmetatable({}, weakK)      -- edit object -> coop.lua's record of that part
local tMembers = setmetatable({}, weakK)     -- composite object -> its parts' edit objects
-- "v": plain values. "p": the second argument is a part id, "e": an entity (named by its place), "t": advert targets.
-- bList: every call counts, in order; otherwise the last one replaces the others (the key says which: the first argument with nKey).
local tApi = {
  scenery_signage = { SetTextOnSign = {}, SetFontOnSign = {}, SetAnimalMemorialDedication = {}, SetAnimalMemorialName = {}, SetAnimalMemorialSpecies = {},
    SetAnimalMemorialGender = {}, SetAnimalMemorialAgeStatus = {}, SetAnimalMemorialAge = {}, SetAnimalMemorialDateOfDeath = {}, SetAnimalMemorialCauseOfDeath = {} },
  scenery_lights = { SetLightState = {} },
  scenery_exhibits = { SetSpawnerPoseName = {} },
  scenery = { SetPartSwapperSelectedPrefab = { bKey = true } },
  facilities = { SetPerkOnStaffBuildingMoveObject = {} },
  scenery_guests = { SetUseSeatingOnly = {}, AddSeatingArea = { sKind = "p", bList = true }, RemoveSeatingArea = { sKind = "p", bList = true }, SetAdvertTargetData = { sKind = "t" },
    SetVistaPointFocusEntityID = { sKind = "e" }, SetVistaPointFocusSceneryPart = { sKind = "p" }, RemoveVistaPointFocusSceneryPart = {} },
}
local function remember(p, sKey, v, bList)
  p.tSets = p.tSets or {}
  if not bList then for i, x in ipairs(p.tSets) do if x.sKey == sKey then table.remove(p.tSets, i) break end end end
  p.tSets[#p.tSets + 1] = { sKey = sKey, v = v }
end
-- the parts an edit object stands for: itself, or the members of a composite
local function parts(obj)
  if tPartOf[obj] then return { tPartOf[obj] } end
  local r = {}
  for _, o in ipairs(tMembers[obj] or {}) do if tPartOf[o] then r[#r + 1] = tPartOf[o] end end
  return r
end
M.Started = function(p, pReal) if p.obj ~= nil then tPartOf[p.obj] = pReal or p end end
M.Joined = function(comp, tObjs)
  local t = tMembers[comp] or {}
  for _, o in pairs(type(tObjs) == "table" and tObjs or {}) do t[#t + 1] = o end
  tMembers[comp] = t
end
-- object methods: the metatable is wrapped once for the whole run of the game, as in coop.lua
MPZ.tPartCb = MPZ.tPartCb or {}
local C = MPZ.tPartCb
C.method = function(obj, sFn, sTag, v, x)
  if x ~= nil then return end   -- the game's debug form, with a pattern
  for _, p in ipairs(parts(obj)) do
    remember(p, "colour:" .. tostring(sTag), sFn == "SetColour" and { "SetColour", sTag, v } or { "ResetCustomisation", sTag })
  end
end
M.Hook = function(obj)
  local mt = getmetatable(obj)
  if type(mt) ~= "table" or rawget(mt, "MPZ_PART_HOOK") then return end
  rawset(mt, "MPZ_PART_HOOK", true)
  for _, sFn in ipairs({ "SetColour", "ResetCustomisation" }) do
    local f = rawget(mt, sFn)
    if type(f) == "function" then
      rawset(mt, sFn, function(self, sTag, v, x, ...)
        if C.method then local ok, err = pcall(C.method, self, sFn, sTag, v, x) if not ok then MPZ.log("PART record error " .. tostring(err)) end end
        return f(self, sTag, v, x, ...)
      end)
    else L("no method " .. sFn .. " on this object") end
  end
end
local function entKey(e) return MPZ.SetSync and MPZ.SetSync.Key and MPZ.SetSync.Key(e) end
local function entFind(s) return MPZ.SetSync and MPZ.SetSync.Find and MPZ.SetSync.Find(s) end
for sApi, t in pairs(tApi) do
  local o = W[sApi]
  for sFn, d in pairs(t) do
    local prev = o and o[sFn]
    if type(prev) == "function" then
      M.tPrev[sApi .. ":" .. sFn] = prev
      rawset(o, sFn, function(self, obj, ...)
        local ok, err = pcall(function(n, ...)
          local tP = type(obj) ~= "number" and obj ~= nil and parts(obj) or {}
          if #tP == 0 then return end
          local a = { ... }
          if d.sKind == "p" then a = { { p = a[1] } }
          elseif d.sKind == "e" then local k = entKey(a[1]) if not k then L("NOT SENT " .. sFn .. ": no place for " .. tostring(a[1])) return end a = { { e = k } }
          elseif d.sKind == "t" then
            local r, G = {}, W.scenery_guests
            for _, x in ipairs(a[1] or {}) do
              if x.nTargetType == G.AdvertTarget_Shop or x.nTargetType == G.AdvertTarget_Exhibit then r[#r + 1] = { n = x.nTargetType, p = x.nTargetID }
              else local k = entKey(x.nTargetID) if k then r[#r + 1] = { n = x.nTargetType, e = k } else L("NOT SENT: an advert target has no place") end end
            end
            a = { r }
          end
          for _, p in ipairs(tP) do remember(p, sApi .. ":" .. sFn .. (d.bKey and ":" .. tostring(a[1]) or ""), { sApi, sFn, n, a }, d.bList) end
        end, select("#", ...), ...)
        if not ok then L("record error " .. sFn .. " " .. tostring(err)) end
        return prev(self, obj, ...)
      end)
    end
  end
end
-- the colours a copied part has: the copy is placed from its name, so they must travel with it
local function flexi(nPart)
  local set = W.scenery:CreateBuildingPartSet()
  local t
  local ok, err = pcall(function() set:Add(nPart) t = W.scenery_flexicolour:GetFlexiColourForPartSet(set) end)
  if not ok then return nil, err end
  return t
end
local tLinked = {}
local tHist, tHistOrder = {}, {}   -- name of a change -> { [part] = { its settings before, after } }: an undo gives them back
local tById = {}   -- the last settings of each part changed in this session, whoever changed it
M.Keep = function(id, tSets)
  if type(id) ~= "number" or not tSets then return end
  local q = { tSets = {} }   -- (a list of its own: the one of before is kept with the change)
  for i, x in ipairs(tById[id] or {}) do q.tSets[i] = x end
  for _, x in ipairs(tSets) do
    remember(q, x.sKey, x.v, x.sKey:find("SeatingArea", 1, true) ~= nil)
    if x.sKey:find("SeatingArea", 1, true) or x.sKey:find("VistaPoint", 1, true) or x.sKey:find("Spawner", 1, true) then
      tLinked[id] = true
      local a = type(x.v[4]) == "table" and x.v[4][1]
      if type(a) == "table" and type(a.p) == "number" then tLinked[a.p] = true end
    end
  end
  local sKey = MPZ.Coop and MPZ.Coop.KeyNow and MPZ.Coop.KeyNow()
  if sKey then
    if not tHist[sKey] then
      tHist[sKey] = {} tHistOrder[#tHistOrder + 1] = sKey
      if #tHistOrder > 200 then tHist[table.remove(tHistOrder, 1)] = nil end
    end
    local h = tHist[sKey][id] or { tById[id] }
    h[2] = q.tSets
    tHist[sKey][id] = h
  end
  tById[id] = q.tSets
end
-- these changes were undone, or done again: the parts have the settings of before, or of after (the pose or the kind of a part cannot be read)
M.Back = function(sDone, tKeys)
  for n = 1, #(tKeys or {}) do
    local h = tHist[tKeys[sDone == "REDO" and n or #tKeys + 1 - n]]
    for id, x in pairs(h or {}) do tById[id] = x[sDone == "REDO" and 2 or 1] end
  end
end
-- a part tied to another one (the seats of a talk point, what a view point looks at): built again from its description, it would not be
M.Linked = function(id, s) return tLinked[id] == true or tostring(s):find("TalkPoint", 1, true) ~= nil or tostring(s):find("VistaPoint", 1, true) ~= nil end
M.FromCopy = function(p, nPart)
  -- (first what was last told of it, then what the game says it has now: an undo changes the one and not the other)
  for _, x in ipairs(tById[nPart] or {}) do if not x.sKey:find("SeatingArea", 1, true) then remember(p, x.sKey, x.v) end end
  pcall(function()   -- a sign or a light of the loaded zoo
    local S, G = W.scenery, W.scenery_signage
    if S:IsSignPart(nPart) then
      remember(p, "scenery_signage:SetTextOnSign", { "scenery_signage", "SetTextOnSign", 1, { G:GetTextOnSign(nPart) } })
      remember(p, "scenery_signage:SetFontOnSign", { "scenery_signage", "SetFontOnSign", 1, { G:GetFontOnSign(nPart) } })
    end
    if S:IsLightPart(nPart) then remember(p, "scenery_lights:SetLightState", { "scenery_lights", "SetLightState", 1, { W.scenery_lights:GetLightState(nPart) } }) end
  end)
  local t, err = flexi(nPart)
  if not t then if not M.bSaidCopy then M.bSaidCopy = true L("colours of a copied part not read: " .. tostring(err)) end return end
  for sTag, tUses in pairs(t) do
    for _, u in pairs(tUses) do if not u.bIsPattern and u.vColour then remember(p, "colour:" .. tostring(sTag), { "SetColour", sTag, u.vColour }) break end end
  end
end
-- what goes at the end of the part's message ("" when it has no setting); pid marks the part ids for each peer
M.Text = function(p, pid)
  if not p.tSets or #p.tSets == 0 then return "" end
  pcall(function() M.Keep(p.obj:GetPlacementPartID(), p.tSets) end)
  local tIds, t = {}, {}
  local function ref(x) if type(x) == "table" and type(x.p) == "number" then tIds[#tIds + 1] = pid(x.p) return { r = #tIds } end return x end
  for i, x in ipairs(p.tSets) do
    local v = x.v
    if type(v[4]) == "table" then
      local a = {}
      for k, y in pairs(v[4]) do
        if type(y) == "table" and y.p == nil and y.e == nil then local r = {} for j, z in ipairs(y) do local q = ref(z) if q ~= z then q.n = z.n end r[j] = q end a[k] = r else a[k] = ref(y) end
      end
      v = { v[1], v[2], v[3], a }
    end
    t[i] = v
  end
  M.nSent = M.nSent + 1
  return "|" .. table.concat(tIds, ",") .. "|" .. ser(t)
end
-- the same settings, made on this game's edit object before the change is committed. Only what the lists above name is ever called.
local tKind = { scenery_lights = "IsLightPart", scenery_signage = "IsSignPart" }
local function fits(obj, sApi, sFn)
  local sIs = tKind[sApi]
  if not sIs or sFn:find("Memorial", 1, true) then return true end
  local id = obj:GetPlacementPartID()
  if not MPZ.Coop.Exists(id) then return true end   -- a part being placed: its name was checked, and it comes from the same kind of part
  return W.scenery[sIs](W.scenery, id) and true or false
end
M.Apply = function(obj, sIds, sSets)
  if not sSets or sSets == "" then return 0 end
  local tIds, t = {}, deser(sSets, 1)
  for s in (sIds or ""):gmatch("[^,]+") do tIds[#tIds + 1] = tonumber(s) end
  if type(t) ~= "table" then return 0 end
  local n = 0
  local function back(x)
    if type(x) ~= "table" then return x end
    if x.r then local id = tIds[x.r] return MPZ.Coop.Exists(id) and id or nil, true end
    if x.e then return entFind(x.e), true end
    return x
  end
  for _, v in ipairs(t) do
    local ok, err = pcall(function()
      if v[1] == "SetColour" and v[3] ~= nil then obj:SetColour(v[2], v[3]) n = n + 1
      elseif v[1] == "ResetCustomisation" then obj:ResetCustomisation(v[2]) n = n + 1
      else
        local d = tApi[v[1]] and tApi[v[1]][v[2]]
        local f = d and M.tPrev[v[1] .. ":" .. v[2]]
        -- a sign's function on what is not a sign crashes the game (seen with a light, 22/12/2026)
        if f and not fits(obj, v[1], v[2]) then L("not applied, wrong kind of part: " .. v[2]) return end
        if not f then L("refused: " .. tostring(v[1]) .. ":" .. tostring(v[2])) return end
        local a, nArgs = type(v[4]) == "table" and v[4] or {}, math.min(tonumber(v[3]) or 0, 8)
        if d.sKind == "t" then
          local r = {}
          for _, x in ipairs(a[1] or {}) do local y = back(x) if y then r[#r + 1] = { nTargetType = x.n, nTargetID = y } end end
          f(W[v[1]], obj, r)
        else
          local b = {}
          for i = 1, nArgs do local y, bRef = back(a[i]) if bRef and y == nil then L("not applied, unknown target: " .. v[2]) return end b[i] = y end
          f(W[v[1]], obj, table.unpack(b, 1, nArgs))
        end
        n = n + 1
      end
    end)
    if not ok then L("apply error " .. tostring(v[2]) .. " " .. tostring(err)) end
  end
  M.nApplied = M.nApplied + n
  pcall(function()   -- kept for a copy made here later, with this game's ids
    local r = {}
    for _, v in ipairs(t) do
      if v[1] == "SetColour" or v[1] == "ResetCustomisation" then r[#r + 1] = { sKey = "colour:" .. tostring(v[2]), v = v }
      elseif tApi[v[1]] and tApi[v[1]][v[2]] and not tApi[v[1]][v[2]].sKind then r[#r + 1] = { sKey = v[1] .. ":" .. v[2] .. (tApi[v[1]][v[2]].bKey and ":" .. tostring(v[4] and v[4][1]) or ""), v = v } end
    end
    M.Keep(obj:GetPlacementPartID(), r)
  end)
  return n
end
M.Uninstall = function()
  for sName, prev in pairs(M.tPrev) do local sApi, sFn = sName:match("([^:]+):(.+)") rawset(W[sApi], sFn, prev) end
  C.method = nil
end
local n = 0 for _ in pairs(M.tPrev) do n = n + 1 end
return "partset ready, " .. n .. " functions"
