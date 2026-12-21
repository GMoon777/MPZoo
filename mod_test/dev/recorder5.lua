-- Records the calls that build paths, habitat barriers and terrain edits (they bypass the hierarchy methods).
if MPZ.bRecorder5 then return "recorder5 already installed" end
local select, rawset, pairs, type, tostring = select, rawset, pairs, type, tostring
local w = api.world.GetWorldAPIs()
local tApis = { volumes = w.volumes, habitatboundary = w.habitatboundary, gameterrain = w.gameterrain }
local tWrapped = {}   -- wrapper function -> true
local tCalls = {}     -- "api.fn" -> { n = count, tArgs = { recent distinct arg strings } }
local tOrder = {}
MPZ.nRec5 = 0
local function args(n, ...)
  local t = {}
  for i = 2, n do t[#t + 1] = MPZ.dump((select(i, ...))) end
  return table.concat(t, ", ")
end
local function wanted(fn)
  if fn:find("^GetVC") or fn:find("Highlight") or fn:find("Cursor") or fn:find("^SetAutoPainting") or fn:find("^SetNullBarrier") then return false end
  return fn:find("^Create") or fn:find("^Set") or fn:find("^Add") or fn:find("^Clear") or fn:find("^Remove") or fn:find("^Delete") or fn:find("^Destroy") or fn:find("^Ground")
end
local function scan()
  for sApi, t in pairs(tApis) do
    for fn, f in pairs(t) do
      if type(f) == "function" and type(fn) == "string" and not tWrapped[f] and wanted(fn) then
        local key = sApi .. ":" .. fn
        local function after(sArgs, ...)
          local c = tCalls[key]
          if not c then c = { n = 0, tArgs = {} } tCalls[key] = c tOrder[#tOrder + 1] = key end
          c.n = c.n + 1
          local s = sArgs .. " -> " .. MPZ.dump((...))
          if c.tArgs[#c.tArgs] ~= s then
            c.tArgs[#c.tArgs + 1] = s
            if #c.tArgs > 10 then table.remove(c.tArgs, 1) end
          end
          return ...
        end
        local wrap = function(...) return after(args(select("#", ...), ...), f(...)) end
        tWrapped[wrap] = true
        rawset(t, fn, wrap)
      end
    end
  end
end
scan()
local undo = api.undo
local prevCommit = undo.CommitPreview
rawset(undo, "CommitPreview", function(pt, ...)
  local ok, err = pcall(function()
    MPZ.nRec5 = MPZ.nRec5 + 1
    if MPZ.nRec5 <= 40 then
      for _, key in ipairs(tOrder) do
        local c = tCalls[key]
        MPZ.log("  CALL " .. key .. " x" .. c.n)
        for _, s in ipairs(c.tArgs) do MPZ.log("    (" .. s:sub(1, 700) .. ")") end
      end
    end
    tCalls = {} tOrder = {}
    scan()
  end)
  if not ok then MPZ.log("REC5 error " .. tostring(err)) end
  return prevCommit(pt, ...)
end)
MPZ.bRecorder5 = true
return "recorder5 installed"
