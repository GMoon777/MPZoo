local ws = api.world.GetWorldAPIs().worldserialisation
MPZ.log("worldserialisation = " .. tostring(ws))
local sFile = "H:/Planete zoo 2/mod_test/dev/sync_test.bin"
local t0 = api.time.GetPerformanceTimer()
local ok, r1, r2 = pcall(ws.RequestSaveWorldToFile, ws, sFile, false, true)
MPZ.log("RequestSaveWorldToFile -> " .. tostring(ok) .. " " .. tostring(r1) .. " " .. tostring(r2))
local n = 0
if ok then
  repeat api.task.YieldFrame() n = n + 1 until ws:HasSaveToFileCompleted() or n > 3000
end
local ms = api.time.PerformanceTimeToMilliseconds(api.time.DiffPerformanceTimers(api.time.GetPerformanceTimer(), t0))
local v = { pcall(ws.IsValidZooFile, ws, sFile) }
return "save frames=" .. n .. " ms=" .. tostring(ms) .. " IsValidZooFile=" .. MPZ.dump(v)
