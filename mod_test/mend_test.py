"""The parts that differ between two zoos, put right one by one (mend.lua): two simulated games, no real one.
  python mend_test.py"""
import os, random, sys, lupa.lua53 as lupa
HERE = os.path.dirname(os.path.abspath(__file__)); RES = []
def check(n, c, i=''): RES.append(bool(c)); print('%s %-92s %s' % ('PASS' if c else 'FAIL', n, '' if c else str(i)[:500]), flush=True)
MOCK = r'''
local nOff, sRole = ...
LOG, OUT, NOW, P, nNext, STOPPED = {}, {}, 100, {}, nOff, 0
local V = {} V.__index = V
function V:GetX() return self.x end function V:GetY() return self.y end function V:GetZ() return self.z end
local function vec(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
local function part(id) return P[id] or error("THE GAME STOPS: no part " .. tostring(id)) end
local PL = { GetPartResourceName = function(_, id) return P[id] and P[id].s end, GetPartPresentedResourceName = function(_, id) return part(id).s end, HasCommittedData = function(_, id) return not part(id).bPreview end }
W = { placement = PL, scenery_puppets = { PlacementIDToEntityID = function(_, id) return P[id] and id end }, facilities = { IsFacility = function(_, e) return part(e).s:find("^FAC") ~= nil end },
  scenery = { GetPartScaleData = function(_, id) return part(id).n and { nScale = part(id).n } or nil end },
  transform = { CalculateWorldPosition = function(_, e) local p = part(e) return vec(p.x, p.y, p.z) end,
    CalculateWorldTransform = function(_, e) local p = part(e) return { GetPos = function() return vec(p.x, p.y, p.z) end, GetOr = function() return { GetF = function() return vec(p.f or 0, 0, 1) end, GetU = function() return vec(0, 1, 0) end } end } end } }
api = { world = { GetWorldAPIs = function() return W end }, time = { GetTotalTimeUnscaled = function() return NOW end } }
MPZ = { log = function(s) LOG[#LOG + 1] = s end, Link = { sRole = sRole }, PartSet = { FromCopy = function(p, id) p.sCol = part(id).col end } }
IDS, SENT, BUSY, FROM = {}, {}, false, 1
local H = {}
local function put(id, b, n) local t = {} for i = 0, 9 do t[i] = tonumber(b[n + i]) end local p = P[id] p.x, p.y, p.z, p.f, p.n, p.col = t[0], t[1], t[2], t[3], t[9], b[n + 10] and b[n + 10]:match("^c(.*)") or p.col end
function ADD(s, x, y, z, id) nNext = nNext + 1 id = id or nNext P[id] = { s = s, x = x, y = y, z = z } return id end
H.PARTS = function(a)
  if REFUSE then return "REFUSED|PARTS|" end
  local r = {}
  for sItem in (a[2] .. "\30"):gmatch("(.-)\30") do
    local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    if b[1] == "PLACE" then local id = ADD(b[3]) put(id, b, 4) P[id].grp = b[#b]:match("^T%d*G(.*)") IDS[id] = tonumber(b[2]) r[#r + 1] = b[2] .. ":" .. id
    elseif P[tonumber(b[2])] then put(tonumber(b[2]), b, 3) end
  end
  return "OK|PARTS|" .. table.concat(r, ",")
end
H.DELETE = function(a)
  for sId, sName in a[2]:gmatch("(%d+)~([^,]*)") do local id = tonumber(sId) if part(id).s ~= sName then return "REFUSED|DELETE" end end
  for sId in a[2]:gmatch("(%d+)~") do P[tonumber(sId)] = nil end
  return "OK|DELETE"
end
H.IDMAP = function(a) for m, t in a[2]:gmatch("(%d+):(%d+)") do IDS[tonumber(m)] = tonumber(t) end return "OK|IDMAP" end
local function send(_, s) OUT[#OUT + 1] = s return #s end
MPZ.Coop = { H = H, tInject = {}, N = { send = function(s) return send(1, s) end, send_to = send }, IdsOf = function() return IDS end, From = function() return FROM end, Exists = function(id) return P[id] ~= nil end,
  TheirId = function(_, id) return IDS[id] or nil end }
MPZ.Coop.Mend = { sent = function(id) return SENT[id] end, hands = function() end, busy = function() return BUSY end, delete = H.DELETE, name = function(s) return not s:find("^BAD") end,
  text = function(p) return p.sCol and "|c" .. p.sCol .. "|" or "" end, group = function(_, id) return part(id).grp and "|TG" .. part(id).grp or "" end,
  tell = function(k, s) send(k, (s:gsub("\3(%d+)\4", function(i) return tostring(IDS[tonumber(i)] or 0) end))) end }
function RECV(s, k)
  if s:sub(1, 2) == "OK" then for x, y in s:gmatch("(%d+):(%d+)") do IDS[tonumber(x)] = tonumber(y) end return s end
  local a = {} for x in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = x end
  FROM = k
  local h = MPZ.Coop.H[a[1]] if not h then return "ERROR|unknown|" .. a[1] end
  local co = coroutine.create(h)
  while true do
    local ok, r = coroutine.resume(co, a)
    if not ok then LOG[#LOG + 1] = "ERROR " .. tostring(r) return "ERROR|" .. a[1] .. "|" .. tostring(r) end
    if coroutine.status(co) == "dead" then return r end
    if DURING then DURING() end
  end
end
function INJ() local x = table.remove(MPZ.Coop.tInject, 1) return x and x.s end
function TAKE() local t = OUT OUT = {} return table.concat(t, "\0") end
function ZOO() local r = {} for id, p in pairs(P) do r[#r + 1] = string.format("%s %.2f %.2f %.2f %s %s", p.s, p.x, p.y, p.z, tostring(p.col), tostring(p.grp)) end table.sort(r) return table.concat(r, "\n") end
function NUM() local r = {} for id in pairs(P) do r[#r + 1] = id .. ":" .. tostring(IDS[id] or 0) end return table.concat(r, " ") end
'''
SRC = open(os.path.join(HERE, 'dev', 'mend.lua'), encoding='utf8').read()
class Pair:
    def __init__(s):
        s.h, s.g = [lupa.LuaRuntime(unpack_returned_tuples=True, encoding='latin-1') for _ in 'hg']; s.log = []
        for L, off, role in ((s.h, 0, 'host'), (s.g, 5000, 'guest')): L.globals()['load'](MOCK)(off, role); L.execute(SRC)
    def both(s, name, x, y, z, **k):
        a, b = s.h.globals().ADD(name, x, y, z), s.g.globals().ADD(name, x + k.get('dx', 0), y + k.get('dy', 0), z)
        if k.get('num', True): s.h.execute('IDS[%d] = %d' % (a, b)); s.g.execute('IDS[%d] = %d' % (b, a))
        return a, b
    def pump(s, rounds=12):
        for _ in range(rounds):
            moved = False
            x = s.g.globals().INJ()
            if x: s.log.append('self ' + x); s.g.globals().RECV(x, 0); moved = True
            for me, other in ((s.g, s.h), (s.h, s.g)):
                for m in [q for q in me.globals().TAKE().split('\0') if q]:
                    s.log.append(('g>h ' if me is s.g else 'h>g ') + m); r = other.globals().RECV(m, 1); moved = True
                    if m[:2] != 'OK' and r[:2] == 'OK' and 'PARTS' in r: me.globals().RECV(r, 1)
                    elif r[:2] != 'OK': s.log.append('   -> ' + r)
            if not moved: break
    def mend(s): s.g.execute('NOW = NOW + 30 MPZ.Mend.Ask()'); s.h.execute('NOW = NOW + 30'); s.pump()
    def same(s): return s.h.globals().ZOO() == s.g.globals().ZOO()
    def numbers(s):
        a = dict(x.split(':') for x in s.h.globals().NUM().split()); b = dict(x.split(':') for x in s.g.globals().NUM().split())
        return all(b.get(v) == k for k, v in a.items()) and len(a) == len(b)
    def errs(s): return [l for L in (s.h, s.g) for l in L.eval('table.concat(LOG, "\\0")').split('\0') if 'ERROR' in l]
