-- The water network: the pipes that join the lakes and the water filters (Plumbing/PlumbingEditMode). That tool of the game does not go
-- through the undo system: it makes a junction, or joins two nodes, at once. So each of its four actions is told as it is made:
--   PIPE|NODE|x,y,z          a junction placed        PIPE|DELNODE|node        a junction removed (its pipes go with it)
--   PIPE|ADD|node|node       two nodes joined         PIPE|DEL|node|node       a pipe removed
-- A pipe one game refused no longer sends the zoo: the guest asks for the whole network of the host and changes what differs.
--   PIPEL                    host to guest: look at yours           PIPEQ|n    guest: what is yours? (n: how much this guest had told)
--   PIPEA|n|x,y,z;...|node>node;...    the host's junctions and pipes. Refused: the zoo is sent, as before
-- A node has another number in each game: it is named by its kind (0 a filter, 1 a lake, 2 a junction) and its place, "1:x,y,z".
if MPZ.PlumbSync and MPZ.PlumbSync.Uninstall then pcall(MPZ.PlumbSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local P = W.park
local M = { nSent = 0, nRecv = 0, tJunction = {}, tYoung = {}, tWait = {}, nPatience = 45 }   -- (tYoung: this player's junctions the game has not made yet)
MPZ.nPlumbGen = (MPZ.nPlumbGen or 0) + 1
local nGen = MPZ.nPlumbGen
MPZ.PlumbSync = M
if type(P.PlumbingAddPipe) ~= "function" then return "plumbsync: this version of the game has no water network" end
local bApply = false
local tPrev = {}
local function L(s) MPZ.log("PIPE " .. tostring(s)) end
local function send(s) M.nSent = M.nSent + 1 L("send " .. s) MPZ.Coop.N.send(s) end
local function at(v) return string.format("%.2f,%.2f,%.2f", v:GetX(), v:GetY(), v:GetZ()) end
local function isNode(id) return id ~= nil and W.transform:HasTransform(id) and P:IsPlumbingNode(id) == true end
local function name(id) return tostring(P:GetPlumbingNodeType(id)) .. ":" .. at(P:GetPlumbingNodePosition(id)) end
-- every node of this game: those of the lakes, the filters, and what they are joined to; the junctions seen in this session
local function nodes(vNear)
  local t, seen, i = {}, {}, 1
  local function add(id) if id ~= nil and not seen[id] then seen[id] = true t[#t + 1] = id end end
  for _, l in pairs(W.gameterrain:GetAllLakes() or {}) do add(P:GetPlumbingNodeForLake(l)) end
  for _, e in pairs(P:GetAllWaterTreatmentEntityIDs() or {}) do add(e) end
  for id in pairs(M.tJunction) do if W.transform:HasTransform(id) then add(id) else M.tJunction[id] = nil end end
  -- (a junction joined to nothing, that was in the zoo already: no list has it, the tool finds it under the cursor)
  if vNear and W.spatial and W.spatial.Flag_Plumbing then
    local ok, q = pcall(function() return W.spatial:CylinderQuery(vNear:PlusY(-1), vNear:PlusY(1), 1, W.spatial.Flag_Plumbing, 0, 32) end)
    for _, e in ipairs(ok and type(q) == "table" and q or {}) do add(P:GetPlumbingNodeFromSpatial(e)) end
  end
  local r = {}
  while t[i] do
    local id = t[i]
    i = i + 1
    if isNode(id) then
      r[#r + 1] = id
      for _, x in pairs(P:GetConnectedPlumbingNodes(id) or {}) do if type(x) == "number" then add(x) end end
    end
  end
  return r
end
-- the node of this game with that name. The place of a lake or of a filter can be a little off (the ground, a filter turned): the nearest, not too far
local function find(s)
  local sKind, x, y, z = tostring(s):match("^(%d+):(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)$")
  if not sKind then return nil end
  x, y, z = tonumber(x), tonumber(y), tonumber(z)
  if not (x and y and z) or math.abs(x) > 5000 or math.abs(y) > 5000 or math.abs(z) > 5000 then return nil end
  local nMax, best = tonumber(sKind) == P.PlumbingNodeType_Junction and 0.5 or 3, nil
  for _, id in ipairs(nodes(require("Vector3"):new(x, y, z))) do
    if tostring(P:GetPlumbingNodeType(id)) == sKind then
      local v = P:GetPlumbingNodePosition(id)
      local d = math.sqrt((v:GetX() - x) ^ 2 + (v:GetY() - y) ^ 2 + (v:GetZ() - z) ^ 2)
      if d < nMax then nMax, best = d, id end
    end
  end
  return best
end
-- the network as a text: the tests compare it
M.Text = function()
  local t, r = nodes(), {}
  local nJ = 0
  for i, a in ipairs(t) do
    if P:GetPlumbingNodeType(a) == P.PlumbingNodeType_Junction then nJ = nJ + 1 end
    for j = i + 1, #t do
      if P:ArePlumbingNodesNeighbours(a, t[j]) then
        local x, y = name(a):gsub("%.%d+", ""), name(t[j]):gsub("%.%d+", "")
        r[#r + 1] = x < y and x .. "-" .. y or y .. "-" .. x
      end
    end
  end
  table.sort(r)
  return #t .. " nodes " .. nJ .. " junctions " .. #r .. " pipes " .. table.concat(r, " ")
end
local function own() return not bApply and not MPZ.bCoopMute end
-- what this player does
for _, k in ipairs({ "PlumbingAddPipe", "PlumbingRemovePipe" }) do
  local prev = P[k]
  tPrev[k] = prev
  rawset(P, k, function(self, a, b, ...)
    local okN, sA, sB = true, nil, nil
    if own() then okN, sA, sB = pcall(function() return name(a), name(b) end) end
    local t = table.pack(prev(self, a, b, ...))
    if own() and (k == "PlumbingRemovePipe" or t[1] ~= false) then
      if okN and sA and sB then send("PIPE|" .. (k == "PlumbingAddPipe" and "ADD|" or "DEL|") .. sA .. "|" .. sB)
      elseif MPZ.Coop.Uncovered then MPZ.Coop.Uncovered("a pipe this game could not name") end
    end
    return table.unpack(t, 1, t.n)
  end)
end
local E = api.entity
local prevMake, prevDestroy = E.InstantiatePrefab, E.DestroyEntity
local function fnMake(sPrefab, sName, tok, tr, ...)
  local id = prevMake(sPrefab, sName, tok, tr, ...)
  if sPrefab == "PlumbingJunction" and id ~= nil then
    M.tJunction[id] = true
    if own() then
      M.tYoung[id] = true
      local ok, s = pcall(function() return at(tr:GetPos()) end)
      if ok then send("PIPE|NODE|" .. s) elseif MPZ.Coop.Uncovered then MPZ.Coop.Uncovered("a junction this game could not name") end
    end
  end
  return id
end
local function inTool()
  local ok, s = pcall(function() return W.ModeHelperComponent:GetModeHelper(require("Editors.Shared.BaseEditMode").GetModeHelperEntity()):GetCurrentModeName() end)
  return ok and s == "Plumbing"
end
local function fnDestroy(id, ...)
  -- (asked about a junction only: one seen here, or whatever the tool of the pipes removes, as the tool itself has just asked)
  if own() and id ~= nil and (M.tJunction[id] or inTool()) then
    local ok, s = pcall(function() return isNode(id) and P:GetPlumbingNodeType(id) == P.PlumbingNodeType_Junction and name(id) or nil end)
    if ok and s then send("PIPE|DELNODE|" .. s) end
  end
  M.tJunction[id or 0], M.tYoung[id or 0] = nil, nil
  return prevDestroy(id, ...)
end
rawset(E, "InstantiatePrefab", fnMake)
rawset(E, "DestroyEntity", fnDestroy)
-- what the others do
local function quiet(fn, ...)
  bApply = true
  local t = table.pack(pcall(fn, ...))
  bApply = false
  if not t[1] then error(t[2], 0) end
  return table.unpack(t, 2, t.n)
end
local function place(s)
  local x, y, z = tostring(s):match("^(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)$")
  x, y, z = tonumber(x), tonumber(y), tonumber(z)
  if x and y and z and math.abs(x) <= 5000 and math.abs(y) <= 5000 and math.abs(z) <= 5000 then return require("Vector3"):new(x, y, z) end
end
local function makeNode(v)   -- a junction, once the game has made it; nil and why
  local tok = E.CreateRequestCompletionToken()
  local id = quiet(E.InstantiatePrefab, "PlumbingJunction", nil, tok, require("TransformQ").FromOrPos(require("Quaternion").Identity, v))
  local n = 0
  while not E.HaveRequestsCompleted(tok) and n < 600 do n = n + 1 if coroutine.yield() then return nil, "leaving" end end
  if isNode(id) then return id end
  return nil, "not made"
end
local function isJunction(id) return P:GetPlumbingNodeType(id) == P.PlumbingNodeType_Junction end
-- the pipes of these nodes: { a, b } each
local function pipes(t)
  local r = {}
  for i, a in ipairs(t) do for j = i + 1, #t do if P:ArePlumbingNodesNeighbours(a, t[j]) then r[#r + 1] = { a, t[j] } end end end
  return r
end
M.Whole = function(n)
  local t, tJ, tP = nodes(), {}, {}
  for _, id in ipairs(t) do if isJunction(id) then tJ[#tJ + 1] = at(P:GetPlumbingNodePosition(id)) end end
  for _, p in ipairs(pipes(t)) do tP[#tP + 1] = name(p[1]) .. ">" .. name(p[2]) end
  return "PIPEA|" .. tostring(n) .. "|" .. table.concat(tJ, ";") .. "|" .. table.concat(tP, ";")
end
M.nAsked, M.nFixed = 0, 0
local function now() return api.time.GetTotalTimeUnscaled() end
local function guests() return MPZ.Link and MPZ.Link.Guests and MPZ.Link.Guests() or {} end
local function ask() M.nAsked = M.nAsked + 1 M.tWait[1] = now() + M.nPatience MPZ.Coop.N.send("PIPEQ|" .. M.nSent) end
local function look(k) M.tWait[k] = now() + M.nPatience MPZ.Coop.N.send_to(k, "PIPEL") end
-- the comparison with that player is over (coop.lua: its answer). bAgain: it asks once more
M.Done = function(k, bAgain) if M.tWait[k] then M.tWait[k] = bAgain and now() + M.nPatience or nil end end
-- a comparison that never ended (a message lost on the way): nobody would know that the two networks differ, so the zoo goes
M.Watch = function()
  local t, bLate = now(), false
  for k, n in pairs(M.tWait) do
    local bHere = MPZ.sCoopPeer ~= nil
    for _, g in ipairs(guests()) do if g == k then bHere = true end end
    if not bHere then M.tWait[k] = nil
    elseif MPZ.bFrozen then M.tWait[k] = t + M.nPatience   -- (this player is in the hub: what arrives is kept until it is back)
    elseif t >= n then M.tWait[k] = nil bLate = true end
  end
  if bLate and MPZ.Coop.Uncovered then MPZ.Coop.Uncovered("the water networks were never compared to the end") end
end
-- the other game (k) refused a pipe: true when the networks are being compared. The fourth time in a minute, the zoo goes.
-- A lake or a filter it does not have is not something this comparison can make: the zoo goes as well
local tAsks = {}
M.Repair = function(k, sWhy)
  local sKind = tostring(sWhy):match("no node at (%d+):")
  if sKind and sKind ~= tostring(P.PlumbingNodeType_Junction) then return false end
  local t, r = now(), {}
  for _, x in ipairs(tAsks) do if t - x < 60 then r[#r + 1] = x end end
  tAsks = r
  if #r >= 3 then return false end
  r[#r + 1] = t
  L("refused: the two networks are compared")
  if MPZ.sCoopPeer then M.nAsked = 0 ask() else look(k) end
  return true
end
MPZ.Coop.H.PIPEL = function() if not MPZ.sCoopPeer then return "REFUSED|PIPEL|host" end M.nAsked = 0 ask() return "OK|PIPEL" end
MPZ.Coop.H.PIPEQ = function(a) if MPZ.sCoopPeer then return "REFUSED|PIPEQ|guest" end return M.Whole(math.tointeger(tonumber(a[2])) or 0) end
local function same(a)
  local nWas = M.nSent
  -- (a junction this player has just placed is not a node yet: it would be made a second time)
  for _ = 1, 300 do
    for id in pairs(M.tYoung) do if isNode(id) then M.tYoung[id] = nil end end
    if next(M.tYoung) == nil then break end
    if coroutine.yield() then return "REFUSED|PIPEA|leaving" end
  end
  M.tYoung = {}
  -- (this player joined something since the question: the answer does not have it yet)
  local function stale()
    if tonumber(a[2]) == M.nSent and nWas == M.nSent then return nil end
    if M.nAsked >= 6 then M.nAsked = 0 return "REFUSED|PIPEA|it changes all the time" end
    ask() return "OK|PIPEA|again"
  end
  local r = stale() if r then return r end
  local tKeep, tWant, n = {}, {}, 0
  for s in tostring(a[3] or ""):gmatch("[^;]+") do
    local v = place(s)
    n = n + 1
    if not v or n > 500 then return "REFUSED|PIPEA|not understood" end
    local id, sWhy = find(P.PlumbingNodeType_Junction .. ":" .. s), nil
    if not id then id, sWhy = makeNode(v) end
    if not id then return "REFUSED|PIPEA|" .. sWhy end
    tKeep[id] = true
  end
  n = 0
  for s in tostring(a[4] or ""):gmatch("[^;]+") do
    local sA, sB = s:match("^([^>]+)>([^>]+)$")
    local x, y = sA and find(sA), sB and find(sB)
    n = n + 1
    if not x or not y or x == y or n > 2000 then return "REFUSED|PIPEA|no node at " .. tostring(x and sB or sA) end
    tWant[#tWant + 1] = { x, y }
  end
  r = stale() if r then return r end   -- (frames went by while the junctions were made)
  local function wanted(p) for _, w in ipairs(tWant) do if w[1] == p[1] and w[2] == p[2] or w[1] == p[2] and w[2] == p[1] then return true end end return false end
  local nOut, nIn = 0, 0
  local tMine = nodes()
  for _, p in ipairs(pipes(tMine)) do if not wanted(p) then nOut = nOut + 1 quiet(P.PlumbingRemovePipe, P, p[1], p[2]) end end
  for _, w in ipairs(tWant) do
    if not P:ArePlumbingNodesNeighbours(w[1], w[2]) then
      nIn = nIn + 1 quiet(P.PlumbingAddPipe, P, w[1], w[2])
      if not P:ArePlumbingNodesNeighbours(w[1], w[2]) then return "REFUSED|PIPEA|a pipe is not made" end
    end
  end
  for _, id in ipairs(tMine) do if isNode(id) and isJunction(id) and not tKeep[id] then nOut = nOut + 1 quiet(E.DestroyEntity, id) M.tJunction[id] = nil end end
  M.nFixed, M.nAsked = M.nFixed + 1, 0
  L("put right with the host's network: " .. nIn .. " joined, " .. nOut .. " taken away")
  return "OK|PIPEA"
end
MPZ.Coop.H.PIPEA = function(a)
  if not MPZ.sCoopPeer then return "REFUSED|PIPEA|host" end
  local s = same(a)
  if s ~= "OK|PIPEA|again" then M.Done(1) end
  return s
end
local function received(a)
  M.nRecv = M.nRecv + 1
  local c = a[2]
  if c == "NODE" then
    local v = place(a[3])
    if not v then return "REFUSED|PIPE|NODE|place" end
    if find(P.PlumbingNodeType_Junction .. ":" .. a[3]) then return "OK|PIPE|NODE" end
    local id, sWhy = makeNode(v)
    return id and "OK|PIPE|NODE" or "REFUSED|PIPE|NODE|" .. sWhy
  end
  local x = find(a[3])
  if c == "DELNODE" then
    if x and P:GetPlumbingNodeType(x) == P.PlumbingNodeType_Junction then quiet(E.DestroyEntity, x) end   -- (already gone: nothing to do)
    return "OK|PIPE|DELNODE"
  end
  if c ~= "ADD" and c ~= "DEL" then return "REFUSED|PIPE|unknown" end
  local y = find(a[4])
  -- (a filter or a basin just placed there may still be on its way into this zoo: two seconds, before the zoo is asked for)
  for _ = 1, c == "ADD" and 120 or 0 do
    if x and y then break end
    if coroutine.yield() then return "REFUSED|PIPE|ADD|leaving" end
    x, y = find(a[3]), find(a[4])
  end
  if not x or not y or x == y then
    -- (a pipe whose junction is gone is gone as well; a lake or a filter that is not found is another matter)
    local function lost(n, s) return not n and tostring(s):match("^%d+") ~= tostring(P.PlumbingNodeType_Junction) end
    if c == "DEL" and not lost(x, a[3]) and not lost(y, a[4]) then return "OK|PIPE|DEL" end
    return "REFUSED|PIPE|" .. c .. "|no node at " .. tostring(x and a[4] or a[3])
  end
  local bNow = P:ArePlumbingNodesNeighbours(x, y)
  if c == "ADD" and not bNow then quiet(P.PlumbingAddPipe, P, x, y) elseif c == "DEL" and bNow then quiet(P.PlumbingRemovePipe, P, x, y) end
  if P:ArePlumbingNodesNeighbours(x, y) ~= (c == "ADD") then return "REFUSED|PIPE|" .. c .. "|not done" end
  return "OK|PIPE|" .. c
end
MPZ.Coop.H.PIPE = function(a)
  local k = MPZ.Coop.From and MPZ.Coop.From()
  local s = received(a)
  -- (the host does not have what this guest joined: the guest compares, and so do the others, who may have it as well)
  if not MPZ.sCoopPeer and s:sub(1, 8) == "REFUSED|" then
    for _, g in ipairs(guests()) do if g ~= k and not M.tWait[g] then look(g) end end
  end
  return s
end
MPZ.tTasks = MPZ.tTasks or {}
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  while MPZ.nPlumbGen == nGen do
    if next(M.tWait) ~= nil then local ok, e = pcall(M.Watch) if not ok then M.tWait = {} L("error " .. tostring(e)) end end
    if api.task.YieldFrame() then return end
  end
end)
M.Uninstall = function()
  MPZ.nPlumbGen = MPZ.nPlumbGen + 1
  for k, prev in pairs(tPrev) do rawset(P, k, prev) end
  if rawget(E, "InstantiatePrefab") == fnMake then rawset(E, "InstantiatePrefab", prevMake) end
  if rawget(E, "DestroyEntity") == fnDestroy then rawset(E, "DestroyEntity", prevDestroy) end
  MPZ.Coop.H.PIPE, MPZ.Coop.H.PIPEL, MPZ.Coop.H.PIPEQ, MPZ.Coop.H.PIPEA = nil, nil, nil, nil
end
return "plumbsync ready"
