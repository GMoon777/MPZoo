-- Logs habitat-boundary change-list operations with the data of each post/panel.
local ed = api.world.GetWorldAPIs().editors
local prev = ed.CreateUndoOperationsHierarchy
MPZ.nRec6 = 0
local function dumpData(o)
  local ok, t = pcall(function() return o:GetAllData() end)
  if not ok or type(t) ~= "table" then return tostring(o) end
  local r = {}
  for k, v in pairs(t) do r[#r + 1] = tostring(k) .. "=" .. (type(v) == "table" and "{" .. MPZ.dump(v):sub(1, 120) .. "}" or MPZ.dump(v)) end
  table.sort(r)
  return tostring(o) .. " {" .. table.concat(r, ", ") .. "}"
end
local function patchBcl(bcl)
  local mt = getmetatable(bcl)
  if type(mt) ~= "table" or rawget(mt, "MPZ_REC6") then return end
  rawset(mt, "MPZ_REC6", true)
  local names = {}
  for k, f in pairs(mt) do if type(f) == "function" and type(k) == "string" then names[#names + 1] = k end end
  table.sort(names)
  MPZ.log("BCL methods: " .. table.concat(names, " "))
  for _, name in ipairs(names) do
    if name:find("^Add") or name:find("^Change") or name:find("^Remove") then
      local f = mt[name]
      rawset(mt, name, function(self, ...)
        MPZ.nRec6 = MPZ.nRec6 + 1
        if MPZ.bRec6On and MPZ.nRec6 <= 4000 then
          local t = {}
          for i = 1, select("#", ...) do local v = (select(i, ...)) t[i] = type(v) == "userdata" and dumpData(v) or MPZ.dump(v) end
          MPZ.tRec6[#MPZ.tRec6 + 1] = name .. "(" .. table.concat(t, " ; ") .. ")"
          if #MPZ.tRec6 > 40 then table.remove(MPZ.tRec6, 1) end
        end
        return f(self, ...)
      end)
    end
  end
end
MPZ.tRec6, MPZ.bRec6On = {}, true
rawset(ed, "CreateUndoOperationsHierarchy", function(self, ...)
  local h = prev(self, ...)
  pcall(function()
    local mt = getmetatable(h)
    if not rawget(mt, "MPZ_REC6H") then
      rawset(mt, "MPZ_REC6H", true)
      local g = mt.GetHabitatBoundaryChangeList
      rawset(mt, "GetHabitatBoundaryChangeList", function(s, ...) local b = g(s, ...) pcall(patchBcl, b) return b end)
    end
  end)
  return h
end)
local undo = api.undo
local pc = undo.CommitPreview
rawset(undo, "CommitPreview", function(pt, ...)
  if #MPZ.tRec6 > 0 then
    MPZ.log("BOUNDARY commit, last ops:")
    for _, s in ipairs(MPZ.tRec6) do MPZ.log("  B " .. s:sub(1, 1500)) end
    MPZ.tRec6 = {}
  end
  return pc(pt, ...)
end)
return "recorder6 installed"
