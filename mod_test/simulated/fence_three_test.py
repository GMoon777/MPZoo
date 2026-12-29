"""Offline test of fences built and changed by three players at once: the real code of coop.lua that writes a change of a fence, makes it in another game,
and has the host tell how it looks when two players changed the same piece. The zoo here is a stand-in for the game that knows posts, panels and
gates, and that never accepts a panel without its two posts.    python fence_three_test.py [first seed] [how many]"""
import os, sys, random
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); src = open(os.path.join(os.environ.get('MPZ_DEV') or os.path.join(HERE, 'dev'), 'coop.lua'), encoding='utf8').read()
def cut(a, b): i = src.index(a); return src[i:src.index(b, i)]
PRE = r'''
local V, type0 = {}, type
local mt = { __index = V, __name = "vector3" }
local function N(x, y, z) return setmetatable({ x = x, y = y, z = z }, mt) end
mt.__sub = function(a, b) return N(a.x - b.x, a.y - b.y, a.z - b.z) end mt.__add = function(a, b) return N(a.x + b.x, a.y + b.y, a.z + b.z) end mt.__div = function(a, n) return N(a.x / n, a.y / n, a.z / n) end
mt.__mul = function(a, n) if type0(a) == "number" then a, n = n, a end return N(a.x * n, a.y * n, a.z * n) end V.Normalised = function(v) return v / math.max(v:Length(), 1e-9) end
V.new = function(_, x, y, z) return N(x, y, z) end V.GetX = function(v) return v.x end V.GetY = function(v) return v.y end V.GetZ = function(v) return v.z end
V.PlusY = function(v, n) return N(v.x, v.y + n, v.z) end V.Length = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
local Vector3, type = V, function(x) if getmetatable(x) == mt then return "vector3" end return type0(x) end
require = function(s) if s == "Vector3" then return V end error("no module") end
NOW, SENT, LOG, BAD, ALL, NEXT, ERR = 0, {}, {}, {}, {}, ID0, {}
local function L(s) LOG[#LOG + 1] = s end
local function obj(d) local o = { d = d or {} } o.FillData = function(o, t) for k, v in pairs(t) do o.d[k] = v end end
  o.GetAllData = function(o) local t = {} for k, v in pairs(o.d) do t[k] = v end return t end return o end
local hb0 = {}
local function on(o) return o ~= nil and o.d.nEntityID ~= nil and ALL[o.d.nEntityID] == o end
hb0.CreateNewControlPost = function() return obj() end hb0.CreateNewPanel = function() return obj() end hb0.CreateNewAttachableProp = function(_, t) return obj(t) end
hb0.IsCommittedControlPost = function(_, o) return on(o) end hb0.IsCommittedPanel = function(_, o) return on(o) end
hb0.GetBoundaryObjectFromEntity = function(_, e) local o = ALL[e] if not o then return false end if o.d.vBasePosStart then return true, o end if o.d.sPropName then return true, nil, nil, o end return true, nil, o end
hb0.GetPanelsConnectedToControlPost = function(_, p) local r = {} for _, o in pairs(ALL) do if o.d.vBasePosStart and (o.d.oStartControlPost == p or o.d.oEndControlPost == p) then r[#r + 1] = o end end table.sort(r, function(a, b) return a.d.nEntityID < b.d.nEntityID end) return r end
hb0.GetPanelForAttachableProp = function(_, g) for _, o in pairs(ALL) do if o.d.oAttachedProp == g then return o end end end
hb0.GetBoundaryObjectsForHabitat = function() return {} end hb0.IsLakesInLimboEnabled = function() return false end hb0.AddCashDeltaOperation = function() end hb0.GetRoof = function() end hb0.GetRoofHabitat = function() end
hb0.DeleteAttachableProp = function(_, g, e) local p = hb0:GetPanelForAttachableProp(g) local n = obj(p:GetAllData()) n.d.oAttachedProp = nil n.d.nEntityID = nil e.oHabitatBoundaryChangeList:ChangePanel(p, n) e.oHabitatBoundaryChangeList:RemoveAttachableProp(g) end
local spa = { Flag_HabitatBoundary = 1, CylinderQuery = function(_, a, b, r) local t = {} for e, o in pairs(ALL) do
  local function near(p) return (p.x - a.x) ^ 2 + (p.z - a.z) ^ 2 < r * r end
  local d = o.d if d.vPos and near(d.vPos) or d.vBasePosStart and (near(d.vBasePosStart) or near(d.vBasePosEnd)) then t[#t + 1] = e end end table.sort(t) return t end }
local function newBcl()
  local b = { aP = {}, aQ = {}, aG = {}, rP = {}, rQ = {}, rG = {}, cP = {}, cQ = {} }
  local function add(k) return function(b, o) if o == nil then error("nil in " .. k) end for _, x in ipairs(b[k]) do if x == o then return end end b[k][#b[k] + 1] = o end end
  b.AddControlPost, b.AddPanel, b.AddAttachableProp, b.RemoveControlPost, b.RemovePanel, b.RemoveAttachableProp = add("aP"), add("aQ"), add("aG"), add("rP"), add("rQ"), add("rG")
  b.ChangeControlPost = function(b, o, n) b.cP[o] = n end b.ChangePanel = function(b, o, n) b.cQ[o] = n end
  for g, k in pairs({ GetAddedControlPosts = "aP", GetAddedPanels = "aQ", GetAddedAttachableProps = "aG", GetRemovedControlPosts = "rP", GetRemovedPanels = "rQ", GetRemovedAttachableProps = "rG", GetChangedNewControlPosts = "cP", GetChangedPanels = "cQ" }) do b[g] = function(b) return b[k] end end
  b.HasChanges = function(b) return #b.aP + #b.aQ + #b.aG + #b.rP + #b.rQ + #b.rG > 0 or next(b.cP) ~= nil or next(b.cQ) ~= nil end
  b.IsLakesInLimboEnabled = function() return true end b.SetLakesInLimboEnabled = function() end b.RefreshAdjacentPosts = function() end
  return b
end
local function bad(s) BAD[#BAD + 1] = s end
local function whole(sWho)
  local tAt = {}
  for e, o in pairs(ALL) do
    if o.d.vBasePosStart then
      if not on(o.d.oStartControlPost) or not on(o.d.oEndControlPost) then bad(sWho .. ": a panel without a post " .. e) else
        if (o.d.oStartControlPost.d.vPos - o.d.vBasePosStart):Length() > 0.05 or (o.d.oEndControlPost.d.vPos - o.d.vBasePosEnd):Length() > 0.05 then bad(sWho .. ": a panel away from its post " .. e) end end
      if o.d.oAttachedProp and not on(o.d.oAttachedProp) then bad(sWho .. ": a panel with a gate that is gone") end
    elseif o.d.sPropName and not hb0:GetPanelForAttachableProp(o) then bad(sWho .. ": a gate without a panel") end
  end
end
function commitNow(b, sWho)
  for _, k in ipairs({ "rP", "rQ", "rG" }) do for _, o in ipairs(b[k]) do if not on(o) then bad(sWho .. ": taken away twice") end if o.d.nEntityID then ALL[o.d.nEntityID] = nil end end end
  for o, n in pairs(b.cP) do if not on(o) then bad(sWho .. ": a post changed that is gone") end local id = o.d.nEntityID o.d = n:GetAllData() o.d.nEntityID = id end
  for o, n in pairs(b.cQ) do if not on(o) then bad(sWho .. ": a panel changed that is gone") end local id = o.d.nEntityID o.d = n:GetAllData() o.d.nEntityID = id end
  for _, k in ipairs({ "aP", "aG", "aQ" }) do for _, o in ipairs(b[k]) do NEXT = NEXT + 1 o.d.nEntityID = NEXT ALL[NEXT] = o end end
  whole(sWho)
end
local HIER
local function newHier() local b, tOpen = newBcl(), 0 local h = {} HIER = b
  for _, k in ipairs({ "SetBoundaryEditPreviewModeModifyVolumes", "SetPerformTerrainModificationsModifyVolumes" }) do h[k] = function() end end
  h.GetTerrainEditOperation = function() return {} end h.GetHabitatBoundaryChangeList = function() return b end h.GetFullUndoChangeList = function() return b end
  h.BeginVolumeModificationsBlock = function() OPEN = (OPEN or 0) + 1 end h.EndVolumeModificationsBlock = function() OPEN = OPEN - 1 end return h end
local prevCreate, prevPreview, prevCommit = newHier, function(b) return 1, b end, function(b) commitNow(b, "applied") return 1 end
local ed, undo = {}, {}
local gt = { SetTerrainEditOpCollisionFlags = function() end, SetTerrainEditOpGridRenderingEnabled = function() end }
local tGtPrev, bRemote, tPkg, nFrom, tVolPrev, tOwner, bStop = {}, false, {}, 1, {}, {}, false
local W = { habitatboundary = hb0, spatial = spa, habitat = { GetHabitats = function() return {} end, GetHabitatIDFromEntityID = function() end } }
api = { time = { GetTotalTimeUnscaled = function() return NOW end }, world = { GetWorldAPIs = function() return W end }, undo = { IsBusy = function() return false end, IsPreviewingChangeList = function() return false end,
  IsOperationComplete = function() return true end, CanCommitPreview = function(b) return not wet(b) end, CancelPreview = function() return 1 end, Checkpoint = function() end } }
MPZ = { sCoopPeer = PEER, nTicks = 0, Coop = { tInject = {} }, dump = tostring, Lobby = {} }
local HD, H, SPA = { rest = function() end, stage = function() end, mode = function() end, habitatNames = function() return {} end, roofList = function() return {} end, roofForget = function() end, roofText = function() return "" end,
  colours = function() end, fenceKind = function() end }, {}, spa
local function f9(x) return string.format("%.9g", x) end
local function wait(f) while not f() do coroutine.yield() end end
local function acquire() end
local function uncovered(s) LOG[#LOG + 1] = "UNCOVERED " .. s end
-- water at a place: a panel added near it is refused while it stands there; REFILL: it is back by itself once one was made
WATER, REFILL, STUBBORN = nil, false, false
function wet(b) if STUBBORN then return true end for _, q in ipairs(WATER and type(b) == "table" and b.aQ or {}) do for _, v in ipairs({ q.d.vBasePosStart, q.d.vBasePosEnd }) do if (v.x - WATER.x) ^ 2 + (v.z - WATER.z) ^ 2 < 400 then return true end end end return false end
gt.FindLakesWithSphereCheck = function(_, v, n) return WATER and (v.x - WATER.x) ^ 2 + (v.z - WATER.z) ^ 2 < 400 and { 7 } or {} end
gt.GetLakeFillPoint = function() return WATER end
HD.lakeNear = function() return WATER and 7 end HD.lakesAsk = function() end HEAT = 20
HD.lakeAsMsg = function() return WATER and "LAKE|add|v" .. WATER.x .. ",0," .. WATER.z .. "~n" .. HEAT .. "|0|fix" end
HD.whyNot = function() return "tReasons= bGeneric= true bDisruptsLakePlacement= true" end
local function idle0() return true end
H.LAKE = function(a) if a[2] == "again" then return HD.waterBack(a) elseif a[2] == "add" then if WATER then return "REFUSED|LAKE|there" end local x, z, h = a[3]:match("v(.-),0,(.-)~n(.*)") if STUBBORN then return "REFUSED|LAKE|no water can be put there" end WATER = N(tonumber(x), 0, tonumber(z)) HEAT = tonumber(h) else if not WATER then return "REFUSED|LAKE|none" end LASTW = { WATER, HEAT } WATER = nil if REFILL then BACKAT = N(OLD.x, 0, OLD.z) end end return "OK|LAKE" end
do local c = commitNow commitNow = function(b, s) c(b, s) if BACKAT and #b.aQ > 0 then WATER, BACKAT, HEAT = N(BACKAT.x - 1, 0, BACKAT.z), nil, 10 end end end
HD.lastAway = function() if not LASTW then return false end WATER, HEAT, LASTW, BACKAT = LASTW[1], LASTW[2], nil, nil return true end
function drain() BACKAT, WATER = N(OLD.x, 0, OLD.z), nil end
function flood(x, z, b) WATER, OLD, REFILL = N(x, 0, z), N(x, 0, z), b end
PEERS = {}
local function peers() return PEERS end
local out HD.step = function() end HD.toPeer = function(k, s) SENT[#SENT + 1] = { k, s } end
''' + cut('local function enc(v)', 'local function encList') + cut('local function v3(v)', '\n') + '\nlocal function pkgFor() end\n' + cut('local function decList(s)', '\n') + '\nHD.decList = decList\n' + cut('HD.fenceData = ', '\n-- ') + '\n' + cut('local function pv(s)', '\nend\n') + '\nend\n' + 'local hb = api.world.GetWorldAPIs().habitatboundary\n' + "MPZ.Coop.tBoundaryMap = {}\n" + 'local function prevCheckpoint() end\n' + cut('HD.lakeAlike = ', '\nH.LAKE = function(a)') + '\n' + cut('MPZ.Coop.tFences = {}', '-- PNAME|part|G or P|name') + r'''
HD.freeHabitat = function(n) return n end
HD.fenceKind = function() end
local fnAfterCommit, sUncovered
out = function(s) if not PEER then HD.fenceEdit(0, HD.fencePos(s)) end for _, k in ipairs(PEERS) do SENT[#SENT + 1] = { k, s } end end
local function record(rec)
''' + cut("        local ok, err = pcall(function()\n          local b = rec.bcl\n", '      L("commit objs="').rstrip().rsplit('end', 1)[0] + r'''
end
function mine(b) fnAfterCommit = nil LAST = { bcl = b } record(LAST) commitNow(b, "own") if fnAfterCommit then local ok, e = pcall(fnAfterCommit) if not ok then ERR[#ERR + 1] = tostring(e) end end end
local function split(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end return a end
local function run(f, a) local co, r, ok = coroutine.create(f) repeat ok, r = coroutine.resume(co, a) until not ok or coroutine.status(co) == "dead" if not ok then r = "ERROR|" .. a[1] .. "|" .. tostring(r) end return r end
function recv(k, s)   -- what the loop of the session does with a message, and with an answer
  local a = split(s)
  if a[1] == "OK" or a[1] == "ERROR" or a[1] == "REFUSED" then
    if a[2] == "BARRIER" and (a[1] ~= "OK" or s:find("|odd", 1, true)) then HD.fenceAsk(k, HD.fencePos(WAS[k][1])) end
    if a[2] == "BARRIER" then table.remove(WAS[k], 1) end
    if a[1] ~= "OK" then ERR[#ERR + 1] = s:sub(1, 300) end
  else
    nFrom = k local r = run(H[a[1]], a) SENT[#SENT + 1] = { k, r }
    if (OPEN or 0) ~= 0 then bad("a block left open by " .. a[1]) OPEN = 0 end
    if not PEER then
      if r:sub(1, 3) == "OK|" then for _, q in ipairs(PEERS) do if q ~= k then SENT[#SENT + 1] = { q, s } end end end
      HD.fenceAfter(k, a, r)
    end
  end
  while MPZ.Coop.tInject[1] do local x = table.remove(MPZ.Coop.tInject, 1) if type(x) == "string" then x = { k = 1, s = x } end local b, k0 = split(x.s), nFrom nFrom = x.k local r = run(H[b[1]], b) nFrom = k0 if r:sub(1, 3) ~= "OK|" then ERR[#ERR + 1] = r end end
end
-- ---- what a player does
local function posts() local r = {} for _, o in pairs(ALL) do if o.d.vPos and not o.d.sPropName then r[#r + 1] = o end end table.sort(r, function(a, b) return v3(a.d.vPos) < v3(b.d.vPos) end) return r end
local function panels() local r = {} for _, o in pairs(ALL) do if o.d.vBasePosStart then r[#r + 1] = o end end table.sort(r, function(a, b) return v3(a.d.vBasePosStart) .. v3(a.d.vBasePosEnd) < v3(b.d.vBasePosStart) .. v3(b.d.vBasePosEnd) end) return r end
local function newPost(b, v, s) local o = hb0:CreateNewControlPost() o:FillData({ vPos = v, nWorldHeight = v.y + 2, sBoundaryType = s, vDir = N(0, 0, 1) }) b:AddControlPost(o) return o end
local function panelData(p, q, s, hp, hq) return { oStartControlPost = p, oEndControlPost = q, vBasePosStart = p.d.vPos, vBasePosEnd = q.d.vPos, nWorldHeightStart = hp or p.d.vPos.y + 2, nWorldHeightEnd = hq or q.d.vPos.y + 2, sBoundaryType = s, nSmoothness = 0, nRandomUVLengthOffset = NEXT + 0.5, vDirStart = N(1, 0, 0), vDirEnd = N(1, 0, 0) } end
local function newPanel(b, p, q, s) local o = hb0:CreateNewPanel() o:FillData(panelData(p, q, s)) b:AddPanel(o) return o end
local function joined(p, q) for _, x in ipairs(hb0:GetPanelsConnectedToControlPost(p)) do if x.d.oStartControlPost == q or x.d.oEndControlPost == q then return true end end return false end
local function gateGoes(b, q) if q.d.oAttachedProp then b:RemoveAttachableProp(q.d.oAttachedProp) end end
DO = {}
DO.post = function(b, r) local v = N(r() * 20 // 1 * 2.0, 0.25, r() * 20 // 1 * 2.0) for _, x in ipairs(posts()) do if (x.d.vPos - v):Length() < 0.5 then return end end newPost(b, v, "Wood") end
DO.draw = function(b, r) local P = posts() local p = P[1 + r() * #P // 1] if not p then return end local v = N(p.d.vPos.x + (r() * 5 // 1 - 2) * 2.0, 0.25, p.d.vPos.z + (r() * 5 // 1 - 2) * 2.0) for _, x in ipairs(P) do if (x.d.vPos - v):Length() < 0.5 then return end end newPanel(b, p, newPost(b, v, "Wood"), "Wood") end
DO.join = function(b, r) local P = posts() local p, q = P[1 + r() * #P // 1], P[1 + r() * #P // 1] if not p or p == q or joined(p, q) then return end newPanel(b, p, q, "Glass") end
DO.panel = function(b, r) local Q = panels() local q = Q[1 + r() * #Q // 1] if not q then return end gateGoes(b, q) b:RemovePanel(q) for _, p in ipairs({ q.d.oStartControlPost, q.d.oEndControlPost }) do if #hb0:GetPanelsConnectedToControlPost(p) == 1 then b:RemoveControlPost(p) end end end
DO.postaway = function(b, r) local P = posts() local p = P[1 + r() * #P // 1] if not p then return end for _, q in ipairs(hb0:GetPanelsConnectedToControlPost(p)) do gateGoes(b, q) b:RemovePanel(q) local w = q.d.oStartControlPost == p and q.d.oEndControlPost or q.d.oStartControlPost if #hb0:GetPanelsConnectedToControlPost(w) == 1 then b:RemoveControlPost(w) end end b:RemoveControlPost(p) end
local function change(b, q, t) local n = hb0:CreateNewPanel() n:FillData(q:GetAllData()) n.d.nEntityID = nil n:FillData(t) b:ChangePanel(q, n) return n end
DO.kind = function(b, r) local Q = panels() local q = Q[1 + r() * #Q // 1] if q then change(b, q, { sBoundaryType = ({ "Wood", "Glass", "Brick" })[1 + r() * 3 // 1] }) end end
DO.raise = function(b, r) local Q = panels() local q = Q[1 + r() * #Q // 1] if q then local n = 1 + r() * 4 // 1 change(b, q, { nWorldHeightStart = q.d.nWorldHeightStart + n, nWorldHeightEnd = q.d.nWorldHeightEnd + n }) end end
DO.move = function(b, r) local P = posts() local p = P[1 + r() * #P // 1] if not p then return end local v = N(p.d.vPos.x + 0.5 + r() * 3 // 1 * 0.5, 0.25, p.d.vPos.z + 0.5) for _, x in ipairs(P) do if (x.d.vPos - v):Length() < 0.5 then return end end
  for _, q in ipairs(hb0:GetPanelsConnectedToControlPost(p)) do if q.d.oAttachedProp then return end end
  local n = hb0:CreateNewControlPost() n:FillData(p:GetAllData()) n.d.nEntityID = nil n.d.vPos = v b:ChangeControlPost(p, n) for _, q in ipairs(hb0:GetPanelsConnectedToControlPost(p)) do change(b, q, q.d.oStartControlPost == p and { vBasePosStart = v } or { vBasePosEnd = v }) end end
DO.split = function(b, r) local Q = panels() local q = Q[1 + r() * #Q // 1] if not q or q.d.oAttachedProp then return end local v = (q.d.vBasePosStart + q.d.vBasePosEnd) / 2 for _, x in ipairs(posts()) do if (x.d.vPos - v):Length() < 0.5 then return end end
  local m = newPost(b, v, q.d.sBoundaryType) b:RemovePanel(q) newPanel(b, q.d.oStartControlPost, m, q.d.sBoundaryType) newPanel(b, m, q.d.oEndControlPost, q.d.sBoundaryType) end
DO.gate = function(b, r) local Q = panels() local q = Q[1 + r() * #Q // 1] if not q then return end if q.d.oAttachedProp then local g = q.d.oAttachedProp change(b, q, {}).d.oAttachedProp = nil b:RemoveAttachableProp(g) return end
  local g = hb0:CreateNewAttachableProp({ sPropName = "Gate", vPos = (q.d.vBasePosStart + q.d.vBasePosEnd) / 2, vDir = N(0, 0, 1) }) change(b, q, { oAttachedProp = g }) b:AddAttachableProp(g) end
OWN, BACK = {}, {}
''' + cut('HD.goTo = function(e, sTo)', '\nHD.renumber = ') + r'''
function own(s, r) LAST = nil if not act(s, r) then return false end if LAST and LAST.tFence then OWN[#OWN + 1] = { tItems = { { tFence = LAST.tFence } } } end return true end
local function go(e, sTo) local co, ok, r, w = coroutine.create(HD.goTo) repeat ok, r, w = coroutine.resume(co, e, sTo) until not ok or coroutine.status(co) == "dead" if not ok then ERR[#ERR + 1] = tostring(r) return "error" end return r and "done" or tostring(w) end
function undoOwn() local e = OWN[#OWN] if not e then return "nothing" end local r = go(e, "b") if r == "done" then OWN[#OWN] = nil BACK[#BACK + 1] = e end return r end
function redoOwn() local e = BACK[#BACK] if not e then return "nothing" end local r = go(e, "a") if r == "done" then BACK[#BACK] = nil OWN[#OWN + 1] = e else BACK = {} end return r end
function act(s, r) local b = newBcl() DO[s](b, r) if b:HasChanges() then mine(b) return true end return false end
local function postAt(x, z) for _, o in ipairs(posts()) do if o.d.vPos.x == x and o.d.vPos.z == z then return o end end end
function put(x1, z1, x2, z2, s, gate)   -- a panel of its own, nobody is told
  local b = newBcl() local function p(x, z) return postAt(x, z) or newPost(b, N(x, 0, z), s) end
  local q = newPanel(b, p(x1, z1), p(x2, z2), s)
  if gate then local g = hb0:CreateNewAttachableProp({ sPropName = gate, vPos = N((x1 + x2) / 2, 0, (z1 + z2) / 2), vDir = N(1, 0, 0) }) q.d.oAttachedProp = g b:AddAttachableProp(g) end
  commitNow(b, "put") MPZ.Coop.tFences[q.d.nEntityID] = q.d.nEntityID
end
function lone(x, z) local b = newBcl() newPost(b, N(x, 0, z), "Wood") commitNow(b, "put") end
function high(x1, z1, n) for _, q in ipairs(panels()) do if q.d.vBasePosStart.x == x1 and q.d.vBasePosStart.z == z1 then q.d.nWorldHeightEnd = n end end end
function outpost(x, z) ALL[postAt(x, z).d.nEntityID] = nil end   -- (its panels still name it)
function unpost(x, z) ALL[postAt(x, z).d.nEntityID] = nil for _, q in ipairs(panels()) do if q.d.vBasePosStart.x == x and q.d.vBasePosStart.z == z then q.d.oStartControlPost = nil end if q.d.vBasePosEnd.x == x and q.d.vBasePosEnd.z == z then q.d.oEndControlPost = nil end end end
function clear() ALL, SENT, LOG, BAD, ERR = {}, {}, {}, {}, {} MPZ.Coop.tFences = {} end
function truth(sPos) SENT, WAS = {}, { {}, {}, {} } HD.fenceAsk(nil, sPos) recv(1, "OK|X") for _, x in ipairs(SENT) do if x[2]:sub(1, 8) == "FENCEFIX" then return x[2] end end end
function mend() SENT, nFrom = {}, 0 local r = run(H.FENCEMEND, { "FENCEMEND" }) nFrom = 1 return r end
function broken() return #HD.brokenFences() end
function take(s) SENT = {} recv((s:find("^FENCEMEND") or s:find("^FENCETRUTH")) and 0 or 1, s) return SENT[1] and SENT[1][2] end
function one(s) SENT = {} act(s, function() return 0 end) end   -- a change of the first piece
function state() local r = {} for _, o in pairs(ALL) do local d = o.d
  if d.vBasePosStart then local a, b, x, y = v3(d.vBasePosStart), v3(d.vBasePosEnd), d.nWorldHeightStart, d.nWorldHeightEnd if a > b then a, b, x, y = b, a, y, x end r[#r + 1] = "Q" .. a .. ">" .. b .. " " .. d.sBoundaryType .. " " .. f9(x) .. " " .. f9(y) .. (d.oAttachedProp and " gate" or "")
  elseif not d.sPropName then r[#r + 1] = "P" .. v3(d.vPos) end end table.sort(r) return table.concat(r, "\n") end
'''
def game(me, n):
    L = LuaRuntime(unpack_returned_tuples=True); g = L.globals(); g.PEER = None if me == 0 else 'host'; g.ID0 = me * 100000
    L.execute(PRE)
    L.execute('WAS = { {}, {}, {} } PEERS = { %s }' % (', '.join(str(i) for i in range(1, n)) if me == 0 else '1')); return L, g
