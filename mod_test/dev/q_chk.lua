local h = api.world.GetWorldAPIs().editors:CreateUndoOperationsHierarchy()
local mt = getmetatable(h)
local r = {}
r[#r+1] = "nHierLog=" .. tostring(MPZ.nHierLog)
r[#r+1] = "wrapped=" .. tostring(rawget(mt,"CreateNewPart") ~= MPZ.tHierOrig.CreateNewPart)
r[#r+1] = "index=" .. tostring(rawget(mt,"__index")) .. " mt=" .. tostring(mt)
local u = {}
for k,v in pairs(api.undo) do u[#u+1] = k .. ":" .. type(v) end
table.sort(u)
r[#r+1] = "undo: " .. table.concat(u, " ")
local c = {}
for k,v in pairs(MPZ.tUndoCount or {}) do c[#c+1] = k .. "=" .. tostring(v) end
r[#r+1] = table.concat(c, " ")
return table.concat(r, "\n")
