local ps = api.database.GetPreparedStatementInstance("ModularScenery", "GetAllShopInventoryNamesAndLabels")
api.database.BindComplete(ps)
api.database.Step(ps)
local t = api.database.GetAllResults(ps, false)
local r = {}
for i = 1, #t do r[#r+1] = tostring(t[i][1]) end
return table.concat(r, " ")
