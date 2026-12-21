local w = api.world.GetWorldAPIs()
local names = {}
for k, v in pairs(w) do names[#names + 1] = tostring(k) end
table.sort(names)
MPZ.log("WORLDAPIS " .. #names .. " : " .. table.concat(names, " "))
local function keys(t) local r = {} for k, v in pairs(t) do r[#r + 1] = tostring(k) .. ":" .. type(v) end table.sort(r) return table.concat(r, " ") end
local ed = w.editors
MPZ.log("editors type=" .. type(ed) .. " keys=" .. (type(ed) == "table" and keys(ed) or "-"))
local emt = getmetatable(ed)
MPZ.log("editors mt=" .. tostring(emt) .. (type(emt) == "table" and (" keys=" .. keys(emt)) or ""))
local h = ed:CreateUndoOperationsHierarchy()
local mt = getmetatable(h)
MPZ.log("hierarchy=" .. tostring(h) .. " mt keys=" .. keys(mt))
local mt2 = getmetatable(mt)
MPZ.log("mt of mt=" .. tostring(mt2) .. (type(mt2) == "table" and (" keys=" .. keys(mt2)) or ""))
MPZ.log("h.CreateNewPart=" .. tostring(h.CreateNewPart) .. " rawget=" .. tostring(rawget(mt, "CreateNewPart")))
MPZ.log("after access mt keys=" .. keys(mt))
return "ok"
