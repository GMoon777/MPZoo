local m = api.game.GetEnvironment():RequireInterface("Interfaces.IParkLoadSaveManager")
local ok, saves = m:EnumerateParkSaves()
local a, b = m:LoadParkFromSaveToken(saves[1])
return "load requested: " .. tostring(a) .. " " .. tostring(b)
