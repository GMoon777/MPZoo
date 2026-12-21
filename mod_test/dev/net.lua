-- Loopback network test: receives build commands over TCP (127.0.0.1) and executes them in the running zoo.
if MPZ.Net then return "net already started" end
local sDll = "H:\\Planete zoo 2\\mod_test\\mpznet1.dll"
local N = {}
for _, f in ipairs({ "listen", "connect", "send", "poll", "word", "close" }) do
  N[f] = assert(package.loadlib(sDll, "mpz_net_" .. f))
end
MPZ.Net = N
local Vector3, TransformQ, Quaternion = require("Vector3"), require("TransformQ"), require("Quaternion")
local function L(s) MPZ.log("NET " .. tostring(s)) end
local function readFrame(n)
  local t = {}
  for i = 0, (n - 1) // 8 do t[#t + 1] = string.pack("<i8", N.word(i)) end
  return table.concat(t):sub(1, n)
end
local function wait(fn) while not fn() do coroutine.yield() end end
-- PLACE|name|x|y|z|yaw
local function place(a)
  local w = api.world.GetWorldAPIs()
  local vPos = Vector3:new(tonumber(a[3]), tonumber(a[4]), tonumber(a[5]))
  local clh = w.editors:CreateUndoOperationsHierarchy()
  local tok = api.entity.CreateRequestCompletionToken()
  local createObj = clh:CreateNewPart(a[2], tok)
  wait(function() return api.entity.HaveRequestsCompleted(tok) end)
  local obj = clh:StartEditingPart_Scenery(createObj)
  obj:SetTransform(TransformQ.FromOrPos(Quaternion.FromYawPitchRoll(Vector3:new(tonumber(a[6]) or 0, 0, 0)), vPos), {})
  local nPartID = obj:GetPlacementPartID()
  clh:SetCashPos(vPos)
  wait(function() return not api.undo.IsPreviewingChangeList() end)
  local cl = clh:GetFullUndoChangeList()
  local wt, pt = api.undo.PreviewChangeList(cl)
  while wt == nil or pt == nil do coroutine.yield() wt, pt = api.undo.PreviewChangeList(cl) end
  wait(function() return api.undo.IsOperationComplete(wt) end)
  local b = api.undo.CanCommitPreview(pt)
  while b == nil do coroutine.yield() b = api.undo.CanCommitPreview(pt) end
  if b then
    wt = api.undo.CommitPreview(pt)
    wait(function() return api.undo.IsOperationComplete(wt) end)
    api.undo.Checkpoint({})
    return "OK|PLACE|" .. tostring(nPartID)
  end
  wt = api.undo.CancelPreview(pt)
  wait(function() return api.undo.IsOperationComplete(wt) end)
  return "REFUSED|PLACE"
end
local tHandlers = {
  PLACE = place,
  UNDO = function() local t = api.undo.Undo() wait(function() return api.undo.IsOperationComplete(t) end) return "OK|UNDO" end,
  PING = function(a) return "PONG|" .. tostring(a[2]) end,
}
local function handle(s)
  local a = {}
  for part in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = part end
  local h = tHandlers[a[1]]
  if not h then return "ERROR|unknown command" end
  return h(a)
end
L("listen -> " .. tostring(N.listen(47800)))
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local co, t0
  while not MPZ.bNetStop do
    if not co then
      local n = N.poll()
      if n >= 0 then
        local s = readFrame(n)
        L("recv " .. s)
        t0 = api.time and api.time.GetTotalTime and api.time.GetTotalTime() or 0
        co = coroutine.create(function() return handle(s) end)
      end
    end
    if co then
      local ok, res = coroutine.resume(co)
      if not ok then res = "ERROR|" .. tostring(res) end
      if not ok or coroutine.status(co) == "dead" then
        co = nil
        L("reply " .. tostring(res) .. " sent=" .. tostring(N.send(tostring(res))))
      end
    end
    if api.task.YieldFrame() then break end
  end
  N.close()
  L("stopped")
end)
return "net started"