def play(seed, n=3, acts=60, calm=0.35, delay=0.4, back=0):
    R = random.Random(seed); G = [game(i, n) for i in range(n)]; now = 0.0; net = {}; done = []
    def flush(i):
        g = G[i][1]
        for x in list(g.SENT.values()):
            to = 0 if i else x[1]; s = x[2]; q = net.setdefault((i, to), []); t = max(now + R.uniform(0.02, delay), q[-1][0] if q else 0); q.append((t, s))
            if s.startswith('BARRIER|'): G[i][0].execute('function was(k, s) table.insert(WAS[k], s) end'); g.was(1 if i else x[1], s)
        G[i][0].execute('SENT = {}')
    def deliver():
        for (i, to), q in sorted(net.items()):
            while q and q[0][0] <= now:
                s = q.pop(0)[1]; G[to][1].NOW = now; G[to][1].recv(i if to == 0 else 1, s); flush(to)
    KINDS = ['draw'] * 4 + ['join'] * 2 + ['panel', 'postaway', 'kind', 'raise', 'move', 'split', 'gate', 'post']
    for k in range(acts):
        i = R.randrange(n); s = R.choice(KINDS if k > 6 else ['post', 'draw', 'draw']); G[i][1].NOW = now
        if back and R.random() < back:
            w = G[i][1].undoOwn() if R.random() < 0.7 else G[i][1].redoOwn(); done.append((round(now, 2), i, 'BACK ' + w)); flush(i)
        elif (G[i][1].own if back else G[i][1].act)(s, R.random): done.append((round(now, 2), i, s)); flush(i)
        for _ in range(R.choice([0, 1, 1, 3, 12] if R.random() < calm else [0, 1])): now += 0.05; deliver()
    for _ in range(400): now += 0.05; deliver()
    S = [g.state() for _, g in G]; bad = [(i, x) for i, (_, g) in enumerate(G) for x in g.BAD.values()]; left = sum(len(q) for q in net.values())
    return S, bad, done, left, G
