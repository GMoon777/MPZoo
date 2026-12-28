"""Ctrl+Z takes back what this player did, never what another one did (ownundo.lua, with the names of undosync.lua): two or three simulated games.
  python ownundo_test.py"""
import os, random, sys, lupa.lua53 as lupa
HERE = os.path.dirname(os.path.abspath(__file__)); RES = []
def check(n, c, i=''): RES.append(bool(c)); print('%s %-92s %s' % ('PASS' if c else 'FAIL', n, '' if c else str(i)[:600]), flush=True)
MOCK = r'''
local sMe, nOff = ...
NOW, P, UID, ID, nNext, STEPS, UNDONE, OUT, LOG, SAID = 100, {}, {}, {}, nOff, {}, {}, {}, {}, 0 GONEBY = {}
MPZ = { nTicks = 0, log = function(s) LOG[#LOG + 1] = s end, Lobby = { Announce = function(_, _, b) SAID = SAID + 1 assert(b == true) end } }
local OPEN, KEYS = nil, nil
api = { time = { GetTotalTimeUnscaled = function() return NOW end }, world = { GetWorldAPIs = function() return { placement = { GetPartResourceName = function(_, id) return P[id] and P[id].s end } } end } }
local function txt(p) return p.x .. "\29" .. p.c end
-- the engine: a step is a list of { id, before, after }
local function change(t) OPEN = OPEN or {} for _, c in ipairs(t) do P[c[1]] = c[3] OPEN[#OPEN + 1] = c end end
local function new(s, sUid) nNext = nNext + 1 UID[nNext] = sUid or sMe .. nNext ID[UID[nNext]] = nNext return nNext end
local function strokeEnd() if OPEN then US:Mark() STEPS[#STEPS + 1] = OPEN OPEN = nil UNDONE = {} end end
local function commit(t, tKeys) change(t) US:Made(tKeys) US:Mark() STEPS[#STEPS + 1] = OPEN if #STEPS > 49 then table.remove(STEPS, 1) end OPEN = nil UNDONE = {} end
local function engine(w)
  if OPEN then for i = #OPEN, 1, -1 do P[OPEN[i][1]] = OPEN[i][2] end OPEN = nil return true end   -- (what is in no step yet: taken away for good)
  local a, b = STEPS, UNDONE if w == "REDO" then a, b = b, a end
  local st = table.remove(a) if not st then return false end
  b[#b + 1] = st
  if w == "UNDO" then for i = #st, 1, -1 do P[st[i][1]] = st[i][2] end else for _, c in ipairs(st) do P[c[1]] = c[3] end end
  return true
end
local function took(w) local t, tAll, sDone = US:Took(w) if t and not OLD then MPZ.OwnUndo.Took(sDone, tAll) end return t end
local H = {}
H.PARTS = function(a)
  if REFUSE then return "REFUSED|PARTS|" end
  local t, r = {}, {}
  for sItem in (a[2] .. "\30"):gmatch("(.-)\30") do
    local b = {} for x in (sItem .. "\29"):gmatch("(.-)\29") do b[#b + 1] = x end
    if b[1] == "PLACE" then local id = new(b[3], a.sUid and a.sUid(b[2])) t[#t + 1] = { id, nil, { s = b[3], x = b[4], c = b[5] } } r[#r + 1] = b[2] .. ":" .. id
    else local id = tonumber(b[2]) if P[id] then t[#t + 1] = { id, P[id], { s = P[id].s, x = b[3], c = b[4] } } end end
  end
  if #t == 0 then return "REFUSED|PARTS|nothing" end
  commit(t, KEYS) return "OK|PARTS|" .. table.concat(r, ",")
end
H.DELETE = function(a)
  local t = {}   -- (one that is gone already, taken away here by another change: coop.lua joins the two names)
  for s in a[2]:gmatch("(%d+)~") do local id = tonumber(s) if P[id] then t[#t + 1] = { id, P[id], nil } elseif GONEBY[id] then US:Join(a.sKey, GONEBY[id]) end end
  if #t > 0 then commit(t, KEYS) for _, c in ipairs(t) do GONEBY[c[1]] = a.sKey end end
  return "OK|DELETE"
end
local function kind(k, s) if US.tKind[k] ~= false then US.tKind[k] = s:sub(1, 7) ~= "TERRAIN" and {} US.tLoose[k] = s:sub(1, 7) ~= "TERRAIN" end end
local function out(s, k)   -- numbers become names every game knows
  kind(k, s)
  s = s:gsub("[\1\3](%d+)[\2\4]", function(i) return "<" .. UID[tonumber(i)] .. ">" end):gsub("PLACE\29(%d+)", function(i) return "PLACE\29<" .. UID[tonumber(i)] .. ">" end)
  OUT[#OUT + 1] = s .. "\31" .. k
end
MPZ.Coop = { H = H, tInject = {}, From = function() return FROM end, Own = { US = function() return US end, keys = function(k) KEYS = { k } end, clear = function(n, f) CLEAR = f end, hands = function() strokeEnd() end, undo = function() return UNDOOUT() end, pid = function(i) return "\1" .. i .. "\2" end, out = out } }
MPZ.Mend = { Describe = function(id, bMove) local p = P[id] if not p or p.s == "shop" and not bMove then return nil, "no" end return (bMove and "MOVE\29\3" .. id .. "\4" or "PLACE\29" .. id .. "\29" .. p.s) .. "\29" .. txt(p), nil, { tSets = { { sKey = "colour" } } } end }
-- this player
function ACT(what, t, x, c, key)
  local k, tNow, tDel, tC, r = US:Key(), {}, {}, {}, {}
  if what == "place" then local id = new(t) tC[1] = { id, nil, { s = t, x = x, c = c } } tNow[1] = { sKind = "PLACE", id = id, s = t } r[1] = "PLACE\29" .. id .. "\29" .. t .. "\29" .. x .. "\29" .. c out("PARTS|" .. r[1], k)
  elseif what == "terrain" then tC[1] = { 0, P[0], { s = "ground", x = x, c = k } } out("TERRAIN|" .. x .. "|" .. k, k)
  else
    for id in pairs(t) do
      MPZ.OwnUndo.Before(id, what == "delete")
      if what == "delete" then GONEBY[id] = k tC[#tC + 1] = { id, P[id], nil } tDel[#tDel + 1] = { id = id, s = P[id].s } r[#r + 1] = "\1" .. id .. "\2~" .. P[id].s
      else local n = { s = P[id].s, x = x + #tC, c = c or P[id].c } tC[#tC + 1] = { id, P[id], n } tNow[#tNow + 1] = { sKind = "MOVE", id = id, s = P[id].s, tSets = key and { { sKey = key } } or nil } r[#r + 1] = "MOVE\29\3" .. id .. "\4\29" .. n.x .. "\29" .. n.c end
    end
    out((what == "delete" and "DELETE|" or "PARTS|") .. table.concat(r, what == "delete" and "," or "\30"), k)
  end
  if DROP then local t = {} for _, l in ipairs({ tNow, tDel }) do for _, p in ipairs(l) do t[#t + 1] = p.id end end MPZ.OwnUndo.Drop(k, t) else for _, p in ipairs(tNow) do p.s = p.s:gsub("^fac_", "FAC_") end MPZ.OwnUndo.Record(k, tNow, tDel) end
  commit(tC, { k }) return k
end
local function step(w) if not engine(w) then return nil end return took(w) or {} end
function UNDOOUT() local t = step("UNDO") if not t then return false end local x = US:Text(t) if x then OUT[#OUT + 1] = "UNDO|" .. x end return true end
-- what was asked of the game comes to its turn
local function turn(r)
  FROM = 0 KEYS = {} local a = table.remove(MPZ.Coop.tInject, 1).s if BEFORE then BEFORE() end if LATE then MPZ.nTicks = MPZ.nTicks + 700 end local x = MPZ.Coop.H[a:match("^%u+")]({ a:match("^%u+"), a:match("|(.*)") }) assert(r.fnDone()) return x
end
function CLEARED() local f, r = CLEAR, PEND CLEAR, PEND = nil, nil if not f then return "" end f() return turn(r) end
function PRESS(w)
  MPZ.nTicks = MPZ.nTicks + 1
  if not OLD then
    local r if w == "UNDO" then r = MPZ.OwnUndo.Ask() else r = MPZ.OwnUndo.Redo() end
    if r == "undo" then w = "UNDO"
    elseif r == nil then return "nothing"
    elseif r ~= "game" then assert(not r.fnDone()) if CLEAR then PEND = r return "CLEAR" end return turn(r) end
  end
  local t = step(w) if not t then return "none" end
  local x = US:Text(t) if x then OUT[#OUT + 1] = "UNDO|" .. x end
  return "game"
end
-- a message of another
function RECV(s)
  local k = s:match("\31([^\31]*)$") if k then s = s:sub(1, -2 - #k) US:Heard(k) kind(k, s) KEYS = { k } end
  local h, r = s:match("^(%u+)|(.*)$")
  if h == "UNDO" then
    local ok, tBack = US:Told(r) if not ok then REFUSED = (REFUSED or 0) + 1 return end
    for _ = 1, 200 do local w = US:Next() if not w then break end for _, x in ipairs(step(w) or {}) do tBack[#tBack + 1] = x end end
    local x = US:Text(tBack) if x and #tBack > 0 then OUT[#OUT + 1] = "UNDO|" .. x end return
  elseif h == "STROKE" then change({ { 0, P[0], { s = "ground", x = r, c = k } } }) US:Made({ k }) return
  elseif h == "TERRAIN" then commit({ { 0, P[0], { s = "ground", x = r:match("^[^|]*"), c = k } } }, { k }) return end
  local tMoved = {}
  for u in r:gmatch("MOVE\29<(.-)>") do if ID[u] then tMoved[#tMoved + 1] = ID[u] end end
  MPZ.OwnUndo.Theirs(k, tMoved)
  local tU, n = {}, 9000000
  r = r:gsub("PLACE\29<(.-)>", function(u) n = n + 1 tU[tostring(n)] = u return "PLACE\29" .. n end):gsub("<(.-)>", function(u) return tostring(ID[u] or 0) end)
  H[h]({ h, r, sKey = k, sUid = function(x) return tU[x] end })
end
function TAKE() local t = OUT OUT = {} return table.concat(t, "\0") end
function ZOO(b) local r = {} for id, p in pairs(P) do r[#r + 1] = (b and UID[id] or "") .. p.s .. " " .. p.x .. " " .. p.c end table.sort(r) return table.concat(r, "\n") end
'''
SRC = {f: open(os.path.join(HERE, 'dev', f), encoding='utf8').read() for f in ('undosync.lua', 'ownundo.lua')}
class Game:
    def __init__(s, i):
        s.L = lupa.LuaRuntime(unpack_returned_tuples=True, encoding='latin-1'); s.L.globals()['load'](MOCK)('abcdef'[i], (i + 1) * 1000)
        s.L.execute(SRC['undosync.lua'].replace('return M', '')); s.L.execute('US = MPZ.UndoSync.New("%x")' % (i + 10)); s.L.execute(SRC['ownundo.lua']); s.g = s.L.globals()
    def ids(s, *a): return s.L.table_from({x: True for x in a})
    def zoo(s): return s.g.ZOO()
