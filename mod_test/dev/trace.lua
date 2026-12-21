-- Call trace: logs the name of every function called on api.undo, the volumes API, the editors API and any
-- operations hierarchy created while it runs (once per name per 2 s). MPZ.Trace.Stop() removes it.
if MPZ.Trace then MPZ.Trace.Stop() end
local W = api.world.GetWorldAPIs()
local tPrev, tSeen, M = {}, {}, {}
MPZ.Trace = M
local function note(s)
  local t = api.time.GetTotalTime()
  if not tSeen[s] or t - tSeen[s] > ((s:find("%.Can") or s:find("%.Is") or s:find("%.Get") or s:find("%.Has")) and 120 or 2) then tSeen[s] = t MPZ.log("TRACE " .. s) end
end
local function wrapTable(sTab, t, names)
  for _, name in ipairs(names) do
    local f = t[name]
    if type(f) == "function" then
      tPrev[#tPrev + 1] = { t = t, name = name, f = f, bRaw = rawget(t, name) ~= nil }
      rawset(t, name, function(...) note(sTab .. "." .. name) return f(...) end)
    end
  end
end
local function allNames(t)
  local r, mt = {}, getmetatable(t)
  for k, v in pairs(t) do if type(k) == "string" and type(v) == "function" then r[#r + 1] = k end end
  if type(mt) == "table" then
    for k, v in pairs(mt) do if type(k) == "string" and type(v) == "function" and k:sub(1, 2) ~= "__" then r[#r + 1] = k end end
    if type(mt.__index) == "table" then for k, v in pairs(mt.__index) do if type(k) == "string" and type(v) == "function" then r[#r + 1] = k end end end
  end
  return r
end
local nU, nV, nE = allNames(api.undo), allNames(W.volumes), allNames(W.editors)
for _, n in ipairs({ "CommitPreview", "PreviewChangeList", "CancelPreview", "Checkpoint", "CanCommitPreview", "Undo", "Redo" }) do nU[#nU + 1] = n end
for _, n in ipairs({ "CreateUndoOperationsHierarchy", "CreateTerrainUndoOperationsHierarchy" }) do nE[#nE + 1] = n end
local function uniq(t) local s, r = {}, {} for _, n in ipairs(t) do if not s[n] then s[n] = true r[#r + 1] = n end end return r end
for _, n in ipairs({ "AppendBrushHandles", "CreateMoveObjectForVolumeOutline", "CreateMoveObjectsForControlHandles", "CreateMoveObjectsForSelection",
  "CreateMoveObjectPlatformGateJoin", "CreateVolumeRoundingOperation", "AdvanceBrushPlacement", "SubdivideOutlines", "SetClipPriorityOnMoveObject",
  "SetGroundedRequestOnMoveObject", "AddGridObject", "CreateGridObject", "RemoveGridObject", "CreateSelectionFromRaycast", "CreateTrimmedSelection",
  "CreateSelectionAfterTranslation", "CreateSelectionWithMovedSitePos", "ExpandSelectionUsingRaycast", "SetStampInfoOnMoveObject", "GetVolumeOutlinesFromMoveObject",
  "GetVolumeOutline", "GetVolumeIDFromEntityID", "CreateMoveObjectForVolumeSpline" }) do nV[#nV + 1] = n end
-- operations hierarchies: wrap the methods of the first hierarchy's metatable (shared by all hierarchies)
local tHierNames = { "AddVolumeChunkToCompositeObject", "RemoveVolume", "SetMagicModeModifyVolumes", "CreateCompositeObject", "DestroyExistingPart",
  "BeginVolumeModificationsBlock", "CreateAdditionalPostOpChangelists", "ModifyParkZoneShape", "DestroyParkZone", "CreateTerrainShapeStamp" }
local bHierDone = false
local function arg(v) local t = type(v) if t == "number" or t == "boolean" or t == "string" then return tostring(v) end return t end
local prevCreateH = W.editors.CreateUndoOperationsHierarchy
tPrev[#tPrev + 1] = { t = W.editors, name = "CreateUndoOperationsHierarchy", f = prevCreateH, bRaw = rawget(W.editors, "CreateUndoOperationsHierarchy") ~= nil }
rawset(W.editors, "CreateUndoOperationsHierarchy", function(...)
  local h = prevCreateH(...)
  if not bHierDone then
    local mt = getmetatable(h)
    if type(mt) == "table" then
      bHierDone = true
      for _, name in ipairs(tHierNames) do
        local f = rawget(mt, name)
        if type(f) == "function" then
          tPrev[#tPrev + 1] = { t = mt, name = name, f = f, bRaw = true }
          rawset(mt, name, function(self, ...)
            local r = {} for i = 1, select("#", ...) do r[i] = arg((select(i, ...))) end
            MPZ.log("TRACE hier." .. name .. "(" .. table.concat(r, ", ") .. ")")
            return f(self, ...)
          end)
        end
      end
    end
  end
  return h
end)
wrapTable("undo", api.undo, uniq(nU))
wrapTable("volumes", W.volumes, uniq(nV))
wrapTable("editors", W.editors, uniq(nE))
M.Stop = function()
  for i = #tPrev, 1, -1 do local p = tPrev[i] rawset(p.t, p.name, p.bRaw and p.f or nil) end
  tPrev = {} MPZ.Trace = nil
end
return "trace on: undo=" .. #nU .. " volumes=" .. #nV .. " editors=" .. #nE
