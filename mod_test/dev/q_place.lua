local w = api.world.GetWorldAPIs()
local function keys(t)
  local r = {}
  for k,v in pairs(t) do if type(v)=="function" then r[#r+1]=k end end
  table.sort(r) return table.concat(r," ")
end
return "PLACEMENT: "..keys(w.placement).."\nSCENERY: "..keys(w.scenery).."\nENTITY: "..keys(api.entity).."\nTRANSFORM: "..keys(api.transform or {})
