"""Offline test: a path a guest lays and the host's game refuses is taken back in the guest's game, at once and without holding up the host; one the host's
game only takes the way its own path tool does it is laid that way. On 27/12/2026 the host refused 22 of 55 glass tunnels, ten seconds each, and they stayed
at the guest. Three players with the real link.lua, coop.lua, driftsync.lua and heal.lua.    python pathno_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
CODE = [open(os.path.join(DEV, f + '.lua'), encoding='utf-8').read() for f in ('driftsync', 'heal')]
# a path stands at its end, as a thing; NOPATH: the game refuses it; TOOLWAY: it takes it only when the path is set again while it is shown
MOCK += '''
W.volumes = any()
for _, k in ipairs({ "SetSplinePathData", "SetSplineBorderData", "SetSplineBuildingOptions", "SetSplineControlPoint" }) do rawset(W.volumes, k, function() end) end
rawset(W.volumes, "CreateMoveObjectForVolumeSpline", function(_, h, tr)
  local c = { kind = "P", s = "path", id = newId(), bPath = true, v = tr.v, q = tr.q } h.t[#h.t + 1] = c
  return setmetatable({ c = c }, { __index = function(_, k) if k == "SetTransform" then return function(o, t) o.c.v = t.v or o.c.v if CUR_PT and CUR_PT.cl.h == h then o.c.bShown = true end end end return O[k] end })
end)
for _, k in ipairs({ "BeginVolumeModificationsBlock", "EndVolumeModificationsBlock", "SetPerformTerrainModificationsModifyVolumes", "SetCanCommitResultModifyVolumes", "SetErrorOnPathMergeUnchangedModifyVolumes" }) do HM[k] = function() end end
local can0 = U.CanCommitPreview
local function no(pt) for _, c in ipairs(pt and pt.cl and pt.cl.h.t or {}) do if c.bPath and (NOPATH or TOOLWAY and not c.bShown) then NASKED = (NASKED or 0) + 1 return true end end end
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
    G[0].execute('NOPATH = true NASKED = 0'); G[1].globals().lay(600, 1, 1); frames(260)
    check('one the host refuses: gone at its player again, nowhere else either', n('path') == [3] * 3 and same(), n('path'))
    check('... its player is told', any('path' in s for s in said(1)), said(1))
    check('... the host tried both ways and spent no more than a hundred frames on it', 40 <= G[0].eval('NASKED') <= 100, G[0].eval('NASKED'))
    G[1].globals().lay(700, 1, 5); frames(900); check('five joined to one another, all refused: all gone', n('path') == [3] * 3 and same(), n('path'))
    G[1].globals().lay(800, 1, 1); frames(12); G[1].globals().put(850, 5); frames(400)
    check('something built on top of a refused one stays', n('lamp;850') == [1] * 3, n('lamp;850'))
    G[0].execute('NOPATH = nil TOOLWAY = true'); G[1].globals().lay(900, 1, 1); frames(400)
    check('one the host takes only as its own tool does it: laid in every zoo', n('path;908') == [1] * 3, n('path;908'))
    check('nobody loaded, nobody was told to synchronise', loads() == l0 and not any('ynchronis' in s for k in G for s in said(k)), (l0, loads()))
    check('no crash', not any(list(L.globals().CRASHES.values()) for L in G.values()), [list(L.globals().CRASHES.values()) for L in G.values()])
run(1, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
