"""Offline test of two things in coop.lua: what is joined to a fence, found from post to panel (HD.joined), and a task of the session that the game
leaves in the middle (HD.lost): another one goes on.    python lost_test.py"""
import os, sys
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); src = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
def cut(a, b): i = src.index(a); return src[i:src.index(b, i)]
L = LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
local V = {} V.__index = V V.new = function(_, x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
HD, NEXT, CALLS = {}, 100, 0
local function obj(d) NEXT = NEXT + 1 d.nEntityID = NEXT return { d = d, GetAllData = function(o) if o.bGone then error("gone") end return o.d end } end
local JOIN = {}
function post(x) return obj({ vPos = V:new(x, 0, 0) }) end
function panel(a, b, bGate) local o = obj({ vBasePosStart = a.d.vPos, vBasePosEnd = b.d.vPos, oStartControlPost = a, oEndControlPost = b, oAttachedProp = bGate and obj({ sPropName = "Gate", vPos = a.d.vPos }) or nil })
  for _, p in ipairs({ a, b }) do JOIN[p] = JOIN[p] or {} JOIN[p][#JOIN[p] + 1] = o end return o end
local hb = { GetPanelsConnectedToControlPost = function(_, p) CALLS = CALLS + 1 return JOIN[p] or {} end,
  GetAllConnectedBoundaryObjects = function() error("the game would leave the session here") end,
  GetPanelForAttachableProp = function(_, g) for _, t in pairs(JOIN) do for _, o in ipairs(t) do if o.d.oAttachedProp == g then return o end end end end, GetBoundaryObjectsForHabitat = function(_, n) return { tRoofs = { [n * 10] = true }, tRoofPillars = {} } end }
''' + cut('HD.postIn = function', 'HD.brokenFences') + cut('HD.joined = function', 'if type(hb.GetAllConnectedBoundaryObjects) == "function" then') + r'''
function walk(o, tSeen) local r, t = {}, {} local function add(x) local n = x.d.nEntityID if t[n] then return false end t[n] = true r[#r + 1] = n return true end local b = HD.joined(o, add, tSeen) return #r, b end
function count(o) local t, r = HD.joinedTo(o), {} for _, k in ipairs({ "tPanels", "tControlPosts", "tAttachableProps", "tRoofs" }) do local n = 0 for _ in pairs(t[k]) do n = n + 1 end r[#r + 1] = n end return table.concat(r, " ") end
''')
g = L.globals(); ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)), flush=True)
L.execute('A, B, C, D, E = post(0), post(1), post(2), post(3), post(4) AB = panel(A, B) BC = panel(B, C) BD = panel(B, D, true) DE = panel(D, E) FAR = panel(post(90), post(91))')
check('from a panel: every panel, post and gate joined to it, each once', g.walk(g.AB) == (10, True), g.walk(g.AB))
check('from a post at the end: the same', g.walk(g.E)[0] == 10); check('a fence that is not joined is left out', g.walk(g.FAR)[0] == 3)
check('select everything joined: a selection of the tool', g.count(g.BC) == '4 5 0 0', g.count(g.BC)); L.execute('BD.d.nLeftHabitatID = 7')
check('... from a gate, with the roof of its habitat', g.count(g.BD.d.oAttachedProp) == '4 5 0 1', g.count(g.BD.d.oAttachedProp))
check('... from a selection', L.eval('count({ tPanels = { [AB] = true, [FAR] = true }, tControlPosts = {} })') == '5 7 0 1'); check('every panel has its posts: the game can do it itself', L.eval('select(2, HD.joinedTo(AB))')); L.execute('KEEP = DE.d.oEndControlPost DE.d.oEndControlPost = nil'); check('... one that has lost a post: not', not L.eval('select(2, HD.joinedTo(AB))')); L.execute('DE.d.oEndControlPost = KEEP'); L.execute('CA = panel(C, A)'); check('a closed fence ends', g.walk(g.CA)[0] == 11)
L.execute('S = {} CALLS = 0'); g.walk(g.AB, g.S); a = g.CALLS; r = g.walk(g.DE, g.S); check('walked through already: not again', r[0] == 0 and g.CALLS == a, (r, a, g.CALLS))
L.execute('CA.bGone = true'); check('a panel that is gone is passed over', g.walk(g.AB)[0] == 10); L.execute('A.bGone = true'); check('... a post too', g.walk(g.BC)[0] >= 8)
L.execute('P = post(200) FIRST = P for i = 1, 3000 do local q = post(200 + i) panel(P, q) P = q end'); check('a very long fence ends', g.walk(g.FIRST)[0] == 6001, g.walk(g.FIRST)[0])
# a task of the session that the game leaves in the middle
S = LuaRuntime(unpack_returned_tuples=True)
S.execute(r'''
LOG, TASKS, PUMPS, STATUS = {}, {}, 0, {}
local real = coroutine.status
coroutine.status = function(co) return STATUS[co] or real(co) end
local L = function(s) LOG[#LOG + 1] = s end
MPZ, HD, tStats, bStop, bRemote = { nTicks = 100, tTasks = {}, Coop = {} }, {}, {}, false, true
api = { task = { Spawn = function(f) local co = coroutine.create(f) TASKS[#TASKS + 1] = co return co end, YieldFrame = coroutine.yield } }
''' + cut('HD.tAt, HD.nToolBeat = {}, nil', 'HD.hookTools = function()') + cut('HD.atTools = function(fn)', 'MPZ.Coop.AtTools = HD.atTools') + r'''
HD.pump = function() PUMPS = PUMPS + 1 AGAIN = HD.bAgainPump HD.bAgainPump = nil while true do BEATS = (BEATS or 0) + 1 coroutine.yield() end end
do local _, o = HD.atTools(HD.pump) HD.oPump = o end
function frames(n) for _ = 1, n do MPZ.nTicks = MPZ.nTicks + 1 HD.toolBeat() for _, t in ipairs(TASKS) do if real(t) ~= "dead" then local ok, e = coroutine.resume(t) if not ok then error(e) end end end end end
function leave() STATUS[HD.oPump.co] = "normal" end
''')
s = S.globals(); s.frames(50); a = s.BEATS; check('the session runs, once a frame', a == 50 and s.PUMPS == 1, a)
s.leave(); s.frames(20); check('left in the middle for a few frames: nothing yet', s.PUMPS == 1 and s.BEATS == a)
s.frames(30); check('... for longer: another one goes on', s.PUMPS == 2 and s.BEATS > a and s.AGAIN is True, (s.PUMPS, s.BEATS))
check('what this player does is sent again', s.bRemote is False); check('it is told once', len([x for x in s.LOG.values() if 'left a task' in x]) == 1)
a = s.BEATS; s.frames(100); check('one a frame, not two', s.BEATS - a == 100, s.BEATS - a); s.leave(); s.frames(60); check('a second time as well', s.PUMPS == 3)
print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
