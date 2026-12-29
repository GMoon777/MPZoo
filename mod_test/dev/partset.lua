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
  if p.sKind == "MOVE" and not p.tSets0 and M.FromCopy then
    p.tSets0 = {}
    local q = {} pcall(function() M.FromCopy(q, p.obj:GetPlacementPartID()) end)
    p.tSets0 = q.tSets or {}
  end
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
local tNow = {}   -- part -> { its settings before, after }: changed since the last step for undo
local tById = {}   -- the last settings of each part changed in this session, whoever changed it
M.Keep = function(id, tSets)
  if type(id) ~= "number" or id < 0 or not tSets then return end
  local q = { tSets = {} }   -- (a list of its own: the one of before is kept with the change)
  for i, x in ipairs(tById[id] or {}) do q.tSets[i] = x end
  for _, x in ipairs(tSets) do remember(q, x.sKey, x.v, x.sKey:find("SeatingArea", 1, true) ~= nil) end
  local h = tNow[id]
  if h then h[2] = q.tSets else tNow[id] = { tById[id] or false, q.tSets } end
  tById[id] = q.tSets
end
-- A step taken back, or made again: its parts have the settings of before, or of after (the game cannot be asked for the pose or the kind of a part;
-- dkdknight, 0.5.12). The step keeps what Changed gives (coop.lua).
M.Changed = function() local t = tNow tNow = {} return next(t) ~= nil and t or nil end
M.Undone = function(tSets, bUndo) for id, h in pairs(tSets) do tById[id] = h[bUndo and 1 or 2] or nil end end
M.FromCopy = function(p, nPart)
  -- (first what was last told of it, then what the game says it has now)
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
-- THE COLOUR THE GAME REMEMBERS. For each kind of part it keeps the last colour used on it, and gives it to every new part of that kind when its preview is
-- shown, over whatever was set before (measured 27/12/2026: four rocks of four colours all came out in the colour used last in that game). So a new
-- part's colours are read here while it is shown, those this player never chose too, and at the others they are set once their preview is shown.
local function sameColour(a, b)
  if a == nil or b == nil then return a == b end
  if a == b then return true end
  local ok, r = pcall(function() return math.abs(a:GetX() - b:GetX()) + math.abs(a:GetY() - b:GetY()) + math.abs(a:GetZ() - b:GetZ()) < 0.003 end)
  return ok and r