if __name__ == '__main__':
    ok = n = 0
    def check(name, c, more=''):
        global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)[:700]), flush=True)
    first, many = int(sys.argv[1]) if len(sys.argv) > 1 else 1, int(sys.argv[2]) if len(sys.argv) > 2 else 60
    nDiff = nBad = nErr = nActs = nTruth = 0; ex = ''
    for seed in range(first, first + many):
        S, bad, done, left, G = play(seed); nActs += len(done)
        d = len(set(S)) > 1; nDiff += d; nBad += bool(bad); nTruth += sum('everybody is told' in x for x in G[0][1].LOG.values()); er = [x for _, g in G for x in g.ERR.values()]; nErr += len(er)
        if (d or bad) and not ex: ex = (seed, bad[:3], [sorted(set(S[0].split('\n')) ^ set(x.split('\n')))[:4] for x in S[1:]], er[:2])
        if os.environ.get('SHOW'): print(seed, len(done), 'diff' if d else '', bad[:2], er[:2])
    check('%d zoos, %d changes by three players at once: everybody has the same fences in the end' % (many, nActs), not nDiff, (nDiff, ex))
    check('never a panel without its post, a gate without its panel, a thing taken away twice, a block left open', not nBad, (nBad, ex))
    # a player takes back a change of a fence that has others' changes on top of it (HD.goTo)
    KINDS = ['post', 'draw', 'join', 'panel', 'postaway', 'kind', 'raise', 'move', 'split', 'gate']; wrong = []; tried = 0
    for me in (0, 1):
        for kind in KINDS:
            for seed in range(8):
                R = random.Random(seed); G = [game(i, 3) for i in range(3)]; WAY = []
                def run_all():
                    for _ in range(60):
                        some = False
                        for i in range(3):
                            for x in list(G[i][1].SENT.values()):
                                WAY.append((i, 0 if i else x[1], x[2])); some = True
                                if x[2].startswith('BARRIER|'): G[i][0].execute('function was(k, s) table.insert(WAS[k], s) end'); G[i][1].was(1 if i else x[1], x[2])
                            G[i][0].execute('SENT = {}')
                        while WAY: i, to, q = WAY.pop(0); G[to][1].NOW += 10; G[to][1].recv(i if to == 0 else 1, q)
                        if not some: return
                def st(): return [g.state() for _, g in G]
                for k in range(8): G[0][1].act('post' if k < 2 else R.choice(['draw', 'draw', 'join', 'gate']), R.random); run_all()
                w0 = st()
                if not G[me][1].own(kind, R.random): continue
                run_all(); w1 = st(); tried += 1
                G[2][1].put(200, 200, 204, 200, 'Wood'); G[0][1].put(200, 200, 204, 200, 'Wood'); G[1][1].put(200, 200, 204, 200, 'Wood'); w2 = st()
                r1 = G[me][1].undoOwn(); run_all(); u = st(); r2 = G[me][1].redoOwn(); run_all(); v = st(); r3 = G[me][1].undoOwn(); run_all(); z = st()
                extra = set(w2[0].split('\n')) - set(w1[0].split('\n')); want = set(w0[0].split('\n')) | extra
                if not ((r1, r2, r3) == ('done',) * 3 and len(set(u)) == len(set(v)) == len(set(z)) == 1 and set(u[0].split('\n')) - {''} == want - {''} and v == w2 and z == u) or any(g.BAD[1] or g.ERR[1] for _, g in G):
                    wrong.append((me, kind, seed, r1, r2, r3, sorted((set(u[0].split('\n')) ^ want) - {''})[:4], [list(g.BAD.values())[:2] + list(g.ERR.values())[:2] for _, g in G]))
    check('%d changes of ten kinds, by the host and by a guest, taken back, made again and taken back under a fence of somebody else: the same in all three zoos' % tried, not wrong, (len(wrong), wrong[:4]))
    # the wall of a tank with water in it
    TOLD = []
    def tank(bRefill, bStubborn, who, drain=False):
        G = [game(i, 3) for i in range(3)]
        for _, g in G:
            for x1, z1, x2, z2 in ((20, 20, 24, 20), (24, 20, 24, 24), (24, 24, 20, 24), (20, 24, 20, 20)): g.put(x1, z1, x2, z2, 'Glass')
            g.flood(22, 22, bRefill)
        def run_all():
            for _ in range(60):
                WAY = []
                for i in range(3):
                    for x in list(G[i][1].SENT.values()):
                        WAY.append((i, 0 if i else x[1], x[2])); TOLD.append(x[2])
                        if x[2].startswith('BARRIER|'): G[i][0].execute('function was(k, s) table.insert(WAS[k], s) end'); G[i][1].was(1 if i else x[1], x[2])
                    G[i][0].execute('SENT = {}')
                for i, to, q in WAY: G[to][1].NOW += 10; G[to][1].recv(i if to == 0 else 1, q)
                if not WAY: return
        TOLD.clear(); w0 = [g.state() for _, g in G]; G[who][1].own('postaway', lambda: 0.3); run_all(); w1 = [g.state() for _, g in G]
        for g, _ in G if drain else (): g.execute('drain()')
        for _, g in G: g.put(200, 200, 204, 200, 'Wood')
        G[who][0].execute('STUBBORN = %s' % str(bStubborn).lower()); r = G[who][1].undoOwn(); run_all()
        return r, w0, w1, [g.state() for _, g in G], [g.WATER is not None and g.HEAT == 20 for _, g in G], [list(g.ERR.values()) + list(g.BAD.values()) for _, g in G]
    got = [tank(b, False, w) for b in (True, False) for w in (0, 1)]
    check('the wall of a tank put back while the water stands: made, and every zoo has its water after it', all(r == 'done' and w1[0] != w0[0] and all(set(w0[0].split('\n')) <= set(x.split('\n')) for x in u) and len(set(u)) == 1 and w == [True] * 3 and not any(e) for r, w0, w1, u, w, e in got), [(x[0], x[4], x[5]) for x in got])
    got = [tank(True, False, w, True) for w in (0, 1)]
    check('... the water ran out when the wall went: the same, not the new cold water the game fills in', all(r == 'done' and w == [True] * 3 and not any(e) and len(set(u)) == 1 for r, w0, w1, u, w, e in got), [(x[0], x[4], x[5]) for x in got])
    got = [(tank(True, True, w), [x for x in TOLD if 'LAKE' in x]) for w in (0, 1)]
    check('... refused all the same: nothing is lost, the water neither', all('does not allow' in r and all(set(a.split('\n')) <= set(x.split('\n')) for a, x in zip(w1, u)) and w == [True] * 3 and not any(e) and not told for (r, w0, w1, u, w, e), told in got), [(x[0][0], x[0][4], x[0][5], x[1]) for x in got])
    nDiff = nBad = nBack = nNo = 0; ex = ''
    for seed in range(first, first + many):
        S, bad, done, left, G = play(seed, back=0.3); d = len(set(S)) > 1; nDiff += d; nBad += bool(bad)
        nBack += sum(x[2] == 'BACK done' for x in done); nNo += sum(x[2].startswith('BACK ') and x[2] not in ('BACK done', 'BACK nothing') for x in done)
        er = [x for _, g in G for x in g.ERR.values()]
        if (d or bad or er) and not ex: ex = (seed, bad[:3], [sorted(set(S[0].split('\n')) ^ set(x.split('\n')))[:4] for x in S[1:]], er[:2])
    check('three players at once, undo and redo in between (%d made, %d refused because of what others changed): the same fences in the end' % (nBack, nNo), not nDiff and not nBad and nBack > 50, (nDiff, nBad, ex))
    print('   (the host told %d times how it looks, %d changes answered with an error)' % (nTruth, nErr))
    print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
