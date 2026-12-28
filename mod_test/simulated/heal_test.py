"""Offline test of heal.lua: the paths, the ground and the lakes of a guest that differ from the host's are put right in the background, from what
the host has, and the player is only told when that fails. The real heal.lua on both sides, over a small imitation of paths, ground and lakes.
    python heal_test.py"""
import os, sys
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); SRC = open(os.path.join(HERE, 'dev', 'heal.lua'), encoding='utf8').read()
MOCK = r"""
NOW, SENT, TOLD, LOG, TASKS, FROM, PATHS, HILLS, LAKES, TOUCHED = 0, {}, {}, {}, {}, 1, {}, {}, {}, {}
local V = {} V.__index = V V.new = function(_, x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
V.GetX = function(v) return v.x end V.GetY = function(v) return v.y end V.GetZ = function(v) return v.z end
package.preload["Vector3"] = function() return V end
api = { time = { GetTotalTimeUnscaled = function() return NOW end }, undo = { IsBusy = function() return false end, IsPreviewingChangeList = function() return HAND end },
  task = { Spawn = function(f) local c = coroutine.create(f) TASKS[#TASKS + 1] = c return c end, YieldFrame = function() return coroutine.yield() end },
  world = { GetWorldAPIs = function() return { transform = { CalculateWorldPosition = function(_, e) return V:new(e.cx, e.y, e.cz) end } } end } }
-- a path: from x1 to x2 along one z, 4 m wide, cut into pieces of 4 m
function path(x1, x2, y, z, s) PATHS[#PATHS + 1] = 0 PATHS[#PATHS] = nil
  local x = x1 while x < x2 do local e = math.min(x + 4, x2) PATHS[#PATHS + 1] = { x1 = x, x2 = e, y = y, z = z, s = s, cx = (x + e) / 2, cz = z } x = e end end
local function pathAt(x, z) local b for _, p in ipairs(PATHS) do if x >= p.x1 and x < p.x2 and math.abs(z - p.z) <= 2 and (not b or p.y > b.y) then b = p end end return b end
function ground(x, z) local h = 0 for _, b in ipairs(HILLS) do local d = math.sqrt((x - b.x) ^ 2 + (z - b.z) ^ 2) if d <= b.r then if b.h then h = h + b.h * (HARD and 0 or 1) else h = h + (b.to - h) * (1 - (d / b.r) ^ 2) end end end return h end
function points(s) local t = {} for x, y, z in s:gmatch("([^,;]+),([^,;]+),([^,;]+)") do t[#t + 1] = { x = tonumber(x), y = tonumber(y), z = tonumber(z) } end return t end
local HD = { calm = function() end, from = function() return FROM end, nLakesOff = function() return 0 end, touched = function(s) TOUCHED[#TOUCHED + 1] = s end, lakesAsk = function() ASKED = (ASKED or 0) + 1 end,
  lakes = function() local r = {} for _, l in ipairs(LAKES) do r[#r + 1] = string.format("%.1f,0.0,%.1f,%.1f", l.x, l.z, l.l or 1) end table.sort(r) return table.concat(r, ";") end,
  volUnder = function(x, y, z) local p = pathAt(x, z) if p then return p, p.y end end, outPts = function() return "0,0,0" end,
  toPeer = function(k, s) SENT[#SENT + 1] = s end,
  volPrint = function(s) local r, no, names = {}, {}, {} for _, p in ipairs(points(s)) do for i = -3, 3 do for j = -3, 3 do local x, z = p.x + i * 0.9 + 0.07, p.z + j * 0.9 + 0.07 local q = pathAt(x, z)
      if q and not no[q.s] then names[#names + 1] = q.s no[q.s] = #names end r[#r + 1] = (q and string.format("%.2f!%d", q.y, no[q.s]) or ".") .. string.format("@%.2f", ground(x, z)) end end end
    return table.concat(r, " ") .. "#" .. table.concat(names, ",") end,
  encList = function(n, ...) local r = {} for i = 1, n do local v = (select(i, ...)) r[i] = v == nil and "z" or type(v) == "table" and "v" .. v.x .. "," .. v.y .. "," .. v.z or type(v) == "boolean" and (v and "b1" or "b0") or "n" .. v end return table.concat(r, "~") end }
MPZ = { log = function(s) LOG[#LOG + 1] = s end, sCoopPeer = PEER, tTasks = {}, Coop = { HD = HD, H = {}, N = { send = function(s) SENT[#SENT + 1] = s end }, ChunkAt = function(v) return pathAt(v.x, v.z) end },
  Link = { tPeers = { {}, {} }, Loading = function() return false end, Differs = function(k, s, b) TOLD[#TOLD + 1] = k .. " " .. s .. " " .. tostring(b) end } }
local H = MPZ.Coop.H
H.PATH = function(a) if NOPATH then return "REFUSED|PATH" end local p, q = points(a[2])[1], points(a[3])[1] path(p.x, q.x, p.y, p.z, a[4]) return "OK|PATH" end
H.DELCHUNK = function(a) for _, p in ipairs(points(a[2])) do for i = #PATHS, 1, -1 do local c = PATHS[i] if math.abs(c.cx - p.x) < 0.3 and math.abs(c.cz - p.z) < 0.3 then table.remove(PATHS, i) end end end return "OK|DELCHUNK|1" end
H.TERRAIN = function(a) assert(a[3] == "AddPlaneFlattenWithLakeSupportToChangeList" and a[9] == "fix") local t = {} for s in (a[4] .. "~"):gmatch("(.-)~") do t[#t + 1] = s end
  assert(#t == 7 and t[1] == "z" and a[5] == "h") if HARD then return "OK|TERRAIN" end local p, o = points(t[2]:sub(2))[1], points(t[6]:sub(2))[1] HILLS[#HILLS + 1] = { x = p.x, z = p.z, r = tonumber(t[3]:sub(2)), to = o.y } return "OK|TERRAIN" end
H.CKPT = function() return "OK|CKPT" end
H.LAKE = function(a) if a[2] == "del" then for _, p in ipairs(points(a[3])) do for i = #LAKES, 1, -1 do if math.abs(LAKES[i].x - p.x) < 1 then table.remove(LAKES, i) end end end
  elseif not NOLAKE and not (NEEDHOLE and ground(12.07, 5.07) > NEEDHOLE) then local p = points(a[3]:match("v([^~]+)"))[1] LAKES[#LAKES + 1] = { x = p.x + 2, z = p.z } end return "OK|LAKE" end
function recv(s, k) FROM = k or 1 local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end return H[a[1]](a) end
function frame() NOW = NOW + 0.5 for _, c in ipairs(TASKS) do if coroutine.status(c) ~= "dead" then local ok, e = coroutine.resume(c) if not ok then error(e) end end end end
function take() local s = SENT SENT = {} return s end
"""
ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)), flush=True)
class Pair:
    def __init__(self):
        self.g = []
        for peer in (None, 'host'):
            L = LuaRuntime(); L.globals().PEER = peer; L.execute(MOCK); L.execute(SRC); self.g.append(L)
        self.H, self.G = self.g; self.seen = []
    def both(self, s):
        for L in self.g: L.execute(s)
    def built(self, s): self.H.globals().MPZ.Heal.Note(s)
    def run(self, frames=400):
        for _ in range(frames):
            for L in self.g: L.globals().frame()
            for s in list(self.H.globals().take().values()):
                self.seen.append(s); r = self.G.globals().recv(s)
                if r and not r.startswith(('OK|', 'REFUSED|')): self.H.globals().recv(r, 1)
            for s in list(self.G.globals().take().values()): self.H.globals().recv(s, 1)
            if self.H.eval('MPZ.Coop.HD.lakesAsk and ASKED'):
                self.H.execute('ASKED = nil'); a, b = self.H.eval('MPZ.Coop.HD.lakes()'), self.G.eval('MPZ.Coop.HD.lakes()')
                if a != b: self.H.eval('function(s) MPZ.Heal.Lakes(1, { "REFUSED", "LPRINT", "x", s }) end')(b)
    def start(self, *pts): return self.H.eval('function(s) return MPZ.Heal.Start(1, points(s)) end')(';'.join('%s,0,%s' % p for p in pts))
    def zoo(self, i, pts): return self.g[i].eval('MPZ.Coop.HD.volPrint("%s")' % ';'.join('%s,0,%s' % p for p in pts))
    def told(self): return list(self.H.globals().TOLD.values())
