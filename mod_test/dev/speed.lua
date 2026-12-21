-- Simulation speed and pause: the HUD's MainHUD:ChangeSimulationSpeedSettings(bPause, nIndex) is the single place
-- the pause button and the speed button (1x / 2x / 5x) go through. Sent as SPEED|paused 0/1|speed index.
local MainHUD = require("Windows.MainHUD")
MPZ.Speed = MPZ.Speed or {}
local M = MPZ.Speed
M.nGen = (M.nGen or 0) + 1
local nGen = M.nGen
if not M.tOrig then
  M.tOrig = { Change = MainHUD.ChangeSimulationSpeedSettings, Adv = MainHUD.OnAdvanceWhileRunning, Upd = MainHUD.UpdateDisplay }
end
local bRemote = false
rawset(MainHUD, "ChangeSimulationSpeedSettings", function(self, bPause, nIndex)
  M.hud = self
  local r = M.tOrig.Change(self, bPause, nIndex)
  if not bRemote and M.nGen == nGen and MPZ.Coop then
    local s = "SPEED|" .. (self.bPaused and 1 or 0) .. "|" .. tostring(self.nTimeScaleIndex)
    MPZ.log("COOP send " .. s .. " -> " .. tostring(MPZ.Coop.N.send(s)))
  end
  return r
end)
rawset(MainHUD, "OnAdvanceWhileRunning", function(self, ...) M.hud = self return M.tOrig.Adv(self, ...) end)
rawset(MainHUD, "UpdateDisplay", function(self, ...) M.hud = self return M.tOrig.Upd(self, ...) end)
MPZ.Coop.H.SPEED = function(a)
  local hud = M.hud
  if not hud then return "REFUSED|SPEED|hud not seen yet" end
  bRemote = true
  local ok, err = pcall(M.tOrig.Change, hud, a[2] == "1", tonumber(a[3]))
  bRemote = false
  return (ok and "OK" or "ERROR") .. "|SPEED|" .. (hud.bPaused and 1 or 0) .. "|" .. tostring(hud.nTimeScaleIndex) .. (ok and "" or "|" .. tostring(err))
end
M.State = function() local h = M.hud return h and ("paused=" .. tostring(h.bPaused) .. " speed=" .. tostring(h.nTimeScaleIndex)) or "hud not seen yet" end
return "speed ready"
