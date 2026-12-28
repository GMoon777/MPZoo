"""Offline test: a path a guest lays and the host's game refuses is taken back in the guest's game, at once and without holding up the host. The path that
is shown is never touched again (with a tunnel that stops the real game, see dev/t_path2.lua). On 27/12/2026 the host refused 22 of 55 glass tunnels, ten seconds each, and they stayed
at the guest. Three players with the real link.lua, coop.lua, driftsync.lua and heal.lua.    python pathno_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
CODE = [open(os.path.join(DEV, f + '.lua'), encoding='utf-8').read() for f in ('driftsync', 'heal')]
# a path stands at its end, as a thing; NOPATH: the game refuses it; MOVED: it was set again while it was shown
MOCK += '''
W.volumes = any()
for _, k in ipairs({ "SetSplinePathData", "SetSplineBorderData", "SetSplineBuildingOptions", "SetSplineControlPoint" }) do rawset(W.volumes, k, function() end) end
VC, SAWVC = { AngleSnapActive = false, SplineLengthFixedActive = false, SplineLengthFixed = 8.0, AddTunnel = false }, {}
for k in pairs(VC) do rawset(W.volumes, "GetVC" .. k, function() return VC[k] end) rawset(W.volumes, "SetVC" .. k, function(_, v) VC[k] = v end) end
function vc() return tostring(VC.AngleSnapActive) .. tostring(VC.SplineLengthFixedActive) .. string.format("%g", VC.SplineLengthFixed) .. tostring(VC.AddTunnel) end
rawset(W.volumes, "CreateMoveObjectForVolumeSpline", function(_, h, tr)
  SAWVC[#SAWVC + 1] = vc()
  local c = { kind = "P", s = "path", id = newId(), bPath = true, v = tr.v, q = tr.q } h.t[#h.t + 1] = c
  return setmetatable({ c = c }, { __index = function(_, k) if k == "SetTransform" then return function(o, t) o.c.v = t.v or o.c.v if CUR_PT and CUR_PT.cl.h == h then MOVED = true end end end return O[k] end })
end)
for _, k in ipairs({ "BeginVolumeModificationsBlock", "EndVolumeModificationsBlock", "SetPerformTerrainModificationsModifyVolumes", "SetCanCommitResultModifyVolumes", "SetErrorOnPathMergeUnchangedModifyVolumes" }) do HM[k] = function() end end
local can0 = U.CanCommitPreview
local function no(pt) for _, c in ipairs(pt and pt.cl and pt.cl.h.t or {}) do if c.bPath and NOPATH then NASKED = (NASKED or 0) + 1 return true end end end
U.CanCommitPreview = function(pt) local b = can0(pt) if b and no(pt) then return false end return b end
U.CanCommitPreviewApprox = U.CanCommitPreview
'''
def drill(G, frames, loads):
    for L in G.values():
        L.execute('MPZ.bAutoLoad = nil MPZ.Lobby.SAID = {}')
        for c in CODE: L.execute(c)
        L.execute('''function commit(h)
  local u = api.undo
  local cl = h:GetFullUndoChangeList()
  local wt, pt = u.PreviewChangeList(cl)
  while pt == nil do coroutine.yield() wt, pt = u.PreviewChangeList(cl) end
  while not u.IsOperationComplete(wt) do coroutine.yield() end
  while u.CanCommitPreview(pt) == nil do coroutine.yield() end
  wt = u.CommitPreview(pt)
  while not u.IsOperationComplete(wt) do coroutine.yield() end
  u.Checkpoint({})
end
function lay(x, z, n)   -- n paths, each from the end of the one before, as fast as the tool lets them be laid
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local W, V3 = api.world.GetWorldAPIs(), require("Vector3")
    local Q = { GetF = function() return V3:new(0, 0, 1) end, GetU = function() return V3:new(0, 1, 0) end }
    for i = 1, n do
      local h = W.editors:CreateUndoOperationsHierarchy()
      local o = W.volumes:CreateMoveObjectForVolumeSpline(h, { q = Q, v = V3:new(x + (i - 1) * 8, 0, z), GetPos = function(t) return t.v end }, false, false, true, false)
      W.volumes:SetSplinePathData(o, "glasstunnelpublicpath", "x", "y", "z", 2, 1, 3, 0)
      o:SetTransform({ q = Q, v = V3:new(x + i * 8, 0, z) }, {})
      commit(h)
    end
  end)
end
function put(x, z)
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local W, V3 = api.world.GetWorldAPIs(), require("Vector3")
    local h = W.editors:CreateUndoOperationsHierarchy()
    h:StartEditingPart_Scenery(h:CreateNewPart("lamp", 0)):SetTransform({ q = { GetF = function() return V3:new(0, 0, 1) end, GetU = function() return V3:new(0, 1, 0) end }, v = V3:new(x, 0, z) })
    commit(h)
  end)
end''')
    zoo = lambda k: G[k].eval('zoo()').split()
    n = lambda s: [sum(s in p for p in zoo(k)) for k in (0, 1, 2)]
    same = lambda: zoo(0) == zoo(1) == zoo(2)
    said = lambda k: [str(s) for s in G[k].globals().MPZ.Lobby.SAID.values()]
    l0 = loads(); frames(300)
    G[1].globals().lay(500, 1, 3); frames(400); check('paths of a guest the host takes: three in every zoo', n('path') == [3] * 3 and same(), n('path'))
    G[1].execute('VC.SplineLengthFixedActive, VC.SplineLengthFixed, VC.AddTunnel = true, 4.0, true'); own = [L.eval('vc()') for L in G.values()]
    for L in G.values(): L.execute('SAWVC = {}')
    G[1].globals().lay(550, 1, 1); frames(260)
    check('a path is laid with the length, angle and tunnel settings of the player who draws it', [list(L.globals().SAWVC.values()) for L in G.values()] == [[own[1]]] * 3 and own[0] != own[1], [list(L.globals().SAWVC.values()) for L in G.values()])
    check('... and everybody has their own settings again', [L.eval('vc()') for L in G.values()] == own)
    G[0].execute('NOPATH = true NASKED = 0'); G[1].globals().lay(600, 1, 1); frames(260)
    check('one the host refuses: gone at its player again, nowhere else either', n('path') == [4] * 3 and same(), n('path'))
    check('... its player is told', any('path' in s for s in said(1)), said(1))
    check('... the host spent no more than a hundred frames on it', 40 <= G[0].eval('NASKED') <= 100, G[0].eval('NASKED'))
    G[1].globals().lay(700, 1, 5); frames(900); check('five joined to one another, all refused: all gone', n('path') == [4] * 3 and same(), n('path'))
    G[1].globals().lay(800, 1, 1); frames(12); G[1].globals().put(850, 5); frames(400)
    check('... the settings came back after refused ones too', [L.eval('vc()') for L in G.values()] == own)
    check('something built on top of a refused one stays', n('lamp;850') == [1] * 3, n('lamp;850'))
    # the host's own path, which one guest's game refuses (0.5.13 of dkdknight)
    G[0].execute('NOPATH = nil'); G[1].execute('NOPATH = true'); G[0].globals().lay(900, 1, 1); frames(6000)
    check("a path of the host's that a guest refuses every time: taken back in every game", n('path') == [4] * 3 and same(), n('path'))
    check('... the host is told', any('path' in s for s in said(0)), said(0))
    G[1].execute('NOPATH = nil'); G[0].globals().lay(950, 1, 1); frames(400); check('... the next one stands everywhere', n('path') == [5] * 3 and same(), n('path'))
    # what only this game tells itself is refused from another player (0.5.13 of dkdknight)
    z0 = zoo(0)
    for s in ('UNPATH', 'UNDOOWN|UNDO', 'FENCETRUTH|all', 'FENCEMEND'): G[1].globals().MPZ.Coop.N.send(s)
    frames(200); check('a guest cannot give the orders the host gives itself', zoo(0) == z0 and same(), (len(z0), len(zoo(0))))
    check('no path was touched while it was shown', not any(L.globals().MOVED for L in G.values()))
    check('nobody loaded, nobody was told to synchronise', loads() == l0 and not any('ynchronis' in s for k in G for s in said(k)), (l0, loads()))
    check('no crash', not any(list(L.globals().CRASHES.values()) for L in G.values()), [list(L.globals().CRASHES.values()) for L in G.values()])
run(1, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