AT = [(6, 0), (14, 0), (30, 0)]
PATH = lambda x1, x2, z, s: 'PATH|%s,0,%s|%s,0,%s|%s' % (x1, z, x2, z, s)
p = Pair(); p.both('path(0, 20, 0, 0, "stone")'); p.start(*AT); p.run()
check('alike already: one look, nothing sent, nobody told', len(p.seen) == 1 and not p.told() and not list(p.H.eval('MPZ.Heal.tJobs').keys()), p.seen)
p = Pair(); p.H.execute('path(0, 20, 0, 0, "stone")'); p.built(PATH(0, 20, 0, 'stone')); p.start(*AT); p.run()
check('a path that is missing is laid again', p.zoo(0, AT) == p.zoo(1, AT) and not p.told(), p.seen)
p = Pair(); p.both('path(0, 20, 0, 0, "stone")'); p.G.execute('path(24, 40, 0, 0, "wood")'); p.start(*AT); p.run()
check('a path the host has not is taken away, the other one stays', p.zoo(0, AT) == p.zoo(1, AT) and not p.told() and p.G.eval('#PATHS') == p.H.eval('#PATHS'), (p.G.eval('#PATHS'), p.told()))
p = Pair(); p.H.execute('path(0, 20, 0, 0, "wood")'); p.G.execute('path(0, 20, 0, 0, "stone")'); p.built(PATH(0, 20, 0, 'wood')); p.start(*AT); p.run()
check('a path of another kind is made again', p.zoo(0, [(6, 0)]) == p.zoo(1, [(6, 0)]) and not p.told(), (p.G.eval('#PATHS'), p.told()))
p = Pair(); p.H.execute('path(0, 20, 0, 0, "stone")'); p.built(PATH(24, 40, 0, 'wood')); p.built(PATH(0, 20, 0, 'stone')); p.built(PATH(0, 20, 60, 'far')); p.start(*AT); p.run()
check('what was demolished since, or is far, is not given', p.zoo(0, AT) == p.zoo(1, AT) and not any('wood' in s or 'far' in s for s in p.seen), p.seen)
p = Pair(); p.H.execute('HILLS[1] = { x = 6, z = 0, r = 2.5, h = 3 }'); p.start((6, 0)); p.run()
d = max(abs(p.H.eval('ground(%s, %s)' % (x, z)) - p.G.eval('ground(%s, %s)' % (x, z))) for x in (4, 5, 6, 7, 8) for z in (-1, 0, 1))
check('a hill of 3 m is raised: at most 1.5 m off anywhere', not p.told() and d <= 1.5, (d, p.told(), [x for x in p.H.globals().LOG.values()]))
k = sum(s.startswith('TERRAIN') for s in p.seen); check('... with a bounded number of strokes, each marked as put right', 0 < k <= 320 and all(s.endswith('|fix') for s in p.seen if s.startswith('TERRAIN')), k)
check('... twenty brushes at most in one edit, never left open', max(len(x) for x in ''.join('+' if s.endswith('|+|fix') else ' ' for s in p.seen if s.startswith('TERRAIN')).split(' ')) <= 19 and not [s for s in p.seen if s.startswith('TERRAIN')][-1].endswith('|+|fix'))
p = Pair(); p.G.execute('HILLS[1] = { x = 6, z = 0, r = 3, h = 4 }'); p.G.execute('HARDER = 1'); p.start((6, 0)); p.run()
check('a hill too many is levelled', not p.told(), p.told())
p = Pair(); p.H.execute('path(0, 20, 0, 0, "stone")'); p.built(PATH(0, 20, 0, 'stone')); p.G.execute('NOPATH = true'); p.start(*AT); p.run(600)
check('a path the game refuses: given up after a few tries, then told once', p.told() == ['1 the paths or the ground are not the same true'] and sum(s.startswith('PATH') for s in p.seen) <= 2, (p.told(), len(p.seen)))
k = len(p.seen); check('... and left alone for ten minutes', p.start(*AT) is True and (p.run(100) or len(p.seen) == k and len(p.told()) == 1))
p = Pair(); p.H.execute('path(0, 20, 0, 0, "stone")'); p.start(*AT); p.run()
check('a missing path nobody remembers: told', len(p.told()) == 1, p.told())
p = Pair(); p.H.execute('path(0, 20, 0, 0, "stone") HAND = true'); p.built(PATH(0, 20, 0, 'stone')); p.start(*AT); p.run(60); k = len(p.seen); p.H.execute('HAND = false'); p.run()
check('nothing is asked while the host has something in hand', k == 0 and p.zoo(0, AT) == p.zoo(1, AT), k)
p = Pair(); p.start(*AT); p.H.execute('MPZ.Link.tPeers = {}'); p.run(20); check('a player who left: dropped', not list(p.H.eval('MPZ.Heal.tJobs').keys()) and not p.told())
# lakes
ADD = 'LAKE|add|v%s,0,%s~n1|0'
p = Pair(); p.both('LAKES[1] = { x = 100, z = 0 }'); p.H.execute('LAKES[2] = { x = 12, z = 5 }'); p.G.execute('LAKES[2] = { x = 60, z = 60 }'); p.built(ADD % (10, 5)); p.built(ADD % (200, 5)); p.H.execute('ASKED = 1'); p.run()
check('lakes: the missing one is filled, the one too many emptied', p.H.eval('MPZ.Coop.HD.lakes()') == p.G.eval('MPZ.Coop.HD.lakes()') and not p.told(), (p.seen, p.told()))
p = Pair(); p.H.execute('LAKES[1] = { x = 12, z = 5 }'); p.built(ADD % (10, 5)); p.G.execute('NOLAKE = true'); p.H.execute('ASKED = 1'); p.run()
check('... that can\'t be filled: three tries, the ground looked at once in between, told once', len(p.told()) == 1 and sum(s.startswith('LAKE') for s in p.seen) == 3 and sum(s.startswith('HEAL|') for s in p.seen) == 1, (p.seen, p.told()))
p = Pair(); p.H.execute('LAKES[1] = { x = 12, z = 5 } HILLS[1] = { x = 12, z = 5, r = 3, h = -3 }'); p.built(ADD % (10, 5)); p.G.execute('NEEDHOLE = -2'); p.H.execute('ASKED = 1'); p.run()
check('... refused because the hole is not dug there: the ground first, then the lake, nobody is told', p.H.eval('MPZ.Coop.HD.lakes()') == p.G.eval('MPZ.Coop.HD.lakes()') and not p.told(), (p.seen[-3:], p.told()))
# the water of a tank, 27/12/2026: the game fills it by itself, no message was ever sent for it
p = Pair(); p.H.execute('''LAKES[1] = { x = 12, z = 5 } MPZ.Coop.HD.lakeAsMsg = function(s) local x, z = s:match("^([^,]+),[^,]+,([^,]+)") return "LAKE|add|v" .. x - 2 .. ",0," .. z .. "~sTank|0|fix" end'''); p.H.execute('ASKED = 1'); p.run()
check('... one no message told: made from what the host has', p.H.eval('MPZ.Coop.HD.lakes()') == p.G.eval('MPZ.Coop.HD.lakes()') and not p.told(), (p.seen, p.told()))
p = Pair(); p.H.execute('LAKES[1] = { x = 12, z = 5 }'); p.G.execute('LAKES[1] = { x = 12.1, z = 5 }'); p.H.execute('ASKED = 1'); p.run(); check('... the last figure of a place is no difference', not p.seen and not p.told(), p.seen)
# a guest that saw something
p = Pair(); p.G.eval('function() MPZ.Heal.Look("a path refused", "PATH|1.5,0,2|3,0,4") end')(); p.run(5); t = list(p.H.globals().TOUCHED.values())
check('a guest whose action was refused: the host looks there, nobody is told', 'UNDO|' in t and any('1.5,0,2' in s for s in t) and not p.told(), t)
for bad in ('HEAL|1|' + 'x' * 2000, 'HEALA|1|x|y|z', 'HEALA', 'HEALQ'):
    for L in p.g: L.globals().recv(bad, 2)
check('damaged messages: without effect', not p.told())
p.H.globals().MPZ.Heal.Uninstall(); check('session stopped: nothing left', p.H.eval('MPZ.Heal == nil and MPZ.Coop.H.HEAL == nil'))
print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