def zoo(p, n=400, seed=3):
    random.seed(seed); return [p.both(random.choice(['bench', 'lamp', 'rock', 'wall']), round(random.uniform(-300, 300), 3), 2, round(random.uniform(-300, 300), 3)) for _ in range(n)]

p = Pair(); z = zoo(p); p.mend(); check('deux zoos pareils : rien ne change', p.same() and not [x for x in p.log if 'MENDW' in x or 'PARTS' in x], p.log[:4]); size = sum(len(x) for x in p.log)
check('... et peu a dire', size < 6000, size)
p.h.execute('P[%d].col = "red" P[%d].grp = "7" P[%d].n = 1.5' % ((z[5][0],) * 3)); p.g.execute('P[%d] = nil' % z[5][1]); p.mend(); check('un objet qui manque chez l\'invite : fait, avec ses couleurs et son groupe', p.same() and p.numbers(), p.log[-4:]); check('... un seul est envoye', sum(x.count('PLACE\x1d') for x in p.log) == 1)
p.g.globals().ADD('bench', 10, 2, 10); p.mend(); check('un objet de trop chez l\'invite : retire', p.same() and p.numbers())
p.h.execute('P[%d].x = 288.5' % z[9][0]); p.mend(); check('un objet deplace chez l\'hote : deplace, pas refait', p.same() and p.numbers() and p.g.eval('P[%d].x' % z[9][1]) == 288.5, p.log[-4:])
p.g.execute('MPZ.Mend.nGone = 0'); a = p.g.globals().ADD('lamp', 20, 2, 20); p.g.execute('SENT[%d] = true' % a); p.mend(); check('un objet pose a l\'instant et pas encore recu par l\'hote : garde', p.g.eval('P[%d] ~= nil' % a) and p.g.eval('MPZ.Mend.nGone') == 0)
p.g.execute('P[%d], SENT = nil, {}' % a); a = p.g.globals().ADD('lamp', 20, 2, 20); p.g.execute('P[%d].bPreview = true' % a); p.mend(); check('un objet en main, pas pose : jamais touche', p.g.eval('P[%d] ~= nil' % a)); p.g.execute('P[%d] = nil' % a)
p.g.execute('BUSY = true'); n = len(p.log); p.mend(); check('quelque chose n\'est pas encore dit : la comparaison attend', not [x for x in p.log[n:] if 'MENDQ' in x], p.log[n:]); p.g.execute('BUSY = false NOW = NOW + 10 MPZ.Mend.Again()'); p.pump(); check('... et se fait ensuite', [x for x in p.log[n:] if 'MENDQ' in x])
# placed by the guest between its question and the answer
p.g.execute('P[%d] = nil' % z[20][1]); p.g.execute('NOW = NOW + 30 MPZ.Mend.Ask()'); p.g.globals().RECV(p.g.globals().INJ(), 0); a = p.g.globals().ADD('bench', p.g.eval('P[%d].x' % z[21][1]) + 1, 2, p.g.eval('P[%d].z' % z[21][1])); p.pump(); check('un objet pose pendant la reponse : garde', p.g.eval('P[%d] ~= nil' % a)); p.g.execute('P[%d] = nil' % a); check('... et ce qui manquait est fait', p.same() and p.numbers())
q = Pair(); z = zoo(q); q.h.execute('for k in pairs(IDS) do if k %% 9 == 0 then IDS[k] = nil end end' % ()); q.g.execute('for k in pairs(IDS) do if k % 7 == 0 then IDS[k] = false end end'); q.both('hut', 5, 0, 5); q.g.execute('P[%d] = nil' % z[0][1]); q.mend()
bad = q.g.eval('(function() local n = 0 for id, p in pairs(P) do if not IDS[id] then n = n + 1 end end return n end)()'); print('   sans numero ensuite chez l\'invite :', bad)
check('les numeros des cases comparees sont retrouves', bad < 57 and q.same(), bad)
# the guest moved a part without a number, and took one away
r = Pair(); z = zoo(r); a, b = z[3]; r.g.execute('IDS[%d] = false P[%d].x = P[%d].x + 9 MPZ.Mend.Want(%d, P[%d].s)' % ((b,) * 5)); r.h.execute('IDS[%d] = nil' % a); r.pump(); r.mend()
check('l\'invite deplace un objet sans numero : l\'hote le deplace aussi, un seul', r.same() and r.numbers() and r.h.eval('P[%d] ~= nil' % a), r.log[-6:])
b2 = r.g.globals().ADD('rock', 50, 2, 50); r.g.execute('IDS[%d] = false NOW = NOW + 30 MPZ.Mend.Want(%d, "rock")' % (b2, b2)); r.pump(); check('... ou le fait, s\'il ne l\'a pas', r.same() and r.numbers(), r.log[-6:])
a, b = z[8]; r.g.execute('local p = P[%d] P[%d] = nil IDS[%d] = nil NOW = NOW + 30 MPZ.Mend.Want(%d, p.s, { s = p.s, x = p.x, y = p.y, z = p.z })' % ((b,) * 4)); r.pump(); check('... et l\'enleve quand l\'invite l\'a enleve', r.same() and r.h.eval('P[%d] == nil' % a), r.log[-6:])
# what cannot be described
s = Pair(); z = zoo(s, 60); s.h.globals().ADD('FAC_Shop', 0, 0, 0); s.mend(); check('une boutique qui manque : dit impossible, le zoo sera demande', s.g.eval('MPZ.Mend.Failed()') and not s.same(), s.log[-3:]); s.g.execute('MPZ.Mend.Same()'); check('... oublie des que les zoos sont pareils', not s.g.eval('MPZ.Mend.Failed()'))
s = Pair(); z = zoo(s, 60); s.g.execute('REFUSE = true P[%d] = nil' % z[0][1])
for _ in range(3): s.mend()
check('ce que le jeu refuse trois fois : le zoo sera demande', s.g.eval('MPZ.Mend.Failed()'))
s = Pair(); zoo(s, 20)
for i in range(400): s.h.globals().ADD('bench', i % 40, 2, i // 40)
s.mend(); check('plus de 300 objets : le zoo entier va plus vite', s.g.eval('MPZ.Mend.Failed()'), s.g.eval('MPZ.Mend.State()'))
s = Pair(); zoo(s, 20); r1 = s.g.globals().RECV('MEND|', 1); r2 = s.g.globals().RECV('MENDL|0,0|a|1,1,0,0,0', 1); r3 = s.h.globals().RECV('MENDL|0,0|a|1,1,0,0,0', 1); r4 = s.g.globals().RECV('MENDQ|', 1); r5 = s.h.globals().RECV('MENDX|x', 1); check('ordres venus du mauvais cote, ou sans question : refuses', all(x.startswith('REFUSED') for x in (r1, r2, r3, r4, r5)), (r1, r2, r3, r4, r5))
for t in ('MENDQ|x;1,2;99999999999999999999,1,1,1', 'MENDW|0,99,abc|7', 'MENDW||', 'MENDQ|'): s.h.globals().RECV(t, 1)
check('messages abimes : le jeu tient', not s.errs(), s.errs())
# many small accidents in a row, slightly other heights
w = Pair(); z = [w.both(random.choice(['bench', 'lamp']), round(random.uniform(-90, 90), 3), 2, round(random.uniform(-90, 90), 3), dy=random.choice([0, 0.4]), dx=random.choice([0, 0.04])) for _ in range(300)]; ok = True
for i in range(25):
    a, b = random.choice(z); k = random.randrange(3)
    if k == 0: w.g.execute('P[%d] = nil' % b)
    elif k == 1: w.g.globals().ADD('lamp', random.uniform(-90, 90), 2, random.uniform(-90, 90))
    else: w.h.execute('if P[%d] then P[%d].x = P[%d].x + 3 end' % (a, a, a))
    w.mend(); ok = ok and w.h.eval('(function() local n = 0 for _ in pairs(P) do n = n + 1 end return n end)()') == w.g.eval('(function() local n = 0 for _ in pairs(P) do n = n + 1 end return n end)()'); w.g.execute('MPZ.Mend.Same()')
check('25 accidents de suite, hauteurs un peu differentes : toujours autant d\'objets', ok and not w.errs(), w.errs()); print('  ', w.g.eval('MPZ.Mend.State()'))
check('... chacun avec le numero de l\'autre', w.numbers())
# which changes are seen whole when the parts are compared
C = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read(); K = lupa.LuaRuntime(unpack_returned_tuples=True); K.execute('HD = { US = { tKind = {} }, tPartMsg = { PLACE = true, PARTS = true, MOVE = true, DELETE = true } } ed = { TerrainActionType_None = 0 } ' + C[C.index('HD.partsOnly = function(s)'):C.index("-- the answer to a PLACE or PARTS came")])
po = K.eval('HD.partsOnly'); X = '|'.join(['1'] * 10); Y = X.replace('|', '\x1d')
check('un objet pose, deplace, enleve : tout se voit en comparant', all(po(x) for x in ('PLACE|5|bench|' + X, 'PLACE|5|bench|' + X + '|T0', 'MOVE|\x015\x02|' + X, 'MOVE|\x015\x02|' + X + '|T0G7:1', 'DELETE|\x015\x02~a', 'PARTS|PLACE\x1d5\x1da\x1d' + Y + '\x1d\x1dt1:\x1eMOVE\x1d\x035\x04\x1d' + Y)))
check('sol aplani, couleur seule, chemin, manege, plan : non', not any(po(x) for x in ('PLACE|5|bench|' + X + '|T2', 'MOVE|\x015\x02|' + X + '||t1:', 'PATH|1', 'PARTS|RIDE\x1dx\x1dy\x1d0', 'BLUEPRINT|x', 'TERRAIN|1', 'PARTS|PLACE\x1d5\x1da\x1d' + Y + '\x1dT2G4N')))
K.execute('HD.kind("a:1", "DELETE|5~x") HD.kind("a:2", "DELETE|5~x") HD.kind("a:2", "TERRAIN|1") HD.kind("a:2", "DELETE|5~x")'); f = K.eval('HD.kindsOf'); check('annulation refusee : zoo entier des qu\'un des changements n\'est pas d\'objets seuls', f('a:1~1') and not f('a:1~1,a:2~1') and not f('a:3~1') and not f(None) and not f('?~1'))
print('%d / %d reussis' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
