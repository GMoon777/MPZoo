"""Parts that only go on the ground (the entrance of a burrow), without the game: the real code of coop.lua that places and moves the parts of
another player, over a pretend game that refuses such a part unless it is set down with the call of the tool for the ground. Run: python ground_test.py"""
import os, sys
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.abspath(__file__)); src = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
def cut(a, b): i = src.index(a); return src[i:src.index(b, i)]
L = LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
LOG, PARTS, NEXT, HD, SHIFT, NTRY = {}, {}, 100, { theirs = function() end, tMyMove = {} }, 0, 0
local function L(s) LOG[#LOG + 1] = s end
local V = {} V.__index = V V.new = function(_, x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
V.GetX = function(v) return v.x end V.GetY = function(v) return v.y end V.GetZ = function(v) return v.z end
local Vector3, Quaternion, TransformQ = V, { FromFU = function(f, u) return { f = f, u = u } end }, { FromOrPos = function(q, p) return { q = q, p = p } end }
OPEN = nil
local prevPreview = function(cl) assert(not OPEN, "two previews") OPEN = cl NTRY = NTRY + 1 return 1, cl end
local prevCommit = function(cl) assert(OPEN == cl) OPEN = nil for _, o in ipairs(cl) do PARTS[o.id] = o end return 1 end
api = { undo = { IsOperationComplete = function() return true end, CancelPreview = function(cl) assert(OPEN == cl) OPEN = nil return 1 end, Checkpoint = function() end, Reason_Ground = 7,
    CanCommitPreview = function(cl) for _, o in ipairs(cl) do if o.sName == "burrow" and not o.bGround or o.sName == "never" then return false end end return true end,
    GetCommitFailReasons = function() return { NotOnTerrain = true } end },
  entity = { CreateRequestCompletionToken = function() return 1 end, HaveRequestsCompleted = function() return true end },
  world = { GetWorldAPIs = function() return { placement = { GetPartResourceName = function(_, id) return PARTS[id] and PARTS[id].sName end } } end } }
MPZ = { Coop = {} }
local ed = { TerrainActionType_None = 0, TerrainActionType_PathJoinPartFlatten = 3 }
local function prevSetTerAct() end
local function obj(sName, id) return { sName = sName, id = id, SetTransform = function(o, t) o.p, o.bGround = t.p, false end, SetScale = function() end, GetPosition = function(o) return o.p end, GetPlacementPartID = function(o) return o.id end,
  SetTransformForSurfacePlacement = function(o, p, n, q, b) assert(b == true) o.p, o.bGround = V:new(p.x, p.y + SHIFT, p.z), true end } end
local function newHier() local t = {} return { CreateNewPart = function(_, s) NEXT = NEXT + 1 return obj(s, NEXT) end, EditExistingPart = function(_, id) return obj(PARTS[id].sName, id) end,
  StartEditingPart_Scenery = function(_, o) t[#t + 1] = o return o end, SetCashPos = function() end, GetFullUndoChangeList = function() return t end, CreateAdditionalPostOpChangelists = function() return {} end } end
local function wait(f) while not f() do coroutine.yield() end end
local function acquire() end
local function partName() return true end
local PL, nFrom = { GetPartResourceName = function(_, id) return PARTS[id] and PARTS[id].sName end }, 1
local H = {}
''' + cut('local function setXform(obj, a, i, tCtx)', '-- unrecorded hierarchy.') + cut('-- the ground under a part: asked as', 'local nFrom = 1') + cut('H.PLACE = function(a)', '-- DELETE|id,id,...') + r'''
function run(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end NTRY = 0 local r = H[a[1]](a) assert(not OPEN, "a preview left open") return r end
''')
g = L.globals(); ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)), flush=True)
X = '|5.5|2.0|-9.0|0|0|1|0|1|0|1|T3'
r = g.run('PLACE|1|tree' + X); check('any part: placed at the first try', r.startswith('OK|PLACE|1|') and g.NTRY == 1, (r, g.NTRY))
r = g.run('PLACE|2|burrow' + X); check('a burrow: refused, then set down as the tool for the ground does it', r.startswith('OK|PLACE|2|') and g.NTRY == 2, (r, g.NTRY)); b = r.split('|')[3]
check('... the reason is in the log', any('NotOnTerrain' in s for s in g.LOG.values()), list(g.LOG.values()))
r = g.run('PLACE|3|tree' + X); check('... and the next part as before', r.startswith('OK|') and g.NTRY == 1 and L.eval('HD.bSurface') is False, r)
r = g.run('MOVE|' + b + X.replace('5.5', '7.5')); check('a burrow is moved too', r.startswith('OK|MOVE|') and L.eval('PARTS[%s].p.x' % b) == 7.5, r)
r = g.run('PARTS|' + '\x1e'.join(('PLACE|%d|%s' % (i, s) + X).replace('|', '\x1d') for i, s in ((5, 'tree'), (6, 'burrow')))); check('several parts at once', r.startswith('OK|PARTS|5:'), r)
k = L.eval('(function() local n = 0 for _ in pairs(PARTS) do n = n + 1 end return n end)()')
r = g.run('PLACE|7|never' + X); check('a part the game never takes: refused, tried twice, nothing placed', r.startswith('REFUSED|PLACE|7|') and g.NTRY == 2 and L.eval('(function() local n = 0 for _ in pairs(PARTS) do n = n + 1 end return n end)()') == k, (r, g.NTRY))
L.execute('SHIFT = 3'); r = g.run('PLACE|8|burrow' + X); check('one that would stand elsewhere: refused', r.startswith('REFUSED|PLACE|8|'), r)
r = g.run('MOVE|999' + X); check('a part that is not here: not tried again', 'missing' in r and g.NTRY == 0, r)
print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