end
-- (read only once the game has finished its picture of the part, and never by a number that is none: asked about the copies of a group before that, the
-- host's game most likely stopped)
local function shown(obj)
  local id = obj:GetPlacementPartID()
  if type(id) ~= "number" or id <= 0 or id >= 0xffffffff or W.scenery_puppets:HasPartsRequiringUpdate() == true then return {} end
  return flexi(id) or {}
end
M.Look = function(obj)   -- the colours it is shown in: tag -> its colour, or false for the usual one
  local t = {}
  for sTag, tUses in pairs(shown(obj)) do
    for _, u in pairs(tUses) do if not u.bIsPattern and u.vColour then t[sTag] = not sameColour(u.vColour, u.vDefaultColour) and u.vColour break end end
  end
  return t
end
M.Shown = function(p, tLook)   -- a part this player places, just before it is made (tLook: it is not shown now, but was, like that)
  local tHas = {}
  for _, x in ipairs(p.tSets or {}) do tHas[x.sKey] = true end
  local t = tLook or M.Look(p.obj)
  if not tLook then M.Mine(p.sName, t) end
  for sTag, v in pairs(t) do
    local sKey = "colour:" .. tostring(sTag)
    if v or tHas[sKey] then remember(p, sKey, v and { "SetColour", sTag, v } or { "ResetCustomisation", sTag }) end
  end
end
local function put(obj, sTag, v) if v then obj:SetColour(sTag, v) else obj:ResetCustomisation(sTag) end end
-- A colour given to another player's part here is the one this game remembers from then on: this player's next part of that kind would have it. What was
-- remembered before is kept in tLent (tag, the colour now, this player's own, the kind of part), and given back to that next part. Which parts share a
-- colour is the game's to know: leaf_03 to leaf_05 do. A colour it shows tells that it is the one, the usual one says nothing: only parts so named.
-- One note for each tag and kind: { sTag, vOwn: this player's own, vNow: what the game remembers now, tKin: the kinds of part it was seen on }. (A note for
-- every part of a message lost the own colour, since all of a message are shown before the first is coloured, and old notes that nobody
-- cleared changed a colour the player had just chosen: 5 of 33 in the real game, 29/12/2026.)
M.tLent, M.tMine, M.tGiven = {}, {}, {}
local function family(s) return (tostring(s):gsub("[%d_]+$", "")) end
local function note(sTag, sKin) for i, x in ipairs(M.tLent) do if x.sTag == sTag and x.tKin[sKin] then return x, i end end end
-- (a kind that shares its colour with one that has a note: the colour it shows tells so, unless this player used that one here)
local function shared(sTag, sKin, v)
  if not v or sameColour(M.tMine[sTag .. "|" .. sKin] or nil, v) then return nil end
  for i, x in ipairs(M.tLent) do if x.sTag == sTag and sameColour(x.vNow or nil, v) then return x, i end end
end
local function drop(x) for i, y in ipairs(M.tLent) do if x == y then table.remove(M.tLent, i) return end end end
M.Colours = function(obj, sSets, sName)   -- a new part of another player, its preview shown: the colours of its message, and the usual one for all the rest
  local t, tHas = sSets and sSets ~= "" and deser(sSets, 1) or nil, {}
  for _, v in ipairs(type(t) == "table" and t or {}) do
    if v[1] == "SetColour" and v[3] ~= nil then tHas[v[2]] = v[3] elseif v[1] == "ResetCustomisation" then tHas[v[2]] = false end
  end
  local tWas, sKin = M.Look(obj), family(sName)
  for sTag, v in pairs(tHas) do put(obj, sTag, v) end
  for sTag, v in pairs(tWas) do if v and tHas[sTag] == nil then put(obj, sTag, false) M.nUsual = (M.nUsual or 0) + 1 end end
  for sTag, v in pairs(M.Look(obj)) do
    local vWas = tWas[sTag] or false
    if tHas[sTag] ~= nil or vWas then   -- (else nothing was put on it: the game remembers what it did)
      local x = note(sTag, sKin)
      if not x then x = shared(sTag, sKin, vWas) if x then x.tKin[sKin] = true end end
      if x then x.vNow = v if sameColour(v or nil, x.vOwn or nil) then drop(x) end
      elseif not sameColour(v or nil, vWas or nil) then
        M.tLent[#M.tLent + 1] = { sTag = sTag, vNow = v, vOwn = vWas, tKin = { [sKin] = true } }
        if #M.tLent > 200 then table.remove(M.tLent, 1) end
      end
    end
  end
end
M.Own = function(p)   -- a new part of this player, shown for the first time
  local nAt = MPZ.nTicks or 0
  if #M.tLent == 0 and M.tGiven.nAt ~= nAt then return end
  if M.tGiven.nAt ~= nAt then M.tGiven = { nAt = nAt } end
  local tHas, sKin = {}, family(p.sName)
  for _, x in ipairs(p.tSets or {}) do tHas[x.sKey] = true end
  for sTag, v in pairs(M.Look(p.obj)) do
    local x = note(sTag, sKin) or shared(sTag, sKin, v)
    if x then
      drop(x)   -- (given back now, or this player has chosen another one meanwhile)
      M.tGiven[#M.tGiven + 1] = x
      x.tKin[sKin] = true
    else   -- (several parts at once are all shown before the first gets its colour back)
      for _, y in ipairs(M.tGiven) do if y.sTag == sTag and y.tKin[sKin] then x = y end end
    end
    if x and sameColour(v or nil, x.vNow or nil) and not tHas["colour:" .. tostring(sTag)] then put(p.obj, sTag, x.vOwn) end
  end
end
-- what this player's part was made in. Whether the game remembers it now is not certain: a piece in hand that was shown again after another player's part
-- kept its colour, and the game that other one's. So the note stays, with the new own colour; it ends when the two are the same, or at the next part.
M.Mine = function(sName, tLook)
  local sKin = family(sName)
  for sTag, v in pairs(tLook) do
    M.tMine[sTag .. "|" .. sKin] = v
    local x = note(sTag, sKin)
    if x then x.vOwn = v if sameColour(v or nil, x.vNow or nil) then drop(x) end end
  end
end
M.Back = function(obj, tLook)   -- the part in hand, shown again after another player's change: in the colours it had
  for sTag, v in pairs(M.Look(obj)) do local w = tLook[sTag] if w ~= nil and not sameColour(v or nil, w or nil) then put(obj, sTag, w) end end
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
-- The settings a changed part had before, as text (nil: one of them is not known). Read when the first one is changed, and only those that are changed.
M.Before = function(p, id, pid)
  local tOld = {}
  for _, x in ipairs(p.tSets0 or {}) do tOld[x.sKey] = x.v end
  local q = { tSets = {}, obj = { GetPlacementPartID = function() return -1 end } }
  for _, x in ipairs(p.tSets) do
    local v = tOld[x.sKey]
    if not v and x.sKey:sub(1, 7) == "colour:" then v = { "ResetCustomisation", x.v[2] } end
    if not v then return nil end
    remember(q, x.sKey, v)
  end
  return M.Text(q, pid)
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
