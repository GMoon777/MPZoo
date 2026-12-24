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
  EditExistingParts = true, CloneExistingParts = true, DestroyExistingParts = true, StartEditingPart_Scenery = true, StartEditingParts_Scenery = true, GetFullUndoChangeList = true, AddBlueprintToCompositeObject = true, GetOngoingPartEdit_Scenery = true, StartEditingPart_Group = true }
local sLastBlueprint
local function started(rec, p, obj)   -- a part's edit object, for its place and its settings (partset.lua)
  p.obj = obj rec.tObjs[#rec.tObjs + 1] = p
  local PS = MPZ.PartSet
  if PS then PS.Hook(obj) PS.Started(p) if p.nFrom then PS.FromCopy(p, p.nFrom) end end
end
local function onCall(rec, name, a1, r1)
  if name == "GetFullUndoChangeList" then if r1 ~= nil then tOwner[r1] = rec end
  elseif name == "CreateNewPart" then rec.tPending[r1] = { sKind = "PLACE", sName = a1 }
  elseif name == "CloneExistingPart" then
    rec.tPending[r1] = { sKind = "PLACE", sName = api.world.GetWorldAPIs().placement:GetPartPresentedResourceName(a1), nFrom = a1 }
  elseif name == "EditExistingPart" then rec.tPending[r1] = { sKind = "MOVE" }
  elseif name == "DestroyExistingPart" then rec.tDel[#rec.tDel + 1] = a1 rec.tDelName[a1] = PL:GetPartResourceName(a1)
  elseif name == "DestroyExistingParts" then
    local ok, ids = pcall(function() return a1:GetPartIDCollection() end)
    if ok and type(ids) == "table" then for _, id in pairs(ids) do rec.tDel[#rec.tDel + 1] = id rec.tDelName[id] = PL:GetPartResourceName(id) end
    else rec.tDel[#rec.tDel + 1] = "?" .. tostring(ids) end
  elseif name == "AddBlueprintToCompositeObject" then rec.tBlueprint = { obj = a1, sPath = sLastBlueprint }
  elseif name == "StartEditingPart_Scenery" then
    local p = rec.tPending[a1]
    if p and r1 ~= nil then started(rec, p, r1) end
  -- a selection of several parts, the brush: lists of objects, in the same order
  elseif name == "EditExistingParts" then for _, c in pairs(type(r1) == "table" and r1 or {}) do rec.tPending[c] = { sKind = "MOVE" } end
  elseif name == "CloneExistingParts" then
    for _, c in pairs(type(r1) == "table" and r1 or {}) do
      rec.tPending[c] = { sKind = "PLACE", bClone = true }   -- the game does not say which part it copies: read on the copy, at the commit
    end
  elseif name == "StartEditingParts_Scenery" then
    for i, c in pairs(type(a1) == "table" and a1 or {}) do
      local p, o = rec.tPending[c], type(r1) == "table" and r1[i] or nil
      if p and o ~= nil then started(rec, p, o) end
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
      local cm = getmetatable(comp)
      if type(cm) == "table" and not rawget(cm, sMark) then
        rawset(cm, sMark, true)
        local d = rawget(cm, "Destroy")
        L("composite Destroy hook -> " .. type(d))
        if type(d) == "function" then rawset(cm, "Destroy", function(c, ...) if C.destroyed then C.destroyed(c) end return d(c, ...) end) end
      end
    end)
    if not ok then L("chunk record error " .. tostring(err)) end
  end
end
C.destroyed = function(c) tDestroyed[c] = true end
C.members = function(self, comp, tObjs)
  if tHier[self] and not bRemote and MPZ.PartSet then MPZ.PartSet.Hook(comp) MPZ.PartSet.Joined(comp, tObjs) end
end
C.remVol = function(self, id)
  local rec = tHier[self]
  if rec and not bRemote then
    if tLastRay.nVol == id and tLastRay.sHit then rec.tVolDel[#rec.tVolDel + 1] = tLastRay.sHit
    else L("NOT SENT: removal of volume " .. tostring(id) .. ", no cursor hit known for it") end
  end
end
C.after = function(self, name, a1, r1)
  local rec = tHier[self]
  if rec then local ok, err = pcall(onCall, rec, name, a1, r1) if not ok then L("record error " .. name .. " " .. tostring(err)) end end
end
C.bcl = function(self, b) local rec = tHier[self] if rec then rec.bcl = b end end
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
  local fPost = rawget(mt, "CreateAdditionalPostOpChangelists")
  if type(fPost) == "function" then
    rawset(mt, "CreateAdditionalPostOpChangelists", function(self, ...)
      local t = fPost(self, ...)
      if C.post then pcall(C.post, t) end
      return t
    end)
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
        if C.after then C.after(self, name, a1, (...)) end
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
  tHier[h] = nil local okP, eP = pcall(function() patch(h) tHier[h] = { tPending = {}, tObjs = {}, tDel = {}, tDelName = {}, tOutlines = {}, tChunks = {}, tVolDel = {}, tSplines = {}, tTerOps = {} } end) if not okP then L("patch error " .. tostring(eP)) end
  return h
end)
-- value <-> text for flat tables and scalars (no '|', ';', ',' or '=' expected in game identifiers)
local function enc(v)
  local t = type(v)
  if t == "string" then return "s" .. v elseif t == "boolean" then return v and "b1" or "b0"
  elseif t == "number" then return (math.type(v) == "integer" and "i" or "n") .. f9(v) elseif t == "nil" then return "z"
  elseif t == "vector3" then return "v" .. f9(v:GetX()) .. "," .. f9(v:GetY()) .. "," .. f9(v:GetZ())
  elseif t == "table" then
    local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. "=" .. enc(x) end
    table.sort(r) return "t" .. table.concat(r, ";")
  end
  return "u" .. tostring(v)
end
local function dec(s)
  local c, r = s:sub(1, 1), s:sub(2)
  if c == "s" then return r elseif c == "b" then return r == "1" elseif c == "i" then return math.tointeger(tonumber(r)) or tonumber(r)
  elseif c == "v" then local x, y, z = r:match("([^,]+),([^,]+),([^,]+)") return Vector3:new(tonumber(x), tonumber(y), tonumber(z))
  elseif c == "n" then return tonumber(r) elseif c == "t" then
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
local tTerAct = setmetatable({}, weakK)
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
  if c == "s" then local j = s:find(":", i, true) local n = tonumber(s:sub(i + 1, j - 1)) return (s:sub(j + 1, j + n):gsub("\1", "|")), j + n + 1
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
    for _ = 1, tonumber(body) do k, i = deser(s, i) x, i = deser(s, i) if k ~= nil then t[k] = x end end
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
-- terrain brushes: gameterrain:Add...ToChangeList(changeList, ...) on a terrain hierarchy's change list
local gt = api.world.GetWorldAPIs().gameterrain
local tTer = setmetatable({}, weakK)      -- change list / preview token -> { sFlags, tOps }
local tGtPrev, sLastTerFlags = {}, ""
local function wrapTerrainAdd(name)
  local prev = gt[name]
  tGtPrev[name] = prev
  rawset(gt, name, function(self, cl, ...)
    if not bRemote and cl ~= nil then
      local sArgs = encList(select("#", ...), ...)
      local rec = tHier[cl] or tOwner[cl]
      if rec then rec.sTerFlags = sLastTerFlags rec.tTerOps[#rec.tTerOps + 1] = name .. "|" .. sArgs .. "|" .. (tHier[cl] and "h" or "c")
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
local prevCreateTer = ed.CreateTerrainUndoOperationsHierarchy
rawset(ed, "CreateTerrainUndoOperationsHierarchy", function(self, ...)
  local h = prevCreateTer(self, ...)
  if not bRemote then tHier[h] = nil local okP, eP = pcall(function() patch(h) tHier[h] = { tPending = {}, tObjs = {}, tDel = {}, tDelName = {}, tOutlines = {}, tChunks = {}, tVolDel = {}, tSplines = {}, tTerOps = {} } end) if not okP then L("patch error " .. tostring(eP)) end end
  return h
end)
local function xform(o)
  local p, q = o:GetPosition(), o:GetQuaternion()
  local f, u = q:GetF(), q:GetU()
  return table.concat({ f9(p:GetX()), f9(p:GetY()), f9(p:GetZ()), f9(f:GetX()), f9(f:GetY()), f9(f:GetZ()),
    f9(u:GetX()), f9(u:GetY()), f9(u:GetZ()), f9(o.GetScale and o:GetScale() or 1) }, "|")
end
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
local tBpMineOf, tBpTheirsOf = {}, {}   -- per peer: new parts of each blueprint placed here / reported by that peer, oldest first
local function bpq(t, k) k = k or 1 t[k] = t[k] or {} return t[k] end
local function matchBlueprints(k)
  k = k or 1
  local tBpMine, tBpTheirs, tPeerId = bpq(tBpMineOf, k), bpq(tBpTheirsOf, k), idsOf(k)
  while #tBpMine > 0 and #tBpTheirs > 0 do
    local mine, theirs = table.remove(tBpMine, 1), table.remove(tBpTheirs, 1)
    local g, r, nSkip = {}, {}, 0
    for id, sName in pairs(theirs) do g[sName] = g[sName] or { m = {}, t = {} } table.insert(g[sName].t, id) end
    for id, sName in pairs(mine) do g[sName] = g[sName] or { m = {}, t = {} } table.insert(g[sName].m, id) end
    for sName, x in pairs(g) do
      table.sort(x.m) table.sort(x.t)
      if #x.m == #x.t then for i, id in ipairs(x.m) do tPeerId[id] = x.t[i] r[#r + 1] = x.t[i] .. ":" .. id end
      else nSkip = nSkip + #x.m end
    end
    L("blueprint ids matched=" .. #r .. " unmatched=" .. nSkip .. " (peer " .. k .. ")")
    if #r > 0 then N.send_to(k, "IDMAP|" .. table.concat(r, ",")) end
    if MPZ.CoopFlush then MPZ.CoopFlush(k) end
  end
end
-- sends to every peer, each with its own ids for the parts marked by pid(); a peer that does not know one of them gets nothing
-- What goes to one peer goes in order. A message waits (tQueue) until that peer's numbers are known; and, after that, while it names a part
-- whose own message was sent but not answered yet: the answer brings the number (tPend).
local tPend = {}
local uncovered
local function trySend(k, s)   -- true: gone (or lost for good), false: it has to wait
  if not tMapped[k] then return false end
  local bMissing, bWait = false, false
  local tP = tPend[k] or {}
  local bBp = #bpq(tBpMineOf, k) > 0   -- a blueprint whose parts that peer has not told yet
  local function num(id, sNone) local t = theirId(k, id) if t then return tostring(t) end if tP[tonumber(id)] or bBp then bWait = true else bMissing = sNone == nil or bMissing end return sNone or "?" end
  -- \1id\2: without it the message means nothing. \3id\4: only that setting, or that item of a list, is dropped
  local bList, nNone = s:sub(1, 6) == "PARTS|", 0
  local sK = s:gsub("\3(%d+)\4", function(id) local r = num(id, "0") if r == "0" then nNone = nNone + 1 end return r end):gsub("\1(%d+)\2", function(id) return num(id) end)
  if bWait then return false end
  if bMissing or bList and nNone > 0 then
    tStats.nLost = (tStats.nLost or 0) + 1
    if uncovered and not MPZ.bInCommit then uncovered("a part peer " .. k .. " does not have") end   -- (in a commit, it is counted there)
  end
  if bMissing then L("NOT SENT to peer " .. k .. " (it does not know a part of it): " .. sK:sub(1, 80)) return true end
  local n = s:match("^PLACE|(%d+)|")
  if n or bList then
    tP = tPend[k] or {} tPend[k] = tP
    if n then tP[tonumber(n)] = api.time.GetTotalTimeUnscaled() end
    if bList then for id in s:gmatch("PLACE\29(%d+)\29") do tP[tonumber(id)] = api.time.GetTotalTimeUnscaled() end end
  end
  L("send to " .. k .. " " .. sK:sub(1, 400) .. " -> " .. tostring(N.send_to(k, sK)))
  return true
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
  if MPZ.bCoopMute then L("MUTED (test of the drift watch): " .. s) return end   -- tests only: makes the two zoos differ on purpose
  tStats.nSent = tStats.nSent + 1
  for _, k in ipairs(peers()) do
    if k ~= nExcept then
      local q = tQueue[k]
      if q or not trySend(k, s) then if not q then q = {} tQueue[k] = q end q[#q + 1] = s end
    end
  end
end
-- the answer to a PLACE or PARTS came: the numbers it brought may free what waits
local function answered(k, ids) local tP = tPend[k] if tP then for _, id in ipairs(ids) do tP[id] = nil end end flush(k) end
local function lateFlush()   -- an answer that never came: no reason to keep the rest back
  local t = api.time.GetTotalTimeUnscaled()
  for k, tP in pairs(tPend) do
    local b = false
    for id, t0 in pairs(tP) do if t - t0 > 30 then tP[id] = nil b = true end end
    if b then flush(k) return end
  end
end
MPZ.CoopFlush = flush
local undo = api.undo
local fnAfterCommit
local sUncovered   -- set while a change no message describes is being prepared (see uncovered() below)
local function clearUncovered() sUncovered = nil end
local prevPreview, prevCommit, prevUndo, prevRedo = undo.PreviewChangeList, undo.CommitPreview, undo.Undo, undo.Redo
local function afterPreview(cl, wt, pt, ...)
  local rec = tOwner[cl] if rec and pt ~= nil then tOwner[pt] = rec end
  local ter = tTer[cl] if ter and pt ~= nil then tTer[pt] = ter end
  if tPost[cl] and pt ~= nil then tPost[pt] = true end
  return wt, pt, ...
end
-- The game allows one preview at a time, and an open tool keeps its preview for as long as it is open.
-- To apply a peer action meanwhile, the local preview is cancelled (the tool keeps its token), the action is
-- applied, then the same change list is previewed again and the tool's token is mapped to the new one.
local tAlias = setmetatable({}, weakK)   -- token the game holds -> slot { cl, ptReal }
local tLoc, bSusp = nil, false
local tUndoPrev = {}
for _, k in ipairs({ "CancelPreview", "CanCommitPreview", "CanCommitPreviewApprox", "GetCommitFailReasons", "IsPreviewingChangeList" }) do tUndoPrev[k] = undo[k] end
rawset(undo, "PreviewChangeList", function(cl, ...)
  if bRemote then return prevPreview(cl, ...) end
  if bSusp then return nil, nil end   -- same answer as when the undo system is busy: the game tries again next frame
  local wt, pt = prevPreview(cl, ...)
  if pt ~= nil then tLoc = { cl = cl, ptReal = pt, ptTool = pt } tAlias[pt] = tLoc end
  return afterPreview(cl, wt, pt)
end)
rawset(undo, "CancelPreview", function(pt, ...)
  if not bRemote then clearUncovered() end
  local sl = not bRemote and tAlias[pt]
  if not sl then return tUndoPrev.CancelPreview(pt, ...) end
  tAlias[pt] = nil
  if tLoc == sl then tLoc = nil end
  if sl.ptReal then return tUndoPrev.CancelPreview(sl.ptReal, ...) end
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
for _, k in ipairs({ "CanCommitPreview", "CanCommitPreviewApprox", "GetCommitFailReasons" }) do
  rawset(undo, k, function(pt, ...)
    if k ~= "GetCommitFailReasons" and not bRemote and MPZ.Link and MPZ.Link.Handing and MPZ.Link.Handing() then return false end
    local sl = not bRemote and tAlias[pt]
    if not sl and not bRemote and pt ~= nil and tLoc == nil and tUndoPrev.IsPreviewingChangeList() then sl = learn(pt) end
    if not sl then return tUndoPrev[k](pt, ...) end
    if not sl.ptReal then return nil end   -- suspended: "not known yet"
    return tUndoPrev[k](sl.ptReal, ...)
  end)
end
rawset(undo, "IsPreviewingChangeList", function(...)
  if bRemote then return tUndoPrev.IsPreviewingChangeList(...) end
  return bSusp or tUndoPrev.IsPreviewingChangeList(...)
end)
-- called by a peer-action handler before it previews: takes the preview away from the local tool
local function acquire()
  bSusp = true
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
      sl.wtDone = tUndoPrev.CancelPreview(sl.ptReal)
      sl.ptReal = nil
      n = 0
      while sl.wtDone and not api.undo.IsOperationComplete(sl.wtDone) and n < 600 do coroutine.yield() n = n + 1 end
      if n >= 600 then L("local tool: its preview was not taken away after 600 frames, the peer action goes on") end
    end
    local bBusy = tUndoPrev.IsPreviewingChangeList()
    if bBusy then coroutine.yield() end   -- (a preview nobody told this session about: learnt when its tool asks about it)
  until not bBusy
end
-- called when the handler is over: gives the local tool its preview back
local function release()
  if not bSusp then return end
  local sl = tLoc
  if sl and not sl.ptReal and not sl.bDropped and not sl.cl then
    sl.bDropped = true
    L("local tool: its preview is not given back (opened before this session): the tool makes a new one when it moves")
  end
  if sl and not sl.ptReal and not sl.bDropped then
    L("local tool: its preview is given back")
    local wt, pt = prevPreview(sl.cl)
    local n = 0
    while (wt == nil or pt == nil) and n < 600 and tLoc == sl do coroutine.yield() n = n + 1 wt, pt = prevPreview(sl.cl) end
    if pt ~= nil and tLoc == sl then
      sl.ptReal = pt
      sl.wtPrev = wt
      L("local tool: preview back after " .. n .. " frame(s)")
      if sl.bCommit then
        L("commit asked during a suspension: done now")
        prevCommit(pt)
        if tLoc == sl then tLoc = nil end
      end
    elseif pt ~= nil then tUndoPrev.CancelPreview(pt)
    else L("could not restore the local preview") end
  end
  bSusp = false
end
-- the safety net: a change this file cannot describe to the others ends with the whole zoo being shared (link.lua)
uncovered = function(sWhy)
  if MPZ.bCoopMute then return end
  L("NOT COVERED: " .. sWhy)
  if MPZ.Link and MPZ.Link.sRole and MPZ.Link.ShareZoo then pcall(MPZ.Link.ShareZoo, "a change no message describes (" .. sWhy .. ")", 20) end
end
do
  local st = api.world.GetWorldAPIs().staff   -- the outfit of one member of the staff: not worth a reload
  for _, k in ipairs({ "SetFlexiColourForTag", "ResetFlexiColourForTag" }) do
    local prev = st and st[k]
    if type(prev) == "function" then tVolPrev["st:" .. k] = prev rawset(st, k, function(...) if not bRemote then MPZ.nQuietCommit = MPZ.nTicks end return prev(...) end) end
  end
  local hb = api.world.GetWorldAPIs().habitatboundary
  for _, k in ipairs({ "PlaceAttachableProp", "DeleteAttachableProp", "CreateNewRoofPillar", "DeleteRoofPillar" }) do
    local prev = hb and hb[k]
    if type(prev) == "function" then
      tVolPrev["hb:" .. k] = prev
      rawset(hb, k, function(...) if not bRemote then sUncovered = k end return prev(...) end)
    end
  end
end
rawset(undo, "CommitPreview", function(pt, ...)
  if not bRemote then
    local nSent0, nLost0 = tStats.nSent, tStats.nLost or 0
    MPZ.bInCommit = true
    if MPZ.Link and MPZ.Link.StillBuilding then MPZ.Link.StillBuilding() end
    local ok, err = pcall(function()
      local rec = tOwner[pt]
      if not rec then L(tPost[pt] and "commit of what the game adds after a placement (the other games make their own)" or "commit of unknown change list") return end
      for _, op in ipairs(rec.tTerOps) do out("TERRAIN|" .. tostring(rec.sTerFlags) .. "|" .. op) end
      if #rec.tTerOps > 0 then return end
      if rec.bcl then
        local ok, err = pcall(function()
          local b = rec.bcl
          local function data(o)
            local t = {}
            for k, v in pairs(o:GetAllData()) do
              local ty = type(v)
              if ty == "number" or ty == "string" or ty == "boolean" or ty == "vector3" then t[k] = v
              elseif k == "oStartControlPost" or k == "oEndControlPost" then t["id" .. k] = v:GetAllData().nEntityID end
            end
            return enc(t)
          end
          local function list(g, f) local r = {} for _, o in pairs(b[g](b) or {}) do r[#r + 1] = f(o) end return table.concat(r, "~") end
          -- "P" + a post's place, "Q" + the two ends of a panel: the entity ids are not the same in every game
          local function id(o) local d = o:GetAllData() return enc(d.vPos and "P" .. v3(d.vPos) or "Q" .. v3(d.vBasePosStart) .. ">" .. v3(d.vBasePosEnd)) end
          -- removed objects carry committed ids now; added ones only get theirs once the commit has completed
          local sRemPosts, sRemPanels = list("GetRemovedControlPosts", id), list("GetRemovedPanels", id)
          for _, g in ipairs({ "GetRemovedControlPosts", "GetRemovedPanels" }) do for _, o in pairs(b[g](b) or {}) do local n = o:GetAllData().nEntityID if n then MPZ.Coop.tFences[n] = nil end end end
          local tP, tQ = {}, {}
          for _, o in pairs(b:GetAddedControlPosts() or {}) do tP[#tP + 1] = o end
          for _, o in pairs(b:GetAddedPanels() or {}) do tQ[#tQ + 1] = o end
          if #tP + #tQ > 0 or sRemPosts .. sRemPanels ~= "" then
            fnAfterCommit = function()
              local r1, r2 = {}, {}
              for i, o in ipairs(tP) do r1[i] = data(o) end
              for i, o in ipairs(tQ) do r2[i] = data(o) end
              for _, l in ipairs({ tP, tQ }) do for _, o in ipairs(l) do local n = o:GetAllData().nEntityID if n then MPZ.Coop.tFences[n] = n end end end
              MPZ.sLastBarrier = api.time.GetTotalTimeUnscaled()
              out("BARRIER|" .. table.concat(r1, "~") .. "|" .. table.concat(r2, "~") .. "|" .. sRemPosts .. "|" .. sRemPanels)
            end
          end
        end)
        if not ok then L("barrier send error " .. tostring(err)) end
      end
      L("commit objs=" .. #rec.tObjs .. " del=" .. #rec.tDel .. " splines=" .. #rec.tSplines .. " bp=" .. tostring(rec.tBlueprint ~= nil))
      for i = #rec.tObjs, 1, -1 do
        local p = rec.tObjs[i]
        if p.bClone then
          local id = p.obj:GetPlacementPartID()
          p.sName = (PL:GetPartPresentedResourceName(id)) or nil
          if MPZ.PartSet then pcall(MPZ.PartSet.FromCopy, p, id) end
        end
        if p.sKind == "PLACE" and type(p.sName) ~= "string" then
          tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: a new part without a name") table.remove(rec.tObjs, i)
        end
      end
      if #rec.tObjs > 1 then   -- together, so that one undo takes them all back there as here
        local t = {}
        for _, p in ipairs(rec.tObjs) do
          local id = p.obj:GetPlacementPartID()
          local s = p.sKind == "PLACE" and "PLACE|" .. tostring(id) .. "|" .. tostring(p.sName) or "MOVE|\3" .. tostring(id) .. "\4"
          t[#t + 1] = (s .. "|" .. xform(p.obj) .. partText(p)):gsub("|", "\29")
        end
        out("PARTS|" .. table.concat(t, "\30"))
      else for _, p in ipairs(rec.tObjs) do
        local id = p.obj:GetPlacementPartID()
        if p.sKind == "PLACE" then out("PLACE|" .. tostring(id) .. "|" .. tostring(p.sName) .. "|" .. xform(p.obj) .. partText(p))
        elseif known(id) then out("MOVE|" .. pid(id) .. "|" .. xform(p.obj) .. partText(p))
        else tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: move of part " .. tostring(id) .. ", the peer's id for it is unknown") end
      end end
      if #rec.tChunks > 0 then
        local t, nMoved = {}, 0
        for _, c in ipairs(rec.tChunks) do if tDestroyed[c.comp] then t[#t + 1] = c.sPos else nMoved = nMoved + 1 end end
        if #t > 0 then out("DELCHUNK|" .. table.concat(t, ";")) end
        if nMoved > 0 then tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: move of " .. nMoved .. " path chunk(s)") end
      end
      for _, sHit in ipairs(rec.tVolDel) do out("DELVOL|" .. sHit) end
      for _, o in ipairs(rec.tOutlines) do
        local okX, sX = pcall(xform, o.mo or o.comp)
        local okC, sC = pcall(xform, o.comp)
        L("outline commit mo=" .. tostring(okX and sX) .. " comp=" .. tostring(okC and sC))
        out("OUTLINE|" .. o.sOutline .. "|" .. tostring(o.nClip) .. "|" .. tostring(o.nGround) .. "|" .. tostring(o.sStamp) .. "|" .. (okX and sX or sC) .. "|" .. tostring(terAct(o.comp, o.mo)))
      end
      for _, sp in ipairs(rec.tSplines) do
        out("PATH|" .. sp.sStart .. "|" .. v3(sp.obj:GetPosition()) .. "|" .. sp.sFlags .. "|" .. tostring(sp.sData) .. "|" .. tostring(sp.sOpts)
          .. "|" .. table.concat(sp.tCps, ";") .. "|" .. tostring(sp.sBorder) .. "|" .. tostring(terAct(sp.obj)))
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
        out("BLUEPRINT|" .. tostring(rec.tBlueprint.sPath) .. "|" .. xform(rec.tBlueprint.obj) .. "|" .. sFlat)
        local before, prevAfter = snapshot(), fnAfterCommit
        fnAfterCommit = function()
          if prevAfter then prevAfter() end
          local new = {} for id, sName in pairs(snapshot()) do if not before[id] then new[id] = sName end end
          for _, k in ipairs(peers()) do local q = bpq(tBpMineOf, k) q[#q + 1] = new matchBlueprints(k) end
        end
      end
      if #rec.tDel > 0 then
        local t, nLost = {}, 0
        for _, id in ipairs(rec.tDel) do
          if known(id) then t[#t + 1] = pid(id) .. "~" .. tostring(rec.tDelName[id] or "") else nLost = nLost + 1 end
        end
        if nLost > 0 then tStats.nLost = (tStats.nLost or 0) + 1 L("NOT SENT: delete of " .. nLost .. " part(s), the peer's ids for them are unknown") end
        if #t > 0 then out("DELETE|" .. table.concat(t, ",")) end
      end
    end)
    if not ok then L("commit error " .. tostring(err)) end
    MPZ.bInCommit = false
    local rec = tOwner[pt]
    local sWhy = sUncovered
    sUncovered = nil
    if not sWhy and (tStats.nLost or 0) > nLost0 then sWhy = "a part of it could not be sent" end
    if not sWhy and not tPost[pt] and tStats.nSent == nSent0 and not fnAfterCommit and not (rec and rec.bGroup and #rec.tObjs == 0) and not (MPZ.nQuietCommit and MPZ.nTicks - MPZ.nQuietCommit < 600) then
      sWhy = rec and "nothing known in it" or "unknown kind"
    end
    if sWhy then uncovered(sWhy) end
  end
  local fn = fnAfterCommit
  fnAfterCommit = nil
  local sl = not bRemote and tAlias[pt]
  if sl then
    tAlias[pt] = nil
    if sl.ptReal then pt = sl.ptReal if tLoc == sl then tLoc = nil end
    else sl.bCommit = true if not fn then return sl.wtDone end pt = nil end
  end
  if not fn then return prevCommit(pt, ...) end
  local wt = pt ~= nil and prevCommit(pt, ...) or sl.wtDone
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    while not api.undo.IsOperationComplete(wt) do if api.task.YieldFrame() or bStop then return end end
    if api.task.YieldFrame() or bStop then return end   -- the session stopped: this zoo is being replaced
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
rawset(undo, "Undo", function(...) if not bRemote then out("UNDO") MPZ.Coop.tFences = {} end return prevUndo(...) end)
rawset(undo, "Redo", function(...) if not bRemote then out("REDO") MPZ.Coop.tFences = {} end return prevRedo(...) end)

---------------------------------------------------------------- incoming: apply peer actions
local function setXform(obj, a, i, tCtx)
  local n = function(k) return tonumber(a[i + k]) end
  local vPos = Vector3:new(n(0), n(1), n(2))
  local q = Quaternion.FromFU(Vector3:new(n(3), n(4), n(5)), Vector3:new(n(6), n(7), n(8)))
  obj:SetTransform(TransformQ.FromOrPos(q, vPos), tCtx or {})
  local s = n(9)
  if s and s ~= 1 then pcall(function() obj:SetScale(s, {}) end) end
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
local function commit(clh, vPos)
  if vPos then clh:SetCashPos(vPos) end
  acquire()
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = prevPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  local b, nWait = api.undo.CanCommitPreview(pt), 0
  while b == nil and nWait < 300 do coroutine.yield() nWait = nWait + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return false
  end
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  postOps(clh)
  api.undo.Checkpoint({})
  return true
end
-- unrecorded hierarchy. The grid the game draws over a terrain edit being previewed is turned off, as every tool of the game
-- does when it makes its hierarchy (SingleFeatureUndoablePlacementModeBase.PreviewAddNew, BaseEditMode...): left on, a white
-- grid stayed over the ground of a blueprint placed by another player (seen by hand, 24/12/2026).
local function newHier()
  local h = prevCreate(ed)
  pcall(function() gt:SetTerrainEditOpGridRenderingEnabled(h:GetTerrainEditOperation(), false) end)
  return h
end
local H = {}
local nFrom = 1   -- the slot of the peer whose action is being applied (handlers learn its ids)
-- the modules send through this: an action on something that may have been built just before waits behind it for a peer that is not ready
local tAct = { SET = true, ZONE = true, STAFF = true, ANIMAL = true, MARKET = true, OPTIONS = true, DIFFICULTY = true }
local NP = setmetatable({ send = function(s)
  if tAct[s:match("^[^|]*")] then
    local bAll = true
    for _, k in ipairs(peers()) do if not tMapped[k] or tQueue[k] then bAll = false end end
    if not bAll then out(s) return #s end
  end
  return N.send(s)
end }, { __index = N })
MPZ.Coop = { H = H, N = NP, tPeerId = tPeerId, tPeerIdOf = tPeerIdOf, IdsOf = idsOf, TheirId = theirId, Mapped = tMapped, Commit = commit, Out = out, Pid = pid, tStats = tStats, nBase = nBase }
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
H.PLACE = function(a)
  if not partName(a[3]) then return "REFUSED|PLACE|" .. tostring(a[2]) .. "|unknown part" end
  local clh, tok = newHier(), api.entity.CreateRequestCompletionToken()
  local c = clh:CreateNewPart(a[3], tok)
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local obj = clh:StartEditingPart_Scenery(c)
  local vPos = setXform(obj, a, 4)
  if a[15] and MPZ.PartSet then MPZ.PartSet.Apply(obj, a[14], a[15]) end
  local id = obj:GetPlacementPartID()
  local bOk = commit(clh, vPos)
  if bOk then idsOf(nFrom)[id] = tonumber(a[2]) end
  return (bOk and "OK" or "REFUSED") .. "|PLACE|" .. a[2] .. "|" .. tostring(id)
end
-- PARTS|item<30>item...   several PLACE and MOVE at once (their "|" written <29>), one change
H.PARTS = function(a)
  local clh, tok, t, tMap, nSkip = newHier(), api.entity.CreateRequestCompletionToken(), {}, {}, 0
  for sItem in ((a[2] or "") .. "\30"):gmatch("(.-)\30") do
    local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    if b[1] == "PLACE" and #b >= 13 and partName(b[3]) then t[#t + 1] = { a = b, n = 4, c = clh:CreateNewPart(b[3], tok) }
    elseif b[1] == "MOVE" and #b >= 12 and PL:GetPartResourceName(tonumber(b[2]) or 0) then t[#t + 1] = { a = b, n = 3, c = clh:EditExistingPart(tonumber(b[2]), 0, tok) }
    else nSkip = nSkip + 1 end
  end
  if #t == 0 then return "REFUSED|PARTS|nothing" end
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local vPos
  for _, x in ipairs(t) do
    local obj = clh:StartEditingPart_Scenery(x.c)
    vPos = setXform(obj, x.a, x.n)
    if x.a[x.n + 11] and MPZ.PartSet then MPZ.PartSet.Apply(obj, x.a[x.n + 10], x.a[x.n + 11]) end
    if x.a[1] == "PLACE" then tMap[#tMap + 1] = { tonumber(x.a[2]), obj:GetPlacementPartID() } end
  end
  local bOk, r = commit(clh, vPos), {}
  for i, m in ipairs(tMap) do if bOk and m[1] then idsOf(nFrom)[m[2]] = m[1] end r[i] = tostring(m[1]) .. ":" .. tostring(m[2]) end
  if nSkip > 0 then L("PARTS: " .. nSkip .. " unknown here") end
  return (bOk and "OK" or "REFUSED") .. "|PARTS|" .. table.concat(r, ",")
end
-- MOVE|localId|px|...|scale
-- a part that does not exist here must never reach the game: DestroyExistingPart on a missing id crashed it (20/12/2026)
local placementAPI = api.world.GetWorldAPIs().placement
local function exists(id) return id ~= nil and placementAPI:GetPartResourceName(id) ~= nil end
MPZ.Coop.Exists = exists
H.MOVE = function(a)
  if not exists(tonumber(a[2])) then return "REFUSED|MOVE|" .. a[2] .. "|missing" end
  local clh, tok = newHier(), api.entity.CreateRequestCompletionToken()
  local c = clh:EditExistingPart(tonumber(a[2]), 0, tok)
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local obj = clh:StartEditingPart_Scenery(c)
  local vPos = setXform(obj, a, 3)
  if a[14] and MPZ.PartSet then MPZ.PartSet.Apply(obj, a[13], a[14]) end
  return (commit(clh, vPos) and "OK" or "REFUSED") .. "|MOVE|" .. a[2]
end
-- DELETE|id,id,...
H.DELETE = function(a)
  local clh = newHier()
  local comp = clh:CreateCompositeObject({})
  local t = {}
  local ids = {}
  for s in a[2]:gmatch("[^,]+") do
    local sId, sName = s:match("^([^~]+)~?(.*)$")
    local id = tonumber(sId)
    if not exists(id) then return "REFUSED|DELETE|" .. sId .. "|missing " .. sId end
    if sName ~= "" and placementAPI:GetPartResourceName(id) ~= sName then return "REFUSED|DELETE|" .. sId .. "|is " .. tostring(placementAPI:GetPartResourceName(id)) .. " here, not " .. sName end
    ids[#ids + 1] = id
  end
  for _, id in ipairs(ids) do t[#t + 1] = clh:DestroyExistingPart(id) end
  local e = clh:StartEditingParts_Scenery(t)
  clh:AddPartsToCompositeObject(comp, e)
  local obb = comp:GetOBB()
  local vPos = obb and obb:Pos() or nil
  comp:Destroy()
  return (commit(clh, vPos) and "OK" or "REFUSED") .. "|DELETE|" .. a[2]
end
-- BLUEPRINT|file|px|...|scale  (game-provided blueprint files only)
H.BLUEPRINT = function(a)
  if not prevLoadBp(ws, a[2]) then return "REFUSED|BLUEPRINT|load failed" end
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
  local r = {} for id, sName in pairs(snapshot()) do if not tBefore[id] then r[#r + 1] = id .. "~" .. sName end end
  for _ = 1, 30 do coroutine.yield() end   -- (the ground is read once it is rebuilt)
  return "OK|BLUEPRINT|" .. table.concat(r, ",") .. "|" .. (lakeCount() - nLakes0) .. ";" .. bpGround(tonumber(a[3]) or 0, tonumber(a[5]) or 0)
end
-- IDMAP|myId:senderId,...  the sender matched the parts of a blueprint it placed with the ones created here
-- IDS|ASK   IDS|LIST|names|id,name,x,y,z;...   IDS|MAP|host's id:guest's id,...  (0: none; the others are the same)   IDS|SAME (tests)
H.IDS = function(a)
  local k = nFrom
  if a[2] == "ASK" then
    if tStartParts == nil then return "REFUSED|IDS|gone" end
    N.send_to(k, "IDS|LIST|" .. listText(tStartParts))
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
    for _, p in ipairs(tStartParts) do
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
local function pv(s) local x, y, z = s:match("([^,]+),([^,]+),([^,]+)") return Vector3:new(tonumber(x), tonumber(y), tonumber(z)) end
local function decList(s) local r, n = {}, 0 for part in (s .. "~"):gmatch("(.-)~") do n = n + 1 r[n] = dec(part) end return r, n end
-- preview + commit for hierarchies that modify volumes (paths, blueprints): the Lua side must feed the approx result back
local function commitVol(clh, tCheckpoint)
  local puppets = api.world.GetWorldAPIs().scenery_puppets
  acquire()
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = prevPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = prevPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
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
  clh:EndVolumeModificationsBlock()
  local b, n = api.undo.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return false, "approx=" .. tostring(bApprox) .. " can=" .. tostring(b)
  end
  wt = prevCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  api.undo.Checkpoint(tCheckpoint or {})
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
local function chunkAt(v)
  local best, bestD
  for _, id in ipairs(SPA:CylinderQuery(v:PlusY(-1), v:PlusY(2), 0.6, SPA.Flag_Path, 0, 32) or {}) do
    local e = id
    for _ = 1, 6 do
      local okC, b = pcall(function() return vol:IsEditableChunk(e) end)
      if okC and b then break end
      local okP, par = pcall(function() if PIH:HasParentEntityID(e) then return PIH:GetParentID(e) end return TRF:GetParent(e) end)
      if not okP or par == nil or par == e then e = nil break end
      e = par
    end
    if e then local d = (TRF:CalculateWorldPosition(e) - v):Length() if not bestD or d < bestD then best, bestD = e, d end end
  end
  return best, bestD
end
MPZ.Coop.ChunkAt = chunkAt
MPZ.Coop.DecList, MPZ.Coop.Pv = decList, pv
-- DELCHUNK|x,y,z;x,y,z;...  positions of the demolished path chunks
H.DELCHUNK = function(a)
  local ids, seen = {}, {}
  for sPos in a[2]:gmatch("[^;]+") do
    local id, d = chunkAt(pv(sPos))
    if not id or d > 0.3 then return "REFUSED|DELCHUNK|no chunk at " .. sPos .. " (nearest " .. tostring(d) .. ")" end
    if not seen[id] then seen[id] = true ids[#ids + 1] = id end
  end
  local clh = volHier()
  local comp = clh:CreateCompositeObject({})
  for _, id in ipairs(ids) do clh:AddVolumeChunkToCompositeObject(comp, id, false, false) end
  clh:EndVolumeModificationsBlock()
  comp:Destroy()
  local ok, why = commitVol(clh, {})
  return (ok and "OK" or "REFUSED") .. "|DELCHUNK|" .. #ids .. "|" .. tostring(why)
end
-- DELVOL|x,y,z  point of the path the sender removed whole (right click with a path tool)
H.DELVOL = function(a)
  local v = pv(a[2])
  local nDist, nVol = tVolPrev.Raycast(vol, v:PlusY(3), Vector3:new(0, -1, 0))
  if not nVol or not vol:IsEditableVolume(nVol) then return "REFUSED|DELVOL|no path under " .. a[2] end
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
  clh:EndVolumeModificationsBlock()
  clh:SetCashPos(vPos)
  local ok, why = commitVol(clh, {})
  return (ok and "OK" or "REFUSED") .. "|OUTLINE|" .. tostring(why)
end
-- TERRAIN|collisionflags|function|args
H.TERRAIN = function(a)
  if not tGtPrev[a[3]] then return "REFUSED|TERRAIN|unknown brush " .. tostring(a[3]) end
  local h = prevCreateTer(ed)
  local cl, op = h:GetFullUndoChangeList(), h:GetTerrainEditOperation()
  gt:SetTerrainEditOpGridRenderingEnabled(op, false)
  if a[2] ~= "" then
    local f, n = decList(a[2])
    tGtPrev.SetTerrainEditOpCollisionFlags(gt, op, table.unpack(f, 1, n))
  end
  local p, np = decList(a[4])
  tGtPrev[a[3]](gt, a[5] == "h" and h or cl, table.unpack(p, 1, np))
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
  api.undo.Checkpoint({})
  return "OK|TERRAIN"
end
-- BARRIER|added posts|added panels|removed post ids|removed panel ids   (ids are the sender's entity ids)
local hb = api.world.GetWorldAPIs().habitatboundary
MPZ.Coop.tBoundaryMap = MPZ.Coop.tBoundaryMap or {}
MPZ.Coop.tFences = {}   -- entity ids of the posts and panels made in this session, in this game
local tBMap = MPZ.Coop.tBoundaryMap
local function fenceAt(v, w) return v and w and math.abs(v:GetX() - w:GetX()) < 0.05 and math.abs(v:GetY() - w:GetY()) < 0.05 and math.abs(v:GetZ() - w:GetZ()) < 0.05 end
local function allFences()
  local tAll, tSeen = {}, {}
  local function add(o)
    local okD, d = pcall(function() return o:GetAllData() end)
    if okD and type(d) == "table" and d.nEntityID and not tSeen[d.nEntityID] then tSeen[d.nEntityID] = true tAll[#tAll + 1] = { o = o, d = d } return true end
  end
  local function addSelection(t) for _, x in pairs(type(t) == "table" and t or {}) do if type(x) == "table" then for o in pairs(x) do if type(o) ~= "number" and type(o) ~= "string" then add(o) end end end end end
  local WA = api.world.GetWorldAPIs()
  for _, h in ipairs(WA.habitat:GetHabitats() or {}) do pcall(function() addSelection(hb:GetBoundaryObjectsForHabitat(WA.habitat:GetHabitatIDFromEntityID(h))) end) end
  for _, e in pairs(MPZ.Coop.tFences) do
    local okE, bHit, oPanel, oPost = pcall(hb.GetBoundaryObjectFromEntity, hb, e)
    if okE and bHit and add(oPost or oPanel) then pcall(function() addSelection(hb:GetAllConnectedBoundaryObjects(oPost or oPanel)) end) end
  end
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
local function applyBarrier(a, bLocal)
  -- every post and panel that can be reached: those of the habitats, those made in this session, and what is joined to them
  local tAll
  local function all() tAll = tAll or allFences() return tAll end
  local at = fenceAt
  local function existing(id, vHint)
    if type(id) == "string" or vHint then
      local c, sA, sB = "P", nil, nil
      if type(id) == "string" then c, sA, sB = id:sub(1, 1), id:sub(2):match("^([^>]+)>?(.*)$") end
      local vA, vB = vHint or pv(sA), c == "Q" and pv(sB) or nil
      for _, x in ipairs(all()) do
        if c == "P" and x.d.vPos and at(x.d.vPos, vA) then return x.o end
        if c == "Q" and x.d.vBasePosStart and (at(x.d.vBasePosStart, vA) and at(x.d.vBasePosEnd, vB) or at(x.d.vBasePosStart, vB) and at(x.d.vBasePosEnd, vA)) then return x.o end
      end
      if type(id) == "string" or not bLocal then error("no fence at " .. (type(id) == "string" and id or v3(vHint))) end   -- never another one that happens to have that number
    end
    local bHit, oPanel, oPost = hb:GetBoundaryObjectFromEntity(tBMap[id] or id)
    if not bHit then error("no boundary object for id " .. tostring(id) .. " -> " .. tostring(tBMap[id])) end
    return oPost or oPanel
  end
  local h = bLocal and ed:CreateUndoOperationsHierarchy() or prevCreate(ed)
  -- as the game's fence tool sets its hierarchy up (HabitatBoundaryEditMode._CreateChangeListHierarchy, _HandleLakesInLimbo)
  pcall(function() h:SetBoundaryEditPreviewModeModifyVolumes(true) end)
  h:SetPerformTerrainModificationsModifyVolumes(false)
  local top = h:GetTerrainEditOperation()
  ;(tGtPrev.SetTerrainEditOpCollisionFlags or gt.SetTerrainEditOpCollisionFlags)(gt, top, true, false, false, true, true, gt.CheckLakesMode_WhenTerrainCollisionEnabled, false)
  gt:SetTerrainEditOpGridRenderingEnabled(top, false)
  local bcl = h:GetHabitatBoundaryChangeList()
  -- the water a fence cuts off or joins is kept aside by the game while the fence is edited, as with the tool
  local okLL, errLL = pcall(function()
    if hb:IsLakesInLimboEnabled() and not bcl:IsLakesInLimboEnabled() then
      bcl:SetLakesInLimboEnabled(true)
      gt:AddHabitatBoundaryLakesInLimboToChangeList(h)
    end
  end)
  if not okLL then L("fence: water kept aside -> " .. tostring(errLL)) end
  h:BeginVolumeModificationsBlock()
  local tNew, tNewPanels = {}, {}
  if a[2] ~= "" then
    for _, t in ipairs((decList(a[2]))) do
      local id = t.nEntityID t.nEntityID = nil
      local o = hb:CreateNewControlPost() o:FillData(t) bcl:AddControlPost(o)
      tNew[#tNew + 1] = { id = id, o = o }
    end
  end
  local function post(id, v) for _, p in ipairs(tNew) do if p.id == id then return p.o end end return existing(id, v) end
  if a[3] ~= "" then
    for _, t in ipairs((decList(a[3]))) do
      local id = t.nEntityID t.nEntityID = nil
      t.oStartControlPost, t.oEndControlPost = post(t.idoStartControlPost, t.vBasePosStart), post(t.idoEndControlPost, t.vBasePosEnd)
      t.idoStartControlPost, t.idoEndControlPost = nil, nil
      local o = hb:CreateNewPanel() o:FillData(t) bcl:AddPanel(o)
      tNewPanels[#tNewPanels + 1] = { id = id, o = o }
    end
  end
  local function gone(o) local n = o:GetAllData().nEntityID if n then MPZ.Coop.tFences[n] = nil end return o end
  if a[5] and a[5] ~= "" then for _, id in ipairs((decList(a[5]))) do bcl:RemovePanel(gone(existing(id))) end end
  if a[4] and a[4] ~= "" then for _, id in ipairs((decList(a[4]))) do bcl:RemoveControlPost(gone(existing(id))) end end
  h:EndVolumeModificationsBlock()
  local fPreview, fCommit = bLocal and undo.PreviewChangeList or prevPreview, bLocal and undo.CommitPreview or prevCommit
  if bLocal then wait(function() return not api.undo.IsPreviewingChangeList() end) else acquire() end
  local cl = h:GetFullUndoChangeList()
  local wt, pt = fPreview(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = fPreview(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  hb:AddCashDeltaOperation(bcl, false)
  h:SetPerformTerrainModificationsModifyVolumes(true)
  local b, n = api.undo.CanCommitPreview(pt), 0
  while b == nil and n < 300 do coroutine.yield() n = n + 1 b = api.undo.CanCommitPreview(pt) end
  if not b then
    local okR, tR = pcall(api.undo.GetCommitFailReasons, pt)
    local sR = okR and MPZ.dump(tR):sub(1, 600) or tostring(tR)
    wt = api.undo.CancelPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    return "REFUSED|BARRIER|" .. tostring(b) .. " " .. sR
  end
  wt = fCommit(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  api.undo.Checkpoint({})
  coroutine.yield()
  for _, l in ipairs({ tNew, tNewPanels }) do for _, p in ipairs(l) do
    local n = p.o:GetAllData().nEntityID
    if n then MPZ.Coop.tFences[n] = n end
    if p.id then tBMap[p.id] = n end   -- (the tests name them)
  end end
  return "OK|BARRIER|posts=" .. #tNew .. " panels=" .. #tNewPanels
end
H.BARRIER = function(a) return applyBarrier(a, false) end
-- test helper: plays a barrier message as if the local player had built it (so that it gets sent)
MPZ.Coop.LocalBarrier = function(sMsg)
  local a = {} for part in (sMsg .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
  local co = coroutine.create(function() return applyBarrier(a, true) end)
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    while true do
      local ok, r = coroutine.resume(co)
      if coroutine.status(co) == "dead" then L("local barrier -> " .. tostring(ok) .. " " .. tostring(r)) break end
      if api.task.YieldFrame() or bStop then break end
    end
  end)
end
-- test helper: applies a message here only, as if the peer had sent it (never call a handler straight from the console: it yields)
MPZ.Coop.Local = function(sMsg)
  local a = {} for part in (sMsg .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
  local h = H[a[1]]
  if not h then return "unknown " .. tostring(a[1]) end
  local co = coroutine.create(function() local ok, r = pcall(h, a) release() if not ok then error(r, 0) end return r end)
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    while true do
      local bPrev = bRemote
      bRemote = true
      local ok, r = coroutine.resume(co)
      bRemote = bPrev
      if coroutine.status(co) == "dead" then L("local -> " .. tostring(ok) .. " " .. tostring(r)) break end
      if api.task.YieldFrame() or bStop then break end
    end
  end)
  return "queued"
end
-- never start an undo/redo while the undo system is busy: doing so crashed the game (20/12/2026)
local function idle() return not api.undo.IsBusy() and not api.undo.IsPreviewingChangeList() end
H.UNDO = function() acquire() wait(idle) if not api.undo.CanUndo() then return "REFUSED|UNDO" end local t = prevUndo() wait(function() return api.undo.IsOperationComplete(t) end) return "OK|UNDO" end
H.REDO = function() acquire() wait(idle) if not api.undo.CanRedo() then return "REFUSED|REDO" end local t = prevRedo() wait(function() return api.undo.IsOperationComplete(t) end) return "OK|REDO" end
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
  TERRAIN = true, BARRIER = true, UNDO = true, REDO = true, STAFF = true, ANIMAL = true, ZONE = true, SET = true, SPEED = true, PARTS = true, MARKET = true, OPTIONS = true, DIFFICULTY = true }
local function forward(a, res, nFromK)
  if not (bLink and MPZ.Link.sRole == "host") then return end
  local tOthers = {}
  for _, k in ipairs(peers()) do if k ~= nFromK then tOthers[#tOthers + 1] = k end end
  if #tOthers == 0 or not tForward[a[1]] or tostring(res):sub(1, 3) ~= "OK|" then return end
  local c = a[1]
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
  elseif c == "PARTS" then
    local tMine, t = {}, {}
    for x, y in tostring(res):gmatch("(%d+):(%d+)") do tMine[x] = y end
    for sItem in ((a[2] or "") .. "\30"):gmatch("(.-)\30") do
      local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
      if b[1] == "PLACE" then b[2] = tMine[b[2]] or "0" elseif b[1] == "MOVE" then b[2] = "\3" .. b[2] .. "\4" end
      local n = b[1] == "PLACE" and 14 or 13
      if b[n + 1] then b[n] = b[n]:gsub("%d+", "\3%0\4") end
      t[#t + 1] = table.concat(b, "\29")
    end
    out("PARTS|" .. table.concat(t, "\30"), nFromK)
  elseif c == "MOVE" then
    out("MOVE|" .. pid(a[2]) .. "|" .. withIds(3, 13), nFromK)
  elseif c == "DELETE" then
    local t = {} for part in a[2]:gmatch("[^,]+") do local sId, sName = part:match("^([^~]+)~?(.*)$") t[#t + 1] = pid(sId) .. "~" .. sName end
    out("DELETE|" .. table.concat(t, ","), nFromK)
  elseif c == "ZONE" and a[2] == "PART" then
    out("ZONE|PART|" .. tostring(a[3]) .. "|" .. pid(a[4]), nFromK)
  elseif c == "BARRIER" then MPZ.sLastBarrier = api.time.GetTotalTimeUnscaled() out(sRest(1), nFromK)
  elseif c == "BLUEPRINT" then
    -- the parts it made here, to match with the ones each other guest reports
    local new = {} for sId, sName in tostring(res):gmatch("(%d+)~([^,]+)") do new[tonumber(sId)] = sName end
    for _, k in ipairs(tOthers) do local q = bpq(tBpMineOf, k) q[#q + 1] = new end
    out(sRest(1), nFromK)
  else
    out(sRest(1), nFromK)
  end
end
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local co, coFrom, coA
  local bAsked = false
  local sAnim, kAnim   -- the newest animal positions that arrived: the older ones are out of date
  while not bStop and not MPZ.bCoopStop and MPZ.nPumpGen == nPumpGen do
    MPZ.nCoopBeat = MPZ.nTicks
    if MPZ.sCoopPeer and not tMapped[1] and MPZ.nTicks % 300 == 1 or MPZ.sCoopPeer and not tMapped[1] and not bAsked then bAsked = true N.send("IDS|ASK") end
    if MPZ.nTicks % 60 == 0 then lateFlush() end
    -- everything that arrived is applied in this frame, in order, up to an action that needs several frames: with one message
    -- per frame, a slow PC (15 frames a second), or a host with many guests, fell further and further behind the others
    for _ = 1, 60 do
      local bGot = co ~= nil
      if not co and not (bLink and MPZ.Link.bHold) then
        local s = table.remove(tInject, 1)
        local k = 1
        if type(s) == "table" then k, s = s.k or 1, s.s end   -- kept while this player was in the hub, with its sender
        if not s then
          local n = N.poll()
          if bLink then MPZ.Link.Seen(n) end
          if n >= 0 then s = readFrame(n) k = N.from() end
          if s and s:sub(1, 5) == "ANIM|" and not tLinkCmd.ANIM then sAnim, kAnim = s, k s = false   -- applied once nothing else waits
          elseif not s and sAnim then s, k = sAnim, kAnim sAnim = nil end
        end
        bGot = s ~= nil
        if s and tLinkCmd[s:match("^[^|]*")] then
          if bLink then local ok, err = pcall(MPZ.Link.OnFrame, s, k) if not ok then L("link frame error " .. tostring(err)) end end
          s = nil
        end
        if s and bLink and MPZ.Link.sRole == "host" and not (MPZ.Link.tPeers[k] and MPZ.Link.tPeers[k].bHello) then s = nil end   -- no valid HELLO (version, password) yet
        if s then
          if s:sub(1, 5) ~= "ANIM|" and s ~= "OK|ANIM" and s:sub(1, 5) ~= "NARR|" and s ~= "OK|NARR" and s:sub(1, 4) ~= "SIM|" and s ~= "OK|SIM" and s:sub(1, 7) ~= "RATING|" and s ~= "OK|RATING" and s:sub(1, 6) ~= "DRIFT|" and s ~= "OK|DRIFT" and s:sub(1, 6) ~= "LOANS|" and s ~= "OK|LOANS" and s:sub(1, 7) ~= "HEALTH|" and s ~= "OK|HEALTH" and s:sub(1, 7) ~= "FENCES|" and s ~= "OK|FENCES" and s:sub(1, 4) ~= "IDS|" and s ~= "OK|IDS" and s:sub(1, 7) ~= "DRIFTA|" then L("recv " .. s .. (k ~= 1 and (" (from " .. k .. ")") or "")) end -- the animal stream would flood the log
          local a = {}
          for part in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
          local h = MPZ.Coop.H[a[1]]
          if tReply[a[1]] then
            -- answer to one of our own actions: count it, and learn the peer's id of a part we placed
            tStats[tReply[a[1]]] = tStats[tReply[a[1]]] + 1
            -- an undo the other game could not do (it loaded the zoo again since: its own history is empty): this game's zoo is shared
            if a[2] == "BLUEPRINT" and a[1] == "REFUSED" then uncovered("a blueprint the other game could not place (" .. tostring(a[3]) .. ")") end
            if a[2] == "BLUEPRINT" and a[1] == "OK" and a[4] and tBpSent then
              local sent, sLakes, sTheirs = tBpSent, a[4]:match("^(-?%d+);(.*)$")
              MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
                for _ = 1, 30 do if api.task.YieldFrame() or bStop then return end end
                local okS, bSame, sWhy = pcall(bpSame, bpGround(sent.x, sent.z), sTheirs or "")
                local nMine = lakeCount() - sent.nLakes
                L("blueprint compared with the other game: ground " .. tostring(okS and bSame) .. " (" .. tostring(sWhy) .. "), lakes " .. nMine .. " here, " .. tostring(sLakes) .. " there")
                if not okS or not bSame or tostring(nMine) ~= tostring(sLakes) then uncovered("the ground or the water of a blueprint is not the same in the other game") end
              end)
            end
            if a[1] == "REFUSED" and (a[2] == "UNDO" or a[2] == "REDO") then uncovered("an undo the other game could not do") end
            if (a[1] == "ERROR" or a[1] == "REFUSED") and a[2] == "BARRIER" and MPZ.sLastBarrier and api.time.GetTotalTimeUnscaled() - MPZ.sLastBarrier < 10 then MPZ.sLastBarrier = nil uncovered("a fence the other game could not build: " .. s:sub(1, 80)) end
            if a[2] == "PLACE" and tonumber(a[3]) then
              if a[1] == "OK" then idsOf(k)[tonumber(a[3])] = tonumber(a[4]) end
              answered(k, { tonumber(a[3]) })
            elseif a[2] == "PARTS" then
              local t = {}
              for x, y in tostring(a[3]):gmatch("(%d+):(%d+)") do t[#t + 1] = tonumber(x) if a[1] == "OK" then idsOf(k)[tonumber(x)] = tonumber(y) end end
              answered(k, t)
            end
            if a[1] == "OK" and a[2] == "BLUEPRINT" then
              local t = {} for sId, sName in (a[3] or ""):gmatch("(%d+)~([^,]+)") do t[tonumber(sId)] = sName end
              local q = bpq(tBpTheirsOf, k) q[#q + 1] = t
              matchBlueprints(k)
            end
          elseif bLink and MPZ.Link.bHostSyncing and a[1] ~= "ANIM" and a[1] ~= "APOS" and (not MPZ.Link.tWait or MPZ.Link.tWait[k]) then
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
            coFrom, coA = k, a
            MPZ.Coop.bBusy = true
            co = coroutine.create(function() local ok, r = pcall(h, a) release() if not ok then error(r, 0) end return r end)
          else N.send_to(k, "ERROR|unknown|" .. tostring(a[1])) end
        end
      end
      if co then
        bRemote = true
        nFrom = coFrom
        local ok, res = coroutine.resume(co)
        bRemote = false
        if not ok then res = "ERROR|" .. tostring(coA and coA[1]) .. "|" .. tostring(res) end
        if not ok or coroutine.status(co) == "dead" then
          co = nil
          MPZ.Coop.bBusy = false
          if res ~= "OK|ANIM" and res ~= "OK|NARR" and res ~= "OK|SIM" and res ~= "OK|RATING" and res ~= "OK|DRIFT" and res ~= "OK|LOANS" and res ~= "OK|HEALTH" and res ~= "OK|FENCES" and res ~= "OK|IDS" and tostring(res):sub(1, 7) ~= "DRIFTA|" then L("reply " .. tostring(res)) end
          N.send_to(coFrom, tostring(res))
          local okF, errF = pcall(forward, coA, res, coFrom)
          if not okF then L("forward error " .. tostring(errF)) end
        end
      end
      if co or not bGot or bStop or MPZ.bCoopStop or MPZ.nPumpGen ~= nPumpGen then break end
    end
    if api.task.YieldFrame() then break end
  end
  L("stopped")
end)
MPZ.Coop.Forget = function(k) tMapped[k] = nil tQueue[k] = nil tPend[k] = nil tPeerIdOf[k] = nil tBpMineOf[k] = nil tBpTheirsOf[k] = nil end
MPZ.Coop.Uninstall = function()
  bStop = true
  if MPZ.PartSet then pcall(MPZ.PartSet.Uninstall) end
  rawset(ed, "CreateUndoOperationsHierarchy", prevCreate)
  if type(prevSetTerAct) == "function" then rawset(ed, "SetTerrainActionOnMoveObject", prevSetTerAct) end
  rawset(undo, "PreviewChangeList", prevPreview) rawset(undo, "CommitPreview", prevCommit)
  rawset(ws, "LoadBlueprintFromFile", prevLoadBp)
  for k, f in pairs(tVolPrev) do if k:sub(1, 3) == "hb:" then rawset(api.world.GetWorldAPIs().habitatboundary, k:sub(4), f) elseif k:sub(1, 3) == "st:" then rawset(api.world.GetWorldAPIs().staff, k:sub(4), f) else rawset(vol, k, f) end end
  for k, f in pairs(tGtPrev) do rawset(gt, k, f) end
  rawset(ed, "CreateTerrainUndoOperationsHierarchy", prevCreateTer)
  rawset(undo, "Undo", prevUndo) rawset(undo, "Redo", prevRedo)
  for k, f in pairs(tUndoPrev) do rawset(undo, k, f) end
  MPZ.bCoop = nil
end
MPZ.Coop.tInject = tInject
MPZ.bCoop = true
return "coop started"
