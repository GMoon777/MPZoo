-- Wear of the habitats' barriers: each game wore and repaired its own, so an animal could escape in one zoo only. The host's wear is everybody's.
--   FENCES|x,y,z>x,y,z=wear;...     every panel worn below nBelow, by the place of its two ends; when it changes, and every 30 s
--   REPAIR|x,y,z>x,y,z              a player pressed "restore" on a panel that belongs to no habitat any more
if MPZ.FenceSync and MPZ.FenceSync.Uninstall then pcall(MPZ.FenceSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local B = W.habitatboundary
local M = { nBelow = 0.8, nSent = 0, nRecv = 0, nSet = 0 }
MPZ.FenceSync = M
MPZ.nFenceGen = (MPZ.nFenceGen or 0) + 1
local nGen = MPZ.nFenceGen
local function L(s) MPZ.log("FENCE " .. tostring(s)) end
local fnSet, fnGet, fnRepair = B.SetPanelDurability, B.GetPanelDurabilityProp, B.RepairPanel
local function num(x) return tonumber(tostring(x)) end
local function dataOf(o)
  local ok, d = pcall(function() return o:GetAllData() end)
  if ok and type(d) == "table" and d.vBasePosStart and d.vBasePosEnd then return d end
end
local function textOf(d)
  local a, b = d.vBasePosStart, d.vBasePosEnd
  return string.format("%.2f,%.2f,%.2f>%.2f,%.2f,%.2f", a:GetX(), a:GetY(), a:GetZ(), b:GetX(), b:GetY(), b:GetZ())
end
-- the panels of the habitats that hold a worn one (all of them with bAll): read and used in the same frame, never kept
local function panels(bAll)
  local r, seen = {}, {}
  for _, h in ipairs(W.habitat:GetHabitats() or {}) do
    if bAll or (num((B:GetLowestPanelDurabilityProp(h))) or 1) < M.nBelow then
      local nId = W.habitat:GetHabitatIDFromEntityID(h)
      for _, t in pairs(B:GetBoundaryObjectsForHabitat(nId) or {}) do
        if type(t) == "table" then for o in pairs(t) do
          if type(o) ~= "number" and type(o) ~= "string" then
            local d = dataOf(o)
            if d and d.nEntityID and not seen[d.nEntityID] then seen[d.nEntityID] = true r[#r + 1] = { o = o, d = d, n = num(fnGet(B, o)) or 1 } end
          end
        end end
      end
    end
  end
  return r
end
M.Panels = panels
M.Frame = function()
  local r = {}
  for _, p in ipairs(panels()) do if p.n < M.nBelow then r[#r + 1] = textOf(p.d) .. "=" .. string.format("%.2f", math.floor(p.n * 20 + 0.5) / 20) end end
  table.sort(r)
  return table.concat(r, ";")
end
-- places are compared to the decimetre, whichever end comes first
local function near(a, b) return math.abs(a[1] - b[1]) < 0.1 and math.abs(a[2] - b[2]) < 0.1 and math.abs(a[3] - b[3]) < 0.1 end
local function cell(a, b, dx, dz) return (math.floor((a[1] + b[1]) / 2) + dx) .. "," .. (math.floor((a[3] + b[3]) / 2) + dz) end
local function xyz(s) local x, y, z = s:match("^([^,]+),([^,]+),([^,]+)$") x, y, z = tonumber(x), tonumber(y), tonumber(z) return x and y and z and { x, y, z } or nil end
local function index(t)   -- t: { a, b, ... }
  local r = {}
  for _, p in ipairs(t) do local k = cell(p.a, p.b, 0, 0) r[k] = r[k] or {} r[k][#r[k] + 1] = p end
  return function(a, b)
    for dx = -1, 1 do for dz = -1, 1 do
      for _, p in ipairs(r[cell(a, b, dx, dz)] or {}) do if near(p.a, a) and near(p.b, b) or near(p.a, b) and near(p.b, a) then return p end end
    end end
  end
end
local function here(bAll)
  local t = panels(bAll)
  for _, p in ipairs(t) do
    local a, b = p.d.vBasePosStart, p.d.vBasePosEnd
    p.a, p.b = { a:GetX(), a:GetY(), a:GetZ() }, { b:GetX(), b:GetY(), b:GetZ() }
  end
  return t
end
MPZ.Coop.H.FENCES = function(a)
  if not MPZ.sCoopPeer then return "REFUSED|FENCES|host" end
  if type(fnSet) ~= "function" then return "OK|FENCES" end
  M.nRecv = M.nRecv + 1
  local tHost = {}
  for sA, sB, n in (a[2] or ""):gmatch("([^>;]+)>([^=;]+)=([%d%.]+)") do
    local vA, vB = xyz(sA), xyz(sB)
    if vA and vB and tonumber(n) then tHost[#tHost + 1] = { a = vA, b = vB, n = math.max(0, math.min(1, tonumber(n))) } end
  end
  local find = index(tHost)
  for _, p in ipairs(here(#tHost > 0)) do
    local h = find(p.a, p.b)
    local n = h and h.n or p.n < M.nBelow and 0.9 or nil   -- worn here only: as good as the host's
    if n and math.abs(n - p.n) > 0.03 then fnSet(B, p.o, n) M.nSet = M.nSet + 1 end
  end
  return "OK|FENCES"
end
if type(fnRepair) == "function" then
  rawset(B, "RepairPanel", function(self, o, ...)
    local d = dataOf(o)
    if d then local s = "REPAIR|" .. textOf(d) L("send " .. s) MPZ.Coop.N.send(s) end
    return fnRepair(self, o, ...)
  end)
end
MPZ.Coop.H.REPAIR = function(a)
  local sA, sB = tostring(a[2]):match("^([^>]+)>(.+)$")
  local vA, vB = xyz(sA or ""), xyz(sB or "")
  if not vA or not vB or type(fnRepair) ~= "function" then return "REFUSED|REPAIR|text" end
  local o = MPZ.Coop.FencePanel and MPZ.Coop.FencePanel(vA, vB)
  if not o then return "REFUSED|REPAIR|no panel there" end
  if (num(B:GetPanelRepairCost(o)) or 0) > 0 then fnRepair(B, o) end
  return "OK|REPAIR"
end
MPZ.tTasks = MPZ.tTasks or {}
if not MPZ.sCoopPeer then
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local tNext, tFull, sLast = 0, 0, nil
    while MPZ.nFenceGen == nGen do
      local t = api.time.GetTotalTimeUnscaled()
      if t >= tNext and not MPZ.bFrozen then
        tNext = t + (M.nPeriod or 10)
        local ok, s = pcall(M.Frame)
        if not ok then if M.sErr ~= s then M.sErr = s L("error " .. tostring(s)) end
        elseif s ~= sLast or t >= tFull then sLast, tFull = s, t + 30 M.nSent = M.nSent + 1 MPZ.Coop.N.send("FENCES|" .. s) end
      end
      if api.task.YieldFrame() then return end
    end
  end)
end
M.Uninstall = function()
  MPZ.nFenceGen = MPZ.nFenceGen + 1
  if type(fnRepair) == "function" then rawset(B, "RepairPanel", fnRepair) end
  MPZ.Coop.H.FENCES, MPZ.Coop.H.REPAIR = nil, nil
end
return "fencesync ready"
