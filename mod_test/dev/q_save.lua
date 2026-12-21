-- Probe: saves the zoo to a raw world file through the game's own manager. Result in MPZ.sSaveState.
local m = api.game.GetEnvironment():RequireInterface("Interfaces.IParkLoadSaveManager")
local sFile = MPZ.sSaveFile or "/run/MPZoo/sync.bin"
MPZ.sSaveState = "saving"
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local t0 = api.time.GetTotalTime()
  local co = coroutine.create(function() return m:SaveParkToFile(sFile) end)
  local n = 0
  while true do
    local ok, a, b = coroutine.resume(co)
    n = n + 1
    if coroutine.status(co) == "dead" then
      local ws = api.world.GetWorldAPIs().worldserialisation
      local r = table.pack(pcall(function() return ws:HasSaveToFileCompleted() end))
      local v = table.pack(pcall(function() return ws:IsValidZooFile(sFile) end))
      local s = {} for i = 1, r.n do s[#s + 1] = tostring(r[i]) end
      local s2 = {} for i = 1, v.n do s2[#s2 + 1] = tostring(v[i]) end
      MPZ.sSaveState = string.format("done ok=%s a=%s b=%s frames=%d t=%.2f completed={%s} valid={%s}", tostring(ok), tostring(a), tostring(b), n, api.time.GetTotalTime() - t0, table.concat(s, ","), table.concat(s2, ","))
      MPZ.log("SAVEPROBE " .. MPZ.sSaveState)
      return
    end
    if api.task.YieldFrame() then return end
  end
end)
return "queued"