class Net:
    def __init__(s, n=2, old=False):
        s.g = [Game(i) for i in range(n)]; s.q = {}
        if old: [x.L.execute('OLD = true') for x in s.g]
    def flow(s, r=None):
        """to the end; r: a random part only"""
        for _ in range(400):
            for i, x in enumerate(s.g):
                for m in [m for m in x.g.TAKE().split('\0') if m]:
                    for j in range(len(s.g)):
                        if j != i and (len(s.g) < 3 or 1): s.q.setdefault((i, j), []).append(m)
            k = [k for k, v in s.q.items() if v]
            if not k or r and r.random() < 0.4: return
            a = r.choice(k) if r else k[0]; s.g[a[1]].g.RECV(s.q[a].pop(0))
    def push(s, i, w):
        """a press; when the game waits for the others' answers (HD.clear), what was on its way arrives first"""
        r = s.g[i].g.PRESS(w)
        if r != 'CLEAR': return r
        for a, b in [(i, j) for j in range(len(s.g)) if j != i] + [(j, i) for j in range(len(s.g)) if j != i]:
            s.take()
            for m in s.q.pop((a, b), []): s.g[b].g.RECV(m)
        return s.g[i].g.CLEARED()
    def take(s):
        for i, x in enumerate(s.g):
            for m in [m for m in x.g.TAKE().split('\0') if m]:
                for j in range(len(s.g)):
                    if j != i: s.q.setdefault((i, j), []).append(m)
    def act(s, i, what, t=None, x='0', c='red', key=None):
        k = s.g[i].g.ACT(what, t, x, c, key); s.flow(); return k
    def press(s, i, w='UNDO', wait=20): s.g[i].L.execute('NOW = NOW + %s' % wait); r = s.push(i, w); s.flow(); return r
    def same(s): return len({x.zoo() for x in s.g}) == 1
    def last(s, i): return s.g[i].L.eval('nNext')
    def of(s, i, j, n): return s.g[j].L.eval('ID["%s"]' % s.g[i].L.eval('UID[%d]' % n))
