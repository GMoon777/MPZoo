local w = api.world.GetWorldAPIs()
local r = {}
for name, t in pairs(w) do
  local l = tostring(name):lower()
  if type(t) == "table" and (l:find("volume") or l:find("path") or l:find("terrain") or l:find("boundary") or l:find("spline")) then
    local k = {}
    for fn, v in pairs(t) do if type(v) == "function" then k[#k + 1] = fn end end
    table.sort(k)
    r[#r + 1] = "API " .. name .. " (" .. #k .. "): " .. table.concat(k, " ")
  end
end
table.sort(r)
for _, s in ipairs(r) do MPZ.log(s) end
return #r
