"""Offline test: a ready-made building stands the same way round for everybody. The game chooses the frame of a blueprint among several directions, not the same
one each time: a restaurant a guest placed stood back to front at the host, exhibits of the host a quarter of a turn off at the guest (27/12/2026). Here the
frame is chosen at random. Three players with the real link.lua, coop.lua and driftsync.lua.    python blueprint_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
DRIFT = open(os.path.join(DEV, 'driftsync.lua'), encoding='utf-8').read()
MOCK += r'''
LOADED, ALIVE, NLOAD, FRAMES = nil, setmetatable({}, { __mode = "k" }), 0, 4
BP = {} for i = 1, 30 do BP[i] = { s = i == 1 and "door" or i == 2 and "sign" or i < 6 and "window" or "wall", x = 100 + (i * 7) % 11, y = i % 4, z = 50 + (i * 5) % 13 } end
W.worldserialisation = any()
rawset(W.worldserialisation, "LoadBlueprintFromFile", function() collectgarbage() if next(ALIVE) then return false end LOADED = true NLOAD = NLOAD + 1 return true end)
api.gamevolatileconfig = any() rawset(api.gamevolatileconfig, "GetDefaultToBoundingBoxAlignment", function() return false end) rawset(api.gamevolatileconfig, "GetShouldFlattenTerrain", function() return true end)
W.scenery_puppets.HasPartsRequiringUpdate = function() return false end
rawset(W.scenery_puppets, "PlacementIDToEntityID", function(_, id) return PARK.parts[id] and id or nil end)
W.gameterrain = any() rawset(W.gameterrain, "GetAllLakes", function() return {} end)
local function vec(t) return V:new(t[1], t[2], t[3]) end
local function quat(F, U) return { GetF = function() return vec(F) end, GetU = function() return vec(U) end } end
local CM = {} CM.__index = CM
local function base(o, w) o.p, o.F, o.U = { 105, 0, 56 }, { math.sin(w), 0, math.cos(w) }, { 0, 1, 0 } end
CM.GetPosition = function(o) return vec(o.p) end CM.GetQuaternion = function(o) return quat(o.F, o.U) end CM.GetScale = function() return 1 end CM.GetMirrorMask = function() return 0 end
CM.GetOBB = function() end CM.Destroy = function() end CM.ContainsHabitatBoundary = function() return false end CM.DecayCompositeAlignmentType = function() end
CM.RequestCompositeAlignmentType = function() end CM.SetCompositeOriginToOBBCentre = function(o) o.p = { 105, 0, 56 } end CM.StartTransformChanges = function() end CM.EndTransformChanges = function() end
CM.GetFlattenTerrainToggleState = function() return 0 end CM.CompositeAlignmentType_ItemAligned = 1
CM.AlignCompositeRotation = function(o) base(o, math.random(0, FRAMES - 1) * math.pi / 2) end
CM.SetTransform = function(o, t)   -- the parts go with it
  local f, u, v = t.q:GetF(), t.q:GetU(), t.v
  local a0, a1 = math.atan(o.F[1], o.F[3]), math.atan(f:GetX(), f:GetZ())
  local w = a1 - a0 local c, s = math.cos(w), math.sin(w)
  for _, q in ipairs(o.t or {}) do local x, y, z = q.v:GetX() - o.p[1], q.v:GetY() - o.p[2], q.v:GetZ() - o.p[3] q.v = V:new(x * c + z * s + v:GetX(), y + v:GetY(), z * c - x * s + v:GetZ()) end
  o.p, o.F, o.U = { v:GetX(), v:GetY(), v:GetZ() }, { f:GetX(), f:GetY(), f:GetZ() }, { u:GetX(), u:GetY(), u:GetZ() }
end
HM.CreateCompositeObject = function() return setmetatable({ p = { 0, 0, 0 }, F = { 0, 0, 1 }, U = { 0, 1, 0 } }, CM) end
HM.IsLoadedBlueprintReadyForEditing = function() return true end HM.GetLoadedBlueprintLakeCount = function() return 0 end
HM.AddBlueprintToCompositeObject = function(h, comp)
  if not LOADED then error("no blueprint") end LOADED = nil ALIVE[h] = true comp.t = {}
  for _, b in ipairs(BP) do local c = { kind = "P", s = b.s, id = newId(), v = V:new(b.x, b.y, b.z) } h.t[#h.t + 1] = c comp.t[#comp.t + 1] = c end
end
HM.SetPerformTerrainModificationsModifyVolumes = function() end HM.BeginVolumeModificationsBlock = function() end HM.EndVolumeModificationsBlock = function() end HM.SetCanCommitResultModifyVolumes = function() end HM.SetErrorOnPathMergeUnchangedModifyVolumes = function() end
local cp0 = U.CommitPreview
U.CommitPreview = function(pt) if pt and pt.cl.h.t[1] and pt.cl.h.t[1].s == "door" then NBP = (NBP or 0) + 1 end return cp0(pt) end
'''
TOOL = '''function build(x, z, w)
  BUILT = nil
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local W, u, V3 = api.world.GetWorldAPIs(), api.undo, require("Vector3")
    while not W.worldserialisation:LoadBlueprintFromFile("/run/Blueprints/x.blueprint") do coroutine.yield() end
    local h = W.editors:CreateUndoOperationsHierarchy()
    local comp = h:CreateCompositeObject({})
    h:AddBlueprintToCompositeObject(comp)
    comp:DecayCompositeAlignmentType(1) comp:SetCompositeOriginToOBBCentre() comp:AlignCompositeRotation()
    local cl = h:GetFullUndoChangeList()
    local wt, pt = u.PreviewChangeList(cl)
    while pt == nil do coroutine.yield() wt, pt = u.PreviewChangeList(cl) end
    while not u.IsOperationComplete(wt) do coroutine.yield() end
    for i = 1, 5 do comp:SetTransform({ q = { GetF = function() return V3:new(math.sin(w * i / 5), 0, math.cos(w * i / 5)) end, GetU = function() return V3:new(0, 1, 0) end }, v = V3:new(x - 5 + i, 0, z) }, {}) coroutine.yield() end
    while u.CanCommitPreview(pt) == nil do coroutine.yield() end
    wt = u.CommitPreview(pt)
    u.Checkpoint({})
    while not u.IsOperationComplete(wt) do coroutine.yield() end
    BUILT = true
  end)
end'''
def drill(G, frames, loads):
    for L in G.values(): L.execute(DRIFT); L.execute(TOOL)
    def zoo(k): return sorted((p[0], round(float(p[1]), 1) + 0, round(float(p[3]), 1) + 0) for p in (x.split(';') for x in G[k].eval('zoo()').split()))
    def same():
        a = [zoo(k) for k in G]
        return all(len(x) == len(a[0]) and all(p[0] == q[0] and abs(p[1] - q[1]) < 0.35 and abs(p[2] - q[2]) < 0.35 for p, q in zip(x, a[0])) for x in a[1:]) or all(near(a[0], x) for x in a[1:])
    def near(a, b):
        b = list(b)
        for p in a:
            q = next((q for q in b if q[0] == p[0] and abs(p[1] - q[1]) < 0.3 and abs(p[2] - q[2]) < 0.3), None)
            if q is None: return False
            b.remove(q)
        return not b
    bad = lambda: [str(x) for L in G.values() for x in L.globals().CRASHES.values()]
    log = lambda k, s: [str(x)[:150] for x in G[k].globals().MPZ.LOG.values() if s in str(x)]
    nbp = lambda: [L.eval('NBP or 0') for L in G.values()]
    frames(300); n0, l0 = len(zoo(0)), loads()
    nOk = 0
    for i in range(12):
        G[i % 3].globals().build(500 + 60 * i, 300, 0.5 + i * 1.1); frames(420); nOk += same()
    check('twelve buildings, from all three, the frame chosen at random: the same way round everywhere', nOk == 12 and len(zoo(0)) == n0 + 360, (nOk, [len(zoo(k)) - n0 for k in G]))
    check('... at the first try', nbp() == [12] * 3, nbp())
    check('... every part known by its number at the others', not log(0, 'NOT SENT') and all('unmatched=0 more than half a metre apart=0' in x for k in G for x in log(k, 'blueprint ids matched')), [x for k in G for x in log(k, 'blueprint ids matched')][-3:])
    n1 = len(zoo(0))
    G[2].execute('api.undo.Undo()'); frames(300)
    check('undo of the last one takes it away everywhere', same() and len(zoo(0)) == n1 - 30, [len(zoo(k)) - n1 for k in G])
    n1 = len(zoo(0)); G[1].globals().build(500, 700, 1); t = 0
    while t < 200 and len(zoo(1)) == n1: frames(1); t += 1
    for _ in range(12): G[1].execute('if api.undo.Undo then local ok = not api.undo.IsBusy() and not DONE1 and api.undo.Undo() if ok then DONE1 = true end end'); frames(1)
    frames(500); check('undo pressed at once after placing: gone everywhere', same() and len(zoo(0)) == n1, [len(zoo(k)) - n1 for k in G])
    # the movement not known: found out by looking at the parts, taken back and put right
    for L in G.values(): L.execute('MPZ.Coop.HD.rideMove = function() return nil, "test" end NBP = 0')
    n1, nOk = len(zoo(0)), 0
    for i in range(12):
        G[i % 3].globals().build(500 + 60 * i, 500, 0.3 + i * 0.9); frames(900); nOk += same()
    check('the same without the movement: looked at, taken back and turned', nOk == 12 and len(zoo(0)) == n1 + 360, (nOk, [len(zoo(k)) - n1 for k in G]))
    check('... some needed a second try, none a third', max(nbp()) > 12 and max(nbp()) <= 24, nbp())
    G[2].execute('api.undo.Undo()'); frames(400)
    check('... and undo takes away that one, no other', same() and len(zoo(0)) == n1 + 330, [len(zoo(k)) - n1 for k in G])
    # a building one game does not take: what comes after it still arrives
    for L in G.values(): L.execute('MPZ.bAutoLoad = nil MPZ.Heal = { Look = function() end }')   # (as in the game: put right in the background, no load)
    for what, answer in (('refused', '"REFUSED|BLUEPRINT|no room"'), ('an error', 'error("no room")'), ('never answered', '"NOTHING"')):
        G[1].execute('KEEP = MPZ.Coop.H.BLUEPRINT MPZ.Coop.H.BLUEPRINT = function() %s end' % (answer if answer.startswith('error') else 'return ' + answer))
        n1 = len(zoo(0)); G[0].globals().build(500, 900, 1); frames(300)
        G[1].execute('MPZ.Coop.H.BLUEPRINT = KEEP')
        G[0].execute('local n = 0 for id in pairs(PARK.parts) do if id > n then n = id end end MPZ.Coop.HD.send("PNAME|\\1" .. n .. "\\2|P|x")')   # (a message that names a part of it)
        G[0].execute('api.undo.Undo()'); G[0].globals().build(900, 900, 1); frames(300 if answer != '"NOTHING"' else 2200)
        check('a building ' + what + ' in one game: the undo and the next building arrive there all the same', same() and len(zoo(0)) == n1 + 30, [len(zoo(k)) - n1 for k in G])
    # the answer comes after its time, when the next building already waits for its own
    n1 = len(zoo(0)); G[1].execute('KEEP = MPZ.Coop.H.BLUEPRINT MPZ.Coop.H.BLUEPRINT = function(a) if LATE then return KEEP(a) end LATE = KEEP(a) return "NOTHING" end')
    G[0].globals().build(1500, 900, 1); frames(3300); G[0].globals().build(1700, 900, 1); t = 0
    m = len(log(0, 'blueprint ids matched'))
    G[1].execute('MPZ.Coop.N.send(LATE)'); frames(400); G[1].execute('MPZ.Coop.H.BLUEPRINT = KEEP')
    x = [y for y in log(0, 'blueprint ids matched') if '(peer 1)' in y][-2:]
    check('an answer after its time: each building gets its own numbers', len(x) == 2 and all('unmatched=0 more than half a metre apart=0' in y for y in x) and same() and len(zoo(0)) == n1 + 60, (x, [len(zoo(k)) - n1 for k in G]))
    # never answered, undone, and the same one placed again at the same spot
    n1 = len(zoo(0)); G[1].execute('KEEP = MPZ.Coop.H.BLUEPRINT N1 = 0 MPZ.Coop.H.BLUEPRINT = function(a) N1 = N1 + 1 if N1 == 1 then return "NOTHING" end return KEEP(a) end')
    G[0].globals().build(1900, 900, 1); frames(1700); G[0].execute('api.undo.Undo()'); frames(200); G[0].globals().build(1900, 900, 1); frames(500); G[1].execute('MPZ.Coop.H.BLUEPRINT = KEEP')
    lost = len(log(0, 'NOT SENT')); G[0].execute('SENT0 = nil for id in pairs(PARK.parts) do if id > (SENT0 or 0) then SENT0 = id end end MPZ.Coop.HD.send("PNAME|\\1" .. SENT0 .. "\\2|P|x")'); frames(60)
    lost = len(log(0, 'NOT SENT')) - lost; frames(4500)   # (parts of the first one were given piece by piece meanwhile: taken away again by the look in the background)
    check('undone without an answer and placed again at the same spot: the new one has its numbers, nothing of the first is left', lost == 0 and same() and len(zoo(1)) == n1 + 30, (lost, [len(zoo(k)) - n1 for k in G], log(1, 'DRIFT')[-4:]))
    n1 = len(zoo(0)); G[0].execute('KEEP = MPZ.Coop.H.BLUEPRINT MPZ.Coop.H.BLUEPRINT = function() return "REFUSED|BLUEPRINT|no room" end'); G[1].globals().build(1200, 900, 1); frames(400); G[0].execute('MPZ.Coop.H.BLUEPRINT = KEEP')
    check('a guest\'s building the host does not take: taken away there too', same() and len(zoo(1)) == n1, [len(zoo(k)) - n1 for k in G])
    G[1].globals().build(1200, 1000, 1); frames(400); check('... its next one stands everywhere', same() and len(zoo(0)) == n1 + 30, [len(zoo(k)) - n1 for k in G])
    check('nobody loaded, no crash', loads() == l0 and not bad(), (l0, loads(), bad()[:3]))
for seed in (1, 2, 3): run(seed, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
