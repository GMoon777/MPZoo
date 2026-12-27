"""Offline test of FENCEFIX (coop.lua): the host gives a guest the panels of a fence that are missing there, with their posts and gate, and has the
ones too many taken away with the posts nobody uses any more. The real code that writes and reads the message; what is asked of the game is noted
(applyBarrier itself is tried in the real game).    python fencefix_test.py"""
import os, sys
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); src = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
def cut(a, b): i = src.index(a); return src[i:src.index(b, i)]
L = LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
local mt = {} mt.__name = "vector3"
local type0, V = type, {} V.__index = V V.new = function(_, x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
V.GetX = function(v) return v.x end V.GetY = function(v) return v.y end V.GetZ = function(v) return v.z end
local Vector3, type = V, function(x) if getmetatable(x) == V then return "vector3" end return type0(x) end
local MPZ, HD, tPkg, nFrom, SENT = { Coop = {} }, {}, {}, 1, {}
function f9(x) return string.format("%.9g", x) end
''' + cut('local function enc(v)', '\nlocal function encList') + '\nlocal function v3(v) return f9(v:GetX()) .. "," .. f9(v:GetY()) .. "," .. f9(v:GetZ()) end\n' + cut('HD.fenceData = ', '\n-- ') + '\n' + cut('local function fenceAt(v, w)', '\n') + '\n' + cut('local function pv(s)', '\nend\n') + '\nend\n' + r'''
ZOO = {}
local function obj(d) return { d = d, GetAllData = function(o) return o.d end } end
local N = 0
function post(x, z) for _, o in ipairs(ZOO) do if o.d.vPos and not o.d.sPropName and o.d.vPos.x == x and o.d.vPos.z == z then return o end end N = N + 1 local o = obj({ nEntityID = 100 + N, vPos = V:new(x, 0, z) }) ZOO[#ZOO + 1] = o return o end
function panel(x1, z1, x2, z2, s, gate) local a, b = post(x1, z1), post(x2, z2) N = N + 1 local g if gate then g = obj({ nEntityID = 900 + N, sPropName = gate, vPos = V:new((x1 + x2) / 2, 0, (z1 + z2) / 2), vDir = V:new(1, 0, 0) }) ZOO[#ZOO + 1] = g end
  ZOO[#ZOO + 1] = obj({ nEntityID = 500 + N, sBoundaryType = s, vBasePosStart = a.d.vPos, vBasePosEnd = b.d.vPos, oStartControlPost = a, oEndControlPost = b, oAttachedProp = g, nLeftHabitatID = 3 }) end
local function allFences() local t = {} for _, o in ipairs(ZOO) do t[#t + 1] = { o = o, d = o.d } end return t end
local H = {}
HD.toPeer = function(k, s) SENT[#SENT + 1] = s end
local function applyBarrier(a) A = a return "OK|BARRIER|posts" end
''' + cut('HD.fenceGive = function(k, tGive, sGone)', '-- PNAME|part|G or P') + r'''
function give(sList, sGone) SENT = {} local t = {} for x in sList:gmatch("[^;]+") do t[#t + 1] = x end HD.fenceGive(1, t, sGone) return SENT[1] end
function take(s) A = nil local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end local ok, r = pcall(H.FENCEFIX, a) return ok and r or "ERROR|" .. tostring(r) end
function field(i) local r = {} for x in ((A and A[i] or "") .. "~"):gmatch("(.-)~") do if x ~= "" then r[#r + 1] = x end end return r end
''')
g = L.globals(); ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)), flush=True)
def fld(i): return [str(x) for x in g.field(i).values()]
SQUARE = 'panel(0, 0, 4, 0, "Wood") panel(4, 0, 4, 4, "Wood") panel(4, 4, 0, 4, "Wood") panel(0, 4, 0, 0, "Wood", "HabitatGate")'
L.execute(SQUARE); m = g.give('4,0,0>4,0,4;4,0,4>0,0,4', ''); check('the host writes two panels', m and m.count('\x1e') == 1 and m.startswith('FENCEFIX|t'), m)
L.execute('ZOO = {} panel(0, 0, 4, 0, "Wood") panel(4, 4, 0, 4, "Wood")'); r = g.take(m)
check('the one that is there is left alone, the other is built between the posts that are there', r.startswith('OK|FENCEFIX') and len(fld(3)) == 1 and not fld(2) and not fld(5), (r, fld(2), fld(3)))
L.execute('ZOO = {} panel(0, 0, 4, 0, "Wood")'); r = g.take(m); check('... a post that is missing comes too, once', len(fld(3)) == 2 and len(fld(2)) == 2, fld(2))
L.execute('ZOO = {} ' + SQUARE); m = g.give('0,0,4>0,0,0', ''); L.execute('ZOO = {} panel(0, 0, 4, 0, "Wood") panel(4, 0, 4, 4, "Wood") panel(4, 4, 0, 4, "Wood")'); r = g.take(m)
check('a panel with its gate', len(fld(3)) == 1 and len(fld(6)) == 1 and 'HabitatGate' in fld(6)[0], (r, fld(6)))
L.execute('ZOO = {} ' + SQUARE); r = g.take(m); check('all there already: nothing is done', r == 'OK|FENCEFIX|0' and g.A is None, r)
L.execute('ZOO = {} ' + SQUARE + ' panel(4, 4, 9, 4, "Wood")'); r = g.take('FENCEFIX||4,0,4>9,0,4'); check('a panel too many goes, with the post nobody else uses', fld(5) == ['sQ4,0,4>9,0,4'] and fld(4) == ['sP9,0,4'], (fld(5), fld(4)))
r = g.take('FENCEFIX||0,0,4>0,0,0'); check('... never one with a gate', r == 'OK|FENCEFIX|0', r)
L.execute('ZOO = {} panel(0, 0, 4, 0, "Glass")'); m = g.give('0,0,0>4,0,0', '4,0,0>0,0,0'); L.execute('ZOO = {} panel(0, 0, 4, 0, "Wood")'); r = g.take(m)
check('a panel of another kind is replaced on its posts', len(fld(3)) == 1 and 'Glass' in fld(3)[0] and len(fld(5)) == 1 and not fld(4) and not fld(2), (r, fld(3), fld(5), fld(4)))
for bad in ('FENCEFIX|x\x1dy\x1dz|', 'FENCEFIX|x|a>b', 'FENCEFIX'): r = g.take(bad); check('damaged message: ' + repr(bad[:20]), g.A is None, r)
print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