BASE = 'bench 1 red'
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(1, 'place', 'lamp', '2'); r = n.press(0)
check('un autre joueur a construit depuis : Ctrl+Z retire le mien, pas le sien', n.same() and n.g[0].zoo() == 'lamp 2 red', (r, n.g[0].zoo()))
r = n.press(0, 'REDO'); check('... Ctrl+Y le remet', n.same() and n.g[0].zoo() == 'bench 1 red\nlamp 2 red', (r, n.g[0].zoo())); r = n.press(0, 'REDO'); check('... Ctrl+Y encore : rien', n.same() and 'bench' in n.g[0].zoo(), (r, n.g[0].zoo()))
r = n.press(0); check('... et Ctrl+Z le retire encore', n.same() and n.g[1].zoo() == 'lamp 2 red', (r, n.g[1].zoo())); r = n.press(1); check('l\'autre annule le sien ensuite', n.same() and n.g[1].zoo() == '', (r, n.g[1].zoo()))
o = Net(old=True); o.act(0, 'place', 'bench', '1'); o.act(1, 'place', 'lamp', '2'); o.press(0); check('(avant : c\'est le sien qui partait)', o.g[0].zoo() == 'bench 1 red')
n = Net(3); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(0, 'move', n.g[0].ids(a), 5, 'blue'); n.act(0, 'delete', n.g[0].ids(a)); [n.act(i, 'place', 'lamp', str(i)) for i in (1, 2, 1)]; L = 'lamp 1 red\nlamp 1 red\nlamp 2 red'; S = []
for w in ('UNDO',) * 4 + ('REDO',) * 4: r = n.press(0, w); S.append((n.same(), n.g[0].zoo().replace(L, '').strip(), r))
check('trois joueurs : pose, deplace, demolit, annule tout un par un, puis refait tout', [x[1] for x in S] == ['bench 5 blue', BASE, '', '', BASE, 'bench 5 blue', '', ''] and all(x[0] for x in S), S)
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(1, 'move', n.g[1].ids(n.of(0, 1, a)), 8); r = [n.press(0)]; z = n.g[0].zoo(); check('l\'autre a deplace mon objet : rien n\'est fait, le joueur est prevenu', r == ['nothing'] and z == 'bench 8 red' and n.g[0].L.eval('SAID') == 1, (r, z))
r = n.press(0, wait=0.1), n.press(0, wait=0.1), n.press(0, wait=0.1); check('... la touche tenue ne force rien', set(r) == {'nothing'} and n.g[0].zoo() == z, r); r = n.press(0, wait=2); check('... appuyer encore fait comme avant, pour tous', r == 'game' and n.same() and n.g[0].zoo() == BASE, (r, n.g[0].zoo()))
n = Net(); n.act(0, 'terrain', None, '3'); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('mon terrain sous la construction d\'un autre : prevenu, rien n\'est defait', r == 'nothing' and 'lamp' in n.g[0].zoo() and 'ground' in n.g[0].zoo(), (r, n.g[0].zoo()))
n = Net(); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('rien a moi : prevenu, l\'autre ne perd rien', r == 'nothing' and n.g[1].zoo() == 'lamp 2 red', r)
n = Net(); n.act(1, 'place', 'lamp', '2'); n.act(0, 'terrain', None, '3'); r = n.press(0); check('mon action est la derniere : le jeu annule comme toujours', r == 'game' and n.same() and n.g[0].zoo() == 'lamp 2 red', r)
n = Net(); r = n.press(0); check('rien du tout : le jeu fait ce qu\'il fait', r == 'none' and n.g[0].L.eval('SAID') == 0, r)
n = Net(); n.act(0, 'place', 'shop', '1'); a = n.last(0); n.act(0, 'delete', n.g[0].ids(a)); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('une boutique demolie ne se refait pas de memoire : prevenu', r == 'nothing' and 'shop' not in n.g[0].zoo(), r)
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(0, 'move', n.g[0].ids(a), 5, 'blue', 'SeatingArea'); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('un reglage qu\'on ne sait pas relire : prevenu', r == 'nothing' and 'bench 5' in n.g[0].zoo(), r)
n = Net(); n.act(0, 'place', 'bench', '1'); n.act(1, 'place', 'lamp', '2'); n.g[0].L.execute('BEFORE = function() BEFORE = nil RECV("UNDO|%s~1") end' % n.g[0].L.eval('(next(US.tSteps[1].t))')); r = n.press(0); check('annule par un autre entre-temps : rien de plus', 'REFUSED' in r and 'bench' not in n.g[0].zoo(), (r, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(0, 'move', n.g[0].ids(a), 5); n.act(1, 'place', 'lamp', '2'); n.g[0].L.execute('REFUSE = true'); r = n.press(0); check('le jeu refuse (place prise) : prevenu, rien n\'est envoye', 'REFUSED' in r and n.same() and 'bench 5' in n.g[0].zoo() and n.g[0].L.eval('SAID') == 1, r)
n.g[0].L.execute('REFUSE = false FROM = 1'); check('un ordre venu d\'un autre joueur est refuse', n.g[0].L.eval('MPZ.Coop.H.OWNUNDO({ "OWNUNDO", "a:1" })') == 'REFUSED|OWNUNDO')
def stroke(G, x): G.g.RECV('STROKE|%s\x1fb:9%s' % (x, x))   # another player in the middle of a brush stroke
n = Net(); stroke(n.g[0], '7'); n.g[0].g.ACT('place', 'bench', '1', 'red'); z = n.g[0].zoo(); r = n.press(0); check('mon action melee au coup de pinceau d\'un autre : prevenu, rien ne part', r == 'nothing' and n.g[0].zoo() == z and n.g[0].L.eval('SAID') == 1, (r, n.g[0].zoo()))
r = n.press(0, wait=2); check('... appuyer encore annule les deux', r == 'game' and n.g[0].zoo() == '', (r, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); n.act(1, 'place', 'lamp', '2'); stroke(n.g[0], '7'); r = [n.press(0)]; z = n.g[0].zoo(); r.append(n.press(0, 'REDO')); check('repris a part pendant le coup de pinceau d\'un autre, puis refait : son trait reste', 'OWNUNDO' in r[0] and 'bench' not in z and 'ground 7' in z and 'bench' in n.g[0].zoo() and 'ground 7' in n.g[0].zoo(), (r, z, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(0, 'move', n.g[0].ids(a), 5); [n.act(1, 'place', 'lamp', str(i)) for i in (2, 3)]; r = [n.press(0), n.press(0), n.press(0)]; z = n.g[0].zoo(); r.append(n.press(0, wait=2)); check('appuyer encore pour l\'action d\'un autre : elle seule part, la mienne ne revient pas', z == 'lamp 2 red\nlamp 3 red' and n.same() and n.g[0].zoo() == 'lamp 2 red' and 'OWNPAST' in r[3], (r, z, n.g[0].zoo()))
r = [n.press(0), n.press(0, wait=2)]; check('... puis la suivante', n.same() and n.g[0].zoo() == '', (r, n.g[0].zoo())); k = n.g[0].L.eval('SAID'); r = [n.press(0), n.press(0, wait=2)]; check('... puis plus rien : rien ne tourne en rond', n.same() and n.g[0].zoo() == '' and r[0] == 'nothing', (r, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(1, 'move', n.g[1].ids(n.of(0, 1, a)), 8); n.press(1); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('l\'autre avait deplace mon objet puis annule : je peux le reprendre', n.same() and n.g[0].zoo() == 'lamp 2 red', (r, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.act(1, 'move', n.g[1].ids(n.of(0, 1, a)), 8); n.press(1); n.press(1, 'REDO'); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('... mais plus s\'il l\'a refait', r == 'nothing' and 'bench 8' in n.g[0].zoo(), (r, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); a = n.last(0); n.g[0].L.execute('DROP = true'); n.act(0, 'move', n.g[0].ids(a), 5); n.g[0].L.execute('DROP = nil'); n.act(0, 'move', n.g[0].ids(a), 9); n.act(1, 'place', 'lamp', '2'); r = n.press(0); check('apres un deplacement non note : l\'objet revient d\'un seul coup', n.same() and 'bench 5' in n.g[0].zoo(), (r, n.g[0].zoo()))
n = Net(); n.act(0, 'place', 'bench', '1'); n.act(1, 'place', 'lamp', '2'); n.g[0].L.execute('LATE = true'); r = n.press(0); check('une demande restee trop longtemps en attente ne fait plus rien', 'too late' in r and 'bench' in n.g[0].zoo(), r)
co = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read(); m = co[co.index('HD.movesOf = function'):]; L = lupa.LuaRuntime(); L.execute('HD = {} ' + m[:m.index('\nend') + 4]); f = lambda x: list(L.eval('HD.movesOf')(x).values())
r = [f(x) for x in ('PARTS|MOVE\x1d\x0312\x04\x1d1\x1eMOVE\x1d13\x1d1', 'MOVE|14|1|2', 'CHUNKS|a|b|MOVE\x1d15\x1d1\x1eMOVE\x1d16\x1d1', 'PLACE|17|x', 'PARTS|PLACE\x1d18\x1dx\x1eMOVE\x1d19\x1d1')]; check('les objets deplaces par un message, quel que soit son debut', r == [[12, 13], [14], [15, 16], [], [19]], r)
b = lambda n, t='': '\x1d'.join(['MOVE', '12'] + ['0'] * n + ([t] if t else [])); L.execute('HD.tPartMsg = { PARTS = true, MOVE = true, PLACE = true } ed = { TerrainActionType_None = 0 } ' + co[(i := co.index('HD.partsOnly = function')):i + co[i:].index('\nend') + 4]); f = L.eval('HD.partsOnly')
r = [bool(f('PARTS|' + x, y)) for x in (b(10), b(10, 'T0G5'), b(12), b(12, 'T0'), b(10, 'T2')) for y in (False, True)]; check('un objet repeint se reprend a part (ses couleurs sont lues avant), un sol aplani non', r == [True, True, True, True, False, True, False, True, False, False], r)
# many players at random, one message at a time: every game is the same after each action, and nobody ever loses what is not theirs without being told
def run(seed, players, late, old=False, own=False, fast=0):
    r = random.Random(seed); n = Net(players, old); mine = {}; bad = []; nOwn = 0
    for step in range(120):
        i = r.randrange(players); G = n.g[i]; parts = [k for k in G.L.eval('P') if k != 0 and (not own or G.L.eval('UID[%d]' % k)[0] == 'abc'[i])]; x = r.random(); before = {l for l in n.g[i].g.ZOO(True).split('\n') if l}
        if x < 0.35 or not parts: G.g.ACT('place', r.choice(['bench', 'lamp', 'wall']), str(r.randrange(99)), 'red')
        elif x < 0.5: G.g.ACT('move', G.ids(*r.sample(parts, min(len(parts), r.randint(1, 3)))), r.randrange(100, 900), r.choice([None, 'blue']))
        elif x < 0.58: G.g.ACT('delete', G.ids(*r.sample(parts, min(len(parts), r.randint(1, 2)))))
        elif x < 0.62: own or G.g.ACT('terrain', None, str(step), '')
        else:
            G.L.execute('NOW = NOW + %d STEP0' % (2 if r.random() < fast else 20) + ' = {} for i, st in ipairs(US.tSteps) do if i > #US.tSteps - 48 then for k in pairs(st.t) do STEP0[k] = true end end end'); w = 'UNDO' if x < 0.88 else 'REDO'; q = n.push(i, w); nOwn += 'OWNUNDO' in q or 'OWNPAST' in q
            gone = G.L.eval('(function() local n = 0 local t = {} for _, st in ipairs(US.tSteps) do for k in pairs(st.t) do t[k] = true end end for k in pairs(STEP0) do if not t[k] and k:sub(1, #US.sMe + 1) ~= US.sMe .. ":" then n = n + 1 end end return n end)()')
            if gone and not late and not fast: bad.append((seed, step, w, q, gone))
        n.flow(r if late else None)
        if not late and not n.same(): bad.append((seed, step, 'differ', [g.zoo()[:120] for g in n.g])); break
    n.flow(); return bad, nOwn, n.same(), sum(g.L.eval('REFUSED or 0') for g in n.g), [l for g in n.g for l in g.L.eval('table.concat(LOG, "\\0")').split('\0') if 'rror' in l]
R = [run(s, 2 + s % 2, False) for s in range(60)]; check('60 parties au hasard a deux ou trois : les zoos restent pareils, personne ne defait le travail d\'un autre', not [b for x in R for b in x[0]] and not [e for x in R for e in x[4]], ([b for x in R for b in x[0]][:2], [e for x in R for e in x[4]][:2])); print('   %d annulations faites a part' % sum(x[1] for x in R))
A, B = [[run(1000 + s, 2, True, o, True) for s in range(200)] for o in (True, False)]; f = lambda R: (sum(x[2] for x in R), sum(x[3] for x in R))
print('   avec du retard, zoos pareils sur 200 et annulations refusees : avant %s, maintenant %s' % (f(A), f(B))); check('... avec du retard : pas plus d\'ecarts qu\'avant, aucune erreur', f(B)[0] >= f(A)[0] - 6 and f(B)[1] <= f(A)[1] and not [e for x in B for e in x[4]], (f(A), f(B)))
R = [run(2000 + s, 2 + s % 2, False, fast=0.6) for s in range(40)]; check('40 parties ou l\'on appuie encore apres l\'avertissement : les zoos restent pareils, aucun refus', not [b for x in R for b in x[0]] and not [e for x in R for e in x[4]] and sum(x[3] for x in R) == 0, ([b for x in R for b in x[0]][:2], sum(x[3] for x in R)))
B = [run(3000 + s, 2, True, False, True, 0.6) for s in range(100)]; A = [run(3000 + s, 2, True, True, True, 0.6) for s in range(100)]; print('   ... avec du retard, sur 100 : avant %s, maintenant %s' % (f(A), f(B)))
n = Net(); n.act(0, 'place', 'fac_toilet', '1'); n.act(1, 'place', 'lamp', '2'); r = n.press(0)
check('un batiment, qui porte un autre nom au moment ou il est pose : repris a part aussi', n.same() and n.g[0].zoo() == 'lamp 2 red', (r, n.g[0].zoo()))
# waiting for the others before several steps are undone (the real HD.clear)
m = co[co.index('HD.tSeen, HD.nSeen = {}, 0'):]
def clear(status, answers, host=True):
    L = lupa.LuaRuntime(); L.execute('ST, OUT, T = {}, "", nil HD = { tell = function() end } MPZ = { nTicks = 0, tTasks = {}, sCoopPeer = %s, Link = { Status = function(k) return ST[k] end } } function peers() return { 1, 2 } end function L() end api = { task = { Spawn = function(f) T = coroutine.create(f) end, YieldFrame = coroutine.yield } } ' % ('nil' if host else '"x"') + m[:m.index('\nend\n') + 5])
    for k, x in status.items(): L.execute('ST[%d] = "%s"' % (k, x))
    L.execute('HD.clear(400, function() OUT = "done" end, function() OUT = "told" end)')
    for k in answers: L.execute('HD.tSeen[%d] = HD.nSeen' % k)
    n = 0
    while L.eval('OUT') == '' and n < 1000: L.execute('coroutine.resume(T) MPZ.nTicks = MPZ.nTicks + 1'); n += 1
    return L.eval('OUT'), n < 5
r = [clear({}, (1, 2)), clear({2: 'h'}, (1,)), clear({2: 'l'}, (1,)), clear({2: 'p'}, (1,)), clear({2: 's'}, (1,)), clear({2: 'h'}, (1,), False)]
check('un joueur au hub ou qui charge le zoo n\'est pas attendu ; un joueur qui ne repond pas : rien n\'est annule, et c\'est dit', r == [('done', True)] * 3 + [('told', False)] * 3, r)
print('%d / %d reussis' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
