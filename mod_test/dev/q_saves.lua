local env = api.game.GetEnvironment()
local m = env:RequireInterface("Interfaces.IParkLoadSaveManager")
MPZ.pls = m
local ok, saves = m:EnumerateParkSaves()
MPZ.log("EnumerateParkSaves -> " .. tostring(ok) .. " " .. type(saves) .. " n=" .. tostring(saves and #saves))
MPZ.tSaves = saves
if saves then
  for i, tok in ipairs(saves) do
    MPZ.log("  save " .. i .. " name=" .. tostring(api.save.GetSaveCustomName(tok)) .. " type=" .. tostring(api.save.GetSaveType(tok)) .. " meta=" .. MPZ.dump(api.save.GetSaveMetadata(tok)))
  end
end
return "world=" .. tostring(api.world and api.world.GetActive and api.world.GetActive())
