-- Loads the zoo save whose custom name is MPZ.sLoadName (default "test animaux"), without the menus.
local sName = MPZ.sLoadName or "test animaux"
local m = api.game.GetEnvironment():RequireInterface("Interfaces.IParkLoadSaveManager")
local ok, saves = m:EnumerateParkSaves()
local names = {}
for i, tok in ipairs(saves or {}) do
  local n = tostring(api.save.GetSaveCustomName(tok))
  names[#names + 1] = n
  if n == sName then
    local a, b = m:LoadParkFromSaveToken(tok)
    return "load requested: " .. sName .. " -> " .. tostring(a) .. " " .. tostring(b)
  end
end
return "save not found; enumerate=" .. tostring(ok) .. " have: " .. table.concat(names, ", ")
