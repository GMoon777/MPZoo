-- Probe for the "hub" screen (research, animal market, storage): what is still true while it is open?
-- MPZ.W0 must hold the zoo's API table, read before the hub was opened.
local W = api.world.GetWorldAPIs()
local r = {}
r[#r + 1] = "sameapis=" .. tostring(W == MPZ.W0)
r[#r + 1] = "sameresearch=" .. tostring(W.research == (MPZ.W0 and MPZ.W0.research))
r[#r + 1] = "active=" .. tostring(select(2, pcall(api.world.GetActive)))
r[#r + 1] = "simframes=" .. tostring(MPZ.SimSync and MPZ.SimSync.nFrames)
local ss = MPZ.StaffSync
if ss and MPZ.W0 then
  r[#r + 1] = "zoowrapped=" .. tostring(MPZ.W0.research.StartResearch ~= ss.tPrev["research:StartResearch"])
  r[#r + 1] = "hubwrapped=" .. tostring(W.research ~= nil and W.research.StartResearch ~= ss.tPrev["research:StartResearch"])
  r[#r + 1] = "staff=" .. tostring(select(2, pcall(function() return #MPZ.W0.staff:GetAllStaffEntities() end)))
end
r[#r + 1] = "clock=" .. tostring(select(2, pcall(function() return string.format("%.2f", MPZ.SimSync.Clock()) end)))
r[#r + 1] = "speed=" .. tostring(MPZ.Speed and MPZ.Speed.State())
return table.concat(r, " ")
