local ed = api.world.GetWorldAPIs().editors
local ed2 = api.world.GetWorldAPIs().editors
local h1 = ed:CreateUndoOperationsHierarchy()
local m1 = getmetatable(h1)
rawset(m1, "MPZ_MARK", 1)
local m1b = getmetatable(h1)
local h2 = ed:CreateUndoOperationsHierarchy()
local m2 = getmetatable(h2)
local r = {}
r[#r+1] = "sameEditors=" .. tostring(ed == ed2)
r[#r+1] = "m1==m1b " .. tostring(m1 == m1b) .. " mark=" .. tostring(rawget(m1b, "MPZ_MARK"))
r[#r+1] = "m1==m2 " .. tostring(m1 == m2) .. " mark2=" .. tostring(rawget(m2, "MPZ_MARK"))
-- does a per-object method override take effect?
local orig = rawget(m1, "SetCashPos")
local hit = false
rawset(m1, "SetCashPos", function(self, ...) hit = true return orig(self, ...) end)
local Vector3 = require("Vector3")
local ok, e = pcall(function() h1:SetCashPos(Vector3:new(0, 0, 0)) end)
r[#r+1] = "callOverride ok=" .. tostring(ok) .. " hit=" .. tostring(hit) .. " " .. tostring(e)
r[#r+1] = "stillWrapped=" .. tostring(rawget(getmetatable(h1), "SetCashPos") ~= orig)
local okS, eS = pcall(rawset, ed, "MPZ_T", 1)
r[#r+1] = "rawset editors " .. tostring(okS) .. " " .. tostring(rawget(api.world.GetWorldAPIs().editors, "MPZ_T"))
return table.concat(r, "\n")
