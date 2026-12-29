-- Co-op prototype, scenery only: sends the local player's committed build actions to the peer
-- and applies the peer's actions in the running zoo. Loopback TCP, text frames "CMD|a|b|...".
if MPZ.bCoop then return "coop already started" end
-- the link functions come from boot.lua (MPZ.N, one library for everything)
local N = {}
for k, f in pairs(MPZ.N) do N[k] = f end
local Vector3, TransformQ, Quaternion = require("Vector3"), require("TransformQ"), require("Quaternion")
local select, rawget, rawset, getmetatable, pcall, tostring, type, tonumber = select, rawget, rawset, getmetatable, pcall, tostring, type, tonumber
local function L(s) MPZ.log("COOP " .. tostring(s)) end
local function f9(x) return string.format("%.9g", x) end
local bStop = false   -- true once the session is over: every task of this file ends then
local function wait(fn) while not fn() do coroutine.yield() end end
local PL = api.world.GetWorldAPIs().placement
-- id -> resource name of every placed part
local function snapshot() local t, n = {}, 0 for id = 1, 30000 do local s = PL:GetPartResourceName(id) if s then t[id] = s n = id end end return t, n end
local _, nBase = snapshot()
local TRF = api.world.GetWorldAPIs().transform
local tDestroyed = setmetatable({}, { __mode = "k" })
local tLastRay = {}
local bRemote = false   -- true while a peer action is being applied (so it is not sent back)

---------------------------------------------------------------- outgoing: record local actions
local weakK = { __mode = "k" }
local tHier, tOwner = setmetatable({}, weakK), setmetatable({}, weakK)
local tWant = { CreateNewPart = true, CloneExistingPart = true, EditExistingPart = true, DestroyExistingPart = true,
  EditExistingParts = true, CloneExistingParts = true, DestroyExistingParts = true, StartEditingPart_Scenery = true, StartEditingParts_Scenery = true, GetFullUndoChangeList = true, AddBlueprintToCompositeObject = true, GetOngoingPartEdit_Scenery = true, StartEditingPart_Group = true, GetTerrainEditOperation = true }
local tOpOf = setmetatable({}, weakK)   -- terrain edit operation of a hierarchy -> its record (the paint brushes are given that)
local sLastBlueprint
local function started(rec, p, obj)   -- a part's edit object, for its place and its settings (partset.lua)
  p.obj = obj rec.tObjs[#rec.tObjs + 1] = p
  local PS = MPZ.PartSet
  if PS then PS.Hook(obj) PS.Started(p) if p.nFrom then PS.FromCopy(p, p.nFrom) end end
  if p.sKind == "MOVE" and MPZ.tCoopCb.was then pcall(MPZ.tCoopCb.was, rec, p, obj) end
end
local function onCall(rec, name, a1, r1, r2)
  if name == "GetFullUndoChangeList" then if r1 ~= nil then tOwner[r1] = rec end
  elseif name == "GetTerrainEditOperation" then if r1 ~= nil then tOpOf[r1] = rec end
  elseif name == "CreateNewPart" then rec.tPending[r1] = { sKind = "PLACE", sName = a1 }
  elseif name == "CloneExistingPart" then
    rec.tPending[r1] = { sKind = "PLACE", sName = api.world.GetWorldAPIs().placement:GetPartPresentedResourceName(a1), nFrom = a1 }
  elseif name == "EditExistingPart" then rec.tPending[r1] = { sKind = "MOVE" } rec.tIds[a1] = true
  elseif name == "DestroyExistingPart" then
    rec.tDel[#rec.tDel + 1] = a1 rec.tDelName[a1] = PL:GetPartResourceName(a1)
    rec.tGoing = rec.tGoing or {} if r1 ~= nil then rec.tGoing[r1] = true end
  elseif name == "DestroyExistingParts" then
    local ok, ids = pcall(function() return a1:GetPartIDCollection() end)
    if ok and type(ids) == "table" then for _, id in pairs(ids) do rec.tDel[#rec.tDel + 1] = id rec.tDelName[id] = PL:GetPartResourceName(id) end
      rec.tGoing = rec.tGoing or {} for _, c in pairs(type(r1) == "table" and r1 or {}) do rec.tGoing[c] = true end
    else rec.tDel[#rec.tDel + 1] = "?" .. tostring(ids) end
  elseif name == "AddBlueprintToCompositeObject" then
    rec.tBlueprint = { obj = a1, sPath = sLastBlueprint }
    -- (its movement is followed from here, as for path chunks and rides: see HD.bpOnce)
    if MPZ.tCoopCb.chunkBase then local ok, err = pcall(function() MPZ.tCoopCb.chunkBase(a1, getmetatable(a1)) end) if not ok then L("blueprint: movement not followed: " .. tostring(err)) end end
  elseif name == "StartEditingPart_Scenery" then
    local p = rec.tPending[a1]
    if p and r1 ~= nil then started(rec, p, r1)
    elseif r1 ~= nil and rec.tGoing and rec.tGoing[a1] and MPZ.tCoopCb.was then pcall(MPZ.tCoopCb.was, rec, nil, r1) end
  -- a selection of several parts, the brush: lists of objects, in the same order
  elseif name == "EditExistingParts" then
    local okI, ids = pcall(function() return a1:GetPartIDCollection() end)
    if okI and type(ids) == "table" then for _, id in pairs(ids) do rec.tIds[id] = true end end
    for _, c in pairs(type(r1) == "table" and r1 or {}) do rec.tPending[c] = { sKind = "MOVE" } end
  elseif name == "CloneExistingParts" then
    for _, c in pairs(type(r1) == "table" and r1 or {}) do
      rec.tPending[c] = { sKind = "PLACE", bClone = true, tFrom = type(r2) == "table" and r2 or nil }   -- (r2: copy -> the part it is a copy of)
    end
  elseif name == "StartEditingParts_Scenery" then
    for i, c in pairs(type(a1) == "table" and a1 or {}) do
      local p, o = rec.tPending[c], type(r1) == "table" and r1[i] or nil
      -- What a copy looks like is read on its original, as for a single part. It was read on the copy, when it was placed: a part that is not in the zoo
      -- yet, and the game most likely stopped there when the host copied four (27/12/2026, a table looked up with the number -1).
      if p and p.tFrom and o ~= nil then
        local ok, id = pcall(function() return o:GetPlacementPartID() end)
        local nFrom = ok and p.tFrom[id] or p.tFrom[c]
        if type(nFrom) == "number" and nFrom ~= id then
          local sName = PL:GetPartPresentedResourceName(nFrom)
          if type(sName) == "string" then p.nFrom, p.sName = nFrom, sName end
        end
        p.tFrom = nil
      end
      if p and o ~= nil then started(rec, p, o)
      elseif o ~= nil and rec.tGoing and rec.tGoing[c] and MPZ.tCoopCb.was then pcall(MPZ.tCoopCb.was, rec, nil, o) end
    end
  elseif name == "StartEditingPart_Group" then rec.bGroup = true   -- the name or the list of a group: nothing anybody sees
  elseif name == "GetOngoingPartEdit_Scenery" then
    if r1 ~= nil and MPZ.PartSet then for _, p in ipairs(rec.tObjs) do if p.obj == r1 or p.obj:GetPlacementPartID() == a1 then MPZ.PartSet.Started({ obj = r1 }, p) break end end end
  end
end
-- The metatables of the game's change-list objects are wrapped once for the whole run of the game. The wrappers call
-- the functions in MPZ.tCoopCb, which every (re)installation of this file replaces: wrappers must never stack, a second
-- layer left the paths of the two games different after a restart of the session (21/12/2026).
MPZ.tCoopCb = MPZ.tCoopCb or {}
local C = MPZ.tCoopCb
local sMark = "MPZ_COOP_HOOK"
-- After a placement the game's tool asks its hierarchy for more change lists (CreateAdditionalPostOpChangelists: a habitat
-- blueprint has some) and commits each one. The other games make their own after applying the placement (postOps below), so
-- these are not "a change no message describes": every habitat blueprint placed ended with the whole zoo sent again
-- (seen by hand, 23/12/2026).
local tPost = setmetatable({}, { __mode = "k" })
C.post = function(t) if not bRemote and type(t) == "table" then for _, c in pairs(t) do tPost[c] = true end end end
-- What a blueprint leaves besides its parts, around its place: the ground on a grid of 49 points and the number of lakes. The
-- game that applied a peer's blueprint says it in its answer and the game that placed it compares: when they differ (or when
-- the other game could not place it), its zoo is shared. A blueprint that came out the same costs nobody a load.
local tBpSent
local function lakeCount() local n = 0 pcall(function() for _ in pairs(api.world.GetWorldAPIs().gameterrain:GetAllLakes() or {}) do n = n + 1 end end) return n end
local function bpGround(x, z)
  local t, vt = {}, api.world.GetWorldAPIs().voxelterrain
  for i = -3, 3 do for j = -3, 3 do
    local ok, id, d = pcall(vt.RayCastAll, vt, Vector3:new(x + i * 6, 500, z + j * 6), Vector3:new(0, -1, 0), 1000)
    t[#t + 1] = ok and id and string.format("%.1f", 500 - (tonumber(tostring(d)) or 0)) or "?"
  end end
  return table.concat(t, " ")
end
local function bpSame(sMine, sTheirs)
  local a, b = {}, {}
  for x in sMine:gmatch("%S+") do a[#a + 1] = x end
  for x in sTheirs:gmatch("%S+") do b[#b + 1] = x end
  if #a ~= #b then return false, "sizes" end
  local nBad = 0
  for i = 1, #a do local u, v = tonumber(a[i]), tonumber(b[i]) if (u == nil) ~= (v == nil) or (u and math.abs(u - v) > 0.35) then nBad = nBad + 1 end end
  return nBad == 0, nBad .. " of " .. #a .. " points"
end
C.chunk = function(self, comp, id, bClone)
  local rec = tHier[self]
  if rec and not bRemote then
    local ok, err = pcall(function()
      local v = TRF:CalculateWorldPosition(id)
      rec.tChunks[#rec.tChunks + 1] = { comp = comp, sPos = f9(v:GetX()) .. "," .. f9(v:GetY()) .. "," .. f9(v:GetZ()), bClone = bClone }
      C.follow(comp)
    end)
    if not ok then L("chunk record error " .. tostring(err)) end
  end
end
-- a composite whose movement, and whose removal, must be known at the commit
C.follow = function(comp)
      local cm = getmetatable(comp)
      if type(cm) == "table" and not rawget(cm, sMark) then
        rawset(cm, sMark, true)
        local d = rawget(cm, "Destroy")
        L("composite Destroy hook -> " .. type(d))
        if type(d) == "function" then rawset(cm, "Destroy", function(c, ...) if C.destroyed then C.destroyed(c) end return d(c, ...) end) end
      end
      if C.chunkBase and type(cm) == "table" then C.chunkBase(comp, cm) end
end
C.destroyed = function(c) tDestroyed[c] = true end
C.members = function(self, comp, tObjs)
  if tHier[self] and not bRemote then tHier[self].comp = comp end   -- (the tool tells the group, not each part, what the ground is to do)
  if tHier[self] and not bRemote and MPZ.PartSet then MPZ.PartSet.Hook(comp) MPZ.PartSet.Joined(comp, tObjs) end
end
C.remVol = function(self, id)
  local rec = tHier[self]
  if rec and not bRemote then
    if tLastRay.nVol == id and tLastRay.sHit then rec.tVolDel[#rec.tVolDel + 1] = C.volPoint(tLastRay.sHit, id)
    else L("NOT SENT: removal of volume " .. tostring(id) .. ", no cursor hit known for it") end
  end
end
C.after = function(self, name, a1, r1, r2)
  local rec = tHier[self]
  if rec then local ok, err = pcall(onCall, rec, name, a1, r1, r2) if not ok then L("record error " .. name .. " " .. tostring(err)) end end
end
C.volMode = function(self, k, v) local rec = tHier[self] if rec and not bRemote then rec[k] = v end end
C.bcl = function(self, b) local rec = tHier[self] if rec then rec.bcl = b end if C.roofs then C.roofs(b) end end
local function patch(h)
  local mt = getmetatable(h)
  if type(mt) ~= "table" or rawget(mt, sMark) then return end
  rawset(mt, sMark, true)
  -- path demolition: chunks are added to a composite that is then destroyed; whole-volume removal goes through RemoveVolume
  local fChunk = rawget(mt, "AddVolumeChunkToCompositeObject")
  if type(fChunk) == "function" then
    rawset(mt, "AddVolumeChunkToCompositeObject", function(self, comp, id, bClone, ...)
      if C.chunk then C.chunk(self, comp, id, bClone) end
      return fChunk(self, comp, id, bClone, ...)
    end)
  end
  local fAdd = rawget(mt, "AddPartsToCompositeObject")
  if type(fAdd) == "function" then
    rawset(mt, "AddPartsToCompositeObject", function(self, comp, tObjs, ...)
      if C.members then local ok, err = pcall(C.members, self, comp, tObjs) if not ok then L("members record error " .. tostring(err)) end end
      return fAdd(self, comp, tObjs, ...)
    end)
  end
  local fStamp = rawget(mt, "CreateTerrainShapeStamp")
  if type(fStamp) == "function" then
    rawset(mt, "CreateTerrainShapeStamp", function(self, ...)
      local mo = fStamp(self, ...)
      if C.stamp then pcall(C.stamp, self, mo, table.pack(...)) end
      return mo
    end)
  end
  local fPost = rawget(mt, "CreateAdditionalPostOpChangelists")
  if type(fPost) == "function" then
    rawset(mt, "CreateAdditionalPostOpChangelists", function(self, ...)
      local t = fPost(self, ...)
      if C.post then pcall(C.post, t) end
      return t
    end)
  end
  -- how a shape goes over the paths that are there (the cutting tools: SetMagicModeModifyVolumes)
  for sFn, k in pairs({ SetMagicModeModifyVolumes = "nMagic", SetErrorOnPathMergeUnchangedModifyVolumes = "bMergeErr" }) do
    local f = rawget(mt, sFn)
    if type(f) == "function" then
      rawset(mt, sFn, function(self, v, ...)
        if C.volMode then C.volMode(self, k, v) end
        return f(self, v, ...)
      end)
    end
  end
  local fRem = rawget(mt, "RemoveVolume")
  if type(fRem) == "function" then
    rawset(mt, "RemoveVolume", function(self, id, ...)
      if C.remVol then C.remVol(self, id) end
      return fRem(self, id, ...)
    end)
  end
  for name in pairs(tWant) do
    local fn = rawget(mt, name)
    if type(fn) == "function" then
      local function after(self, a1, ...)
        if C.after then C.after(self, name, a1, (...), (select(2, ...))) end
        return ...
      end
      rawset(mt, name, function(self, a1, ...) return after(self, a1, fn(self, a1, ...)) end)
    end
  end
  local g = rawget(mt, "GetHabitatBoundaryChangeList")
  if type(g) == "function" then
    rawset(mt, "GetHabitatBoundaryChangeList", function(self, ...)
      local b = g(self, ...)
      if C.bcl then C.bcl(self, b) end
      return b
    end)
  end
end
local ed = api.world.GetWorldAPIs().editors
local prevCreate = ed.CreateUndoOperationsHierarchy
rawset(ed, "CreateUndoOperationsHierarchy", function(self, ...)
  local h = prevCreate(self, ...)
  MPZ.nHierAt = MPZ.nTicks
  tHier[h] = nil local okP, eP = pcall(function() patch(h) tHier[h] = { tPending = {}, tObjs = {}, tDel = {}, tDelName = {}, tOutlines = {}, tChunks = {}, tVolDel = {}, tSplines = {}, tTerOps = {}, tIds = {}, nMade = MPZ.nCoopMade } end) if not okP then L("patch error " .. tostring(eP)) end
  return h
end)
-- value <-> text for flat tables and scalars (no '|', ';', ',' or '=' expected in game identifiers)
-- (kept across a restart of the session: the terrain tool loads its packages once, when it opens)
MPZ.tCoopPkg = MPZ.tCoopPkg or setmetatable({}, weakK)
local tPkg = MPZ.tCoopPkg   -- a package the terrain tool loaded (auto paint, 3D noise) -> how it was made
local function enc(v)
  if v ~= nil and tPkg[v] then return "p" .. tPkg[v] end
  local t = type(v)
  if t == "string" then return "s" .. v elseif t == "boolean" then return v and "b1" or "b0"
  elseif t == "number" then return (math.type(v) == "integer" and "i" or "n") .. f9(v) elseif t == "nil" then return "z"
  elseif t == "vector3" then return "v" .. f9(v:GetX()) .. "," .. f9(v:GetY()) .. "," .. f9(v:GetZ())
  elseif t == "vector2" then return "w" .. f9(v:GetX()) .. "," .. f9(v:GetY())
  elseif t == "table" then
    local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. "=" .. enc(x) end
    table.sort(r) return "t" .. table.concat(r, ";")
  end
  return "u" .. tostring(v)
end
local pkgFor
local function dec(s)
  local c, r = s:sub(1, 1), s:sub(2)
  if c == "p" then return pkgFor(r) end
  if c == "w" then local x, y = r:match("([^,]+),([^,]+)") return require("Vector2"):new(tonumber(x), tonumber(y)) end
  if c == "s" then return r elseif c == "b" then return r == "1" elseif c == "i" then return math.tointeger(tonumber(r)) or tonumber(r)
  elseif c == "v" then
    local x, y, z = r:match("([^,]+),([^,]+),([^,]+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z and math.abs(x) < 1e6 and math.abs(y) < 1e6 and math.abs(z) < 1e6) then return nil end
    return Vector3:new(x, y, z)
  elseif c == "n" then local x = tonumber(r) if x and (x ~= x or x == math.huge or x == -math.huge) then x = nil end return x elseif c == "t" then
    local t = {} for k, x in r:gmatch("([^=;]+)=([^;]*)") do t[k] = dec(x) end return t
  end
  return nil
end
local function v3(v) return f9(v:GetX()) .. "," .. f9(v:GetY()) .. "," .. f9(v:GetZ()) end
local function encList(n, ...) local r = {} for i = 1, n do r[i] = enc((select(i, ...))) end return table.concat(r, "~") end
local vol = api.world.GetWorldAPIs().volumes
local tSpline = setmetatable({}, weakK)   -- spline move object -> record
local tVolPrev = {}
-- What a tool asks the ground to do under the object it holds (editors:SetTerrainActionOnMoveObject): flatten it, fill it up
-- to a path, dig a tunnel for it. Kept for each object so that the other games ask the same: without it a path laid over a
-- slope left the ground as it was in the other games.
MPZ.tCoopTerAct = MPZ.tCoopTerAct or setmetatable({}, weakK)
local tTerAct = MPZ.tCoopTerAct   -- (kept across a restart of the session: an object may be in hand then)
local prevSetTerAct = ed.SetTerrainActionOnMoveObject
if type(prevSetTerAct) == "function" then
  rawset(ed, "SetTerrainActionOnMoveObject", function(self, mo, n, ...)
    if not bRemote and mo ~= nil then tTerAct[mo] = n end
    return prevSetTerAct(self, mo, n, ...)
  end)
end
local function terAct(...)
  for i = 1, select("#", ...) do local o = (select(i, ...)) if o ~= nil and tTerAct[o] ~= nil then return tTerAct[o] end end
  local ok, n = pcall(function() return vol:GetVCTerrainAction() end)
  return ok and n or nil
end
local function wrapVol(name, fn)
  local prev = vol[name]
  if type(prev) ~= "function" then return end
  tVolPrev[name] = prev
  rawset(vol, name, function(self, ...)
    if not bRemote then local ok, err = pcall(fn, ...) if not ok then L("vol record error " .. name .. " " .. tostring(err)) end end
    return prev(self, ...)
  end)
end
do
  local prev = vol.CreateMoveObjectForVolumeSpline
  tVolPrev.CreateMoveObjectForVolumeSpline = prev
  rawset(vol, "CreateMoveObjectForVolumeSpline", function(self, hier, tr, ...)
    local mo = prev(self, hier, tr, ...)
    local sFl = encList(select("#", ...), ...)
    if not bRemote then local okR, errR = pcall(function()
      local rec = tHier[hier]
      L("spline created rec=" .. tostring(rec ~= nil) .. " mo=" .. tostring(mo))
      if rec and mo ~= nil then
        local sp = { obj = mo, sStart = v3(tr:GetPos()), sFlags = sFl, tCps = {} }
        tSpline[mo] = sp
        rec.tSplines[#rec.tSplines + 1] = sp
      end
    end) if not okR then L("spline record error " .. tostring(errR)) end end
    return mo
  end)
end
wrapVol("SetSplinePathData", function(mo, ...) local sp = tSpline[mo] if sp then sp.sData = encList(select("#", ...), ...) end end)
wrapVol("SetSplineBorderData", function(mo, ...) local sp = tSpline[mo] if sp then sp.sBorder = encList(select("#", ...), ...) end end)
wrapVol("SetSplineBuildingOptions", function(mo, ...) local sp = tSpline[mo] if sp then sp.sOpts = encList(select("#", ...), ...) end end)
wrapVol("SetSplineControlPoint", function(mo, v) local sp = tSpline[mo] if sp then sp.tCps[#sp.tCps + 1] = v3(v) end end)
-- deep value <-> text for nested tables (volume outlines): no '|' in the result
local function ser(v, d)
  local t = type(v)
  if t == "string" then local x = v:gsub("|", "\1") return "s" .. #x .. ":" .. x
  elseif t == "boolean" then return v and "b1" or "b0"
  elseif t == "number" then return (math.type(v) == "integer" and "i" or "n") .. f9(v) .. ";"
  elseif t == "vector3" then return "v" .. f9(v:GetX()) .. "," .. f9(v:GetY()) .. "," .. f9(v:GetZ()) .. ";"
  elseif t == "vector2" then return "w" .. f9(v:GetX()) .. "," .. f9(v:GetY()) .. ";"
  elseif t == "table" and (d or 0) < 8 then
    local r, n = {}, 0
    for k, x in pairs(v) do n = n + 1 r[#r + 1] = ser(k, (d or 0) + 1) .. ser(x, (d or 0) + 1) end
    return "t" .. n .. ":" .. table.concat(r)
  end
  return "z" .. (t == "nil" and "" or t) .. ";"
end
local Vector2ok, Vector2 = pcall(require, "Vector2")
local function deser(s, i)
  local c = s:sub(i, i)
  if c == "s" then local j = s:find(":", i, true) local n = math.tointeger(tonumber(s:sub(i + 1, j - 1))) if not n or n < 0 or j + n > #s then error("not understood", 0) end return (s:sub(j + 1, j + n):gsub("\1", "|")), j + n + 1
  elseif c == "b" then return s:sub(i + 1, i + 1) == "1", i + 2 end
  local j = s:find("[;:]", i)
  local body = s:sub(i + 1, j - 1)
  if c == "i" then return math.tointeger(tonumber(body)) or tonumber(body), j + 1
  elseif c == "n" then return tonumber(body), j + 1
  elseif c == "v" then local x, y, z = body:match("([^,]+),([^,]+),([^,]+)") return Vector3:new(tonumber(x), tonumber(y), tonumber(z)), j + 1
  elseif c == "w" then local x, y = body:match("([^,]+),([^,]+)") return (Vector2ok and Vector2:new(tonumber(x), tonumber(y)) or nil), j + 1
  elseif c == "t" then
    local t, k, x = {}, nil, nil
    i = j + 1
    local n = tonumber(body)
    if not n or n < 0 or n > #s then error("not understood", 0) end
    for _ = 1, n do k, i = deser(s, i) x, i = deser(s, i) if k ~= nil then t[k] = x end end
    return t, i
  end
  return nil, j + 1
end
MPZ.CoopSer = { ser = ser, deser = deser }
local okPS, rPS = pcall(dofile, MPZ.sBase .. "partset.lua")   -- the settings of a part (colours, text...)
L("partset.lua -> " .. tostring(okPS) .. " " .. tostring(rPS))
if not okPS then MPZ.PartSet = nil end
local function partText(p) if not MPZ.PartSet then return "" end local ok, s = pcall(MPZ.PartSet.Text, p, function(id) return "\3" .. tostring(id) .. "\4" end) if not ok then L("settings not sent: " .. tostring(s)) return "" end return s end
-- shape / free-drawn paths: volumes:CreateMoveObjectForVolumeOutline(composite, hierarchy, tOutline, nClip, nGrounded, bSticks)
do
  local prev = vol.CreateMoveObjectForVolumeOutline
  L("CreateMoveObjectForVolumeOutline is a " .. type(prev))
  tVolPrev.CreateMoveObjectForVolumeOutline = prev
  if type(prev) == "function" then rawset(vol, "CreateMoveObjectForVolumeOutline", function(self, comp, hier, tOutline, nClip, nGround, ...)
    local mo = prev(self, comp, hier, tOutline, nClip, nGround, ...)
    if not bRemote then local okR, errR = pcall(function()
      local rec = tHier[hier]
      L("outline created rec=" .. tostring(rec ~= nil) .. " mo=" .. tostring(mo) .. " type=" .. tostring(type(tOutline) == "table" and tOutline.sOutlineType))
      if rec then
        local o = { mo = mo, comp = comp, sOutline = ser(tOutline), nClip = nClip, nGround = nGround }
        tSpline[mo or comp] = o
        rec.tOutlines[#rec.tOutlines + 1] = o
      end
    end) if not okR then L("outline record error " .. tostring(errR)) end end
    return mo
  end) end
end
do
  local prev = vol.Raycast
  tVolPrev.Raycast = prev
  if type(prev) == "function" then rawset(vol, "Raycast", function(self, vS, vD, ...)
    local nDist, nVol, nEdge = prev(self, vS, vD, ...)
    if not bRemote and nDist and nVol then pcall(function() tLastRay.nVol = nVol tLastRay.sHit = v3(vS + vD * nDist) end) end
    return nDist, nVol, nEdge
  end) end
end
wrapVol("SetStampInfoOnMoveObject", function(mo, a, b, c) local o = tSpline[mo] if o then o.sStamp = f9(a) .. "," .. f9(b) .. "," .. f9(c) end end)
wrapVol("ClearSplineControlPoint", function(mo) local sp = tSpline[mo] if sp then sp.tCps[#sp.tCps] = nil end end)
-- The tools that change a path that exists (move a corner or an edge, cut an edge, extend, round a corner, erase with the
-- brush) take hold of "control handles": numbers that hold the path's own number, which is not the same in every game. The
-- tool finds them under the cursor's ray (VolumeSelectMode) or under its brush (VolumeBrushMode): that ray, or those brush
-- positions, are what the others are told, and each game finds its own handles there. Until 0.5.5 every such change ended
-- with the whole zoo sent again.
-- (one table for all of it: a Lua chunk holds 200 local names at most, and this file is close to that)
local HD = { tKinds = {}, nCommits = 0 }   -- (one table for what the path editing needs: this file is near Lua's 200 local variables)
HD.encList = encList
HD.fenceData = function(o, nID, b)   -- a panel, a post or a gate, as text
  local t = { nEntityID = nID }
  for k, v in pairs(o:GetAllData()) do
    local ty = type(v)
    if ty == "number" or ty == "string" or ty == "boolean" or ty == "vector3" then t[k] = v
    elseif k == "oStartControlPost" or k == "oEndControlPost" or k == "oAttachedProp" then
      local d = v:GetAllData()
      t["id" .. k] = d.nEntityID
      -- (where its gate stands: a gate that was moved is in no list of this change)
      if k == "oAttachedProp" then t.sGate, t.vGate, t.vGateDir = d.sPropName, d.vPos, d.vDir t.nMoveY = b and HD.selLast and HD.selLast.b == b and HD.selLast.y or nil end
    elseif k == "tFlexiColours" and ty == "table" then   -- (the colours: "fx", the type of the key, the key)
      for x, c in pairs(v) do
        local tc = type(c)
        if tc == "number" or tc == "string" or tc == "boolean" or tc == "vector3" then t["fx" .. (type(x) == "number" and "n" or "s") .. tostring(x)] = c end
      end
    end
  end
  return enc(t)
end
-- Path chunks moved or copied with a selection (MultiFeatureMoveMode: AddVolumeChunkToCompositeObject). The chunks do not move
-- before the commit and the place of the composite says little: the tool puts its origin at the centre of what it holds,
-- which is not the same in a game that only redoes the chunks. What goes to the others is the MOVEMENT: a composite that was
-- never touched stands at the origin, unturned (probed 24/12/2026), so the movement given as its transform moves its chunks
-- the same way. The movement is what the composite did since its first chunk, the calls that only move its origin left out.
do
  local tBase = setmetatable({}, weakK)   -- composite -> { R, t: the movement so far, b: its frame at the last change of origin }
  local function frame(o)
    local p, q = o:GetPosition(), o:GetQuaternion()
    local f, u = q:GetF(), q:GetU()
    local F, U = { f:GetX(), f:GetY(), f:GetZ() }, { u:GetX(), u:GetY(), u:GetZ() }
    return { p = { p:GetX(), p:GetY(), p:GetZ() }, U = U, F = F, S = { U[2] * F[3] - U[3] * F[2], U[3] * F[1] - U[1] * F[3], U[1] * F[2] - U[2] * F[1] } }
  end
  local function between(a, b)   -- the movement x -> R x + t that takes frame a to frame b
    local R, t = {}, {}
    for i = 1, 3 do R[i] = {} for j = 1, 3 do R[i][j] = b.S[i] * a.S[j] + b.U[i] * a.U[j] + b.F[i] * a.F[j] end end
    for i = 1, 3 do t[i] = b.p[i] - (R[i][1] * a.p[1] + R[i][2] * a.p[2] + R[i][3] * a.p[3]) end
    return R, t
  end
  local function moved(comp)
    local x = tBase[comp]
    if not x or x.bLost then return nil end
    local R2, t2 = between(x.b, frame(comp))
    local R, t = {}, {}
    for i = 1, 3 do
      R[i] = {}
      for j = 1, 3 do R[i][j] = R2[i][1] * x.R[1][j] + R2[i][2] * x.R[2][j] + R2[i][3] * x.R[3][j] end
      t[i] = R2[i][1] * x.t[1] + R2[i][2] * x.t[2] + R2[i][3] * x.t[3] + t2[i]
    end
    return R, t
  end
  -- a call that moves the origin of the composite and not what it holds: the movement so far is kept, the frame read again
  C.pivot = function(comp, fn, ...)
    local x = tBase[comp]
    if not x then return fn(comp, ...) end
    local ok, R, t = pcall(moved, comp)
    local r = table.pack(fn(comp, ...))
    local okB, b = pcall(frame, comp)
    if ok and R and okB then x.R, x.t, x.b = R, t, b else x.bLost = true end
    return table.unpack(r, 1, r.n)
  end
  local bNoPivot
  C.chunkBase = function(comp, cm)
    if tBase[comp] then return end
    tBase[comp] = { R = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }, t = { 0, 0, 0 }, b = frame(comp) }
    for _, k in ipairs({ "SetCompositeOriginToOBBCentre", "AlignCompositeRotation", "DecayCompositeAlignmentType", "RequestCompositeAlignmentType" }) do
      if not rawget(cm, sMark .. k) then
        local f = rawget(cm, k)
        if type(f) == "function" then
          rawset(cm, sMark .. k, true)
          rawset(cm, k, function(c, ...) if C.pivot then return C.pivot(c, f, ...) end return f(c, ...) end)
        else bNoPivot = true L("composite: no method " .. k .. ", path chunks moved are not described") end
      end
    end
  end
  -- CHUNKS|place of each chunk;...|copy|movement (10 fields, as a transform)|terrain action|"+" when parts of the same
  -- selection follow.  Also returns the places to look at afterwards. nil and why when the others could not redo it.
  HD.chunkMsg = function(tM)
    if bNoPivot then return nil, "the origin of a composite cannot be followed" end
    if #tM > 300 then return nil, "more than 300 chunks" end
    local comp, bClone = tM[1].comp, tM[1].bClone and true or false
    for _, c in ipairs(tM) do if c.comp ~= comp or (c.bClone and true or false) ~= bClone then return nil, "several groups" end end
    local R, t = moved(comp)
    if not R then return nil, "movement unknown" end
    local okS, nS = pcall(function() return comp:GetScale() end)
    if okS and type(nS) == "number" and math.abs(nS - 1) > 0.0001 then return nil, "scaled" end
    local okM, nM = pcall(function() return comp:GetMirrorMask() end)
    if okM and nM ~= nil and nM ~= 0 then return nil, "mirrored" end
    for i = 1, 3 do if t[i] ~= t[i] or math.abs(t[i]) > 1e5 then return nil, "movement out of range" end end
    -- (read from places kept as short floats: a move of 7 m came out as 7.00003; to the tenth of a millimetre)
    for i = 1, 3 do t[i] = math.floor(t[i] * 1e4 + 0.5) / 1e4 end
    local sX = table.concat({ f9(t[1]), f9(t[2]), f9(t[3]), f9(R[1][3]), f9(R[2][3]), f9(R[3][3]), f9(R[1][2]), f9(R[2][2]), f9(R[3][2]), "1" }, "|")
    local tP, tPts = {}, {}
    for i, c in ipairs(tM) do tP[i] = c.sPos end
    for i = 1, #tM, math.max(1, (#tM + 5) // 6) do
      local x, y, z = tM[i].sPos:match("^([^,]+),([^,]+),([^,]+)$")
      x, y, z = tonumber(x), tonumber(y), tonumber(z)
      if not bClone then tPts[#tPts + 1] = tM[i].sPos end
      tPts[#tPts + 1] = f9(R[1][1] * x + R[1][2] * y + R[1][3] * z + t[1]) .. "," .. f9(R[2][1] * x + R[2][2] * y + R[2][3] * z + t[2]) .. "," .. f9(R[3][1] * x + R[3][2] * y + R[3][3] * z + t[3])
    end
    local nT = MPZ.tCoopTerAct[comp]
    -- (the tool that gives a colour to a selection builds the same composite and moves nothing)
    local bStill = not bClone and t[1] == 0 and t[2] == 0 and t[3] == 0 and R[1][1] > 0.999999 and R[2][2] > 0.999999 and R[3][3] > 0.999999
    return "CHUNKS|" .. table.concat(tP, ";") .. "|" .. (bClone and "1" or "0") .. "|" .. sX .. "|" .. tostring(nT ~= nil and nT or ""), table.concat(tPts, ";"), bStill
  end
  -- a ride moved alone: the movement of its composite (10 fields), and true when nothing moved. nil and why.
  HD.rideMove = function(comp)
    local s, sWhy, bStill = HD.chunkMsg({ { comp = comp, sPos = "0,0,0" } })
    if not s then return nil, sWhy end
    local t = {}
    for x in (s .. "|"):gmatch("([^|]*)|") do t[#t + 1] = x end
    return table.concat(t, ",", 4, 13), bStill, t[14]
  end
  -- that movement given to a composite of this game, wherever its frame stands
  HD.frame, HD.between = frame, between
  HD.applyMove = function(comp, a, i)
    local n = function(k) return tonumber(a[i + k]) + 0.0 end
    local F, U, b = { n(3), n(4), n(5) }, { n(6), n(7), n(8) }, frame(comp)
    local S = { U[2] * F[3] - U[3] * F[2], U[3] * F[1] - U[1] * F[3], U[1] * F[2] - U[2] * F[1] }
    local function R(v) return Vector3:new(S[1] * v[1] + U[1] * v[2] + F[1] * v[3], S[2] * v[1] + U[2] * v[2] + F[2] * v[3], S[3] * v[1] + U[3] * v[2] + F[3] * v[3]) end
    local p = R(b.p)
    local v = Vector3:new(p:GetX() + n(0), p:GetY() + n(1), p:GetZ() + n(2))
    local q = TransformQ.FromOrPos(Quaternion.FromFU(R(b.F), R(b.U)), v)
    comp:SetTransform(q, {})
    return v
  end
  -- a movement read from a message: a forward and an up of length one, square to each other, and no scale
  HD.rigid = function(a, i, bScaled)
    local n = function(k) return tonumber(a[i + k]) end
    for k = 0, 9 do local x = n(k) if not x or x ~= x or math.abs(x) > 1e5 then return false end end
    local ff, uu, fu = n(3) ^ 2 + n(4) ^ 2 + n(5) ^ 2, n(6) ^ 2 + n(7) ^ 2 + n(8) ^ 2, n(3) * n(6) + n(4) * n(7) + n(5) * n(8)
    return math.abs(ff - 1) < 0.002 and math.abs(uu - 1) < 0.002 and math.abs(fu) < 0.002 and (n(9) == 1 or bScaled and n(9) > 0.01 and n(9) < 100) and true or false
  end
end
-- How many trains a ride has, and how fast they go: a change of its window, that the player can undo. Told as it is asked.
HD.tRideSet = { OpenRide = true, CloseRide = true, TestRide = true, SetTicketPrice = true, SetStationLoadRules = true, SetStationName = true, SetRideName = true }
HD.trainFn, HD.trainPrev = { N = "SetNumTrains", S = "SetPoweredTrainsSpeed" }, {}
for sK, k in pairs(HD.trainFn) do
  local o = api.world.GetWorldAPIs().track
  local okF, prev = pcall(function() return o[k] end)
  if okF and type(prev) == "function" then
    HD.trainPrev[sK] = prev
    local okS = pcall(rawset, o, k, function(self, h, holder, v, ...)
      local rec = h ~= nil and tHier[h]
      if rec and not bRemote then
        local okE, sKey = pcall(function() return MPZ.SetSync.RideKey(api.track.GetTrackEntity(holder)) end)
        if okE and sKey and type(v) == "number" then rec.tTrains = rec.tTrains or {} rec.tTrains[sK] = sKey .. "|" .. string.format("%.9g", v) end
      end
      return prev(self, h, holder, v, ...)
    end)
    if okS then HD.tTrainHook = HD.tTrainHook or {} HD.tTrainHook[#HD.tTrainHook + 1] = { o, k, prev } end
  end
end
-- A ride moved with a selection (flatrides:MoveFlatRide, api.track.MoveTrack): nothing describes it yet. The commit says so,
-- and the whole zoo goes: before, the rest of the selection was sent and the ride stayed where it was in the other games.
HD.tRide = {}
for _, x in ipairs({ { api.world.GetWorldAPIs().flatrides, "MoveFlatRide", 2 }, { api.track, "MoveTrack", 1 } }) do
  local o, k, nH = x[1], x[2], x[3]
  local okF, prev = pcall(function() return o[k] end)
  if okF and type(prev) == "function" then
    local okS = pcall(rawset, o, k, function(...)
      local h = (select(nH, ...))
      local rec = h ~= nil and tHier[h]
      if rec and not bRemote and k == "MoveFlatRide" then rec.nFlat = (rec.nFlat or 0) + 1 end
      -- (where the composite stands now: the same tool call gives a colour to a selection, and moves nothing then)
      if rec and not bRemote and not rec.tRideAt then
        local comp = (select(nH + 1, ...))
        local okX, sAt = pcall(function() return HD.xform(comp) end)
        rec.tRideAt = { comp, okX and sAt or "?" }
      end
      if rec and not bRemote and k == "MoveTrack" then
        local r = table.pack(prev(...))
        local okF2, errF = pcall(C.follow, (select(nH + 1, ...)))
        if not okF2 then L("ride: its movement is not followed: " .. tostring(errF)) end
        return table.unpack(r, 1, r.n)
      end
      return prev(...)
    end)
    if okS then HD.tRide[#HD.tRide + 1] = { o, k, prev } end
  end
end
-- The track of a ride built, changed or removed, and a ride placed or moved alone: described piece by piece (trackmsg.lua)
do
  local okT, rT = pcall(dofile, MPZ.sBase .. "trackmsg.lua")
  L("trackmsg.lua -> " .. tostring(okT) .. " " .. tostring(rT))
  if okT then
    local okH, tH = pcall(MPZ.TrackMsg.Hook, tHier, function() return bRemote end, function(o) return HD.xform(o) end, function(cl) return tOwner[cl] end)
    if okH then HD.tTrackHook = tH else L("trackmsg.lua: " .. tostring(tH)) MPZ.TrackMsg = nil end
  else MPZ.TrackMsg = nil end
end
-- The way in or out of a station. Moved by the tool, it is removed first, without a step for undo, then placed again with one:
-- the others are told whether a step was marked, which is known a moment later.
HD.nCkpt = 0
HD.hold = function(s, n0)
  local t = { s = s, n = n0 }
  if HD.nCkpt ~= n0 then HD.held() HD.send(s .. "|1") return end   -- (its step is marked already)
  HD.held() HD.tHeld = t
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local n = 0
    while HD.tHeld == t and n < 15 do if not api.undo.IsBusy() then n = n + 1 end if api.task.YieldFrame() or bStop then return end end
    if HD.tHeld == t then HD.held() end
  end)
end
HD.held = function()
  local t = HD.tHeld
  -- (no step of its own: the change that follows is in the same one, see HD.tSteps)
  if t and HD.nCkpt == t.n and HD.tSteps[#HD.tSteps] == "?" then table.remove(HD.tSteps) end
  if t then HD.tHeld = nil HD.send(t.s .. "|" .. (HD.nCkpt ~= t.n and "1" or "0")) end
end
-- The track editor of this player, open on the ride another one changes (or on any, sKey nil): it keeps pieces that are about to
-- go. It is closed as the game closes it when its ride is gone.
-- False when it stays open: the change must not be made then.
HD.leaveTrack = function(sKey)
  local okL, b = pcall(HD.leaveTrack0, sKey)
  if not okL then L("the track editor could not be closed: " .. tostring(b)) end
  return okL and b
end
HD.leaveTrack0 = function(sKey)
  local BU = require("Editors.Shared.BaseUIMode")
  local e = sKey and MPZ.SetSync.RideAt(sKey)
  if sKey and not e then return true end
  local function open()
    for _, B in ipairs({ BU, require("Editors.Shared.BaseEditMode") }) do
      local ok, tr = pcall(function()
        local m = api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentMode(B.GetModeHelperEntity())
        local t = type(m) == "table" and rawget(m, "tActiveData")
        return type(t) == "table" and rawget(t, "track")
      end)
      if ok and tr then local okE, n = pcall(api.track.GetTrackEntity, tr) if not e or okE and n == e then return true end end
      -- (the tool of the ways in and out holds a station: EntranceExitPlacementMode)
      local okG, nSt = pcall(function()
        local m = api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentMode(B.GetModeHelperEntity())
        return type(m) == "table" and rawget(m, "rideStationEntity")
      end)
      if okG and nSt then
        if not e then return true end
        for _, x in pairs(api.world.GetWorldAPIs().rides:GetStationsForRide(e) or {}) do if x == nSt then return true end end
      end
    end
  end
  if not open() then return true end
  -- A gate being moved is out of the zoo until it is put down, and closing its tool undoes that: not possible while a change of
  -- another player is being made (the undo would wait for it, and it for the tool). It is waited for: refused, this change is repaired or has the
  -- zoo sent. Ten seconds for one gate in hand, however many messages ask: nothing else is read meanwhile. Not a moment longer
  -- once this player gives it up: the undo that puts it back waits for this very message.
  local function inHand()
    for _, B in ipairs({ BU, require("Editors.Shared.BaseEditMode") }) do
      local ok, b = pcall(function()
        local m = api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentMode(B.GetModeHelperEntity())
        return type(m) == "table" and rawget(m, "rideStationEntity") and rawget(m, "bRestoreOldModelOnCancel") and not rawget(m, "bDidCommitPreview") and m
      end)
      if ok and b then return b end
    end
  end
  local m, bWaited = inHand(), false
  while m do
    if not HD.tHand or HD.tHand.m ~= m then
      HD.tHand = { m = m, t = api.time.GetTotalTimeUnscaled() }
      L("a way in or out of this ride is in this player's hand: waited for")
    end
    if #HD.tUndoAsk > 0 or api.time.GetTotalTimeUnscaled() - HD.tHand.t > 10 then return false end
    bWaited = true
    coroutine.yield()
    m = inHand()
  end
  HD.tHand = nil
  if bWaited and not open() then return true end
  L("the track editor is closed: another player changes this ride")
  BU.SetNewMode("Select")
  local n = 0
  while open() and n < 600 do n = n + 1 coroutine.yield() end
  return not open()
end
-- once a change of a track is done, what the whole track looks like: a game where it came out otherwise says so
-- (HD.tRideN: ride -> changes so far, whoever made them; HD.nRide: undos, and changes that do not name their ride;
-- HD.nRideDone: all changes, undos left out; nRideStep: what it was at the last step; tRideLast: ride -> its last description)
HD.nRide, HD.nRideDone, HD.nRideStep, HD.tRideN, HD.tRideLast = 0, 0, 0, {}, {}
HD.rideDone = function(sKey)
  -- (named as this game names it: two games may round the place of a ride differently in the last figure)
  if sKey then local ok, k = pcall(function() local e = MPZ.SetSync.RideAt(sKey) return e and MPZ.SetSync.RideKey(e) end) if ok and k then sKey = k end end
  HD.nRideDone = HD.nRideDone + 1
  if sKey then HD.tRideN[sKey] = (HD.tRideN[sKey] or 0) + 1 else HD.nRide = HD.nRide + 1 end
end
-- does the last step for undo hold a change of a ride? (a step this mod did not see: maybe)
HD.undoRide = function()
  if HD.nRideDone ~= HD.nRideStep then return true end   -- (one that is not in a step yet)
  local ok, t = pcall(api.undo.GetCheckpointData)
  return not (ok and type(t) == "table" and rawget(t, "nMpzRide") == 0)
end
HD.trackLater = function(track)
  return function()
    -- (read now: a moment later the track editor shows the next piece already)
    local okN, sNow = pcall(MPZ.TrackMsg.Print, track)
    local okE, e0 = pcall(api.track.GetTrackEntity, track)
    local okK, sKey0 = pcall(MPZ.SetSync.RideKey, okE and e0 or nil)
    if not okK then sKey0 = nil end
    local function count() return HD.nRide + (sKey0 and HD.tRideN[sKey0] or 0) end
    local nAt, tMe = count(), {}
    if okE and e0 then HD.tRideLast[e0] = tMe end
    MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
      local n = 0
      while (MPZ.Coop.bBusy or api.undo.IsBusy() or MPZ.bFrozen) and n < 900 do n = n + 1 if api.task.YieldFrame() or bStop then return end end
      for _ = 1, 4 do if api.task.YieldFrame() or bStop then return end end
      -- What was read is no longer what the others have once something else was done to this ride: a later change described the
      -- same way tells its own; after an undo, or any other change, it is read again, once no tool shows its next piece.
      if okE and e0 and HD.tRideLast[e0] ~= tMe then return end
      if count() ~= nAt then
        n = 0
        while HD.tUndoPrev.IsPreviewingChangeList() and n < 900 do n = n + 1 if api.task.YieldFrame() or bStop then return end end
        if n >= 900 or okE and e0 and HD.tRideLast[e0] ~= tMe then return end
        okN, sNow = pcall(MPZ.TrackMsg.Print, track)
        if not okN then return end   -- (the ride is gone)
      end
      local ok, s = pcall(function()
        local e = api.track.GetTrackEntity(track)
        return e and "RPRINT|" .. assert(MPZ.SetSync.RideKey(e), "no station") .. "|" .. (okN and sNow or error(sNow)) .. "|" .. MPZ.TrackMsg.Way(e)
      end)
      if ok and s and not MPZ.bFrozen then MPZ.Coop.Out(s) elseif not ok or MPZ.bFrozen then L("track not described: " .. tostring(s)) HD.uncovered("the track of a ride this game could not describe to the others") end
    end)
  end
end
-- tKinds: the kinds the others can redo. The paint brush gives a path the whole style the tool holds: that style goes with it
-- (HD.style), and the change is made in the other games only if they come to hold exactly the same.
for _, k in ipairs({ "SurfaceAndSplitEdge", "SurfaceAndMoveEdge", "Expand", "DeletePaths", "Rounding", "RoundingPresets", "Paint" }) do
  local n = vol["ControlHandlesType_" .. k]
  if math.type(n) == "integer" then HD.tKinds[n] = k end
end
do
  local tHandKinds = HD.tKinds
  local tFinds = {}                           -- the last few searches under a ray: { s = their text, t = { handle = true }, n }
  local tBrushOf = setmetatable({}, weakK)    -- selection of a brush -> the brush positions that added handles to it
  local prevFind = vol.FindAndDrawControlHandles
  if type(prevFind) == "function" then
    tVolPrev.FindAndDrawControlHandles = prevFind
    rawset(vol, "FindAndDrawControlHandles", function(self, nType, nFlags, vS, vD, ...)
      local tH, vHit = prevFind(self, nType, nFlags, vS, vD, ...)
      if not bRemote and type(tH) == "table" and next(tH) ~= nil then pcall(function()
        local t, n = {}, 0
        for _, h in pairs(tH) do t[h] = true n = n + 1 end
        table.insert(tFinds, 1, { s = tostring(nType) .. "~" .. tostring(nFlags) .. "~" .. v3(vS) .. "~" .. v3(vD) .. "~" .. (vHit ~= nil and v3(vHit) or "z"), t = t, n = n, nType = nType })
        tFinds[5] = nil
      end) end
      return tH, vHit
    end)
  end
  local prevAppend = vol.AppendBrushHandles
  if type(prevAppend) == "function" then
    tVolPrev.AppendBrushHandles = prevAppend
    rawset(vol, "AppendBrushHandles", function(self, nType, nFlags, vPos, nR, nH, tSel, ...)
      if bRemote or type(tSel) ~= "table" then return prevAppend(self, nType, nFlags, vPos, nR, nH, tSel, ...) end
      local n0 = 0 for _ in pairs(tSel) do n0 = n0 + 1 end
      local r = table.pack(prevAppend(self, nType, nFlags, vPos, nR, nH, tSel, ...))
      pcall(function()
        local n1 = 0 for _ in pairs(tSel) do n1 = n1 + 1 end
        if n1 > n0 then
          local b = tBrushOf[tSel] if not b then b = { nType = nType } tBrushOf[tSel] = b end
          if b.nType ~= nType then b.bMixed = true end
          b[#b + 1] = tostring(nType) .. "~" .. tostring(nFlags) .. "~" .. v3(vPos) .. "~" .. f9(nR) .. "~" .. f9(nH)
        end
      end)
      return table.unpack(r, 1, r.n)
    end)
  end
  local prevHand = vol.CreateMoveObjectsForControlHandles
  if type(prevHand) == "function" then
    tVolPrev.CreateMoveObjectsForControlHandles = prevHand
    rawset(vol, "CreateMoveObjectsForControlHandles", function(self, comp, hier, tSel, ...)
      local r = table.pack(prevHand(self, comp, hier, tSel, ...))
      if not bRemote then pcall(function()
        local rec = tHier[hier]
        if not rec or type(tSel) ~= "table" then return end
        local n = 0 for _ in pairs(tSel) do n = n + 1 end
        local sDesc, b = false, tBrushOf[tSel]
        if b then
          if #b <= 120 and not b.bMixed and tHandKinds[b.nType] then sDesc = "B" .. n .. "^" .. table.concat(b, "^") end
        else
          for _, f in ipairs(tFinds) do
            if f.n == n and tHandKinds[f.nType] then
              local bAll = true
              for h in pairs(tSel) do if not f.t[h] then bAll = false break end end
              if bAll then sDesc = "F" .. n .. "^" .. f.s break end
            end
          end
        end
        local sStyle = ""
        if sDesc and tonumber(sDesc:match("^%a%d+%^(%d+)~")) == vol.ControlHandlesType_Paint then
          local okS, s = pcall(HD.style)
          if okS and #s < 20000 then sStyle = s else sDesc = false L("the style of the path tool cannot be told: " .. tostring(s):sub(1, 100)) end
        end
        rec.tHandles = { comp = comp, sDesc = sDesc, sStyle = sStyle }
      end) end
      return table.unpack(r, 1, r.n)
    end)
  end
end
-- What the path tool holds as a style (covering, kerb, railing, supports, sides, colours), as a text that is the same in two
-- games holding the same style. nil when something of it cannot be written.
HD.style = function()
  local function ord(v, d)
    if type(v) ~= "table" then local s = ser(v) if s:sub(1, 1) == "z" and v ~= nil then error("a " .. type(v)) end return s end
    if d > 6 then error("too deep") end
    local r = {}
    for k, x in pairs(v) do r[#r + 1] = ser(k) .. ord(x, d + 1) end
    table.sort(r)
    return "t" .. #r .. ":" .. table.concat(r)
  end
  return ord({ T = vol:GetVCOutlineType(), S = vol:GetVCOutlineStyle(), E = vol:GetVCEdgeType(), D = vol:GetVCEdgeStyle() }, 0)
end
-- the tool of this game given such a style, as the pipette of the path tool does (PathEditUIMode._SetValuesFromVolume). True when
-- it then holds just that one.
-- the names of a style that the game knows (its own database of paths), in small letters
HD.pathNames = function()
  if HD.tPathNames then return HD.tPathNames end
  local D, t = api.database, { dummy = true }
  local function q(sQ, x)
    local p = D.GetPreparedStatementInstance("Paths", sQ)
    if x then D.BindParameter(p, 1, x) end
    D.BindComplete(p) D.Step(p)
    local r = D.GetAllResults(p) or {}
    for _, l in ipairs(r) do for _, v in pairs(l) do if type(v) == "string" then t[v:lower()] = true end end end
    return r
  end
  -- (a railing is named by what draws it, which is not in the database: PathEditUIMode, sRenderEdgeType)
  for _, x in ipairs(q("GetRenderCategories")) do
    for _, l in ipairs(q("GetEdgeUIDataForRenderCategory", x[1])) do
      local ok, s = pcall(function() return vol:GetEdgeBaseExternalRenderEdge(l[2]) end)
      if ok and type(s) == "string" then t[s:lower()] = true end
    end
    q("GetSupportUIDataForRenderCategory", x[1])
  end
  for _, x in ipairs(q("GetPathCategories")) do q("GetPathUIDataForPathCategory", x[1]) end
  t.glasstunnelpublicpath = true
  HD.tPathNames = t
  return t
end
HD.setStyle = function(s, bMine)   -- (bMine: what this player's own tool held, given back)
  if #s > 20000 then return false end
  local t = deser(s, 1)
  if not bMine then
    local tN, D, S = HD.pathNames(), type(t) == "table" and t.D, type(t) == "table" and t.S
    for _, v in pairs({ type(t) == "table" and t.T, type(t) == "table" and t.E, type(S) == "table" and S.sRenderType, type(S) == "table" and S.sSupportType,
      type(S) == "table" and S.sSideType, type(D) == "table" and D.sRailingOverrideType }) do
      if v and (type(v) ~= "string" or not (tN[v:lower()] or tN[(v:lower():gsub("_thin$", ""))])) then L("a style with a name this game does not have: " .. tostring(v):sub(1, 60)) return false end
    end
  end
  if type(t) ~= "table" or type(t.T) ~= "string" or type(t.S) ~= "table" or type(t.S.sRenderType) ~= "string" then return false end
  vol:SetVCOutlineType(t.T)
  if vol:GetVCOutlineType() ~= t.T then return false end
  vol:SetVCOutlineSurfaceType(t.S.sRenderType)
  vol:SetVCKerbType(t.E)
  vol:SetVCRailingType(type(t.D) == "table" and t.D.sRailingOverrideType or nil)
  vol:SetVCSupportType(t.S.sSupportType)
  vol:SetVCSideType(t.S.sSideType and (t.S.sSideType:gsub("_thin$", "")) or nil)
  local o = { sOutlineType = t.T, tOutlineStyle = t.S }
  for i, p in ipairs({ { 0, 0 }, { 0, 4 }, { 4, 4 }, { 4, 0 } }) do o[i] = { vPos = Vector3:new(p[1], 0, p[2]), nDepth = 1, sEdgeType = t.E, tEdgeStyle = t.D } end
  vol:SetFlexiColoursFromOutline(o, 1)
  return HD.style() == s
end
-- The settings of the path tool that the game reads when handles are changed (how far a corner is rounded, what wins where
-- two paths meet...): the others use the sender's for that change, then get their own back.
HD.tVC = { "Priority", "RightAngledJoints", "SharpCorners", "RoundingRadius", "GroundedRequest", "HideFoundation", "AddTunnel", "Depth", "UseWorkingPlane", "WorkingPlaneHeight" }
-- ... and those it reads while a new path is drawn: the message says where the cursor was, and the game works the end out from these. With another step
-- length, angle or fixed length the same message made another path (seen 27/12/2026: with a fixed length of 4 m it ended 3 m away).
HD.tVCPath = { "AngleSnapActive", "AngleSnapDegrees", "SplineLengthSnapActive", "SplineLengthSnap", "SplineLengthFixedActive", "SplineLengthFixed", "SplineHeightSnapActive", "SplineHeightSnap", "SplineCurve" }
for _, k in ipairs(HD.tVC) do HD.tVCPath[#HD.tVCPath + 1] = k end
-- the settings of that text for one change; what was there comes back with vcBack, unless the player here chose something else meanwhile.
-- Second result: the one that could not be set, and why
HD.vcSet = function(s, tNames)
  local tBack, sBad = {}, nil
  for k, sV in tostring(s):gmatch("([%a]+)=([^;]*)") do
    for _, kOk in ipairs(tNames) do if k == kOk and not sBad then
      local okS, err = pcall(function()
        if not sV:match("^b[01]$") and not sV:match("^[ni]%-?%d[%d%.]*$") and not sV:match("^[ni]%-?%d[%d%.]*e[%+%-]?%d+$") then error("value", 0) end
        local new, old = dec(sV), vol["GetVC" .. k](vol)
        if type(new) ~= type(old) or (type(new) == "number" and (new ~= new or math.abs(new) > 1000)) then error("value", 0) end
        if new ~= old then vol["SetVC" .. k](vol, new) tBack[k] = { old = old, new = new } end
      end)
      if not okS then sBad = k .. ": " .. tostring(err) end
    end end
  end
  return tBack, sBad
end
HD.vcBack = function(tBack) for k, x in pairs(tBack) do pcall(function() if vol["GetVC" .. k](vol) == x.new then vol["SetVC" .. k](vol, x.old) end end) end end
HD.vcText = function(tNames)
  local t = {}
  for _, k in ipairs(tNames or HD.tVC) do
    local ok, v = pcall(function() return vol["GetVC" .. k](vol) end)
    if ok and (type(v) == "boolean" or type(v) == "number") then t[#t + 1] = k .. "=" .. enc(v) end
  end
  return table.concat(t, ";")
end
-- terrain brushes: gameterrain:Add...ToChangeList(changeList, ...) on a terrain hierarchy's change list
local gt = api.world.GetWorldAPIs().gameterrain
local tTer = setmetatable({}, weakK)      -- change list / preview token -> { sFlags, tOps }
local tGtPrev, sLastTerFlags = {}, ""
local sUncoveredLake
local tLake = setmetatable({}, weakK)   -- change list / preview token of the water tool -> the message for the others
-- A lake has a number of its own in each game: the others are told where it is (its filling point) and find theirs there.
local nLastAssoc   -- the lake the terrain tool tied its edit to (SetTerrainEditOpAssociatedLake), since its last hierarchy
local function lakeAt(id) local ok, s = pcall(function() return v3(gt:GetLakeFillPoint(id)) end) return ok and s or "?" end
local tBrushSet = {}   -- the brushes: the only functions a TERRAIN message may name
local function wrapTerrainAdd(name)
  local prev = gt[name]
  tGtPrev[name] = prev
  tBrushSet[name] = true
  -- (AddGradientConstrainedBrushToChangeList takes a lake first too, without saying so in its name)
  local bLake = name:find("Lake", 1, true) ~= nil or name == "AddGradientConstrainedBrushToChangeList"
  rawset(gt, name, function(self, cl, ...)
    if not bRemote and cl ~= nil then
      local sArgs = encList(select("#", ...), ...)
      -- the brushes that mind the water take a lake first, or a tracker of that lake then the lake
      local sLake = ""
      if bLake then
        for i = 1, 2 do
          local x = (select(i, ...))
          if type(x) == "number" then sLake = i .. ":" .. lakeAt(x) .. ((i == 2 and (select(1, ...)) ~= nil) and ":T" or "") break end
        end
      end
      local rec = tHier[cl] or tOwner[cl] or tOpOf[cl]
      if not rec and tLake and tLake[cl] and name == "AddLakeRemoveToChangeList" then
        tLake[cl] = tLake[cl] .. ";" .. lakeAt((...))
      elseif rec then
        rec.sTerFlags = sLastTerFlags
        -- a package this session never saw being loaded (the tool was opened before the mod started): the others cannot load
        -- it, and a brush given nothing in its place is not the same brush
        for i = 1, select("#", ...) do
          if enc((select(i, ...))):sub(1, 1) == "u" and not (i == 1 and sLake:sub(-2) == ":T") then rec.sTerBad = "a brush given something this session did not see being made (" .. name .. ", argument " .. i .. ")" end
        end
        rec.tTerOps[#rec.tTerOps + 1] = name .. "|" .. sArgs .. "|" .. (tHier[cl] and "h" or tOwner[cl] and "c" or "o") .. "|" .. sLake .. "|" .. (nLastAssoc ~= nil and lakeAt(nLastAssoc) or "")
      else L("terrain op on unknown list " .. name) end
    end
    return prev(self, cl, ...)
  end)
end
-- pairs() only shows the functions of an API table that were already used once (seen 21/12/2026: the brushes were not
-- wrapped and no terrain stroke was sent), so the brushes are named here; the ones this game does not have are skipped.
local tBrushes = {
  "AddAttractBrushToChangeList", "AddAttractBrushWithLakeSupportToChangeList", "AddAutoPaintToChangeList",
  "AddAutoPaintVoxelColoursToChangeList", "AddBuildingAudioToChangeList", "AddChildrenToChangeList",
  "AddCloseLakePinchPointToChangeList", "AddCloseTrivialLakePinchPointToChangeList", "AddCompoundAutoPaintToChangeList",
  "AddCurlBrushToChangeList", "AddCurlBrushWithLakeSupportToChangeList", "AddDrawWithTestBrushToChangeList",
  "AddErodeBrushToChangeList", "AddExpandLakeBrushToChangeList", "AddFlattenToChangeList",
  "AddGradientConstrainedBrushToChangeList", "AddGradientConstrainedModifiersToChangeList",
  "AddGradientConstrainedPaintToChangeList", "AddLakeRemoveToChangeList", "AddLowerToPlaneToChangeList",
  "AddLowerToPlaneWithLakeSupportToChangeList", "AddMaskedBrushToChangeList",
  "AddMaskedBrushWithLakeSupportToChangeList", "AddNoisyBrushToChangeList", "AddNoisyBrushWithLakeSupportToChangeList",
  "AddOpenLakeJoinToChangeList", "AddPaintVoxelColoursToChangeList", "AddPaintVoxelColoursTowardsDataToChangeList",
  "AddPaintVoxelModifiersToChangeList", "AddPinchBrushToChangeList", "AddPlaneFlattenToChangeList",
  "AddPlaneFlattenWithLakeSupportToChangeList", "AddPushPullToChangeList", "AddPushPullWithLakeSupportToChangeList",
  "AddRaiseToPlaneToChangeList", "AddRemoveCapsuleToChangeList", "AddRemoveSphereToChangeList",
  "AddRemoveTestHullToChangeList", "AddRoughenToChangeList", "AddRoughenWithLakeSupportToChangeList",
  "AddSharpenBrushToChangeList", "AddSharpenBrushWithLakeSupportToChangeList", "AddShrinkLakeBrushToChangeList",
  "AddSkirtRevealFillToChangeList", "AddSkirtRevealToChangeList", "AddSmoothBrushToChangeList",
  "AddSmoothBrushWithLakeSupportToChangeList", "AddSmoothLakeBrushToChangeList", "AddSmoothToChangeList",
  "AddSmoothVoxelColoursToChangeList", "AddSmoothWithLakeSupportToChangeList", "AddSplineAudioToChangeList",
  "AddTerraceToChangeList", "AddTerraceWithLakeSupportToChangeList", "AddTransportRideStationAudioToChangeList",
  "AddTriPlanarAutoPaintToChangeList",
}
local nBrushes = 0
for _, name in ipairs(tBrushes) do
  local ok, f = pcall(function() return gt[name] end)
  if ok and type(f) == "function" then wrapTerrainAdd(name) nBrushes = nBrushes + 1 end
end
L("terrain brushes wrapped: " .. nBrushes)
do
  local prev = gt.SetTerrainEditOpCollisionFlags
  tGtPrev.SetTerrainEditOpCollisionFlags = prev
  rawset(gt, "SetTerrainEditOpCollisionFlags", function(self, op, ...)
    if not bRemote then sLastTerFlags = encList(select("#", ...), ...) end
    return prev(self, op, ...)
  end)
end
do
  local prev = gt.SetTerrainEditOpAssociatedLake
  if type(prev) == "function" then
    tGtPrev.SetTerrainEditOpAssociatedLake = prev
    rawset(gt, "SetTerrainEditOpAssociatedLake", function(self, op, id, ...) if not bRemote then nLastAssoc = id end return prev(self, op, id, ...) end)
  end
  -- the packages the terrain tool loads and hands to its brushes: remembered by name, the other games load the same
  for _, k in ipairs({ "CreateCompoundAutoPaintPackage", "CreateTriPlanarBrushPackage", "CreateHeightStampPackage" }) do
    local okF, prevK = pcall(function() return gt[k] end)
    if okF and type(prevK) == "function" then
      tGtPrev[k] = prevK
      rawset(gt, k, function(self, ...)
        local p = prevK(self, ...)
        if p ~= nil then
          local t = { k } for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
          pcall(function() tPkg[p] = table.concat(t, "^") end)
        end
        return p
      end)
    end
  end
  -- A lake cut in two where it is pinched, or joined to its neighbour (the marks of the terrain tool:
  -- TerrainEditMode.AsyncCloseLakePinchPoint / AsyncOpenLakeJoin): the game takes the lakes away, digs or closes, and makes
  -- the new lakes, in one change. What it was asked is remembered with the lakes named by where they are filled; the commit
  -- sends it (LAKEOP) when it is exactly that, and the whole zoo otherwise, as before.
  HD.tLakeCl, HD.tLakePrev = setmetatable({}, { __mode = "k" }), {}
  for _, k in ipairs({ "CreateLakeSplitHighLevelChangeList", "CreateLakeJoinHighLevelChangeList", "CreateLakeRemoveHighLevelChangeList" }) do
    local okF, prevK = pcall(function() return gt[k] end)
    if okF and type(prevK) == "function" then
      HD.tLakePrev[k] = prevK
      rawset(gt, k, function(self, ...)
        local r = table.pack(prevK(self, ...))
        local cl, n1, n2 = r[1], ...
        if cl ~= nil and not bRemote then
          pcall(function()
            if k == "CreateLakeRemoveHighLevelChangeList" then
              -- (the lakes taken away first: one, or a list; the commit asks that they are those cut or joined, no other)
              local t = {}
              for _, id in pairs(type(n1) == "table" and n1 or { n1 }) do t[#t + 1] = lakeAt(id) end
              table.sort(t)
              HD.tLakeCl[cl] = "R|" .. table.concat(t, ";")
            else
              HD.tLakeCl[cl] = (k == "CreateLakeSplitHighLevelChangeList" and "S" or "J") .. "|" .. lakeAt(n1) .. "|" .. (n2 ~= nil and lakeAt(n2) or "")
            end
          end)
        end
        return table.unpack(r, 1, r.n)
      end)
    end
  end
  for _, k in ipairs({ "AddLakeGenericOperationToInitialCompositeOperation", "AddLakeGenericOperationToLastCompositeOperation" }) do
    local okF, prevK = pcall(function() return gt[k] end)
    if okF and type(prevK) == "function" then
      tGtPrev[k] = prevK
      rawset(gt, k, function(self, ...)
        if not bRemote then
          sUncoveredLake = "a lake cut in two or joined to another"
          local h, cl = ...
          local rec = h ~= nil and tHier[h]
          if rec then
            -- (what the tool does, and nothing else, is sent: the lakes taken away first, the cut or the join last, once each)
            local sCl = cl ~= nil and HD.tLakeCl[cl] or "?"
            rec.nLakeGen = (rec.nLakeGen or 0) + 1
            if k == "AddLakeGenericOperationToInitialCompositeOperation" and sCl:sub(1, 2) == "R|" and not rec.sLakeRem then rec.sLakeRem = sCl:sub(3)
            elseif k == "AddLakeGenericOperationToLastCompositeOperation" and (sCl:sub(1, 2) == "S|" or sCl:sub(1, 2) == "J|") and not rec.sLakeOp then rec.sLakeOp = sCl
            else rec.bLakeOdd = true end
          end
        end
        return prevK(self, ...)
      end)
    end
  end
end
-- Terrain stamps (TerrainShapeStampMode: a shape dug or raised; TerrainHeightStampMode: a relief from a picture): an object
-- held like a piece of scenery, whose commit shapes the ground. Nothing described them: the whole zoo went to the others.
local tStampOf = setmetatable({}, weakK)   -- the object of a stamp -> { mo, sKind, sPkg, sArgs }
local prevStampShape
C.stamp = function(h, mo, tArgs)
  local rec = tHier[h]
  if rec and mo ~= nil and not bRemote then
    local st = { mo = mo, sKind = "shape", sPkg = "", sArgs = encList(tArgs.n, table.unpack(tArgs, 1, tArgs.n)) }
    rec.tStamp = st
    tStampOf[mo] = st
  end
end
do
  local sct = api.world.GetWorldAPIs().scenery_terrain
  local okS, f = pcall(function() return sct.SetTerrainStampShape end)
  if okS and type(f) == "function" then
    prevStampShape = f
    rawset(sct, "SetTerrainStampShape", function(self, mo, ...)
      if not bRemote and mo ~= nil and tStampOf[mo] then tStampOf[mo].sArgs = encList(select("#", ...), ...) end
      return f(self, mo, ...)
    end)
  end
  local okC, fC = pcall(function() return gt.CreateMoveObjectHeightStamp end)
  if okC and type(fC) == "function" then
    tGtPrev.CreateMoveObjectHeightStamp = fC
    rawset(gt, "CreateMoveObjectHeightStamp", function(self, hier, pkg, pvw, ...)
      local mo = fC(self, hier, pkg, pvw, ...)
      if not bRemote and mo ~= nil then
        local rec = tHier[hier]
        if rec and pkg ~= nil and tPkg[pkg] then
          local st = { mo = mo, sKind = "height", sPkg = tPkg[pkg], sArgs = encList(select("#", ...), ...) }
          rec.tStamp = st
          tStampOf[mo] = st
        end
      end
      return mo
    end)
  end
  local okU, fU = pcall(function() return gt.UpdateMoveObjectHeightStamp end)
  if okU and type(fU) == "function" then
    tGtPrev.UpdateMoveObjectHeightStamp = fU
    rawset(gt, "UpdateMoveObjectHeightStamp", function(self, mo, ...)
      if not bRemote and mo ~= nil and tStampOf[mo] then tStampOf[mo].sArgs = encList(select("#", ...), ...) end
      return fU(self, mo, ...)
    end)
  end
end
-- The water tool (TerrainEditMode, water): the game works a lake out from a point (PreviewLakeAddition), a change list is made
-- from that (CreateLakeAddOperationFromLakePreview) and committed; to empty a lake the list is made from the lake. Seen
-- 24/12/2026: nothing described either, the other games got them by the whole zoo being sent again.
local sLakePv, bLakeRemote = nil, false
local tLakeLater   -- a lake preview a local tool asked while the game's one was another player's
do
  for _, k in ipairs({ "PreviewLakeAddition", "CreateLakeAddOperationFromLakePreview", "CreateLakeRemoveOperation", "ResetPreviewLakeAddition" }) do
    local okF, f = pcall(function() return gt[k] end)
    if okF and type(f) == "function" then tGtPrev[k] = f end
  end
  if tGtPrev.PreviewLakeAddition and tGtPrev.CreateLakeAddOperationFromLakePreview and tGtPrev.CreateLakeRemoveOperation and tGtPrev.ResetPreviewLakeAddition then
    rawset(gt, "PreviewLakeAddition", function(self, ...)
      if not bRemote then
        -- the one lake preview of the game is busy with a lake of another player: this one is asked when that one is over
        if bLakeRemote then tLakeLater = table.pack(self, ...) return end
        sLakePv = encList(select("#", ...), ...)
      end
      return tGtPrev.PreviewLakeAddition(self, ...)
    end)
    -- While that preview is another player's, the local tools are kept off it: they would cancel it (the terrain tool cancels
    -- the lake preview at every frame when a brush is open and no button is held) or take it for their own.
    for _, k in ipairs({ "CancelPreviewLakeAddition", "ResetPreviewLakeAddition" }) do
      local okF, f = pcall(function() return gt[k] end)
      if okF and type(f) == "function" then
        tGtPrev[k] = f
        rawset(gt, k, function(...)
          if not bRemote and bLakeRemote then tLakeLater = nil return end
          if not bRemote and HD.lakeBusy and HD.lakeBusy() then return end   -- (what this player placed is being worked out again from it)
          return f(...)
        end)
      end
    end
    for _, k in ipairs({ "IsPreviewLakeAdditionDone", "IsPreviewLakeAdditionCommitableInTheory", "IsPreviewLakeAdditionCommitableInPractice" }) do
      local okF, f = pcall(function() return gt[k] end)
      if okF and type(f) == "function" then
        tGtPrev[k] = f
        rawset(gt, k, function(...) if not bRemote and bLakeRemote then return false end return f(...) end)
      end
    end
    rawset(gt, "CreateLakeAddOperationFromLakePreview", function(self, bAuto, ...)
      if not bRemote and bLakeRemote then return nil end   -- (that preview is not this player's)
      local cl = tGtPrev.CreateLakeAddOperationFromLakePreview(self, bAuto, ...)
      if not bRemote and cl ~= nil and sLakePv then tLake[cl] = "LAKE|add|" .. sLakePv .. "|" .. (bAuto and "1" or "0") end
      return cl
    end)
    rawset(gt, "CreateLakeRemoveOperation", function(self, id, ...)
      local sAt = not bRemote and id ~= nil and lakeAt(id) or nil
      local cl = tGtPrev.CreateLakeRemoveOperation(self, id, ...)
      if sAt and cl ~= nil then tLake[cl] = "LAKE|del|" .. sAt end
      return cl
    end)
  else
    L("water tool: functions not found, lakes go by the whole zoo")
  end
  -- the panel of a lake: its colours, its surface, how clean it is; for one lake or for all of them (the list comes back
  -- with one more lake in it each time)
  local okM, prevMod = pcall(function() return gt.CreateLakeModifyOperation end)
  if okM and type(prevMod) == "function" then
    tGtPrev.CreateLakeModifyOperation = prevMod
    rawset(gt, "CreateLakeModifyOperation", function(self, id, t, clPrev, ...)
      local sAt = not bRemote and id ~= nil and lakeAt(id) or nil
      local sBefore = clPrev ~= nil and tLake[clPrev] or nil
      local cl = prevMod(self, id, t, clPrev, ...)
      if sAt and cl ~= nil then
        if sBefore and sBefore:sub(1, 9) == "LAKE|mod|" then tLake[cl] = sBefore .. ";" .. sAt
        else tLake[cl] = "LAKE|mod|" .. enc(t) .. "|" .. sAt end
      end
      return cl
    end)
  end
end
local prevCreateTer = ed.CreateTerrainUndoOperationsHierarchy
rawset(ed, "CreateTerrainUndoOperationsHierarchy", function(self, ...)
  local h = prevCreateTer(self, ...)
  if not bRemote then nLastAssoc = nil end
  if not bRemote then tHier[h] = nil local okP, eP = pcall(function() patch(h) tHier[h] = { tPending = {}, tObjs = {}, tDel = {}, tDelName = {}, tOutlines = {}, tChunks = {}, tVolDel = {}, tSplines = {}, tTerOps = {}, tIds = {}, nMade = MPZ.nCoopMade } end) if not okP then L("patch error " .. tostring(eP)) end end
  return h
end)
local function xform(o)
  local p, q = o:GetPosition(), o:GetQuaternion()
  local f, u = q:GetF(), q:GetU()
  return table.concat({ f9(p:GetX()), f9(p:GetY()), f9(p:GetZ()), f9(f:GetX()), f9(f:GetY()), f9(f:GetZ()),
    f9(u:GetX()), f9(u:GetY()), f9(u:GetZ()), f9(o.GetScale and o:GetScale() or 1) }, "|")
end
HD.xform = xform
-- Part ids differ between the games for parts built after loading: tPeerIdOf[slot][my id] = that peer's id. A guest has one
-- peer, its host (slot 1); the host one table per guest.
local tPeerIdOf = {}
local function idsOf(k) k = k or 1 local t = tPeerIdOf[k] if not t then t = {} tPeerIdOf[k] = t end return t end
local tPeerId = idsOf(1)
local tStats = { nSent = 0, nRecv = 0, nOk = 0, nRefused = 0, nError = 0 }
-- the peers an action of this game goes to: a guest's host, or the host's guests that said a valid HELLO
local function peers()
  if MPZ.Link and MPZ.Link.sRole == "host" and MPZ.Link.Guests then return MPZ.Link.Guests() end
  return { 1 }
end
-- a part id in an outgoing frame: written as a mark that out() turns into each peer's own id for it
local function pid(id) return "\1" .. tostring(id) .. "\2" end
-- A game numbers the parts again when it loads a zoo that was changed since (seen 22/12/2026: part 2, the coach stop, was another part
-- in the guest's game). So once a session starts, the guest asks for the host's parts (name and place of each, IDS|LIST), pairs them with
-- its own and answers with the numbers that differ (IDS|MAP). What names a part waits until then, in order (tQueue).
local tMapped, tQueue = {}, {}
local PU = api.world.GetWorldAPIs().scenery_puppets
local function partList()
  local t = {}
  for id = 1, 30000 do
    local s = PL:GetPartResourceName(id)
    if s then
      local ok, p = pcall(function() local e = PU:PlacementIDToEntityID(id) return e and TRF:CalculateWorldPosition(e) end)
      if ok and p then t[#t + 1] = { id = id, s = s, x = p:GetX(), y = p:GetY(), z = p:GetZ() } end   -- the groups of a building have no place, and nothing names them
    end
  end
  return t
end
-- The new parts of a blueprint, each with its place: two of the same kind used to be told apart by the order of their numbers, which is not
-- the same in every game: moving one of them moved the other one there.
HD.atPlaces = function(t)   -- id -> name  =>  id -> { s, x, y, z } (no place: a group)
  local r = {}
  for id, s in pairs(t) do
    local ok, p = pcall(function() local e = PU:PlacementIDToEntityID(id) return e and TRF:CalculateWorldPosition(e) end)
    r[id] = ok and p and { s = s, x = p:GetX(), y = p:GetY(), z = p:GetZ() } or { s = s }
  end
  return r
end
HD.placesText = function(t)
  local r = {}
  for id, p in pairs(t) do r[#r + 1] = id .. "~" .. p.s .. (p.x and string.format("~%.2f~%.2f~%.2f", p.x, p.y, p.z) or "") end
  return table.concat(r, ",")
end
HD.placesOf = function(s)
  local t = {}
  for sItem in tostring(s or ""):gmatch("[^,]+") do
    local b = {} for x in (sItem .. "~"):gmatch("(.-)~") do b[#b + 1] = x end
    if tonumber(b[1]) and b[2] then t[tonumber(b[1])] = { s = b[2], x = tonumber(b[3]), y = tonumber(b[4]), z = tonumber(b[5]) } end
  end
  return t
end
-- pairs { my id, their id }, and how many of mine found nobody
HD.pairPlaces = function(mine, theirs)
  local g, r, nSkip = {}, {}, 0
  local function add(t, w) for id, p in pairs(t) do local x = g[p.s] if not x then x = { m = {}, t = {} } g[p.s] = x end x[w][#x[w] + 1] = { id = id, p = p } end end
  add(mine, "m") add(theirs, "t")
  for _, x in pairs(g) do
    -- the nearest ones first, over the whole kind: the ground can put a part a little higher or lower in another game
    local d = {}
    for i, a in ipairs(x.m) do for j, b in ipairs(x.t) do
      if a.p.x and b.p.x then
        local n = (a.p.x - b.p.x) ^ 2 + (a.p.y - b.p.y) ^ 2 * 0.1 + (a.p.z - b.p.z) ^ 2
        if n < 4 then d[#d + 1] = { n = n, i = i, j = j } end
      end
    end if #d > 200000 then break end end
    table.sort(d, function(a, b) return a.n < b.n end)
    local uM, uT = {}, {}
    for _, c in ipairs(d) do if not uM[c.i] and not uT[c.j] then uM[c.i], uT[c.j] = true, true r[#r + 1] = { x.m[c.i].id, x.t[c.j].id } end end
    local lM, lT = {}, {}
    for i, a in ipairs(x.m) do if not uM[i] then lM[#lM + 1] = a.id end end
    for j, b in ipairs(x.t) do if not uT[j] then lT[#lT + 1] = b.id end end
    table.sort(lM) table.sort(lT)
    if #lM == #lT then for i, id in ipairs(lM) do r[#r + 1] = { id, lT[i] } end else nSkip = nSkip + #lM end
  end
  return r, nSkip
end
HD.tPartsFor = {}   -- the same for a guest that was sent the zoo later than the others
local tStartParts = partList()   -- the zoo as the session found it: on the host, what the file sent to the guests holds
local function listText(t)
  local tNo, tNames, r = {}, {}, {}
  for i, p in ipairs(t) do
    if not tNo[p.s] then tNames[#tNames + 1] = p.s tNo[p.s] = #tNames end
    r[i] = string.format("%d,%d,%.2f,%.2f,%.2f", p.id, tNo[p.s], p.x, p.y, p.z)
  end
  return table.concat(tNames, ";") .. "|" .. table.concat(r, ";")
end
-- pairs the other game's list with this one's: { [their id] = my id }, and how many found nobody
local function pairParts(sNames, sList, tMine)
  local tNames = {} for x in sNames:gmatch("[^;]+") do tNames[#tNames + 1] = x end
  local tById, tCell, tUsed, r, tLeft, nLost = {}, {}, {}, {}, {}, 0
  local function cell(s, x, z, dx, dz) return s .. "|" .. (math.floor(x * 5 + 0.5) + (dx or 0)) .. "|" .. (math.floor(z * 5 + 0.5) + (dz or 0)) end
  for _, p in ipairs(tMine) do
    tById[p.id] = p
    local c = cell(p.s, p.x, p.z)
    local t = tCell[c] if not t then t = {} tCell[c] = t end
    t[#t + 1] = p
  end
  local function near(p, x, y, z) return math.abs(p.x - x) < 0.06 and math.abs(p.y - y) < 0.06 and math.abs(p.z - z) < 0.06 end
  for sId, n, sX, sY, sZ in sList:gmatch("(%d+),(%d+),([^,;]+),([^,;]+),([^,;]+)") do
    local id, x, y, z = tonumber(sId), tonumber(sX), tonumber(sY), tonumber(sZ)
    local s, p = tNames[tonumber(n)], tById[id]
    if p and x and y and z and s == p.s and near(p, x, y, z) then r[id] = id tUsed[id] = true
    elseif s and x and y and z then tLeft[#tLeft + 1] = { id = id, s = s, x = x, y = y, z = z } end
  end
  for _, q in ipairs(tLeft) do
    local pBest
    for dx = -1, 1 do for dz = -1, 1 do
      for _, p in ipairs(tCell[cell(q.s, q.x, q.z, dx, dz)] or {}) do if not tUsed[p.id] and near(p, q.x, q.y, q.z) then pBest = pBest or p end end
    end end
    if pBest then r[q.id] = pBest.id tUsed[pBest.id] = true else r[q.id] = false nLost = nLost + 1 end
  end
  return r, nLost
end
MPZ.CoopIds = { listText = listText, pairParts = pairParts }
local function theirId(k, id)
  id = tonumber(id)
  if not id then return nil end
  local t = idsOf(k)[id]
  if t then return t end
  return nil
end
local function known(id)
  if type(id) ~= "number" then return false end
  for _, k in ipairs(peers()) do if idsOf(k)[id] or not tMapped[k] then return true end end
  return #peers() == 0
end
-- The group of a part. The game keeps walls, floors and buildings (all that stands on a grid) in a group, a part of its own with no place
-- (Scenery/SubModePlacement, _EnsureGroupForGridObject), and does not save those that are in none: a building placed by another
-- player was there until the zoo was saved, and gone once it was loaded (one PC, 25/12/2026). So what was placed or moved says its group,
-- in the last field with what the ground does: "T<n>G<a name for it in this message>:<other parts of that group, three at most>". A group has
-- another number in each game and nothing to find it by: it is found by one of those parts. "T<n>G<name>N": the group was just made here
-- (a new building, or one taken apart), the others make one too. An id between \5 and \6 is 0 for a peer that does not know it.
HD.SG = api.world.GetWorldAPIs().scenery_group
HD.newIds = function(rec)   -- the parts of this message: new ones (true), moved ones (false); and what was read of the groups
  local t = { tMemo = {} }
  for _, p in ipairs(rec.tObjs) do t[p.obj:GetPlacementPartID()] = p.sKind == "PLACE" end
  return t
end
HD.lastField = function(nT, id, tNew)
  local s = nT ~= nil and tostring(nT) or ""
  local ok, sG = pcall(function()
    local g = HD.SG:TryGetBuildingGroupForPart(id)
    if type(g) ~= "number" or g <= 0 or g >= 0xffffffff then return "" end   -- (no group; never ask the game about number -1)
    if not PL:HasCommittedData(g) then return "G" .. g .. "N" end
    local x = tNew.tMemo[g]
    if not x then   -- (read once for the whole message: a building can have hundreds of parts)
      x = { tStay = {}, tMoved = {} } tNew.tMemo[g] = x
      for _, m in ipairs(HD.SG:GetGroupMembers(g) or {}) do
        if #x.tStay >= 3 then break end
        if tNew[m] ~= true and PL:GetPartResourceName(m) and (known(m) or HD.sentNow(m)) then
          local l = tNew[m] == nil and x.tStay or x.tMoved   -- (a part moved by this same message may be changing group itself: only if there is no other)
          if #l < 4 then l[#l + 1] = m end
        end
      end
    end
    local r = {}
    for _, l in ipairs({ x.tStay, x.tMoved }) do
      for _, m in ipairs(l) do if m ~= id and #r < 3 then r[#r + 1] = "\5" .. m .. "\6" end end
      if #r > 0 then break end
    end
    return "G" .. g .. (#r > 0 and ":" .. table.concat(r, ",") or "")
  end)
  if not ok then L("group of part " .. tostring(id) .. ": " .. tostring(sG)) sG = "" end
  if s == "" and sG == "" then return "" end
  return "|T" .. s .. sG
end
local tBpMineOf, tBpTheirsOf = {}, {}   -- per peer: new parts of each blueprint placed here / reported by that peer, oldest first
local function bpq(t, k) k = k or 1 t[k] = t[k] or {} return t[k] end
HD.tBpLate = {}
HD.bpFar = function(tP, mine, theirs)   -- how many of these pairs are more than half a metre apart
  local n = 0
  for _, p in ipairs(tP) do local x, y = mine[p[1]], theirs[p[2]] if x and y and x.x and y.x and (x.x - y.x) ^ 2 + (x.z - y.z) ^ 2 > 0.25 then n = n + 1 end end
  return n
end
-- is it still there: most of its parts, by number and name
HD.bpLive = function(t)
  local n, nAll = 0, 0
  for id, p in pairs(t) do nAll = nAll + 1 local ok, sName = pcall(PL.GetPartResourceName, PL, id) if ok and sName and sName == p.s then n = n + 1 end end
  return n * 2 >= nAll
end
-- Which building is this answer about? They come in the order of the buildings, but one may never come, or after its time (HD.bpNo), and a building may
-- have been undone and placed again at the same spot meanwhile. The places of the parts tell: first of all the one that waits longest, then those given
-- up, those behind it, and those that were answered already (the newest answer counts); one that is gone here only if nothing else fits.
HD.tBpHad = {}
HD.bpWhich = function(k, tMine, theirs)
  local tLate, tHad = HD.tBpLate[k] or {}, HD.tBpHad[k] or {}
  HD.tBpLate[k], HD.tBpHad[k] = tLate, tHad
  local c = {}
  if tMine[1] then c[1] = { tMine, 1 } end
  for i = 1, #tLate do c[#c + 1] = { tLate, i } end
  for i = 2, #tMine do c[#c + 1] = { tMine, i } end
  for i = #tHad, 1, -1 do c[#c + 1] = { tHad, i } end
  local pick, pickGone
  for _, x in ipairs(c) do
    local t = x[1][x[2]]
    local tP, nSkip = HD.pairPlaces(t, theirs)
    if #tP > 0 and HD.bpFar(tP, t, theirs) * 2 <= #tP then
      x.tP, x.nSkip = tP, nSkip
      if HD.bpLive(t) then pick = x break end
      pickGone = pickGone or x
    end
  end
  pick = pick or pickGone or c[1] and c[1][1] == tMine and c[1]
  if not pick then return nil end
  local l, n = pick[1], pick[2]
  local t = table.remove(l, n)
  if l == tMine and n > 1 then
    L("no answer about a ready-made building from " .. k .. ", one after it is there")
    for _ = 1, n - 1 do tLate[#tLate + 1] = table.remove(tMine, 1) end
  end
  while #tLate > 5 do table.remove(tLate, 1) end
  tHad[#tHad + 1] = t
  if #tHad > 5 then table.remove(tHad, 1) end
  if not pick.tP then pick.tP, pick.nSkip = HD.pairPlaces(t, theirs) end
  return t, pick.tP, pick.nSkip
end
local function matchBlueprints(k)
  k = k or 1
  local tBpMine, tBpTheirs, tPeerId = bpq(tBpMineOf, k), bpq(tBpTheirsOf, k), idsOf(k)
  while #tBpTheirs > 0 do
    local theirs = table.remove(tBpTheirs, 1)
    local mine, tP, nSkip = HD.bpWhich(k, tBpMine, theirs)
    if not mine then L("an answer about a ready-made building nobody waits for (peer " .. k .. ")") return end
    local r = {}
    for i, p in ipairs(tP) do tPeerId[p[1]] = p[2] r[i] = p[2] .. ":" .. p[1] end
    local nFar = HD.bpFar(tP, mine, theirs)   -- (paired by their order only: the building stands elsewhere, or another way round, in that game)
    L("blueprint ids matched=" .. #r .. " unmatched=" .. nSkip .. " more than half a metre apart=" .. nFar .. " (peer " .. k .. ")")
    if #r > 0 then N.send_to(k, "IDMAP|" .. table.concat(r, ",")) end
    if MPZ.CoopFlush then MPZ.CoopFlush(k) end
  end
end
-- sends to every peer, each with its own ids for the parts marked by pid(); a peer that does not know one of them gets nothing
-- What goes to one peer goes in order. A message waits (tQueue) until that peer's numbers are known; and, after that, while it names a part
-- whose own message was sent but not answered yet: the answer brings the number (tPend).
local tPend = {}
HD.sentNow = function(id)   -- (told, not answered yet; or still to be told, behind what waits)
  for _, tP in pairs(tPend) do if tP[id] then return true end end
  local b = false
  for _, q in pairs(tQueue) do for _, s in ipairs(q) do HD.ofPlaces(s, function(n) b = b or n == id end) end end
  return b
end
local uncovered
-- The game gives the number of a deleted part to a new one. What one player tells of the old part while the other has already made the new one (one of
-- them was in the hub, and a minute of messages waits) moved another object. HD.tGone: parts player k deleted itself, nothing is told to it of them;
-- HD.tGoing: numbers of parts deleted here: d deletes player k has not answered yet, n times it was asked which part has the number now and has not said so
-- yet (asked just before it is told: OK|NUM, and OK|NUMA back, in the order of everything else), bUntold: another part has the number here since, and k has not been told.
-- HD.stale: what k says of that number is about an older part. HD.tAliasOf: what waits here about an older part goes by a number of its own (HD.aside).
HD.tGone, HD.tGoing, HD.tDelOut, HD.tNumAsk, HD.tAliasOf = {}, {}, {}, {}, {}
HD.goneThere = function(k, s)   -- player k has deleted these parts itself
  if HD.nWho == -1 then return end   -- (no: this player has, by an undo made here as a change of its own)
  local t, u = HD.tGone[k] or {}, HD.tGoing[k] or {}
  HD.tGone[k] = t
  for x in s:gmatch("(%d+)~?[^,]*") do
    local id = tonumber(x)
    -- (an older part than the one with that number now: what waits about that one is not told any more. It was, up to a minute later, and took away the
    -- next part with that number there; and the newer one's own delete was not told.)
    if HD.stale(k, id) then
      local e = u[id]
      for al, w in pairs(HD.tAliasOf[k] or {}) do if w.id == id and w.nAsk <= e.nAsk - e.n then t[al] = 2 end end
    else t[id] = true end
  end
end
HD.isGone = function(k, id) local t = HD.tGone[k] return t ~= nil and t[id] ~= nil and (t[id] == 2 or id > 1000000000 or PL:GetPartResourceName(id) == nil) end   -- (there again: the delete was undone)
HD.backAgain = function(k, s)   -- (told of, so it is here, or was until now: that player's delete had been undone)
  local t, bDel = HD.tGone[k], s:sub(1, 7) == "DELETE|"
  for x in s:gmatch("[\1\3\5](%d+)") do local id = tonumber(x) if t[id] == true and (bDel or PL:GetPartResourceName(id) ~= nil) then t[id] = nil end end
end
HD.numGiven = function(k, n)   -- player k is about to tell which part has its number n now: whatever had it before is gone there
  HD.tGone[k] = HD.tGone[k] or {}
  for id, v in pairs(idsOf(k)) do if v == n then HD.tGone[k][id] = 2 end end
end
HD.stale = function(k, id) local e = HD.nWho ~= -1 and HD.tGoing[k] and HD.tGoing[k][id] return e and (e.n > 0 or e.d > 0 and e.bUntold) or false end
HD.nowNew = function(k, id, bWait)   -- a part made a moment ago has this number now (bWait: that player is told later)
  local t, e = HD.tGone[k], HD.tGoing[k] and HD.tGoing[k][id]
  if t then t[id] = nil end
  if not e then return end
  e.bUntold = bWait
  if not bWait then e.n, e.nAsk = e.n + 1, e.nAsk + 1 HD.tNumAsk[#HD.tNumAsk + 1] = { k = k, id = id } end
end
HD.numAsk = function() HD.bNumHold = nil local t = HD.tNumAsk if t[1] then HD.tNumAsk = {} for _, x in ipairs(t) do N.send_to(x.k, "OK|NUM|" .. x.id) end end end   -- (just before what tells the number)
HD.numRead = function(k, id) local e = HD.tGoing[k] and HD.tGoing[k][id] if e and e.n > 0 then e.n = e.n - 1 end end
HD.delGoes = function(k, s)
  local t = HD.tGoing[k] or {}
  HD.tGoing[k] = t
  for x in s:gmatch("\1(%d+)\2") do
    local id = tonumber(x)
    local e = t[id] or { d = 0, n = 0, nAsk = 0 }
    t[id] = e
    e.d = e.d + 1
  end
end
HD.delDone = function(k, id)   -- a delete player k has answered, or need not be told
  local a = HD.tAliasOf[k] and HD.tAliasOf[k][id]
  local e = HD.tGoing[k] and HD.tGoing[k][a and a.id or id]
  if e and e.d > 0 then e.d = e.d - 1 end
end
HD.delOver = function(k)   -- player k answered the oldest delete it was sent
  for _, id in ipairs(HD.tDelOut[k] and table.remove(HD.tDelOut[k], 1) or {}) do HD.delDone(k, id) end
end
HD.ofPlaces = function(s, f)
  local n = s:match("^PLACE|(%d+)|")
  if n then f(tonumber(n)) elseif s:sub(1, 6) == "PARTS|" or s:sub(1, 7) == "CHUNKS|" then for id in s:gmatch("PLACE\29(%d+)\29") do f(tonumber(id)) end end
end
local function trySend(k, s)   -- true: gone (or lost for good), false: it has to wait
  if not tMapped[k] then return false end
  local bGone, tNo = false, {}   -- (tNo: deletes that player need not be told, it has done them itself)
  if s:sub(1, 7) == "DELETE|" and HD.tGone[k] then
    local t, n = {}, 0
    for x in s:sub(8):gmatch("[^,]+") do local id = tonumber(x:match("^\1(%d+)\2") or "") n = n + 1 if id and HD.isGone(k, id) then tNo[#tNo + 1] = id else t[#t + 1] = x end end
    if #t == 0 and n > 0 then for _, id in ipairs(tNo) do HD.delDone(k, id) end return true end
    if #t < n then s = "DELETE|" .. table.concat(t, ",") end
  end
  local bMissing, bWait = false, false
  local function notTold() if s:sub(1, 7) == "DELETE|" then for id in s:gmatch("\1(%d+)\2") do HD.delDone(k, tonumber(id)) end end for _, id in ipairs(tNo) do HD.delDone(k, id) end return true end
  local tP = tPend[k] or {}
  local bBp = #bpq(tBpMineOf, k) > 0   -- a blueprint whose parts that peer has not told yet
  local function num(id, sNone) if HD.isGone(k, tonumber(id)) then bGone = bGone or sNone == nil return sNone or "?", true end local t = theirId(k, id) if t then return tostring(t) end if tP[tonumber(id)] or bBp then bWait = true else bMissing = sNone == nil or bMissing end return sNone or "?" end
  -- \1id\2: without it the message means nothing. \3id\4: only that setting, or that item of a list, is dropped
  local bList, nNone = s:sub(1, 6) == "PARTS|", 0
  local sK = s:gsub("\5(%d+)\6", function(id) return num(id, "0") end):gsub("\3(%d+)\4", function(id) local r, b = num(id, "0") if r == "0" and not b then nNone = nNone + 1 end return r end):gsub("\1(%d+)\2", function(id) return num(id) end)
  if bWait then return false end
  if bGone then L("not told to " .. k .. ", it has deleted that part itself: " .. sK:sub(1, 60)) return notTold() end
  if bMissing or bList and nNone > 0 then
    tStats.nLost = (tStats.nLost or 0) + 1
    if uncovered and not MPZ.bInCommit then uncovered("a part peer " .. k .. " does not have", k, false) end   -- (in a commit, it is counted there)
  end
  if bMissing then L("NOT SENT to peer " .. k .. " (it does not know a part of it): " .. sK:sub(1, 80)) return notTold() end
  -- A new part may carry the number of one deleted before: what was known of that number is about the old one, and a move sent before the
  -- answer came went to another object in that peer's game.
  -- (And while the answer about that old one is still on its way the new one waits: that answer was taken for the new one's, and a delete
  -- sent just after took away another object in that peer's game.)
  local n = s:match("^PLACE|(%d+)|")
  if n and tP[tonumber(n)] then return false end
  local bChunks = s:sub(1, 7) == "CHUNKS|"   -- (pieces of path with the parts of the same selection: answered as PARTS)
  if bList or bChunks then
    for id in s:gmatch("PLACE\29(%d+)\29") do if tP[tonumber(id)] then return false end end
    for id in s:gmatch("PLACE\29(%d+)\29") do idsOf(k)[tonumber(id)] = nil end
  end
  if n then idsOf(k)[tonumber(n)] = nil end
  if n or bList or bChunks then
    tP = tPend[k] or {} tPend[k] = tP
    if n then tP[tonumber(n)] = api.time.GetTotalTimeUnscaled() end
    if bList or bChunks then for id in s:gmatch("PLACE\29(%d+)\29") do tP[tonumber(id)] = api.time.GetTotalTimeUnscaled() end end
  end
  HD.ofPlaces(s, function(id) HD.nowNew(k, id) end)
  if HD.tNumAsk[1] and not HD.bNumHold then HD.numAsk() end
  if s:sub(1, 7) == "DELETE|" then
    local t = {} for id in s:gmatch("\1(%d+)\2") do t[#t + 1] = tonumber(id) end
    HD.tDelOut[k] = HD.tDelOut[k] or {}
    table.insert(HD.tDelOut[k], t)
    for _, id in ipairs(tNo) do HD.delDone(k, id) end
  end
  L("send to " .. k .. " " .. sK:sub(1, 400) .. " -> " .. tostring(N.send_to(k, sK)))
  HD.keepSent(k, sK)
  return true
end
-- What the other game refuses is told once more a little later, up to three times: what it lacked then (a part, a fence, a piece of path) is
-- often put right meanwhile. Only then it is a difference, and that one is looked for in the background (heal.lua) wherever the zoos can be compared.
HD.tRetry = { PIPE = true, TRACK = true, RIDE = true, RIDEDEL = true, RIDEMOVE = true, GATE = true, RIDECOL = true, TRAINS = true, LAKE = true, PATH = true, OUTLINE = true, SET = true, RPRINT = true }
HD.tNoSee = { PIPE = true, TRACK = true, RIDE = true, RIDEDEL = true, RIDEMOVE = true, GATE = true, RIDECOL = true, TRAINS = true, RPRINT = true, SET = true, PARTS = true }   -- (nothing compares these)
HD.tSent, HD.tTold, HD.tLater, HD.tRetryAt = {}, {}, {}, { 4, 12, 40 }
HD.tOutN, HD.tInN = {}, {}   -- (a guest: how many of each kind were sent to the host, and how many it answered; see HD.ownFirst)
HD.keepSent = function(k, s)
  local c = s:match("^%u+")
  if c then HD.tOutN[c] = (HD.tOutN[c] or 0) + 1 end
  if not HD.tRetry[c] or c == "SET" and not HD.tRideSet[s:match("^SET|([^|]*)") or ""] then return end
  local t = HD.tSent[k] or {} HD.tSent[k] = t
  t[c] = t[c] or {}
  table.insert(t[c], s)
  if #t[c] > 200 then table.remove(t[c], 1) end
end
HD.answer = function(k, a)   -- -> the message this one answers (each kind is answered in the order it was sent)
  if a[2] == "SET" and not HD.tRideSet[a[3] or ""] then return nil end
  local t = HD.tSent[k] and HD.tSent[k][a[2]]
  local s = t and table.remove(t, 1)
  if s and a[1] == "OK" then HD.tTold[k .. s] = nil end
  return s
end
HD.tUnsaid = {}   -- what this player took back since: refused by another game, it is not told again
HD.unsaid = function(e, bBack) for _, s in ipairs(e and e.tMsg or {}) do HD.tUnsaid[s] = bBack or nil end end
HD.failed = function(k, a, s, sWhy)
  if a[3] == "synchronising" then return end
  if s and HD.tUnsaid[s] then HD.tTold[k .. s] = nil L("refused, and taken back here meanwhile: " .. s:sub(1, 60)) return end
  if a[2] == "LAKE" and tostring(a[3]):find("no water can be put there", 1, true) then
    -- (not told again: 48 times refused in 13 minutes, each time with the tool of the other player put aside, 27/12/2026. The lakes are compared, once.)
    if s then HD.tTold[k .. s] = nil end
    L("no water there in the game of " .. k .. ": the lakes are compared")
    if MPZ.sCoopPeer and s and s:sub(1, 9) == "LAKE|add|" and MPZ.Lobby and MPZ.Lobby.Announce then
      pcall(MPZ.Lobby.Announce, "Le jeu de l'hôte refuse l'eau que vous venez de placer : elle est retirée.", "The host's game does not accept the water you just placed: it is taken away.", true)
    end
    return
  end
  if s and not MPZ.bNoRetry and not MPZ.bAutoLoad then
    local n = (HD.tTold[k .. s] or 0) + 1
    HD.tTold[k .. s] = n
    if HD.tRetryAt[n] then
      HD.tLater[#HD.tLater + 1] = { t = api.time.GetTotalTimeUnscaled() + HD.tRetryAt[n], k = k, s = s }
      L("told again in " .. HD.tRetryAt[n] .. " s: " .. s:sub(1, 60) .. " (" .. sWhy:sub(1, 120) .. ")")
      return
    end
    HD.tTold[k .. s] = nil
  end
  if HD.hostBack and HD.hostBack(k, a, s, sWhy) then return end
  uncovered(sWhy, k, HD.tNoSee[a[2]] or false, s)
end
HD.toPeer = function(k, s) local q = tQueue[k] if q or not trySend(k, s) then if not q then q = {} tQueue[k] = q end q[#q + 1] = s end end   -- (to that one alone, after what waits for it)
HD.laterTick = function()
  local t = api.time.GetTotalTimeUnscaled()
  if HD.bLakesDue and t - (HD.tLakesAsk or 0) >= 3 then HD.lakesAsk() end
  for i = #HD.tLater, 1, -1 do local x = HD.tLater[i] if t >= x.t then table.remove(HD.tLater, i) if HD.tUnsaid[x.s] then HD.tTold[x.k .. x.s] = nil elseif tMapped[x.k] then HD.toPeer(x.k, x.s) end end end
end
local function flush(k)
  local q = tQueue[k]
  if not q or not tMapped[k] then return end
  local n = 0
  while q[1] do
    if not trySend(k, q[1]) then break end
    table.remove(q, 1) n = n + 1
  end
  if not q[1] then tQueue[k] = nil end
  if n > 0 then L("sent to " .. k .. " what waited: " .. n .. ", left " .. #q) end
end
-- sends to every peer, each with its own ids for the parts marked by pid()
local function out(s, nExcept)
  if HD.tHeld then HD.held() end   -- (in the order things were done)
  if MPZ.bCoopMute then L("MUTED (test of the drift watch): " .. s) return end   -- tests only: makes the two zoos differ on purpose
  tStats.nSent = tStats.nSent + 1
  if HD.touched then HD.touched(s) end
  HD.tUnsaid[s] = nil
  if not nExcept and not MPZ.sCoopPeer and (s:sub(1, 8) == "BARRIER|" or s:find("^[UR][NE]DO|BARRIER")) then HD.fenceEdit(0, HD.fencePos(s)) end
  if MPZ.bInCommit then HD.tSentNow[#HD.tSentNow + 1] = s if HD.isStep(s) then HD.sStep = (HD.sStep and HD.sStep .. "\30" or "") .. HD.stepName(s) end end
  for _, k in ipairs(peers()) do
    if k ~= nExcept then
      local q = tQueue[k]
      if HD.tGone[k] then HD.backAgain(k, s) end
      if q then HD.ofPlaces(s, function(id) HD.aside(k, id, q) HD.nowNew(k, id, true) end) end
      if s:sub(1, 7) == "DELETE|" then HD.delGoes(k, s) end
      if q or not trySend(k, s) then if not q then q = {} tQueue[k] = q end q[#q + 1] = s end
    end
  end
end
HD.send = out
-- the answer to a PLACE or PARTS came: the numbers it brought may free what waits
-- (HD.theirs: a part that peer made got a number here. An answer still on its way about an older part of that number says nothing about it.)
-- (What still waits for that player speaks of the older part of that number: it moved or deleted the new one in its game, which was away in the hub for
-- a minute. The older part goes on under a number of its own, above any the game gives.)
HD.nAside, HD.tAside = 1000000000, {}
HD.aside = function(k, id, q)
  local al, n = HD.nAside + 1, 0
  local function swap(a, b) return function(x) if tonumber(x) == id then n = n + 1 return a .. al .. b end end end
  local bNew, nDel = false, 0
  for i, s in ipairs(q) do
    local n0 = n
    HD.ofPlaces(s, function(x) bNew = bNew or x == id end)
    q[i] = s:gsub("\1(%d+)\2", swap("\1", "\2")):gsub("\3(%d+)\4", swap("\3", "\4")):gsub("\5(%d+)\6", swap("\5", "\6")):gsub("^PLACE|(%d+)|", swap("PLACE|", "|")):gsub("PLACE\29(%d+)\29", swap("PLACE\29", "\29"))
    if n > n0 and s:sub(1, 7) == "DELETE|" then nDel = nDel + 1 end
  end
  local tP = tPend[k]
  if n == 0 then return end
  HD.nAside = al
  -- (known there as id; or not yet: its own message still waits, and tells it as al)
  local u = HD.tGoing[k] or {}
  HD.tAliasOf[k] = HD.tAliasOf[k] or {}
  if not bNew then HD.tAliasOf[k][al] = { id = id, nAsk = u[id] and u[id].nAsk or 0 }
  elseif u[id] then u[id].d, u[al] = math.max(0, u[id].d - nDel), { d = nDel, n = 0, nAsk = 0 } end
  idsOf(k)[al] = idsOf(k)[id]
  if HD.tGone[k] then HD.tGone[k][al] = HD.tGone[k][id] end
  local t = HD.tAside[k] or {}
  HD.tAside[k] = t
  if tP and tP[id] and tP[id] > 0 and not t[id] then tP[al] = tP[id] t[id] = al end   -- (its own answer is still to come)
end
HD.theirs = function(k, id, nTheirs)
  local tP, q = tPend[k], tQueue[k]
  if q and type(id) == "number" then HD.aside(k, id, q) end
  idsOf(k)[id] = nTheirs
  if type(id) == "number" then HD.made(id) HD.nowNew(k, id) HD.bNumHold = true end   -- (asked with the answer that tells the number)
  if tP and tP[id] then tP[id] = -math.abs(tP[id]) end
end
HD.told = function(k, id, nTheirs)
  local tP, t = tPend[k], HD.tAside[k]
  if t and t[id] then idsOf(k)[t[id]] = nTheirs elseif not (tP and tP[id] and tP[id] < 0) then idsOf(k)[id] = nTheirs end
end
local function answered(k, ids)
  local tP, t = tPend[k], HD.tAside[k]
  for _, id in ipairs(ids) do
    if tP then tP[id] = nil if t and t[id] then tP[t[id]] = nil end end
    if t then t[id] = nil end
  end
  flush(k)
end
HD.tAnsAt = {}
local function lateFlush()   -- an answer that never came: no reason to keep the rest back
  local t = api.time.GetTotalTimeUnscaled()
  for k, tP in pairs(tPend) do
    local b = false
    local K = MPZ.Link or {}
    if HD.away() or HD.bSettling or #(MPZ.Coop and MPZ.Coop.tInject or {}) + #(K.tAhead or {}) + #(K.tBuf or {}) > 0 or MPZ.Link and MPZ.Link.Away and MPZ.Link.Away(k) then for id, t0 in pairs(tP) do tP[id] = t0 < 0 and -t or t end end   -- (in the hub, that player or this one, whose answers wait until it is back and has read all that came: the time does not count)
    -- (nor as long as that player still answers what it was sent before: a long row waits there. Four minutes at most)
    local nAns = HD.tAnsAt[k] or 0
    for id, t0 in pairs(tP) do local n = t - math.abs(t0) if n > 30 and (t - nAns > 30 or n > 240) then tP[id] = nil b = true end end
    if b then flush(k) return end
  end
  -- (a ready-made building takes longer: it waits for what that player holds in hand)
  for k, q in pairs(tBpMineOf) do
    local w = HD.tBpAt[k]
    if not q[1] then HD.tBpAt[k] = nil
    elseif not w or w.q ~= q[1] or MPZ.Link and MPZ.Link.Away and MPZ.Link.Away(k) then HD.tBpAt[k] = { q = q[1], t = t }
    elseif t - w.t > 45 then
      local l = HD.tBpLate[k] or {}
      HD.tBpLate[k] = l
      l[#l + 1] = q[1]
      if #l > 5 then table.remove(l, 1) end
      L("no answer about a ready-made building from " .. k .. ": what came after it goes on")
      HD.bpNo(k)
      return
    end
  end
end
-- A ready-made building that was refused, or never answered: its parts have no numbers in that game. What was told since waited for them, for
-- ever, and everything after it with it (builds, undo, fences; found 27/12/2026). -> its parts here
HD.tBpAt = {}
HD.bpNo = function(k)
  local t = table.remove(bpq(tBpMineOf, k), 1)
  HD.tBpAt[k] = nil
  flush(k)
  return t or {}
end
MPZ.CoopFlush = flush
-- What another player built was paid for in that player's game. Two players who spend the last of the money at the same moment, or the host's
-- cash told just before the action, left too little here: the action was refused, and the zoos differed. It is done all the same, the
-- shared money only goes down by its price (below zero if it must).
MPZ.nCashLoan = 0
HD.lend = function()
  local W = api.world.GetWorldAPIs()
  local ok, b = pcall(function()
    if MPZ.nCashLoan ~= 0 or W.money:HasUnlimitedCash() then return false end
    local n = tonumber(tostring(W.money:GetCash()))
    if not n or n > 5e6 then return false end
    W.money:SetCash(n + 1e7)
    MPZ.nCashLoan = 1e7
    return true
  end)
  return ok and b
end
-- The game's options "no collision for objects / rides / the ground" belong to each player, and two grounds are never the same to the last
-- centimetre: a burrow entrance that stood in its player's game was "obstructed" in the host's, twelve times out of twelve (26/12/2026). What
-- stands in the game it comes from may stand here: once refused, it is tried with these checks off, and the player's own options come back.
MPZ.tFreed = MPZ.tFreed or {}
HD.tChecks = { "SceneryObstruction", "TerrainObstruction", "CoasterObstruction", "AnimalNavigationTerrainObstruction" }
HD.checks = function() local r = {} for i, s in ipairs(HD.tChecks) do local ok, b = pcall(function() return api.gamevolatileconfig["GetDisable" .. s]() end) r[i] = not ok and "?" or b and "off" or "on" end return table.concat(r, "/") end
HD.free = function()
  local b = false
  for _, s in ipairs(HD.tChecks) do
    local ok, err = pcall(function()
      local C = api.gamevolatileconfig
      if C["GetDisable" .. s]() == false then MPZ.tFreed[s] = true C["SetDisable" .. s](true) b = true end
    end)
    if not ok then MPZ.tFreed[s] = nil L("collision option " .. s .. ": " .. tostring(err)) end
  end
  return b
end
HD.payBack = function()
  for s in pairs(MPZ.tFreed) do
    local ok, err = pcall(function() api.gamevolatileconfig["SetDisable" .. s](false) end)
    if ok then MPZ.tFreed[s] = nil else L("collision option " .. s .. " not put back: " .. tostring(err)) end
  end
  local n = MPZ.nCashLoan
  if n == 0 then return end
  MPZ.nCashLoan = 0
  local ok, err = pcall(function() local W = api.world.GetWorldAPIs() W.money:SetCash(tonumber(tostring(W.money:GetCash())) - n) end)
  if not ok then L("money lent for an action not taken back: " .. tostring(err)) end
end
HD.tBuild = { FENCEFIX = true, PLACE = true, PARTS = true, MOVE = true, DELETE = true, BLUEPRINT = true, PATH = true, DELCHUNK = true, DELVOL = true, OUTLINE = true, TERRAIN = true, STAMP = true, BARRIER = true, HANDLES = true, CHUNKS = true, LAKE = true, LAKEOP = true }
-- (these make a step for undo too: counted, or the names of the steps would be one off. They put this player's tool aside themselves.)
HD.tRideStep = { TRACK = true, RIDE = true, RIDEDEL = true, RIDEMOVE = true, GATE = true, RIDECOL = true, PIPE = true }
-- a refused action of another player, once more with the money it takes and without the collision checks
HD.tTwice = { PLACE = true, PARTS = true, BLUEPRINT = true, BARRIER = true, DELCHUNK = true }
HD.again = function(h, a, r)
  if not HD.tBuild[a[1]] or tostring(r):sub(1, 8) ~= "REFUSED|" or tostring(r):find("missing", 1, true) then return r end   -- (what is missing is no matter of money)
  if a[1] == "LAKE" and tostring(r):find("no water can be put there", 1, true) then return r end   -- (the shape of the ground says so: always the same answer)
  -- (what stood in the way may only have been passing: once more, half a second later, before anything else is tried)
  if HD.tTwice[a[1]] and not tostring(r):find("synchronising", 1, true) and not tostring(r):find("understood", 1, true) then
    for _ = 1, 30 do coroutine.yield() end
    if not MPZ.bFrozen then
      local ok, r2 = pcall(h, a)
      if ok then r = r2 end
      if ok and tostring(r2):sub(1, 3) == "OK|" then L("refused, and accepted half a second later: " .. a[1]) return r2 end
    end
  end
  local sChecks = HD.checks()
  local bLent, bFree = HD.lend(), HD.free()
  if not (bLent or bFree) then return r end
  local ok, r2 = pcall(h, a)
  HD.payBack()
  L("refused (" .. tostring(r):sub(1, 60) .. "), tried again" .. (bLent and " with the money it takes" or "") .. (bFree and " without collisions (here: " .. sChecks .. ")" or "") .. " -> " .. tostring(r2):sub(1, 60))
  return ok and r2 or r
end
-- Undo takes back the last step of each game, and with several players building at once the last step is not the same one everywhere: an
-- undo took away one thing here and another there, and for a part that was moved nothing ever noticed. Each game keeps the names of its
-- steps (what was placed or moved, and where: the same text in every game; "?" when it cannot be named), the undo says which one it took
-- back, and a game whose last step is another one refuses it: only that player's zoo is then put right.
HD.tSteps, HD.tUndone, HD.tEcho = {}, {}, {}   -- (tEcho: see HD.echo)
HD.stepName = function(s)
  local a = {} for x in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = x end
  local c = a[1]
  if c == "PLACE" then return "P" .. tostring(a[3]) .. " " .. table.concat(a, " ", 4, math.min(6, #a)) end
  if c == "MOVE" then return "M" .. table.concat(a, " ", 3, math.min(5, #a)) end
  if c == "PARTS" then
    local b = {} for x in ((a[2] or ""):match("^[^\30]*") .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    local i = b[1] == "PLACE" and 4 or 3
    return "S" .. select(2, (a[2] or ""):gsub("\30", "")) .. " " .. table.concat(b, " ", i, math.min(i + 2, #b))
  end
  if c == "DELETE" then   -- (asked before it is done: the first part is still there to say where it stood)
    local id, sName = (a[2] or ""):match("(%d+)[^~]*~?([^,]*)")
    local ok, sAt = pcall(function()
      local e = api.world.GetWorldAPIs().scenery_puppets:PlacementIDToEntityID(tonumber(id))
      local p = e and TRF:CalculateWorldPosition(e)
      return p and string.format("%.2f %.2f %.2f", p:GetX(), p:GetY(), p:GetZ())
    end)
    return "D" .. select(2, (a[2] or ""):gsub(",", "")) .. tostring(sName) .. " " .. (ok and sAt or "")
  end
  -- (these name nothing by number: the same text everywhere)
  if c == "BARRIER" then local t = {} for x in HD.fencePos(s):gmatch("[^;]+") do t[#t + 1] = x if #t == 12 then break end end return c .. #s .. " " .. table.concat(t, " ") end
  if c == "FENCEFIX" or c == "TERRAIN" and a[9] == "fix" or c == "LAKE" and a[5] == "fix" then return "~" end   -- (put right in this game alone: no other one has such a step)
  if c == "PATH" or c == "DELVOL" or c == "DELCHUNK" or c == "OUTLINE" then return c .. #s .. " " .. (s:sub(#c + 2, 60):gsub("[|%c]", " ")) end
  -- (with their place: an undo of one that a game had not been able to build took away the one built before it there, found 27/12/2026)
  if c == "BLUEPRINT" then return "?" .. c .. " " .. table.concat(a, " ", 3, math.min(5, #a)) end
  if c == "STAMP" or c == "LAKE" then return "?" .. c .. " " .. (s:sub(#c + 2, 80):gsub("[|%c]", " ")) end
  return "?" .. tostring(c)
end
HD.lastReal = function() local t, i = HD.tHist, #HD.tHist while t[i] and t[i].bGhost do i = i - 1 end return t[i] end
-- nobody's step: with nothing in it, one the game added, or something put right in the background. It goes with the step under it (a repair that came
-- in on top of a player's last change blocked that player's undo, "somebody else has built"; what is different then is put right again)
HD.loose = function(e) return e.bEmpty or e.bFix and #e.t == 0 end
HD.isStep = function(s) local c = s:match("^[^|]*") return HD.tBuild[c] or HD.tRideStep[c] or false end
HD.step = function(s, bMine)   -- (bMine: made by this player)
  HD.tUndone = {}
  if bMine then HD.tAlone = {} end
  local t = HD.tSteps
  t[#t + 1] = s:sub(1, 1) == "?" and "?" or s
  if #t > 400 then table.remove(t, 1) for _, e in pairs(HD.tEcho) do e.n = e.n - 1 end end
  local e = bMine and HD.accOf(0) or HD.tAcc
  if not e then e = HD.lastReal() if not e or e.id <= (HD.nHist0 or 0) then return end end   -- (nothing was marked by this action)
  e.n = e.n + 1
  for x in (s .. "\30"):gmatch("(.-)\30") do if x == "~" then e.bFix = true elseif x:sub(1, 1) ~= "?" or e.t[#e.t] ~= x then e.t[#e.t + 1] = x end end
end
-- WHOSE STEP IS IT? The game has one list of steps for undo, and whatever the others build here goes in it. Ctrl+Z took back the last one whoever
-- had made it, and its message fitted any step at the others: one player kept it pressed for seven seconds and took away six walls of the host and six rocks
-- of the third player (27/12/2026). Now each step has its owner. A player takes back their own steps only: the last one of all as the game does it; one
-- with steps of others on top of it only if it placed something (that is taken away again), else nothing happens and the player is told why.
-- And a step is taken back for another player only if that player made it.
-- HD.tAcc: what was done since the last mark. HD.tHist, HD.tHistU: the steps, and those taken back: { id, who (0 = this player, else the slot it came
-- from, -1 = nobody can take it back, "x" = of two players), t = names, n = how many in HD.tSteps, nStroke, ids }. The game keeps the id with its step
-- (Checkpoint's table), so that the two lists can't drift apart unseen.
HD.tHist, HD.tHistU, HD.nStroke = {}, {}, {}
HD.who = function() if HD.nWho then return HD.nWho end return HD.bRemote and HD.bRemote() and (HD.from and HD.from() or 1) or 0 end
HD.accOf = function(who)
  local e = HD.tAcc
  if not e then e = { who = who, t = {}, n = 0 } HD.tAcc = e elseif e.who ~= who then e.who = "x" end
  return e
end
HD.mark = function(raw, tData, ...)   -- every step marked in the game goes through here
  local e = HD.tAcc
  HD.tAcc = nil
  if type(tData) ~= "table" then tData = {} end
  if e or HD.bTag then
    e = e or { who = HD.who(), t = {}, n = 0, bEmpty = true }
    MPZ.nHistId = (MPZ.nHistId or 0) + 1
    e.id = MPZ.nHistId
    if #e.t == 1 and e.t[1] == "?TERRAIN" then e.nStroke = HD.nStroke[e.who] or 0 end
    if e.who == 0 then HD.nStroke[0] = (HD.nStroke[0] or 0) + (HD.bCut and 0 or 1) end
    pcall(rawset, tData, "nMpzStep", e.id) pcall(rawset, tData, "nMpzWho", e.who)
    HD.tHist[#HD.tHist + 1] = e
    if #HD.tHist > 200 then table.remove(HD.tHist, 1) end
    if MPZ.PartSet and MPZ.PartSet.Changed then e.tSets = MPZ.PartSet.Changed() end
    if not e.bEmpty then HD.tHistU = {} end
  end
  local r = raw(tData, ...)
  if e and HD.topTag() == e.id then
    e.bSeen = true
    if not HD.bTag then HD.bTag = true L("undo: the game keeps the owner of each step") end
  end
  return r
end
HD.topTag = function(bRedo)
  local f = api.undo[bRedo and "GetUndoneCheckpointData" or "GetCheckpointData"]
  if type(f) ~= "function" then return nil end
  local ok, t = pcall(f)
  if not ok or type(t) ~= "table" then return nil end
  return rawget(t, "nMpzStep"), rawget(t, "nMpzWho")
end
-- A step nobody marked: a few frames after some placements (an aquarium: its water) the game adds one of its own, with nothing in its table.
-- It was read as "older than this session", and the player was told that somebody else had built since. It goes with the step under it: an undo takes
-- both back, a redo makes both again. Only on top of a step that was seen in the game: what is older than the session stays untouched.
HD.ghost = function(bRedo)
  if not HD.bTag or bRedo or not HD.can("CanUndo") or HD.topTag() ~= nil then return end
  local t = HD.tHist
  if t[#t] and t[#t].bGhost then return end
  local n for i = #t, 1, -1 do if t[i].bSeen then n = i break end end
  if not n then return end
  for i = #t, n + 1, -1 do t[i] = nil end   -- (marks that made no step)
  t[n + 1] = { who = t[n].who, t = {}, n = 0, bEmpty = true, bGhost = true }
  L("undo: the game added a step of its own after " .. tostring(t[n].t[1]))
end
-- the last step (bRedo: the next one to do again), as the game has it; nil: made before this session. Second answer false: unknown, better left alone
HD.top = function(bRedo)
  local t = bRedo and HD.tHistU or HD.tHist
  if HD.bTag then
    HD.ghost(bRedo)
    local id, who = HD.topTag(bRedo)
    if not id and t[#t] and t[#t].bGhost then return t[#t], true end
    local n for i = #t, 1, -1 do if t[i].id == id then n = i break end end
    if n then for i = #t, n + 1, -1 do t[i] = nil end   -- (a mark that made no step)
    elseif id then return nil, who == 0
    else return nil, #t == 0 end
  end
  return t[#t], true
end
HD.sameStep = function(s, sTheirs)
  if s == sTheirs then return true end
  if s == "?" or sTheirs == "?" then return s:sub(1, 1) == sTheirs:sub(1, 1) end
  if s:sub(1, 1) ~= "D" or sTheirs:sub(1, 1) ~= "D" then return false end   -- (a place read in each game: nearly the same)
  local n1, x1, y1, z1 = s:match("^(%S+) (%S+) (%S+) (%S+)$")
  local n2, x2, y2, z2 = sTheirs:match("^(%S+) (%S+) (%S+) (%S+)$")
  if not n1 or not n2 then return s:match("^%S+") == sTheirs:match("^%S+") end
  return n1 == n2 and math.abs(x1 - x2) < 0.1 and math.abs(y1 - y2) < 0.1 and math.abs(z1 - z2) < 0.1
end
-- How many steps of the game are that player's last one: a stroke of the brush is several when somebody else built during it, a change told in two
-- messages is two. nil: it is not on top, or not whole. sNames nil: this player's own last step.
HD.count = function(who, sNames, bRedo)
  local eTop, bOk = HD.top(bRedo)
  local t = bRedo and HD.tHistU or HD.tHist
  if not eTop or not bOk then return nil end
  local j, i, tN = #t, 0, {}
  local function skip() while t[j] and HD.loose(t[j]) do j = j - 1 end end
  skip()
  if not t[j] then return nil end
  if sNames then for x in (sNames .. "\30"):gmatch("(.-)\30") do tN[#tN + 1] = x end else tN = t[j].t end
  local nStroke
  repeat
    skip()
    local e = t[j]
    if not e or e.who ~= who then return nil end
    nStroke = e.nStroke
    if not sNames then i = #tN
    else
      if #e.t == 0 then return nil end
      for m = 1, #e.t do
        i = i + 1
        if i > #tN or not HD.sameStep(e.t[bRedo and m or #e.t + 1 - m], tN[bRedo and i or #tN + 1 - i]) then return nil end
      end
    end
    j = j - 1
    while nStroke do
      local m = j
      while t[m] and HD.loose(t[m]) do m = m - 1 end
      if t[m] and t[m].who == who and t[m].nStroke == nStroke then j = m - 1 else break end
    end
  until i >= #tN
  if nStroke then for m = j, 1, -1 do if t[m].who == who and t[m].nStroke == nStroke then return nil end end end   -- (somebody built in the middle of it)
  while bRedo and t[j] and (t[j].bGhost or t[j].bFix and #t[j].t == 0) do j = j - 1 end
  return #t - j
end
HD.stepBack = function(bRedo)   -- the last step was taken back (or made again): its name
  local tA, tB = HD.tSteps, HD.tUndone
  local hA, hB = HD.tHist, HD.tHistU
  if bRedo then tA, tB, hA, hB = tB, tA, hB, hA end
  local e
  if not bRedo and HD.tAcc then e, HD.tAcc = HD.tAcc, nil else e = table.remove(hA) if e then hB[#hB + 1] = e end end
  for _ = 1, e and e.n or 0 do local s = table.remove(tA) if s then tB[#tB + 1] = s end end
  HD.unsaid(e, not bRedo)
  if e and e.tSets and MPZ.PartSet and MPZ.PartSet.Undone then pcall(MPZ.PartSet.Undone, e.tSets, not bRedo) end
  if not e then return "!" end   -- (older than this session: the others loaded the zoo with it in, they have no such step and must not take back another one)
  return #e.t > 0 and table.concat(e.t, "\30") or "?", e
end
HD.sayUndo = function(bRedo)
  local t = api.time.GetTotalTimeUnscaled()
  if HD.tSaidUndo and t - HD.tSaidUndo < 4 then return end
  HD.tSaidUndo = t
  L("undo: this player's last step has others' steps on top of it, nothing is taken back")
  if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Annuler : un autre joueur a construit depuis votre dernière action, elle ne peut plus être annulée. Rien n'a changé.",
    "Undo: somebody else has built since your last change, so it can't be undone any more. Nothing was changed.", true) end
end
HD.can = function(k) local f = k == "CanRedo" and HD.fnCanRedo or api.undo[k] return type(f) ~= "function" or f() ~= false end   -- (nothing to take back here: nothing to say)
HD.lastName = function(bRedo) local e = HD.top(bRedo) return e and (e.who == 0 and "mine " or "") .. (#e.t > 0 and e.t[#e.t] or "?") or "?" end
HD.tMoved = {}   -- host: part -> who moved it last, and when (see forward)
local undo = api.undo
local fnAfterCommit
local sUncovered   -- set while a change no message describes is being prepared (see uncovered() below)
local function clearUncovered() sUncovered = nil end
-- The game stops when it is asked about an operation or a preview that does not exist (nil): a tool that was refused a preview,
-- or whose preview was already taken away, does that. Answered here instead: nothing is left to wait for, nothing can be
-- placed. Stays after the session: a tool may ask later. (A table is a ticket given by HD.ticket: the game does not know it.)
MPZ.tUndoNil = MPZ.tUndoNil or {}
-- (previews this mod took away from a tool that may not know it: the game stops when it is given one of them again. The tool
-- may ask after the co-op was left, when nothing else remembers.)
MPZ.tDead = MPZ.tDead or setmetatable({}, { __mode = "k" })
if undo.PreviewChangeList ~= MPZ.tUndoNil.PreviewChangeList then
  local prev = undo.PreviewChangeList
  MPZ.tUndoNil.PreviewChangeList = function(...)
    local wt, pt = prev(...)
    if pt ~= nil then MPZ.tDead[pt] = nil MPZ.tOpen = { pt = pt, wt = wt } end
    if MPZ.bLetGo and (wt == nil or pt == nil) then return { bTicket = true }, { bTicket = true } end   -- (see below)
    return wt, pt
  end
  rawset(undo, "PreviewChangeList", MPZ.tUndoNil.PreviewChangeList)
end
for k, v in pairs({ IsOperationComplete = true, CanCommitPreview = false, CanCommitPreviewApprox = false, GetCommitFailReasons = 0, CancelPreview = 1, CommitPreview = 1, IsOnlyTooExpensiveReason = false }) do
  if type(undo[k]) == "function" and undo[k] ~= MPZ.tUndoNil[k] then
    local prev = undo[k]
    -- (every preview the game makes is known here, whoever asked for it: MPZ.tOpen. One cancelled while it is still being made would
    -- stay open for ever, in front of everything the others do: it is cancelled as soon as it is made, and the caller waits for that.)
    if k == "CancelPreview" then
      local raw = prev
      prev = function(pt, ...)
        local o = MPZ.tOpen
        if not o or o.pt ~= pt then return raw(pt, ...) end
        if o.wt == nil or MPZ.tUndoNil.fnDone0(o.wt) then MPZ.tOpen = nil return raw(pt, ...) end
        if not o.fnEnd then
          MPZ.log("COOP a preview is taken away before it is made: done once it is")
          o.fnEnd = function()
            if not o.bGone then
              if not MPZ.tUndoNil.fnDone0(o.wt) then return false end
              o.bGone = true
              if MPZ.tOpen == o then MPZ.tOpen = nil end
              o.wtEnd = raw(pt)
            end
            return o.wtEnd == nil or MPZ.tUndoNil.fnDone0(o.wtEnd)
          end
        end
        return { fnDone = o.fnEnd }
      end
    elseif k == "CommitPreview" then
      local raw = prev
      prev = function(pt, ...) if MPZ.tOpen and MPZ.tOpen.pt == pt then MPZ.tOpen = nil end return raw(pt, ...) end
    elseif k == "IsOperationComplete" then MPZ.tUndoNil.fnDone0 = prev end
    MPZ.tUndoNil[k] = function(x, ...)
      -- MPZ.bLetGo: the zoo is being replaced and the game still waits, in the old one, for a tool to be closed that waits for a preview nobody
      -- will answer for (link.lua). Nothing of that zoo is kept: every wait is told that it is over, and the load goes on.
      if MPZ.bLetGo and v == true then return true elseif MPZ.bLetGo and v == false then return false end
      -- (the session is over and the tool closes: a preview given back after a peer action has another name for the game)
      local p = k == "CancelPreview" and x ~= nil and MPZ.tPrevLeft
      if p and p.ptTool == x and p.ptReal ~= nil then MPZ.tPrevLeft = nil return prev(p.ptReal) end
      if x ~= nil and MPZ.tDead[x] then x = nil end
      if type(x) == "table" and (x.fnDone or x.bTicket) then
        if v == true and x.fnDone then
          if x.fnDone() then return true end
          -- (No wait of ours lasts for ever: a tool that waits can't be closed, and with it no window opens, not even the one to leave the session.
          -- The host on 27/12/2026, water placed at the same time as somebody else's: only closing the game helped.)
          local t = api.time.GetTotalTimeUnscaled()
          if MPZ.bFrozen or not x.tAsk then x.tAsk = t return false end
          if t - x.tAsk < (MPZ.nWaitMost or x.fnLetGo and 20 or 45) then return false end   -- (45: an action of another player is itself given up after 40)
          MPZ.log("COOP a tool waited " .. math.floor(t - x.tAsk) .. " s for something that did not come: it is let go")
          if x.fnLetGo then pcall(x.fnLetGo) end
          x.fnDone = function() return true end
          return true
        end
      elseif x ~= nil then return prev(x, ...) end
      if v == 0 then return {} elseif v == 1 then return nil end
      return v
    end
    rawset(undo, k, MPZ.tUndoNil[k])
  end
end
local prevPreview, prevCommit, prevUndo, prevRedo = undo.PreviewChangeList, undo.CommitPreview, undo.Undo, undo.Redo
do
  local fn = prevCommit
  HD.fnCommit = fn
  prevCommit = function(pt, ...) if pt == HD.ptRemote then HD.ptRemote = nil end if HD.payOpen then HD.payOpen(not bRemote or HD.nWho == 0) end return fn(pt, ...) end
  local fnU, fnR = prevUndo, prevRedo
  local function steps(bRedo) local e = HD.top and HD.payOpen and HD.top(bRedo) if HD.payOpen then for _ = 1, e and math.max(1, e.n or 1) or 1 do HD.payOpen(false) end end end
  prevUndo = function(...) pcall(steps, false) return fnU(...) end
  prevRedo = function(...) pcall(steps, true) return fnR(...) end
end
HD.fnPreview = prevPreview   -- the game's own; the one below also notes the preview of the peer action being applied (see the watchdog)
prevPreview = function(...)
  local wt, pt = HD.fnPreview(...)
  if bRemote and pt ~= nil then HD.ptRemote = pt end
  return wt, pt
end
local bTerOpen = false   -- brush edits were sent since the last step for undo marked here
local nTerOpen = 0       -- brush edits of another player made here since the last step for undo
local function afterPreview(cl, wt, pt, ...)
  local rec = tOwner[cl] if rec and pt ~= nil then tOwner[pt] = rec end
  local ter = tTer[cl] if ter and pt ~= nil then tTer[pt] = ter end
  if tPost[cl] and pt ~= nil then tPost[pt] = true end
  if tLake[cl] and pt ~= nil then tLake[pt] = tLake[cl] end
  return wt, pt, ...
end
-- The game allows one preview at a time, and an open tool keeps its preview for as long as it is open.
-- To apply a peer action meanwhile, the local preview is cancelled (the tool keeps its token), the action is
-- applied, then the same change list is previewed again and the tool's token is mapped to the new one.
local tAlias = setmetatable({}, weakK)   -- token the game holds -> slot { cl, ptReal }
local tLoc, bSusp = nil, false
-- what a tool waits for once the player has clicked, when the change is made a little later (after another player's)
HD.commitWait = function(sl)
  return { fnDone = function() return HD.bStop() or tLoc ~= sl or sl.bDropped or false end,
    fnLetGo = function()
      if tLoc ~= sl or sl.ptReal then return end   -- (it is being made at last)
      sl.bDropped, tLoc = true, nil
      HD.uncovered("what this player placed, and the others were told of, was never made here", nil, false)
      if sl.sLake then pcall(HD.lakesAsk) end
    end }
end
-- Water in hand, or just placed, when another player's water goes in: the game has one lake preview, and the change list made from it is worth nothing once
-- it was used for the other lake. It is worked out again from the same point. It used to be dropped: the water of a player who had just clicked was
-- never made though the others had it, and the tool waited for it for ever (the host, 27/12/2026). -> true: sl.cl is new, false: no water can be put there
-- any more, nil: not worked out yet (asked at each frame).
HD.lakeAgain = function(sl) local ok, r = pcall(HD.lakeAgain0, sl) if ok then return r end L("local tool: its water: " .. tostring(r)) return false end
HD.lakeAgain0 = function(sl)
  local g = HD.tGtPrev
  if not sl.nLake then
    local a = {} for x in (sl.sLake .. "|"):gmatch("(.-)|") do a[#a + 1] = x end
    local p, np = HD.decList(a[3])
    pcall(g.ResetPreviewLakeAddition, HD.gt)
    local ok, err = pcall(g.PreviewLakeAddition, HD.gt, table.unpack(p, 1, np))
    if not ok then L("local tool: its water could not be asked again: " .. tostring(err)) return false end
    sl.nLake, sl.bAutoPaint = 0, a[4] == "1"
    return nil
  end
  sl.nLake = sl.nLake + 1
  if not g.IsPreviewLakeAdditionDone(HD.gt) then if sl.nLake > 600 then return false end return nil end
  if not g.IsPreviewLakeAdditionCommitableInTheory(HD.gt) then return false end
  local ok, cl = pcall(g.CreateLakeAddOperationFromLakePreview, HD.gt, sl.bAutoPaint)
  if not ok or cl == nil then return false end
  HD.tLakeMsg[cl] = sl.sLake
  sl.cl, sl.bLakeAgain, sl.nLake = cl, nil, nil
  L("local tool: its water is worked out again")
  return true
end
HD.lakeBusy = function() return tLoc ~= nil and tLoc.bCommit and tLoc.sLake ~= nil and not tLoc.bDropped and (tLoc.nLake ~= nil or tLoc.ptReal ~= nil) end
HD.lakeNo = function(sl)   -- (its place is taken now)
  L("local tool: its water can't be put there any more" .. (sl.bCommit and ", and the others were told of it" or ""))
  sl.bDropped, sl.bNo, sl.bRedo, sl.bLakeAgain, sl.nLake = true, true, nil, nil, nil
  if tLoc == sl then tLoc = nil end
  pcall(HD.tGtPrev.ResetPreviewLakeAddition, HD.gt)
  if sl.bCommit then
    if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Votre eau n'a pas pu être placée : un autre joueur vient de changer cet endroit.", "Your water could not be placed: another player has just changed that place.", true) end
    pcall(HD.lakesAsk)   -- (the others may have it: the lakes are compared)
  end
end
-- the lakes a list empties or changes that are not there any more
HD.lakeGone = function(cl)
  local s = cl ~= nil and HD.tLakeMsg[cl]
  local sAt = s and (s:match("^LAKE|del|(.*)$") or s:match("^LAKE|mod|.*|([^|]*)$"))
  if not sAt then return false end
  for x in (sAt .. ";"):gmatch("(.-);") do if not HD.lakeNear(x) then return true end end
  return false
end
local tUndoPrev = {}
HD.tUndoPrev = tUndoPrev   -- (for what is written above this line)
for _, k in ipairs({ "CancelPreview", "CanCommitPreview", "CanCommitPreviewApprox", "GetCommitFailReasons", "IsPreviewingChangeList", "IsOnlyTooExpensiveReason", "IsOperationComplete" }) do tUndoPrev[k] = undo[k] end
-- What the session before this one knew of the open tool's preview when it stopped (see Uninstall): the name the tool holds
-- and the name the game knows it by, which differ once the preview was taken away and given back for a peer's action.
-- Without it, a tool left open across the restart (the zoo is sent again: the host keeps its zoo and its tool) asked about a
-- name the game no longer knew, and the real preview stayed open for ever in front of every peer action. Left only when the
-- two names differ: nobody else can then have closed it (with one name, the tool did or will, and it is learnt as before).
HD.worldName = function() local ok, s = pcall(function() return tostring(api.world.GetScript(api.world.GetActive())) end) return ok and s or "?" end
if MPZ.tPrevLeft then
  local p = MPZ.tPrevLeft
  MPZ.tPrevLeft = nil
  if p.sWorld ~= "?" and p.sWorld == HD.worldName() and tUndoPrev.IsPreviewingChangeList() then
    tLoc = { ptReal = p.ptReal, ptTool = p.ptTool, wtPrev = p.wtPrev, bOld = true, bLost = p.bLost }   -- (no change list: release() does not give this one back)
    tAlias[p.ptTool] = tLoc
    L("local tool: the preview it had before this session is known again")
  end
end
-- The preview an action of another player has open, until it is committed or cancelled. The co-op left just then abandoned that
-- action half way, and its preview stayed open for ever: no tool got one any more, and the game stopped when the next one was
-- taken in hand (two PCs, 25/12/2026, the host leaving during a series of edits). It is closed once it is made (never
-- before, see acquire), by a task of its own: the session is over, or another has begun in the same zoo.
HD.tPrev0 = { prevPreview, prevCommit }
HD.bRemote = function() return bRemote end
-- What one player did is marked as a step before another one's change begins: the two were one step, and undo took both back. The tool of this player marks
-- its own a moment after its change: waited for, half a second at most (a stroke of the brush is marked when the button is released: not waited for).
HD.cut = function()
  local e = HD.tAcc
  if not e or e.who == HD.who() then return true end
  if undo.IsBusy() then return false end
  if e.who == 0 and not bTerOpen then e.nWait = (e.nWait or 0) + 1 if e.nWait < 15 then return false end end
  HD.bCut = true
  local ok, err = pcall(HD.fnMark, {})
  HD.bCut = nil
  if not ok then L("a step could not be marked: " .. tostring(err)) end
  nTerOpen = 0
  return true
end
prevPreview = function(...)
  if not HD.cut() then return nil, nil end
  local wt, pt = HD.tPrev0[1](...)
  if bRemote and pt ~= nil then HD.tPeer = { wt = wt, pt = pt } end
  return wt, pt
end
prevCommit = function(pt, ...)
  if HD.tPeer and HD.tPeer.pt == pt then HD.tPeer = nil end
  HD.accOf(HD.who())
  return HD.tPrev0[2](pt, ...)
end
HD.peerLeft = function()
  local p, sW = HD.tPeer, HD.worldName()
  HD.tPeer = nil
  if not p or sW == "?" then return end
  MPZ.tPeerLeft = p
  local function over()
    if MPZ.tPeerLeft ~= p or HD.worldName() ~= sW then return true end
    if p.wt ~= nil and not tUndoPrev.IsOperationComplete(p.wt) then return false end
    MPZ.tPeerLeft = nil
    L("the preview of an action left half way is taken away")
    HD.cancel(p.pt)
    return true
  end
  if over() then return end
  api.task.Spawn(function() for _ = 1, 1200 do if api.task.YieldFrame() or over() then return end end end)
end
HD.cancel = function(pt)
  if HD.tPeer and HD.tPeer.pt == pt then HD.tPeer = nil end
  local wt = tUndoPrev.CancelPreview(pt)
  MPZ.tDead[pt] = true
  return wt
end
-- While an action of another player is applied, a tool that asks for a preview gets a ticket, and its preview when the action
-- is over, as a tool whose preview was taken away (release() makes it). It used to be answered "nothing", as the game does
-- when its undo system is busy: the plant and demolition tools ask again, but the ones that take a building or a blueprint
-- in hand, the selection, the habitats ask at once whether that "nothing" is complete, and the game stops there (seen by
-- hand on 25/12/2026: a tool used by the guest while a long series of undos was received).
-- old: a preview nobody holds any more (HD.gone) that is still open or still to come: the ticket takes its place, the real one is
-- closed first (sl.bRedo: what is open for the game is not yet what this tool asked for).
HD.ticket = function(cl, old)
  local sl = { cl = cl, ptTool = { bTicket = true }, bTicket = true }
  HD.asked(sl)
  if old then
    L("local tool: another tool asks for a preview, the one before was left without a word")
    tAlias[old.ptTool] = nil
    sl.ptReal, sl.wtPrev, sl.wtDone, sl.bRedo = old.ptReal, old.wtPrev, old.wtDone, true
    old.bDropped, old.ptReal = true, nil
  end
  tLoc = sl
  tAlias[sl.ptTool] = sl
  local wt = { fnDone = function()
    if bStop or sl.bDropped then return true end
    HD.asked(sl)
    if sl.bRedo then return tLoc ~= sl end
    if not sl.ptReal then return not (bSusp and tLoc == sl) end   -- (still to come; or it could not be made: nothing to wait for)
    local b = sl.wtPrev == nil or tUndoPrev.IsOperationComplete(sl.wtPrev)
    if b then sl.bSeen = true end
    return b
  end }
  tStats.nTicket = (tStats.nTicket or 0) + 1
  L("local tool: asks for a preview during a peer action, it will have it after (" .. tStats.nTicket .. ")")
  return afterPreview(cl, wt, sl.ptTool)
end
-- A tool left while it waits may forget its preview without a word (the selection, the zones): one made or given back for it
-- would stay open for ever, in front of every other tool. Each slot remembers which edit mode of the game asked last, and
-- when: the mode changed since and nobody asked again, its preview is nobody's. (Time alone does not tell: some tools hold
-- a preview for minutes without asking anything. It is used only where the mode is not known, for a tool still waiting.)
-- Only for the previews this session had a hand in: the others are the game's own business.
HD.mode = function()
  local ok, m = pcall(function()
    return api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentMode(require("Editors.Shared.BaseEditMode").GetModeHelperEntity())
  end)
  return ok and m or nil
end
HD.asked = function(sl)
  if sl.nAsk == MPZ.nTicks then return end
  sl.nAsk = MPZ.nTicks
  local m = HD.mode()
  sl.tMode = m and setmetatable({ m }, { __mode = "v" }) or nil   -- (weak: a mode holds much of the zoo)
end
HD.gone = function(sl, bDemand)   -- bDemand: a tool asks for a preview now
  if sl.bCommit then return false end   -- (already placed or deleted for its tool, and told to the others: it is made here too)
  if sl.bLost then return true end
  if not (sl.bTicket or sl.bGiven) or MPZ.bFrozen then return false end
  local n = MPZ.nTicks - (sl.nAsk or 0)
  if n <= 2 and not bDemand then return false end
  local m = sl.tMode and HD.mode()
  if m and m ~= sl.tMode[1] then return true end
  if not sl.bTicket or sl.bSeen then return false end
  if bDemand then return n > 2 end
  return not m and n > 30
end
-- The colours of the new parts in hand (see partset.lua). The preview is taken away for a change of another player and made again after it: the game gives
-- those parts the colours it remembers then, which may be the other player's. So they are read before, and set again once the preview is shown.
HD.newParts = function(sl, nMost)
  local rec, t = sl and (tOwner[sl.ptTool] or sl.cl and tOwner[sl.cl]), {}
  for _, p in ipairs(MPZ.PartSet and MPZ.PartSet.Look and rec and rec.tObjs or {}) do if p.sKind == "PLACE" and p.obj then t[#t + 1] = p end end
  return #t <= (nMost or 400) and t or {}
end
HD.coloursKept = function(sl)   -- its preview is made, and goes away now
  if sl.tColours and not sl.bColours then return end   -- (they were not set again yet)
  local ok, err = pcall(function()
    local t = {}
    for _, p in ipairs(HD.newParts(sl)) do t[p] = MPZ.PartSet.Look(p.obj) end
    sl.tColours = next(t) ~= nil and t or nil
  end)
  if not ok then L("colours of the piece in hand not read: " .. tostring(err)) end
  sl.bColours = nil
end
HD.coloursBack = function(sl)   -- its preview is made -> false: the game still draws it, not yet
  if sl.bColours then return true end
  local P = api.world.GetWorldAPIs().scenery_puppets
  if P and P.HasPartsRequiringUpdate and P:HasPartsRequiringUpdate() == true then return false end
  sl.bColours = true
  local bWas = bRemote
  bRemote = false
  local ok, err = pcall(function()
    if sl.tColours then for p, t in pairs(sl.tColours) do MPZ.PartSet.Back(p.obj, t, p) end
    elseif MPZ.PartSet and (MPZ.PartSet.nGuest or 0) > 0 then for _, p in ipairs(HD.newParts(sl, 40)) do MPZ.PartSet.Own(p) end end
  end)
  bRemote = bWas
  if not ok then L("colours of the piece in hand not set again: " .. tostring(err)) end
  return true
end
HD.coloursOf = function(sl, rec)   -- this player puts it down: the new parts are told as they are shown (never asked about while they are not)
  if not (MPZ.PartSet and MPZ.PartSet.Look) then return end
  local bShown = not sl or sl.ptReal and (sl.wtPrev == nil or tUndoPrev.IsOperationComplete(sl.wtPrev))
  if sl and bShown then HD.coloursBack(sl) end
  for _, p in ipairs(rec.tObjs) do
    local t = sl and not bShown and (sl.tColours or {})[p] or nil
    if p.sKind == "PLACE" and (bShown or t) then
      local ok, err = pcall(MPZ.PartSet.Shown, p, t)
      if not ok then L("colours of a new part not read: " .. tostring(err)) end
    end
  end
end
HD.ticketWatch = function()
  local sl = tLoc
  -- (what was placed late, after another player's action, and whose tool had marked its step before: marked now, or the next change was in the same step)
  local e = HD.tAcc
  if e and e.nLate and e.who == 0 and not sl and not bSusp and not bTerOpen and MPZ.nTicks - e.nLate > 15 and not api.undo.IsBusy() then HD.fnMark({}) end
  -- (a tool that waits for its preview while nothing is being done: the wait is over, whatever was forgotten)
  if sl and not sl.ptReal and not sl.bDropped and bSusp and not MPZ.Coop.bBusy and not (MPZ.bFrozen and MPZ.Link and MPZ.Link.bInHub) then
    sl.tIdle = sl.tIdle or api.time.GetTotalTimeUnscaled()
    if api.time.GetTotalTimeUnscaled() - sl.tIdle > 5 then
      L("local tool: its preview was forgotten for 5 s (frozen " .. tostring(MPZ.bFrozen) .. ", hold " .. tostring(MPZ.Link and MPZ.Link.bHold) .. ", edits waiting " .. tostring(HD.tBat ~= nil) .. "): made now")
      sl.tIdle, bSusp = nil, false
      if sl.cl then sl.bRedo = true else sl.bDropped, tLoc = true, nil end
    end
  elseif sl then sl.tIdle = nil end
  if sl and not bSusp and not MPZ.bFrozen and sl.bCommit and sl.ptReal and not sl.bRedo then
    -- (placed by the player before its preview was made: done once it is made, and only if the game agrees, as release() does)
    if sl.wtPrev and not tUndoPrev.IsOperationComplete(sl.wtPrev) then return end
    if not HD.coloursBack(sl) and (sl.nAskCommit or 0) < 300 then sl.nAskCommit = (sl.nAskCommit or 0) + 1 return end
    local b = tUndoPrev.CanCommitPreview(sl.ptReal)
    sl.nAskCommit = (sl.nAskCommit or 0) + 1
    if b == nil and sl.nAskCommit < 300 then return end
    local pt = sl.ptReal
    sl.ptReal = nil
    tLoc = nil
    if b then HD.nWho = 0 pcall(prevCommit, pt) HD.nWho = nil HD.step(sl.sStep or "?", true) if HD.accOf then local e = HD.accOf(0) e.ids, e.nLate = sl.ids, sl.bMarked and MPZ.nTicks - 99 or MPZ.nTicks HD.keepItems(e, sl.tItems, sl.tSent) end
    else HD.cancel(pt) uncovered("what this player placed, and the others were told of, could not be placed any more", nil, false) end
    if sl.sLake then pcall(HD.tGtPrev.ResetPreviewLakeAddition, HD.gt) if not b then HD.lakesAsk() end end
    return
  end
  if sl and sl.ptReal and not bSusp and not sl.bRedo and not sl.bLost and not sl.bColours and (sl.wtPrev == nil or tUndoPrev.IsOperationComplete(sl.wtPrev)) then HD.coloursBack(sl) end
  if bSusp or not sl or MPZ.bFrozen or not (sl.bTicket or sl.bGiven or sl.bLost) then return end
  local bGone = HD.gone(sl)
  if not bGone and not sl.bRedo then return end
  if sl.ptReal then
    -- (never cancelled while it is being made: such a cancellation never ends, see acquire)
    if sl.wtPrev and not tUndoPrev.IsOperationComplete(sl.wtPrev) then return end
    L("local tool: a preview nobody holds any more is taken away")
    sl.wtDone = HD.cancel(sl.ptReal)
    sl.ptReal, sl.wtPrev = nil, nil
  end
  if bGone then
    sl.bDropped = true
    tAlias[sl.ptTool] = nil
    tLoc = nil
    return
  end
  if sl.wtDone and not tUndoPrev.IsOperationComplete(sl.wtDone) then return end
  if HD.partGone(sl.cl) then   -- (a part in it was taken away meanwhile: it must not reach the game)
    L("local tool: a part in hand is gone, no preview")
    HD.bPutDown, sl.bDropped, sl.bRedo, tLoc = true, true, nil, nil
    if sl.bCommit then uncovered("what this player placed, and the others were told of, could not be placed any more", nil, false) end
    return
  end
  if sl.bLakeAgain then
    local b = HD.lakeAgain(sl)
    if b == nil then return elseif not b then HD.lakeNo(sl) return end
  elseif HD.lakeGone(sl.cl) then sl.bDropped, sl.bNo, sl.bRedo, tLoc = true, true, nil, nil return end
  local wt, pt = prevPreview(sl.cl)
  if pt ~= nil then
    sl.ptReal, sl.wtPrev, sl.bRedo = pt, wt, nil
    L("local tool: its preview is made")   -- (placed meanwhile: done at the next turns, above)
  else
    sl.nTry = (sl.nTry or 0) + 1
    if sl.nTry > 600 then sl.bRedo = nil L("could not make the local preview") end
  end
end
-- A tool that asks for its preview and gets none, second after second: nothing can be put down any more, and a load does not help (a guest on
-- 26/12/2026, after a load of more than a minute). What stands in front is written in the log; a preview nobody closed is taken away.
HD.denied = function(bGiven)
  local d = HD.tDenied
  if bGiven then HD.tDenied = nil return end
  if not d or MPZ.nTicks - d.nLast > 60 then HD.tDenied = { t = api.time.GetTotalTimeUnscaled(), n = 1, nLast = MPZ.nTicks } return end
  d.n, d.nLast = d.n + 1, MPZ.nTicks
  local n = api.time.GetTotalTimeUnscaled() - d.t
  if d.n < 30 or n < 5 then return end
  local o = MPZ.tOpen
  if not d.bSaid then
    d.bSaid = true
    local function ask(f) local ok, r = pcall(f) return tostring(ok and r) end
    L(string.format("a tool gets no preview for %.0f s: preview open %s, undo busy %s, known here %s, being taken away %s, made %s, load let go %s", n, ask(tUndoPrev.IsPreviewingChangeList), ask(api.undo.IsBusy),
      tostring(o ~= nil), tostring(o and o.fnEnd ~= nil), ask(function() return o and (o.wt == nil or MPZ.tUndoNil.fnDone0(o.wt)) end), tostring(MPZ.bLetGo)))
    if o and tUndoPrev.IsPreviewingChangeList() then
      MPZ.tOpen = nil   -- (cancelled at once, made or not)
      L("the preview left open is taken away -> " .. tostring(pcall(tUndoPrev.CancelPreview, o.pt)))
    end
  elseif n >= 12 and not d.bTold then
    d.bTold = true
    L("a tool still gets no preview: the player is told to restart the game")
    if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Votre jeu ne permet plus de poser d'objet : fermez-le et revenez dans la partie.", "Your game no longer lets you place anything: close it and join again.", true) end
  end
end
rawset(undo, "PreviewChangeList", function(cl, ...)
  if bRemote then return prevPreview(cl, ...) end
  if cl ~= nil and tLoc and not MPZ.bNoTicket and HD.gone(tLoc, true) then return HD.ticket(cl, tLoc) end
  if bSusp then
    if tLoc == nil and cl ~= nil and not MPZ.bNoTicket then return HD.ticket(cl) end
    return nil, nil   -- same answer as when the undo system is busy: the game tries again next frame
  end
  if tLoc and tLoc.bOld and tLoc.ptReal then
    -- the tool let go of the name it held while no session was there to say which preview that was: the real one goes now
    -- (a tool asks for a new preview only once it has let go of the one before)
    if tLoc.wtPrev and not api.undo.IsOperationComplete(tLoc.wtPrev) then return nil, nil end
    L("local tool: a preview left from the session before is taken away")
    local pt = tLoc.ptReal
    tAlias[tLoc.ptTool] = nil
    tLoc = nil
    HD.cancel(pt)
    return nil, nil
  end
  local nGone = HD.partGone(cl)
  if nGone then   -- (taken away while the tool waited for its preview: a part that is gone must not reach the game; the pump puts the tool down)
    if not HD.bPutDown then L("local tool: part " .. nGone .. " in hand is gone, no preview") end
    HD.bPutDown = true
    return nil, nil
  end
  if HD.tAcc and HD.tAcc.nLate and HD.tAcc.who == 0 and not bTerOpen and not undo.IsBusy() then HD.fnMark({}) end   -- (what was placed late: a step of its own)
  HD.clLast = cl
  if cl ~= nil then HD.nHandAt = MPZ.nTicks end
  local wt, pt = prevPreview(cl, ...)
  if cl ~= nil then HD.denied(pt ~= nil) end
  if pt ~= nil then
    tLoc = { cl = cl, ptReal = pt, ptTool = pt, wtPrev = wt }
    HD.asked(tLoc)
    tAlias[pt] = tLoc
    if wt ~= nil then HD.tWait[wt] = tLoc end
  end
  return afterPreview(cl, wt, pt)
end)
-- A tool waits until its preview is made, then looks at the parts it shows. If an action of another player took that preview
-- away in between, the game says "complete" all the same, the tool finds no part, and the game stops (tried on 25/12/2026
-- with the tool of the blueprints): it waits here until its preview is back.
HD.tWait = setmetatable({}, weakK)   -- what the tool waits on -> its slot
rawset(undo, "IsOperationComplete", function(wt, ...)
  local sl = not bRemote and wt ~= nil and HD.tWait[wt]
  if not sl or sl.bDropped then return tUndoPrev.IsOperationComplete(wt, ...) end
  HD.asked(sl)
  if not sl.ptReal and bSusp and tLoc == sl then return false end
  return tUndoPrev.IsOperationComplete(sl.ptReal and sl.wtPrev or wt, ...)
end)
do
  -- (the parts of a preview that is not there: "none", where the game answers nil and its tools count them without a look.
  -- Stays after the session, as MPZ.tUndoNil: the co-op left while the preview of an open tool was taken away stopped the
  -- game at the next frame, two PCs, 25/12/2026)
  local pp = api.world.GetWorldAPIs().scenery_puppets
  local prev = pp and pp.PlacementIDToAllEntityIDs
  if type(prev) == "function" and prev ~= MPZ.fnPartsNil then
    MPZ.fnPartsNil = function(...) local r = prev(...) if r == nil then return {} end return r end
    rawset(pp, "PlacementIDToAllEntityIDs", MPZ.fnPartsNil)
  end
end
rawset(undo, "CancelPreview", function(pt, ...)
  if not bRemote then clearUncovered() elseif HD.tPeer and HD.tPeer.pt == pt then HD.tPeer = nil end
  local sl = not bRemote and tAlias[pt]
  if not sl then if pt == HD.ptRemote then HD.ptRemote = nil end return tUndoPrev.CancelPreview(pt, ...) end
  tAlias[pt] = nil
  -- What is open is not this tool's (bRedo), or was given back to it and is still being made: the tool does not know, and a
  -- preview cancelled before it is made stays open for ever, nothing is received any more (two PCs, 25/12/2026: a tool closed
  -- during a series of undos). ticketWatch or acquire() closes it once it is made, and the tool waits for that.
  if sl.ptReal and tLoc == sl and (sl.bRedo or sl.wtPrev and not tUndoPrev.IsOperationComplete(sl.wtPrev)) then
    sl.bLost = true
    return { fnDone = function()
      return bStop or sl.bDropped and (sl.wtDone == nil or tUndoPrev.IsOperationComplete(sl.wtDone)) or false
    end }
  end
  if tLoc == sl then tLoc = nil end
  if sl.ptReal then
    local ptR = sl.ptReal
    sl.ptReal = nil   -- (acquire() may be waiting to take this very preview away)
    return tUndoPrev.CancelPreview(ptR, ...)
  end
  sl.bDropped = true
  return sl.wtDone   -- already cancelled by the suspension
end)
-- A tool left open across a restart of the session (the zoo is sent again when a guest joins: the host's game keeps its zoo
-- and its open tool) still holds a preview this session never saw being made: a peer's action waited for as long as the tool
-- stayed still (reports of issue 1, 23/12/2026: a placement left without answer for 38 s). The tool asks about its preview at
-- every frame: its token is learnt then. Its change list is not known, so that preview is not given back after a peer's
-- action: the tool makes a new one as soon as it moves. (Keeping the change list from the session before was tried and left
-- a part previewed for ever in the host's game.)
local function learn(pt)
  tLoc = { ptReal = pt, ptTool = pt }   -- (no change list: release() does not give this one back)
  tAlias[pt] = tLoc
  L("local tool: a preview opened before this session is now known")
  return tLoc
end
-- What this player tries to put down is refused: why, and what the mod holds at that moment, at most every five seconds (a guest on 26/12/2026
-- could place nothing after a load, the piece could not be seen, and no log told whether the game or the mod said no).
HD.sayRefused = function(tR, sl, pt)
  if MPZ.nTicks - (HD.nRefSaid or -9999) < 300 then return end
  HD.nRefSaid = MPZ.nTicks
  local t = {}
  for r, v in pairs(type(tR) == "table" and tR or {}) do if v then t[#t + 1] = tostring(r) end end
  table.sort(t)
  local K = MPZ.Link or {}
  L("what this player places is refused: " .. (#t > 0 and table.concat(t, ",") or "no reason given") .. "; preview " .. (type(pt) == "table" and pt.bTicket and "still to come" or pt == nil and "none" or "made")
    .. (sl and (sl.ptReal and "" or ", taken away") or ", not known here") .. "; open " .. tostring(tUndoPrev.IsPreviewingChangeList()) .. ", set aside " .. tostring(bSusp) .. ", action " .. tostring(MPZ.Coop.bBusy)
    .. ", frozen " .. tostring(MPZ.bFrozen) .. ", hold " .. tostring(K.bHold) .. ", state " .. tostring(K.sState) .. ", handoff " .. tostring(K.sHandoff) .. ", let go " .. tostring(MPZ.bLetGo))
end
for _, k in ipairs({ "CanCommitPreview", "CanCommitPreviewApprox", "GetCommitFailReasons", "IsOnlyTooExpensiveReason" }) do
  if tUndoPrev[k] then rawset(undo, k, function(pt, ...)
    if k ~= "GetCommitFailReasons" and not bRemote and MPZ.Link and MPZ.Link.Handing and MPZ.Link.Handing() then return false end
    if k ~= "GetCommitFailReasons" and not bRemote and MPZ.Link and MPZ.Link.Saving and MPZ.Link.Saving() then return nil end
    local sl = not bRemote and tAlias[pt]
    if not sl and not bRemote and pt ~= nil and not (type(pt) == "table" and pt.bTicket) and tLoc == nil and tUndoPrev.IsPreviewingChangeList() then sl = learn(pt) end
    if k == "GetCommitFailReasons" and not bRemote then
      local tR = nil
      if not sl then tR = tUndoPrev[k](pt, ...) elseif sl.ptReal and not sl.bRedo then tR = tUndoPrev[k](sl.ptReal, ...) end
      HD.sayRefused(tR, sl, pt)
    end
    if not sl then return tUndoPrev[k](pt, ...) end
    HD.asked(sl)
    if sl.bNo or sl.bDropped and not bSusp then return tUndoPrev[k](nil) end   -- ("no", so that the tool shows it and goes on)
    if not sl.ptReal or sl.bRedo then
      -- (the reasons are a list, always: the game's message reads it without a look. A piece of track put down while its preview was set aside got
      -- "nothing": the track editor stopped there without a word, its handles on the screen and Escape without effect; the host's game, 28/12/2026)
      if k == "GetCommitFailReasons" or sl.bTicket and not ((bSusp or sl.bRedo) and tLoc == sl) then return tUndoPrev[k](nil) end
      return nil   -- suspended: "not known yet"
    end
    return tUndoPrev[k](sl.ptReal, ...)
  end) end
end
rawset(undo, "IsPreviewingChangeList", function(...)
  if bRemote then return tUndoPrev.IsPreviewingChangeList(...) end
  return bSusp or tUndoPrev.IsPreviewingChangeList(...)
end)
-- called by a peer-action handler before it previews: takes the preview away from the local tool
-- (HD.bBlocked: an action already waited in vain for a preview that never ends. The next ones do not wait again, 17 s each, with everything the
-- others do piling up behind: this player's game is given the zoo again, which is the only way out.)
HD.whoPreviews = function()
  local o, m = MPZ.tOpen, nil
  pcall(function() m = api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentModeName(require("Editors.Shared.BaseEditMode").GetModeHelperEntity()) end)
  return "tool " .. tostring(m) .. (o and (o.fnEnd and ", taken away and not over" or ", known to nobody") or ", not made by a tool")
    .. (o and o.wt ~= nil and not tUndoPrev.IsOperationComplete(o.wt) and ", still being made" or "")
end
local function acquire()
  if not bSusp then HD.tSusp = MPZ.nTicks end
  bSusp = true
  local nBusy, bBusy, bPut = 0, nil, false
  repeat
    local sl = tLoc
    if sl and sl.ptReal then
      tStats.nSusp = (tStats.nSusp or 0) + 1
      L("local tool: its preview is taken away for a peer action (" .. tStats.nSusp .. ")")   -- (written before the game is called: a crash here must show in a report)
      -- The preview given back a moment ago may still be being made: cancelled then, its cancellation never ended, and nothing
      -- was received any more (issue 4, report of 23/12/2026; replayed on two PCs: one object then a group in the same frame).
      local n = 0
      while sl.wtPrev and not api.undo.IsOperationComplete(sl.wtPrev) and n < 600 do coroutine.yield() n = n + 1 end
      sl.wtPrev = nil
      -- (during that wait the player may have placed it, or let it go: that preview is over then, and cancelling it would crash the game)
      if tLoc ~= sl or not sl.ptReal then goto again end
      sl.bGiven = true
      HD.coloursKept(sl)
      sl.wtDone = HD.cancel(sl.ptReal)
      sl.ptReal = nil
      n = 0
      while sl.wtDone and not api.undo.IsOperationComplete(sl.wtDone) and n < 600 do coroutine.yield() n = n + 1 end
      if n >= 600 then L("local tool: its preview was not taken away after 600 frames, the peer action goes on") end
    end
    ::again::
    if HD.bNewZoo then error("a new zoo comes, which holds this change", 0) end
    bBusy = tUndoPrev.IsPreviewingChangeList() or tLoc ~= nil and tLoc.ptReal ~= nil
    if bBusy then   -- (a preview nobody told this session about: learnt when its tool asks about it)
      -- a tool that never asks held everything the others did for as long as it stayed open: it is put down, then the action gives up
      nBusy = nBusy + 1
      local o = MPZ.tOpen
      if nBusy >= 30 and o and not o.fnEnd and not (tLoc and tLoc.ptReal) and tUndoPrev.IsPreviewingChangeList() then
        -- (the game's own list says which one it is: taken away, and the tool that may still hold it is told "nothing can be placed")
        L("local tool: a preview nobody answers for is in the way, it is taken away")
        MPZ.tDead[o.pt] = nil
        local wt = HD.cancel(o.pt)
        local n = 0
        while wt and not tUndoPrev.IsOperationComplete(wt) and n < 600 do coroutine.yield() n = n + 1 end
        nBusy = nBusy + n
      end
      if nBusy >= 300 and not bPut then
        bPut = true
        local bWas = bRemote
        bRemote = false   -- (what the tool cancels now is this player's own preview, by the name it knows)
        local ok = pcall(function() require("Editors.Shared.BaseEditMode").SetNewMode("Select") end)
        bRemote = bWas
        L("local tool: an unknown preview is in the way for 300 frames, the tool is put down -> " .. tostring(ok))
      elseif nBusy >= 1200 or nBusy > 2 and HD.bBlocked then
        if not HD.bBlocked then
          L("BLOCKED: a preview never ended (" .. HD.whoPreviews() .. ")")
          -- (a game was left like this for an hour, refusing all the others built, and its player was never told)
          if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Votre jeu ne reçoit plus ce que les autres construisent : fermez-le et revenez dans la partie.", "Your game no longer takes what the others build: close it and join again.", true) end
        end
        HD.bBlocked = true
        error("a preview of the open tool never ended (" .. HD.whoPreviews() .. ")", 0)
      end
      coroutine.yield()
    end
  until not bBusy
  HD.bBlocked = nil
end
MPZ.nCoopMade, HD.tMade = MPZ.nCoopMade or 0, {}
HD.made = function(id) MPZ.nCoopMade = MPZ.nCoopMade + 1 HD.tMade[id] = MPZ.nCoopMade end   -- (a part another player made has this number now)
-- (or whose number another player's new part has got since: the wrong part was deleted, its number was all this file looked at)
HD.partGone = function(cl)   -- a part this change list moves or deletes that is not in the zoo any more
  local rec = tOwner[cl]
  if not rec then return nil end
  local function gone(id) return type(id) == "number" and (PL:GetPartResourceName(id) == nil or (HD.tMade[id] or 0) > (rec.nMade or 0)) end
  for id in pairs(rec.tIds) do if gone(id) then return id end end
  for _, id in ipairs(rec.tDel) do if gone(id) then return id end end
end
-- called when the handler is over: gives the local tool its preview back
-- A path in a player's hand is worked out where its end moves only: given back as it was after another player's path or ground came across it,
-- and laid without a move, it was the path of the ground before: 31 cells were not the same in the two games (two PCs, 26/12/2026). Its end is
-- moved a little and put back, before the preview is asked for again: the game works it out on what is there now.
HD.workedOutAgain = function(cl)
  local rec = cl ~= nil and not MPZ.bNoRefresh and tOwner[cl]
  for _, sp in ipairs(rec and rec.tSplines or {}) do
    local h = sp.h and sp.h[1]
    if h ~= nil then
      local ok, err = pcall(function()
        local tr = sp.obj:GetTransform()
        local p = tr:GetPos()
        for _, v in ipairs({ p + Vector3:new(0.25, 0, 0.25), p }) do
          h:BeginVolumeModificationsBlock()
          local okS, errS = pcall(function() sp.obj:SetTransform(tr:WithPos(v), {}) end)
          h:EndVolumeModificationsBlock()
          if not okS then error(errS, 0) end
        end
      end)
      L("local tool: its path is worked out again -> " .. tostring(ok) .. (ok and "" or " " .. tostring(err)))
    end
  end
end
local function release()
  HD.ptRemote = nil   -- the peer action is over: the preview made below is this player's
  if not bSusp then return end
  local nTurn = 0
  ::again::
  local sl = tLoc
  if sl and not sl.ptReal and HD.gone(sl) then
    L("local tool: nobody waits for its preview any more")
    sl.bDropped = true
    tAlias[sl.ptTool] = nil
    tLoc, sl = nil, nil
  end
  if sl and not sl.ptReal and not sl.bDropped and not sl.cl then
    sl.bDropped = true
    L("local tool: its preview is not given back (opened before this session): the tool makes a new one when it moves")
  end
  -- What this player holds was taken away by the action just applied (deleted, or undone): its change list names a part that is gone, and
  -- a missing part must never reach the game (see H.MOVE). The tool is put down instead.
  -- (between two previews of a tool, the last one it showed tells what it holds)
  if not (sl and (sl.ptReal or sl.bDropped)) then
    local cl
    if sl then cl = sl.cl else cl = HD.clLast end
    local nGone = cl ~= nil and HD.partGone(cl) or nil
    if nGone then
      if sl then sl.bDropped = true end
      HD.clLast = nil
      L("local tool: part " .. nGone .. " in hand is gone, the tool is put down")
      local bWas = bRemote
      bRemote = false   -- (what the tool cancels now is this player's own preview)
      local ok, err = pcall(function() require("Editors.Shared.BaseEditMode").SetNewMode("Select") end)
      bRemote = bWas
      if not ok then L("local tool: not put down: " .. tostring(err)) end
      if sl and tLoc == sl then tLoc = nil end   -- (a tool that waits for its preview is told that it is over)
    end
  end
  if sl and not sl.ptReal and not sl.bDropped and HD.fenceGone(sl.cl) then
    L("local tool: the fence in hand hangs on a piece that is gone, " .. (sl.bCommit and "it is not placed" or "the tool makes a new one"))
    sl.bDropped = true
    if sl.bCommit then   -- (nobody was told of it: HD.fenceMade)
      tLoc = nil
      HD.nHandCheck = MPZ.nTicks + 60   -- (its tool selects what it believes it made)
      if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Un autre joueur vient de retirer la clôture sur laquelle vous construisiez.", "Another player has just taken away the fence you were building on.", true) end
    end
  end
  if sl and not sl.ptReal and not sl.bDropped and sl.bLakeAgain then
    local b = HD.lakeAgain(sl)
    while b == nil and tLoc == sl do coroutine.yield() if tLoc == sl then b = HD.lakeAgain(sl) end end
    if tLoc == sl and not b then HD.lakeNo(sl) end
  elseif sl and not sl.ptReal and not sl.bDropped and HD.lakeGone(sl.cl) then
    L("local tool: the water in hand is gone, no preview")   -- (two players who empty the same lake)
    sl.bDropped, sl.bNo, tLoc = true, true, nil
  end
  if sl and not sl.ptReal and not sl.bDropped and tLoc == sl then
    L("local tool: its preview is given back")
    sl.bRedo = nil
    HD.workedOutAgain(sl.cl)
    local function mine(f, ...) HD.nWho = 0 local ok, wt, pt = pcall(f, ...) HD.nWho = nil if not ok then error(wt, 0) end return wt, pt end
    local wt, pt = mine(prevPreview, sl.cl)
    local n = 0
    while (wt == nil or pt == nil) and n < 600 and tLoc == sl do coroutine.yield() n = n + 1 wt, pt = mine(prevPreview, sl.cl) end
    HD.ptRemote = nil   -- (this one is this player's: taken for the peer's, it was cancelled under the tool when the session ended)
    if pt ~= nil and tLoc == sl then
      sl.ptReal = pt
      sl.wtPrev = wt
      HD.tPeer = nil   -- (this one is the tool's)
      L("local tool: preview back after " .. n .. " frame(s)")
      if sl.bCommit then
        L("commit asked during a suspension: done now")
        -- (as the game's tools do: once the preview is made, and only if the game agrees)
        n = 0
        while wt and not api.undo.IsOperationComplete(wt) and n < 600 do coroutine.yield() n = n + 1 end
        while not HD.coloursBack(sl) and n < 600 do coroutine.yield() n = n + 1 end
        local b = tUndoPrev.CanCommitPreview(pt)
        n = 0
        while b == nil and n < 300 do coroutine.yield() n = n + 1 b = tUndoPrev.CanCommitPreview(pt) end
        if b then
          wt = mine(prevCommit, pt)
          HD.step(sl.sStep or "?", true) if HD.accOf then local e = HD.accOf(0) e.ids, e.nLate = sl.ids, sl.bMarked and MPZ.nTicks - 99 or MPZ.nTicks HD.keepItems(e, sl.tItems, sl.tSent) end
          HD.tAgain = sl.tSent
          n = 0
          while wt and not api.undo.IsOperationComplete(wt) and n < 600 do coroutine.yield() n = n + 1 end
        else
          HD.cancel(pt)
          uncovered("what this player placed, and the others were told of, could not be placed any more", nil, false)
        end
        if sl.sLake then pcall(HD.tGtPrev.ResetPreviewLakeAddition, HD.gt) if not b then HD.lakesAsk() end end
        if tLoc == sl then tLoc = nil end
      end
    elseif pt ~= nil then
      -- (the tool let go of it meanwhile. Not cancelled before it is made, see acquire)
      n = 0
      while wt and not tUndoPrev.IsOperationComplete(wt) and n < 600 do coroutine.yield() n = n + 1 end
      local wtD = HD.cancel(pt)
      while wtD and not tUndoPrev.IsOperationComplete(wtD) and n < 1200 do coroutine.yield() n = n + 1 end
    else L("could not restore the local preview") end
  end
  -- (the tool let go of its preview while it was being given back, and asked for another: that one is still to be made)
  nTurn = nTurn + 1
  if tLoc and tLoc ~= sl and tLoc.bTicket and not tLoc.ptReal and not tLoc.bDropped and nTurn < 20 then goto again end
  bSusp = false
end
-- An action is over. When others wait behind it, the tool gets its preview back after them, or after a second: given back and taken away
-- again for each edit of another player's brush, it cost more time than the edits, and the more there were the later this game got (a guest
-- was a minute and a half behind on 26/12/2026). What this player has just placed does not wait: it is done now.
HD.giveBack = function(bFailed)
  local pt = HD.ptRemote
  if bFailed and pt ~= nil and MPZ.tOpen and MPZ.tOpen.pt == pt then   -- (an action that failed half way: its own preview does not stay)
    L("an action failed, its preview is taken away")
    HD.ptRemote = nil
    local wt, n = HD.cancel(pt), 0
    while wt and not tUndoPrev.IsOperationComplete(wt) and n < 600 do coroutine.yield() n = n + 1 end
  end
  HD.ptRemote = nil
  if not bSusp then return end
  -- (it comes after the changes that waited for the piece in hand, for a few seconds at most: others may keep building)
  local bMine = tLoc and tLoc.bCommit
  local bPress = tLoc and tLoc.bPress   -- (this player has just put the piece down, its tool waits for its preview to do it: HD.trackTool)
  local nAway = MPZ.nTicks - (HD.tSusp or 0)
  -- (what waited is done without a stop in between: the piece came back for one frame every second, 55 times in a minute, 26/12/2026. When it takes
  -- too long the piece is shown again, for five seconds at least, and the rest waits meanwhile)
  -- (The host's own change was told at once, before all that is still to be read: it is made before that here too. Made after it, a part a guest had read of
  -- and deleted was "missing", then made, and stood in the host's zoo alone.)
  if HD.bDrain and not MPZ.bNoLazy and not bPress and (MPZ.sCoopPeer or not bMine) and nAway < (bMine and 300 or HD.nDrainMost) then tStats.nLazy = (tStats.nLazy or 0) + 1 return end
  if MPZ.bNoLazy or bMine or bPress or nAway >= 60 then
    if HD.bDrain and not bMine and not MPZ.bNoHandWait and #(MPZ.Link and MPZ.Link.tAhead or {}) > 0 then HD.bDrain = nil HD.tWaitAt = api.time.GetTotalTimeUnscaled() - HD.nHandWait + 5 end
    release()
    return
  end
  tStats.nLazy = (tStats.nLazy or 0) + 1
end
-- The game's track editor. It asks once whether its piece can be put down, where the other tools ask until they know: a click during a change of
-- another player was lost (and stopped the editor for good, see GetCommitFailReasons above). It waits for the answer now.
-- Its work is done in a coroutine of its own, and an error in there is told to nobody: the editor stays on the screen, takes no click and no
-- Escape, and nothing else can be opened. The error is written in the log, and the editor is closed.
HD.tTrackTool = {}
HD.trackTool = function()
  local T, M = require("Editors.Track.TrackEditSelection"), require("Editors.Track.TrackEditMode")
  local prev = rawget(T, "CommitPreview")
  if type(prev) == "function" then
    HD.tTrackTool[#HD.tTrackTool + 1] = { T, "CommitPreview", prev }
    rawset(T, "CommitPreview", function(self, ...)
      local pt, n = rawget(self, "previewToken"), 0
      local sl = pt ~= nil and tAlias[pt]
      while sl and n < 1200 and not bStop and tLoc == sl and not sl.bDropped and rawget(self, "changelist") do
        local m = rawget(self, "tTrackEditMode")
        if type(m) == "table" and rawget(m, "bStopRunning") or undo.CanCommitPreview(pt) ~= nil then break end
        sl.bPress = true
        n = n + 1
        coroutine.yield()
      end
      if sl then sl.bPress = nil end
      if n > 0 then L("track editor: the piece put down during another player's change waited " .. n .. " frame(s)") end
      return prev(self, ...)
    end)
  end
  local prevRun = rawget(M, "Run")
  if type(prevRun) == "function" then
    HD.tTrackTool[#HD.tTrackTool + 1] = { M, "Run", prevRun }
    rawset(M, "Run", function(self)   -- (the game's own, which does not look at what comes back)
      self.run = coroutine.create(self.MainRun)
      local ok, err = coroutine.resume(self.run, self)
      while ok and coroutine.status(self.run) ~= "dead" do
        local a, b = coroutine.yield()
        ok, err = coroutine.resume(self.run, a, b)
      end
      if not ok then L("track editor: THE GAME'S TOOL STOPPED: " .. tostring(err)) end
      while true do coroutine.yield() end
    end)
  end
end
HD.trackWatch = function()   -- a track editor that has stopped is closed, as the game does when its ride is gone
  local BU = require("Editors.Shared.BaseUIMode")
  local bDead = false
  for _, B in ipairs({ BU, require("Editors.Shared.BaseEditMode") }) do
    local ok, b = pcall(function()
      local m = api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentMode(B.GetModeHelperEntity())
      local co = type(m) == "table" and rawget(m, "tActiveData") and rawget(m, "run")
      return type(co) == "thread" and coroutine.status(co) == "dead" and not rawget(m, "bStopRunning")
    end)
    bDead = bDead or ok and b
  end
  if not bDead then HD.nTrackDead = nil return end
  HD.nTrackDead = (HD.nTrackDead or 0) + 1
  if HD.nTrackDead % 300 ~= 20 then return end   -- (it may be closing on its own; and once more every few seconds, should it stay)
  local ok, err = pcall(function() BU.SetNewMode("Select") end)
  L("track editor: it has stopped, it is closed -> " .. tostring(ok) .. (ok and "" or " " .. tostring(err)))
  if HD.nTrackDead == 20 and MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "L'éditeur de rails s'était arrêté : il a été fermé, vous pouvez le rouvrir.", "The track editor had stopped working: it has been closed, you can open it again.", true) end
end
do
  local ok, err = pcall(HD.trackTool)
  if not ok then L("track editor not followed: " .. tostring(err)) end
end
-- The piece in hand: the game shows one preview at a time, so each action of another player takes it away for a tenth of a second, and with two
-- people building it flashed at every piece the other one put down (26/12/2026, the host too). What the others build waits therefore while this
-- player holds a piece still: until it is put down or let go, HD.nHandWait seconds at most, and what waited is then done in one go. To this game it is
-- as if those messages had come a little later. The order of the changes stays the same for everybody: what is put down while some wait is done after
-- them (see CommitPreview), as if it had been put down during them; so is a step taken back. Whatever does not touch the zoo (animals on the
-- move, clock, chat) goes on meanwhile. MPZ.bNoHandWait = true: each action at once, as before.
HD.nHandWait = 20   -- (6 at first: with two others building the piece still went away every few seconds)
HD.nDrainMost = 600   -- (ticks: a frame is one or two)
HD.nHandMost = 600   -- (messages: somebody who paints the ground sends ten a second, and 40 were there after four seconds)
HD.tHandPass = { ANIM = true, APOS = true, SIM = true, SKY = true, RATING = true, NARR = true, SPEED = true }
HD.tHandNow = { KA = true, LOBBY = true, CHAT = true, REPORT = true }
HD.needsHand = function(c) return c == "RFIX" or c == "RFIXTELL" or HD.tBuild[c] or HD.tRideStep[c] or c == "UNDO" or c == "REDO" or c == "CKPT" or HD.tHandLook[c] end
-- (these only look, but at a zoo without the piece in hand: it was put aside for each of them)
HD.tHandLook = { LPRINT = true, HPRINT = true, RPRINT = true, SAMEQ = true, HEAL = true, HEALA = true, WHEREF = true }
HD.inHand = function()   -- a tool shows a piece, or asked for it a moment ago (it asks again each time the piece moves)
  if tLoc and (tLoc.bCommit or tLoc.bLost or tLoc.bDropped) then return false end
  return tLoc ~= nil and tLoc.cl ~= nil and tLoc.ptReal ~= nil or MPZ.nTicks - (HD.nHandAt or -99) <= 10
end
-- may what the others build wait? K: link.lua's state; nInject: what this game has still to do itself
HD.keeps = function(K, nInject)
  local n = #(K.tAhead or {})
  local t = api.time.GetTotalTimeUnscaled()
  local b = not (MPZ.bNoHandWait or bSusp or HD.bDrain or HD.bPace or HD.bNewZoo or HD.tBat or MPZ.bFrozen) and nInject == 0 and HD.tUndoAsk[1] == nil
    and K.sState == "idle" and not (K.bHold or K.bQuiet or K.bWantSync or K.tWait or K.bHandoffPending or K.sHandoff or K.bInHub) and next(K.tNeed or {}) == nil
    and (n == 0 or HD.tWaitAt ~= nil) and n < HD.nHandMost and not (HD.tWaitAt and t - HD.tWaitAt >= HD.nHandWait) and HD.inHand()
  if not b and HD.tWaitAt then
    HD.tWaitAt = nil
    HD.bDrain = n > 0
    if n > 0 then tStats.nDrain = (tStats.nDrain or 0) + 1 L(n .. " message(s) waited for the piece in hand: done now") end
  end
  return b
end
-- a message read while a piece is in hand -> true: it waits
HD.waits = function(K, s, k)
  local c = s:match("^[^|]*")
  if HD.tHandPass[c] or HD.tHandNow[c] or (c == "OK" or c == "REFUSED") and HD.tHandPass[s:match("^%u+|([^|]*)") or ""] then return false end
  if not HD.tWaitAt then
    if not HD.needsHand(c) then return false end
    HD.tWaitAt = api.time.GetTotalTimeUnscaled()
  end
  K.tAhead = K.tAhead or {}
  K.tAhead[#K.tAhead + 1] = { s = s, k = k }
  -- (the zoo itself is about to change hands, or that player leaves: in order, and now)
  if c == "RESYNC" or c == "FILE" or c == "BYE" or c == "HANDOFF" or c == "HELLO" then HD.tWaitAt = HD.tWaitAt - HD.nHandWait end
  return true
end
-- What this player put down while the others' changes were being made is told at once and made here once the tool gets its preview back. The host's answer
-- to it says: whatever comes from now on was done after it. So it is made here before that. (A tree the guest had moved, and somebody else a moment
-- later, went back to the guest's place in the guest's game alone.)
HD.ownFirst = function(c)
  HD.tInN[c] = (HD.tInN[c] or 0) + 1
  local m = MPZ.sCoopPeer and bSusp and tLoc and tLoc.bCommit and tLoc.tMark
  return m and m[c] ~= nil and HD.tInN[c] >= m[c] or false
end
HD.told1 = function(t)   -- how many of each kind the host had been sent once these were
  local m = {}
  for _, x in ipairs(t or {}) do local c = x:match("^%u+") if c then m[c] = HD.tOutN[c] end end
  return m
end
-- This player puts the piece down while changes of the others wait -> what its tool waits for; the piece is made after them, by release()
HD.bStop = function() return bStop end
HD.commitLater = function(sl)
  if not MPZ.sCoopPeer then return nil end   -- (the host's order is everybody's: it is told now, so it is made now; see HD.giveBack)
  if not (HD.tWaitAt or HD.bDrain) or not sl or not sl.ptReal or sl.bRedo or not sl.cl or sl.bOld or tLoc ~= sl then return nil end
  sl.bCommit, sl.bGiven = true, true
  HD.tSusp = MPZ.nTicks
  bSusp = true   -- (the tool gets no other preview until then)
  tStats.nAfter = (tStats.nAfter or 0) + 1
  if tLake[sl.cl] and tLake[sl.cl]:sub(1, 9) == "LAKE|add|" then sl.sLake, sl.bLakeAgain, sl.nLake = tLake[sl.cl], true, nil end   -- (its tool closes the lake preview now)
  return HD.commitWait(sl)
end
-- the safety net: a change this file cannot describe to the others ends with the whole zoo being shared (link.lua)
HD.uncovered = function(sWhy, k, bSure) return uncovered(sWhy, k, bSure) end
-- The roofs of the habitats: the change list does not say what is asked for which habitat, so what the tool asks it is noted. Not one
-- message told of a roof before (25/12/2026): it was in one game only. Noted for the last few change lists only, forgotten once told
-- and with the zoo: a change list of a zoo that is gone must not be kept (link.lua, DropWorld).
HD.tRoofs, HD.tRoofHook = {}, nil
C.roofs = function(b)
  local m = getmetatable(b)
  local t = m and m.__index
  if HD.tRoofHook or type(t) ~= "table" then return end
  HD.tRoofHook = { t = t }
  local function note(b, c, nID, d)
    local r
    for _, x in ipairs(HD.tRoofs) do if x.b == b then r = x end end
    if not r then
      if #HD.tRoofs >= 4 then table.remove(HD.tRoofs, 1) end
      r = { b = b, t = {} }
      HD.tRoofs[#HD.tRoofs + 1] = r
    end
    if c == "Z" then r.t = {} elseif nID ~= nil then r.t[nID] = { c = c, d = HD.roofData(d) } end
  end
  for k, c in pairs({ AddRoof = "A", ChangeRoof = "C", RemoveRoof = "R", Clear = "Z" }) do
    local prev = rawget(t, k)
    if type(prev) == "function" then
      HD.tRoofHook[k] = prev
      rawset(t, k, function(self, x, y, ...)
        if not bStop and not bRemote then pcall(note, self, c, x, y) end
        return prev(self, x, y, ...)
      end)
    end
  end
end
-- How far a selection of fences is pulled, in height: only some of its posts follow it, so the others are told (HD.selMoved). Called at
-- each frame while the tool is in hand: the last one is kept, for the change list it was made for.
do
  local hb = api.world.GetWorldAPIs().habitatboundary
  local prev = hb and hb.MultiSelectMove   -- (not rawget: the game puts its functions in this table when they are first asked for)
  if type(prev) == "function" then
    tVolPrev["hb:MultiSelectMove"] = prev
    rawset(hb, "MultiSelectMove", function(self, tSel, v, e, ...)
      if not bStop and not bRemote then pcall(function() HD.selLast = { b = e.oHabitatBoundaryChangeList, y = v:GetY() } end) end
      return prev(self, tSel, v, e, ...)
    end)
  end
end
-- the data of a roof, flat: "d" + the name; its colours as those of a panel (HD.colours)
HD.roofData = function(t)
  local d = {}
  for x, v in pairs(type(t) == "table" and t or {}) do
    local ty = type(v)
    if ty == "number" or ty == "string" or ty == "boolean" then d["d" .. tostring(x)] = v
    elseif x == "tFlexiColours" and ty == "table" then
      for y, c in pairs(v) do
        local tc = type(c)
        if tc == "number" or tc == "string" or tc == "boolean" or tc == "vector3" then d["dfx" .. (type(y) == "number" and "n" or "s") .. tostring(y)] = c end
      end
    end
  end
  return d
end
HD.roofForget = function(b) for i = #HD.tRoofs, 1, -1 do if HD.tRoofs[i].b == b then table.remove(HD.tRoofs, i) end end end
-- Before the change is made: what was asked, and the roofs the game itself lists as changed or removed (a fence changed under a roof, a
-- selection taken away or painted as a whole). tHab: the number of each habitat -> its name in every game.
HD.roofList = function(b, tHab)
  local WA = api.world.GetWorldAPIs()
  local hb, tAsked, r = WA.habitatboundary, {}, {}
  for _, x in ipairs(HD.tRoofs) do if x.b == b then tAsked = x.t end end
  for nID, o in pairs(tAsked) do
    if not tHab[nID] then return nil end
    o.d.k, o.d.h = o.c, tHab[nID]
    r[#r + 1] = { nID = nID, s = enc(o.d) }
  end
  for eRoof, eHab in pairs(b.GetHabitatEntityIDsForChangedRoofs and b:GetHabitatEntityIDsForChangedRoofs() or {}) do
    local nID = WA.habitat:GetHabitatIDFromEntityID(eHab)
    if nID and not tAsked[nID] then
      local eNow = hb:GetRoof(eHab)
      r[#r + 1] = { nID = nID, h = tHab[nID], bSee = true, sWas = eNow ~= nil and enc(HD.roofData(hb:GetRoofChangeListData(eNow))) or "" }
    end
  end
  for _, eRoof in pairs(b.GetRemovedRoofEntityIDs and b:GetRemovedRoofEntityIDs() or {}) do
    local nID = hb:GetRoofHabitat(eRoof)
    if nID and not tAsked[nID] then
      -- (its habitat may be going with it, and be in no list any more: it stood where its gate does)
      local h = tHab[nID]
      for _, o in pairs(not h and b.GetRemovedAttachableProps and b:GetRemovedAttachableProps() or {}) do
        local d = o:GetAllData()
        if d.nHabitatID == nID then h = f9(d.vPos:GetX()) .. "," .. f9(d.vPos:GetY()) .. "," .. f9(d.vPos:GetZ()) .. "#1" end
      end
      if not h then return nil end
      r[#r + 1] = { nID = nID, s = enc({ k = "R", h = h }) }
    end
  end
  return r
end
-- ... and once it is made: a roof that only follows its fence follows it in the other games as well
HD.roofText = function(tList)
  local WA = api.world.GetWorldAPIs()
  local hb, tE, r = WA.habitatboundary, {}, {}
  for _, e in pairs(WA.habitat:GetHabitats() or {}) do tE[WA.habitat:GetHabitatIDFromEntityID(e)] = e end
  for _, x in ipairs(tList) do
    if x.s then r[#r + 1] = x.s
    elseif x.h and tE[x.nID] then
      local eNow = hb:GetRoof(tE[x.nID])
      if eNow ~= nil then
        local d = HD.roofData(hb:GetRoofChangeListData(eNow))
        if enc(d) ~= x.sWas then d.k, d.h = "C", x.h r[#r + 1] = enc(d) end
      end
    end
  end
  table.sort(r)
  return table.concat(r, "~")
end
-- what the numbers of the habitats are in every game: the number of each here -> its name ("place#rank")
HD.habitatNames = function()
  local H, t = api.world.GetWorldAPIs().habitat, {}
  for _, e in pairs(H:GetHabitats() or {}) do
    local n = H:GetHabitatIDFromEntityID(e)
    if n and MPZ.SetSync then t[n] = MPZ.SetSync.Key(e) end
  end
  return t
end
-- the pillar standing there: found in space (one that holds nothing yet belongs to no habitat), else among those of the habitats
HD.pillarAt = function(v)
  local WA = api.world.GetWorldAPIs()
  local best, nBest = nil, 0.3
  local function look(o)
    local ok, d = pcall(function() return o:GetAllData() end)
    if ok and type(d) == "table" and d.vBasePos then
      local n = (d.vBasePos - v):Length()
      if n < nBest then best, nBest = o, n end
    end
  end
  for _, e in ipairs(WA.spatial:CylinderQuery(v:PlusY(-1.5), v:PlusY(3), 0.6, WA.spatial.Flag_HabitatBoundary, 0, 512) or {}) do
    local ok, bHit, _, _, _, oPillar = pcall(WA.habitatboundary.GetBoundaryObjectFromEntity, WA.habitatboundary, e)
    if ok and bHit and oPillar then look(oPillar) end
  end
  if best then return best end
  for _, h in pairs(WA.habitat:GetHabitats() or {}) do
    local ok, t = pcall(function() return WA.habitatboundary:GetBoundaryObjectsForHabitat(WA.habitat:GetHabitatIDFromEntityID(h)) end)
    for o in pairs(ok and type(t) == "table" and t.tRoofPillars or {}) do look(o) end
  end
  return best
end
-- k: the slot of the only player whose zoo differs, when it is known. That one gets the host's zoo again (a guest asks for it itself),
-- and nobody else loads anything.
-- bSure: false when the zoos can be compared for it: it is looked for and put right in the background (heal.lua), and nobody is told of it
-- before that has failed. s: the message that was refused, for the place it is about.
uncovered = function(sWhy, k, bSure, s)
  if MPZ.bCoopMute then return end
  L("NOT COVERED: " .. sWhy)
  if bSure == false and MPZ.Heal and not MPZ.bAutoLoad then
    if k then HD.tEcho[k] = nil else HD.tEcho = {} end
    if pcall(MPZ.Heal.Look, sWhy, s) then return end
  end
  if k then HD.tEcho[k] = nil else HD.tEcho = {} end   -- (that zoo is given again: nothing is left to go wrong by)
  if k and MPZ.Link and MPZ.Link.sRole and MPZ.Link.Differs then pcall(MPZ.Link.Differs, k, sWhy) return end
  if MPZ.Link and MPZ.Link.sRole and MPZ.Link.ShareZoo then pcall(MPZ.Link.ShareZoo, "a change no message describes (" .. sWhy .. ")", 20) end
end
do
  local st = api.world.GetWorldAPIs().staff   -- the outfit of one member of the staff: not worth a reload
  for _, k in ipairs({ "SetFlexiColourForTag", "ResetFlexiColourForTag" }) do
    local prev = st and st[k]
    if type(prev) == "function" then tVolPrev["st:" .. k] = prev rawset(st, k, function(...) if not bRemote then MPZ.nQuietCommit = MPZ.nTicks end return prev(...) end) end
  end
  local hb = api.world.GetWorldAPIs().habitatboundary
end
rawset(undo, "CommitPreview", function(pt, ...)
  local wtLater
  if not bRemote and tAlias[pt] and tAlias[pt].bDropped then   -- (nothing is made of it here: the others are not told of it)
    local sl = tAlias[pt]
    tAlias[pt] = nil
    L("local tool: placed something that was dropped, nothing is done")
    return sl.wtDone
  end
  if not bRemote then
    if HD.tHeld then HD.held() end   -- (another change comes: the step marked after it is not the one of the gate)
    local nSent0, nLost0 = tStats.nSent, tStats.nLost or 0
    MPZ.bInCommit = true
    HD.sStep, HD.tSentNow, HD.clLast, HD.tNewIds, HD.tItems = nil, {}, nil, {}, nil
    HD.nCommits = HD.nCommits + 1
    if MPZ.Link and MPZ.Link.StillBuilding then MPZ.Link.StillBuilding() end
    local ok, err = pcall(function()
      local rec = tOwner[pt]
      if not rec and tLake[pt] then
        -- a lake added to a list of lakes to empty (the demolition tool) is in rec-less lists too: only the first is known
        out(tLake[pt]) return
      end
      if not rec then L(tPost[pt] and "commit of what the game adds after a placement (the other games make their own)" or "commit of unknown change list") return end
      if rec.tTrack and rec.tTrack.track then
        local okE, sR = pcall(function() return MPZ.SetSync.RideKey(api.track.GetTrackEntity(rec.tTrack.track)) end)
        if okE and sR then HD.tRideMine[sR] = (HD.tRideMine[sR] or 0) + 1 end
      end
      if rec.tTrack then HD.rideDone(rec.tTrack.sKind ~= "GATE" and rec.tTrack.sKey or nil) end
      -- the tools that work on a selection hold the ride in a composite: moved, removed with it (demolition), or given a colour
      if rec.tTrack and rec.tTrack.sKind == "RIDEMOVE" and not rec.tTrack.sBad then
        local tT = rec.tTrack
        if tDestroyed[tT.comp] then tT.sKind = "RIDEDEL"
        else
          local okM, sM, x, sAct = pcall(HD.rideMove, tT.comp)
          if okM and sM and x == true then rec.tTrack = nil   -- (nothing moved: said below that nothing is known in it)
          elseif okM and sM then tT.sMove, tT.sAct = sM, sAct
          else tT.sBad = "movement: " .. tostring(okM and x or sM) end
        end
      end
      if rec.tTrack and MPZ.TrackMsg and not rec.tTrains and not rec.bcl and not rec.nFlat and not fnAfterCommit
        and #rec.tObjs + #rec.tDel + #rec.tChunks + #rec.tTerOps + #rec.tVolDel + #rec.tOutlines + #rec.tSplines == 0 then
        local tT = rec.tTrack
        if MPZ.TrackMsg.tAfter[tT.sKind] and not tT.sBad then
          if tT.comp then tT.sAt = xform(tT.comp) tT.sAct = tostring(tTerAct[tT.comp] or "") end
          fnAfterCommit = function()
            local okT, sMsg, sWhy = pcall(MPZ.TrackMsg.Text, tT, rec)
            if okT and sMsg and #sMsg < 200000 then out(sMsg) HD.trackLater(tT.track)()
            else uncovered("a track this game could not describe: " .. tostring(okT and sWhy or sMsg):sub(1, 120)) end
          end
          return
        end
        local okT, sMsg, sWhy = pcall(MPZ.TrackMsg.Text, tT, rec)
        if okT and sMsg and tT.sKind == "GATE" then
          local n0 = HD.nCkpt
          fnAfterCommit = function() HD.hold(sMsg, n0) end
          return
        end
        if okT and sMsg and #sMsg < 200000 then
          out(sMsg)
          if rec.tTrack.sKind == "RIDEDEL" then HD.tRideGone[tostring(sMsg:match("^RIDEDEL|([^|]*)"))] = true end
          if rec.tTrack.sKind ~= "RIDEDEL" then fnAfterCommit = HD.trackLater(rec.tTrack.track) end
          return
        end
        tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: a track: " .. tostring(okT and sWhy or sMsg)) return
      end
      -- a ride moved in the same selection as parts or pieces of path goes in their message: one change there as here
      local sRideItem
      if rec.tTrack and rec.tTrack.sKind == "RIDEMOVE" and rec.tTrack.sMove and not rec.tTrack.sBad and not rec.tTrains and not rec.nFlat and not rec.bcl
        and not fnAfterCommit and not rec.tBlueprint and not rec.tHandles and not rec.tStamp and #rec.tObjs + #rec.tChunks > 0
        and #rec.tDel + #rec.tTerOps + #rec.tVolDel + #rec.tOutlines + #rec.tSplines == 0 then
        sRideItem = "RIDE\29" .. rec.tTrack.sKey .. "\29" .. rec.tTrack.sMove .. "\29" .. tostring(rec.tTrack.sAct or "")
        for _, c in ipairs(rec.tChunks) do if tDestroyed[c.comp] then sRideItem = nil end end
      end
      if rec.tTrack and not sRideItem then tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: a ride changed with something else") end
      if rec.tTrains and #rec.tObjs + #rec.tDel + #rec.tChunks + #rec.tTerOps == 0 and not fnAfterCommit then   -- (one change here, one there)
        local t = {}
        for _, sK in ipairs({ "N", "S" }) do if rec.tTrains[sK] then t[#t + 1] = sK .. "|" .. rec.tTrains[sK] end end
        if #t == 1 then out("TRAINS|" .. t[1]) return end
      end
      -- (a brush that shapes and paints in one edit: the others make one edit of it too, "+" says that more follows)
      -- (nothing of an edit the others cannot make as it was made: the whole zoo goes instead, see sWhy below)
      -- (bTerOpen: a brush stroke whose step for undo is not marked yet would make one step with the cut here, two in the
      -- other games: the zoo goes instead)
      if rec.sLakeOp and #rec.tTerOps == 1 and not rec.sTerBad and not fnAfterCommit and not bTerOpen and not rec.sLakeOp:find("?", 1, true)
        and rec.nLakeGen == 2 and not rec.bLakeOdd and HD.lakeRemOk(rec.sLakeOp, rec.sLakeRem)
        and (rec.tTerOps[1]:find("^AddCloseLakePinchPointToChangeList|") or rec.tTerOps[1]:find("^AddOpenLakeJoinToChangeList|")) then
        sUncoveredLake = nil
        MPZ.sLastLakeOp = "LAKEOP|" .. tostring(rec.sTerFlags) .. "|" .. rec.sLakeOp .. "|" .. rec.tTerOps[1]   -- (tests read it)
        out(MPZ.sLastLakeOp)
        L("commit of a lake cut or joined: " .. rec.sLakeOp)
        fnAfterCommit = HD.lakesLater()
        return
      end
      if #rec.tTerOps > 0 and (sUncoveredLake or rec.sTerBad) then sUncoveredLake = sUncoveredLake or rec.sTerBad return end
      for i, op in ipairs(rec.tTerOps) do out("TERRAIN|" .. tostring(rec.sTerFlags) .. "|" .. op .. (i < #rec.tTerOps and "|+" or "|")) end
      if #rec.tTerOps > 0 then bTerOpen = true end
      if #rec.tTerOps > 0 then return end
      if rec.tStamp then
        local st = rec.tStamp
        out("STAMP|" .. st.sKind .. "|" .. st.sPkg .. "|" .. st.sArgs .. "|" .. sLastTerFlags .. "|" .. xform(st.mo))
        return
      end
      if rec.tHandles then
        local h = rec.tHandles
        -- (what the others cannot redo is not sent: nothing known in this commit, and the whole zoo goes instead, as before)
        local sX, okP, sPts
        if h.sDesc and #rec.tOutlines == 0 and #rec.tSplines == 0 then
          sX = xform(h.comp)
          -- once it is done here, what the paths look like around it is sent too: a game where they came out otherwise says so.
          -- Without a place to look at, nothing is sent at all.
          okP, sPts = pcall(HD.handPts, h.sDesc, sX)
        end
        if okP and sPts then
          out("HANDLES|" .. h.sDesc .. "|" .. HD.vcText() .. "|" .. sX .. "|" .. tostring(terAct(h.comp)) .. "|" .. h.sStyle)
          L("commit of path handles " .. h.sDesc:sub(1, 120) .. ", checked around " .. tostring(sPts))
          fnAfterCommit = HD.printLater(sPts)
        else L("commit of path handles the others cannot find again") end
        return
      end
      if rec.bcl then
        local ok, err = pcall(function()
          local b = rec.bcl
          local function data(o, nID) return HD.fenceData(o, nID, b) end
          local function list(g, f) local r = {} for _, o in pairs(b[g](b) or {}) do r[#r + 1] = f(o) end return table.concat(r, "~") end
          -- "P" + a post's place, "Q" + the two ends of a panel: the entity ids are not the same in every game
          -- "A" + the place of a gate: the gate of a habitat, the way in of an aquarium
          local function id(o) local d = o:GetAllData() return enc(d.vPos and (d.sPropName and "A" or "P") .. v3(d.vPos) or "Q" .. v3(d.vBasePosStart) .. ">" .. v3(d.vBasePosEnd)) end
          -- removed objects carry committed ids now; added ones only get theirs once the commit has completed
          local sRemPosts, sRemPanels = list("GetRemovedControlPosts", id), list("GetRemovedPanels", id)
          for _, g in ipairs({ "GetRemovedControlPosts", "GetRemovedPanels" }) do for _, o in pairs(b[g](b) or {}) do local n = o:GetAllData().nEntityID if n then MPZ.Coop.tFences[n] = nil end end end
          local sRemProps = b.GetRemovedAttachableProps and list("GetRemovedAttachableProps", id) or ""
          local tHab = HD.habitatNames()
          local tRoofs = HD.roofList(b, tHab)
          HD.roofForget(b)
          if not tRoofs then sUncovered = "a roof" tRoofs = {} end
          local function pil(o) return enc("I" .. v3(o:GetAllData().vBasePos)) end
          local tPn, tPc, sPr = {}, {}, {}
          for _, o in pairs(b.GetAddedRoofPillars and b:GetAddedRoofPillars() or {}) do tPn[#tPn + 1] = o end
          for _, o in pairs(b.GetRemovedRoofPillars and b:GetRemovedRoofPillars() or {}) do sPr[#sPr + 1] = pil(o) end
          for o, n in pairs(b.GetChangedNewRoofPillars and b:GetChangedNewRoofPillars() or {}) do tPc[#tPc + 1] = { pil(o), n } end
          sPr = table.concat(sPr, "~")
          -- What is changed where it stands (a panel made higher, of another kind, painted; a post pulled up or moved): the change
          -- list has it apart from what is added and removed, and it was sent to nobody until 25/12/2026. Named by where it was.
          local tCp, tCq = {}, {}
          for o, n in pairs(b.GetChangedNewControlPosts and b:GetChangedNewControlPosts() or {}) do tCp[#tCp + 1] = { id(o), n, o:GetAllData().nEntityID } end
          for o, n in pairs(b.GetChangedPanels and b:GetChangedPanels() or {}) do tCq[#tCq + 1] = { id(o), n, o:GetAllData().nEntityID } end
          -- A habitat is named by a panel of it this change leaves alone, and the side it is on: while a gate is being moved, the place of
          -- its habitat is already the new one.
          local tTouched = {}
          for _, g in ipairs({ "GetAddedPanels", "GetRemovedPanels" }) do for _, o in pairs(b[g](b) or {}) do tTouched[id(o)] = true end end
          for _, x in ipairs(tCq) do tTouched[x[1]] = true tTouched[id(x[2])] = true end
          local function habName(n)
            local okN, t = pcall(function() return api.world.GetWorldAPIs().habitatboundary:GetBoundaryObjectsForHabitat(n) end)
            for o in pairs(okN and type(t) == "table" and t.tPanels or {}) do
              local d = o:GetAllData()
              if (d.nLeftHabitatID == n) ~= (d.nRightHabitatID == n) then
                local s = id(o)
                if not tTouched[s] then return (d.nLeftHabitatID == n and "L" or "R") .. s:sub(2) end
              end
            end
            return tHab[n]
          end
          local bRoof = #tRoofs > 0 or #tPn + #tPc + #tCp + #tCq > 0 or sPr ~= ""
          local tP, tQ, tA = {}, {}, {}
          for _, o in pairs(b.GetAddedAttachableProps and b:GetAddedAttachableProps() or {}) do tA[#tA + 1] = o end
          for _, o in pairs(b:GetAddedControlPosts() or {}) do tP[#tP + 1] = o end
          for _, o in pairs(b:GetAddedPanels() or {}) do tQ[#tQ + 1] = o end
          if #tP + #tQ + #tA > 0 or sRemPosts .. sRemPanels .. sRemProps ~= "" or bRoof then
            if HD.tFenceLate then pcall(HD.fenceSettled, HD.tFenceLate) HD.tFenceLate = nil end
            HD.nFenceSeq = HD.nFenceSeq + 1
            local okF, tF = pcall(HD.fenceBefore, tP, tQ, tA, b)
            if okF and #tRoofs + #tPn + #tPc == 0 and sPr == "" then rec.tFence = tF
            else rec.bNoFence = true if not okF then L("how the fences were before is not known: " .. tostring(tF)) end end
            local tDel = {}
            for _, g in ipairs({ "GetRemovedControlPosts", "GetRemovedPanels" }) do for _, o in pairs(b[g](b) or {}) do tDel[#tDel + 1] = o end end
            fnAfterCommit = function()
              if not HD.fenceMade(tP, tQ, tDel) then L("a fence this player placed was not made: nobody is told") return end
              local r1, r2, r3, tNums = {}, {}, {}, {}
              -- (the habitats that were there before this change, by their name: a number is not the same habitat in every game)
              local function nums(o) local d = o:GetAllData() for _, n in ipairs({ d.nHabitatID or 0, d.nLeftHabitatID or 0, d.nRightHabitatID or 0 }) do if tHab[n] then tNums[n] = true end end end
              for _, l in ipairs({ tA, tQ }) do for _, o in ipairs(l) do nums(o) end end
              for _, x in ipairs(tCq) do nums(x[2]) end
              for i, o in ipairs(tA) do r3[i] = data(o) end
              for i, o in ipairs(tP) do r1[i] = data(o) end
              for i, o in ipairs(tQ) do r2[i] = data(o) end
              for _, l in ipairs({ tP, tQ }) do for _, o in ipairs(l) do local n = o:GetAllData().nEntityID if n then MPZ.Coop.tFences[n] = n end end end
              MPZ.sLastBarrier = api.time.GetTotalTimeUnscaled()
              MPZ.sLastBarrierMsg = "BARRIER|" .. table.concat(r1, "~") .. "|" .. table.concat(r2, "~") .. "|" .. sRemPosts .. "|" .. sRemPanels .. "|" .. table.concat(r3, "~") .. "|" .. sRemProps   -- (tests read it)
              if bRoof or next(tNums) then
                local r4, r5, r8, sRoofs = {}, {}, {}, HD.roofText(tRoofs)
                for n in pairs(tNums) do r8[#r8 + 1] = enc(n .. "=" .. habName(n)) end
                table.sort(r8)
                for i, o in ipairs(tPn) do r4[i] = data(o) end
                for i, x in ipairs(tPc) do r5[i] = x[1] .. "~" .. data(x[2]) end
                local r6, r7 = {}, {}
                for i, x in ipairs(tCp) do r6[i] = x[1] .. "~" .. data(x[2], x[3]) end
                for i, x in ipairs(tCq) do r7[i] = x[1] .. "~" .. data(x[2], x[3]) end
                MPZ.sLastBarrierMsg = MPZ.sLastBarrierMsg .. "|" .. sRoofs .. "|" .. table.concat(r4, "~") .. "|" .. sPr .. "|" .. table.concat(r5, "~") .. "|" .. table.concat(r6, "~") .. "|" .. table.concat(r7, "~") .. "|" .. table.concat(r8, "~")
              end
              out(MPZ.sLastBarrierMsg)
              if rec.tFence then local okA, errA = pcall(HD.fenceNow, rec.tFence, MPZ.sLastBarrierMsg) if not okA then L("how the fences are now is not known: " .. tostring(errA)) end end
            end
          end
        end)
        if not ok then L("barrier send error " .. tostring(err)) sUncovered = "a fence this game could not describe" end
      end
      L("commit objs=" .. #rec.tObjs .. " del=" .. #rec.tDel .. " splines=" .. #rec.tSplines .. " bp=" .. tostring(rec.tBlueprint ~= nil))
      -- a ride in a selection that was moved (a ride alone, or a colour given to a selection, are left as they were)
      if rec.tRideAt and not sRideItem and (#rec.tObjs > 0 or #rec.tChunks > 0) then
        local okR, sNow = pcall(xform, rec.tRideAt[1])
        if not okR or sNow ~= rec.tRideAt[2] then rec.bRide = true end
      end
      if rec.bRide then tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: a ride moved with the selection") end
      -- path chunks moved or copied with a selection: described here, sent below with the parts of the same selection
      local sChunkMsg, sChunkPts, bChunkStill
      if #rec.tChunks > 0 and not rec.bRide then
        local tM = {}
        for _, c in ipairs(rec.tChunks) do if not tDestroyed[c.comp] then tM[#tM + 1] = c end end
        if #tM > 0 then
          local okD, sMsg, sPts, bStill = pcall(HD.chunkMsg, tM)
          if okD and sMsg and sPts ~= "" and not fnAfterCommit then sChunkMsg, sChunkPts, bChunkStill = sMsg, sPts, bStill
          else L("path chunks moved, not described: " .. tostring(okD and sPts or sMsg)) end
        end
      end
      for i = #rec.tObjs, 1, -1 do
        local p = rec.tObjs[i]
        if p.bClone and not p.nFrom then
          L("a copy whose original is not known: sent without its colours")
          p.sName = (PL:GetPartPresentedResourceName(p.obj:GetPlacementPartID())) or nil
        end
        if p.sKind == "PLACE" and type(p.sName) ~= "string" then
          tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: a new part without a name") table.remove(rec.tObjs, i)
        end
      end
      HD.coloursOf(tAlias[pt], rec)
      local okW, tW = pcall(HD.itemsOf, rec)
      HD.tItems = okW and tW or nil
      if not okW then L("what this change was before is not known: " .. tostring(tW)) end
      -- The chunks and the parts of one selection go in one message: the other games make one change of both, which
      -- is refused whole or made whole, and one undo takes back both there as here.
      local bMixed = false
      if sChunkMsg then
        local t, bAll, tNew = {}, true, HD.newIds(rec)
        for _, p in ipairs(rec.tObjs) do
          local id = p.obj:GetPlacementPartID()
          if p.sKind ~= "PLACE" and not (known(id) or HD.sentNow(id)) then bAll = false break end
          if p.sKind == "PLACE" and HD.tNewIds then HD.tNewIds[#HD.tNewIds + 1] = { id = id, sName = p.sName } else HD.tNewIds = nil end
          local s = p.sKind == "PLACE" and "PLACE|" .. tostring(id) .. "|" .. tostring(p.sName) or "MOVE|\3" .. tostring(id) .. "\4"
          local nT = tTerAct[p.obj]
          if nT == nil and rec.comp ~= nil then nT = tTerAct[rec.comp] end
          t[#t + 1] = (s .. "|" .. xform(p.obj) .. partText(p) .. HD.lastField(nT, id, tNew)):gsub("|", "\29")
        end
        if sRideItem then t[#t + 1] = sRideItem end
        if not bAll or sRideItem and bChunkStill then L("path chunks moved with a part the others do not know: not described")
        elseif bChunkStill then
          -- nothing moved (a colour given to a selection): the parts go as ever, the paths are only looked at
          rec.bChunksSent = true
          fnAfterCommit = HD.printLater(sChunkPts)
        else
          rec.bChunksSent, bMixed = true, #t > 0
          if bMixed then MPZ.sLastParts = table.concat(t, "\30") end   -- (tests read it)
          out(sChunkMsg .. "|" .. table.concat(t, "\30"))
          L("commit of path chunk(s) moved" .. (bMixed and (" with " .. #t .. " part(s)") or "") .. ", checked around " .. tostring(sChunkPts))
          fnAfterCommit = HD.printLater(sChunkPts)
          if sRideItem then
            local fnP, fnT = fnAfterCommit, HD.trackLater(rec.tTrack.track)
            fnAfterCommit = function() fnP() fnT() end
          end
        end
      end
      if bMixed then   -- (sent above)
      elseif #rec.tObjs > 1 or sRideItem and #rec.tObjs > 0 then   -- together, so that one undo takes them all back there as here
        L("describes " .. #rec.tObjs .. " parts, the first one " .. (rec.tObjs[1].bClone and "a copy" or rec.tObjs[1].sKind))   -- (before the game is asked about them)
        local t, tNew = {}, HD.newIds(rec)
        for _, p in ipairs(rec.tObjs) do
          local id = p.obj:GetPlacementPartID()
          if p.sKind == "PLACE" and HD.tNewIds then HD.tNewIds[#HD.tNewIds + 1] = { id = id, sName = p.sName } else HD.tNewIds = nil end
          local s = p.sKind == "PLACE" and "PLACE|" .. tostring(id) .. "|" .. tostring(p.sName) or "MOVE|\3" .. tostring(id) .. "\4"
          local nT = tTerAct[p.obj]
          if nT == nil and rec.comp ~= nil then nT = tTerAct[rec.comp] end
          t[#t + 1] = (s .. "|" .. xform(p.obj) .. partText(p) .. HD.lastField(nT, id, tNew)):gsub("|", "\29")
        end
        if sRideItem then t[#t + 1] = sRideItem fnAfterCommit = HD.trackLater(rec.tTrack.track) end
        MPZ.sLastParts = table.concat(t, "\30")   -- (tests read it)
        out("PARTS|" .. MPZ.sLastParts)
      else for _, p in ipairs(rec.tObjs) do
        local id = p.obj:GetPlacementPartID()
        -- What the tool asked the ground to do under the part (flatten it or leave it: the player's "flatten terrain" option)
        -- goes last, as "T<n>". Buildings flatten the ground; ordinary scenery never does (probed 24/12/2026).
        local nT1 = tTerAct[p.obj]
        if nT1 == nil and rec.comp ~= nil then nT1 = tTerAct[rec.comp] end   -- (the tool that moves a selection tells the group)
        local sT = HD.lastField(nT1, id, HD.newIds(rec))
        if p.sKind == "PLACE" and HD.tNewIds then HD.tNewIds[#HD.tNewIds + 1] = { id = id, sName = p.sName } end
        if p.sKind == "PLACE" then out("PLACE|" .. tostring(id) .. "|" .. tostring(p.sName) .. "|" .. xform(p.obj) .. partText(p) .. sT)
        elseif known(id) or HD.sentNow(id) then   -- (told a moment ago and not answered yet: it waits for the answer)
          local sAt = xform(p.obj)
          HD.tMyMove[id] = sAt
          out("MOVE|" .. pid(id) .. "|" .. sAt .. partText(p) .. sT)
        else tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: move of part " .. tostring(id) .. ", the peer's id for it is unknown") end
      end end
      if #rec.tChunks > 0 then
        local t, nMoved = {}, 0
        for _, c in ipairs(rec.tChunks) do if tDestroyed[c.comp] then t[#t + 1] = c.sPos else nMoved = nMoved + 1 end end
        if #t > 0 then out("DELCHUNK|" .. table.concat(t, ";")) end
        if nMoved > 0 and not rec.bChunksSent then tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: move of " .. nMoved .. " path chunk(s)") end
      end
      for _, sHit in ipairs(rec.tVolDel) do out("DELVOL|" .. sHit) end
      for _, o in ipairs(rec.tOutlines) do
        local okX, sX = pcall(xform, o.mo or o.comp)
        local okC, sC = pcall(xform, o.comp)
        L("outline commit mo=" .. tostring(okX and sX) .. " comp=" .. tostring(okC and sC))
        out("OUTLINE|" .. o.sOutline .. "|" .. tostring(o.nClip) .. "|" .. tostring(o.nGround) .. "|" .. tostring(o.sStamp) .. "|" .. (okX and sX or sC) .. "|" .. tostring(terAct(o.comp, o.mo)) .. "|" .. (math.type(rec.nMagic) == "integer" and tostring(rec.nMagic) or ""))
        -- (a hole cut in the paths: how they look around it afterwards is sent too)
        if rec.nMagic ~= nil and rec.nMagic == vol.MagicMode_CutPaths then
          local okP, sPts = pcall(HD.outPts, o.sOutline, okX and sX or sC)
          if okP and sPts then fnAfterCommit = HD.printLater(sPts) else uncovered("a hole cut in a path, without a place to look at: " .. tostring(sPts), nil, false) end
        end
      end
      for _, sp in ipairs(rec.tSplines) do
        out("PATH|" .. sp.sStart .. "|" .. v3(sp.obj:GetPosition()) .. "|" .. sp.sFlags .. "|" .. tostring(sp.sData) .. "|" .. tostring(sp.sOpts)
          .. "|" .. table.concat(sp.tCps, ";") .. "|" .. tostring(sp.sBorder) .. "|" .. tostring(terAct(sp.obj)) .. "|" .. HD.vcText(HD.tVCPath))
      end
      if rec.tBlueprint then
        -- with the terrain the blueprint brings, or not: the tool's own rule (BlueprintPlacementMode.OnTryCommitCheck)
        local sFlat = "1"
        pcall(function()
          local n = rec.tBlueprint.obj:GetFlattenTerrainToggleState()
          if n == ed.FlattenTerrain_Unlocked then sFlat = api.gamevolatileconfig.GetShouldFlattenTerrain() and "1" or "0"
          elseif n == ed.FlattenTerrain_LockedNeverFlatten then sFlat = "0" end
        end)
        pcall(function() local p = rec.tBlueprint.obj:GetPosition() tBpSent = { x = p:GetX(), z = p:GetZ(), nLakes = lakeCount() } end)
        local tBp = tBpSent
        -- Told once it is made here, with the places of some of its parts and how the whole was moved: the frame of a blueprint does not say which way
        -- the building faces (two games gave the same file another front, a quarter or half a turn off, 27/12/2026).
        local sBp = "BLUEPRINT|" .. tostring(rec.tBlueprint.sPath) .. "|" .. xform(rec.tBlueprint.obj) .. "|" .. sFlat
        local okM, sMove, sNo = pcall(HD.rideMove, rec.tBlueprint.obj)
        if not okM or not sMove then L("blueprint: movement not known: " .. tostring(okM and sNo or sMove)) end
        local sStep = HD.stepName(sBp)
        HD.sStep = (HD.sStep and HD.sStep .. "\30" or "") .. sStep
        HD.nBpLate = MPZ.nTicks
        local before, prevAfter = snapshot(), fnAfterCommit
        local okB, bOnly = pcall(function() local o = rec.tBlueprint.obj return not o:ContainsHabitatBoundary() and #rec.tObjs == 0 and #rec.tDel == 0 end)
        bOnly = okB and bOnly and HD.pathsNear(tBpSent)
        fnAfterCommit = function()
          if prevAfter then prevAfter() end
          -- (looked at now: a guest that is late answers after this player has changed the ground there again)
          if tBp then pcall(function() tBp.sGround, tBp.nLakes = bpGround(tBp.x, tBp.z), lakeCount() - tBp.nLakes end) end
          local new = {} for id, sName in pairs(snapshot()) do if not before[id] then new[id] = sName end end
          new = HD.atPlaces(new)
          HD.nBpLate = nil
          pcall(HD.keepBuilding, sStep, new, bOnly, tBp)
          local sWas = HD.sStep
          out(sBp .. "|" .. HD.bpRefs(new) .. "|" .. (okM and sMove or ""))
          HD.sStep = sWas   -- (a change being made at this very moment keeps its own name)
          for _, k in ipairs(peers()) do local q = bpq(tBpMineOf, k) q[#q + 1] = new matchBlueprints(k) end
        end
      end
      if #rec.tDel > 0 then
        local t, nLost = {}, 0
        for _, id in ipairs(rec.tDel) do
          if known(id) or HD.sentNow(id) then t[#t + 1] = pid(id) .. "~" .. tostring(rec.tDelName[id] or "") else nLost = nLost + 1 end
        end
        if nLost > 0 then tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: delete of " .. nLost .. " part(s), the peer's ids for them are unknown") end
        if #t > 0 then out("DELETE|" .. table.concat(t, ",")) end
      end
    end)
    if not ok then L("commit error " .. tostring(err)) end
    MPZ.bInCommit = false
    HD.nHandAt = nil
    wtLater = not tPost[pt] and not fnAfterCommit and HD.commitLater(tAlias[pt]) or nil
    if not tPost[pt] and (HD.sStep or fnAfterCommit) then
      local sl = tAlias[pt]
      if sl and (wtLater or not sl.ptReal) then sl.sStep, sl.tSent, sl.ids, sl.tItems, sl.tMark = HD.sStep, HD.tSentNow, HD.tNewIds, HD.tItems, HD.told1(HD.tSentNow)   -- (made later, after the other player's action: see release)
      else HD.step(HD.sStep or "?", true) HD.accOf(0).ids = HD.tNewIds HD.keepItems(HD.accOf(0), HD.tItems, HD.tSentNow) end
    end
    local rec = tOwner[pt]
    if rec then for _, p in ipairs(rec.tObjs) do if p.sKind == "MOVE" then
      local okI, id = pcall(function() return p.obj:GetPlacementPartID() end)
      if okI and id then HD.tMoved[id] = { k = 0, t = api.time.GetTotalTimeUnscaled() } end
    end end end
    local sWhy = sUncovered or sUncoveredLake
    sUncovered, sUncoveredLake = nil, nil
    local bSee = nil
    if not sWhy and (tStats.nLost or 0) > nLost0 then sWhy, bSee = "a part of it could not be sent", false end
    if not sWhy and not tPost[pt] and tStats.nSent == nSent0 and not fnAfterCommit and not (rec and rec.bGroup and #rec.tObjs == 0) and not (MPZ.nQuietCommit and MPZ.nTicks - MPZ.nQuietCommit < 600) then
      sWhy = rec and "nothing known in it" or "unknown kind"
    end
    if sWhy then uncovered(sWhy, nil, bSee) end
  end
  local fn = fnAfterCommit
  fnAfterCommit = nil
  local sl = not bRemote and tAlias[pt]
  if wtLater then tAlias[pt] = nil return wtLater end
  if sl then
    tAlias[pt] = nil
    if sl.ptReal and not sl.bRedo then pt = sl.ptReal sl.ptReal = nil if tLoc == sl then tLoc = nil end
    else
      sl.bCommit = true
      if not fn and tLoc == sl and tLake[sl.cl] then
        if tLake[sl.cl]:sub(1, 9) == "LAKE|add|" then sl.sLake, sl.bLakeAgain, sl.nLake = tLake[sl.cl], true, nil end
        return HD.commitWait(sl)
      end
      if not fn then return sl.wtDone end
      pt = nil
    end
  end
  if not fn then return prevCommit(pt, ...) end
  local wt
  if pt ~= nil then wt = prevCommit(pt, ...) elseif tOwner[sl.ptTool] and (tOwner[sl.ptTool].tBlueprint or tOwner[sl.ptTool].bcl) and tLoc == sl then wt = HD.commitWait(sl) else wt = sl.wtDone end   -- (a blueprint and a fence are told once they are made)
  HD.nLater = (HD.nLater or 0) + 1   -- (told in a moment)
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    while not api.undo.IsOperationComplete(wt) do if api.task.YieldFrame() or bStop then return end end
    if api.task.YieldFrame() or bStop then return end   -- the session stopped: this zoo is being replaced
    HD.nLater = HD.nLater - 1
    local ok, err = pcall(fn) if not ok then L("deferred send error " .. tostring(err)) end
  end)
  return wt
end)
local ws = api.world.GetWorldAPIs().worldserialisation
local prevLoadBp = ws.LoadBlueprintFromFile
rawset(ws, "LoadBlueprintFromFile", function(self, sPath, ...)
  if not bRemote then sLastBlueprint = sPath end
  return prevLoadBp(self, sPath, ...)
end)
-- A brush stroke is many small edits and one step for undo: the game marks the step when the button is released, and the other
-- games mark theirs then (they marked one after each small edit: an undo here took the whole stroke away, there a slice of it).
HD.fnMark0 = undo.Checkpoint
local prevCheckpoint = function(...) return HD.mark(HD.fnMark0, ...) end
HD.fnMark = prevCheckpoint
rawset(undo, "Checkpoint", function(...)
  if not bRemote and bTerOpen then bTerOpen = false out("CKPT") end
  if not bRemote and tLoc and tLoc.bCommit then tLoc.bMarked = true end   -- (the step of what is only placed once another player's action is over)
  if not bRemote then HD.nCkpt = HD.nCkpt + 1 if HD.tHeld then HD.held() end end
  HD.nCkptAll = (HD.nCkptAll or 0) + 1
  nTerOpen = 0   -- (any step marked here, by this player or for another, closes what was open)
  -- (what the game keeps with the step says whether a ride was changed in it: see HD.undoRide)
  local tData = ...
  if type(tData) == "table" then pcall(rawset, tData, "nMpzRide", HD.nRideDone ~= HD.nRideStep and 1 or 0) end
  HD.nRideStep = HD.nRideDone
  return prevCheckpoint(...)
end)
-- (While the zoo is written for a player who comes back, a step taken back may be in the file or not: nobody could tell that player. Such a
-- press does nothing for that second, as a placement waits for it.)
HD.tMyMove = {}
HD.afterUndo = function(s)   -- this player (the host) takes a step back
  HD.tMyMove = {}
  if HD.fixedAgain then HD.fixedAgain() end
  if s then HD.echoUndone(s) end
end
HD.saving = function() return not bRemote and MPZ.Link and MPZ.Link.Saving and MPZ.Link.Saving() end
-- Told to the others only when this game did it: with nothing left to undo (the game keeps 49 steps), Ctrl+Z does nothing here
-- and must do nothing there. Asked in the middle of an action of another player, it is done once everything that was received
-- is applied (HD.undoNow, from the task that receives): the message says "undo the last step", and with actions still waiting
-- here the last step is not the same one in the other games. Given up after 5 s: the tool of the player waits for it.
HD.tUndoAsk, HD.tOwn = {}, {}
HD.undoNow = function()
  local x = HD.tUndoAsk[1]
  if not x or bSusp or not x.bGone and api.undo.IsBusy() then return end
  table.remove(HD.tUndoAsk, 1)
  if x.bGone then return end
  -- (nobody asked whether it was done for a while: the tool was left. Not a minute later, on whatever is the last step then.)
  if MPZ.nTicks - x.nAsk >= 300 or MPZ.bFrozen then x.bGone = true L("undo asked during a peer action: given up, too late") return end
  -- (another tool was opened since: not under its preview)
  if tUndoPrev.IsPreviewingChangeList() then x.bGone = true L("undo asked during a peer action: given up, a tool is previewing") return end
  x.go()
end
local function undoRedo(sWhat, prev)
  local function go(...)
    if HD.saving() or HD.nBpLate and MPZ.nTicks - HD.nBpLate < 300 then return nil end   -- (nBpLate: a building just placed, not told yet)
    local bRedo = sWhat == "REDO"
    if bRedo and #HD.tAlone > 0 then   -- (taken back by itself: done again by the task that receives)
      if #HD.tOwn < 5 then HD.tOwn[#HD.tOwn + 1] = 1 MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = 0, s = "UNDOOWN|REDO" } end
      return nil
    end
    if not HD.can(bRedo and "CanRedo" or "CanUndo") then return prev(...) end
    if not bRedo and bTerOpen then bTerOpen = false out("CKPT") end
    if bRedo or not (HD.tAcc and HD.tAcc.who == 0) then
      if HD.tAcc and not HD.cut() then return nil end   -- (what another player is painting, not marked yet)
      local e, bOk = HD.top(bRedo)
      local tU = HD.tHistU
      local bTwo = e and (e.bGhost or bRedo and tU[#tU - 1] and HD.loose(tU[#tU - 1]))
      if e and e.who ~= 0 or not bOk or e and e.nStroke or bTwo then   -- (not the last one here, or a stroke in several pieces: done by the task that receives)
        if e and e.who == 0 and HD.count(0, nil, bRedo) == 1 then
        else
          if #HD.tOwn < 5 then HD.tOwn[#HD.tOwn + 1] = 1 MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = 0, s = "UNDOOWN|" .. sWhat } end
          return nil
        end
      end
    end
    local wt = prev(...)
    if wt ~= nil then
      HD.nRide = (HD.nRide or 0) + 1
      -- (the message names the step: taken back by the others only if this player made it there too)
      local s, e = HD.stepBack(bRedo)
      if not (e and HD.loose(e)) then out(sWhat .. "|" .. s) end
      HD.afterUndo(not bRedo and s or nil)
    end
    return wt
  end
  return function(...)
    if bRemote then return prev(...) end
    -- (bBusy: an action of another player is under way, even while it waits for an object before it takes the undo system)
    if not (bSusp or MPZ.Coop.bBusy or HD.tBat or HD.tWaitAt or HD.bDrain) then return go(...) end
    local x = { nAsk = MPZ.nTicks }
    x.go = function() x.bGone = true x.wt = go() end
    HD.tUndoAsk[#HD.tUndoAsk + 1] = x
    return { fnDone = function()
      if bStop then return true end
      if not x.bGone then
        if MPZ.nTicks - x.nAsk < 300 then return false end
        x.bGone = true
        L("undo asked during a peer action: given up, too much is still waiting")
      end
      return x.wt == nil or tUndoPrev.IsOperationComplete(x.wt)
    end }
  end
end
rawset(undo, "Undo", undoRedo("UNDO", prevUndo))
rawset(undo, "Redo", undoRedo("REDO", prevRedo))
-- (the button of the game: there is something to do again as well when it was taken back by itself, see HD.goTo)
HD.fnCanRedo = undo.CanRedo
if type(HD.fnCanRedo) == "function" then rawset(undo, "CanRedo", function(...) return HD.fnCanRedo(...) or not bRemote and #HD.tAlone > 0 end) end

---------------------------------------------------------------- incoming: apply peer actions
local function setXform(obj, a, i, tCtx)
  local n = function(k) return tonumber(a[i + k]) end
  local vPos = Vector3:new(n(0), n(1), n(2))
  local q = Quaternion.FromFU(Vector3:new(n(3), n(4), n(5)), Vector3:new(n(6), n(7), n(8)))
  if HD.bSurface then   -- (see HD.onGround)
    obj:SetTransformForSurfacePlacement(vPos, Vector3:new(n(6), n(7), n(8)), q, true, tCtx or {})
    local v = obj:GetPosition()
    if math.abs(v:GetX() - n(0)) + math.abs(v:GetY() - n(1)) + math.abs(v:GetZ() - n(2)) > 0.5 then error("put on the ground, it stands elsewhere", 0) end
  else obj:SetTransform(TransformQ.FromOrPos(q, vPos), tCtx or {}) end
  local s = n(9)
  -- (size 1 too: a part made larger and then set back, or its undo, stayed large in the other games, seen 27/12/2026)
  if s then
    local okS, nIs = pcall(function() return obj:GetScale() end)
    if not okS or type(nIs) ~= "number" then nIs = 1 end
    if math.abs(nIs - s) > 1e-4 then pcall(function() obj:SetScale(s, {}) end) end
  end
  -- (once more, should the game refuse it: see commit)
  local bSurface, vUp = HD.bSurface, Vector3:new(n(6), n(7), n(8))
  HD.tDown = HD.tDown or {}
  HD.tDown[#HD.tDown + 1] = function()
    if bSurface then obj:SetTransformForSurfacePlacement(vPos, vUp, q, true, tCtx or {}) else obj:SetTransform(TransformQ.FromOrPos(q, vPos), tCtx or {}) end
  end
  return vPos
end
-- what the game's own tool does after its commit (SingleFeatureUndoablePlacementModeBase._CommitPreview)
local function postOps(clh)
  local ok, t = pcall(function() return clh:CreateAdditionalPostOpChangelists() end)
  if not ok or type(t) ~= "table" then return end
  for _, cl in pairs(t) do
    local wt, pt = prevPreview(cl)
    local n = 0
    while (wt == nil or pt == nil) and n < 300 do coroutine.yield() n = n + 1 wt, pt = prevPreview(cl) end
    if pt ~= nil then
      wait(function() return api.undo.IsOperationComplete(wt) end)
      local b, k = api.undo.CanCommitPreview(pt), 0
      while b == nil and k < 300 do coroutine.yield() k = k + 1 b = api.undo.CanCommitPreview(pt) end
      if b then wt = prevCommit(pt) else wt = api.undo.CancelPreview(pt) end
      wait(function() return api.undo.IsOperationComplete(wt) end)
      L("what the game adds after a placement -> " .. tostring(b))
    else L("what the game adds after a placement: no preview") end
  end
end
-- the reasons the game gives, as it names them
HD.whyNot = function(pt)
  local r = {}
  pcall(function()
    local tName = {}
    for _, o in ipairs({ api.undo, (getmetatable(api.undo) or {}).__index }) do
      if type(o) == "table" then for k, v in pairs(o) do if type(v) == "number" and type(k) == "string" then tName[v] = k end end end
    end
    local function add(x, n)
      if type(x) == "table" and n < 3 then for k, v in pairs(x) do if type(k) == "string" then r[#r + 1] = k .. "=" end add(v, n + 1) end
      else r[#r + 1] = tostring(x) .. (tName[x] and "(" .. tName[x] .. ")" or "") end
    end
    local tAll, tTrue = api.undo.GetCommitFailReasons(pt), {}
    if type(tAll) == "table" then for k, v in pairs(tAll) do if v ~= false then tTrue[k] = v end end tAll = tTrue end   -- (all the false ones too made it too long to read)
    add(tAll, 0)
  end)
  return #r > 0 and table.concat(r, " "):sub(1, 300) or "no reason given"
end
-- Some parts only go on the ground (the entrance of a burrow): the game has a tool of their own for them, which sets them down with another
-- call (SubModeOnTerrainPlacement). Put where they stand like any other part, the host's game refused them four times out of four, and the
-- player who had placed them loaded the zoo again (a log of 26/12/2026). What is refused is tried once more as that tool does it.
HD.onGround = function(f)
  return function(a)
    HD.bSurface = false   -- (left by an action that was given up)
    local r = f(a)
    if not tostring(r):find("^REFUSED|") or tostring(r):find("missing", 1, true) or tostring(r):find("unknown", 1, true) or tostring(r):find("nothing", 1, true) then return r end
    HD.bSurface = true
    local ok, r2 = pcall(f, a)
    HD.bSurface = false
    L("set down as the tool for the ground does it -> " .. tostring(r2):sub(1, 80))
    if ok and tostring(r2):find("^OK|") then return r2 end
    return r
  end
end
-- (the colours of new parts: set before the preview is shown they are lost, see partset.lua)
HD.paint = function(clh, obj, sSets, sName)
  if not HD.tPaint or HD.tPaint.clh ~= clh then HD.tPaint = { clh = clh } end
  HD.tPaint[#HD.tPaint + 1] = { obj, sSets, sName }
end
HD.paintNow = function(clh)
  local t = HD.tPaint
  HD.tPaint = nil
  if not t or t.clh ~= clh then return end   -- (of an action that failed before it was shown)
  for _, x in ipairs(t) do
    local ok, err = pcall(function() if MPZ.PartSet and MPZ.PartSet.Colours then MPZ.PartSet.Colours(x[1], x[2], x[3]) end end)
    if not ok then L("colours of a new part: " .. tostring(err)) end
  end
end
local function commit(clh, vPos, fnShown, bSame)   -- (bSame: no step for undo, the next change ends it) (fnShown: what is still to be done once the preview is shown; false = give up)
  local tDown = HD.tDown
  HD.tDown = nil
  if vPos then clh:SetCashPos(vPos) end
  acquire()
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = prevPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  -- (as every tool of the game before it asks: SubModeBase.WaitForPlacementPartEntities)
  pcall(function() local P, n = api.world.GetWorldAPIs().scenery_puppets, 0 while P:HasPartsRequiringUpdate() and n < 300 do coroutine.yield() n = n + 1 end end)
  HD.paintNow(clh)
  local bGo = true
  if fnShown then local okS, r = pcall(fnShown) if not okS then L("while the preview is shown: " .. tostring(r)) end bGo = okS and r end
  local b, nWait = api.undo.CanCommitPreview(pt), 0
  while b == nil and nWait < 300 do coroutine.yield() nWait = nWait + 1 b = api.undo.CanCommitPreview(pt) end
  -- The entrance of a burrow digs a hole in the ground of the preview, and was judged by the ground as it was before: "obstructed", every time. The
  -- game's own tool sets the object down again in every frame. Done here only for what is refused; it takes one or two frames.
  if b == false and tDown then
    local n = 0
    while b ~= true and n < 20 do
      for _, f in ipairs(tDown) do pcall(f) end
      coroutine.yield()
      n = n + 1
      b = api.undo.CanCommitPreview(pt)
    end
    if b then L("allowed once it was set down again, after " .. n .. " frame(s)") end
  end
  if not b or not bGo then
    if bGo then L("the game does not allow it: " .. HD.whyNot(pt)) end
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return false
  end
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  postOps(clh)
  if not bSame then api.undo.Checkpoint({}) end
  return true
end
-- unrecorded hierarchy. The grid the game draws over a terrain edit being previewed is turned off, as every tool of the game
-- does when it makes its hierarchy (SingleFeatureUndoablePlacementModeBase.PreviewAddNew, BaseEditMode...): left on, a white
-- grid stayed over the ground of a blueprint placed by another player (seen by hand, 24/12/2026).
local function newHier()
  HD.tDown = nil
  local h = prevCreate(ed)
  pcall(function() gt:SetTerrainEditOpGridRenderingEnabled(h:GetTerrainEditOperation(), false) end)
  return h
end
local H = {}
-- the ground under a part: asked as the sender's tool asked it (last field "T<n>", Scenery/SubModePlacement)
local function partGround(obj, a)
  local n = tonumber((tostring(a[#a]):match("^T(%d+)")))
  -- (only what the scenery tool ever asks: flatten or nothing)
  if n and (n == ed.TerrainActionType_None or n == ed.TerrainActionType_PathJoinPartFlatten) then pcall(prevSetTerAct, ed, obj, n, true) end
end
local nFrom = 1   -- the slot of the peer whose action is being applied (handlers learn its ids)
-- the modules send through this: an action on something that may have been built just before waits behind it for a peer that is not ready
HD.tNow = { ANIM = true, APOS = true, SIM = true, SKY = true, RATING = true, FENCES = true, HEALTH = true, NARR = true, LOANS = true, PINS = true, NAMES = true, DRIFT = true, SPEED = true, TOUR = true, GUESTS = true, GUESTQ = true, GUESTA = true }
local tAct = { PIPE = true, PIPEQ = true, SET = true, ZONE = true, STAFF = true, ANIMAL = true, MARKET = true, OPTIONS = true, DIFFICULTY = true }
local NP = setmetatable({ send = function(s)
  if tAct[s:match("^[^|]*")] then
    local bAll = true
    for _, k in ipairs(peers()) do if not tMapped[k] or tQueue[k] then bAll = false end end
    if not bAll then out(s) return #s end
  end
  -- One player loads the zoo while the others play: what is only worth something now (places of the animals, clock, comparisons) is not sent
  -- to it. Its game reads little or nothing during a load: that filled the connection, and the library stops the host's game to wait for it.
  if MPZ.Link and MPZ.Link.sRole == "host" and MPZ.Link.bPartial and MPZ.Link.tTargets then
    local c = s:match("^[^|]*")
    for _, k in ipairs(MPZ.Link.Guests()) do if not (HD.tNow[c] and MPZ.Link.Loading(k)) then N.send_to(k, s) end end
    return #s
  end
  return N.send(s)
end }, { __index = N })
MPZ.Coop = { H = H, N = NP, From = function() return nFrom end, tPeerId = tPeerId, tPeerIdOf = tPeerIdOf, IdsOf = idsOf, TheirId = theirId, Mapped = tMapped, Commit = commit, Out = out, Pid = pid, HD = HD, tStats = tStats, nBase = nBase, Uncovered = HD.uncovered }
MPZ.tTasks = MPZ.tTasks or {}
-- a name the game's list of parts does not have must never reach the game: it crashed it (22/12/2026)
local tPartName = {}
local function partName(s)
  if type(s) ~= "string" or s == "" then return false end
  if tPartName[s] == nil then
    local ok, n = pcall(function()
      local D = api.database
      local ps = D.GetPreparedStatementInstance("ModularScenery", "GetPartDataPrefab")
      D.BindParameter(ps, 1, s) D.BindComplete(ps) D.Step(ps)
      local t = D.GetAllResults(ps, false, 0)
      D.Reset(ps)
      return type(t) == "table" and #t or 0
    end)
    tPartName[s] = not ok or n > 0   -- (no such list in a later version of the game: as before)
    if not tPartName[s] then L("unknown part refused: " .. s) end
  end
  return tPartName[s]
end
-- PLACE|peerId|name|px|py|pz|fx|fy|fz|ux|uy|uz|scale
-- a group of this game, taken into a change (SceneryEditHelper, Yielding_EditExistingPart_Group and Yielding_CreateNewPart_Group)
HD.groupEdit = function(clh, g)
  if g and clh:IsEditingPlacementPart(g) then return clh:GetOngoingPartEdit_Group(g) end
  if g then   -- (a tool of this player may be holding a part of that very group: put aside before the group is read)
    acquire()
    wait(function() return not api.undo.IsBusy() and not api.undo.IsPreviewingChangeList() end)
  end
  local tok = api.entity.CreateRequestCompletionToken()
  local c = g and clh:EditExistingPart(g, nil, tok) or not g and clh:CreateNewPart("PartDataBuildingGroup", tok)
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local o = clh:StartEditingPart_Group(c)
  if not g then o:SetNameFromType(HD.SG.GroupType_Scenery) end
  return o
end
-- the group of a part. Only one the game has for good: one that is still a preview is not to be edited (SceneryEditHelper asks the same)
HD.groupOf = function(id)
  local g = id and PL:GetPartResourceName(id) and HD.SG:TryGetBuildingGroupForPart(id) or nil
  return g and PL:HasCommittedData(g) and g or nil
end
-- ... of a part that was placed or moved, as its sender said. tG: the groups of this message, by the name the sender gave them.
HD.groupIn = function(clh, obj, a, tG)
  local sG, sNew, sIds = tostring(a[#a]):match("^T%d*G(%d+)(N?):?([%d,]*)$")
  if not sG then return end
  local mine, g = HD.groupOf(obj:GetPlacementPartID()), tG[sG]
  if not g then
    g = {} tG[sG] = g
    if sNew == "" then
      for m in sIds:gmatch("%d+") do g.id = HD.groupOf(math.tointeger(tonumber(m))) if g.id then break end end
      g.id = g.id or mine   -- (moved alone, or no part named that this game has: it stays where it is)
    end
  end
  if g.id and g.id == mine then return end
  if not g.o then g.o = HD.groupEdit(clh, g.id) end
  if mine then HD.groupEdit(clh, mine) end   -- (the game's tools take the old group into the change as well: _EnsureEditingCurrentParents)
  g.o:AddMember(obj)
end
-- parts about to be destroyed leave their groups; a group nobody is in any more goes with them
HD.groupOut = function(clh, tId, tObj)
  for i, id in ipairs(tId) do
    local g = tObj[i] and HD.groupOf(id)
    if g then HD.groupEdit(clh, g):RemoveMember(tObj[i]) end
  end
end
HD.groupsEnd = function(clh)
  local t = clh:GetAllEditedGroupsThatShouldBeDestroyed()
  if type(t) ~= "table" or next(t) == nil then return end
  local tok, tC = api.entity.CreateRequestCompletionToken(), {}
  for _, g in ipairs(t) do for _, m in ipairs(HD.SG:GetGroupMembers(g) or {}) do if not clh:IsEditingPlacementPart(m) then tC[#tC + 1] = clh:EditExistingPart(m, nil, tok) end end end
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  for _, c in ipairs(tC) do clh:StartEditingPart_Scenery(c) end
  for _, o in pairs(clh:GetOngoingPartEdits_Group(t) or {}) do o:Destroy() end
end
H.PLACE = function(a)
  if not partName(a[3]) then return "REFUSED|PLACE|" .. tostring(a[2]) .. "|unknown part" end
  local clh, tok = newHier(), api.entity.CreateRequestCompletionToken()
  local c = clh:CreateNewPart(a[3], tok)
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local obj = clh:StartEditingPart_Scenery(c)
  partGround(obj, a)
  local vPos = setXform(obj, a, 4)
  if a[15] and MPZ.PartSet then MPZ.PartSet.Apply(obj, a[14], a[15]) end
  HD.paint(clh, obj, a[15], a[3])
  local id = obj:GetPlacementPartID()
  HD.groupIn(clh, obj, a, {})
  local bOk = commit(clh, vPos)
  if bOk then HD.theirs(nFrom, id, tonumber(a[2])) end
  return (bOk and "OK" or "REFUSED") .. "|PLACE|" .. a[2] .. "|" .. tostring(id)
end
-- the ground under a ride: what the tool of the sender asked (only what those tools ever ask: flatten, or nothing)
HD.rideGround = function(comp, s)
  local n = math.tointeger(tonumber(s))
  if n and (n == ed.TerrainActionType_None or n == ed.TerrainActionType_PathJoinPartFlatten) then pcall(prevSetTerAct, ed, comp, n, true) end
end
-- The rides of a selection ("RIDE<29>ride<29>movement<29>terrain action" among its items): looked at before anything is built. nil: refused.
HD.ridesOf = function(s)
  local t = {}
  for sItem in (tostring(s or "") .. "\30"):gmatch("(.-)\30") do
    local sKey, sMove, sAct = sItem:match("^RIDE\29([^\29]*)\29([^\29]*)\29([^\29]*)$")
    if sKey then
      if #t > 0 or not MPZ.TrackMsg then return nil end   -- (the sender describes one ride at a time)
      if not HD.leaveTrack(sKey) then return nil end
      -- (what this player holds is put aside first: a ride in hand is not found where it stands, and must not change until the end)
      acquire()
      wait(function() return not api.undo.IsBusy() and not api.undo.IsPreviewingChangeList() end)
      HD.rideDone(sKey)
      local r = MPZ.TrackMsg.Take(sKey, sMove, { rigid = HD.rigid }, sAct)
      if not r then return nil end
      t[1] = r
    end
  end
  return t
end
-- ... given to the change. True when there is one: the change is shown for a few frames before it is made (trackmsg.lua, Shown)
HD.ridesIn = function(clh, t)
  if #t == 0 then return false end
  local x = { move = api.track.MoveTrack, applyMove = HD.applyMove, ground = HD.rideGround }
  MPZ.TrackMsg.Put(clh, t[1], x)
  return true
end
-- PARTS|item<30>item...   several PLACE and MOVE at once (their "|" written <29>), one change
H.PARTS = function(a)
  local tR = HD.ridesOf(a[2])
  if not tR then return "REFUSED|PARTS|a ride this game does not have" end
  local clh, tok, t, tMap, nSkip = newHier(), api.entity.CreateRequestCompletionToken(), {}, {}, 0
  for sItem in ((a[2] or "") .. "\30"):gmatch("(.-)\30") do
    local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    if b[1] == "PLACE" and #b >= 13 and partName(b[3]) then t[#t + 1] = { a = b, n = 4, c = clh:CreateNewPart(b[3], tok) }
    elseif b[1] == "MOVE" and #b >= 12 and PL:GetPartResourceName(tonumber(b[2]) or 0) and not HD.stale(nFrom, tonumber(b[2])) then HD.tMyMove[tonumber(b[2])] = nil t[#t + 1] = { a = b, n = 3, c = clh:EditExistingPart(tonumber(b[2]), 0, tok) }
    elseif b[1] == "RIDE" then   -- (below)
    else nSkip = nSkip + 1 end
  end
  if #t == 0 then return "REFUSED|PARTS|nothing" end
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local vPos
  local tG = {}
  for _, x in ipairs(t) do
    local obj = clh:StartEditingPart_Scenery(x.c)
    partGround(obj, x.a)
    vPos = setXform(obj, x.a, x.n)
    if x.a[x.n + 11] and MPZ.PartSet then MPZ.PartSet.Apply(obj, x.a[x.n + 10], x.a[x.n + 11]) end
    if x.a[1] == "PLACE" then HD.paint(clh, obj, x.a[x.n + 11], x.a[3]) end
    if x.a[1] == "PLACE" then tMap[#tMap + 1] = { tonumber(x.a[2]), obj:GetPlacementPartID() } end
    HD.groupIn(clh, obj, x.a, tG)
  end
  if next(tG) ~= nil then HD.groupsEnd(clh) end
  local bRide = HD.ridesIn(clh, tR)
  local bOk, r = commit(clh, vPos, bRide and MPZ.TrackMsg.Shown or nil), {}
  for i, m in ipairs(tMap) do if bOk and m[1] and not HD.bGoing then HD.theirs(nFrom, m[2], m[1]) end r[i] = tostring(m[1]) .. ":" .. tostring(m[2]) end
  if nSkip > 0 then L("PARTS: " .. nSkip .. " unknown here") end
  if not bOk and bRide then return "REFUSED|PARTS|a ride of the selection|" .. table.concat(r, ",") end
  return (bOk and "OK" or "REFUSED") .. "|PARTS|" .. table.concat(r, ",")
end
-- MOVE|localId|px|...|scale
-- a part that does not exist here must never reach the game: DestroyExistingPart on a missing id crashed it (20/12/2026)
local placementAPI = api.world.GetWorldAPIs().placement
local function exists(id) return id ~= nil and placementAPI:GetPartResourceName(id) ~= nil end
MPZ.Coop.Exists = exists
HD.tLastMove = {}   -- part -> the last move another player told
H.MOVE = function(a)
  if not exists(tonumber(a[2])) or HD.stale(nFrom, tonumber(a[2])) then return "REFUSED|MOVE|" .. a[2] .. "|missing" end
  -- The host's last word about a part two players moved is this player's own move, and nothing touched the part since: done again, it was a
  -- second step here for one in the other games, and the next undo left the part in another place.
  -- (moved since with a selection of another player's: forgotten in H.PARTS. It was answered SAME, and the part stayed at the other player's place.)
  local sMine = HD.tMyMove[tonumber(a[2])]
  HD.tMyMove[tonumber(a[2])] = nil
  if sMine and sMine == table.concat(a, "|", 3, math.min(12, #a)) then return "OK|MOVE|" .. a[2] .. "|SAME" end
  -- (told twice, when its player let go of the piece during another action: a second step here for one there, and an undo changed nothing here)
  local sAll, tL = table.concat(a, "|", 3), HD.tLastMove[tonumber(a[2])]
  if tL and tL.s == sAll and tL.who == HD.who() then
    local ok, d = pcall(function()
      local p = TRF:CalculateWorldPosition(api.world.GetWorldAPIs().scenery_puppets:PlacementIDToEntityID(tonumber(a[2])))
      return math.max(math.abs(p:GetX() - tonumber(a[3])), math.abs(p:GetY() - tonumber(a[4])), math.abs(p:GetZ() - tonumber(a[5])))
    end)
    if ok and d < 0.01 then return "OK|MOVE|" .. a[2] .. "|SAME" end
  end
  local clh, tok = newHier(), api.entity.CreateRequestCompletionToken()
  local c = clh:EditExistingPart(tonumber(a[2]), 0, tok)
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  if not exists(tonumber(a[2])) then return "REFUSED|MOVE|" .. a[2] .. "|missing" end   -- (undone by this player while the game got ready)
  local obj = clh:StartEditingPart_Scenery(c)
  partGround(obj, a)
  local vPos = setXform(obj, a, 3)
  if a[14] and MPZ.PartSet then MPZ.PartSet.Apply(obj, a[13], a[14]) end
  local tG = {}
  HD.groupIn(clh, obj, a, tG)
  if next(tG) ~= nil then HD.groupsEnd(clh) end
  if not commit(clh, vPos) then return "REFUSED|MOVE|" .. a[2] end
  HD.tLastMove[tonumber(a[2])] = { s = sAll, who = HD.who() }
  return "OK|MOVE|" .. a[2]
end
for _, c in ipairs({ "PLACE", "PARTS", "MOVE" }) do H[c] = HD.onGround(H[c]) end
-- DELETE|id,id,...
H.DELETE = function(a)
  local t, ids, tKept, sGone = {}, {}, {}, nil
  HD.goneThere(nFrom, a[2])
  for s in a[2]:gmatch("[^,]+") do
    local sId, sName = s:match("^([^~]+)~?(.*)$")
    local id = tonumber(sId)
    -- two players who delete at once: what the other one took first is skipped, the rest still goes. One missing part used to refuse all
    -- of them, which then stood in this zoo only.
    if exists(id) and not HD.stale(nFrom, id) then
    if sName ~= "" and placementAPI:GetPartResourceName(id) ~= sName then return "REFUSED|DELETE|" .. sId .. "|is " .. tostring(placementAPI:GetPartResourceName(id)) .. " here, not " .. sName end
    ids[#ids + 1] = id tKept[#tKept + 1] = s
    else sGone = sId end
  end
  -- (that player deleted it too, before or after: its steps for undo are no longer in the order of the others)
  if sGone and MPZ.Link and MPZ.Link.sRole == "host" then HD.echo(nFrom) if #ids > 0 then HD.tEcho[nFrom].n = HD.tEcho[nFrom].n + 1 end end
  if #ids == 0 then return "REFUSED|DELETE|" .. tostring(sGone) .. "|missing " .. tostring(sGone) end
  if sGone then a[2] = table.concat(tKept, ",") end   -- (what the host tells the other guests)
  local clh = newHier()
  local comp = clh:CreateCompositeObject({})
  for _, id in ipairs(ids) do t[#t + 1] = clh:DestroyExistingPart(id) end
  local e = clh:StartEditingParts_Scenery(t)
  clh:AddPartsToCompositeObject(comp, e)
  local obb = comp:GetOBB()
  local vPos = obb and obb:Pos() or nil
  local okG, sG = pcall(HD.groupOut, clh, ids, e)
  if not okG then L("groups of what is demolished: " .. tostring(sG)) end
  if okG then HD.groupsEnd(clh) end   -- (the groups before the parts, as the game does)
  comp:Destroy()
  return (commit(clh, vPos) and "OK" or "REFUSED") .. "|DELETE|" .. a[2]
end
-- BLUEPRINT|file|px|...|scale  (game-provided blueprint files only)
-- Which way a building faces can't be read from the frame of its blueprint: the game chooses one of several directions for it, and not the same one
-- each time. What is sure is how it moved from where the file has it, which is the same in every game (D: { R, t }, x -> R x + t).
HD.bpOnce = function(a, D)
  local bLoad, nLoad = prevLoadBp(ws, a[2]), 0
  while not bLoad and D and D.bAgain and nLoad < 300 do   -- (the one just taken back is still in memory)
    if nLoad == 10 then collectgarbage() end
    coroutine.yield() nLoad = nLoad + 1 bLoad = prevLoadBp(ws, a[2])
  end
  if not bLoad then return "REFUSED|BLUEPRINT|load failed" end
  local tBefore = snapshot()
  local nLakes0 = lakeCount()
  local clh = newHier()
  clh:SetPerformTerrainModificationsModifyVolumes(false)
  -- as the game's tool sets its hierarchy up (SingleFeatureUndoablePlacementModeBase.PreviewAddNew): without it the ground, its
  -- paint and the water of a blueprint were not made in the other game (seen by hand, 23/12/2026; the zoo sent again hid it)
  local okC, errC = pcall(function() gt:SetTerrainEditOpCollisionFlags(clh:GetTerrainEditOperation(), true, false, false, true, true, gt.CheckLakesMode_WhenTerrainCollisionEnabled, false) end)
  if not okC then L("blueprint: terrain flags -> " .. tostring(errC)) end
  wait(function() return clh:IsLoadedBlueprintReadyForEditing() end)
  local comp = clh:CreateCompositeObject({})
  clh:AddBlueprintToCompositeObject(comp)
  -- as the game's own tool does: a blueprint that holds a habitat is turned around its gate, any other around itself. The
  -- same transform on the other frame left a habitat facing another way in the other game (seen by hand, 23/12/2026).
  local nAlign = comp.CompositeAlignmentType_ItemAligned
  if comp.CompositeAlignmentType_HabitatGate and comp.ContainsHabitatBoundary and comp:ContainsHabitatBoundary() then nAlign = comp.CompositeAlignmentType_HabitatGate end
  comp:DecayCompositeAlignmentType(nAlign)
  if api.gamevolatileconfig.GetDefaultToBoundingBoxAlignment() then comp:RequestCompositeAlignmentType(comp.CompositeAlignmentType_BoundingBox) end
  comp:SetCompositeOriginToOBBCentre()
  comp:AlignCompositeRotation()
  local tBase = HD.frame(comp)
  if D then a = HD.bpAt(a, D, tBase) end
  local puppets = api.world.GetWorldAPIs().scenery_puppets
  acquire()
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = prevPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  -- The object is put in its place once the preview is shown, as the game's tool does (its preview starts where the blueprint
  -- was saved, and the tool moves it at every frame). Moved before the preview, a blueprint that digs the ground or brings
  -- water was refused for its terrain edit (bTerrainEditFailed: tried on 23/12/2026, the same script either way).
  clh:BeginVolumeModificationsBlock()
  pcall(function() comp:StartTransformChanges() end)
  local vPos = setXform(comp, a, 3, { bSnappingToTerrain = true })
  HD.tDown = nil   -- (nothing may keep a loaded blueprint: no other could be loaded)
  local okF, R, t = pcall(function() return HD.between(tBase, HD.frame(comp)) end)
  clh:SetCashPos(vPos)
  pcall(function() comp:EndTransformChanges() end)
  clh:EndVolumeModificationsBlock()
  -- (half a second before the terrain edit is asked: a test game stopped twice when it was asked in the frame of the move)
  for _ = 1, 30 do coroutine.yield() end
  local bApprox
  for i = 1, 300 do
    wait(function() return not puppets:HasPartsRequiringUpdate() end)
    bApprox = api.undo.CanCommitPreviewApprox(pt)
    if bApprox ~= nil then clh:SetCanCommitResultModifyVolumes(bApprox) end
    if bApprox then break end
    coroutine.yield()
  end
  clh:BeginVolumeModificationsBlock()
  clh:SetPerformTerrainModificationsModifyVolumes(true)
  local okT, errT = pcall(function() ed:SetTerrainActionOnMoveObject(comp, a[13] ~= "0" and ed.TerrainActionType_PathJoinPartFlatten or ed.TerrainActionType_None, true) end)
  L("blueprint: terrain action (" .. tostring(a[13]) .. ") -> " .. tostring(okT) .. " " .. tostring(errT or ""))
  clh:EndVolumeModificationsBlock()
  local b, n = api.undo.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return "REFUSED|BLUEPRINT|approx=" .. tostring(bApprox) .. " can=" .. tostring(b)
  end
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  postOps(clh)
  api.undo.Checkpoint({ sMode = "editors.blueprint.blueprintplacementmode" })
  local r = {} for id, sName in pairs(snapshot()) do if not tBefore[id] then r[id] = sName end end
  for _ = 1, 30 do coroutine.yield() end   -- (the ground is read once it is rebuilt)
  return nil, HD.atPlaces(r), lakeCount() - nLakes0, okF and R and { R = R, t = t } or nil
end
-- some parts of a blueprint just placed, those there are fewest of: name~x~y~z,...
HD.bpRefs = function(tNew)
  local g, l, r = {}, {}, {}
  for _, p in pairs(tNew) do if p.x and not p.s:find("[|,~%c]") then local t = g[p.s] if not t then t = { s = p.s } g[p.s] = t l[#l + 1] = t end t[#t + 1] = p end end
  table.sort(l, function(a, b) if #a ~= #b then return #a < #b end return a.s < b.s end)
  for _, t in ipairs(l) do
    if #r > 0 and #r + #t > 60 or #t > 200 then break end
    for _, p in ipairs(t) do r[#r + 1] = string.format("%s~%.2f~%.2f~%.2f", p.s, p.x, p.y, p.z) end
  end
  return table.concat(r, ",")
end
-- how far round a building stands here, compared with the places the player who built it told: 0, an angle, or nil (cannot be told)
HD.bpTurn = function(sRefs, tMine, cx, cz)
  local tR, tM, n = {}, {}, 0
  for x in tostring(sRefs or ""):gmatch("[^,]+") do
    local s, px, py, pz = x:match("^([^~]+)~([^~]+)~([^~]+)~([^~]+)$")
    px, py, pz = tonumber(px), tonumber(py), tonumber(pz)
    if px and py and pz and #tR < 200 then tR[#tR + 1] = { s = s, x = px - cx, y = py, z = pz - cz } end
  end
  for _, p in pairs(tMine) do if p.x then local t = tM[p.s] or {} tM[p.s] = t t[#t + 1] = { x = p.x - cx, y = p.y, z = p.z - cz } end end
  if #tR < 3 then return nil end
  local function fits(w)
    local c, d, k = math.cos(w), math.sin(w), 0
    for _, q in ipairs(tR) do
      local x, z = q.x * c - q.z * d, q.x * d + q.z * c
      for _, p in ipairs(tM[q.s] or {}) do if math.abs(p.x - x) < 0.5 and math.abs(p.z - z) < 0.5 and math.abs(p.y - q.y) < 3 then k = k + 1 break end end
    end
    return k / #tR
  end
  local n0 = fits(0)
  if n0 >= 0.8 then return 0, n0 end
  local best, nBest = nil, 0
  local function try(w) local k = fits(w) if k > nBest then best, nBest = w, k end end
  for i = 1, 3 do try(i * math.pi / 2) end
  if nBest < 0.8 then   -- (another angle: read from the part that stands farthest out)
    local f for _, q in ipairs(tR) do if tM[q.s] and (not f or q.x ^ 2 + q.z ^ 2 > f.x ^ 2 + f.z ^ 2) then f = q end end
    for i, p in ipairs(f and tM[f.s] or {}) do if i <= 60 then try(math.atan(p.z, p.x) - math.atan(f.z, f.x)) end end
  end
  if nBest >= 0.8 and nBest > n0 + 0.2 then return best, nBest end
  return nil, n0
end
-- the transform that gives a blueprint the movement D, whatever frame the game chose for it here
HD.bpAt = function(a, D, b)
  local R, t = D.R, D.t
  local function by(v) local r = {} for i = 1, 3 do r[i] = R[i][1] * v[1] + R[i][2] * v[2] + R[i][3] * v[3] end return r end
  local P, F, U = by(b.p), by(b.F), by(b.U)
  for i = 1, 3 do P[i] = P[i] + t[i] end
  local n = (P[1] - a[3]) ^ 2 + (P[2] - a[4]) ^ 2 + (P[3] - a[5]) ^ 2
  if not (n < 4) then L("blueprint: that movement would put it " .. math.floor(n ^ 0.5) .. " m away, not used") return a end
  local r = {} for i, x in ipairs(a) do r[i] = x end
  for i = 1, 3 do r[2 + i], r[5 + i], r[8 + i] = f9(P[i]), f9(F[i]), f9(U[i]) end
  return r
end
HD.bpMove = function(s)   -- a movement read from a message
  local b = {} for x in (tostring(s or "") .. ","):gmatch("([^,]*),") do b[#b + 1] = x end
  if #b ~= 10 or not HD.rigid(b, 1) then return nil end
  local n = {} for i = 1, 9 do n[i] = tonumber(b[i]) + 0.0 end
  local F, U = { n[4], n[5], n[6] }, { n[7], n[8], n[9] }
  local S = { U[2] * F[3] - U[3] * F[2], U[3] * F[1] - U[1] * F[3], U[1] * F[2] - U[2] * F[1] }
  return { R = { { S[1], U[1], F[1] }, { S[2], U[2], F[2] }, { S[3], U[3], F[3] } }, t = { n[1], n[2], n[3] } }
end
H.BLUEPRINT = function(a)
  local cx, cz = tonumber(a[3]) or 0, tonumber(a[5]) or 0
  local D = tonumber(a[12]) == 1 and HD.bpMove(a[15]) or nil
  for nTry = 1, 3 do
    local sNo, tNew, nLakes, D1 = HD.bpOnce(a, D)
    local bBack = false
    if sNo then
      if nTry == 1 then return sNo end
      -- (not possible the right way round: it is better there as it was than not at all)
      L("blueprint: not put the right way round: " .. sNo)
      if not HD.backBy(1, true) then return sNo end
      tNew, nLakes, D1, bBack = HD.tBpWas[1], HD.tBpWas[2], nil, true
    end
    local w, nFit = HD.bpTurn(a[14], tNew, cx, cz)
    if w ~= 0 or nTry > 1 then L(string.format("blueprint: stands %s compared with its player's game, %.0f%% of the parts looked at in their place (try %d)", w and math.floor(math.deg(w) + 0.5) .. " degrees round" or "in a way that can't be told", (nFit or 0) * 100, nTry)) end
    if not w or w == 0 or nTry == 3 or not D1 or bBack or HD.bNewZoo then
      HD.tBpWas = nil
      for id in pairs(tNew) do HD.made(id) end
      return "OK|BLUEPRINT|" .. HD.placesText(tNew) .. "|" .. nLakes .. ";" .. bpGround(cx, cz)
    end
    HD.tBpWas = { tNew, nLakes }
    if not HD.backBy(1, false) then HD.tBpWas = nil return "OK|BLUEPRINT|" .. HD.placesText(tNew) .. "|" .. nLakes .. ";" .. bpGround(cx, cz) end
    -- turned back by that angle around its middle
    local c, d = math.cos(-w), math.sin(-w)
    local R, t = {}, {}
    for j = 1, 3 do
      R[1] = R[1] or {} R[2] = R[2] or {} R[3] = R[3] or {}
      R[1][j], R[2][j], R[3][j] = c * D1.R[1][j] - d * D1.R[3][j], D1.R[2][j], d * D1.R[1][j] + c * D1.R[3][j]
    end
    local x, z = D1.t[1] - cx, D1.t[3] - cz
    t[1], t[2], t[3] = c * x - d * z + cx, D1.t[2], d * x + c * z + cz
    D = { R = R, t = t, bAgain = true }
  end
end
-- IDMAP|myId:senderId,...  the sender matched the parts of a blueprint it placed with the ones created here
-- IDS|ASK   IDS|LIST|names|id,name,x,y,z;...   IDS|MAP|host's id:guest's id,...  (0: none; the others are the same)   IDS|SAME (tests)
H.IDS = function(a)
  local k = nFrom
  if a[2] == "ASK" then
    if tStartParts == nil then return "REFUSED|IDS|gone" end
    N.send_to(k, "IDS|LIST|" .. listText(HD.tPartsFor[k] or tStartParts))
  elseif a[2] == "LIST" and MPZ.sCoopPeer and not tMapped[k] then
    local r, nLost = pairParts(a[3] or "", a[4] or "", tStartParts)
    local t, x, n = idsOf(k), {}, 0
    for id, mine in pairs(r) do
      if mine and t[mine] == nil then t[mine] = id end
      if mine ~= id then x[#x + 1] = id .. ":" .. (mine or 0) end
      n = n + 1
    end
    for _, p in ipairs(tStartParts) do if t[p.id] == nil then t[p.id] = false end end   -- only here
    tMapped[k] = "map"
    L("part numbers: " .. n .. " of the host's, " .. #x .. " differ, " .. nLost .. " without a pair here")
    N.send_to(k, "IDS|MAP|" .. table.concat(x, ","))
    flush(k)
  elseif (a[2] == "MAP" or a[2] == "SAME") and not MPZ.sCoopPeer then
    local t, tDiff, n = idsOf(k), {}, 0
    for id, theirs in (a[3] or ""):gmatch("(%d+):(%d+)") do tDiff[tonumber(id)] = tonumber(theirs) n = n + 1 end
    for _, p in ipairs(HD.tPartsFor[k] or tStartParts) do
      local d = tDiff[p.id]
      if t[p.id] == nil then if d == 0 then t[p.id] = false else t[p.id] = d or p.id end end
    end
    tMapped[k] = "map"
    L("part numbers of peer " .. k .. ": " .. n .. " differ")
    flush(k)
  end
  return "OK|IDS"
end
H.IDMAP = function(a)
  local n = 0
  local t = idsOf(nFrom)
  for mine, theirs in a[2]:gmatch("(%d+):(%d+)") do t[tonumber(mine)] = tonumber(theirs) n = n + 1 end
  return "OK|IDMAP|" .. n
end
local function pv(s)
  local x, y, z = s:match("([^,]+),([^,]+),([^,]+)")
  x, y, z = tonumber(x), tonumber(y), tonumber(z)
  if not (x and y and z and math.abs(x) < 1e5 and math.abs(y) < 1e5 and math.abs(z) < 1e5) then error("not a place: " .. s:sub(1, 60)) end
  return Vector3:new(x, y, z)
end
local function decList(s) local r, n = {}, 0 for part in (s .. "~"):gmatch("(.-)~") do n = n + 1 r[n] = dec(part) end return r, n end
HD.decList = decList
-- preview + commit for hierarchies that modify volumes (paths, blueprints): the Lua side must feed the approx result back
-- A player looks before the click: between a preview and the commit, and between two changes, the game's tools always leave the engine some
-- frames. Without them the engine's own jobs on the fences and the ground crashed now and then (seen in the real game, a panel of another player).
HD.rest = function(n) for _ = 1, n or MPZ.nRest or 15 do coroutine.yield() end end
-- (The path tool of the game moves the end of the path again while it is shown. Not to be done here: from a task, with a tunnel or a fill, the game
-- stopped in 8 tries of 18, see t_path2.lua.)
-- A refusal is not waited for longer than nVolNo frames: 300, twice, held up a host for ten seconds at each of 22 glass tunnels, 68 of 82 seconds once
-- (27/12/2026). What is allowed was allowed within twenty.
HD.nVolNo = 40
local function commitVol(clh, tCheckpoint, bShown)   -- (bShown: shown for twenty frames at least, a ride is in it)
  local puppets = api.world.GetWorldAPIs().scenery_puppets
  acquire()
  wait(function() return not api.undo.IsBusy() end)
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = prevPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  HD.rest()
  if HD.paintNow then HD.paintNow(clh) end
  local bApprox
  local nNo = 0
  for i = 1, 300 do
    wait(function() return not puppets:HasPartsRequiringUpdate() end)
    bApprox = api.undo.CanCommitPreviewApprox(pt)
    if bApprox ~= nil then clh:SetCanCommitResultModifyVolumes(bApprox) end
    if bApprox and (not bShown or i >= 20) then break end
    nNo = bApprox == false and nNo + 1 or 0
    if nNo >= HD.nVolNo then break end
    coroutine.yield()
  end
  -- (no block of volume changes around this, as the game's path tool: a block opened while a preview is shown crashed the game about once in
  -- 250 fences in the tests)
  clh:SetPerformTerrainModificationsModifyVolumes(true)
  local b, n = api.undo.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    L("the game does not allow it: " .. HD.whyNot(pt))
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return false, "approx=" .. tostring(bApprox) .. " can=" .. tostring(b)
  end
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  if tCheckpoint ~= false then api.undo.Checkpoint(tCheckpoint or {}) end   -- (false: the next message is part of the same step)
  return true
end
-- A hierarchy for a path, set up as the game's path tools set theirs (VolumeEditHelper.BeginPreview): the ground may be
-- edited under a path whatever stands there, and lakes are not looked at.
local function volHier()
  local clh = newHier()
  clh:BeginVolumeModificationsBlock()
  clh:SetPerformTerrainModificationsModifyVolumes(false)
  pcall(function() tGtPrev.SetTerrainEditOpCollisionFlags(gt, clh:GetTerrainEditOperation(), true, false, false, true, true, gt.CheckLakesMode_Off, false) end)
  return clh
end
-- what the sender's tool asked the ground to do under the path (flatten, fill, tunnel): asked here too
local function volTerrain(mo, s)
  local n = tonumber(s)
  if n == nil or mo == nil or type(prevSetTerAct) ~= "function" then return end
  local ok, err = pcall(prevSetTerAct, ed, mo, n)
  if not ok then L("path: terrain action " .. tostring(n) .. " -> " .. tostring(err)) end
end
-- PATH|start|end|flags|pathdata|options|controlpoints|border|terrain action
H.PATH = function(a)
  local vStart, vEnd = pv(a[2]), pv(a[3])
  if not vStart or not vEnd then return "REFUSED|PATH|not understood" end
  acquire() wait(function() return not api.undo.IsBusy() end)
  local tBack, sBad = HD.vcSet(a[10] or "", HD.tVCPath)
  if sBad then L("path: a setting of the tool is not the sender's, " .. sBad) end
  HD.fnBack = function() HD.fnBack = nil HD.vcBack(tBack) end   -- (also done by Uninstall, when the session ends first)
  local okP, r = pcall(HD.layPath, a, vStart, vEnd)
  if HD.fnBack then HD.fnBack() end
  if not okP then error(r, 0) end
  return r
end
HD.layPath = function(a, vStart, vEnd)
  local fl = decList(a[4])
  local clh = volHier()
  local mo = tVolPrev.CreateMoveObjectForVolumeSpline(vol, clh, TransformQ.FromOrPos(Quaternion.Identity, vStart), fl[1], fl[2], fl[3], fl[4])
  clh:SetErrorOnPathMergeUnchangedModifyVolumes(false)
  local d = decList(a[5])
  tVolPrev.SetSplinePathData(vol, mo, d[1], d[2], d[3], d[4], d[5], d[6], d[7], d[8])
  if a[8] and a[8] ~= "nil" and tVolPrev.SetSplineBorderData then
    local b = decList(a[8])
    tVolPrev.SetSplineBorderData(vol, mo, b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8])
  end
  if a[6] ~= "nil" then
    local o = decList(a[6])
    tVolPrev.SetSplineBuildingOptions(vol, mo, o[1], o[2], o[3], o[4], o[5], o[6])
  end
  for cp in (a[7] or ""):gmatch("[^;]+") do
    mo:SetTransform(TransformQ.FromOrPos(Quaternion.Identity, pv(cp)), {})
    tVolPrev.SetSplineControlPoint(vol, mo, pv(cp))
  end
  mo:SetTransform(TransformQ.FromOrPos(Quaternion.Identity, vEnd), {})
  volTerrain(mo, a[9])
  clh:EndVolumeModificationsBlock()
  clh:SetCashPos(vEnd)
  local ok, why = commitVol(clh, { sMode = "VolumeSplineMode", vStartPos = vStart, vEndPos = vEnd })
  return (ok and "OK" or "REFUSED") .. "|PATH|" .. tostring(why)
end
-- path chunk entities and volume ids differ between the games: both are found again from a position
local SPA, PIH = api.world.GetWorldAPIs().spatial, api.world.GetWorldAPIs().PlayerInteractionHandler
HD.SPA = SPA
local function chunkAt(v)
  local best, bestD, next2
  for _, id in ipairs(SPA:CylinderQuery(v:PlusY(-1), v:PlusY(2), 0.6, SPA.Flag_Path, 0, 32) or {}) do
    local e = id
    for _ = 1, 6 do
      local okC, b = pcall(function() return vol:IsEditableChunk(e) end)
      if okC and b then break end
      local okP, par = pcall(function() if PIH:HasParentEntityID(e) then return PIH:GetParentID(e) end return TRF:GetParent(e) end)
      if not okP or par == nil or par == e then e = nil break end
      e = par
    end
    if e and e ~= best then
      local d = (TRF:CalculateWorldPosition(e) - v):Length()
      if not bestD or d < bestD then best, bestD, next2 = e, d, bestD elseif not next2 or d < next2 then next2 = d end
    end
  end
  return best, bestD, next2
end
-- The middle of a chunk is not at the very same place in every game (it depends on how the path was cut into pieces there): 0.46 m and
-- 1.32 m apart in a host's log. A piece a little further is taken when no other one could be meant.
HD.chunkNear = function(v)
  local id, d, d2 = chunkAt(v)
  if id and (d <= 0.3 or d <= 1 and (not d2 or d2 > d * 2 and d2 > 1)) then return id, d end
  return nil, d
end
MPZ.Coop.ChunkAt = chunkAt
MPZ.Coop.DecList, MPZ.Coop.Pv = decList, pv
-- DELCHUNK|x,y,z;x,y,z;...  positions of the demolished path chunks
H.DELCHUNK = function(a)
  -- A chunk that is not here is no reason to keep the others: refused as a whole, the two others of the same demolition stayed
  -- in this game and every path laid there afterwards was refused as well (seen by hand, 25/12/2026).
  local ids, seen, nGone = {}, {}, 0
  for sPos in a[2]:gmatch("[^;]+") do
    local id, d = HD.chunkNear(pv(sPos))
    if not id then nGone = nGone + 1 L("no chunk to demolish at " .. sPos .. " (nearest " .. tostring(d) .. ")")
    elseif not seen[id] then seen[id] = true ids[#ids + 1] = id end
  end
  if #ids == 0 then return "OK|DELCHUNK|0|already gone" end
  local clh = volHier()
  local comp = clh:CreateCompositeObject({})
  for _, id in ipairs(ids) do clh:AddVolumeChunkToCompositeObject(comp, id, false, false) end
  clh:EndVolumeModificationsBlock()
  comp:Destroy()
  local ok, why = commitVol(clh, {})
  return (ok and "OK" or "REFUSED") .. "|DELCHUNK|" .. #ids .. "|" .. tostring(why)
end
-- CHUNKS|place of each chunk;...|copy|movement (10 fields)|terrain action|"+" when parts of the same selection follow:
-- path chunks moved or copied with a selection. This game finds its own chunks at the same places, gives them to a composite
-- of its own, which stands at the origin, and gives that composite the movement.
H.CHUNKS = function(a)
  if not a[13] then return "REFUSED|CHUNKS|not understood" end
  if not HD.rigid(a, 4) then return "REFUSED|CHUNKS|movement" end
  local nAct
  if a[14] and a[14] ~= "" then
    nAct = math.tointeger(tonumber(a[14]))
    if not nAct or nAct < 0 or nAct > 32 then return "REFUSED|CHUNKS|terrain action" end
  end
  local ids, seen, n = {}, {}, 0
  for sPos in tostring(a[2]):gmatch("[^;]+") do
    n = n + 1
    if n > 300 then return "REFUSED|CHUNKS|too many" end
    local id, d = HD.chunkNear(HD.pt(sPos))
    if not id then return "REFUSED|CHUNKS|no chunk at " .. sPos:sub(1, 40) .. " (nearest " .. tostring(d) .. ")" end
    if not seen[id] then seen[id] = true ids[#ids + 1] = id end
  end
  if #ids == 0 then return "REFUSED|CHUNKS|nothing" end
  -- the parts of the same selection (as in PARTS): all of them known here, or nothing is done
  local tP, tMap = {}, {}
  if a[15] and a[15] ~= "" then
    for sItem in (a[15] .. "\30"):gmatch("(.-)\30") do
      local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
      if b[1] == "PLACE" and #b >= 13 and partName(b[3]) then tP[#tP + 1] = { a = b, n = 4 }
      elseif b[1] == "MOVE" and #b >= 12 and PL:GetPartResourceName(tonumber(b[2]) or 0) and not HD.stale(nFrom, tonumber(b[2])) then HD.tMyMove[tonumber(b[2])] = nil tP[#tP + 1] = { a = b, n = 3 }
      elseif b[1] ~= "RIDE" then return "REFUSED|CHUNKS|a part of the selection is unknown here" end
      if #tP > 2000 then return "REFUSED|CHUNKS|too many parts" end
    end
  end
  local tR = HD.ridesOf(a[15])
  if not tR then return "REFUSED|CHUNKS|a ride this game does not have" end
  acquire()   -- (the tool this player holds is put aside before anything is built)
  -- (the hierarchy of the tool that moves a selection: SingleFeatureUndoablePlacementModeBase.PreviewMove)
  local clh = newHier()
  clh:SetPerformTerrainModificationsModifyVolumes(false)
  pcall(function() tGtPrev.SetTerrainEditOpCollisionFlags(gt, clh:GetTerrainEditOperation(), true, false, false, true, true, gt.CheckLakesMode_WhenTerrainCollisionEnabled, false) end)
  if #tP > 0 then
    local tok = api.entity.CreateRequestCompletionToken()
    for _, x in ipairs(tP) do
      if x.n == 4 then x.c = clh:CreateNewPart(x.a[3], tok) else x.c = clh:EditExistingPart(tonumber(x.a[2]), 0, tok) end
    end
    wait(function() return api.entity.HaveRequestsCompleted(tok) end)
    local vPos
    local tG = {}
    for _, x in ipairs(tP) do
      local obj = clh:StartEditingPart_Scenery(x.c)
      partGround(obj, x.a)
      vPos = setXform(obj, x.a, x.n)
      if x.a[x.n + 11] and MPZ.PartSet then MPZ.PartSet.Apply(obj, x.a[x.n + 10], x.a[x.n + 11]) end
      if x.n == 4 then HD.paint(clh, obj, x.a[x.n + 11], x.a[3]) end
      if x.n == 4 then tMap[#tMap + 1] = { tonumber(x.a[2]), obj:GetPlacementPartID() } end
      HD.groupIn(clh, obj, x.a, tG)
    end
    if next(tG) ~= nil then HD.groupsEnd(clh) end
    if vPos then clh:SetCashPos(vPos) end
  end
  local comp = clh:CreateCompositeObject({})
  clh:BeginVolumeModificationsBlock()
  for _, id in ipairs(ids) do clh:AddVolumeChunkToCompositeObject(comp, id, a[3] == "1", false) end
  if nAct then volTerrain(comp, nAct) end
  setXform(comp, a, 4)
  local bRide = HD.ridesIn(clh, tR)
  clh:EndVolumeModificationsBlock()
  local ok, why = commitVol(clh, #tP == 0 and {}, bRide)
  if not ok then return "REFUSED|CHUNKS|" .. #ids .. "|" .. tostring(why) end
  if #tP == 0 then return "OK|CHUNKS|" .. #ids end
  postOps(clh)
  api.undo.Checkpoint({})
  -- (answered as PARTS: the sender learns from it the numbers the new parts have here)
  local r = {}
  for i, m in ipairs(tMap) do if m[1] then HD.theirs(nFrom, m[2], m[1]) end r[i] = tostring(m[1]) .. ":" .. tostring(m[2]) end
  return "OK|PARTS|" .. table.concat(r, ",")
end
-- DELVOL|x,y,z  point of the path the sender removed whole (right click with a path tool)
-- the path under a place: { volume, height }, or nil
HD.volUnder = function(x, y, z)
  local ok, nDist, nVol = pcall(tVolPrev.Raycast, vol, Vector3:new(x, y + 3, z), Vector3:new(0, -1, 0))
  if ok and nDist and nVol and vol:IsEditableVolume(nVol) then return nVol, y + 3 - nDist end
end
-- The place a player clicks to remove a path is often on its very edge: a hair further and the other games found no path there, kept
-- theirs, and nobody noticed. What is sent is a place well inside the same path: the middle of what was found of it around the click.
HD.volPoint = function(sHit, id)
  local ok, s = pcall(function()
    local v = HD.pt(sHit)
    local x, y, z = v:GetX(), v:GetY(), v:GetZ()
    local sx, sz, n = 0, 0, 0
    for i = -4, 4 do for j = -4, 4 do
      local nVol, h = HD.volUnder(x + i * 0.5, y, z + j * 0.5)
      if nVol == id and math.abs(h - y) < 0.8 then sx, sz, n = sx + i, sz + j, n + 1 end
    end end
    if n == 0 then return sHit end
    local mx, mz = x + sx / n * 0.5, z + sz / n * 0.5
    local nVol, h = HD.volUnder(mx, y, mz)
    if nVol ~= id or math.abs(h - y) >= 0.8 then return sHit end   -- (a bend: the middle is outside)
    return f9(mx) .. "," .. f9(h) .. "," .. f9(mz)
  end)
  return ok and s or sHit
end
C.volPoint = HD.volPoint
HD.volAt = function(v)
  local x, y, z = v:GetX(), v:GetY(), v:GetZ()
  local nVol = HD.volUnder(x, y, z)
  if nVol then return nVol end
  for _, r in ipairs({ 0.05, 0.2, 0.5 }) do   -- (somebody else's path is never that near without touching this one)
    for i = 0, 7 do
      local n, h = HD.volUnder(x + r * math.cos(i * math.pi / 4), y, z + r * math.sin(i * math.pi / 4))
      if n and math.abs(h - y) < 0.8 then return n end
    end
  end
end
H.DELVOL = function(a)
  local v = pv(a[2])
  local nVol = HD.volAt(v)
  if not nVol then L("no path under " .. a[2] .. ": gone already") return "OK|DELVOL|already gone" end   -- (refused, it was told again and again)
  local clh = volHier()
  clh:RemoveVolume(nVol, false)
  clh:EndVolumeModificationsBlock()
  local ok, why = commitVol(clh, {})
  return (ok and "OK" or "REFUSED") .. "|DELVOL|" .. tostring(why)
end
-- OUTLINE|outline table|clip priority|grounded request|stamp min,max,init|px|...|scale
H.OUTLINE = function(a)
  local tOutline = deser(a[2], 1)
  local clh = volHier()
  local comp = clh:CreateCompositeObject({})
  clh:SetErrorOnPathMergeUnchangedModifyVolumes(false)
  local mo = tVolPrev.CreateMoveObjectForVolumeOutline(vol, comp, clh, tOutline, tonumber(a[3]), tonumber(a[4]), false)
  if a[5] ~= "nil" and mo ~= nil then
    local x, y, z = a[5]:match("([^,]+),([^,]+),([^,]+)")
    tVolPrev.SetStampInfoOnMoveObject(vol, mo, tonumber(x), tonumber(y), tonumber(z))
  end
  comp:DecayCompositeAlignmentType(comp.CompositeAlignmentType_Average)
  comp:SetCompositeOriginToOBBCentre()
  comp:AlignCompositeRotation()
  local vPos = setXform(mo or comp, a, 6)
  volTerrain(comp, a[16])
  if a[17] and a[17] ~= "" then
    local nMagic = math.tointeger(tonumber(a[17]))
    if nMagic == vol.MagicMode_CutPaths or nMagic == vol.MagicMode_Standard then clh:SetMagicModeModifyVolumes(nMagic) end
  end
  clh:EndVolumeModificationsBlock()
  clh:SetCashPos(vPos)
  local ok, why = commitVol(clh, {})
  return (ok and "OK" or "REFUSED") .. "|OUTLINE|" .. tostring(why)
end
local function idle0() return not api.undo.IsBusy() and not api.undo.IsPreviewingChangeList() end
do
local tHandKinds, tHandVC = HD.tKinds, HD.tVC
-- What the paths look like around a few points ("x,y,z;x,y,z"): on a grid of vertical rays around each, the height of the path
-- that is hit and the name of its covering. Text: one item per ray, "." or "height!number of the name", then "#" and the names.
-- a point another game wrote: three numbers a zoo can hold, or an error
HD.pt = function(s)
  local x, y, z = tostring(s):match("^([^,]+),([^,]+),([^,]+)$")
  x, y, z = tonumber(x), tonumber(y), tonumber(z)
  if not (x and y and z) or x ~= x or y ~= y or z ~= z or math.abs(x) > 1e5 or math.abs(y) > 1e5 or math.abs(z) > 1e5 then error("not a point: " .. tostring(s):sub(1, 40), 0) end
  return Vector3:new(x, y, z)
end
-- what stands on a grid of 7 x 7 vertical rays around each point (14 points at most): the path (its height and its covering)
-- and the ground under it, which a change of path may have flattened, filled or dug
local function volSample(sPts)
  local t, nPts = {}, 0
  local vt = api.world.GetWorldAPIs().voxelterrain
  for sP in tostring(sPts):gmatch("[^;]+") do
    nPts = nPts + 1
    if nPts > 14 then error("too many points", 0) end
    local v = HD.pt(sP)
    for i = -3, 3 do for j = -3, 3 do
      local x, z = v:GetX() + i * 0.9 + 0.07, v:GetZ() + j * 0.9 + 0.07
      local c = { x = x, z = z }
      local okR, nD, nV = pcall(tVolPrev.Raycast, vol, Vector3:new(x, v:GetY() + 6, z), Vector3:new(0, -1, 0))
      if okR and nD and nV then
        local okN, sN = pcall(function() return tostring(vol:GetVolumeOutlineRenderName(nV)) end)
        c.y, c.s = v:GetY() + 6 - nD, okN and sN or "?"
      end
      local okG, id, d = pcall(function() return vt:RayCastAll(Vector3:new(x, v:GetY() + 200, z), Vector3:new(0, -1, 0), 1000) end)
      if okG and id then c.g = v:GetY() + 200 - (tonumber(tostring(d)) or 0) end
      t[#t + 1] = c
    end end
  end
  return t
end
-- one item for each ray: "." or "<height of the path>!<number of its covering>", then "@<height of the ground>"
HD.volPrint = function(sPts)
  local t, r, tNo, tNames = volSample(sPts), {}, {}, {}
  for i, x in ipairs(t) do
    if x.y then
      local sN = x.s:gsub("[|#, @]", "_")
      if not tNo[sN] then tNames[#tNames + 1] = sN tNo[sN] = #tNames end
      r[i] = string.format("%.2f!%d", x.y, tNo[sN])
    else r[i] = "." end
    if x.g then r[i] = r[i] .. string.format("@%.2f", x.g) end
  end
  return table.concat(r, " ") .. "#" .. table.concat(tNames, ",")
end
-- what to do after a commit whose result the others are to compare with theirs: a few frames later (the game has rebuilt
-- its paths), the picture of this game goes to them. No picture, no certainty: the zoo is shared.
-- The lakes of this game: where each is filled from and its level, sorted. Sent a few frames after a lake was cut or
-- joined: a game whose lakes came out otherwise says so, and the zoo is shared.
HD.lakes = function()
  local r = {}
  for _, id in pairs(gt:GetAllLakes() or {}) do
    local v = gt:GetLakeFillPoint(id)
    local okL, nL = pcall(gt.GetLakeSurfaceLevel, gt, id)
    local function d(x) return math.floor(x * 10 + 0.5) / 10 end   -- (never "-0.0")
    r[#r + 1] = string.format("%.1f,%.1f,%.1f,%.1f", d(v:GetX()), d(v:GetY()), d(v:GetZ()), d(okL and tonumber(nL) or 0))
    if #r > 400 then error("more than 400 lakes") end
  end
  table.sort(r)
  return table.concat(r, ";")
end
-- the lakes taken away first are those cut or joined ("S|a|" with "a", "J|a|b" with "a;b" sorted)
HD.lakeRemOk = function(sOp, sRem)
  local sK, s1, s2 = tostring(sOp):match("^(%a)|([^|]*)|([^|]*)$")
  if not sK or not sRem then return false end
  if sK == "S" then return s2 == "" and sRem == s1 end
  local t = { s1, s2 }
  table.sort(t)
  return sRem == t[1] .. ";" .. t[2]
end
-- one of the lakes here as the message that makes it: what the game itself keeps to fill it again (TerrainEditMode.AsyncRespawnLakes)
HD.lakeAsMsg = function(sAt)
  local id = HD.lakeNear(sAt)
  if not id or type(gt.GetLakeRespawnProperties) ~= "function" then return nil end
  local p = gt:GetLakeRespawnProperties(id)
  if type(p) ~= "table" or not p.sPrefabName or not p.sSurfaceMaterialName then return nil end
  local vFill = p.vPointToFillFrom
  if type(gt.FindLakeRefillPoint) == "function" then vFill = gt:FindLakeRefillPoint(id) or vFill end
  vFill = vFill or gt:GetLakeFillPoint(id)
  local s = encList(8, vFill, p.sPrefabName, p.sSurfaceMaterialName, p.sUndersideMaterialName, p.nCleanliness, p.nTemperature, p.tColourData, p.tParticleData)
  return not s:find("[|\30]") and "LAKE|add|" .. s .. "|0|fix" or nil
end
HD.lakesLater = function()
  return function()
    MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
      local n = 0
      while (MPZ.Coop.bBusy or api.undo.IsBusy() or MPZ.bFrozen) and n < 900 do n = n + 1 if api.task.YieldFrame() or bStop then return end end
      for _ = 1, 4 do if api.task.YieldFrame() or bStop then return end end
      if MPZ.bFrozen then uncovered("a lake changed just before this player left for the hub") return end
      local okV, sV = pcall(HD.lakes)
      if okV then out("LPRINT|" .. sV)
      else L("lakes not described: " .. tostring(sV)) uncovered("lakes this game could not describe to the others") end
    end)
  end
end
-- the middle of an outline once put in place ("x|y|z|forward|up|scale", as xform writes it), to look at the paths there
HD.outPts = function(sOutline, sX)
  local o, a, x, y, z = deser(sOutline, 1), {}, 0, 0, 0
  for s in (sX .. "|"):gmatch("([^|]*)|") do a[#a + 1] = tonumber(s) end
  for _, p in ipairs(o) do x, y, z = x + p.vPos:GetX() / #o, y + p.vPos:GetY() / #o, z + p.vPos:GetZ() / #o end
  local F, U, k = { a[4], a[5], a[6] }, { a[7], a[8], a[9] }, a[10] or 1
  local S = { U[2] * F[3] - U[3] * F[2], U[3] * F[1] - U[1] * F[3], U[1] * F[2] - U[2] * F[1] }
  local r = {}
  for i = 1, 3 do r[i] = f9(a[i] + k * (S[i] * x + U[i] * y + F[i] * z)) end
  return table.concat(r, ",")
end
HD.printLater = function(sPts)
  return function()
    MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
      -- (a commit asked while an action of another player was being applied is really made when that action ends)
      local n = 0
      while (MPZ.Coop.bBusy or api.undo.IsBusy() or MPZ.bFrozen or tUndoPrev.IsPreviewingChangeList()) and n < 900 do n = n + 1 if api.task.YieldFrame() or bStop then return end end
      for _ = 1, 4 do if api.task.YieldFrame() or bStop then return end end
      -- (a path in hand is seen by the rays as if it were laid: the others would be told of a path that is not there)
      if not MPZ.bFrozen and tUndoPrev.IsPreviewingChangeList() then L("paths not described, a tool is previewing: looked at later") if HD.touched then HD.touched("PATH|" .. sPts) end return end
      -- (in the planet hub the zoo is in the background, and the ground that would be read is the hub's)
      if MPZ.bFrozen then uncovered("a path changed just before this player left for the hub", nil, false) return end
      local okV, sV = pcall(HD.volPrint, sPts)
      if okV then out("HPRINT|" .. sPts .. "|" .. sV)
      else L("paths not described: " .. tostring(sV)) uncovered("a path this game could not describe to the others", nil, false) end
    end)
  end
end
-- the points around which a change of handles is checked: where the ray hit and where that went, or along the brush
HD.handPts = function(sDesc, sX)
  local sKind, sRest = sDesc:match("^([FB])%d+%^(.*)$")
  local t = {}
  if sKind == "F" then
    local sHit = sRest:match("^[^~]*~[^~]*~[^~]*~[^~]*~([^~]+)$")
    if not sHit or sHit == "z" then return nil end
    t[1] = sHit
    local x, y, z = sX:match("^([^|]+)|([^|]+)|([^|]+)")
    local v, d = HD.pt(sHit), Vector3:new(tonumber(x), tonumber(y), tonumber(z))   -- (the composite starts at the origin: its place is how far it went)
    if d:Length() > 0.5 then t[2] = v3(v + d) end
  else
    local all = {}
    for sCall in sRest:gmatch("[^%^]+") do all[#all + 1] = sCall:match("^[^~]*~[^~]*~([^~]+)~") end
    local nStep = math.max(1, (#all - 1) // 5)
    for i = 1, #all, nStep do if #t < 6 then t[#t + 1] = all[i] end end
  end
  return #t > 0 and table.concat(t, ";") or nil
end
MPZ.Coop.VolPrint, MPZ.Coop.HandPts, MPZ.Coop.PathStyle = HD.volPrint, HD.handPts, HD.style
local function handlesDo(a, sKind, nWant, sRest)
  local tSel, n = {}, 0
  local function int(s, lo, hi) local x = math.tointeger(tonumber(s)) return x and x >= lo and x <= hi and x or nil end
  if sKind == "F" then
    local sT, sF, sS, sD = sRest:match("^([^~]*)~([^~]*)~([^~]*)~([^~]*)~")
    local nType, nFlags = int(sT, 0, 64), int(sF, 0, 15)
    if not nType or not nFlags or not tHandKinds[nType] then return "REFUSED|HANDLES|not a kind this game redoes" end
    local vS, vD = HD.pt(sS), HD.pt(sD)   -- (read before anything is locked: a text that is no point stops here)
    if vD:Length() < 0.001 then return "REFUSED|HANDLES|a ray without a direction" end
    local shape = vol:CreateDrawingShape()
    local dr = vol:AllocDrawingID(shape)
    vol:LockUpdateDrawing(shape) vol:EraseDrawing(shape, dr) vol:BeginDrawing(shape, dr)
    local okF, tH = pcall(tVolPrev.FindAndDrawControlHandles, vol, nType, nFlags, vS, vD, shape)
    vol:EndDrawing(shape, dr) vol:UnlockUpdateDrawing(shape)
    vol:EraseDrawing(shape, dr) vol:DestroyDrawingShape(shape)
    if not okF then error(tH, 0) end
    for _, h in pairs(type(tH) == "table" and tH or {}) do tSel[h] = true end
  else
    local k = 0
    for sCall in sRest:gmatch("[^%^]+") do
      local sT, sF, sP, sR, sH = sCall:match("^([^~]*)~([^~]*)~([^~]*)~([^~]*)~([^~]*)$")
      local nType, nFlags, nR, nH = int(sT, 0, 64), int(sF, 0, 15), tonumber(sR), tonumber(sH)
      k = k + 1
      if not nType or not nFlags or not tHandKinds[nType] or not nR or not nH or nR < 0 or nR > 64 or nH < 0 or nH > 64 or k > 120 then return "REFUSED|HANDLES|not a kind this game redoes" end
      tVolPrev.AppendBrushHandles(vol, nType, nFlags, HD.pt(sP), nR, nH, tSel)
    end
  end
  for _ in pairs(tSel) do n = n + 1 end
  if n ~= nWant or n == 0 then return "REFUSED|HANDLES|" .. n .. " handle(s) here, " .. tostring(nWant) .. " there" end
  local clh = volHier()
  local comp = clh:CreateCompositeObject({})
  tVolPrev.CreateMoveObjectsForControlHandles(vol, comp, clh, tSel)
  volTerrain(comp, a[14])
  local sX = table.concat(a, "|", 4, 13)
  if xform(comp) ~= sX then
    setXform(comp, a, 4)
    volTerrain(comp, a[14])
  end
  clh:EndVolumeModificationsBlock()
  local ok, why = commitVol(clh, {})
  return (ok and "OK" or "REFUSED") .. "|HANDLES|" .. tostring(why)
end
-- HANDLES|F<n>^type~flags~ray start~ray direction~hit, or B<n>^type~flags~place~radius~height^...|settings|transform of the
-- composite (10 fields)|terrain action|style of the tool (paint brush): a path that exists, changed with one of the path editing tools
H.HANDLES = function(a)
  local sKind, sN, sRest = tostring(a[2]):match("^([FB])(%d+)%^(.*)$")
  if not sKind or not a[14] then return "REFUSED|HANDLES|not understood" end
  -- (what the ground is asked to do, and the movement: numbers the game's tools can give)
  local nAct = a[14] == "nil" and 0 or math.tointeger(tonumber(a[14]))
  if not nAct or nAct < 0 or nAct > 32 then return "REFUSED|HANDLES|terrain action" end
  if not HD.rigid(a, 4, true) then return "REFUSED|HANDLES|movement" end
  acquire() wait(idle0)
  -- the sender's settings for this change (yes or no, or a number a slider of the tool can give); each one is given back
  -- afterwards unless the player here changed it meanwhile. One that cannot be set: the change is not made here.
  local tBack, sBad = HD.vcSet(a[3], tHandVC)
  -- (the paint brush: with the style of the sender, then this player has their own again)
  local sMine
  -- (also done by Uninstall, when the session ends before this change does. What the player chose meanwhile is left)
  HD.fnBack = function()
    HD.fnBack = nil
    if sMine and sMine ~= a[15] and (sBad or HD.style() == a[15]) then local okB, b = pcall(HD.setStyle, sMine, true) if not okB or not b then L("path tool: its style is not quite what it was: " .. tostring(b)) end end
    HD.vcBack(tBack)
  end
  if not sBad and a[15] and a[15] ~= "" then
    local okM, s = pcall(HD.style)
    if not okM then sBad = "style: " .. tostring(s)
    else
      sMine = s
      local okS, b = pcall(HD.setStyle, a[15])
      if not okS or not b then sBad = "style: " .. (okS and "not the same here" or tostring(b)) end
    end
  end
  local ok, r = true, nil
  if not sBad then ok, r = pcall(handlesDo, a, sKind, tonumber(sN), sRest) end
  if HD.fnBack then local okB, eB = pcall(HD.fnBack) if not okB then L("path tool: " .. tostring(eB)) end end
  if sBad then return "REFUSED|HANDLES|setting " .. sBad:sub(1, 60) end
  if not ok then error(r, 0) end
  return r
end
-- HPRINT|points|what the sender's paths look like around them, once its change was made: compared with this game's
-- SAMEQ|number|points|picture: the host asks, once nobody builds any more, whether the paths and the ground look the same there (driftsync.lua)
HD.calm = function() acquire() wait(idle0) for _ = 1, 4 do coroutine.yield() end end   -- (nothing in hand is read as if it stood there)
HD.nLakesOff = function() return gt.CheckLakesMode_Off end
H.SAMEQ = function(a)
  local r = H.HPRINT({ "HPRINT", a[3], a[4] })
  return "OK|SAMEQ|" .. tostring(a[2]) .. "|" .. (r:sub(1, 3) == "OK|" and "SAME" or "OTHER") .. "|" .. r:gsub("|", " ")
end
H.HPRINT = function(a)
  local sItems, sNames = tostring(a[3]):match("^(.-)#(.*)$")
  if not sItems or #tostring(a[2]) > 1000 then return "REFUSED|HPRINT|not understood" end
  -- (the tool this player holds is put aside first, as for every action: waiting for it to end would stop everything behind)
  acquire() wait(idle0)
  for _ = 1, 4 do coroutine.yield() end
  local tNames = {} for s in sNames:gmatch("[^,]+") do tNames[#tNames + 1] = s end
  local mine, i, nBad, nAll, sEx, nSmall = volSample(a[2]), 0, 0, 0, nil, 0
  for sItem in sItems:gmatch("%S+") do
    i = i + 1
    local m = mine[i] or {}
    local sP, sG = sItem:match("^([^@]*)@?(.*)$")
    local sY, sNo = sP:match("^([^!]+)!(%d+)$")
    nAll = nAll + 1
    local bBad
    if sP == "." then bBad = m.y ~= nil
    else bBad = not m.y or not sY or math.abs(m.y - (tonumber(sY) or 1e9)) > 0.15 or (m.s:gsub("[|#, @]", "_")) ~= tNames[tonumber(sNo)] end
    -- The ground: only a hole or a hill is worth loading a zoo. A blueprint that levels the ground under it left it a little higher or lower at
    -- 17 points of 392, and that player loaded the whole zoo for it while nobody was building (a log of 26/12/2026).
    local nG = sG ~= "" and m.g and math.abs(m.g - (tonumber(sG) or 1e9)) or 0
    if not bBad and nG > 0.25 then if nG > 1.5 then bBad = true else nSmall = nSmall + 1 end end
    if bBad or nG > 0.25 then
      if bBad then nBad = nBad + 1 end
      if nBad + nSmall <= 4 and m.x then sEx = (sEx or "") .. string.format(" [%.1f %.1f: %s there, %s here]", m.x, m.z, sItem, (m.y and string.format("%.2f", m.y) or ".") .. (m.g and string.format("@%.2f", m.g) or "")) end
    end
  end
  if i ~= #mine then return "REFUSED|HPRINT|" .. i .. " points there, " .. #mine .. " here" end
  -- (a ray that falls on the very edge of a path may hit in one game and miss in the other)
  if nBad > math.max(2, nAll // 25) then return "REFUSED|HPRINT|" .. nBad .. " of " .. nAll .. " points differ" .. (sEx or "") end
  return "OK|HPRINT|" .. nBad .. " of " .. nAll .. (nSmall > math.max(2, nAll // 25) and ", ground a little different at " .. nSmall .. (sEx or "") or "")
end
end
-- TERRAIN|collisionflags|function|args
-- the lake of this game whose filling point is the one another game gives
HD.tGtPrev, HD.tLakeMsg, HD.gt = tGtPrev, tLake, gt
local function lakeNear(s)
  if not s or s == "?" then return nil end
  local v = pv(s)
  local best, nBest
  for _, id in pairs(gt:GetAllLakes() or {}) do
    local ok, q = pcall(gt.GetLakeFillPoint, gt, id)
    if ok and q then
      local dx, dy, dz = q:GetX() - v:GetX(), q:GetY() - v:GetY(), q:GetZ() - v:GetZ()
      local d = dx * dx + dy * dy + dz * dz
      if not nBest or d < nBest then best, nBest = id, d end
    end
  end
  if nBest and nBest < 9 then return best end
  local ok, t = pcall(gt.FindLakesWithSphereCheck, gt, v, 1)
  return ok and t and t[1] or nil
end
HD.lakeNear = lakeNear   -- (used further up, where the name above is not known: a tool that emptied a lake during another player's action met nil there)
-- packages of the terrain tool, made here as the sender made its own; kept until the stroke ends
local tPkgMade, tTrk, bAutoPaint = {}, {}, false
local tPkgFn = { CreateCompoundAutoPaintPackage = true, CreateTriPlanarBrushPackage = true, CreateHeightStampPackage = true }
pkgFor = function(s)
  if tPkgMade[s] then return tPkgMade[s] end
  local t = {} for x in (s .. "^"):gmatch("(.-)%^") do t[#t + 1] = x end
  local f = tPkgFn[t[1]] and tGtPrev[t[1]]
  if not f then return nil end
  local ok, p = pcall(f, gt, table.unpack(t, 2))
  if ok and p ~= nil then tPkgMade[s] = p return p end
  L("terrain package " .. s .. " -> " .. tostring(p))
  return nil
end
local function strokeEnd()
  for s, p in pairs(tPkgMade) do pcall(function() p:ReleaseContents() end) tPkgMade[s] = nil end
  for id, o in pairs(tTrk) do pcall(function() o:ReleaseContents() end) tTrk[id] = nil end
  if nTerOpen > 0 then nTerOpen = 0 prevCheckpoint({}) return true end
  return false
end
MPZ.Coop.StrokeEnd = strokeEnd
H.CKPT = function() acquire() wait(idle0) strokeEnd() local k = HD.who() HD.nStroke[k] = (HD.nStroke[k] or 0) + 1 return "OK|CKPT" end
-- A slow PC needs as long to make the edits of another player's brush stroke as to make its own (90 ms each on the second PC
-- of the tests, 30 ms on the first): a long stroke was finished seconds later there. What takes that time is the change
-- (preview, wait, commit), not the brush: the edits of one player that already wait here are put in one change, eight at most.
-- The ground comes out the same, to the centimetre (tried with the brushes that dig, smooth, flatten and terrace, 25/12/2026).
-- Never held back: as soon as nothing more waits, or something else comes, the change is made (see the pump). The answers
-- go once it is made. Brushes tied to a lake are left out: their lake may change at each edit.
HD.nBatMax = 8
HD.batMost = function() return HD.bDrain and 32 or HD.nBatMax end   -- (what waited for the piece in hand: the fewer changes, the sooner it is back)
HD.tPlus = {}   -- for each player: the messages of an edit whose last one is still to come
HD.terPlain = function(a) return (a[6] or "") == "" and (a[7] or "") == "" end
HD.batGoes = function(ba, s, k)
  if not s or k ~= ba.k or #ba.tA >= HD.batMost() or s:sub(1, 8) ~= "TERRAIN|" then return false end
  local a = {}
  for part in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
  if a[2] ~= ba.sFlags or not HD.terPlain(a) then return false end
  for _, x in ipairs(HD.tPlus[k] or {}) do if x[2] ~= ba.sFlags or not HD.terPlain(x) then return false end end
  return true
end
HD.terCommit = function(h, nEdits)
  local cl = h:GetFullUndoChangeList()
  acquire()
  local wt, pt = prevPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = prevPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  local b, n = api.undo.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return "REFUSED|TERRAIN|" .. tostring(b)
  end
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  nTerOpen = nTerOpen + 1   -- (the step for undo is marked when the sender marks its own: CKPT)
  tStats.nTer = (tStats.nTer or 0) + nEdits
  tStats.nTerChanges = (tStats.nTerChanges or 0) + 1
  return "OK|TERRAIN"
end
-- The lake a brush minds is not there in this game (the water of an aquarium that could not be placed here: 338 changes of the ground around it were
-- refused in two minutes, then paths on that ground, 27/12/2026). The ground is changed all the same, as the game's tool does where there is no lake: it
-- gives none. The lake itself is put right by the comparison of the lakes. Not for the brushes that change the lake alone.
HD.tLakeBrush = { AddExpandLakeBrushToChangeList = true, AddShrinkLakeBrushToChangeList = true, AddSmoothLakeBrushToChangeList = true }
HD.noLake = function(a)
  if HD.tLakeBrush[a[3]] or a[3]:find("PinchPoint", 1, true) or a[3]:find("LakeJoin", 1, true) or a[3]:find("LakeRemove", 1, true) then return false end
  local sAt = a[6] and a[6]:match("^%d:([^:]*)") or nil
  if not (sAt or a[7] and a[7] ~= "") or (not sAt or lakeNear(sAt)) and (not a[7] or a[7] == "" or lakeNear(a[7])) then return false end
  tStats.nNoLake = (tStats.nNoLake or 0) + 1
  if tStats.nNoLake % 50 == 1 then L("terrain: no lake here at " .. tostring(sAt or a[7]) .. ", the ground is changed without it (" .. tStats.nNoLake .. ")") end
  return true
end
-- one brush put in the change being prepared; what stops it is returned
HD.terAdd = function(a, h, bNew)
  local cl, op = h:GetFullUndoChangeList(), h:GetTerrainEditOperation()
  local bNoLake = HD.noLake(a)
  if bNew then
    gt:SetTerrainEditOpGridRenderingEnabled(op, false)
    if a[2] ~= "" then
      local f, n = decList(a[2])
      if bNoLake and f[7] == true then f[7] = false end   -- (the tool says there whether it minds a lake)
      tGtPrev.SetTerrainEditOpCollisionFlags(gt, op, table.unpack(f, 1, n))
    end
  end
  local p, np = decList(a[4])
  for i = 1, np do
    for _, q in pairs(tPkgMade) do
      if q == p[i] then
        local n = 0
        while q:AdvanceLoading() and n < 1200 do coroutine.yield() n = n + 1 end
        if not q:IsReady() then return "REFUSED|TERRAIN|package not loaded" end
      end
    end
  end
  if bNew and a[7] and a[7] ~= "" and not bNoLake then
    local id = lakeNear(a[7])
    if not id then return "REFUSED|TERRAIN|no lake at " .. a[7] end
    tGtPrev.SetTerrainEditOpAssociatedLake(gt, op, id)
  end
  if a[6] and a[6] ~= "" then
    local sI, sAt, sT = a[6]:match("^(%d):([^:]*):?(.*)$")
    if bNoLake then for i = 1, tonumber(sI) do p[i] = nil end goto made end   -- (the tracker of its narrow places, and the lake)
    local id = lakeNear(sAt)
    if not id then return "REFUSED|TERRAIN|no lake at " .. tostring(sAt) end
    p[tonumber(sI)] = id
    if sT == "T" then
      if not tTrk[id] then local okT, o = pcall(gt.CreatePinchPointTracker, gt, id) tTrk[id] = okT and o or nil end
      p[1] = tTrk[id]
    end
  end
  ::made::
  tGtPrev[a[3]](gt, a[5] == "h" and h or a[5] == "o" and op or cl, table.unpack(p, 1, np))
end
H.TERRAIN = function(a)
  if not tBrushSet[a[3]] or not tGtPrev[a[3]] then return "REFUSED|TERRAIN|unknown brush " .. tostring(a[3]) end
  if not bAutoPaint then
    -- what the terrain tool sets when it opens: the paint a brush leaves follows it (never opened here, it would differ)
    bAutoPaint = true
    local okA, errA = pcall(function() require("Editors.Terrain.TerrainEditMode").ConfigureAutoPaint(gt) end)
    if not okA then L("terrain: auto paint settings -> " .. tostring(errA)) end
  end
  -- (an edit of several brushes, one that shapes then one that paints: kept until its last message, "+" says that more follows)
  if a[8] == "+" then
    local t = HD.tPlus[nFrom] or {}
    HD.tPlus[nFrom] = t
    if #t >= 20 then return "REFUSED|TERRAIN|too many brushes" end
    t[#t + 1] = a
    return "OK|TERRAIN"
  end
  a.tBefore = a.tBefore or HD.tPlus[nFrom] or {}   -- (kept when it is tried again; forward() sends them on before this one)
  HD.tPlus[nFrom] = nil
  local bPlain = HD.terPlain(a)
  for _, x in ipairs(a.tBefore) do bPlain = bPlain and HD.terPlain(x) and x[2] == a[2] end
  local ba = bPlain and HD.tBat or nil
  if HD.tBat and not ba then return "REFUSED|TERRAIN|out of order" end   -- (never: the pump makes what waits first)
  local h = ba and ba.h or prevCreateTer(ed)
  local bNew = ba == nil
  for _, x in ipairs(a.tBefore) do
    local r = HD.terAdd(x, h, bNew)
    if r then return r end
    bNew = false
  end
  local r = HD.terAdd(a, h, bNew)
  if r then return r end
  -- (a.bBat: this message came through the pump, which makes the change once nothing more of this stroke waits)
  if a.bBat and bPlain and not MPZ.bNoTerBatch then
    ba = ba or { h = h, k = nFrom, sFlags = a[2], tA = {} }
    ba.tA[#ba.tA + 1] = a
    HD.tBat = ba
    return "HOLD"
  end
  return HD.terCommit(h, 1)
end
-- STAMP|shape or height|package of a height stamp|arguments|terrain flags|transform (10 fields)
local function stampDo(a, st)
  local clh = newHier()
  clh:SetPerformTerrainModificationsModifyVolumes(false)
  if a[5] ~= "" then
    local f, n = decList(a[5])
    tGtPrev.SetTerrainEditOpCollisionFlags(gt, clh:GetTerrainEditOperation(), table.unpack(f, 1, n))
  end
  local p, np = decList(a[4])
  local mo, pvw
  if a[2] == "shape" then
    mo = clh:CreateTerrainShapeStamp(table.unpack(p, 1, np))
  else
    if not tGtPrev.CreateMoveObjectHeightStamp then return "REFUSED|STAMP|no height stamps" end
    local pkg = pkgFor(a[3])
    if not pkg then return "REFUSED|STAMP|no package " .. tostring(a[3]) end
    local n = 0
    while pkg:AdvanceLoading() and n < 1200 do coroutine.yield() n = n + 1 end
    if not pkg:IsReady() then strokeEnd() return "REFUSED|STAMP|package not loaded" end
    pvw = gt:CreateHeightStampEditPreview(api.world.GetWorldAPIs().voxelterrain:GetPrimaryVoxelTerrainEntityID())
    st.pvw = pvw
    mo = tGtPrev.CreateMoveObjectHeightStamp(gt, clh, pkg, pvw, table.unpack(p, 1, np))
  end
  local function over(s)
    st.pvw = nil
    if pvw then pcall(function() pvw:ReleaseContents() end) end
    strokeEnd()   -- (lets the package go)
    return s
  end
  if mo == nil then return over("REFUSED|STAMP|no stamp made") end
  -- as for a blueprint (the same base tool): previewed where it is made, moved, then the ground is allowed to change
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  local nP = 0
  while (wt == nil or pt == nil) and nP < 600 do coroutine.yield() nP = nP + 1 wt, pt = prevPreview(cl) end
  if pt == nil then return over("REFUSED|STAMP|no preview") end
  st.pt = pt
  wait(function() return api.undo.IsOperationComplete(wt) end)
  clh:BeginVolumeModificationsBlock()
  local vPos = setXform(mo, a, 6)
  clh:SetCashPos(vPos)
  clh:EndVolumeModificationsBlock()
  for _ = 1, 30 do coroutine.yield() end
  clh:BeginVolumeModificationsBlock()
  clh:SetPerformTerrainModificationsModifyVolumes(true)
  if a[2] ~= "shape" then
    -- what the relief tool does when the player clicks (TerrainHeightStampMode.OnTryCommitCheck)
    local k = 0
    while gt:AreMoveObjectTerrainEditOpsBusy(mo) and k < 1200 do coroutine.yield() k = k + 1 end
    gt:BuildLakeHighLevelChangeListsForMoveObject(mo)
    local tok = gt:BuildVoxelChangeListsForMoveObject(mo)
    k = 0
    while tok ~= nil and not api.undo.IsOperationComplete(tok) and k < 1200 do coroutine.yield() k = k + 1 end
  end
  clh:EndVolumeModificationsBlock()
  local b, n = tUndoPrev.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = tUndoPrev.CanCommitPreview(pt) end
  if not b then
    st.pt = nil
    wt = HD.cancel(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return over("REFUSED|STAMP|" .. tostring(b))
  end
  st.pt = nil
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  postOps(clh)
  prevCheckpoint({ sMode = a[2] == "shape" and "TerrainShapeStampMode" or "TerrainHeightStampMode" })
  return over("OK|STAMP")
end
H.STAMP = function(a)
  acquire() wait(idle0) strokeEnd()
  local st = {}
  local ok, r = pcall(stampDo, a, st)
  if not ok then   -- nothing is left open: a preview that stays would stop everything that comes after
    if st.pt then pcall(function() local wt = HD.cancel(st.pt) wait(function() return api.undo.IsOperationComplete(wt) end) end) end
    if st.pvw then pcall(function() st.pvw:ReleaseContents() end) end
    strokeEnd()
    error(r, 0)
  end
  return r
end
-- LAKEOP|flags of the edit|S or J|where the lake is filled|where the other is|brush|its arguments|...
-- (a lake is named by where it is filled: within a metre here, or nothing is done)
HD.lakeExact = function(s)
  if not s or s == "" or s == "?" then return nil end
  local v = HD.pt(s)
  local best, nBest
  for _, id in pairs(gt:GetAllLakes() or {}) do
    local ok, q = pcall(gt.GetLakeFillPoint, gt, id)
    if ok and q then
      local d = (q:GetX() - v:GetX()) ^ 2 + (q:GetY() - v:GetY()) ^ 2 + (q:GetZ() - v:GetZ()) ^ 2
      if not nBest or d < nBest then best, nBest = id, d end
    end
  end
  return nBest and nBest < 1 and best or nil
end
H.LAKEOP = function(a)
  local bSplit, sName = a[3] == "S", a[6]
  if not ((bSplit and sName == "AddCloseLakePinchPointToChangeList") or (a[3] == "J" and sName == "AddOpenLakeJoinToChangeList")) then return "REFUSED|LAKEOP|not understood" end
  local fnOp = HD.tLakePrev[bSplit and "CreateLakeSplitHighLevelChangeList" or "CreateLakeJoinHighLevelChangeList"]
  local fnFirst, fnLast = tGtPrev.AddLakeGenericOperationToInitialCompositeOperation, tGtPrev.AddLakeGenericOperationToLastCompositeOperation
  if not fnOp or not fnFirst or not fnLast or not tGtPrev[sName] or a[8] ~= "h" then return "REFUSED|LAKEOP|not in this game" end
  -- (points and flags only: nothing else is made from this message)
  if tostring(a[7]):find("[^v%d%.,~%-e+]") or tostring(a[2]):find("[^binz%d~%-l%.e+]") then return "REFUSED|LAKEOP|arguments" end
  local p, np = decList(tostring(a[7]))
  if np ~= (bSplit and 1 or 2) then return "REFUSED|LAKEOP|arguments" end
  for i = 1, np do
    if type(p[i]) ~= "vector3" then return "REFUSED|LAKEOP|arguments" end
    for _, x in ipairs({ p[i]:GetX(), p[i]:GetY(), p[i]:GetZ() }) do if x ~= x or math.abs(x) > 1e5 then return "REFUSED|LAKEOP|arguments" end end
  end
  local f, nf
  if a[2] ~= "" and a[2] ~= "nil" then
    f, nf = decList(a[2])
    if nf > 12 then return "REFUSED|LAKEOP|flags" end
    for i = 1, nf do if type(f[i]) ~= "boolean" and type(f[i]) ~= "number" then return "REFUSED|LAKEOP|flags" end end
  end
  acquire() wait(idle0) strokeEnd()
  local st = {}
  local okD, r = pcall(HD.lakeOpDo, a, st, bSplit, fnOp, fnFirst, fnLast, sName, p, np, f, nf)
  if not okD then   -- nothing is left open: a preview that stays would stop everything that comes after
    if st.pt then pcall(function() local wt = HD.cancel(st.pt) wait(function() return api.undo.IsOperationComplete(wt) end) end) end
    error(r, 0)
  end
  return r
end
HD.lakeOpDo = function(a, st, bSplit, fnOp, fnFirst, fnLast, sName, p, np, f, nf)
  -- (looked for once nothing else is being made here)
  local n1 = HD.lakeExact(a[4])
  local n2 = not bSplit and HD.lakeExact(a[5]) or nil
  if not n1 or (not bSplit and (not n2 or n2 == n1)) then return "REFUSED|LAKEOP|no lake at " .. tostring(a[4]):sub(1, 40) .. (bSplit and "" or (" or " .. tostring(a[5]):sub(1, 40))) end
  local rem = gt:CreateLakeRemoveHighLevelChangeList(bSplit and n1 or { n1, n2 })
  local op
  if bSplit then op = fnOp(gt, n1) else op = fnOp(gt, n1, n2) end
  if rem == nil or op == nil then return "REFUSED|LAKEOP|no change list" end
  local h = prevCreateTer(ed)
  local teo = h:GetTerrainEditOperation()
  gt:SetTerrainEditOpGridRenderingEnabled(teo, false)
  if f then tGtPrev.SetTerrainEditOpCollisionFlags(gt, teo, table.unpack(f, 1, nf)) end
  fnFirst(gt, h, rem)
  tGtPrev[sName](gt, h, table.unpack(p, 1, np))
  fnLast(gt, h, op)
  local cl = h:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  local n = 0
  while (wt == nil or pt == nil) and n < 600 do coroutine.yield() n = n + 1 wt, pt = prevPreview(cl) end
  if pt == nil then return "REFUSED|LAKEOP|no preview" end
  st.pt = pt
  wait(function() return api.undo.IsOperationComplete(wt) end)
  local b = api.undo.CanCommitPreview(pt)
  n = 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    st.pt = nil
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return "REFUSED|LAKEOP|" .. tostring(b)
  end
  st.pt = nil
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  api.undo.Checkpoint({ sMode = "TerrainEditMode" })
  return "OK|LAKEOP"
end
-- LPRINT|the lakes of the sender (HD.lakes)
H.LPRINT = function(a)
  if #tostring(a[2]) > 20000 then return "REFUSED|LPRINT|too long" end
  acquire() wait(idle0)
  for _ = 1, 4 do coroutine.yield() end
  wait(idle0)
  local sMine = HD.lakes()
  if sMine == tostring(a[2] or "") then return "OK|LPRINT" end
  return "REFUSED|LPRINT|the lakes are not the same here|" .. sMine
end
-- LAKE|add|arguments of PreviewLakeAddition|auto paint      LAKE|del|filling point of each lake;...
-- LAKE|mod|what changes|filling point of each lake;...
-- LAKE|again|filling point of before|arguments of PreviewLakeAddition      the water of a tank whose wall was away for a moment. The game fills a tank that is
-- closed again by itself, with new water of another temperature, which it warms up by itself. Water that stands there is left alone: taken away to be made
-- again as it was, the tank stayed empty (3 of 3 in the real game, 29/12/2026).
HD.lakeProps = function(sAt) local ok, s = pcall(HD.lakeAsMsg, sAt) return ok and s and s:match("^LAKE|add|([^|]*)") or nil end
HD.waterBack = function(a)
  local sAt, sWant = tostring(a[3]), tostring(a[4])
  local n = 0
  while not HD.lakeNear(sAt) and n < 90 do coroutine.yield() n = n + 1 end
  wait(idle0)
  if HD.lakeNear(sAt) then prevCheckpoint({}) return "OK|LAKE" end
  return H.LAKE({ "LAKE", "add", sWant, "0" })
end
H.LAKE = function(a)
  if not tGtPrev.PreviewLakeAddition then return "REFUSED|LAKE|no water tool" end
  if a[2] == "again" then acquire() return HD.waterBack(a) end
  acquire() wait(idle0) strokeEnd()
  local cl
  if a[2] == "add" then
    local p, np = decList(a[3])
    -- the lake the local water tool shows, or has just placed, is worked out again when this is over: it came from the preview taken here
    if tLoc and tLoc.cl and tLake[tLoc.cl] and tLake[tLoc.cl]:sub(1, 9) == "LAKE|add|" then tLoc.sLake, tLoc.bLakeAgain, tLoc.nLake = tLake[tLoc.cl], true, nil end
    bLakeRemote = true
    local ptL
    local okL, r = pcall(function()
      -- one lake preview for the whole game: the one of the local water tool is dropped (the tool makes it again when it moves)
      tGtPrev.ResetPreviewLakeAddition(gt)
      tGtPrev.PreviewLakeAddition(gt, table.unpack(p, 1, np))
      local n = 0
      local fDone, fTheory = tGtPrev.IsPreviewLakeAdditionDone or gt.IsPreviewLakeAdditionDone, tGtPrev.IsPreviewLakeAdditionCommitableInTheory or gt.IsPreviewLakeAdditionCommitableInTheory
      while not fDone(gt) and n < 1800 do coroutine.yield() n = n + 1 end
      if not fDone(gt) or not fTheory(gt) then return "REFUSED|LAKE|no water can be put there (" .. n .. " frames)" end
      cl = tGtPrev.CreateLakeAddOperationFromLakePreview(gt, a[4] == "1")
      if cl == nil then return "REFUSED|LAKE|no change list" end
      local wt, pt = prevPreview(cl)
      n = 0
      while (wt == nil or pt == nil) and n < 600 do coroutine.yield() n = n + 1 wt, pt = prevPreview(cl) end
      if pt == nil then return "REFUSED|LAKE|no preview" end
      ptL = pt
      wait(function() return api.undo.IsOperationComplete(wt) end)
      local b = tUndoPrev.CanCommitPreview(pt)
      n = 0
      while b == nil and n < 300 do coroutine.yield() n = n + 1 b = tUndoPrev.CanCommitPreview(pt) end
      if not b or not (tGtPrev.IsPreviewLakeAdditionCommitableInPractice or gt.IsPreviewLakeAdditionCommitableInPractice)(gt) then
        ptL = nil
        wt = HD.cancel(pt)
        wait(function() return api.undo.IsOperationComplete(wt) end)
        return "REFUSED|LAKE|" .. tostring(b)
      end
      ptL = nil
      wt = prevCommit(pt)
      wait(function() return api.undo.IsOperationComplete(wt) end)
      return "OK|LAKE"
    end)
    if not okL and ptL then pcall(function() local wt = HD.cancel(ptL) wait(function() return api.undo.IsOperationComplete(wt) end) end) end
    pcall(tGtPrev.ResetPreviewLakeAddition, gt)
    bLakeRemote = false
    -- (a lake a local tool asked meanwhile, when a brush cut a lake in two: asked now, the tool is waiting for it)
    if tLakeLater then local t = tLakeLater tLakeLater = nil pcall(tGtPrev.PreviewLakeAddition, table.unpack(t, 1, t.n)) end
    if not okL then error(r, 0) end
    if r ~= "OK|LAKE" then return r end
  else
    local bMod = a[2] == "mod"
    if bMod and not tGtPrev.CreateLakeModifyOperation then return "REFUSED|LAKE|no lake panel" end
    local tSet = bMod and dec(a[3]) or nil
    for sAt in (tostring(a[bMod and 4 or 3]) .. ";"):gmatch("(.-);") do
      local id = lakeNear(sAt)
      if not id then return "REFUSED|LAKE|no lake at " .. sAt end
      if bMod then cl = tGtPrev.CreateLakeModifyOperation(gt, id, tSet, cl)
      elseif not cl then cl = tGtPrev.CreateLakeRemoveOperation(gt, id)
      else tGtPrev.AddLakeRemoveToChangeList(gt, cl, id) end
      if cl == nil then return "REFUSED|LAKE|no change list" end
    end
    if cl == nil then return "REFUSED|LAKE|no lake named" end
    local wt, pt = prevPreview(cl)
    local n = 0
    while (wt == nil or pt == nil) and n < 600 do coroutine.yield() n = n + 1 wt, pt = prevPreview(cl) end
    if pt == nil then return "REFUSED|LAKE|no preview" end
    wait(function() return api.undo.IsOperationComplete(wt) end)
    local b = tUndoPrev.CanCommitPreview(pt)
    n = 0
    while b == nil and n < 300 do coroutine.yield() n = n + 1 b = tUndoPrev.CanCommitPreview(pt) end
    if not b then
      wt = HD.cancel(pt)
      wait(function() return api.undo.IsOperationComplete(wt) end)
      return "REFUSED|LAKE|" .. tostring(b)
    end
    if a[2] == "remove" then HD.bNoPrice = true end
    wt = prevCommit(pt)
    HD.bNoPrice = nil
    wait(function() return api.undo.IsOperationComplete(wt) end)
  end
  if not a.bNoMark then prevCheckpoint({}) end   -- (one step with the lake that takes its place)
  return "OK|LAKE"
end
-- BARRIER|added posts|added panels|removed post ids|removed panel ids|added gates|removed gates   (ids are the sender's entity ids)
--   and, when there are any: |roofs|added pillars|removed pillars|changed pillars (old place, new data)
--   |changed posts|changed panels (old place, new data)|the habitats these numbers name (number=side and panel, or place#rank)
-- A gate ("attachable prop") is held by a panel, and it is the habitat itself for the game: a fence closed without its gate was no
-- habitat in the other games, and the whole zoo was sent each time one was built by hand (seen by hand with an aquarium, 25/12/2026).
local hb = api.world.GetWorldAPIs().habitatboundary
MPZ.Coop.tBoundaryMap = MPZ.Coop.tBoundaryMap or {}
MPZ.Coop.tFences = {}   -- entity ids of the posts and panels made in this session, in this game
-- FSEED|id,id,...   from the host, to a game that loads its zoo: the fences made since the session began. Whether a loaded zoo
-- keeps those numbers is not certain (setsync.lua saw objects that did not), so each one is only a place to look: it is kept if it is a fence
-- here, and a fence is only ever used when it stands where the message says.
MPZ.Coop.SendFences = function(k)
  local t = {}
  for e in pairs(MPZ.Coop.tFences) do if #t < 4000 then t[#t + 1] = tostring(e) end end
  if #t > 0 then N.send_to(k, "FSEED|" .. table.concat(t, ",")) end
end
H.FSEED = function(a)
  if not MPZ.sCoopPeer then return "REFUSED|FSEED|host" end
  local n = 0
  for s in tostring(a[2]):gmatch("%d+") do
    local e = math.tointeger(tonumber(s))
    local ok, bHit = pcall(hb.GetBoundaryObjectFromEntity, hb, e)
    if ok and bHit then MPZ.Coop.tFences[e] = e n = n + 1 end
  end
  return "OK|FSEED|" .. n
end
local tBMap = MPZ.Coop.tBoundaryMap
local function fenceAt(v, w) return v and w and math.abs(v:GetX() - w:GetX()) < 0.05 and math.abs(v:GetY() - w:GetY()) < 0.05 and math.abs(v:GetZ() - w:GetZ()) < 0.05 end
-- the fences at a place, with all that is joined to them: a fence that closes no habitat (its gate taken away, or loaded with the zoo
-- as it was) is in no list of the game, and nothing done to it was made in the other games
-- What is joined to a fence, from post to panel to post. The game has a function for it (GetAllConnectedBoundaryObjects, a double click with the
-- fence tool): for the panel that joined a free fence to a glass wall it raised an error that no pcall catches and that leaves the coroutine for
-- ever. The session was gone without a word, ten seconds later the host sent its zoo to everybody, eight times in nine minutes (27/12/2026).
-- tSeen: what was walked through already, by entity id. add is given everything found, and nothing is walked twice.
HD.joined = function(o, add, tSeen)
  local bAny, tTo, i = false, { o }, 1
  tSeen = tSeen or {}
  while tTo[i] and i <= 20000 do
    local x = tTo[i]
    i = i + 1
    local okD, d = pcall(function() return x:GetAllData() end)
    if okD and type(d) == "table" and d.nEntityID and not tSeen[d.nEntityID] then
      tSeen[d.nEntityID] = true
      if add(x) then bAny = true end
      if d.vBasePosStart then
        for _, k in ipairs({ "oStartControlPost", "oEndControlPost" }) do if d[k] ~= nil then tTo[#tTo + 1] = d[k] end end   -- (a panel can have lost one)
        if d.oAttachedProp and add(d.oAttachedProp) then bAny = true end
      elseif d.vPos and not d.sPropName then
        local okP, t = pcall(hb.GetPanelsConnectedToControlPost, hb, x)
        for _, q in ipairs(okP and type(t) == "table" and t or {}) do tTo[#tTo + 1] = q end
      end
    end
  end
  return bAny
end
-- ... and in place of that function of the game: "select everything joined to it" of the fence tool calls it for a panel that belongs to no habitat,
-- or to two, and the whole game stopped when it was called for a fence with a panel that has lost a post (seen 27/12/2026). One object, or a
-- selection; what comes back is a selection. Second result: whether every panel there has its two posts (the game's own function can be used then).
HD.joinedTo = function(o)
  local tSel, tFrom, tSeen, tHab = { tPanels = {}, tControlPosts = {}, tAttachableProps = {}, tRoofPillars = {}, tRoofs = {} }, { o }, {}, {}
  local bWhole = true
  if type(o) == "table" and not o.GetAllData then
    tFrom = {}
    for _, k in ipairs({ "tPanels", "tControlPosts", "tAttachableProps" }) do for x in pairs(o[k] or {}) do tFrom[#tFrom + 1] = x if k == "tAttachableProps" then tSel[k][x] = true end end end   -- (each with what is joined to it)
    for _, k in ipairs({ "tRoofPillars", "tRoofs" }) do for x, v in pairs(o[k] or {}) do tSel[k][x] = v end end
  end
  local function add(x)
    local d = x:GetAllData()
    local t = d.vBasePosStart and tSel.tPanels or not d.sPropName and d.vPos and tSel.tControlPosts   -- (no gates: as the game's own does)
    if d.vBasePosStart and not (HD.postIn(d.oStartControlPost) and HD.postIn(d.oEndControlPost)) then bWhole = false end
    if not t or t[x] then return false end
    t[x] = true
    for _, n in ipairs({ d.nLeftHabitatID or 0, d.nRightHabitatID or 0 }) do if n > 0 then tHab[n] = true end end
    return true
  end
  for _, x in ipairs(tFrom) do
    local d = x:GetAllData()
    HD.joined(d.sPropName and hb:GetPanelForAttachableProp(x) or x, add, tSeen)
  end
  for n in pairs(tHab) do   -- (the roof over it, and what holds it)
    local okH, t = pcall(hb.GetBoundaryObjectsForHabitat, hb, n)
    for _, k in ipairs({ "tRoofPillars", "tRoofs" }) do for x, v in pairs(okH and type(t) == "table" and t[k] or {}) do tSel[k][x] = v end end
  end
  return tSel, bWhole
end
if type(hb.GetAllConnectedBoundaryObjects) == "function" then
  tVolPrev["hb:GetAllConnectedBoundaryObjects"] = hb.GetAllConnectedBoundaryObjects
  local prev = hb.GetAllConnectedBoundaryObjects
  rawset(hb, "GetAllConnectedBoundaryObjects", function(self, o, ...)
    local t, bWhole = HD.joinedTo(o)
    if bWhole then return prev(self, o, ...) end
    L("a fence with a panel that has lost a post: selected without the game's own function")
    return t
  end)
end
-- The places a message about fences speaks of (its posts, the ends of its panels), as text: "x,y,z;x,y,z;..."
HD.fencePos = function(s)
  local t, n = {}, 0
  for x, y, z in tostring(s):gsub("v%w*Dir%w*=v[^;~|]*", ""):gmatch("(%-?%d[%d%.e%-]*),(%-?%d[%d%.e%-]*),(%-?%d[%d%.e%-]*)") do
    local a, b, c = tonumber(x), tonumber(y), tonumber(z)
    if a and b and c and math.abs(a) < 1e5 and math.abs(b) < 1e5 and math.abs(c) < 1e5 then
      local k = string.format("%.1f,%.1f,%.1f", a, b, c)
      if not t[k] and n < 400 then n = n + 1 t[k] = true t[n] = x .. "," .. y .. "," .. z end
    end
  end
  return table.concat(t, ";")
end
-- The posts and the panels at these places: { posts = { { o, d } }, panels = { ... } }
HD.fencesAt = function(sPos)
  local r, tSeen = { posts = {}, panels = {} }, {}
  local function add(o)
    local okD, d = pcall(function() return o:GetAllData() end)
    if not okD or type(d) ~= "table" or not d.nEntityID or tSeen[d.nEntityID] then return end
    tSeen[d.nEntityID] = true
    if d.vBasePosStart then r.panels[#r.panels + 1] = { o = o, d = d } elseif d.vPos and not d.sPropName then r.posts[#r.posts + 1] = { o = o, d = d } end
  end
  for sAt in tostring(sPos):gmatch("[^;]+") do
    local v = pv(sAt)
    for _, e in ipairs(v and SPA:CylinderQuery(v:PlusY(-1.5), v:PlusY(3), 0.6, SPA.Flag_HabitatBoundary, 0, 512) or {}) do
      local ok, bHit, oPanel, oPost = pcall(hb.GetBoundaryObjectFromEntity, hb, e)
      if ok and bHit and oPost and fenceAt(oPost:GetAllData().vPos, v) then
        add(oPost)
        for _, q in ipairs(hb:GetPanelsConnectedToControlPost(oPost) or {}) do add(q) end
      elseif ok and bHit and oPanel then
        local d = oPanel:GetAllData()
        if fenceAt(d.vBasePosStart, v) or fenceAt(d.vBasePosEnd, v) then add(oPanel) end
      end
    end
  end
  return r
end
-- WHO CHANGED WHICH FENCE LAST? Two players change the same piece within the same second: each game has made its own change first and the other's
-- after it, and they end up different. The host remembers the places of the last seconds, by player. When a change comes for a place that somebody
-- else has just changed, or could not be made as it was asked, the host tells how these places look in its zoo (FENCEFIX): everybody has the same
-- fence again at once, the host's. (who: 0 = the host itself, a number = that guest, "fix" = told how it looks)
HD.tFenceEdits = {}
HD.fenceEdit = function(who, sPos)
  if sPos == "" then return end
  local t = HD.tFenceEdits
  t[#t + 1] = { who = who, t = api.time.GetTotalTimeUnscaled(), s = sPos }
  if #t > 60 then table.remove(t, 1) end
end
HD.fenceClash = function(who, sPos)   -- somebody else was there in the last six seconds
  local now, tMine = api.time.GetTotalTimeUnscaled(), {}
  for x, y, z in sPos:gmatch("([^,;]+),([^,;]+),([^,;]+)") do tMine[#tMine + 1] = { tonumber(x), tonumber(y), tonumber(z) } end
  for _, e in ipairs(HD.tFenceEdits) do
    if e.who ~= who and now - e.t < 6 then
      for x, y, z in e.s:gmatch("([^,;]+),([^,;]+),([^,;]+)") do
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        for _, p in ipairs(tMine) do if math.abs(p[1] - x) < 0.15 and math.abs(p[2] - y) < 0.15 and math.abs(p[3] - z) < 0.15 then return e end end
      end
    end
  end
end
-- the host tells one guest, or all of them (k nil), how the fences at these places look
HD.nTruth = 0
HD.fenceAsk = function(k, sPos)
  if MPZ.sCoopPeer or sPos == "" then return end
  HD.nTruth = HD.nTruth + 1
  MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { s = "FENCETRUTH|" .. (k or "all") .. "|" .. sPos, k = 0 }
end
-- (what came back for a change of a fence, or for an undo that names one: called by the host for what a guest asked, with the answer)
HD.fenceAfter = function(k, a, res)
  if MPZ.sCoopPeer then return end
  local c = a[1]
  local sPos = (c == "BARRIER" or (c == "UNDO" or c == "REDO") and tostring(a[2]):find("^BARRIER")) and HD.fencePos(table.concat(a, "|")) or ""
  if sPos == "" then return end
  local bOdd, e = tostring(res):sub(1, 3) ~= "OK|" or tostring(res):find("|odd", 1, true) ~= nil, HD.fenceClash(k, sPos)
  HD.fenceEdit(k, sPos)
  if bOdd or e then
    L("fence: " .. (bOdd and "not as it was asked (" .. tostring(res):sub(1, 90) .. ")" or "somebody else changed it a moment ago (" .. tostring(e.who) .. ")") .. ", everybody is told how it looks here")
    HD.fenceAsk(nil, HD.fencePos(sPos .. (e and ";" .. e.s or "")))
  end
end
-- What the fence tool of this player has selected, after a change by somebody else: a post, a panel or a gate that is gone must not stay in its
-- hands. It made a new panel from it at the next frame, and the zoo then held a panel without a post, or the game stopped.
HD.fenceHand = function()
  local m = HD.mode()
  if type(m) ~= "table" or m.habitatBoundaryAPI == nil or type(m._SelectSingleOrMulti) ~= "function" or type(m._ConvertSelectionToMultiSelect) ~= "function" then return end
  local tSel, tNew, bGone, bAny = m:_ConvertSelectionToMultiSelect(), {}, false, false
  local tIs = {
    tPanels = function(o) return hb:IsCommittedPanel(o) end, tControlPosts = function(o) return hb:IsCommittedControlPost(o) end,
    tAttachableProps = function(o) return hb:GetPanelForAttachableProp(o) ~= nil end,
    tRoofPillars = function(o) local n = o:GetAllData().nEntityID return n ~= nil and (hb:GetBoundaryObjectFromEntity(n)) == true end,
    tRoofs = function(n) return hb:GetRoofHabitat(n) ~= nil end,
  }
  for k, t in pairs(tSel) do
    tNew[k] = {}
    for o, v in pairs(t) do
      local ok, b = pcall(tIs[k] or function() return true end, o)
      if ok and b then tNew[k][o] = v bAny = true else bGone = true end
    end
  end
  if not bGone then return end
  L("local tool: a piece of fence it had selected is gone, " .. (bAny and "the rest stays selected" or "nothing is selected any more"))
  local bWas = bRemote
  bRemote = false
  local ok, err = pcall(function()
    m.oCommitSelectedPost, m.oCommitSelectedPanel = nil, nil
    m.tQueuedEdits = {}
    if m._IsDragging and m:_IsDragging() and m.SetCategoryDefaultMode then m:SetCategoryDefaultMode() end
    m:_SelectSingleOrMulti(tNew)
  end)
  bRemote = bWas
  if ok then return true end
  L("local tool: its selection could not be changed: " .. tostring(err))
  pcall(function() require("Editors.Shared.BaseEditMode").SetNewMode("Select") end)
  return true
end
-- (placed while another player's change was being made, and then not possible any more: the others must not get it)
HD.fenceMade = function(tP, tQ, tDel)
  local ok, b = pcall(function()
    for _, o in ipairs(tP) do if not hb:IsCommittedControlPost(o) then return false end end
    for _, o in ipairs(tQ) do if not hb:IsCommittedPanel(o) then return false end end
    for _, o in ipairs(tDel) do if o:GetAllData().vBasePosStart then if hb:IsCommittedPanel(o) then return false end elseif hb:IsCommittedControlPost(o) then return false end end
    return true
  end)
  return not ok or b
end
-- ... and the change it was showing: one that names a post or a panel that is gone is never shown again
HD.fenceGone = function(cl)
  local rec = cl ~= nil and tOwner[cl]
  local b = rec and rec.bcl
  if not b then return false end
  local ok, bBad = pcall(function()
    local tMine = {}
    local function list(g) return b[g] and b[g](b) or {} end
    for _, o in pairs(list("GetAddedControlPosts")) do tMine[o] = true end
    for o, n in pairs(list("GetChangedNewControlPosts")) do tMine[n] = true if not hb:IsCommittedControlPost(o) then return true end end
    for _, o in pairs(list("GetRemovedControlPosts")) do if not hb:IsCommittedControlPost(o) then return true end end
    for _, o in pairs(list("GetRemovedPanels")) do if not hb:IsCommittedPanel(o) then return true end end
    local function ends(o) local d = o:GetAllData() for _, k in ipairs({ "oStartControlPost", "oEndControlPost" }) do if d[k] == nil or not tMine[d[k]] and not hb:IsCommittedControlPost(d[k]) then return true end end end
    for o, n in pairs(list("GetChangedPanels")) do if not hb:IsCommittedPanel(o) or ends(n) then return true end end
    for _, o in pairs(list("GetAddedPanels")) do if ends(o) then return true end end
    return false
  end)
  if not ok then L("local tool: the fence in hand can't be looked at: " .. tostring(bBad)) return false end
  return bBad
end
HD.fencesNear = function(v, add)
  local bAny, tWalked = false, {}
  for _, e in ipairs(SPA:CylinderQuery(v:PlusY(-1.5), v:PlusY(3), 0.6, SPA.Flag_HabitatBoundary, 0, 512) or {}) do
    local ok, bHit, oPanel, oPost, oProp, oPillar = pcall(hb.GetBoundaryObjectFromEntity, hb, e)
    local o = ok and bHit and (oPost or oPanel or oProp or oPillar)
    if o then
      if add(o) then bAny = true end
      if oPost or oPanel then
        if HD.joined(o, add, tWalked) then bAny = true end
      end
    end
  end
  return bAny
end
local function allFences()
  local tAll, tSeen = {}, {}
  local function add(o)
    local okD, d = pcall(function() return o:GetAllData() end)
    if okD and type(d) == "table" and d.nEntityID and not tSeen[d.nEntityID] then tSeen[d.nEntityID] = true tAll[#tAll + 1] = { o = o, d = d } return true end
  end
  local function addSelection(t) for _, x in pairs(type(t) == "table" and t or {}) do if type(x) == "table" then for o in pairs(x) do if type(o) ~= "number" and type(o) ~= "string" then add(o) end end end end end
  local WA = api.world.GetWorldAPIs()
  for _, h in ipairs(WA.habitat:GetHabitats() or {}) do pcall(function() addSelection(hb:GetBoundaryObjectsForHabitat(WA.habitat:GetHabitatIDFromEntityID(h))) end) end
  local tWalked = {}
  for _, e in pairs(MPZ.Coop.tFences) do
    local okE, bHit, oPanel, oPost = pcall(hb.GetBoundaryObjectFromEntity, hb, e)
    if okE and bHit and (oPost or oPanel) then HD.joined(oPost or oPanel, add, tWalked) end
  end
  tAll.add = add
  return tAll
end
MPZ.Coop.FencePanel = function(a, b)   -- the panel between these two places, { x, y, z } each
  local V = require("Vector3")
  local vA, vB = V:new(a[1], a[2], a[3]), V:new(b[1], b[2], b[3])
  for _, x in ipairs(allFences()) do
    local p, q = x.d.vBasePosStart, x.d.vBasePosEnd
    if p and (fenceAt(p, vA) and fenceAt(q, vB) or fenceAt(p, vB) and fenceAt(q, vA)) then return x.o end
  end
end
-- the colours of a panel or of a gate, as data() writes them ("fx", the type of the key, the key), put back in one table
HD.colours = function(t)
  local tFx, tK
  for k, c in pairs(t) do
    local sT, sKey = tostring(k):match("^fx([ns])(.+)$")
    if sT then tFx, tK = tFx or {}, tK or {} tK[#tK + 1] = k tFx[sT == "n" and (math.tointeger(tonumber(sKey)) or tonumber(sKey)) or sKey] = c end
  end
  if tFx then for _, k in ipairs(tK) do t[k] = nil end t.tFlexiColours = tFx end
end
-- the gate held by the panel between these two places
HD.gateOn = function(tAll, vA, vB)
  if not vA or not vB then return nil end
  local x, z, best, nBest = (vA:GetX() + vB:GetX()) / 2, (vA:GetZ() + vB:GetZ()) / 2, nil, 2
  for _, e in ipairs(tAll) do
    if e.d.sPropName and e.d.vPos then
      local d = math.sqrt((e.d.vPos:GetX() - x) ^ 2 + (e.d.vPos:GetZ() - z) ^ 2)
      if d < nBest then nBest, best = d, e.o end
    end
  end
  return best
end
-- A gate taken away. Its panel stays: the game's own function lets go of the gate there as well (taken out of the change list alone, the
-- game stopped when this was undone, 25/12/2026). Its panel goes too, or is made again: the change list says all of it.
HD.gateOff = function(hb, bcl, o, tGone)
  local p = hb:GetPanelForAttachableProp(o)
  local bPanel = p == nil
  for _, x in ipairs(tGone) do if x == p then bPanel = true end end
  if bPanel then bcl:RemoveAttachableProp(o) return end
  local d = o:GetAllData()
  hb:DeleteAttachableProp(o, HD.gateEdit(bcl, d.sPropName, d.vPos, d.vDir, p:GetAllData()))
end
-- what the fence tool gives the functions of the gates: the place, the way it faces, and the fence it stands in (q)
HD.gateEdit = function(bcl, sName, vPos, vDir, q)
  local V = require("Vector3")
  return { oHabitatBoundaryChangeList = bcl, vRayStart = vPos + V:new(0, 10, 0) - vDir * 10, vRayDir = (vDir * 10 + V:new(0, -10, 0)):Normalised(), vFacingDirection = vDir,
    nSmoothness = q.nSmoothness, nPanelMode = q.nPanelMode, nHeightAngleStart = q.nHeightAngleStart, nHeightAngleEnd = q.nHeightAngleEnd,
    nWindowCutDistFromBase = q.nWindowCutDistFromBase, nWindowCutDistFromTop = q.nWindowCutDistFromTop, nBoundaryExtraFlags = q.nBoundaryExtraFlags,
    nTopRelativeHeight = q.nWorldHeightStart - q.vBasePosStart:GetY(), nTopWorldHeight = q.nWorldHeightStart, bTopHeightWorldRelative = false,
    bBottomHeightWorldRelative = false, vPlacePoint = vPos, bUseHeightDeadZones = true, nDeadZoneRange = 0.5, bAlignMultiSelectHeights = false,
    sBoundaryType = q.sBoundaryType, sHabitatType = sName:find("^[Aa]quarium") and "Aquarium" or "Standard" }
end
-- A gate moved along its fence: the game changes its place without a word in the change list (seen 25/12/2026), which only tells the panels.
-- The game's own function moves it here as well, and what comes out must be the same panels.
HD.gateMoved = function(a, hb, bcl, tAll, at)
  local tNew, tP, tOut = {}, {}, {}
  if a[6] and a[6] ~= "" then for _, g in ipairs((decList(a[6]))) do tNew[g.nEntityID or 0] = true end end
  if not a[3] or a[3] == "" then return end
  tP = decList(a[3])
  if a[5] and a[5] ~= "" then for _, x in ipairs((decList(a[5]))) do local sA, sB = tostring(x):match("^Q([^>]+)>(.+)$") if sA then tOut[#tOut + 1] = { pv(sA), pv(sB) } end end end
  for _, t in ipairs(tP) do
    if t.idoAttachedProp and not tNew[t.idoAttachedProp] and t.vGate and t.vGateDir and HD.plainName(t.sGate) then
      for _, e in ipairs(tAll) do
        local p = e.d.sPropName == t.sGate and hb:GetPanelForAttachableProp(e.o)
        local d = p and p:GetAllData()
        local bHere = false
        for _, x in ipairs(d and tOut or {}) do if at(d.vBasePosStart, x[1]) and at(d.vBasePosEnd, x[2]) or at(d.vBasePosStart, x[2]) and at(d.vBasePosEnd, x[1]) then bHere = true end end
        if bHere and ((e.d.vPos - t.vGate):Length() > 0.05 or (e.d.vDir - t.vGateDir):Length() > 0.05) then
          HD.fenceKind(t.sBoundaryType)
          hb:PlaceAttachableProp(t.sGate, HD.gateEdit(bcl, t.sGate, t.vGate, t.vGateDir, t), e.o)
          for _, w in ipairs(tP) do
            local bSame = false
            for _, o in pairs(bcl:GetAddedPanels() or {}) do
              local q = o:GetAllData()
              if at(q.vBasePosStart, w.vBasePosStart) and at(q.vBasePosEnd, w.vBasePosEnd) or at(q.vBasePosStart, w.vBasePosEnd) and at(q.vBasePosEnd, w.vBasePosStart) then bSame = true end
            end
            if not bSame then error("the fence of a gate that was moved is not the same here") end
          end
          return true
        end
      end
    end
  end
end
-- A selection of fences moved with a gate in it: the change list tells the panels and the posts, not the gate (seen 25/12/2026: it stayed
-- where it was in the other games). The game's own function moves the same selection here, and the panels must come out the same.
HD.selMoved = function(a, hb, bcl, existing, at)
  if not a[13] or a[13] == "" or not a[12] or a[12] == "" then return end
  local V = require("Vector3")
  local function flat(v) return V:new(v:GetX(), 0, v:GetZ()) end
  local t, tP, vOff, q, nY = decList(a[13]), decList(a[12]), nil, nil, 0
  for i = 1, #t - 1, 2 do
    local n = t[i + 1]
    if type(t[i]) == "string" and type(n) == "table" and n.vGate and n.vBasePosStart and n.vBasePosEnd then
      local d = existing(t[i]):GetAllData()
      if d.oAttachedProp then
        local v = flat(n.vGate - d.oAttachedProp:GetAllData().vPos)
        if v:Length() > 0.03 then
          if vOff and (vOff - v):Length() > 0.02 then error("gates moved in a way this game cannot do again") end
          if type(n.nMoveY) == "number" and math.abs(n.nMoveY) < 1000 then nY = n.nMoveY end
          vOff, q = vOff or v, { d.oAttachedProp:GetAllData(), d }
        end
      end
    end
  end
  if not vOff then return end
  local function moved(v, w) return (flat(w - v) - vOff):Length() < 0.02 end
  local sel, nPosts = { tPanels = {}, tControlPosts = {}, tAttachableProps = {}, tRoofPillars = {}, tRoofs = {} }, 0
  for i = 1, #tP - 1, 2 do
    local n = tP[i + 1]
    if type(tP[i]) == "string" and type(n) == "table" and n.vPos and moved(pv(tP[i]:sub(2)), n.vPos) then sel.tControlPosts[existing(tP[i])] = true nPosts = nPosts + 1 end
  end
  if nPosts == 0 then return end   -- (the gate was not quite at the same place here: nothing was moved)
  for i = 1, #t - 1, 2 do
    local n = t[i + 1]
    if type(t[i]) ~= "string" or type(n) ~= "table" or not n.vBasePosStart or not n.vBasePosEnd then error("changed fence not understood") end
    local o = existing(t[i])
    local d = o:GetAllData()
    -- (the panels at the edge of the selection only follow one of their posts)
    if moved(d.vBasePosStart, n.vBasePosStart) and moved(d.vBasePosEnd, n.vBasePosEnd) or moved(d.vBasePosStart, n.vBasePosEnd) and moved(d.vBasePosEnd, n.vBasePosStart) then
      sel.tPanels[o] = true
      if d.oAttachedProp then sel.tAttachableProps[d.oAttachedProp] = true end
    end
  end
  hb:MultiSelectMove(sel, V:new(vOff:GetX(), nY, vOff:GetZ()), HD.gateEdit(bcl, q[1].sPropName, q[1].vPos, q[1].vDir, q[2]))
  -- what came out must be what the other player has: the panels, how high they are, the posts (a gate still tells its old place here)
  local tNow, tPosts = {}, {}
  for _, o in pairs(bcl:GetChangedPanels() or {}) do tNow[#tNow + 1] = o:GetAllData() end
  for _, o in pairs(bcl:GetChangedNewControlPosts() or {}) do tPosts[#tPosts + 1] = o:GetAllData() end
  local function near(x, y) return math.abs((x or 0) - (y or 0)) < 0.1 end
  for i = 1, #t - 1, 2 do
    local n, bSame = t[i + 1], false
    for _, d in ipairs(tNow) do
      if at(d.vBasePosStart, n.vBasePosStart) and at(d.vBasePosEnd, n.vBasePosEnd) and near(d.nWorldHeightStart, n.nWorldHeightStart) and near(d.nWorldHeightEnd, n.nWorldHeightEnd)
          or at(d.vBasePosStart, n.vBasePosEnd) and at(d.vBasePosEnd, n.vBasePosStart) and near(d.nWorldHeightStart, n.nWorldHeightEnd) and near(d.nWorldHeightEnd, n.nWorldHeightStart) then bSame = true break end
    end
    if not bSame then error("the fences moved with a gate are not the same here: " .. v3(n.vBasePosStart)) end
  end
  for i = 1, #tP - 1, 2 do
    local n, bSame = tP[i + 1], false
    for _, d in ipairs(tPosts) do if at(d.vPos, n.vPos) then bSame = true break end end
    -- (the posts beside the selection are only turned a little: one of them that is missing is not told)
    if not bSame and moved(pv(tP[i]:sub(2)), n.vPos) then error("the posts moved with a gate are not the same here") end
  end
  return true
end
-- that number for a new habitat, or another one when it is taken here
HD.freeHabitat = function(n, tNew)
  local H, tUsed, nMax = api.world.GetWorldAPIs().habitat, {}, n
  for _, h in pairs(H:GetHabitats() or {}) do local x = H:GetHabitatIDFromEntityID(h) if x then tUsed[x] = true if x > nMax then nMax = x end end end
  for _, x in pairs(tNew) do tUsed[x] = true if x > nMax then nMax = x end end
  return tUsed[n] and nMax + 1 or n
end
-- the habitat of that name; two games may round the same place differently in the last figure
HD.habitatAt = function(sKey)
  local WA = api.world.GetWorldAPIs()
  local e = MPZ.SetSync and MPZ.SetSync.Find(sKey)
  if e and WA.habitat:IsHabitat(e) then return e end
  local v, best, nBest = pv((tostring(sKey):gsub("#%d+$", ""))), nil, 0.05
  for _, h in pairs(WA.habitat:GetHabitats() or {}) do
    local ok, p = pcall(function() return WA.transform:CalculateWorldPosition(h) end)
    local d = ok and p and (p - v):Length() or 1
    if d < nBest then best, nBest = h, d end
  end
  if not best then error("no habitat at " .. tostring(sKey)) end
  return best
end
HD.plainName = function(s) return type(s) == "string" and #s < 80 and s:find("^[%w_]+$") ~= nil end
-- the kinds of fence of the game, from its own list: a kind it does not have must not reach it
HD.fenceKind = function(s)
  if s == nil then return end   -- (a post of its own has none)
  if not HD.tFenceKinds then
    local t = {}
    pcall(function()
      local D = api.database
      local ps = D.GetPreparedStatementInstance("HabitatBoundary", "GetSimulationData")
      D.BindComplete(ps) D.Step(ps)
      for _, r in ipairs(D.GetAllResults(ps, true, 0) or {}) do local n = type(r) == "table" and (r[1] or r.BoundaryType or r.Type) or r if type(n) == "string" then t[n] = true end end
      D.Reset(ps)
    end)
    HD.tFenceKinds = t
  end
  if not HD.plainName(s) or next(HD.tFenceKinds) and not HD.tFenceKinds[s] then error("a kind of fence this game does not have: " .. tostring(s)) end
end
HD.applyRoofs = function(a, hb, bcl)
  local WA = api.world.GetWorldAPIs()
  local function list(s) if not s or s == "" then return {} end return (decList(s)) end
  local function data(t)
    t.nEntityID = nil
    HD.colours(t)
    if not HD.plainName(t.sPillarType) or not t.vBasePos then error("a pillar without its place") end
    local o = hb:CreateNewRoofPillar(t)
    if not o then error("no such pillar") end
    return o
  end
  local function old(s) local o = type(s) == "string" and s:sub(1, 1) == "I" and HD.pillarAt(pv(s:sub(2))) if not o then error("no pillar at " .. tostring(s)) end return o end
  for _, t in ipairs(list(a[8])) do
    local e = HD.habitatAt(t.h)
    local nID, oRoof = WA.habitat:GetHabitatIDFromEntityID(e), hb:GetRoof(e)
    local d = {}
    for k, v in pairs(t) do if k:sub(1, 1) == "d" then d[k:sub(2)] = v end end
    HD.colours(d)
    if t.k == "R" then if oRoof ~= nil then bcl:RemoveRoof(nID) end
    elseif not HD.plainName(d.sRoofType) then error("a roof without its kind")
    elseif oRoof ~= nil then bcl:ChangeRoof(nID, d) else bcl:AddRoof(nID, d) end
  end
  for _, t in ipairs(list(a[9])) do bcl:AddRoofPillar(data(t)) end
  for _, s in ipairs(list(a[10])) do bcl:RemoveRoofPillar(old(s)) end
  local t = list(a[11])
  for i = 1, #t - 1, 2 do bcl:ChangeRoofPillar(old(t[i]), data(t[i + 1])) end
end
-- A panel that is to be replaced (a post put in its middle, another kind) and that somebody has moved or taken away meanwhile: what was to stand in
-- its place is not made. The panel taken away came back as two halves, or the halves stood beside the one that was moved, 27/12/2026.
-- tLost: the panels that are gone, "Qx,y,z>x,y,z", and by that name what each was to be changed into. The new panels that lead from one end of it to the other go, and the new posts only they use.
HD.notInstead = function(a, tLost)
  if (a[3] or "") == "" then return false end
  local tQ, bAny = {}, false
  for s in a[3]:gmatch("[^~]+") do local t = dec(s) if type(t) ~= "table" or not t.vBasePosStart or not t.vBasePosEnd then return false end tQ[#tQ + 1] = { s = s, p = t.vBasePosStart, q = t.vBasePosEnd } end
  for _, id in ipairs(tLost) do local t = tLost[id] if type(t) == "table" and t.vBasePosStart and t.vBasePosEnd then tQ[#tQ + 1] = { p = t.vBasePosStart, q = t.vBasePosEnd, bOut = true } end end
  for _, id in ipairs(tLost) do
    local sA, sB = tostring(id):match("^Q([^>]+)>(.+)$")
    local vA, vB = sA and pv(sA), sB and pv(sB)
    -- (each step along a panel not used yet, the way back kept with it)
    local tTo, tSeen, i = { vA and { v = vA } }, {}, 1
    while tTo[i] do
      local x = tTo[i]
      i = i + 1
      if fenceAt(x.v, vB) then
        while x.x do x.x.bOut, bAny = true, true x = x.from end
        break
      end
      for n, y in ipairs(tQ) do
        local w = not tSeen[n] and (fenceAt(y.p, x.v) and y.q or fenceAt(y.q, x.v) and y.p)
        if w then tSeen[n] = true tTo[#tTo + 1] = { v = w, x = y, from = x } end
      end
    end
  end
  if not bAny then return false end
  local tKeep, tP = {}, {}
  for _, y in ipairs(tQ) do if not y.bOut and y.s then tKeep[#tKeep + 1] = y.s end end
  for s in (a[2] or ""):gmatch("[^~]+") do
    local t, bOut, bIn = dec(s), false, false
    for _, y in ipairs(type(t) == "table" and t.vPos and tQ or {}) do if fenceAt(y.p, t.vPos) or fenceAt(y.q, t.vPos) then if y.bOut then bOut = true else bIn = true end end end
    if bIn or not bOut then tP[#tP + 1] = s end
  end
  a[2], a[3] = table.concat(tP, "~"), table.concat(tKeep, "~")
  return true
end
local function applyBarrier(a, bLocal)
  -- (a copy: the host passes the message it received on to the other guests, whole)
  local tMsg = a
  a = {} for k, v in pairs(tMsg) do a[k] = v end
  -- every post and panel that can be reached: those of the habitats, those made in this session, and what is joined to them
  local tAll
  local function all() tAll = tAll or allFences() return tAll end
  local at = fenceAt
  local function existing(id, vHint)
    if type(id) == "string" or vHint then
      local c, sA, sB = "P", nil, nil
      if type(id) == "string" then c, sA, sB = id:sub(1, 1), id:sub(2):match("^([^>]+)>?(.*)$") end
      local vA, vB = vHint or pv(sA), c == "Q" and pv(sB) or nil
      local function look()
        for _, x in ipairs(all()) do
          if (c == "P" and not x.d.sPropName or c == "A" and x.d.sPropName) and x.d.vPos and at(x.d.vPos, vA) then return x.o end
          if c == "Q" and x.d.vBasePosStart and (at(x.d.vBasePosStart, vA) and at(x.d.vBasePosEnd, vB) or at(x.d.vBasePosStart, vB) and at(x.d.vBasePosEnd, vA)) then return x.o end
        end
      end
      local o = look()
      if not o and vA and HD.fencesNear(vA, tAll.add) then o = look() end
      if o then return o end
      if type(id) == "string" or not bLocal then error("no fence at " .. (type(id) == "string" and id or v3(vHint))) end   -- never another one that happens to have that number
    end
    local bHit, oPanel, oPost = hb:GetBoundaryObjectFromEntity(tBMap[id] or id)
    if not bHit then error("no boundary object for id " .. tostring(id) .. " -> " .. tostring(tBMap[id])) end
    return oPost or oPanel
  end
  -- (what was taken back or built a moment ago is finished first, and nothing of it is still being shown when the fences are read)
  HD.stage("fence: the tool")
  if bLocal then wait(function() return not api.undo.IsPreviewingChangeList() end) else acquire() end
  HD.stage("fence: undo busy")
  wait(function() return not api.undo.IsBusy() end)
  HD.rest(8)
  if HD.tFenceLate then pcall(HD.fenceSettled, HD.tFenceLate) HD.tFenceLate = nil end
  HD.nFenceSeq = HD.nFenceSeq + 1
  HD.stage("fence: what it counts on")
  -- Everything the message speaks of is looked for before anything is begun: an error stopped the action between the beginning and the end of a
  -- change of the paths and fences, which was then left open in the game. What another player changed meanwhile is no error: what is to be
  -- taken away and is gone is gone; a post on which somebody has built since stays (it was taken away all the same: a panel stood in the zoo
  -- without its post, saved with it, and whoever touched that fence stopped the game, 27/12/2026); a post that is missing is made again with its
  -- panel. tOdd says so: the host then tells everybody how it looks (HD.fenceAfter).
  local tOdd, tDelP, tDelQ, tDelG, tIsGone, tNot = {}, {}, {}, {}, {}, {}
  local function there(id) local ok, o = pcall(existing, id) if ok and o then return o end tOdd[#tOdd + 1] = "gone already: " .. tostring(id) end
  local tLost = {}
  if a[5] and a[5] ~= "" then for _, id in ipairs((decList(a[5]))) do local o = there(id) if o then tDelQ[#tDelQ + 1] = o tIsGone[o] = true else tLost[#tLost + 1] = id end end end
  if a[7] and a[7] ~= "" then for _, id in ipairs((decList(a[7]))) do local o = there(id) if o then tDelG[#tDelG + 1] = o tIsGone[o] = true end end end
  if a[13] and a[13] ~= "" then
    local t = decList(a[13])
    for i = 1, #t - 1, 2 do if type(t[i]) == "string" then local o = there(t[i]) if o then tIsGone[o] = true else tNot[t[i]] = true tLost[#tLost + 1] = t[i] tLost[t[i]] = t[i + 1] end end end
  end
  if #tLost > 0 and HD.notInstead(a, tLost) then tOdd[#tOdd + 1] = "what was to stand in its place is not made" end
  if a[4] and a[4] ~= "" then
    for _, id in ipairs((decList(a[4]))) do
      local o = there(id)
      local bHeld = false
      for _, q in ipairs(o and hb:GetPanelsConnectedToControlPost(o) or {}) do if not tIsGone[q] then bHeld = true end end
      if bHeld then tOdd[#tOdd + 1] = "a post somebody has built on stays: " .. tostring(id) elseif o then tDelP[#tDelP + 1] = o tIsGone[o] = true end
    end
  end
  HD.stage("fence: hierarchy")
  local h = bLocal and ed:CreateUndoOperationsHierarchy() or prevCreate(ed)
  -- as the game's fence tool sets its hierarchy up (HabitatBoundaryEditMode._CreateChangeListHierarchy, _HandleLakesInLimbo)
  pcall(function() h:SetBoundaryEditPreviewModeModifyVolumes(true) end)
  h:SetPerformTerrainModificationsModifyVolumes(false)
  local top = h:GetTerrainEditOperation()
  ;(tGtPrev.SetTerrainEditOpCollisionFlags or gt.SetTerrainEditOpCollisionFlags)(gt, top, true, false, false, true, true, gt.CheckLakesMode_WhenTerrainCollisionEnabled, false)
  gt:SetTerrainEditOpGridRenderingEnabled(top, false)
  local bcl = h:GetHabitatBoundaryChangeList()
  -- the water a fence cuts off or joins is kept aside by the game while the fence is edited, as with the tool
  HD.stage("fence: water")
  local okLL, errLL = pcall(function()
    if hb:IsLakesInLimboEnabled() and not bcl:IsLakesInLimboEnabled() then
      bcl:SetLakesInLimboEnabled(true)
      gt:AddHabitatBoundaryLakesInLimboToChangeList(h)
    end
  end)
  if not okLL then L("fence: water kept aside -> " .. tostring(errLL)) end
  HD.stage("fence: block")
  h:BeginVolumeModificationsBlock()
  local tNew, tNewPanels, tNewProps, tHabNew, tHabGone, nChg = {}, {}, {}, {}, {}, 0
  local bMoved
  local okB, errB = pcall(function()
  -- a habitat that is there already keeps the number it has in this game (a gate moved, a visitor's way in put beside the first one)
  if a[14] and a[14] ~= "" then
    for _, x in ipairs((decList(a[14]))) do
      local n, sKey = tostring(x):match("^(%d+)=(.+)$")
      if not n then error("not a habitat: " .. tostring(x)) end
      n = math.tointeger(tonumber(n))
      if sKey:find("^[LR]Q") then
        -- (the panel it is named by may be gone by now: a gate put back in a fence somebody has taken away)
        local o, bLeft = there(sKey:sub(2)), sKey:sub(1, 1) == "L"
        local d = o and o:GetAllData()
        if not d then tHabGone[n] = true else
        if not at(d.vBasePosStart, pv(sKey:match("^..([^>]+)"))) then bLeft = not bLeft end   -- (the same panel, drawn the other way)
        tHabNew[n] = bLeft and d.nLeftHabitatID or not bLeft and d.nRightHabitatID or nil
        -- (the one a new gate makes: it has a number there already, none here)
        if not tHabNew[n] then
          if a[6] and a[6] ~= "" then tHabNew[n] = HD.freeHabitat(n, tHabNew)
          elseif a.bPlan then tHabGone[n] = true
          -- (the game works out by itself whose fence it is. Refused, the whole edit was missing in both guests' games for 77 s, until the fences were
          -- compared, 27/12/2026)
          else tHabGone[n] = true tOdd[#tOdd + 1] = "no habitat behind the panel " .. sKey end
        end
        end
      else
        local okH, e = pcall(HD.habitatAt, sKey)
        if okH then tHabNew[n] = api.world.GetWorldAPIs().habitat:GetHabitatIDFromEntityID(e) else tHabGone[n] = true tOdd[#tOdd + 1] = tostring(e) end
      end
    end
  end
  -- (made by the game's own function: not made a second time)
  bMoved = HD.gateMoved(a, hb, bcl, all(), fenceAt)
  if bMoved then tDelP, tDelQ = {}, {} a[2], a[3], a[4], a[5], a[12], a[13] = "", "", "", "", "", ""
  elseif HD.selMoved(a, hb, bcl, existing, fenceAt) then bMoved = true a[12], a[13] = "", "" end
  if a[6] and a[6] ~= "" then
    for _, t in ipairs((decList(a[6]))) do
      if not hb.CreateNewAttachableProp or not bcl.AddAttachableProp then error("no gates in this version of the game") end
      local id = t.nEntityID t.nEntityID = nil
      -- (a gate makes a habitat: the panel that holds it and the gate name it by the same number, one no habitat of this game has)
      if t.nHabitatID then
        if not tHabNew[t.nHabitatID] then tHabNew[t.nHabitatID] = HD.freeHabitat(t.nHabitatID, tHabNew) end
        t.nHabitatID = tHabNew[t.nHabitatID]
      end
      HD.colours(t)
      if not HD.plainName(t.sPropName) or not t.vPos or not t.vDir then error("a gate without its place") end
      local o = hb:CreateNewAttachableProp(t)   -- (its data at once: unlike a post or a panel, it cannot be filled afterwards)
      if not o then error("no such gate: " .. t.sPropName) end
      tNewProps[#tNewProps + 1] = { id = id, o = o }
    end
  end
  if a[2] ~= "" then
    for _, t in ipairs((decList(a[2]))) do
      local id = t.nEntityID t.nEntityID = nil
      HD.fenceKind(t.sBoundaryType)
      HD.colours(t)
      -- (somebody else has put one at that very place: that one is used)
      local o
      for _, x in ipairs(t.vPos and HD.fencesAt(v3(t.vPos)).posts or {}) do if not tIsGone[x.o] and at(x.d.vPos, t.vPos) then o = x.o end end
      if o then tOdd[#tOdd + 1] = "a post stands there already" else o = hb:CreateNewControlPost() o:FillData(t) bcl:AddControlPost(o) end
      tNew[#tNew + 1] = { id = id, o = o, v = t.vPos }
    end
  end
  -- posts changed where they stand: the panels are still given the post itself, not what it becomes
  HD.stage("fence: posts changed")
  local tChg = {}
  local function pairsOf(sList, fn) if sList and sList ~= "" then local t = decList(sList) for i = 1, #t - 1, 2 do if type(t[i]) ~= "string" or type(t[i + 1]) ~= "table" then error("changed fence not understood") end fn(t[i], t[i + 1]) end end end
  local tMoves, tOnto = {}, {}
  pairsOf(a[12], function(sOld) local okO, o = pcall(existing, sOld) if okO then tMoves[o] = true end end)
  -- (the post, or the panel, of somebody else that stands where one is going: there is only ever one at a place)
  local function postOn(v, o) for _, x in ipairs(v and HD.fencesAt(v3(v)).posts or {}) do if x.o ~= o and not tIsGone[x.o] and not tMoves[x.o] and at(x.d.vPos, v) then return x.o end end end
  local function panelOn(t, o)
    for _, x in ipairs(HD.fencesAt(v3(t.vBasePosStart)).panels) do
      local p, w = x.d.vBasePosStart, x.d.vBasePosEnd
      if x.o ~= o and not tIsGone[x.o] and (at(p, t.vBasePosStart) and at(w, t.vBasePosEnd) or at(p, t.vBasePosEnd) and at(w, t.vBasePosStart)) then return x.o end
    end
  end
  pairsOf(a[12], function(sOld, t)
    -- (the game turns the posts next to a change a little: one that is not here is no reason to refuse the fence)
    local okO, o = pcall(existing, sOld)
    if not okO then
      if not t.vPos or (t.vPos - pv(sOld:sub(2))):Length() > 0.02 then tOdd[#tOdd + 1] = "gone already: " .. tostring(sOld) end
      L("a changed post is not here: " .. tostring(sOld)) return
    end
    HD.fenceKind(t.sBoundaryType)
    local oOn = postOn(t.vPos, o)
    if oOn then   -- (its panels are given that post; it goes itself when it holds nothing any more)
      if t.nEntityID then tChg[t.nEntityID] = oOn end
      tOnto[#tOnto + 1] = o
      tOdd[#tOdd + 1] = "a post stands already where one was moved to"
      return
    end
    if t.nEntityID then tChg[t.nEntityID] = o end
    t.nEntityID = nil
    HD.colours(t) local n = hb:CreateNewControlPost() n:FillData(t) bcl:ChangeControlPost(o, n)
    -- (a panel somebody has joined to it since goes with it, as with the tool: it stayed behind, away from its post)
    local vWas = o:GetAllData().vPos
    if t.vPos and not at(vWas, t.vPos) then
      for _, q in ipairs(hb:GetPanelsConnectedToControlPost(o) or {}) do
        if not tIsGone[q] then
          local d = q:GetAllData()
          d.nEntityID = nil
          if d.oStartControlPost == o then d.vBasePosStart = t.vPos end
          if d.oEndControlPost == o then d.vBasePosEnd = t.vPos end
          local w = hb:CreateNewPanel() w:FillData(d) bcl:ChangePanel(q, w)
          tOdd[#tOdd + 1] = "a panel joined to it since moves too"
        end
      end
    end
  end)
  -- (the post of a panel; one that is not here any more is made again, from what the panel says of it)
  local function post(t, k, v, nHigh, vDir)
    local id = t["id" .. k]
    for _, p in ipairs(tNew) do if p.id == id and (id ~= nil or p.v and v and at(p.v, v)) then return p.o end end
    if id ~= nil and tChg[id] then return tChg[id] end
    local ok, o = pcall(existing, id, v)
    if ok and o and not tIsGone[o] then return o end
    if bLocal or not v or not nHigh then error(ok and "a post that goes" or o, 0) end
    o = hb:CreateNewControlPost()
    o:FillData({ vPos = v, nWorldHeight = nHigh, sBoundaryType = t.sBoundaryType, vDir = vDir or require("Vector3"):new(0, 0, 1) })
    bcl:AddControlPost(o)
    tNew[#tNew + 1] = { id = id, o = o, v = v }
    tOdd[#tOdd + 1] = "a post is made again at " .. v3(v)
    return o
  end
  local function ends(t) return post(t, "oStartControlPost", t.vBasePosStart, t.nWorldHeightStart, t.vDirStart), post(t, "oEndControlPost", t.vBasePosEnd, t.nWorldHeightEnd, t.vDirEnd) end
  HD.stage("fence: panels")
  local tGone, tHeld = {}, {}
  pairsOf(a[13], function(sOld, t)
    if tNot[sOld] then return end   -- (gone here)
    local o = existing(sOld)
    local d = o:GetAllData()
    if d.oAttachedProp and not tIsGone[d.oAttachedProp] then
      for _, p in ipairs(tNewProps) do if p.id == t.idoAttachedProp and t.idoAttachedProp ~= nil then tOdd[#tOdd + 1] = "it has a gate already" return end end
    end
    tGone[#tGone + 1] = o
    -- (its gate and the habitats on its two sides, when it still has them, are the ones it has in this game)
    if t.idoAttachedProp then
      t.oAttachedProp = d.oAttachedProp
      for _, p in ipairs(tNewProps) do if p.id == t.idoAttachedProp then t.oAttachedProp, p.bUsed = p.o, true end end
    elseif d.oAttachedProp and not tIsGone[d.oAttachedProp] then   -- (somebody has put a gate in it since: a gate without its panel would stay behind)
      t.oAttachedProp = d.oAttachedProp
      tOdd[#tOdd + 1] = "it has a gate by now"
    end
    t.nEntityID, t.idoAttachedProp, t.sGate, t.vGate, t.vGateDir, t.nMoveY = nil, nil, nil, nil, nil, nil
    if t.nLeftHabitatID then t.nLeftHabitatID = tHabNew[t.nLeftHabitatID] or d.nLeftHabitatID end
    if t.nRightHabitatID then t.nRightHabitatID = tHabNew[t.nRightHabitatID] or d.nRightHabitatID end
    t.oStartControlPost, t.oEndControlPost = ends(t)
    t.idoStartControlPost, t.idoEndControlPost = nil, nil
    if panelOn(t, o) then
      tDelQ[#tDelQ + 1] = o
      tOdd[#tOdd + 1] = "a panel stands already where one was moved to"
      return
    end
    HD.colours(t)
    HD.fenceKind(t.sBoundaryType)
    local n = hb:CreateNewPanel() n:FillData(t) bcl:ChangePanel(o, n)
    nChg = nChg + 1
  end)
  if a[3] ~= "" then
    for _, t in ipairs((decList(a[3]))) do
      local id = t.nEntityID t.nEntityID = nil
      t.oStartControlPost, t.oEndControlPost = ends(t)
      -- (two players who close the same gap at the same moment: one panel, not two in each other)
      if panelOn(t) then tOdd[#tOdd + 1] = "a panel stands there already" else
      t.idoStartControlPost, t.idoEndControlPost = nil, nil
      -- (a habitat that is gone here: its number may be another one's by now)
      for _, k in ipairs({ "nLeftHabitatID", "nRightHabitatID" }) do local n = t[k] or -1 if tHabNew[n] then t[k] = tHabNew[n] elseif tHabGone[n] then t[k] = nil end end
      if t.idoAttachedProp then
        for _, p in ipairs(tNewProps) do if p.id == t.idoAttachedProp then t.oAttachedProp, p.bUsed = p.o, true end end
        -- (a panel changed under a gate that stays: the gate standing between its two ends)
        if not t.oAttachedProp then t.oAttachedProp = HD.gateOn(all(), t.vBasePosStart, t.vBasePosEnd) end
        if not t.oAttachedProp then error("no gate for a panel") end
        tHeld[t.oAttachedProp] = true
        t.idoAttachedProp = nil
      end
      t.sGate, t.vGate, t.vGateDir, t.nMoveY = nil, nil, nil, nil
      HD.colours(t)
      HD.fenceKind(t.sBoundaryType)
      local o = hb:CreateNewPanel() o:FillData(t) bcl:AddPanel(o)
      tNewPanels[#tNewPanels + 1] = { id = id, o = o }
      end
    end
  end
  for i = #tNewProps, 1, -1 do   -- (after the panel that holds it; without one it is not made)
    if tNewProps[i].bUsed or bMoved then bcl:AddAttachableProp(tNewProps[i].o) else tOdd[#tOdd + 1] = "a gate without its panel" table.remove(tNewProps, i) end
  end
  HD.stage("fence: what goes")
  local function gone(o) local n = o:GetAllData().nEntityID if n then MPZ.Coop.tFences[n] = nil end return o end
  for _, o in ipairs(tDelQ) do
    local g = not bMoved and o:GetAllData().oAttachedProp
    if g and not tIsGone[g] and not tHeld[g] then   -- (put in it by somebody else since: it goes with its panel)
      tIsGone[g] = true
      tDelG[#tDelG + 1] = g
      tOdd[#tOdd + 1] = "its gate goes too"
    end
    gone(o) tGone[#tGone + 1] = o bcl:RemovePanel(o)
  end
  for _, o in ipairs(tOnto) do
    local bHeld = false
    for _, q in ipairs(hb:GetPanelsConnectedToControlPost(o) or {}) do if not tIsGone[q] then bHeld = true end end
    if not bHeld then tDelP[#tDelP + 1] = o end
  end
  for _, o in ipairs(tDelP) do bcl:RemoveControlPost(gone(o)) end
  for _, o in ipairs(tDelG) do HD.gateOff(hb, bcl, o, tGone) end
  if a.fnEdit then a.fnEdit(bcl, hb, all) end   -- (the tests: what the tool of the game does)
  -- (as the tool of the game does before it shows its change)
  if (a.fnEdit or bMoved or #tNewProps > 0) and bcl.RefreshAdjacentPosts then bcl:RefreshAdjacentPosts() end
  if a[8] and #a[8] + #(a[9] or "") + #(a[10] or "") + #(a[11] or "") > 0 then HD.applyRoofs(a, hb, bcl) end
  end)
  HD.stage("fence: end of block")
  h:EndVolumeModificationsBlock()   -- (whatever happened: a block left open is the game's)
  if not okB then error(errB, 0) end
  if #tOdd > 0 then L("fence: " .. table.concat(tOdd, "; "):sub(1, 400)) end
  if #tOdd > 0 and not bcl:HasChanges() then return "OK|BARRIER|SAME|odd" end
  local fPreview, fCommit = bLocal and undo.PreviewChangeList or prevPreview, bLocal and undo.CommitPreview or prevCommit
  if bLocal then wait(function() return not api.undo.IsPreviewingChangeList() end) else acquire() end
  HD.stage("fence: preview")
  local cl = h:GetFullUndoChangeList()
  local wt, pt = fPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = fPreview(cl) end
  HD.stage("fence: preview being made")
  wait(function() return api.undo.IsOperationComplete(wt) end)
  HD.rest()
  HD.stage("fence: may it be made")
  hb:AddCashDeltaOperation(bcl, false)
  h:SetPerformTerrainModificationsModifyVolumes(true)
  local b, n = api.undo.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    local sR = HD.whyNot and HD.whyNot(pt) or "?"
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return "REFUSED|BARRIER|" .. tostring(b) .. " " .. sR
  end
  HD.stage("fence: commit")
  wt = fCommit(pt)
  HD.stage("fence: being made")
  wait(function() return api.undo.IsOperationComplete(wt) end)
  HD.stage("fence: checkpoint")
  api.undo.Checkpoint({})
  coroutine.yield()
  HD.stage("fence: numbers")
  for _, l in ipairs({ tNew, tNewPanels }) do for _, p in ipairs(l) do
    local n = p.o:GetAllData().nEntityID
    if n then MPZ.Coop.tFences[n] = n end
    if p.id then tBMap[p.id] = n end   -- (the tests name them)
  end end
  HD.stage("fence: done")
  return "OK|BARRIER|posts=" .. #tNew .. " panels=" .. #tNewPanels .. " gates=" .. #tNewProps .. " changed=" .. nChg .. (#tOdd > 0 and "|odd" or "")
end
H.BARRIER = function(a) return applyBarrier(a, false) end
-- FENCETRUTH|slot or "all"|places    (never sent: the host asks itself, HD.fenceAsk)
H.FENCETRUTH = function(a)
  if MPZ.sCoopPeer or nFrom ~= 0 or HD.nTruth <= 0 then return "OK|FENCETRUTH" end
  HD.nTruth = HD.nTruth - 1
  acquire()
  wait(function() return not api.undo.IsBusy() end)
  local tPos = {}
  for x in tostring(a[3]):gmatch("[^;]+") do tPos[#tPos + 1] = x end
  for i = 1, #tPos, 60 do
    local sPos = table.concat(tPos, ";", i, math.min(#tPos, i + 59))
    local s = HD.fenceTruth(sPos)
    if a[2] == "all" then for _, k in ipairs(peers()) do HD.toPeer(k, s) end else HD.toPeer(tonumber(a[2]), s) end
    HD.fenceEdit("fix", sPos)
  end
  return "OK|FENCETRUTH"
end
-- How the fences look at these places, as the message below. (tMore, tNot: the change is still being shown: these are in the zoo, whatever the game finds
-- there; those are not yet)
HD.fenceTruth = function(sPos, tMore, tNot)
  local x, t, tLone, tIn = HD.fencesAt(sPos), {}, {}, {}
  local function is(o, k) return not (tNot and tNot[o]) and (tNot == nil or hb[k] == nil or hb[k](hb, o) ~= false) end
  for _, l in ipairs({ x.panels, x.posts }) do for _, p in ipairs(l) do tIn[p.d.nEntityID] = true end end
  for _, o in ipairs(tMore or {}) do
    local d = o:GetAllData()
    if d.nEntityID and not tIn[d.nEntityID] then
      tIn[d.nEntityID] = true
      if d.vBasePosStart then x.panels[#x.panels + 1] = { o = o, d = d } elseif d.vPos and not d.sPropName then x.posts[#x.posts + 1] = { o = o, d = d } end
    end
  end
  local tHeld = {}
  for _, p in ipairs(x.panels) do if is(p.o, "IsCommittedPanel") then
    t[#t + 1] = HD.fenceText(p.o, p.d)
    for _, q in pairs({ p.d.vBasePosStart, p.d.vBasePosEnd }) do tHeld[#tHeld + 1] = q end
  end end
  for _, p in ipairs(x.posts) do if is(p.o, "IsCommittedControlPost") then
    local b = false
    for _, v in ipairs(tHeld) do if fenceAt(v, p.d.vPos) then b = true break end end
    if not b then tLone[#tLone + 1] = HD.fenceData(p.o, p.d.nEntityID) end
  end end
  return "FENCEFIX|" .. table.concat(t, "\30") .. "||" .. sPos .. "|" .. table.concat(tLone, "~") .. "|" .. HD.habitatsIn(t, x.panels)
end
-- Which habitats do the numbers in these texts of panels and gates name? A number is not the same habitat in every game, and a gate made again for a
-- habitat that is there got a new number: refused (an aquarium with its gate beside the post that was moved, 27/12/2026). As the 14th field of BARRIER:
-- "number=side and a panel of it that is not in tTouched", or its place. Only the habitats that are there now.
HD.habitatsIn = function(tText, tTouched)
  local tNum, tR, tHab, tBad = {}, {}, HD.habitatNames(), {}
  for _, s in ipairs(tText) do for _, sKey in ipairs({ "nHabitatID", "nLeftHabitatID", "nRightHabitatID" }) do for n in s:gmatch("%f[%a]" .. sKey .. "=[in](%d+)") do tNum[math.tointeger(tonumber(n)) or 0] = true end end end
  local function key(d) local sA, sB = v3(d.vBasePosStart), v3(d.vBasePosEnd) return sA < sB and sA .. sB or sB .. sA end
  for _, p in ipairs(tTouched) do tBad[key(p.d)] = true end
  for n in pairs(tNum) do if n > 0 and tHab[n] then
    local sName
    local ok, t = pcall(hb.GetBoundaryObjectsForHabitat, hb, n)
    for o in pairs(ok and type(t) == "table" and t.tPanels or {}) do
      local d = o:GetAllData()
      if not sName and (d.nLeftHabitatID == n) ~= (d.nRightHabitatID == n) and not tBad[key(d)] then sName = (d.nLeftHabitatID == n and "L" or "R") .. "Q" .. v3(d.vBasePosStart) .. ">" .. v3(d.vBasePosEnd) end
    end
    tR[#tR + 1] = enc(string.format("%d", n) .. "=" .. (sName or tHab[n]))
  end end
  table.sort(tR)
  return table.concat(tR, "~")
end
-- This player's own change of a fence: how its places look before it, and after it. An undo with others' steps on top goes from one to the other (HD.goTo).
HD.fenceBefore = function(tP, tQ, tA, b)
  local tAt, tMore, tNot = {}, {}, {}
  local function at(o, bIn)
    local d = o:GetAllData()
    for _, v in pairs({ d.vPos or false, d.vBasePosStart or false, d.vBasePosEnd or false }) do if v and not d.sPropName then tAt[#tAt + 1] = v3(v) end end
    if bIn then tMore[#tMore + 1] = o else tNot[o] = true end
  end
  for _, l in ipairs({ tP, tQ, tA }) do for _, o in ipairs(l) do at(o) end end
  for _, g in ipairs({ "GetRemovedControlPosts", "GetRemovedPanels", "GetRemovedAttachableProps" }) do for _, o in pairs(b[g] and b[g](b) or {}) do at(o, true) end end
  for _, g in ipairs({ "GetChangedNewControlPosts", "GetChangedPanels" }) do for o, n in pairs(b[g] and b[g](b) or {}) do at(o, true) at(n) end end
  local sPos = HD.fencePos(table.concat(tAt, ";"))
  local okW, tW = pcall(HD.lakesBy, sPos)
  return { pos = sPos, b = HD.fenceTruth(sPos, tMore, tNot), tWater = okW and { b = tW } or nil }
end
HD.fenceNow = function(F, sMsg)
  local tAt = {} for x in F.pos:gmatch("[^;]+") do tAt[#tAt + 1] = pv(x) end
  if #tAt >= 400 then return end
  local a = {} for x in (sMsg .. "|"):gmatch("(.-)|") do a[#a + 1] = x end
  for _, i in ipairs({ 2, 3 }) do   -- (what was made stands where it was shown, or its place was not looked at before)
    for x in ((a[i] or "") .. "~"):gmatch("(.-)~") do
      local d = x ~= "" and dec(x)
      for _, v in pairs(type(d) == "table" and { d.vPos or false, d.vBasePosStart or false, d.vBasePosEnd or false } or {}) do
        local b = not v
        for _, w in ipairs(b and {} or tAt) do if fenceAt(v, w) then b = true break end end
        if not b then return end
      end
    end
  end
  F.a, F.nSeq, F.t = HD.fenceTruth(F.pos), HD.nFenceSeq, api.time.GetTotalTimeUnscaled()
  HD.tFenceLate = F
end
-- The game settles the posts next to it a moment later: looked at once more, unless a fence was changed since (counted by applyBarrier and by each own change)
HD.nFenceSeq = 0
HD.fenceSettled = function(F)
  if not (F.a and F.nSeq == HD.nFenceSeq) then return end
  F.a = HD.fenceTruth(F.pos)
  local okW, tW = pcall(HD.lakesBy, F.pos)
  if okW then F.tWater = F.tWater or {} F.tWater.a = tW end
end
HD.fenceTick = function()
  local F = HD.tFenceLate
  if not F or api.time.GetTotalTimeUnscaled() - F.t < 1.5 then return end
  HD.tFenceLate = nil
  if not api.undo.IsPreviewingChangeList() and not api.undo.IsBusy() then pcall(HD.fenceSettled, F) end   -- (else when it is taken back)
end
HD.split = function(s) local a = {} for x in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = x end return a end
-- FENCEFIX|panels||places|posts alone      the host puts the fences of a guest right at these places (HD.fenceAsk). A panel: its two posts, itself
-- and its gate as data() writes them, "\30" between two panels and "\29" inside one. Whatever else stands there goes, the panels, gates and
-- posts there are these.
HD.fenceText = function(o, d)
  local p, q, g = d.oStartControlPost, d.oEndControlPost, d.oAttachedProp
  return table.concat({ p and HD.fenceData(p, p:GetAllData().nEntityID) or "", q and HD.fenceData(q, q:GetAllData().nEntityID) or "",
    HD.fenceData(o, d.nEntityID), g and HD.fenceData(g, g:GetAllData().nEntityID) or "" }, "\29")
end
-- is it the same panel, or post: how high, which kind, how curved, its colours (nothing of what differs from game to game: numbers, wear, habitats)
HD.fenceSame = function(x, y)
  local bTurned = x.vBasePosStart and not fenceAt(x.vBasePosStart, y.vBasePosStart)
  local tNo = { nEntityID = true, nRandomUVLengthOffset = true, nDurability = true, nMaxDurability = true, nLeftHabitatID = true, nRightHabitatID = true, nHabitatID = true, nMoveY = true, bHabitatWall = true,
    vBasePosStart = true, vBasePosEnd = true, vGate = true, vGateDir = true, sGate = true, vDir = true }
  local function other(k) if not bTurned then return k end if k:find("Start$") then return (k:gsub("Start$", "End")) end return (k:gsub("End$", "Start")) end
  for _, t in ipairs({ { x, y }, { y, x } }) do
    for k, v in pairs(t[1]) do
      if not tNo[k] and not k:find("^ido") then
        local w = t[2][other(k)]
        if type(v) == "number" then if type(w) ~= "number" or math.abs(math.abs(v) - math.abs(w)) > 0.02 then return false end
        elseif type(v) == "vector3" then if type(w) ~= "vector3" or not k:find("^vDir") and not fenceAt(v, w) or k:find("^vDir") and not bTurned and (tonumber(x.nSmoothness) or 0) > 0 and (v - w):Length() > 0.05 then return false end
        elseif v ~= w then return false end
      end
    end
  end
  return true
end
-- PANELS THAT HAVE LOST A POST, saved in a zoo played with an older version: whoever changed a fence joined to one of them stopped the game, the
-- game's own fence tool too (27/12/2026). The host looks for them once a minute, when nothing else is going on, and makes them again with a post at each end. A message like any
-- other fence, passed on to the guests: every other way tried in the game (the panel changed, deleted by the game's own function, or the posts next
-- to it worked out again) stopped it.
-- (in the zoo where it happened the panel still names its post, one that is not in the zoo any more: only a loaded zoo has none)
HD.postIn = function(o)
  if o == nil then return false end
  if type(hb.IsCommittedControlPost) ~= "function" then return true end
  local ok, b = pcall(hb.IsCommittedControlPost, hb, o)
  return not ok or b ~= false
end
HD.brokenFences = function()
  local V, r, tSeen = require("Vector3"), {}, {}
  for _, e in ipairs(SPA:CylinderQuery(V:new(0, -200, 0), V:new(0, 500, 0), 3000, SPA.Flag_HabitatBoundary, 0, 65536) or {}) do
    local ok, bHit, o = pcall(hb.GetBoundaryObjectFromEntity, hb, e)
    if ok and bHit and o then
      local d = o:GetAllData()
      if d.vBasePosStart and d.nEntityID and not tSeen[d.nEntityID] then
        tSeen[d.nEntityID] = true
        if not HD.postIn(d.oStartControlPost) or not HD.postIn(d.oEndControlPost) then r[#r + 1] = { o = o, d = d } end
      end
    end
  end
  return r
end
HD.mendTick = function()
  local now = api.time.GetTotalTimeUnscaled()
  if now < (HD.tMend or 0) or MPZ.sCoopPeer or HD.bSettling or api.undo.IsPreviewingChangeList() or api.undo.IsBusy() then return end
  local K = MPZ.Link
  if K and K.sRole and (K.sState ~= "idle" or K.bHold or K.bQuiet) or MPZ.bFrozen then return end
  HD.tMend = now + 60
  if #HD.brokenFences() > 0 then MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = 0, s = "FENCEMEND" } end
end
-- Before the zoo is saved for a guest: a fence that has lost a post is made whole first. It was in the file, and put right some seconds after the guest had
-- loaded it: the game of a guest that deleted this fence in between stopped (real game, 29/12/2026). -> true: wait. Asked every frame until it says no.
HD.mendFirst = function()
  local m = HD.tMendFirst
  if not m then
    if #HD.brokenFences() == 0 then return false end
    HD.tMendFirst = { t = api.time.GetTotalTimeUnscaled() }
    L("fences: put right before the zoo is saved")
    MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = 0, s = "FENCEMEND" }
    return true
  end
  if m.bDone or api.time.GetTotalTimeUnscaled() - m.t > 10 then
    if not m.bDone then L("fences: not put right in time, the zoo is saved as it is") end
    HD.tMendFirst = nil
    return false
  end
  return true
end
H.FENCEMEND = function()
  local ok, r = pcall(HD.mend)
  if HD.tMendFirst then HD.tMendFirst.bDone = true end
  if not ok then error(r, 0) end
  return r
end
HD.mend = function()
  if MPZ.sCoopPeer or nFrom ~= 0 then return "REFUSED|FENCEMEND" end
  local t = HD.brokenFences()
  local tPosts, tPanels, tOld, tAt, nNew = {}, {}, {}, {}, 0
  local function postAt(v)
    for _, x in ipairs(HD.fencesAt(v3(v)).posts) do if fenceAt(x.d.vPos, v) then return x.d.nEntityID end end
  end
  for _, x in ipairs(t) do
    local d = x.d
    local s = HD.fenceData(x.o, nil)
    for _, k in ipairs({ "Start", "End" }) do
      if not HD.postIn(d["o" .. k .. "ControlPost"]) then
        s = s:gsub("ido" .. k .. "ControlPost=[^;]*;?", "")
        local v = d["vBasePos" .. k]
        local sAt = v3(v)
        if not tAt[sAt] then
          tAt[sAt] = postAt(v)
          if not tAt[sAt] then
            nNew = nNew + 1
            tAt[sAt] = -900000 - nNew   -- (a number no fence of the game has: the panels name their new post by it)
            tPosts[#tPosts + 1] = enc({ nEntityID = tAt[sAt], vPos = v, vDir = d["vDir" .. k], nWorldHeight = d["nWorldHeight" .. k], sBoundaryType = d.sBoundaryType })
          end
        end
        s = s:gsub(";$", "") .. ";ido" .. k .. "ControlPost=i" .. string.format("%d", tAt[sAt])
      end
    end
    tPanels[#tPanels + 1] = s
    tOld[#tOld + 1] = enc("Q" .. v3(d.vBasePosStart) .. ">" .. v3(d.vBasePosEnd))
  end
  if #tPanels == 0 then return "OK|FENCEMEND|0" end
  local sMsg = "BARRIER|" .. table.concat(tPosts, "~") .. "|" .. table.concat(tPanels, "~") .. "||" .. table.concat(tOld, "~") .. "||"
  L("fences: " .. #tPanels .. " panel(s) without a post are made again: " .. sMsg)
  local a = {} for x in (sMsg .. "|"):gmatch("(.-)|") do a[#a + 1] = x end
  HD.nWho = -1   -- (a change of its own, which no undo takes back)
  local ok, r = pcall(applyBarrier, a, false)
  HD.nWho = nil
  local bDone = ok and tostring(r):sub(1, 3) == "OK|"
  if not bDone then HD.tMend = api.time.GetTotalTimeUnscaled() + 600 end   -- (not tried again and again)
  if not ok then error(r, 0) end
  if bDone then HD.nHist0 = 0 HD.step("?BARRIER") out(sMsg) end
  return (tostring(r):gsub("|BARRIER", "|FENCEMEND", 1))
end
HD.fencePlan = function(a)   -- the change that makes it so (nil: it is), or false: not understood
  local tAll = allFences()
  local tAtPos = HD.fencesAt(a[4] or "")
  for _, l in ipairs({ tAtPos.posts, tAtPos.panels }) do for _, x in ipairs(l) do tAll.add(x.o) if x.d.oAttachedProp then tAll.add(x.d.oAttachedProp) end end end
  local function postAt(v) for _, x in ipairs(tAll) do if not x.d.sPropName and x.d.vPos and fenceAt(x.d.vPos, v) then return x end end end
  -- (the post at that end of a panel that has both: there it is, wherever its own place says. A post beside a fence that was undone settles a little)
  local function endPost(x, v)
    local o = x and (fenceAt(x.d.vBasePosStart, v) and x.d.oStartControlPost or x.d.oEndControlPost)
    return o and { o = o, d = o:GetAllData() } or nil
  end
  -- (two posts can stand in one place: it is as it should be when one of them is)
  local function samePost(v, d) for _, x in ipairs(tAll) do if not x.d.sPropName and x.d.vPos and fenceAt(x.d.vPos, v) and HD.fenceSame(dec(HD.fenceData(x.o, x.d.nEntityID)), d) then return true end end end
  local tGone = {}
  local function panelAt(vA, vB) for _, x in ipairs(tAll) do local p, q = x.d.vBasePosStart, x.d.vBasePosEnd if p and not tGone[x.d.nEntityID] and (fenceAt(p, vA) and fenceAt(q, vB) or fenceAt(p, vB) and fenceAt(q, vA)) then return x end end end
  local tP, tQ, tG, tRemP, tRemQ, tRemG, tChP, tChQ, tSeen, tEnds, tKeep, tLoose = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
  local function away(x, bGate)
    tGone[x.d.nEntityID] = true
    tRemQ[#tRemQ + 1] = enc("Q" .. v3(x.d.vBasePosStart) .. ">" .. v3(x.d.vBasePosEnd))
    if bGate then tRemG[#tRemG + 1] = enc("A" .. v3(x.d.oAttachedProp:GetAllData().vPos)) end
    tLoose[#tLoose + 1], tLoose[#tLoose + 2] = x.d.vBasePosStart, x.d.vBasePosEnd
    for _, p in pairs({ x.d.oStartControlPost, x.d.oEndControlPost }) do tAll.add(p) for _, q in ipairs(hb:GetPanelsConnectedToControlPost(p) or {}) do tAll.add(q) end end
  end
  local tItems = {}
  for sItem in ((a[2] or "") .. "\30"):gmatch("(.-)\30") do
    local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    if b[3] then
      local q = dec(b[3])
      if type(q) ~= "table" or not q.vBasePosStart or not q.vBasePosEnd then return false end
      tItems[#tItems + 1] = { b = b, q = q }
      local x = panelAt(q.vBasePosStart, q.vBasePosEnd)
      if x then tKeep[x.d.nEntityID] = true end
    end
  end
  for _, x in ipairs(tAtPos.panels) do if not tKeep[x.d.nEntityID] and not tGone[x.d.nEntityID] then away(x, x.d.oAttachedProp ~= nil) end end
  for _, it in ipairs(tItems) do
    local b, q = it.b, it.q
    local x = panelAt(q.vBasePosStart, q.vBasePosEnd)
    if x and not (HD.postIn(x.d.oStartControlPost) and HD.postIn(x.d.oEndControlPost)) then away(x, x.d.oAttachedProp ~= nil) x = nil end   -- (a panel that lost a post is made again)
    local bGate, g = (b[4] or "") ~= "", x and x.d.oAttachedProp
    for i, v in ipairs({ q.vBasePosStart, q.vBasePosEnd }) do
      tEnds[#tEnds + 1] = v
      local p = postAt(v)
      if not p then
        p = endPost(x, v)
        if p then L("fence: the post of a panel at " .. v3(v) .. " stands at " .. v3(p.d.vPos)) tSeen[v3(v)] = true end
      end
      if not tSeen[v3(v)] and (b[i] or "") ~= "" then
        tSeen[v3(v)] = true
        if not p then tP[#tP + 1] = b[i]
        elseif x and not samePost(v, dec(b[i])) then tChP[#tChP + 1] = enc("P" .. v3(p.d.vPos)) .. "~" .. b[i] end
      end
    end
    if not x then
      tQ[#tQ + 1] = b[3]
      if bGate then tG[#tG + 1] = b[4] end
    else
      local h = bGate and dec(b[4])
      local dG = g and g:GetAllData()
      local bSameGate = not bGate and not g or bGate and g and type(h) == "table" and h.sPropName == dG.sPropName and h.vPos and fenceAt(h.vPos, dG.vPos)
      if not bSameGate then
        if g then tRemG[#tRemG + 1] = enc("A" .. v3(dG.vPos)) end
        if bGate then tG[#tG + 1] = b[4] end
      end
      if not bSameGate or not HD.fenceSame(dec(HD.fenceData(x.o, x.d.nEntityID)), q) then tChQ[#tChQ + 1] = enc("Q" .. v3(x.d.vBasePosStart) .. ">" .. v3(x.d.vBasePosEnd)) .. "~" .. b[3] end
    end
  end
  -- a post alone, at the host: here too
  for sPost in ((a[5] or "") .. "~"):gmatch("(.-)~") do
    local d = sPost ~= "" and dec(sPost)
    if type(d) == "table" and d.vPos then tEnds[#tEnds + 1] = d.vPos if not postAt(d.vPos) then tP[#tP + 1] = sPost end end
  end
  -- (a post that no panel uses any more goes with its panels)
  for _, x in ipairs(tAtPos.posts) do tLoose[#tLoose + 1] = x.d.vPos end
  for _, v in ipairs(tLoose) do
    local bUsed, sAt = false, v3(v)
    for _, w in ipairs(tEnds) do if fenceAt(w, v) then bUsed = true end end
    for _, x in ipairs(tAll) do if x.d.vBasePosStart and not tGone[x.d.nEntityID] and (fenceAt(x.d.vBasePosStart, v) or fenceAt(x.d.vBasePosEnd, v)) then bUsed = true break end end
    local p = not bUsed and postAt(v)
    if p and not tSeen["x" .. sAt] then tSeen["x" .. sAt] = true tRemP[#tRemP + 1] = enc("P" .. v3(p.d.vPos)) end
  end
  if #tQ + #tRemQ + #tChQ + #tP + #tRemP + #tRemG + #tG + #tChP == 0 then return nil end
  L("fence put right: " .. #tP .. "/" .. #tQ .. "/" .. #tG .. " posts, panels, gates made, " .. #tRemP .. "/" .. #tRemQ .. "/" .. #tRemG .. " taken away, " .. #tChP .. "/" .. #tChQ .. " changed")
  for i = 1, math.min(#tP, 4) do local d = dec(tP[i]) L("  a post is missing at " .. (type(d) == "table" and d.vPos and v3(d.vPos) or "?")) end
  local t = { "BARRIER", table.concat(tP, "~"), table.concat(tQ, "~"), table.concat(tRemP, "~"), table.concat(tRemQ, "~"), table.concat(tG, "~"), table.concat(tRemG, "~") }
  -- (the habitats: as the other game named them, or this player's own numbers of before, by where they are now)
  local tText = {} for _, l in ipairs({ tQ, tG, tChQ }) do for _, x in ipairs(l) do tText[#tText + 1] = x end end
  local sHab = a.bOwn and HD.habitatsIn(tText, tAtPos.panels) or not a.bOwn and a[6] or ""
  if #tChP + #tChQ > 0 or #tText > 0 and sHab ~= "" then for i = 8, 11 do t[i] = "" end t[12], t[13], t[14] = table.concat(tChP, "~"), table.concat(tChQ, "~"), sHab end
  t.bPlan = true
  return t
end
-- The wall of a tank put back while water stands at it: the game refuses it (bDisruptsLakePlacement, an aquarium, 27/12/2026), with the lake taken away
-- first it allows it, and once the tank is closed the water is there again by itself. fAct(message) -> true, answer: does it, and tells the others or not.
HD.lakesBy = function(sPos)   -- the lakes at these places: where they are filled from, and the message that makes each again
  local tId, r, n = {}, {}, 0
  for x in tostring(sPos):gmatch("[^;]+") do
    n = n + 1
    local v = n <= 400 and pv(x)
    for y = -3, 9, 3 do
      local ok, t = pcall(function() return v and gt:FindLakesWithSphereCheck(v:PlusY(y), 2.5) end)
      for _, id in pairs(ok and type(t) == "table" and t or {}) do
        if not tId[id] then
          tId[id] = true
          local sAt = v3(gt:GetLakeFillPoint(id))
          local okM, sM = pcall(HD.lakeAsMsg, sAt)
          r[#r + 1] = { sAt = sAt, sMsg = okM and sM or nil }
        end
      end
    end
  end
  return r
end
HD.fenceDry = function(sPos, sWhy, fBarrier, fAct)   -- a fence was refused with sWhy: again without the water -> its answer (then HD.lakesBack)
  local function wet(s) return tostring(s):find("bDisruptsLakePlacement=%s*true") ~= nil end
  if not wet(sWhy) then return false, sWhy end
  local tAll = HD.lakesBy(sPos)
  if #tAll == 0 then return false, sWhy end
  -- (never taken away when it can't be given back. One after the other, the tanks first: an open lake beside the fences is seldom in their way, and
  -- the game does not always allow it again, 127,1,-346 on 29/12/2026)
  for i, x in ipairs(tAll) do
    if not x.sMsg then L("fence: the water there can't be described, it stays") return false, sWhy end
    local ok, id = pcall(function() return gt:GetAquariumFromLake(HD.lakeNear(x.sAt)) end)
    x.nOrder = (ok and id ~= nil and 0 or 1000) + i
  end
  table.sort(tAll, function(x, y) return x.nOrder < y.nOrder end)
  -- (told to the others only once the fence is made. Refused all the same, the game takes these steps back: where a wall is open no water can be made
  -- again, and the tank stayed empty with the message that nothing had changed, 2 of 2 in the real game, 29/12/2026)
  local t, tTell, ok, r = {}, {}, false, sWhy
  for i, x in ipairs(tAll) do
    if not wet(r) then break end
    L("fence: water " .. i .. " of " .. #tAll .. " in the way, taken away for it: " .. x.sAt)
    local bMade, fTell = fAct("LAKE|remove|" .. x.sAt, true)
    if not bMade then break end
    t[#t + 1], tTell[#tTell + 1] = x, fTell
    HD.fDryTell = function() for _, f in ipairs(tTell) do f() end end
    ok, r = fBarrier()
    wait(idle0)
    if ok then break end
  end
  HD.fDryTell = nil
  if not ok then
    local bBack = true
    for _ = 1, #t do bBack = HD.lastAway() and bBack wait(idle0) end
    if #t > 0 then L("fence: refused without the water too, which comes back -> " .. tostring(bBack) .. ": " .. tostring(r):sub(1, 200)) end
    return false, r
  end
  HD.tLakeOwed = HD.tLakeOwed or {}
  for _, x in ipairs(t) do table.insert(HD.tLakeOwed, x) end
  -- (the game fills a tank that is closed again a few frames later)
  local n = 0
  local function missing() local m = 0 for _, x in ipairs(t) do if not HD.lakeNear(x.sAt) then m = m + 1 end end return m end
  while n < 90 and missing() > 0 do coroutine.yield() n = n + 1 end
  wait(idle0)
  L("fence: made without the water, " .. (missing() == 0 and "which was back after " .. n .. " frame(s)" or missing() .. " of " .. #t .. " not back yet"))
  return ok, r
end
-- Once all the fences stand: water that is missing. tWant: the lakes there were when the fences last stood like that, if known; else those taken away.
HD.lakesBack = function(fAct, tWant)
  local t, tHas = {}, {}
  for _, l in ipairs({ tWant or {}, HD.tLakeOwed or {} }) do for _, x in ipairs(l) do if not tHas[x.sAt] then tHas[x.sAt] = true t[#t + 1] = x end end end
  HD.tLakeOwed = nil
  if #t == 0 then return end
  wait(idle0)
  local n = 0
  local function missing() for _, x in ipairs(t) do if not HD.lakeNear(x.sAt) then return true end end end
  while n < 90 and missing() do coroutine.yield() n = n + 1 end
  for _, x in ipairs(t) do
    local sWant = x.sMsg and x.sMsg:match("^LAKE|add|([^|]*)")
    if sWant and not HD.lakeNear(x.sAt) then
      local okL, rL = fAct("LAKE|again|" .. x.sAt .. "|" .. sWant)
      L("fence: the water at " .. x.sAt .. " is made again -> " .. tostring(rL))
      if not okL then
        HD.lakesAsk()
        if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Annuler : l'eau d'un bassin n'a pas pu être remise.", "Undo: the game did not allow the water of one lake again.", true) end
      end
    end
  end
end
H.FENCEFIX = function(a)
  local t = HD.fencePlan(a)
  if not t then return t == nil and "OK|FENCEFIX|0" or "REFUSED|FENCEFIX|not understood" end
  local function go() local r = tostring(applyBarrier(t, false)) return r:sub(1, 3) == "OK|", r end
  local ok, r = go()
  local function act(s, bHold) local x = tostring(H.LAKE(HD.split(s))) return x:sub(1, 3) == "OK|", not bHold and x or nil end
  if not ok then ok, r = HD.fenceDry(a[4], r, go, act) HD.lakesBack(act) end
  return (r:gsub("|BARRIER", "|FENCEFIX", 1))
end
HD.applyBarrier = applyBarrier
-- PNAME|part|G or P|name: the name a player gives to a building (a group of parts, told by one of its parts) or to one object
do
  local W = api.world.GetWorldAPIs()
  local g, s = W.scenery_group, W.scenery
  local function tell(id, sKind, sName)
    if type(id) ~= "number" or type(sName) ~= "string" then return end
    if known(id) or HD.sentNow(id) then out("PNAME|" .. pid(id) .. "|" .. sKind .. "|" .. sName:gsub("[|%c]", "/"):sub(1, 200))
    else L("NOT SENT: the name of part " .. tostring(id)) end
  end
  local function hook(o, k, f)
    local okF, prev = pcall(function() return o[k] end)
    if not okF or type(prev) ~= "function" then return end
    if pcall(rawset, o, k, function(self, id, sName, ...)
      if not bRemote then local ok, err = pcall(f, id, sName) if not ok then L("name not told: " .. tostring(err)) end end
      return prev(self, id, sName, ...)
    end) then HD.tRide[#HD.tRide + 1] = { o, k, prev } end
    return prev
  end
  local fnG = hook(g, "SetGroupName", function(id, sName)
    local n
    for _, m in pairs(g:GetGroupMembers(id) or {}) do if type(m) == "number" and exists(m) and (not n or m < n) then n = m end end
    tell(n, "G", sName)
  end)
  local fnP = hook(s, "OverridePropName", function(id, sName) tell(id, "P", sName) end)
  H.PNAME = function(a)
    local id = tonumber(a[2])
    if not exists(id) then return "REFUSED|PNAME|missing" end
    if a[3] == "G" then
      id = g:TryGetBuildingGroupForPart(id)
      if not id or not fnG then return "REFUSED|PNAME|no building" end
      fnG(g, id, a[4] or "")
    elseif a[3] == "P" and fnP then fnP(s, id, a[4] or "")
    else return "REFUSED|PNAME" end
    return "OK|PNAME"
  end
end
-- test helper: plays a barrier message as if the local player had built it (so that it gets sent)
MPZ.Coop.LocalBarrier = function(sMsg, fnEdit)
  local a = { fnEdit = fnEdit } for part in (sMsg .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
  local co = coroutine.create(function() return applyBarrier(a, true) end)
  -- (at the moment of the game's own tools: from a task, a fence changed that way left the game waiting for ever, 25/12/2026)
  HD.atTools(function()
    while true do
      local ok, r = coroutine.resume(co)
      if coroutine.status(co) == "dead" then L("local barrier -> " .. tostring(ok) .. " " .. tostring(r)) break end
      if coroutine.yield() or bStop then break end
    end
  end)
end
-- test helper: applies a message here only, as if the peer had sent it (never call a handler straight from the console: it yields)
-- Done at the moment of the frame when the game runs its own editing tools, not from a task. The game rebuilds what it draws of
-- the paths in other threads, and its tools change them at a moment when those are not reading: a change made from a task
-- stopped the game now and then while drawing (five reports with the same trace, 25/12/2026: ways in and out of a station, a
-- path painted with a railing). The tools are run by an object of the zoo (ModeHelper:Advance of the edit mode): what is given
-- here goes on just after them. When that object is not run (no zoo yet, or a game that changed), the task does it, as before.
HD.tAt, HD.nToolBeat = {}, nil
-- What a change of a fence is doing: the session once stopped in the middle of one without a word (27/12/2026), and nothing told where.
HD.stage = function(sStep) HD.sMark, HD.nMark = sStep, MPZ.nTicks if MPZ.bMarkAll then L("mark " .. sStep) end end
MPZ.Coop.Stuck = function()
  local t = {}
  for i, o in ipairs(HD.tAt) do
    local okT, sT = pcall(function() return debug.traceback(o.co) end)
    t[#t + 1] = i .. " " .. coroutine.status(o.co) .. " last step " .. tostring(o.nLast) .. (okT and " " .. tostring(sT):gsub("%s+", " "):sub(1, 700) or "")
  end
  return "tick " .. tostring(MPZ.nTicks) .. ", tools " .. tostring(HD.nToolBeat) .. ", at " .. tostring(HD.sMark) .. " since " .. tostring(HD.nMark) .. "; " .. table.concat(t, "; ")
end
-- An error inside the game can leave our coroutine without coming back to it: it stays "normal", is never gone on with, and nothing is received
-- any more. The session goes on with a new one: the action is answered as failed, and what it was to do is compared with the host (HD.uncovered).
HD.lost = function(o)
  o.bLost = true
  for i = #HD.tAt, 1, -1 do if HD.tAt[i] == o then table.remove(HD.tAt, i) end end
  L("the game left a task of the session in the middle, at " .. tostring(HD.sMark) .. (o == HD.oPump and ": the session goes on with a new one" or ""))
  if o ~= HD.oPump or bStop then return end
  bRemote = false
  HD.bAgainPump = true
  local _, q = HD.atTools(HD.pump)
  HD.oPump = q
end
HD.toolStep = function(o)
  if coroutine.status(o.co) == "normal" and o.nLast and MPZ.nTicks - o.nLast > 30 and not o.bLost then HD.lost(o) return end
  if HD.bLeaving and not bStop or o.nLast == MPZ.nTicks or coroutine.status(o.co) ~= "suspended" then return end
  o.nLast = MPZ.nTicks
  local ok, err = coroutine.resume(o.co)
  if not ok then L("a task of the session ended: " .. tostring(err)) end
end
HD.toolBeat = function()
  HD.nToolBeat = MPZ.nTicks
  for i = #HD.tAt, 1, -1 do
    local o = HD.tAt[i]
    if o and coroutine.status(o.co) == "dead" then table.remove(HD.tAt, i) end
  end
  for _, o in ipairs({ table.unpack(HD.tAt) }) do HD.toolStep(o) end
end
HD.hookTools = function()
  local BE = require("Editors.Shared.BaseEditMode")
  local h = api.world.GetWorldAPIs().ModeHelperComponent:GetModeHelper(BE.GetModeHelperEntity())
  if type(h) ~= "table" or type(h.Advance) ~= "function" then L("the editing tools of the game are not found: the changes of the others are made from a task") return end
  local prev, own = h.Advance, rawget(h, "Advance")
  local fn = function(self, ...)
    -- (the game is being left without this session being told: DarwinWorld.OnUnload lets the tools end. Nothing more is changed)
    if self.bDeactivating then HD.bLeaving = true return prev(self, ...) end
    prev(self, ...)
    if not bStop and not MPZ.bTaskPhase then pcall(HD.toolBeat) end   -- (bTaskPhase: tests, to compare)
  end
  rawset(h, "Advance", fn)
  HD.nToolBeat = MPZ.nTicks   -- (so that nothing is made from the task before the tools ran once)
  HD.unhookTools = function() if rawget(h, "Advance") == fn then rawset(h, "Advance", own) end end
end
-- fn yields with coroutine.yield() once a frame; it gets true when the zoo is being left
HD.atTools = function(fn)
  local o = { co = coroutine.create(fn) }
  HD.tAt[#HD.tAt + 1] = o
  local h = api.task.Spawn(function()
    while coroutine.status(o.co) ~= "dead" and not o.bLost do
      -- (a frame is one or two ticks: boot.lua)
      if bStop or not HD.nToolBeat or MPZ.nTicks - HD.nToolBeat > 8 then
        if not bStop and not HD.bLeaving then
          tStats.nTaskStep = (tStats.nTaskStep or 0) + 1
          if tStats.nTaskStep == 1 then L("the editing tools do not run: the changes of the others are made from a task meanwhile") end
        end
        HD.toolStep(o)
      end
      if api.task.YieldFrame() then
        if coroutine.status(o.co) == "suspended" then coroutine.resume(o.co, true) end
        return
      end
    end
  end)
  MPZ.tTasks[#MPZ.tTasks + 1] = h
  return h, o
end
MPZ.Coop.AtTools = HD.atTools
do local ok, err = pcall(HD.hookTools) if not ok then L("editing tools: " .. tostring(err)) end end
MPZ.Coop.Local = function(sMsg)
  local a = {} for part in (sMsg .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
  local h = H[a[1]]
  if not h then return "unknown " .. tostring(a[1]) end
  local co = coroutine.create(function() local ok, r = pcall(h, a) release() if not ok then error(r, 0) end return r end)
  HD.atTools(function()
    while true do
      local bPrev = bRemote
      bRemote = true
      local ok, r = coroutine.resume(co)
      bRemote = bPrev
      if coroutine.status(co) == "dead" then L("local -> " .. tostring(ok) .. " " .. tostring(r)) break end
      if coroutine.yield() or bStop then break end
    end
  end)
  return "queued"
end
-- On the way to the planet hub. A change of another player still being made while the zoo went into the background was finished in the wrong place:
-- its preview stayed open in the zoo for ever, and from then on this game refused everything the others built (27/12/2026, a guest who left for the
-- hub in the middle of another player's brush stroke). The game waits for its own tools to close before it shows the hub; it waits here for that
-- change too, twenty seconds at most, and nothing new is begun (MPZ.nGoing). The same for the way to the main menu and for a zoo that is saved first.
HD.nGoMost = 20
HD.away = function() return MPZ.bFrozen == true or MPZ.Link ~= nil and MPZ.Link.InHub ~= nil and MPZ.Link.InHub() == true end
HD.hookGoing = function()
  local SA = require("Windows.SaveAgent")
  local prev = SA.WaitForEditorsToClose
  if type(prev) ~= "function" then L("the way to the hub is not found: a change being made then is stopped instead") return end
  local fn = function(self, ...)
    local r = prev(self, ...)
    if bStop or not (MPZ.Link and MPZ.Link.sRole) then return r end
    MPZ.nGoing = api.time.GetTotalTimeUnscaled()
    local t0, nStill = MPZ.nGoing, 0
    while not bStop and nStill < 3 and api.time.GetTotalTimeUnscaled() - t0 < HD.nGoMost do
      nStill = (MPZ.Coop.bBusy or HD.tBat or api.undo.IsBusy() or tUndoPrev.IsPreviewingChangeList()) and 0 or nStill + 1
      MPZ.nGoing = api.time.GetTotalTimeUnscaled()
      coroutine.yield()
    end
    if nStill < 3 then L("a change is still being made after " .. HD.nGoMost .. " s: the zoo goes into the background all the same")
    elseif MPZ.nGoing - t0 > 0.5 then L(string.format("the hub waited %.1f s for a change being made", MPZ.nGoing - t0)) end
    return r
  end
  rawset(SA, "WaitForEditorsToClose", fn)
  HD.unhookGoing = function() if rawget(SA, "WaitForEditorsToClose") == fn then rawset(SA, "WaitForEditorsToClose", prev) end MPZ.nGoing = nil end
end
do local ok, err = pcall(HD.hookGoing) if not ok then L("the way to the hub: " .. tostring(err)) end end
-- never start an undo/redo while the undo system is busy: doing so crashed the game (20/12/2026)
local function idle() return not api.undo.IsBusy() and not api.undo.IsPreviewingChangeList() end
-- TRAINS|N or S|ride|how many, or how fast
H.TRAINS = function(a)
  acquire()   -- (a ride this player holds is put back first: it is found by its place)
  local sK, v = tostring(a[2]), tonumber(a[4])
  local prev, e = HD.trainPrev[sK], MPZ.SetSync and MPZ.SetSync.RideAt(tostring(a[3]))
  if not prev or not v or v ~= v or math.abs(v) > 1000 or not e then return "REFUSED|TRAINS|" .. (e and "value" or "no such ride") end
  local tr, holder = api.world.GetWorldAPIs().track, api.track.GetTrackHolder(e)
  if not holder then return "REFUSED|TRAINS|no track" end
  local nMin, nMax
  if sK == "N" then v = math.floor(v) nMin, nMax = tr:GetMinMaxTrains(holder) else local _ _, nMin, nMax = tr:GetPoweredTrainsSpeed_Current_Min_Max(holder) end
  if not nMin or not nMax or v < nMin - 0.001 or v > nMax + 0.001 then return "REFUSED|TRAINS|out of range" end
  local clh = newHier()
  prev(tr, clh, holder, v)
  return (commit(clh) and "OK" or "REFUSED") .. "|TRAINS|" .. sK
end
-- the track of a ride (trackmsg.lua)
for sK, sF in pairs({ TRACK = "Track", RIDE = "Ride", RIDEDEL = "Remove", RIDEMOVE = "Move", GATE = "Gate", RIDECOL = "Colour", RPRINT = "Same", RFIX = "Fix" }) do
  H[sK] = function(a)
    if not MPZ.TrackMsg then return "REFUSED|" .. sK .. "|no track module" end
    -- (both games found the other's track wrong: the host's stays)
    if sK == "RFIX" and not MPZ.sCoopPeer and HD.fixOut(nFrom, a[2]) then return "REFUSED|RFIX|the host's first" end
    if sK == "RFIX" then
      -- (this player went on with this track since the change it refused: the other game has not seen that yet. Its pieces would go for nothing)
      local sR = HD.rideId(a[2])
      local nMine, nRef = HD.tRideMine[sR] or 0, HD.tRideRef[sR]
      HD.tRideRef[sR] = nMine
      if nRef and nMine ~= nRef then return "REFUSED|RFIX|later|" .. tostring(a[2]) end
      acquire() wait(idle)
      local okD, bD = pcall(MPZ.TrackMsg.FixDone, a)
      if okD and bD then return "OK|RFIX" end   -- (the same already: the editor of this player stays open)
      -- (its preview goes back to the editor before it is closed: held here, the editor waited for it, and this for the editor)
      release()
      if not HD.leaveTrack(tostring(a[2])) then return "REFUSED|RFIX|a tool holds this ride|" .. tostring(a[2]) end
      if (HD.tRideMine[sR] or 0) ~= nMine then HD.tRideRef[sR] = HD.tRideMine[sR] return "REFUSED|RFIX|later|" .. tostring(a[2]) end   -- (a last piece went down as it closed)
    end
    if (sK == "TRACK" or sK == "RIDEDEL" or sK == "RIDEMOVE") and not HD.leaveTrack(tostring(a[2])) then return "REFUSED|" .. sK .. "|a tool holds this ride" end
    if sK ~= "RPRINT" then HD.rideDone(sK ~= "GATE" and sK ~= "RIDE" and a[2] or nil) end
    acquire() wait(idle) strokeEnd()
    if sK == "RPRINT" then for _ = 1, 4 do coroutine.yield() end wait(idle) end
    if sK == "RFIX" then HD.tFixed[HD.rideId(a[2])] = true end
    local sGone = sK == "RIDEDEL" and HD.rideId(a[2])
    local res = MPZ.TrackMsg[sF](a, { newHier = newHier, commit = commit, setXform = setXform, rigid = HD.rigid, wait = wait, move = api.track.MoveTrack, applyMove = HD.applyMove, ground = HD.rideGround })
    if sGone and res:sub(1, 2) == "OK" then HD.tRideGone[sGone], HD.tRideGone[tostring(a[2])] = true, true end
    -- (which ride: the game that told the change puts it right, HD.rideFix)
    if (sK == "TRACK" or sK == "RPRINT" or sK == "RFIX") and res:sub(1, 7) == "REFUSED" then
      local sR = HD.rideId(a[2])
      if sK ~= "RFIX" then HD.tRideRef[sR] = HD.tRideMine[sR] or 0 end
      res = "REFUSED|" .. sK .. "|" .. (res:match("^REFUSED|%u+|(.*)$") or "") .. "|" .. tostring(a[2]) end
    -- (two players may have put each other right at the same moment: the host's word is the last)
    if sK == "RFIX" and res == "OK|RFIX" and not MPZ.sCoopPeer then
      local e = MPZ.SetSync.RideAt(tostring(a[2]))
      local track = e and api.track.GetTrackHolder(e)
      if track then HD.trackLater(track)() end
    end
    return res
  end
end
-- Another game refused what this one said of the track of a ride, or has another one: it is told all of it, and changes what differs
-- (trackmsg.lua, M.Fix). False: not possible, or five times in five minutes already
HD.tRideMine, HD.tRideRef = {}, {}   -- ride -> how many changes this player made to its track; the same when one of another game was refused
HD.rideId = function(sKey) local ok, k = pcall(function() local e = MPZ.SetSync.RideAt(tostring(sKey)) return e and MPZ.SetSync.RideKey(e) end) return ok and k or tostring(sKey) end   -- (two games may round its place differently)
-- (a ride demolished here or there while the message about its track was on its way: nothing is wrong)
HD.tRideGone = {}
HD.rideGone = function(sKey) return sKey ~= nil and HD.tRideGone[tostring(sKey)] == true and not MPZ.SetSync.RideAt(tostring(sKey)) end
HD.tFixSent, HD.tFixed = {}, {}   -- (tFixSent: "player/ride" -> { bWait = not answered yet, the times })
HD.fixOut = function(k, sKey) local t = HD.tFixSent[k .. "/" .. HD.rideId(sKey)] return t and t.bWait and api.time.GetTotalTimeUnscaled() - t[#t] < 30 or false end
HD.fixAnswered = function(k) for x, t in pairs(HD.tFixSent) do if x:match("^(%d+)/") == tostring(k) then t.bWait = false end end end
HD.rideFix = function(k, sKey, bLater)   -- (bLater: that player went on building, nothing was tried)
  if MPZ.bNoRideFix or not MPZ.TrackMsg or not sKey or not MPZ.SetSync or not MPZ.SetSync.RideAt(sKey) then return false end
  sKey = HD.rideId(sKey)
  if bLater then local t = HD.tFixSent[k .. "/" .. sKey] if t then table.remove(t) t.bWait = false end end
  if HD.fixOut(k, sKey) then return true end   -- (the change was refused, and what the track looks like after it: one answer to both)
  local x, now, t = k .. "/" .. sKey, api.time.GetTotalTimeUnscaled(), { bWait = true }
  for _, v in ipairs(HD.tFixSent[x] or {}) do if now - v < 300 then t[#t + 1] = v end end
  if #t >= 5 then return false end
  t[#t + 1] = now
  HD.tFixSent[x], HD.tFixed[sKey] = t, true
  -- (as a message of this game to itself: read between two actions, with no piece shown by a tool)
  local q = MPZ.Coop.tInject
  q[#q + 1] = { k = 0, s = "RFIXTELL|" .. k .. "|" .. sKey }
  return true
end
H.RFIXTELL = function(a)
  if nFrom ~= 0 then return "REFUSED|RFIXTELL" end
  if not MPZ.SetSync.RideAt(tostring(a[3])) then return "OK|RFIXTELL|gone" end
  -- (what this player just built is told first: it would be in the whole track, then come once more)
  for _ = 1, 300 do if (HD.nLater or 0) == 0 then break end coroutine.yield() end
  acquire() wait(idle)
  local ok, s = pcall(MPZ.TrackMsg.Whole, a[3])
  if not ok or not s then L("track not described: " .. tostring(s)) HD.uncovered("the track of a ride this game could not describe to the others", math.tointeger(tonumber(a[2])), true) return "OK|RFIXTELL|no" end
  HD.toPeer(math.tointeger(tonumber(a[2])), s)
  return "OK|RFIXTELL"
end
-- A ride put right so is another change there than here: once something of it is undone, the tracks are compared again
HD.fixedAgain = function()
  if next(HD.tFixed) == nil then return end
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    for _ = 1, 30 do if api.task.YieldFrame() or bStop then return end end
    local n = 0
    while (MPZ.Coop.bBusy or api.undo.IsBusy() or HD.tUndoPrev.IsPreviewingChangeList()) and n < 900 do n = n + 1 if api.task.YieldFrame() or bStop then return end end
    if n >= 900 then return end   -- (a tool shows its next piece: it would be read with the track)
    for sKey in pairs(HD.tFixed) do
      local e = MPZ.SetSync.RideAt(sKey)
      local track = e and api.track.GetTrackHolder(e)
      if track then HD.trackLater(track)() end
    end
  end)
end
-- The step another player took back is not the last one here (somebody built in between, or a message crossed): what it had placed is taken
-- away by its place, instead of refusing it. s: "P<name> x y z", or "D0<name> x y z" when a deletion is made again.
HD.byPlace = function(s)
  local sName, x, y, z = tostring(s):match("^P(%S+) (%S+) (%S+) (%S+)$")
  if not sName then sName, x, y, z = tostring(s):match("^D0(%S+) (%S+) (%S+) (%S+)$") end   -- (the number: how many more went with it)
  x, y, z = tonumber(x), tonumber(y), tonumber(z)
  if not (x and y and z) then return nil end
  local W, best, nBest, id, last = api.world.GetWorldAPIs(), nil, 0.3, 1, 0
  while id <= 30000 and id <= last + 8000 do
    local sIs = PL:GetPartResourceName(id)
    if sIs then
      last = id
      if sIs == sName and exists(id) then
        local e = W.scenery_puppets:PlacementIDToEntityID(id)
        local p = e and TRF:CalculateWorldPosition(e)
        local d = p and math.max(math.abs(p:GetX() - x), math.abs(p:GetY() - y), math.abs(p:GetZ() - z))
        if d and d < nBest then best, nBest = id, d end
      end
    end
    id = id + 1
  end
  return best
end
HD.undoByPlace = function(a, bRedo)
  local s = tostring(a[2])
  if MPZ.bAutoLoad then return nil end   -- (the whole zoo is sent for it then, as before)
  if s:sub(1, 1) ~= (bRedo and "D" or "P") then return nil end
  -- (only what that player placed: the last one placed there by anybody decides)
  local eHis
  if not bRedo then for i = #HD.tHist, 1, -1 do
    local e = HD.tHist[i]
    if not e.bOver then for _, x in ipairs(e.t) do if x:sub(1, 1) == "P" and HD.sameStep(x, s) then eHis = e break end end end
    if eHis then break end
  end end
  if eHis and eHis.who ~= HD.who() then L("not taken away, somebody else placed it: " .. s) return nil end
  local id = HD.byPlace(s)
  if not id then return nil end
  L("not the last step here: " .. s .. " is taken away by its place")
  a[1], a[2] = "DELETE", id .. "~" .. PL:GetPartResourceName(id)   -- (forward() tells the other guests what was done here)
  local sStep = HD.stepName("DELETE|" .. a[2])
  local r = H.DELETE(a)
  if tostring(r):sub(1, 3) ~= "OK|" then a[1], a[2] = bRedo and "REDO" or "UNDO", s return nil end
  HD.step(sStep)
  if eHis and #eHis.t == 1 then eHis.bOver = true end
  return r
end
-- (at the player who took it back) refused all the same: what came back here by it is given to the other game, the rest is compared
HD.undoRefused = function(k, a)
  local s = a[4] or ""
  if s:find("^BARRIER") then HD.fenceAsk(k, HD.fencePos(s)) if not MPZ.sCoopPeer then return end end
  if not MPZ.bAutoLoad and s:sub(1, 1) == (a[2] == "UNDO" and "D" or "P") and #HD.tGive < 40 then HD.tGive[#HD.tGive + 1] = 1 MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { s = "GIVESTEP|" .. s, k = k } end
  uncovered("an undo the other game could not do", k, false)
end
HD.tGive = {}
H.GIVESTEP = function(a)   -- (never sent: from undoRefused only)
  if not table.remove(HD.tGive) then return "OK|GIVESTEP" end
  local id = HD.byPlace(a[2])
  if id then HD.fixPart({ id = id, sName = PL:GetPartResourceName(id) }) end
  return "OK|GIVESTEP"
end
HD.lakesAsk = function(k)
  local t = api.time.GetTotalTimeUnscaled()
  if HD.tLakesAsk and t - HD.tLakesAsk < 3 and t >= HD.tLakesAsk then HD.bLakesDue = true return end   -- (one look for all that came at once)
  HD.tLakesAsk, HD.bLakesDue = t, nil
  HD.lakesLater()()
end   -- (the lakes are compared once the zoo is quiet)
-- n steps taken back or done again, one after the other
HD.backBy = function(n, bRedo)
  local tN, i = {}, 0
  while i < n do
    wait(idle)
    local n0 = #HD.tHist
    if i > 0 and not bRedo then HD.top() if #HD.tHist > n0 then n = n + 1 end end   -- (one the game had added under the step just taken back)
    i = i + 1
    local U = HD.tHistU
    if bRedo and i > 1 and U[#U] and U[#U].bGhost then
      -- (the water of a tank: once the building stands again the game fills it by itself, a few frames later, and there is nothing left to do again)
      for _ = 1, 15 do if not HD.can("CanRedo") or HD.topTag() == nil then break end coroutine.yield() end
      wait(idle)
      if not HD.can("CanRedo") or HD.topTag() == nil then U[#U] = nil goto next end
    end
    if bRedo and i > 1 and U[#U] and HD.loose(U[#U]) and not HD.can("CanRedo") then U[#U] = nil goto next end
    if not HD.can(bRedo and "CanRedo" or "CanUndo") then return nil end
    local t if bRedo then t = prevRedo() else t = prevUndo() end
    if t == nil then return nil end
    local s, e = HD.stepBack(bRedo)
    if e and HD.loose(e) then elseif bRedo then tN[#tN + 1] = s else table.insert(tN, 1, s) end
    wait(function() return api.undo.IsOperationComplete(t) end)
    ::next::
  end
  HD.tMyMove = {}
  if tN[1] == "?TERRAIN" and tN[#tN] == "?TERRAIN" then return "?TERRAIN" end   -- (a stroke: one name for all its pieces)
  return table.concat(tN, "\30")
end
-- the step this action has made a moment ago is taken back by the game itself, before anybody is told of it -> true
HD.lastAway = function()
  HD.nHist0 = 0 HD.step("~")   -- (nobody's step)
  if not HD.can("CanUndo") then return false end
  HD.bNoPrice = true   -- (only water is taken back like this)
  local t = prevUndo()
  HD.bNoPrice = nil
  if t == nil then return false end
  HD.stepBack(false)
  wait(function() return api.undo.IsOperationComplete(t) end)
  return true
end
for _, sWhat in ipairs({ "UNDO", "REDO" }) do
  local bRedo = sWhat == "REDO"
  H[sWhat] = function(a)
    if (bRedo or HD.undoRide()) and not HD.leaveTrack() then return "REFUSED|" .. sWhat end   -- (a track editor that stays open on what would be taken back)
    HD.nRide = HD.nRide + 1 acquire() wait(idle) strokeEnd() wait(HD.cut)
    local sName = tostring(a and a[2] or "?")
    local n = sName ~= "!" and HD.count(HD.who(), sName, bRedo)
    if not n then return not sName:find("\30", 1, true) and HD.undoByPlace(a, bRedo) or "REFUSED|" .. sWhat .. "|the " .. (bRedo and "next" or "last") .. " step here is " .. HD.lastName(bRedo) .. ", not " .. sName .. "|" .. sName end
    if not HD.backBy(n, bRedo) then return "REFUSED|" .. sWhat end
    HD.fixedAgain()
    return "OK|" .. sWhat
  end
end
-- A path this guest laid and the host's game refuses: it is taken back here at once. It stayed, in this zoo only: the next ones were joined to
-- it, their player deleted what nobody else had, and the paths jumped about at the next load (a glass tunnel, 22 times in an evening, 27/12/2026).
-- (the same for a path taken away, or a hole: OUTLINE, DELVOL, DELCHUNK, since 0.5.13 of dkdknight, where a game that made what another one refuses takes it back)
HD.tTakeable = { PATH = true, OUTLINE = true, DELVOL = true, DELCHUNK = true }
HD.gameNo = function(a) return table.concat(a, "|"):find("can=false", 1, true) ~= nil end
HD.tNoPath = {}   -- { s = name of the step, sAll = the message, t }
HD.pathNo = function(a, s)
  if not MPZ.sCoopPeer or not HD.tTakeable[a[2]] or a[1] ~= "REFUSED" or not s or MPZ.bAutoLoad then return false end
  -- (taken away, or its shape changed: only when the game itself says no. Something missing at the host means that the paths differ already)
  if a[2] ~= "PATH" and not HD.gameNo(a) then return false end
  HD.tTold["1" .. s] = nil
  for _, x in ipairs(HD.tNoPath) do x.t = api.time.GetTotalTimeUnscaled() end   -- (they may be joined to this one)
  HD.tNoPath[#HD.tNoPath + 1] = { s = HD.stepName(s), sAll = s, t = api.time.GetTotalTimeUnscaled() }
  MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = 0, s = "UNPATH" }
  if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Le jeu de l'hôte refuse le chemin que vous venez de poser : il est retiré.", "The host's game does not accept the path you just laid: it is taken away.", true) end
  return true
end
-- The host's own path, which a guest's game refuses every time it is told again: that guest would walk past it for ever, and every path joined to it
-- would be refused as well. It is taken back in all games, if nothing was built since, and no more than twice in five minutes for one guest (dkdknight, 0.5.13).
HD.tBackOf = {}
HD.hostBack = function(k, a, s, sWhy)
  if MPZ.sCoopPeer or MPZ.bAutoLoad or MPZ.bNoTakeBack or a[1] ~= "REFUSED" or not HD.tTakeable[a[2]] or not s or not HD.gameNo(a) then return false end
  local sName = HD.stepName(s)
  local e = HD.top()
  if not e or e.who ~= 0 or not HD.count(0, sName, false) then return false end
  local now, t = api.time.GetTotalTimeUnscaled(), {}
  for _, x in ipairs(HD.tBackOf[k] or {}) do if now - x < 300 then t[#t + 1] = x end end
  HD.tBackOf[k] = t
  if #t >= 2 then return false end
  t[#t + 1] = now
  HD.tNoPath[#HD.tNoPath + 1] = { s = sName, sAll = s, t = now, k = k, sWhy = sWhy }
  MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = { k = 0, s = "UNPATH" }
  return true
end
H.UNPATH = function(a)   -- (never sent)
  if nFrom ~= 0 then return "REFUSED|UNPATH" end
  if #HD.tNoPath == 0 then return "OK|UNPATH" end
  acquire() wait(idle) wait(HD.cut)
  local bAgain = true
  while bAgain do   -- (one laid on after a refused one goes first, if it is refused too)
    bAgain = false
    for i = #HD.tNoPath, 1, -1 do
      local n = HD.count(0, HD.tNoPath[i].s, false)
      local x = HD.tNoPath[i]
      local sBack = n and HD.backBy(n, false)
      if sBack then
        L((x.k and "guest " .. x.k .. "'s" or "the host's") .. " game refuses this path: taken back here too, " .. x.s)
        if x.k then
          out("UNDO|" .. sBack) HD.afterUndo(sBack)
          if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Le chemin que vous avez posé ne passe pas dans le jeu d'un autre joueur : il est retiré. Refaites-le un peu autrement.", "The path you laid does not fit in another player's game: it is taken away. Build it again a little differently.", true) end
        end
        table.remove(HD.tNoPath, i)
        bAgain = true
        break
      end
    end
  end
  return "OK|UNPATH"
end
HD.noPathTick = function()   -- (something else was built since: the host looks at the place and takes away what is too many)
  local t = api.time.GetTotalTimeUnscaled()
  for i = #HD.tNoPath, 1, -1 do
    local x = HD.tNoPath[i]
    if t - x.t > 12 then table.remove(HD.tNoPath, i) uncovered(x.k and x.sWhy or "a path the host's game refuses, with something else built after it", x.k or 1, false, x.sAll) end
  end
end
-- WHAT DID IT COST? The game tells after every committed change what it cost (CashSpentMessage: one for each, in their order, zero too, measured 27/12/2026).
-- Taking away a plant costs money, and so does putting it back: a deletion taken back by a change of its own was paid twice, where the undo of the game
-- gives the money back. HD.tPay: the changes whose message has not come yet.
HD.tPay = {}
HD.payOpen = function(bOwn)
  local t = HD.tPay
  while t[1] and MPZ.nTicks - t[1].t > 120 do table.remove(t, 1) end
  local p = { t = MPZ.nTicks }
  -- (water taken away costs nothing, and nothing is said about it: the price of the fence after it was taken for the price of the water, and the fence
  -- waited for one that never came. 6 of 6 undos of a tank wall, real game, 29/12/2026)
  if HD.bNoPrice then HD.bNoPrice, p.n = nil, 0 else t[#t + 1] = p end
  if bOwn then
    if HD.ePay and HD.ePay.t == p.t then local e = HD.ePay.e e.tPay = e.tPay or {} e.tPay[#e.tPay + 1] = p HD.ePay = nil else HD.pPay = p end
  end
  if HD.tPayRun then HD.tPayRun[#HD.tPayRun + 1] = p end
end
HD.payFor = function(e)   -- (the change this step was just made with, or is about to be made with in this frame)
  if HD.pPay and HD.pPay.t == MPZ.nTicks then e.tPay = e.tPay or {} e.tPay[#e.tPay + 1] = HD.pPay else HD.ePay = { e = e, t = MPZ.nTicks } end
  HD.pPay = nil
end
HD.paid = function(tMessages)
  for _, m in ipairs(tMessages) do
    local t = HD.tPay
    while t[1] and MPZ.nTicks - t[1].t > 120 do table.remove(t, 1) end
    local p = table.remove(t, 1)
    if p then p.n = tonumber(tostring(m.nDelta)) end
  end
end
HD.payAll = function(t)   -- what these came to; nil: one is not known
  local n = 0
  for _, p in ipairs(t or {}) do if not p.n then return nil end n = n + p.n end
  return t and n
end
-- CASHFIX|amount   a guest took back a change of its own by another change: what the two cost together is put right in the money, which is the host's
H.CASHFIX = function(a)
  local n = tonumber(a[2])
  if MPZ.sCoopPeer or not n or n ~= n or math.abs(n) > 1e7 then return "REFUSED|CASHFIX" end
  local m = api.world.GetWorldAPIs().money
  if not m:HasUnlimitedCash() then m:SetCash(tonumber(tostring(m:GetCash())) + n) end
  return "OK|CASHFIX"
end
HD.payBalance = function(e, sTo, tRun)   -- after goTo: nothing spent in all once it is taken back, and the price of the change once it is there again
  local n = 0
  while HD.payAll(tRun) == nil and n < 60 do coroutine.yield() n = n + 1 end
  local nX, nRun = HD.payAll(e.tPay), HD.payAll(tRun)
  if not nX or not nRun then
    -- (taken as right, or the next one is counted on top of the first: a redone deletion of tank walls lost its whole refund, 3 of 3 in the real game, 29/12/2026)
    e.nBal = sTo == "b" and 0 or nX
    if HD.bPayOn then L("undo: what it cost is not known, the money stays as it is") end
    return
  end
  e.nBal = (e.nBal or nX) + nRun
  local d = (sTo == "b" and 0 or nX) - e.nBal
  if math.abs(d) <= 5 then return end   -- (the game rounds each one)
  e.nBal = e.nBal + d
  L("undo: money put right by " .. f9(d))
  if MPZ.sCoopPeer then out("CASHFIX|" .. f9(d)) else H.CASHFIX({ "CASHFIX", f9(d) }) end
end
if api.messaging and type(api.messaging.RegisterReceiver) == "function" and api.messaging.MsgType_CashSpentMessage ~= nil then
  HD.fnPaid = function(t) if bStop then return end local ok, err = pcall(HD.paid, t) if not ok then L("money message: " .. tostring(err)) end end
  local ok, err = pcall(api.messaging.RegisterReceiver, api.messaging.MsgType_CashSpentMessage, HD.fnPaid)
  if ok then HD.bPayOn = true else HD.fnPaid = nil L("what changes cost can't be read: " .. tostring(err)) end
end
-- TAKEN BACK BY ITSELF. The game can only take back the last step of all, and with three players building somebody else has nearly always done something
-- since: counted in the real game on 27/12/2026, one step of another player was enough and nothing but a placed piece could be undone any more. So this
-- player's change is reversed by a change of its own, told to the others as any other: what was moved goes back, what was deleted is put there again, what
-- was placed is taken away. Only if everything is still as this player left it: nobody else's work is touched.
-- e.tItems: { id, s = name, b = what it was before, a = what it is after }, as in the messages (nil: not there).
HD.tAlone = {}   -- what was taken back like that and can be done again
HD.groupText = function(rec, id, bGoing)   -- the group a part is in, for the day it is put back
  local g = HD.groupOf(id)
  if not g then return "" end
  rec.tWasG = rec.tWasG or {}
  local l = rec.tWasG[g] if not l then l = {} for _, m in ipairs(HD.SG:GetGroupMembers(g) or {}) do l[#l + 1] = m end rec.tWasG[g] = l end
  return { g = g, l = l }
end
MPZ.tCoopCb.was = function(rec, p, obj)   -- (an edit begins: the part still is as it was)
  if bRemote then return end
  local id = obj:GetPlacementPartID()
  if type(id) ~= "number" or not PL:GetPartResourceName(id) then return end
  if p then p.sWas = xform(obj) p.nWas = id return end
  rec.tWas = rec.tWas or {}
  rec.nWas = (rec.nWas or 0) + 1
  if rec.nWas > 400 then return end
  local q = { obj = { GetPlacementPartID = function() return id end } }
  if MPZ.PartSet then pcall(MPZ.PartSet.FromCopy, q, id) end
  rec.tWas[id] = { s = PL:GetPartResourceName(id), sAt = xform(obj) .. partText(q), g = HD.groupText(rec, id) }
end
HD.itemsOf = function(rec)
  if rec.bNoFence or rec.bRide or rec.tBlueprint or #rec.tChunks + #rec.tSplines + #rec.tOutlines + #rec.tVolDel + #rec.tTerOps > 0 then return nil end
  if #rec.tObjs + #rec.tDel > 400 then return nil end
  local r, tNew, tDel = {}, HD.newIds(rec), {}
  for _, id in ipairs(rec.tDel) do tDel[id] = true end
  for _, p in ipairs(rec.tObjs) do
    local id = p.obj:GetPlacementPartID()
    if not tDel[id] then
      local nT = tTerAct[p.obj]
      if nT == nil and rec.comp ~= nil then nT = tTerAct[rec.comp] end
      local x = { id = id, s = p.sKind == "PLACE" and p.sName or PL:GetPartResourceName(id), a = xform(p.obj) .. partText(p) .. HD.lastField(nT, id, tNew) }
      if p.sKind ~= "PLACE" then
        if not p.sWas or p.nWas ~= id then return nil end
        local sSets = ""
        if p.tSets and #p.tSets > 0 then
          sSets = MPZ.PartSet.Before(p, id, function(n) return "\3" .. tostring(n) .. "\4" end)
          if not sSets then return nil end   -- (a setting whose former value is not known)
        end
        x.b = p.sWas .. sSets
      end
      r[#r + 1] = x
    end
  end
  for _, id in ipairs(rec.tDel) do
    local w = type(id) == "number" and rec.tWas and rec.tWas[id]
    if not w then return nil end
    local sG = ""
    if type(w.g) == "table" then
      local t = {}
      for _, m in ipairs(w.g.l) do if not tDel[m] and #t < 3 then t[#t + 1] = "\5" .. m .. "\6" end end
      sG = "|TG" .. w.g.g .. (#t > 0 and ":" .. table.concat(t, ",") or "N")
    end
    r[#r + 1] = { id = id, s = w.s, b = w.sAt .. sG }
  end
  if rec.tFence then r[#r + 1] = { tFence = rec.tFence } end
  return r
end
HD.keepItems = function(e, tItems, tSent)
  HD.payFor(e)
  e.tMsg = e.tMsg or {}
  for _, s in ipairs(tSent or {}) do if #e.tMsg < 100 then e.tMsg[#e.tMsg + 1] = s end end
  local ok = type(tItems) == "table" and e.tItems ~= false
  for _, s in ipairs(tSent or {}) do if not (s:sub(1, 6) == "PLACE|" or s:sub(1, 5) == "MOVE|" or s:sub(1, 6) == "PARTS|" or s:sub(1, 7) == "DELETE|") then ok = false end end
  if not ok then e.tItems = false return end
  e.tItems = e.tItems or {}
  for _, x in ipairs(tItems) do e.tItems[#e.tItems + 1] = x end
end
HD.pathsNear = function(p)   -- how many pieces of path are around a place
  if not p then return nil end
  local n = 0
  for _ in pairs(HD.SPA:CylinderQuery(Vector3:new(p.x, -500, p.z), Vector3:new(p.x, 1000, p.z), 60, HD.SPA.Flag_Path, 0, 4000) or {}) do n = n + 1 end
  return n
end
-- a ready-made building, once it stands: its parts, if it brought nothing else (a habitat, paths, water stay a matter of the game's own undo)
HD.keepBuilding = function(sStep, new, nPaths, tBp)
  local e
  for i = #HD.tHist, 1, -1 do local x = HD.tHist[i] if x.who == 0 and x.t[#x.t] == sStep then e = x break end end
  if not e or e.nMade then return end
  e.nMade, e.tItems = 1, false
  if not nPaths or HD.pathsNear(tBp) ~= nPaths or (tonumber(tBp and tBp.nLakes) or 1) ~= 0 then return end
  local r = {}
  for id, p in pairs(new) do if p.x and exists(id) then r[#r + 1] = { id = id, s = p.s, a = f9(p.x) .. "|" .. f9(p.y) .. "|" .. f9(p.z) } end end
  if #r == 0 or #r > 400 then return end
  table.sort(r, function(p, q) return p.id < q.id end)
  e.tItems, e.bShort = r, true   -- (described in full when it is taken back)
end
HD.asLeft = function(id, s)   -- the part stands as that text says
  local t = {} for x in (s .. "|"):gmatch("(.-)|") do t[#t + 1] = tonumber(x) if #t == 9 then break end end
  local e = api.world.GetWorldAPIs().scenery_puppets:PlacementIDToEntityID(id)
  if not e or not t[3] then return false end
  local v = TRF:CalculateWorldPosition(e)
  if math.abs(v:GetX() - t[1]) + math.abs(v:GetY() - t[2]) + math.abs(v:GetZ() - t[3]) > 0.06 then return false end
  if not t[9] or type(TRF.CalculateWorldTransform) ~= "function" then return true end
  local ok, d = pcall(function()
    local m = TRF:CalculateWorldTransform(e)
    local f, u = m:GetF(), m:GetU()
    return math.abs(f:GetX() - t[4]) + math.abs(f:GetY() - t[5]) + math.abs(f:GetZ() - t[6]) + math.abs(u:GetX() - t[7]) + math.abs(u:GetY() - t[8]) + math.abs(u:GetZ() - t[9])
  end)
  return not ok or d < 0.1
end
HD.describe = function(tQ)   -- what these parts look like now: { id, s } gets a (read from an edit that is left undone)
  local clh, tok, tC, rec = newHier(), api.entity.CreateRequestCompletionToken(), {}, {}
  for i, q in ipairs(tQ) do tC[i] = clh:EditExistingPart(q.id, 0, tok) end
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  for i, q in ipairs(tQ) do
    local p = { obj = { GetPlacementPartID = function() return q.id end } }
    local sAt = xform(clh:StartEditingPart_Scenery(tC[i]))
    if MPZ.PartSet then pcall(MPZ.PartSet.FromCopy, p, q.id) end
    local g = HD.groupText(rec, q.id)
    q.a = sAt .. partText(p) .. (type(g) == "table" and "|TG" .. g.g .. "N" or "")
  end
end
HD.goTo = function(e, sTo)   -- -> done here and told, or false and why
  HD.tPayRun = {}
  local ok, b, sWhy = pcall(HD.goTo1, e, sTo)
  local tRun = HD.tPayRun
  HD.tPayRun = nil
  if not ok then pcall(HD.sayUndo) error(b, 0) end   -- (the player saw nothing happen, and nothing said)
  if b and HD.bPayOn and #tRun > 0 then HD.payBalance(e, sTo, tRun) end
  return b, sWhy
end
HD.goTo1 = function(e, sTo)
  local sFrom = sTo == "b" and "a" or "b"
  local m, tQ, tF = {}, {}, {}
  for _, x in ipairs(e.tItems) do
    local q = m[x.id or 0]
    if x.tFence then if sTo == "b" then table.insert(tF, 1, x.tFence) else tF[#tF + 1] = x.tFence end
    elseif not q then q = { id = x.id, s = x.s, b = x.b, a = x.a } m[x.id] = q tQ[#tQ + 1] = q else q.a = x.a end
  end
  local tP, tD = {}, {}
  for _, q in ipairs(tQ) do
    if q[sFrom] then
      if not exists(q.id) or PL:GetPartResourceName(q.id) ~= q.s then return false, "part " .. q.id .. " is not there any more" end
      if not known(q.id) then return false, "the others do not know part " .. q.id end
      if not HD.asLeft(q.id, q[sFrom]) then return false, "part " .. q.id .. " was changed since" end
    end
  end
  -- (its size can only be read from an edit, which is left undone)
  local tS = {}
  for _, q in ipairs(tQ) do if q[sFrom] and q[sTo] then tS[#tS + 1] = { id = q.id, s = q[sFrom] } end end
  if #tS > 0 then
    local okD, errD = pcall(HD.describe, tS)
    local function size(s) return tonumber(HD.split(tostring(s))[10] or "") or 1 end
    for _, x in ipairs(tS) do
      if not okD then return false, "its parts can't be read: " .. tostring(errD) end
      if math.abs(size(x.a) - size(x.s)) > 1e-3 then return false, "part " .. x.id .. " has another size since" end
    end
  end
  for i, F in ipairs(tF) do
    if not F.a then return false, "how the fence was is not known" end
    if i == 1 and sFrom == "a" then HD.fenceSettled(F) end
    if i == 1 and HD.fencePlan(HD.split(F[sFrom])) ~= nil then return false, "the fence was changed since" end
  end
  if e.bShort and sTo == "b" then HD.describe(tQ) end
  for _, q in ipairs(tQ) do
    if q[sFrom] and q[sTo] then if q[sFrom] ~= q[sTo] then tP[#tP + 1] = { q = q, s = "MOVE|\3" .. q.id .. "\4|" .. q[sTo] } end
    elseif q[sFrom] then tD[#tD + 1] = q
    elseif q[sTo] then tP[#tP + 1] = { q = q, bNew = true, s = "PLACE|" .. q.id .. "|" .. q.s .. "|" .. q[sTo] } end
  end
  if #tP + #tD + #tF == 0 then return true end
  local function run(f, a)
    HD.nWho, HD.bGoing = -1, true   -- (a change of its own, which no undo of the game takes back)
    local ok, r = pcall(f, a)
    HD.nWho, HD.bGoing = nil, nil
    if not ok then error(r, 0) end
    return tostring(r):sub(1, 3) == "OK|", tostring(r)
  end
  if #tP > 0 then
    local t = {} for i, x in ipairs(tP) do t[i] = x.s:gsub("[\1-\6]", ""):gsub("|", "\29") end
    local ok, r = run(H.PARTS, { "PARTS", table.concat(t, "\30") })
    if not ok then return false, "the game does not allow it: " .. r:sub(1, 120) end
    local tNum = {} for sO, sN in r:gmatch("(%d+):(%d+)") do tNum[tonumber(sO)] = tonumber(sN) end
    t = {}
    for i, x in ipairs(tP) do
      local s = x.s
      if x.bNew then local n = tNum[x.q.id] if not n then return false, "no number for a part put back" end s = "PLACE|" .. n .. s:sub(#("PLACE|" .. x.q.id) + 1) end
      t[i] = s:gsub("|", "\29")
    end
    HD.nHist0 = 0 HD.step("?PARTS")
    if next(tNum) ~= nil then HD.renumber(e, tNum) end
    out("PARTS|" .. table.concat(t, "\30"))
  end
  if #tD > 0 then
    local tHere, tThere = {}, {}
    for i, q in ipairs(tD) do tHere[i], tThere[i] = q.id .. "~" .. q.s, pid(q.id) .. "~" .. q.s end
    local ok, r = run(H.DELETE, { "DELETE", table.concat(tHere, ",") })
    if not ok then return false, "the game does not allow it: " .. r:sub(1, 120) end
    HD.nHist0 = 0 HD.step("?DELETE")
    out("DELETE|" .. table.concat(tThere, ","))
  end
  local function act(s, bHold)   -- (bHold: the answer's second value tells it, once it is certain)
    local okL, rL = run(H.LAKE, HD.split(s))
    if okL then
      HD.nHist0 = 0 HD.step("?LAKE")
      if bHold then return true, function() out(s) end end
      out(s)
    end
    return okL, rL
  end
  -- (the lakes at these fences as they are now: how they were when somebody goes back to this. A wall taken away lets the water out without a word.)
  local tWant
  for _, F in ipairs(tF) do
    F.tWater = F.tWater or {}
    local okW, tW = pcall(HD.lakesBy, F.pos)
    local tNow, tGone = {}, {}   -- (water that was still there once this fence was changed, and is not any more: somebody took it away, it stays away)
    for _, x in ipairs(okW and tW or {}) do tNow[x.sAt] = true end
    for _, x in ipairs(F.tWater[sFrom] or {}) do if not tNow[x.sAt] and not HD.lakeNear(x.sAt) then tGone[x.sAt] = true end end
    for _, x in ipairs(F.tWater[sTo] or {}) do if not tGone[x.sAt] then   -- (several fences of one step at the same tank: the one gone back to last counts)
      tWant = tWant or {}
      for i = #tWant, 1, -1 do if tWant[i].sAt == x.sAt then table.remove(tWant, i) end end
      tWant[#tWant + 1] = x
    end end
    if F.tWater[sTo] then tWant = tWant or {} end
    if okW then F.tWater[sFrom] = tW end
  end
  HD.tLakeOwed = nil
  local function fences()
    for _, F in ipairs(tF) do
      local aTo = HD.split(F[sTo])
      aTo.bOwn = true
      -- (twice when need be: a gate moves the posts beside it a little, and they go back once its panel stands)
      for i = 1, 3 do
        local t = HD.fencePlan(aTo)
        if not t then break end
        local function go()   -- (told at once: before the water that comes after it)
          local ok, r = run(HD.applyBarrier, t)
          if ok then
            HD.nHist0 = 0 HD.step("?BARRIER")
            if HD.fDryTell then HD.fDryTell() HD.fDryTell = nil end
            out(table.concat(t, "|"))
          end
          return ok, r
        end
        local ok, r = go()
        if not ok then
          ok, r = HD.fenceDry(aTo[4], r, go, act)
        end
        if not ok and i > 1 then L("undo: the fence is not quite as it was: " .. r:sub(1, 200)) break end
        if not ok then return false, "the game does not allow it: " .. r:sub(1, 300) end
      end
      F.nSeq = sTo == "a" and HD.nFenceSeq or nil
    end
    return true
  end
  local okF, sF = fences()
  if #tF > 0 then HD.lakesBack(act, okF and tWant or nil) end
  if not okF then return false, sF end
  if e.bShort and sTo == "b" then   -- (now it is known in full)
    e.bShort = nil
    for _, x in ipairs(e.tItems) do if x.id then x.a = m[x.id].a end end
  end
  return true
end
HD.renumber = function(e, tNum)   -- parts put back have new numbers: this step, those before it and those taken back name them
  local function one(x)
    for _, i in ipairs(x.tItems or {}) do
      i.id = i.id and tNum[i.id] or i.id
      for _, k in ipairs({ "a", "b" }) do if i[k] then i[k] = i[k]:gsub("([\3\5])(%d+)([\4\6])", function(p, n, q) return p .. (tNum[tonumber(n)] or n) .. q end) end end
    end
  end
  local tSeen = {}
  for _, x in ipairs(HD.tAlone) do tSeen[x] = true one(x) end
  if not tSeen[e] then tSeen[e] = true one(e) end
  for _, x in ipairs(HD.tHist) do if x == e then break end if not tSeen[x] then tSeen[x] = true one(x) end end
end
-- UNDOOWN|UNDO or REDO: this player's own Ctrl+Z, when the last step here is not that player's, or is a stroke in several pieces. (never sent)
H.UNDOOWN = function(a)
  if nFrom ~= 0 then return "REFUSED|UNDOOWN" end
  if not table.remove(HD.tOwn) then return "OK|UNDOOWN" end
  local bRedo = a[2] == "REDO"
  acquire() wait(idle) wait(HD.cut)
  local n = HD.count(0, nil, bRedo)
  if n then
    local s = HD.backBy(n, bRedo)
    if s then out(a[2] .. "|" .. s) HD.afterUndo(not bRedo and s or nil) end
    return "OK|UNDOOWN"
  end
  if bRedo then
    local e = HD.tAlone[#HD.tAlone]
    if not e then return "OK|UNDOOWN" end
    local ok, sWhy = HD.goTo(e, "a")
    if ok then HD.tAlone[#HD.tAlone] = nil e.bOver = nil HD.unsaid(e, false) L("redo: what was taken back by itself is there again")
    else HD.tAlone = {} L("redo: not possible, " .. tostring(sWhy)) end
    return "OK|UNDOOWN"
  end
  local e for i = #HD.tHist, 1, -1 do if HD.tHist[i].who == 0 and not HD.tHist[i].bOver and not HD.tHist[i].bEmpty then e = HD.tHist[i] break end end
  if e and e.tItems and #e.tItems > 0 then
    local ok, sWhy = HD.goTo(e, "b")
    if ok then e.bOver = true HD.unsaid(e, true) HD.tAlone[#HD.tAlone + 1] = e L("undo: this player's change is taken back by itself, others have built since")
    else L("undo: not possible by itself, " .. tostring(sWhy)) HD.sayUndo() end
    return "OK|UNDOOWN"
  end
  local tHere, tThere = {}, {}
  for _, x in ipairs(e and #e.t == 1 and e.ids or {}) do
    if PL:GetPartResourceName(x.id) == x.sName and exists(x.id) and known(x.id) then tHere[#tHere + 1] = x.id .. "~" .. x.sName tThere[#tThere + 1] = pid(x.id) .. "~" .. x.sName end
  end
  if not e or #tHere == 0 or #tHere < #e.ids then HD.sayUndo() return "OK|UNDOOWN" end
  HD.nWho = -1   -- (taken away as a change of its own, which no undo takes back)
  local ok, r = pcall(H.DELETE, { "DELETE", table.concat(tHere, ",") })
  HD.nWho = nil
  if not ok then error(r, 0) end
  if tostring(r):sub(1, 3) ~= "OK|" then HD.sayUndo() return "OK|UNDOOWN" end
  e.bOver = true
  HD.unsaid(e, true)
  L("undo: what this player placed before the others' steps is taken away by itself (" .. #tHere .. ")")
  HD.nHist0 = 0 HD.step("?DELETE")
  out("DELETE|" .. table.concat(tThere, ","))
  return "OK|UNDOOWN"
end
H.PING = function(a) return "PONG|" .. tostring(a[2]) end
local function readFrame(n)
  local t = {}
  for i = 0, (n - 1) // 8 do t[#t + 1] = string.pack("<i8", N.word(i)) end
  return table.concat(t):sub(1, n)
end
-- MPZ.sCoopPeer = "ip" makes this game connect to the other one; otherwise it waits for a connection.
-- With the game-level link (link.lua) the connection already exists and outlives this session.
local bLink = MPZ.Link ~= nil and MPZ.Link.sRole ~= nil
if bLink then L("using the link (" .. tostring(MPZ.Link.sRole) .. ")")
elseif MPZ.sCoopPeer then L("connect " .. MPZ.sCoopPeer .. " -> " .. tostring(N.connect(MPZ.sCoopPeer, 47800)))
else L("listen -> " .. tostring(N.listen(47800))) end
local tLinkCmd = { HELLO = true, RESYNC = true, FILE = true, BYE = true, KA = true, LOBBY = true, CHAT = true, HANDOFF = true, REPORT = true }
local tInject = {}   -- frames handed over by the link after a full synchronisation, handled before anything new
MPZ.nCoopBeat = MPZ.nTicks
local tReply = { OK = "nOk", REFUSED = "nRefused", ERROR = "nError", PONG = "nOk" }
-- one pump at a time: a restart of the session in the same frame must still stop the previous one (a global flag set
-- back to false at once left two pumps running, 21/12/2026)
MPZ.bCoopStop = false
MPZ.nPumpGen = (MPZ.nPumpGen or 0) + 1
local nPumpGen = MPZ.nPumpGen
MPZ.tTasks = MPZ.tTasks or {}
-- Host with several guests: an action a guest made, once applied here, goes on to the other guests as if the host had made
-- it (with each one's ids). The actions that carry part ids are rewritten; the others carry none and go as they are.
local tForward = { REPAIR = true, PLACE = true, MOVE = true, DELETE = true, BLUEPRINT = true, PATH = true, DELCHUNK = true, DELVOL = true, OUTLINE = true,
  TERRAIN = true, CKPT = true, STAMP = true, LAKE = true, HANDLES = true, HPRINT = true, CHUNKS = true, LAKEOP = true, LPRINT = true, BARRIER = true, TRAINS = true, PIPE = true, TRACK = true, RIDE = true, RIDEDEL = true, RIDEMOVE = true, GATE = true, RIDECOL = true, RPRINT = true, PNAME = true, VENDOR = true, UNDO = true, REDO = true, STAFF = true, ANIMAL = true, ZONE = true, SET = true, SPEED = true, PARTS = true, MARKET = true, OPTIONS = true, DIFFICULTY = true }
-- Two players move the same part at the same moment: each made its own move first and the other's after it, and the part stood in two
-- places for ever. The order in which the host did them rules: the one whose move came second is told the host's last word again.
-- That guest then has one step more than the others, unless it answers "SAME". It does no harm until undo reaches the step of that move: what was
-- built after it is taken back the same way everywhere. (Any undo within 15 s used to cost a whole zoo, and one a minute later went wrong unseen.)
HD.echo = function(k) local t = HD.tSteps local e = HD.tEcho[k] HD.tEcho[k] = { n = #t, s = t[#t] or "?", c = (e and e.c or 0) + 1 } end
HD.echoUndone = function(s)   -- s: the step just taken back
  local n, t = #HD.tSteps + 1, {}
  for k, e in pairs(HD.tEcho) do if n <= e.n or s == e.s then t[#t + 1] = k end end
  for _, k in ipairs(t) do HD.tEcho[k] = nil uncovered("an undo of a move that two players made of the same part", k, false) end
end
-- One part of this (the host's) zoo given to the guest whose message is being answered, as if it had just been placed; or, without a part,
-- the ones too many in that guest's game taken away there ("id~name,...", that game's own numbers). See WHEREF in driftsync.lua.
HD.unanswered = function(k) k = k or 1 return tQueue[k] ~= nil or next(tPend[k] or {}) ~= nil end
HD.from = function() return nFrom end
HD.fixPart = function(p, sGone)
  local k, s = nFrom, nil
  if sGone then s = "DELETE|" .. sGone:gsub("[^%w_,~%-. ]", "")
  else
    -- (its size can only be read from an edit of it, which is then left undone: tried in the real game, 26/12/2026)
    local clh, tok = newHier(), api.entity.CreateRequestCompletionToken()
    local c = clh:EditExistingPart(p.id, 0, tok)
    wait(function() return api.entity.HaveRequestsCompleted(tok) end)
    if PL:GetPartResourceName(p.id) ~= p.sName then error("no longer there", 0) end
    local sAt = xform(clh:StartEditingPart_Scenery(c))
    p.obj = { GetPlacementPartID = function() return p.id end }
    if MPZ.PartSet then pcall(MPZ.PartSet.FromCopy, p, p.id) end
    s = "PLACE|" .. p.id .. "|" .. p.sName .. "|" .. sAt .. partText(p)
  end
  local q = tQueue[k]
  if q or not trySend(k, s) then if not q then q = {} tQueue[k] = q end q[#q + 1] = s end
end
HD.movedBy = function(id, k)
  if not id then return false end
  local x, t = HD.tMoved[id], api.time.GetTotalTimeUnscaled()
  -- (and the next moves of it by the same player: what it was told about the first one can reach it after them)
  -- (and what was done while one of them was in the hub: it comes to the moves of the others when it is back, one by one, and may have moved the
  -- part itself by then)
  local function trip(j)
    local e = MPZ.Link and MPZ.Link.tTrips and MPZ.Link.tTrips[j]
    return e and x.t >= e.t0 - 5 and (not e.t1 or t - e.t1 < 300)
  end
  local b = x ~= nil and (x.k ~= k or x.b) and (t - x.t < 15 or trip(k) or trip(0) or trip(x.k)) or false
  HD.tMoved[id] = { k = k, t = t, b = b }
  return b
end
HD.standing = function(a, k)
  for sItem in ((a[2] or "") .. "\30"):gmatch("(.-)\30") do
    local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    if b[1] == "MOVE" and #b >= 12 then
      local s = "MOVE|" .. pid(b[2]) .. "|" .. table.concat(b, "|", 3, 12)
      local q = tQueue[k]
      if q or not trySend(k, s) then if not q then q = {} tQueue[k] = q end q[#q + 1] = s end
    end
  end
end
local function forward(a, res, nFromK)
  if not (bLink and MPZ.Link.sRole == "host") then return end
  if a[1] == "UNDO" and tostring(res):sub(1, 3) == "OK|" then HD.echoUndone(HD.tUndone[#HD.tUndone] or "?") end
  local tOthers = {}
  for _, k in ipairs(peers()) do if k ~= nFromK then tOthers[#tOthers + 1] = k end end
  if #tOthers == 0 and HD.touched and tostring(res):sub(1, 3) == "OK|" then pcall(HD.touched, table.concat(a, "|")) end
  if #tOthers == 0 and a[1] ~= "MOVE" and a[1] ~= "PARTS" or not tForward[a[1]] or tostring(res):sub(1, 3) ~= "OK|" then return end
  local c = a[1]
  if c == "BLUEPRINT" then tBpSent = nil end   -- (the answers about this one are not about the one this player placed before)
  if c == "TERRAIN" then   -- (the messages of one edit go together, once it is made here)
    if a[8] == "+" then return end
    for _, x in ipairs(a.tBefore or {}) do out(table.concat(x, "|"), nFromK) end
  end
  -- (the part that names a group: this game's number, marked again for each guest)
  local function group(s)
    local sHead, sIds = tostring(s):match("^(T%d*G%d+:)([%d,]+)$")
    if not sHead then return s end
    return sHead .. (sIds:gsub("%d+", "\5%0\6"))
  end
  if c == "PLACE" or c == "MOVE" then local b = {} for i = 1, #a do b[i] = a[i] end b[#b] = group(b[#b]) a = b end
  local sRest = function(i) return table.concat(a, "|", i) end
  -- the rest of a PLACE or MOVE: the part ids its settings name (field n) are this game's, marked again for each guest
  local function withIds(i, n)
    if not a[n + 1] then return sRest(i) end
    local t = {} for s in a[n]:gmatch("%d+") do t[#t + 1] = "\3" .. s .. "\4" end
    return table.concat(a, "|", i, n - 1) .. "|" .. table.concat(t, ",") .. "|" .. table.concat(a, "|", n + 1)
  end
  if c == "PLACE" then
    local r = {} for part in (tostring(res) .. "|"):gmatch("(.-)|") do r[#r + 1] = part end   -- OK|PLACE|theirs|mine
    out("PLACE|" .. tostring(r[4]) .. "|" .. withIds(3, 14), nFromK)
  elseif c == "PARTS" or c == "CHUNKS" and a[15] and a[15] ~= "" then   -- (a selection of paths names its parts the same way)
    local nAt = c == "PARTS" and 2 or 15
    local tMine, t = {}, {}
    for x, y in tostring(res):gmatch("(%d+):(%d+)") do tMine[x] = y end
    for sItem in ((a[nAt] or "") .. "\30"):gmatch("(.-)\30") do
      local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
      if b[1] == "PLACE" then b[2] = tMine[b[2]] or "0" elseif b[1] == "MOVE" then b[2] = "\3" .. b[2] .. "\4" end
      local n = b[1] == "PLACE" and 14 or 13
      if b[n + 1] then b[n] = b[n]:gsub("%d+", "\3%0\4") end
      if b[1] == "PLACE" or b[1] == "MOVE" then b[#b] = group(b[#b]) end
      t[#t + 1] = table.concat(b, "\29")
    end
    local bBoth = false
    for sId in ((a[2] or "") .. "\30"):gmatch("MOVE\29(%d+)\29") do if HD.movedBy(tonumber(sId), nFromK) then bBoth = true end end
    local q = {} for i = 1, #a do q[i] = a[i] end
    q[nAt] = table.concat(t, "\30")
    out(table.concat(q, "|"), nFromK)
    if bBoth then HD.echo(nFromK) L("a part of it was just moved by somebody else: guest " .. nFromK .. " is told where they all stand") HD.standing(a, nFromK) end
  elseif c == "MOVE" then
    local bBoth = HD.movedBy(tonumber(a[2]), nFromK)
    if bBoth then HD.echo(nFromK) end
    out("MOVE|" .. pid(a[2]) .. "|" .. withIds(3, 13), not bBoth and nFromK or nil)
  elseif c == "DELETE" then
    local t = {} for part in a[2]:gmatch("[^,]+") do local sId, sName = part:match("^([^~]+)~?(.*)$") t[#t + 1] = pid(sId) .. "~" .. sName end
    out("DELETE|" .. table.concat(t, ","), nFromK)
  elseif c == "ZONE" and a[2] == "PART" then
    out("ZONE|PART|" .. tostring(a[3]) .. "|" .. pid(a[4]), nFromK)
  elseif c == "VENDOR" then out("VENDOR|" .. a[2] .. "|" .. ((tonumber(a[3]) or 0) ~= 0 and pid(a[3]) or tostring(a[3])), nFromK)
  elseif c == "PNAME" then out("PNAME|" .. pid(a[2]) .. "|" .. sRest(3), nFromK)
  elseif c == "BARRIER" then MPZ.sLastBarrier = api.time.GetTotalTimeUnscaled() out(sRest(1), nFromK)
  elseif c == "BLUEPRINT" then
    -- the parts it made here, to match with the ones each other guest reports
    local new = HD.placesOf(tostring(res):match("^OK|BLUEPRINT|([^|]*)"))
    for _, k in ipairs(tOthers) do local q = bpq(tBpMineOf, k) q[#q + 1] = new end
    out(sRest(1), nFromK)
  else
    out(sRest(1), nFromK)
  end
end
HD.pump = function()
  local co, coFrom, coA
  local bAsked = false
  local sAnim, kAnim   -- the newest animal positions that arrived: the older ones are out of date
  -- The host's clock arrives every second, and it is compared with this game's clock at the moment it is READ. Behind a row
  -- of actions still to apply (a brush stroke of the terrain tool is dozens of edits, each one several frames), it was read
  -- seconds after it was sent: the guest believed it was ahead, nearly stopped its simulation, then ran at up to four times
  -- the speed to catch up (seen by hand, 24/12/2026). A clock sets the speed only when it is read as it arrives: nothing was
  -- waiting at the reading before it, and no action of several frames ran since. One that waited still brings the money and
  -- the weather, and puts the simulation back to its ordinary speed until a clock read in time says more (simsync.lua).
  local bFresh = false
  -- A guest is told that a new zoo comes while the changes of the others still wait to be made here. Each of them could wait 17 s for a
  -- preview that never ends: the zoo was looked at three and a half minutes later, and this player went on in a zoo nobody shared any
  -- more (a log of 26/12/2026). What comes is read while an action runs: a new zoo holds all those changes, so they are dropped, the
  -- action that waits gives up, and the zoo is loaded at once. What the link says (chat, list of players) is kept.
  if not HD.bAgainPump then HD.bNewZoo = nil end
  HD.lookAhead = function(co)
    local K = MPZ.Link
    if HD.bNewZoo and #(K.tAhead or {}) == 0 then HD.bNewZoo = nil end   -- (the connection was lost before it was looked at)
    local bEarly = HD.bSettling or HD.bPace   -- (the chat and the list of players do not wait)
    if not co and not bEarly or HD.bNewZoo or not bLink or K.sRole ~= "guest" and not bEarly or K.bHold or K.sState ~= "idle" then return end
    K.tAhead = K.tAhead or {}
    for _ = 1, 200 do
      local n = N.poll()
      K.Seen(n)
      if n < 0 then return end
      local s, k = readFrame(n), N.from()
      if s:sub(1, 13) == "RESYNC|BEGIN|" then
        local t, nWas = {}, #K.tAhead
        for _, e in ipairs(K.tAhead) do if tLinkCmd[e.s:match("^[^|]*")] then t[#t + 1] = e end end
        t[#t + 1] = { s = s, k = k }
        K.tAhead, HD.bNewZoo = t, true
        for i = #tInject, 1, -1 do tInject[i] = nil end
        L("a new zoo is announced: " .. (nWas + 1 - #t) .. " change(s) that waited are dropped, they are in that zoo")
        return   -- (what follows is the zoo itself: read once this one is looked at)
      end
      local c = s:match("^[^|]*")
      if HD.bSettling and (c == "ANIM" or c == "APOS") then   -- (out of date by then)
      elseif bEarly and (HD.tAtOnce[c] or c == "HANDOFF" and K.sRole == "guest") then
        local ok, err = pcall(K.OnFrame, s, k)
        if not ok then L("link frame error " .. tostring(err)) end
        if bStop or MPZ.nPumpGen ~= nPumpGen then return end
      else K.tAhead[#K.tAhead + 1] = { s = s, k = k } end
    end
  end
  -- A player comes back from the hub, or its session has just started: ten minutes of the others' building reached such a game at once, in
  -- the very second it was getting going again, with the animals it brought in hand. It stopped at the first of them (26/12/2026). Nothing is
  -- done to the zoo for three seconds, nor while the game asks where the new animals go (a minute and a half at most); then what waited is
  -- done one action at a time, with a rest between two.
  HD.tAtOnce = { HELLO = true, BYE = true, KA = true, LOBBY = true, CHAT = true, REPORT = true }
  HD.tSettle, HD.bSettling, HD.bPace, HD.nPaceAt = not HD.bAgainPump and api.time.GetTotalTimeUnscaled() or nil, nil, nil, 0
  HD.tBorn = HD.tSettle or HD.tBorn
  HD.settle = function()
    local K = MPZ.Link
    if bLink and K.tBackAt then HD.tSettle, K.tBackAt = K.tBackAt, nil end
    if not HD.tSettle or not bLink or MPZ.bNoSettle then return false end
    local n = api.time.GetTotalTimeUnscaled() - HD.tSettle
    if not HD.bNewZoo and (n < 3 or n < 90 and K.Placing and K.Placing()) then return true end
    HD.tSettle, HD.tBorn = nil, api.time.GetTotalTimeUnscaled()
    local nWait = #tInject + #(K.tAhead or {})
    HD.bPace = nWait > 0
    if nWait > 0 then L("settled after " .. string.format("%.1f", n) .. " s: " .. nWait .. " frame(s) that waited are done one at a time") end
    return false
  end
  local sHeld, kHeld, coBat   -- what came behind edits that waited; those edits, while their change is being made
  local coSeen
  if HD.bAgainPump then   -- (the one before was left by the game in the middle of an action: HD.lost)
    HD.bAgainPump = nil
    local x, pt = HD.tDoing, HD.ptRemote
    HD.ptRemote = nil
    if pt ~= nil and tUndoPrev.IsPreviewingChangeList() then pcall(tUndoPrev.CancelPreview, pt) end
    HD.payBack()
    if x then
      coFrom, coA, coBat, HD.bGivingUp = x.k, x.a, x.ba, true
      HD.tCo, HD.nCoFrames = api.time.GetTotalTimeUnscaled(), 0
      co = coroutine.create(function() if x.bRelease then bSusp = false else release() end error("given up, the game left it in the middle", 0) end)
    end
  end
  while not bStop and not MPZ.bCoopStop and MPZ.nPumpGen == nPumpGen do
    MPZ.nCoopBeat = MPZ.nTicks
    if HD.bPutDown and not co then
      HD.bPutDown = nil
      local ok, err = pcall(function() require("Editors.Shared.BaseEditMode").SetNewMode("Select") end)
      L("local tool put down -> " .. tostring(ok) .. (ok and "" or " " .. tostring(err)))
    end
    HD.ticketWatch()
    pcall(HD.trackWatch)
    if HD.nHandCheck then if MPZ.nTicks > HD.nHandCheck then HD.nHandCheck = nil else pcall(HD.fenceHand) end end
    if MPZ.sCoopPeer and not tMapped[1] and MPZ.nTicks % 300 == 1 or MPZ.sCoopPeer and not tMapped[1] and not bAsked then bAsked = true N.send("IDS|ASK") end
    if MPZ.nTicks % 60 == 0 then lateFlush() HD.laterTick() pcall(HD.mendTick) pcall(HD.fenceTick) if HD.noPathTick then HD.noPathTick() end end
    if co ~= coSeen then coSeen = co MPZ.Coop.tAct = co and api.time.GetTotalTimeUnscaled() or nil end   -- (since when: link.lua)
    if co then bFresh = false end   -- (an action of several frames is running: what is read after it has waited)
    HD.bSettling = not co and HD.settle()
    local bAway = HD.away()
    if MPZ.nGoing and (bAway or api.time.GetTotalTimeUnscaled() - MPZ.nGoing > 5) then MPZ.nGoing = nil end   -- (it is there, or did not go after all)
    if bAway and HD.tBat and not co then
      -- (edits that waited to be made in one change: asked again once the zoo is back, before what came after them)
      local ba, t = HD.tBat, {}
      HD.tBat = nil
      for _, x in ipairs(ba.tA) do for _, y in ipairs(x.tBefore or {}) do t[#t + 1] = table.concat(y, "|") end t[#t + 1] = table.concat(x, "|") end
      for i = #t, 1, -1 do table.insert(tInject, 1, { s = t[i], k = ba.k }) end
      MPZ.Coop.bBusy = false
      L("the zoo is in the background: " .. #t .. " edit(s) of the ground wait until it is back")
    end
    HD.lookAhead(co)
    if bStop or MPZ.nPumpGen ~= nPumpGen then break end
    -- everything that arrived is applied in this frame, in order, up to an action that needs several frames: with one message
    -- per frame, a slow PC (15 frames a second), or a host with many guests, fell further and further behind the others
    -- (a change begun before the zoo went into the background goes on once it is back: finished there, its preview never ended)
    for _ = 1, (HD.bSettling or bAway and co and not HD.bNewZoo) and 0 or 60 do
      if HD.bPace and not co and MPZ.nTicks - HD.nPaceAt < 8 then break end
      local bGot, bKeep, bPut = co ~= nil, false, false
      local bHoldNow = bLink and (MPZ.Link.bHold or MPZ.Link.bQuiet or MPZ.nGoing ~= nil or bAway)   -- (bQuiet: the zoo is about to be saved)
      if not co and (HD.tBat or not bHoldNow) then
        local s, k = nil, 1
        bKeep = bLink and not bHoldNow and not sHeld and HD.keeps(MPZ.Link, #tInject)
        if bHoldNow then   -- (edits still wait: made first, nothing more is read)
        elseif sHeld then s, k = sHeld, kHeld sHeld = nil
        elseif bKeep then   -- (a piece is in hand: only what is still to read is looked at)
        else s = table.remove(tInject, 1) end
        if type(s) == "table" then k, s = s.k or 1, s.s end   -- kept while this player was in the hub, with its sender
        if not s and not bHoldNow then
          local e, n = bLink and not bKeep and MPZ.Link.tAhead and table.remove(MPZ.Link.tAhead, 1), nil
          if e then s, k, n = e.s, e.k, #e.s
            if s:sub(1, 13) == "RESYNC|BEGIN|" then HD.tBat = nil end   -- (edits that waited: they are in the zoo that comes)
          else
            n = N.poll()
            if bLink then MPZ.Link.Seen(n) end
            if n >= 0 then s = readFrame(n) k = N.from() end
            if bKeep and s and HD.waits(MPZ.Link, s, k) then s, bPut = nil, true end
          end
          if s and s:sub(1, 5) == "ANIM|" and not tLinkCmd.ANIM then sAnim, kAnim = s, k s = false   -- applied once nothing else waits
          elseif s and s:sub(1, 4) == "SIM|" and not bFresh and not MPZ.bSimInOrder and MPZ.SimSync then   -- (bSimInOrder: tests only, as before)
            MPZ.SimSync.bLate = true tStats.nSimLate = (tStats.nSimLate or 0) + 1
          elseif not s and sAnim then s, k = sAnim, kAnim sAnim = nil end
          if n < 0 then bFresh = true end
        end
        bGot = s ~= nil or bPut
        -- (a stroke that goes on: its first edit is made at once, the next ones gather for eight frames. Each made by itself, thirteen changes of the
        -- ground a second, for half a minute, came before a host's graphics driver failed, 26/12/2026)
        local bGather = HD.tBat and s == nil and not bHoldNow and MPZ.nTicks - (HD.nTerAt or -99) < 8 and #HD.tBat.tA < HD.batMost()
        if HD.tBat and s ~= false and not bGather and not HD.batGoes(HD.tBat, s, k) then
          -- the edits that wait are made now, in one change; what came after them is looked at once they are
          local ba = HD.tBat
          HD.tBat = nil
          sHeld, kHeld = s, k
          if type(s) == "string" and s:sub(1, 4) == "SIM|" and not MPZ.bSimInOrder and MPZ.SimSync then MPZ.SimSync.bLate = true tStats.nSimLate = (tStats.nSimLate or 0) + 1 end   -- (read after that change: no longer fresh)
          s, bGot = nil, true
          coFrom, coA, coBat = ba.k, ba.tA[1], ba
          HD.tDoing = { k = ba.k, a = ba.tA[1], ba = ba }
          HD.nTerAt = MPZ.nTicks
          MPZ.Coop.bBusy = true
          HD.tCo, HD.nCoFrames = api.time.GetTotalTimeUnscaled(), 0
          co = coroutine.create(function()
            local ok, r = pcall(function()
              local r = HD.terCommit(ba.h, #ba.tA)
              if tostring(r):sub(1, 8) == "REFUSED|" and HD.lend() then   -- (as for every other action: paid for in the game it comes from)
                local okR, r2 = pcall(HD.terCommit, ba.h, #ba.tA)
                HD.payBack()
                if okR then r = r2 end
              end
              return r
            end)
            if ok and tostring(r):sub(1, 3) == "OK|" then for _, x in ipairs(ba.tA) do HD.step(x[9] == "fix" and "~" or "?TERRAIN") end end   -- (the player who made them counts one for each)
            HD.giveBack(not ok) if not ok then error(r, 0) end return r end)
        end
        if s and tLinkCmd[s:match("^[^|]*")] then
          if bLink then local ok, err = pcall(MPZ.Link.OnFrame, s, k) if not ok then L("link frame error " .. tostring(err)) end end
          s = nil
        end
        if s and k ~= 0 and bLink and MPZ.Link.sRole == "host" and not (MPZ.Link.tPeers[k] and MPZ.Link.tPeers[k].bHello) then s = nil end   -- no valid HELLO (version, password) yet
        if s then
          if s:sub(1, 5) ~= "ANIM|" and s ~= "OK|ANIM" and s:sub(1, 5) ~= "NARR|" and s ~= "OK|NARR" and s:sub(1, 4) ~= "SIM|" and s ~= "OK|SIM" and s:sub(1, 4) ~= "SKY|" and s ~= "OK|SKY" and s:sub(1, 7) ~= "RATING|" and s ~= "OK|RATING" and s:sub(1, 6) ~= "DRIFT|" and s ~= "OK|DRIFT" and s:sub(1, 6) ~= "LOANS|" and s ~= "OK|LOANS" and s:sub(1, 5) ~= "PINS|" and s ~= "OK|PINS" and s:sub(1, 6) ~= "NAMES|" and s ~= "OK|NAMES" and s:sub(1, 7) ~= "HEALTH|" and s ~= "OK|HEALTH" and s:sub(1, 7) ~= "FENCES|" and s ~= "OK|FENCES" and s:sub(1, 4) ~= "IDS|" and s ~= "OK|IDS" and s:sub(1, 7) ~= "DRIFTA|" and s:sub(1, 5) ~= "WHERE" and s ~= "OK|WHERE" and s:sub(1, 6) ~= "SAMEQ|" and s:sub(1, 5) ~= "GUEST" and s ~= "OK|GUESTS" then L("recv " .. s .. (k ~= 1 and (" (from " .. k .. ")") or "")) end -- the animal stream would flood the log
          local a = {}
          for part in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
          local h = MPZ.Coop.H[a[1]]
          if tReply[a[1]] then
            -- answer to one of our own actions: count it, and learn the peer's id of a part we placed
            tStats[tReply[a[1]]] = tStats[tReply[a[1]]] + 1
            -- an undo the other game could not do (it loaded the zoo again since: its own history is empty): this game's zoo is shared
            local sWas, bNo = HD.answer(k, a), a[1] == "ERROR" or a[1] == "REFUSED"
            if a[2] == "DELETE" then HD.delOver(k)
            elseif a[2] == "NUM" then HD.numGiven(k, tonumber(a[3])) N.send_to(k, "OK|NUMA|" .. tostring(a[3]))
            elseif a[2] == "NUMA" then HD.numRead(k, tonumber(a[3]) or 0) end
            if not HD.tHandPass[a[2] or ""] then HD.tAnsAt[k] = api.time.GetTotalTimeUnscaled() end
            if a[2] and HD.ownFirst(a[2]) and a[1] == "OK" then HD.bOwnFirst = true end
            if a[2] == "BLUEPRINT" and bNo and tMapped[k] then
              local mine = HD.bpNo(k)
              -- (a guest's building that the host does not take is taken away here, as an object is: it stood in this zoo only)
              if MPZ.sCoopPeer and a[1] == "REFUSED" and a[3] ~= "synchronising" then
                local t = {}
                for id in pairs(mine) do if exists(id) then t[#t + 1] = id .. "~" .. tostring(placementAPI:GetPartResourceName(id)) end end
                if #t > 0 then
                  L("a building refused by the host: taken away here too, " .. #t .. " part(s)")
                  tInject[#tInject + 1] = "DELETE|" .. table.concat(t, ",")
                  if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Le jeu de l'hôte refuse le bâtiment que vous venez de poser : il est retiré.", "The host's game does not accept the building you just placed: it is taken away.", true) end
                end
              end
            end
            if a[2] == "BLUEPRINT" and bNo then HD.failed(k, a, nil, "a blueprint the other game could not place (" .. tostring(a[3]) .. ")") end
            if a[2] == "BLUEPRINT" and a[1] == "OK" and a[4] and tBpSent then
              local sent, sLakes, sTheirs = tBpSent, a[4]:match("^(-?%d+);(.*)$")
              MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
                for _ = 1, 30 do if api.task.YieldFrame() or bStop then return end end
                local okS, bSame, sWhy = pcall(bpSame, sent.sGround or bpGround(sent.x, sent.z), sTheirs or "")
                local nMine = sent.sGround and sent.nLakes or lakeCount() - sent.nLakes
                L("blueprint compared with the other game: ground " .. tostring(okS and bSame) .. " (" .. tostring(sWhy) .. "), lakes " .. nMine .. " here, " .. tostring(sLakes) .. " there")
                -- (the ground alone: the two were not looked at in the same instant. That place is compared again when nobody builds, driftsync.lua)
                if tostring(nMine) ~= tostring(sLakes) then HD.lakesAsk(k) end
              end)
            end
            if a[1] == "OK" and a[2] == "MOVE" and a[4] == "SAME" and HD.tEcho[k] then local e = HD.tEcho[k] e.c = e.c - 1 if e.c == 0 then HD.tEcho[k] = nil end end   -- (its steps are the same as here)
            if (a[1] == "REFUSED" or a[1] == "ERROR") and (a[2] == "UNDO" or a[2] == "REDO") then HD.undoRefused(k, a) end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and (a[2] == "TERRAIN" or a[2] == "LAKE" or a[2] == "STAMP") then HD.failed(k, a, sWas, "ground or water the other game could not change: " .. s:sub(1, 80)) if a[2] == "LAKE" then HD.lakesAsk(k) end end
            if a[1] == "OK" and a[2] == "SAMEQ" and HD.sameBack then pcall(HD.sameBack, k, a) end
            -- (not CloseAttraction: the tool that has just placed a ride closes its station before the others have it)
            if (a[1] == "ERROR" or a[1] == "REFUSED") and a[2] == "SET" and HD.tRideSet[a[3]] then HD.failed(k, a, sWas, "a setting of a ride the other game could not change: " .. s:sub(1, 80)) end
            if a[1] == "REFUSED" and (a[2] == "TRACK" or a[2] == "RPRINT" or a[2] == "RFIX") and HD.rideGone(a[4]) then if a[2] == "RFIX" then HD.fixAnswered(k) end a[2] = "gone" end
            if a[2] == "RFIX" and a[3] == "later" then if HD.rideFix(k, a[4], true) then a[3] = "the host's first" end end
            if a[2] == "RFIX" and a[3] ~= "the host's first" then HD.fixAnswered(k) end
            if bNo and a[2] == "RFIX" and a[3] ~= "the host's first" and a[3] ~= "synchronising" then uncovered("a ride the other game could not put right: " .. s:sub(1, 80), k, true) end
            if a[1] == "REFUSED" and (a[2] == "TRACK" or a[2] == "RPRINT") and a[3] ~= "synchronising" and HD.rideFix(k, a[4]) then if sWas then HD.tTold[k .. sWas] = nil end a[2] = "put right" end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and (a[2] == "TRAINS" or a[2] == "TRACK" or a[2] == "RIDE" or a[2] == "RIDEDEL" or a[2] == "RIDEMOVE" or a[2] == "GATE" or a[2] == "RIDECOL" or a[2] == "RPRINT") then HD.failed(k, a, sWas, "a ride the other game could not change: " .. s:sub(1, 80)) end
            if a[1] == "OK" and a[2] == "HPRINT" then tStats.nPathSame = (tStats.nPathSame or 0) + 1 end
            if a[1] == "OK" and a[2] == "LPRINT" then tStats.nLakeSame = (tStats.nLakeSame or 0) + 1 end
            if a[1] == "REFUSED" and a[2] == "PARTS" and tostring(a[3]):sub(1, 6) == "a ride" then uncovered("a selection with a ride the other game could not move", k, true) end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and a[2] == "PIPE" and a[3] ~= "synchronising" and not (MPZ.PlumbSync and MPZ.PlumbSync.Repair and MPZ.PlumbSync.Repair(k, s)) then HD.failed(k, a, sWas, "a water pipe the other game could not join: " .. s:sub(1, 80)) end
            if a[2] == "PIPEA" or a[1] ~= "OK" and (a[2] == "PIPEQ" or a[2] == "PIPEL") then if MPZ.PlumbSync and MPZ.PlumbSync.Done then MPZ.PlumbSync.Done(k, a[3] == "again") end end
            if bNo and (a[2] == "PIPEA" or a[2] == "PIPEQ" or a[2] == "PIPEL") and a[3] ~= "synchronising" then uncovered("the water networks could not be made the same: " .. s:sub(1, 80), k, true) end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and (a[2] == "LAKEOP" or a[2] == "LPRINT") then L("a lake the other game did not cut or join the same way: " .. s:sub(1, 80)) if a[2] == "LPRINT" and MPZ.Heal then MPZ.Heal.Lakes(k, a) else HD.lakesAsk(k) end end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and (a[2] == "HANDLES" or a[2] == "HPRINT" or a[2] == "CHUNKS" or (a[2] == "PATH" or a[2] == "DELVOL" or a[2] == "DELCHUNK" or a[2] == "OUTLINE") and a[1] == "REFUSED" and a[3] ~= "synchronising") then tStats.nPathDiff = (tStats.nPathDiff or 0) + 1 if not HD.pathNo(a, sWas) then HD.failed(k, a, sWas, "a path the other game did not change the same way: " .. s:sub(1, 80)) end end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and a[2] == "BARRIER" and a[3] ~= "synchronising" or a[1] == "OK" and a[2] == "BARRIER" and s:find("|odd", 1, true) then
              -- (the host tells how it looks in its zoo, to that guest; what a guest was refused is told by the host by itself: HD.fenceAfter)
              L("a fence that did not come out the same in the other game: " .. s:sub(1, 120))
              if sWas and sWas:sub(1, 8) == "BARRIER|" then HD.fenceAsk(k, HD.fencePos(sWas)) elseif not MPZ.sCoopPeer then uncovered("a fence the other game could not build: " .. s:sub(1, 80), k, false) end
            end
            -- a move, or anything built, that failed there: nothing else compares where things stand, and it stayed different for ever
            if a[1] == "ERROR" and HD.tBuild[a[2]] and a[2] ~= "BARRIER" and a[2] ~= "TERRAIN" and a[2] ~= "STAMP" and a[2] ~= "BLUEPRINT" or a[1] == "REFUSED" and a[2] == "MOVE" and not a[4] then uncovered("a change the other game could not make: " .. s:sub(1, 80), k, false) end
            -- (an answer about the zoo that player had before it loaded this one, still on its way: its numbers mean nothing any more. Nothing
            -- that names a part is sent before the numbers are known, so no other answer comes before.)
            -- Something this guest placed and the host's game does not take, whatever was tried: it is taken away here too. It stood in this zoo
            -- only, and the whole zoo was loaded again a little later to get rid of it.
            if MPZ.sCoopPeer and a[1] == "REFUSED" and a[2] == "PLACE" and tonumber(a[3]) and exists(tonumber(a[3])) then
              local id = tonumber(a[3])
              L("refused by the host: taken away here too: " .. id)
              tInject[#tInject + 1] = "DELETE|" .. id .. "~" .. tostring(placementAPI:GetPartResourceName(id))
              if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, "Le jeu de l'hôte refuse l'objet que vous venez de poser : il est retiré.", "The host's game does not accept the object you just placed there: it is taken away.", true) end
            end
            if not tMapped[k] then
            elseif a[2] == "PLACE" and tonumber(a[3]) then
              if a[1] == "OK" then HD.told(k, tonumber(a[3]), tonumber(a[4])) end
              answered(k, { tonumber(a[3]) })
            elseif a[2] == "PARTS" then
              local t = {}
              for x, y in (tostring(a[3]) .. "," .. tostring(a[4])):gmatch("(%d+):(%d+)") do t[#t + 1] = tonumber(x) if a[1] == "OK" then HD.told(k, tonumber(x), tonumber(y)) end end
              answered(k, t)
            end
            if a[1] == "OK" and a[2] == "BLUEPRINT" and tMapped[k] then
              local t = HD.placesOf(a[3])
              local q = bpq(tBpTheirsOf, k) q[#q + 1] = t matchBlueprints(k)
            end
          elseif bLink and MPZ.Link.bHostSyncing and MPZ.Link.bPartial and MPZ.Link.sState == "saving" and not MPZ.Link.tTargets[k] and not tReply[a[1]] and a[1] ~= "ANIM" and a[1] ~= "APOS" then
            -- that guest keeps its zoo: what it does during the save is done right after it (link.lua), never refused
            MPZ.Link.tLater[#MPZ.Link.tLater + 1] = { s = s, k = k }
          elseif bLink and k ~= 0 and MPZ.Link.bHostSyncing and a[1] ~= "ANIM" and a[1] ~= "APOS" and (not MPZ.Link.bPartial and not MPZ.Link.tWait or MPZ.Link.tWait and MPZ.Link.tWait[k] or MPZ.Link.bPartial and MPZ.Link.Loading(k)) then
            -- the zoo file is on its way to this guest: an action it made before stopping would exist here only. (A guest that
            -- already loaded the new zoo plays on: its actions are applied, and the guests still loading get them afterwards.)
            L("refused during synchronisation: " .. s:sub(1, 60)) N.send_to(k, "REFUSED|" .. tostring(a[1]) .. "|synchronising")
          elseif bLink and MPZ.Link.tSpeedBefore and a[1] == "SPEED" then
            -- the game stays paused while guests load the zoo: that guest's game is paused again
            L("speed change refused while guests load the zoo") N.send_to(k, "REFUSED|SPEED|waiting for the other players")
            local hud = MPZ.Speed and MPZ.Speed.hud
            if hud then N.send_to(k, "SPEED|1|" .. tostring(hud.nTimeScaleIndex)) end
          elseif h then
            tStats.nRecv = tStats.nRecv + 1
            if not tostring(a[1]):find("Q$") then tStats.nAct = (tStats.nAct or 0) + 1 end   -- (questions change nothing: driftsync.lua)
            coFrom, coA, coBat = k, a, nil
            HD.tDoing = { k = k, a = a }
            if a[1] == "MOVE" or a[1] == "PARTS" then HD.bMovedSince = true end
            a.bBat = true
            HD.tCo, HD.nCoFrames = api.time.GetTotalTimeUnscaled(), 0
            MPZ.Coop.bBusy = true
            -- What builds something puts this player's tool aside before it looks at anything: it used to look for a part or a path, wait some
            -- frames, then use it, and this player could have deleted it meanwhile.
            co = coroutine.create(function()
              local sStep
              -- (every message of a session's first seconds is named before it is done: three games of a guest stopped there on 26/12/2026, and
              -- no log could tell at which one)
              if HD.tBorn and api.time.GetTotalTimeUnscaled() - HD.tBorn < 20 then L("begins " .. tostring(a[1]) .. " " .. tostring(a[2]):sub(1, 40)) end
              local ok, r = pcall(function()
                HD.nCkpt0, HD.nHist0 = HD.nCkptAll, MPZ.nHistId or 0
                if HD.tBuild[a[1]] then if a[1] ~= "TERRAIN" then acquire() end sStep = HD.stepName(table.concat(a, "|")) end
                local r = h(a)
                return HD.again(h, a, r)
              end)
              if ok and HD.tBuild[a[1]] and tostring(r):sub(1, 3) == "OK|" and not tostring(r):find("^OK|MOVE|%d+|SAME$") and not tostring(r):find("^OK|%u+|SAME|odd") and r ~= "OK|FENCEFIX|0" and not (a[1] == "TERRAIN" and a[8] == "+")
                and sStep then HD.step(sStep) end   -- (none: an undo done by its place, which has counted its step; asked again it failed, and the other guests were never told)
              if HD.tBuild[a[1]] or a[1] == "UNDO" or a[1] == "REDO" then HD.fenceHand() end
              if ok and a[1] == "RFIX" and r == "OK|RFIX" and HD.nCkpt0 ~= HD.nCkptAll then HD.step("~") end   -- (put right in this game alone)
              if ok and HD.tRideStep[a[1]] and tostring(r):sub(1, 3) == "OK|" and HD.nCkpt0 ~= HD.nCkptAll then HD.step("?" .. a[1]) end
              HD.giveBack(not ok) if not ok then error(r, 0) end return r end)
          elseif k ~= 0 then N.send_to(k, "ERROR|unknown|" .. tostring(a[1])) end
        end
      end
      if co then
        -- An action the game never finishes: everything after it waited for ever, and the two zoos drifted apart in silence. It is
        -- given up after 40 s (nothing legitimate takes that long), its preview is taken away, and the zoo is synchronised again.
        HD.nCoFrames = HD.nCoFrames + 1
        if MPZ.bFrozen then HD.tCo = api.time.GetTotalTimeUnscaled() end
        local bStuck = HD.nCoFrames > 300 and api.time.GetTotalTimeUnscaled() - HD.tCo > (HD.bNewZoo and 5 or MPZ.nStuckAfter or 40)
        if bStuck then
          L("STUCK: " .. table.concat(coA, "|"):sub(1, 200) .. " (from " .. coFrom .. ") given up after " .. HD.nCoFrames .. " frames")
          local pt = HD.ptRemote
          HD.ptRemote = nil
          if pt ~= nil and tUndoPrev.IsPreviewingChangeList() then local okP, errP = pcall(tUndoPrev.CancelPreview, pt) L("its preview is taken away -> " .. tostring(okP) .. (okP and "" or " " .. tostring(errP))) end
          local bWasRelease = HD.bGivingUp
          HD.bGivingUp = true
          HD.payBack()
          co = coroutine.create(function() if bWasRelease then bSusp = false else release() end error("given up, the game never finished it", 0) end)
          HD.tCo, HD.nCoFrames = api.time.GetTotalTimeUnscaled(), 0
        end
        bRemote = true
        nFrom = coFrom
        local ok, res = coroutine.resume(co)
        bRemote = false
        if not ok then res = "ERROR|" .. tostring(coA and coA[1]) .. "|" .. tostring(res) end
        if not ok or coroutine.status(co) == "dead" then
          co, HD.tDoing = nil, nil
          HD.nPaceAt = coA and (HD.tBuild[coA[1]] or coA[1] == "UNDO" or coA[1] == "REDO") and MPZ.nTicks or HD.nPaceAt
          local tAgain
          -- What this player moved while that action was being applied was told to the others before it, and is done here after it: when both
          -- moved the same part, the others are told again, or it stood elsewhere in their zoos.
          if HD.tAgain and HD.bMovedSince and MPZ.Link and MPZ.Link.sRole == "host" then tAgain = HD.tAgain end
          HD.tAgain = nil
          if not bSusp then HD.bMovedSince = nil end
          MPZ.Coop.bBusy = HD.tBat ~= nil   -- (edits that wait are not in the ground yet: no save now)
          if HD.bGivingUp then
            HD.bGivingUp = nil
            -- a guest asks for the host's zoo; the host, whose zoo is everybody's, sends it to the one whose action it could not do
            if not HD.bNewZoo then uncovered("an action this game never finished: " .. tostring(coA and coA[1]), coFrom, HD.tNoSee[coA and coA[1] or ""] == true) end
          end
          if HD.bNewZoo then   -- (not answered: the host forgets what it asked of this zoo, and a refusal would have it sent once more)
            coBat, sHeld = nil, sHeld and tLinkCmd[sHeld:match("^[^|]*")] and sHeld or nil
            L("dropped for the new zoo: " .. tostring(res):sub(1, 120))
          elseif res == "HOLD" then   -- (answered once the change is made)
          elseif coBat then
            local ba = coBat
            coBat = nil
            if not ba.bRel or not ok then L("reply " .. tostring(res) .. " (" .. #ba.tA .. " edits in one change)") end
            for _, x in ipairs(ba.tA) do
              N.send_to(ba.k, tostring(res))
              local okF, errF = pcall(forward, x, res, ba.k)
              if not okF then L("forward error " .. tostring(errF)) end
            end
          else
          if res ~= "OK|ANIM" and res ~= "OK|NARR" and res ~= "OK|SIM" and res ~= "OK|SKY" and res ~= "OK|RATING" and res ~= "OK|DRIFT" and res ~= "OK|LOANS" and res ~= "OK|PINS" and res ~= "OK|NAMES" and res ~= "OK|HEALTH" and res ~= "OK|FENCES" and res ~= "OK|IDS" and tostring(res):sub(1, 7) ~= "DRIFTA|" and tostring(res):sub(1, 5) ~= "WHERE" and res ~= "OK|WHERE" and res ~= "OK|GUESTS" and tostring(res):sub(1, 5) ~= "GUEST" then L("reply " .. tostring(res)) end
          HD.numAsk()
          if coFrom ~= 0 then N.send_to(coFrom, tostring(res)) end   -- (0: this game itself asked)
          local okF, errF = pcall(forward, coA, res, coFrom)
          if not okF then L("forward error " .. tostring(errF)) end
          local okA, errA = true, nil
          if coFrom ~= 0 then okA, errA = pcall(HD.fenceAfter, coFrom, coA, res) end
          if not okA then L("fence after error " .. tostring(errA)) end
          end
          if tAgain then for _, s in ipairs(tAgain) do if s:sub(1, 5) == "MOVE|" then out(s) end end end
        end
      end
      if not co and (not bGot or HD.bOwnFirst) and not HD.tBat and bSusp then   -- (nothing waits any more: the open tool gets its preview back)
        coFrom, coA, coBat = coFrom or 1, { "TOOL" }, { k = coFrom or 1, tA = {}, bRel = true }
        HD.tDoing = { k = coFrom, a = coA, bRelease = true }
        HD.tCo, HD.nCoFrames = api.time.GetTotalTimeUnscaled(), 0
        MPZ.Coop.bBusy = true
        HD.bOwnFirst = nil
        co = coroutine.create(release)
        break
      end
      if not co and not bGot and not bHoldNow then HD.bPace, HD.bDrain = nil, nil end
      if not co and not bGot and not bHoldNow and not HD.tBat and not sHeld and not HD.tWaitAt then HD.undoNow() end   -- (nothing waits any more)
      if co or not bGot or bStop or MPZ.bCoopStop or MPZ.nPumpGen ~= nPumpGen then break end
    end
    if coroutine.yield() then break end
  end
  -- (a message about the link itself, read but not looked at yet, is not lost with the session)
  if sHeld and bLink and MPZ.Link.sRole and tLinkCmd[sHeld:match("^[^|]*")] then pcall(MPZ.Link.OnFrame, sHeld, kHeld) end
  L("stopped")
end
do local _, o = HD.atTools(HD.pump) HD.oPump = o end
-- host: guest k is about to load the zoo just saved, while the others keep theirs. What was known of its game is forgotten, the parts
-- the file holds are noted, and the names this session gave to staff and zones are told before anything else.
MPZ.Coop.Rejoin = function(k)
  MPZ.Coop.Forget(k)
  HD.tPartsFor[k] = partList()
  for _, x in ipairs({ { "STAFF", MPZ.StaffSync }, { "ZONE", MPZ.ZoneSync } }) do
    local ok, s = pcall(function() return x[2] and x[2].KeysText and x[2].KeysText() end)
    if not ok then L("names of " .. x[1] .. " not read: " .. tostring(s))
    elseif s and s ~= "" then N.send_to(k, x[1] .. "|KEYS|" .. s) end
  end
  L("guest " .. k .. " loads the zoo again: " .. #HD.tPartsFor[k] .. " parts in it")
end
MPZ.Coop.Forget = function(k) HD.tOutN, HD.tInN = {}, {} HD.tSent[k] = nil for i = #HD.tLater, 1, -1 do if HD.tLater[i].k == k then table.remove(HD.tLater, i) end end HD.tPartsFor[k] = nil HD.tPlus[k] = nil HD.tAside[k], HD.tGone[k], HD.tGoing[k], HD.tDelOut[k], HD.tAliasOf[k] = nil, nil, nil, nil, nil tMapped[k] = nil tQueue[k] = nil tPend[k] = nil tPeerIdOf[k] = nil tBpMineOf[k] = nil tBpTheirsOf[k] = nil HD.tBpLate[k] = nil HD.tBpHad[k] = nil HD.tBpAt[k] = nil end
MPZ.Coop.Uninstall = function()
  -- (only while the zoo is the active world: asked in the planet hub the game reads through nothing and stops, which no pcall catches. Measured in the
  -- real game, 4 of 4, 29/12/2026. Left where it is it does nothing any more, see HD.fnPaid.)
  if HD.fnPaid then
    local okW, sW = pcall(api.world.GetActive)
    if okW and sW == "sandbox" then pcall(api.messaging.UnregisterReceiver, api.messaging.MsgType_CashSpentMessage, HD.fnPaid) end
    HD.fnPaid = nil
  end
  if HD.tHeld then pcall(HD.held) end
  if HD.fnBack then pcall(HD.fnBack) end   -- (the style lent to the path tool for the change of another player)
  HD.payBack()
  bStop = true
  if HD.unhookTools then pcall(HD.unhookTools) end
  if HD.unhookGoing then pcall(HD.unhookGoing) end
  -- (for the session that follows, or for link.lua before a load: the open tool's preview, by both its names)
  if tLoc and tLoc.bLost and tLoc.ptReal and (not tLoc.wtPrev or tUndoPrev.IsOperationComplete(tLoc.wtPrev)) then   -- (its tool is closed: nobody else will)
    HD.cancel(tLoc.ptReal)
    tLoc.ptReal = nil
  end
  MPZ.tPrevLeft = (tLoc and tLoc.ptReal ~= nil and tLoc.ptTool ~= nil and tLoc.ptReal ~= tLoc.ptTool or tLoc and tLoc.bLost and tLoc.ptReal ~= nil)   -- (bLost: closed while it was still being made, link.lua closes it once it is)
    and { bLost = tLoc.bLost, ptReal = tLoc.ptReal, ptTool = tLoc.ptTool, wtPrev = tLoc.wtPrev, sWorld = HD.worldName() } or nil
  if tLoc and tLoc.bTicket then tLoc.cl, tLoc.ptReal, tLoc.wtPrev = nil, nil, nil end   -- (a ticket still held by a tool must not keep anything of this zoo)
  local okP, errP = pcall(HD.peerLeft) if not okP then L("preview left half way: " .. tostring(errP)) end
  if MPZ.PartSet then pcall(MPZ.PartSet.Uninstall) end
  if MPZ.TrackMsg then pcall(MPZ.TrackMsg.Release) end
  rawset(ed, "CreateUndoOperationsHierarchy", prevCreate)
  if type(prevSetTerAct) == "function" then rawset(ed, "SetTerrainActionOnMoveObject", prevSetTerAct) end
  rawset(undo, "PreviewChangeList", HD.fnPreview) rawset(undo, "CommitPreview", HD.fnCommit)
  rawset(ws, "LoadBlueprintFromFile", prevLoadBp)
  for k, f in pairs(tVolPrev) do if k:sub(1, 3) == "hb:" then rawset(api.world.GetWorldAPIs().habitatboundary, k:sub(4), f) elseif k:sub(1, 3) == "st:" then rawset(api.world.GetWorldAPIs().staff, k:sub(4), f) else rawset(vol, k, f) end end
  for k, f in pairs(tGtPrev) do rawset(gt, k, f) end
  for k2, p in pairs(tPkgMade) do pcall(function() p:ReleaseContents() end) tPkgMade[k2] = nil end   -- (a stroke another player had not ended)
  for k2, o in pairs(tTrk) do pcall(function() o:ReleaseContents() end) tTrk[k2] = nil end
  rawset(ed, "CreateTerrainUndoOperationsHierarchy", prevCreateTer)
  rawset(undo, "Undo", prevUndo) rawset(undo, "Redo", prevRedo) rawset(undo, "Checkpoint", HD.fnMark0)
  if prevStampShape then rawset(api.world.GetWorldAPIs().scenery_terrain, "SetTerrainStampShape", prevStampShape) end
  for k, f in pairs(tUndoPrev) do rawset(undo, k, f) end
  for i = #(HD.tTrackHook or {}), 1, -1 do local x = HD.tTrackHook[i] pcall(rawset, x[1], x[2], x[3]) end   -- (on top of the next ones: first)
  for _, x in ipairs(HD.tRide) do pcall(rawset, x[1], x[2], x[3]) end
  for _, x in ipairs(HD.tTrackTool) do pcall(rawset, x[1], x[2], x[3]) end
  if HD.tRoofHook then for k, f in pairs(HD.tRoofHook) do if k ~= "t" then pcall(rawset, HD.tRoofHook.t, k, f) end end HD.tRoofHook = nil end
  for _, x in ipairs(HD.tTrainHook or {}) do pcall(rawset, x[1], x[2], x[3]) end
  for k, f in pairs(HD.tLakePrev or {}) do pcall(rawset, gt, k, f) end
  MPZ.bCoop = nil
  -- (the tasks end at their next frame: what they would hold until then is let go now)
  tLoc, HD.tBat, HD.tPlus, HD.tUndoAsk = nil, nil, {}, {}
  -- (the last preview's list of changes, and by it the piece that was in hand: they lived on into the next zoo, where Lua destroyed them a second
  -- or two after the load, and the game stopped. Made to happen every time in the real game, 26/12/2026.)
  HD.clLast, HD.tDown = nil, nil
  HD.selLast = nil
  HD.tRoofs, C.roofs = {}, nil
end
MPZ.Coop.tInject = tInject
MPZ.bCoop = true
return "coop started"
