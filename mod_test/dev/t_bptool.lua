-- Probe: the game's own blueprint tool, opened and clicked by script, with every call it makes to its hierarchy, its move
-- object, the terrain and the editors written to the log (TOOL ...). MPZ.tBp = { sPath, x, z }.
local Vector3 = require("Vector3")
local W, T = api.world.GetWorldAPIs(), MPZ.tBp
local function S(s) MPZ.sBp = tostring(s) MPZ.log("TOOL " .. tostring(s)) end
local function str(v)
  local t = type(v)
  if t == "number" then return string.format("%.4g", v) elseif t == "string" then return '"' .. v:sub(1, 30) .. '"' elseif t == "boolean" or t == "nil" then return tostring(v)
  elseif t == "table" then local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. "=" .. tostring(x) if #r > 4 then break end end return "{" .. table.concat(r, ",") .. "}" end
  return t:sub(1, 1)
end
MPZ.tToolSeen, MPZ.bToolAll = {}, false
local function wrapAll(tbl, sTag, bRaw)
  if type(tbl) ~= "table" or rawget(tbl, "MPZ_TOOLTRACE") then return 0 end
  rawset(tbl, "MPZ_TOOLTRACE", true)
  local names = {}
  for k, f in pairs(tbl) do if type(k) == "string" and type(f) == "function" and k:sub(1, 2) ~= "__" then names[#names + 1] = k end end
  for _, k in ipairs(names) do
    local f = rawget(tbl, k)
    rawset(tbl, k, function(self, ...)
      if MPZ.bToolTrace then
        local a = {} for i = 1, select("#", ...) do a[i] = str((select(i, ...))) end
        local s = sTag .. ":" .. k .. "(" .. table.concat(a, ",") .. ")"
        if MPZ.bToolAll or not MPZ.tToolSeen[s] then MPZ.tToolSeen[s] = true MPZ.log("TOOL " .. (MPZ.bToolAll and "! " or "") .. s) end
      end
      return f(self, ...)
    end)
  end
  return #names
end
local B = require("Editors.Blueprint.BlueprintPlacementMode")
if not MPZ.fToolShow then
  MPZ.fToolShow = B.ShowCanBePlaced
  B.ShowCanBePlaced = function(self, h, ...)
    if MPZ.oTool ~= self then
      MPZ.oTool = self
      local n1 = wrapAll(getmetatable(h), "H")
      local n2 = self.cMoveObject and wrapAll(getmetatable(self.cMoveObject), "O")
      S("tool seen, hierarchy " .. tostring(n1) .. " functions, object " .. tostring(n2))
    end
    return MPZ.fToolShow(self, h, ...)
  end
end
S("gt " .. tostring(wrapAll(W.gameterrain, "GT")) .. " ed " .. tostring(wrapAll(W.editors, "ED")))
if not MPZ.bToolCreate then
  MPZ.bToolCreate = true
  local ed = W.editors
  local f = ed.CreateUndoOperationsHierarchy
  rawset(ed, "CreateUndoOperationsHierarchy", function(self, ...)
    local h = f(self, ...)
    if MPZ.bToolTrace then
      local mt = getmetatable(h)
      wrapAll(mt, "H")
      local fc = rawget(mt, "CreateCompositeObject")
      if fc and not rawget(mt, "MPZ_TOOLCOMP") then
        rawset(mt, "MPZ_TOOLCOMP", true)
        rawset(mt, "CreateCompositeObject", function(s2, ...) local o = fc(s2, ...) pcall(wrapAll, getmetatable(o), "O") return o end)
      end
    end
    return h
  end)
end
MPZ.bToolTrace = true
local ok, err = pcall(function()
  local M = require("Editors.Blueprint.ModeChangeRequestBlueprintPlacement")
  local mcr = M:new() mcr:Init() mcr:PlaceBlueprintFromPath(T.sPath) mcr:PerformModeChange()
end)
S("mode asked -> " .. tostring(ok) .. " " .. tostring(err))
return MPZ.sBp
