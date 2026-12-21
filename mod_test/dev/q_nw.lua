-- what the game was told about the zoo it loaded (game-level manager)
local m = api.game.GetEnvironment():RequireInterface("Interfaces.INextWorldDataManager")
local function d(v, n) n = n or 0 if type(v) ~= "table" then return tostring(v) end if n > 3 then return "{..}" end
  local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. "=" .. d(x, n + 1) end table.sort(r) return "{" .. table.concat(r, ",") .. "}" end
local r = {}
for _, f in ipairs({ "GameMode", "GameDifficulty", "ScenarioCode", "ParkName", "ParkGeome", "ParkContinentEnum", "WildAreaName", "IsWildArea", "IsCareerExport",
  "FranchiseGUID", "ZooGUID", "OriginalParkName", "DevMode", "LastGameMode", "IsWorkshopSave", "ActiveSandboxPreset", "SandboxSettingsOptionValues", "GlobePinData" }) do
  local ok, a, b = pcall(function() return m["Get" .. f](m) end)
  r[#r + 1] = f .. "=" .. (ok and (d(a) .. (b ~= nil and ("/" .. d(b)) or "")) or "ERR")
end
local W = api.world.GetWorldAPIs()
r[#r + 1] = "hub=" .. tostring(select(2, pcall(function() return W.franchise:GetPlanetHubGuid() end))) .. "/" .. tostring(select(2, pcall(function() return W.franchise:GetPlanetHubType() end)))
return table.concat(r, " | ")
