-- test helper: finds the live VolumeEditHelper of the open path tool, then runs the game's own "delete under cursor"
local VEH = require("Editors.Volume.VolumeEditHelper")
MPZ.qHelper = nil
local prev = rawget(VEH, "GetCursorRaycast")
if type(prev) ~= "function" then return "no GetCursorRaycast: " .. type(prev) end
rawset(VEH, "GetCursorRaycast", function(self, ...) MPZ.qHelper = self return prev(self, ...) end)
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  for i = 1, 120 do if MPZ.qHelper then break end if api.task.YieldFrame() then return end end
  rawset(VEH, "GetCursorRaycast", prev)
  local h = MPZ.qHelper
  if not h then MPZ.log("QDEL no helper seen") return end
  local ok, r = pcall(function()
    if h.previewToken then h:CancelPreview() end
    return h:TryDeleteUnderCursor()
  end)
  MPZ.log("QDEL TryDeleteUnderCursor -> " .. tostring(ok) .. " " .. tostring(r))
end)
return "armed"
