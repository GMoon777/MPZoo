-- Records the operations added to change-list hierarchies (what a build command is made of).
if MPZ.bRecorder3 then return "recorder3 already installed" end
local select = select
local h = api.world.GetWorldAPIs().editors:CreateUndoOperationsHierarchy()
local mt = getmetatable(h)
MPZ.tHierOrig = {}
MPZ.nHierLog = 0
local tSeenMeta = {}
local function describe(v)
  if type(v) ~= "userdata" then return "" end
  local m = getmetatable(v)
  if type(m) ~= "table" then return "" end
  if not tSeenMeta[m] then
    tSeenMeta[m] = true
    local r = {}
    for k, x in pairs(m) do if type(x) == "function" and type(k) == "string" then r[#r + 1] = k end end
    table.sort(r)
    MPZ.log("TYPE " .. tostring(rawget(m, "_NAME")) .. " methods: " .. table.concat(r, " "))
  end
  return "<" .. tostring(rawget(m, "_NAME")) .. ">"
end
local function list(n, ...)
  local t = {}
  for i = 1, n do local v = (select(i, ...)) t[i] = MPZ.dump(v) .. describe(v) end
  return table.concat(t, " | ")
end
local tSkip = { __eq = true, __gc = true, IsEditingPlacementPart = true, CanAfford = true }
for name, fn in pairs(mt) do
  if type(fn) == "function" and type(name) == "string" and not tSkip[name] then
    MPZ.tHierOrig[name] = fn
    local function after(self, sArgs, ...)
      MPZ.nHierLog = MPZ.nHierLog + 1
      if MPZ.nHierLog <= 600 then
        MPZ.log("HIER " .. tostring(self) .. ":" .. name .. "(" .. sArgs .. ") -> " .. list(select("#", ...), ...))
      end
      return ...
    end
    rawset(mt, name, function(self, ...)
      return after(self, list(select("#", ...), ...), fn(self, ...))
    end)
  end
end
MPZ.bRecorder3 = true
return "recorder3 installed"
