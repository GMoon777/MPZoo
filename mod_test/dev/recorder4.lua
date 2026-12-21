-- Records build actions as serialisable data: operations added to a change-list hierarchy,
-- and the final state of each edited object at the moment the preview is committed.
if MPZ.bRecorder4 then return "recorder4 already installed" end
local select, rawget, rawset, getmetatable, pcall, tostring, type = select, rawget, rawset, getmetatable, pcall, tostring, type
local ed = api.world.GetWorldAPIs().editors
local weakK = { __mode = "k" }
local tHier = setmetatable({}, weakK)   -- hierarchy -> record
local tOwner = setmetatable({}, weakK)  -- change list / preview token -> record
local nextId = 0
local tNoisy = { SetCanCommitResultModifyVolumes = true, SetCashPos = true, CanAfford = true, IsEditingPlacementPart = true, GetFullUndoChangeList = true,
  GetTerrainEditOperation = true, GetHabitatBoundaryChangeList = true, AddCashDelta = true, ClearCashOperation = true }
local function args(n, ...)
  local t = {}
  for i = 1, n do t[i] = MPZ.dump((select(i, ...))) end
  return table.concat(t, ", ")
end
local function patch(h)
  local mt = getmetatable(h)
  if type(mt) ~= "table" or rawget(mt, "MPZ_PATCHED") then return end
  rawset(mt, "MPZ_PATCHED", true)
  for name, fn in pairs(mt) do
    if type(fn) == "function" and type(name) == "string" and name:sub(1, 2) ~= "__" then
      local function after(self, sArgs, ...)
        local rec = tHier[self]
        if rec then
          local n = select("#", ...)
          if name == "GetFullUndoChangeList" then
            local cl = ...
            if cl ~= nil then tOwner[cl] = rec end
          elseif tNoisy[name] then
            rec.tLast[name] = sArgs
          else
            rec.tOps[#rec.tOps + 1] = name .. "(" .. sArgs .. ") -> " .. args(n, ...)
            if name:sub(1, 16) == "StartEditingPart" or name:sub(1, 18) == "GetOngoingPartEdit" then
              local o = ...
              if o ~= nil then rec.tObjs[#rec.tObjs + 1] = { sVia = name, obj = o } end
            end
          end
        end
        return ...
      end
      rawset(mt, name, function(self, ...)
        return after(self, args(select("#", ...), ...), fn(self, ...))
      end)
    end
  end
end
local origCreate = ed.CreateUndoOperationsHierarchy
MPZ.fnOrigCreateHierarchy = MPZ.fnOrigCreateHierarchy or origCreate
rawset(ed, "CreateUndoOperationsHierarchy", function(self, ...)
  local h = origCreate(self, ...)
  local ok, err = pcall(function()
    patch(h)
    nextId = nextId + 1
    tHier[h] = { nId = nextId, tOps = {}, tLast = {}, tObjs = {} }
  end)
  if not ok then MPZ.log("REC4 patch error " .. tostring(err)) end
  return h
end)
local function q(o, m)
  local ok, v = pcall(function() return o[m](o) end)
  return ok and MPZ.dump(v) or "?"
end
local undo = api.undo
local origPreview, origCommit = undo.PreviewChangeList, undo.CommitPreview
local function afterPreview(cl, wt, pt, ...)
  local rec = tOwner[cl]
  if rec and pt ~= nil then tOwner[pt] = rec end
  return wt, pt, ...
end
rawset(undo, "PreviewChangeList", function(cl, ...) return afterPreview(cl, origPreview(cl, ...)) end)
rawset(undo, "CommitPreview", function(pt, ...)
  local ok, err = pcall(function()
    local rec = tOwner[pt]
    if not rec then MPZ.log("ACTION (unknown hierarchy) token=" .. tostring(pt)) return end
    MPZ.log("ACTION h" .. rec.nId .. " ops=" .. #rec.tOps)
    for i = 1, math.min(#rec.tOps, 40) do MPZ.log("  OP " .. rec.tOps[i]) end
    for k, v in pairs(rec.tLast) do MPZ.log("  LAST " .. k .. "(" .. v .. ")") end
    for i = 1, math.min(#rec.tObjs, 20) do
      local o = rec.tObjs[i].obj
      MPZ.log("  OBJ " .. rec.tObjs[i].sVia .. " partID=" .. q(o, "GetPlacementPartID") .. " pos=" .. q(o, "GetPosition")
        .. " quat=" .. q(o, "GetQuaternion") .. " scale=" .. q(o, "GetScale") .. " mirror=" .. q(o, "GetMirrorMask")
        .. " composite=" .. q(o, "IsCompositeObject"))
    end
  end)
  if not ok then MPZ.log("REC4 commit error " .. tostring(err)) end
  return origCommit(pt, ...)
end)
MPZ.bRecorder4 = true
return "recorder4 installed"
