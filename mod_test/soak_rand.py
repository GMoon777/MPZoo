"""Two players at random for SOAK_MIN minutes (10 when not said; SOAK_SEED), one PC: run by solo_test.py soak (the game hosts) and guest_test.py soak
(the game is the guest), in their names: g (what the game says: got, ids, pump), tell, told, name, SYNCS, n0. Not to be started alone."""
# both players build, move, demolish, undo and do again at random. The script keeps what a guest's zoo would hold, from the messages alone, and compares it with the game
import random
seed = int(os.environ.get('SOAK_SEED') or time.time()) % 100000; R = random.Random(seed); T_END = time.time() + 60 * float(os.environ.get('SOAK_MIN') or 10); print('   graine', seed, flush=True)
KIND = ['Plant_Candelabra_Aloe_Medium_01', 'Plant_Candelabra_Aloe_Medium_01', 'FAC_Guest_Toilet']; X0, X1, Z0, Z1 = 16, 76, -470, -396
class Twin:   # changes by name, in the order they came; an odd number of undos: not there
    def __init__(self): self.log, self.n, self.seen, self.free = [], {}, 0, 0
    def add(self, k, items):
        if k is None: self.free += 1; k = 'free:%d' % self.free
        self.log.append((k, items)); self.n.setdefault(k, 0)
    def zoo(self):
        z = {}
        for k, items in self.log:
            if self.n[k] % 2: continue
            for i in items:
                if i[0] == 'P': z[i[1]] = (i[2], i[3], i[4])
                elif i[0] == 'M' and i[1] in z: z[i[1]] = (z[i[1]][0], i[2], i[3])
                elif i[0] == 'D': z.pop(i[1], None)
        return z
    def read(self, got):   # what the host told since the last time
        for f in got[self.seen:]:
            b, k = told(f), name(f); a = b.split('|'); items = []
            if a[0] in ('UNDO', 'REDO') and len(a) > 1:
                for x in a[1].split(','):
                    if '~' in x: q, n = x.rsplit('~', 1); self.n[q] = max(self.n.get(q, 0), int(n))
            elif a[0] == 'PLACE': items = [('P', int(ids.get(a[1], 9100000 + int(a[1]))), a[2].lower(), float(a[3]), float(a[5]))]
            elif a[0] == 'MOVE': items = [('M', int(a[1]), float(a[2]), float(a[4]))]
            elif a[0] == 'DELETE': items = [('D', int(x.split('~')[0])) for x in a[1].split(',')]
            elif a[0] == 'PARTS':
                for x in b[6:].split('\x1e'):
                    c = x.split('\x1d')
                    if c[0] == 'PLACE': items.append(('P', 9100000 + int(c[1]), c[2].lower(), float(c[3]), float(c[5])))
                    elif c[0] == 'MOVE': items.append(('M', int(c[1]), float(c[2]), float(c[4])))
            if items: self.add(k, items)
        self.seen = len(got)
# (the ids this script answers to a PLACE are the ones it goes on with)
class Ids:
    def get(self, s, d): return g.ids.get(int(s), d)
ids = Ids(); T = Twin(); T.seen = len(g.got); BASE = None; HIST = []
HERE_ = "(function() local W, r = api.world.GetWorldAPIs(), {} for id = 1, 40000 do local s = W.placement:GetPartResourceName(id) if s then local l = s:lower() if l == 'plant_candelabra_aloe_medium_01' or l == 'fac_guest_toilet' then local ok, p = pcall(function() return W.transform:CalculateWorldPosition(W.scenery_puppets:PlacementIDToEntityID(id)) end) if ok and p then r[#r + 1] = string.format('%d %s %.1f %.1f', id, l, p:GetX(), p:GetZ()) end end end end return table.concat(r, ';') end)()"
def host(): return [(int(a), b, float(c), float(d)) for a, b, c, d in (x.split(' ') for x in str(val(1, HERE_, 8)).split(';') if x.count(' ') == 3)]
old = {x[0] for x in host()}
def mine(): return [x for x in host() if x[0] not in old]
def place(): return R.randrange(X0, X1, 3), R.randrange(Z0, Z1, 4)
def key_of(x): return '%s %.0f %.0f' % x
mykeys, nAct, nCmp, bad, waits, done, nOk, nNo, hand = [], 0, 0, None, [], 0, 0, 0, {}
def say(s, items):   # an action of the written player
    global nOk, nNo
    k, q = tell(s); r = None; t = time.time()
    while time.time() - t < 25 and r is None:
        g.pump(0.05); r = next((x for x in g.got[k:] if x.startswith(('OK|' + s.split('|')[0], 'REFUSED|' + s.split('|')[0], 'ERROR|' + s.split('|')[0]))), None)
    waits.append(time.time() - t); HIST.append(('invite', s[:110], str(r)[:80])); T.read(g.got)
    if r is None or not r.startswith('OK'): nNo += 1; return None
    nOk += 1; return q, r
KIDS = {}   # id the script gave -> the host's own
while time.time() < T_END and not bad:
    nAct += 1; what = R.choices(['place', 'move', 'delete', 'undo', 'redo'], [40, 20, 15, 18, 7])[0]
    if R.random() < 0.5:
        L_ = mine() if what in ('move', 'delete') else []; x, z = place()
        if what in ('move', 'delete') and not L_: what = 'place'
        o = R.choice(L_) if L_ else None; HIST.append(('hote', what, o, x, z))
        if what == 'place': act(1, "sOp='PLACE',sName='%s',x=%d,y=2.25,z=%d" % (R.choice(KIND), x, z))
        elif what == 'move': act(1, "sOp='MOVE',x=%d,y=2.25,z=%d" % (x, z), 'MPZ.nLanPart=%d' % o[0])
        elif what == 'delete': act(1, "sOp='DELETE'", 'MPZ.nLanPart=%d' % o[0])
        else: lua(1, 'api.undo.%s() return 1' % what.capitalize(), 3)
        if what in ('move', 'delete'): g.pump(2.5)   # (two players on the same object at once: another test)
        else: g.pump(R.choice([0, 0, 0.1, 0.5, 1.5]))
    else:
        T.read(g.got); Z = T.zoo(); x, z = place(); o = R.choice(sorted(Z)) if Z else None
        if what in ('move', 'delete') and (o is None or o not in KIDS and o < 900000): what = 'place'
        if what == 'place':
            n = 500000 + nAct; s = R.choice(KIND); t = len(T.log); r = say('PARTS|' + '\x1d'.join(['PLACE', str(n), s, str(x), '2.25', str(z), '0', '0', '1', '0', '1', '0', '1']), None)
            if r: KIDS[n] = int(told(r[1]).split(':')[-1]); T.add(r[0], [('P', n, s.lower(), x, z)]); mykeys.append(r[0])
        elif what in ('move', 'delete') and (o in KIDS or o >= 9100000 or o in g.ids.values()):
            hid = KIDS.get(o) or (o - 9100000 if o >= 9100000 else next(a for a, b in g.ids.items() if b == o)); s = Z[o][0]
            if what == 'move':
                r = say('PARTS|' + '\x1d'.join(['MOVE', str(hid), str(x), '2.25', str(z), '0', '0', '1', '0', '1', '0', '1']), None)
                if r: T.add(r[0], [('M', o, x, z)]); mykeys.append(r[0])
            else:
                r = say('DELETE|%d~%s' % (hid, s), None)
                if r: T.add(r[0], [('D', o)]); mykeys.append(r[0])
            g.pump(1.5)
        elif what in ('undo', 'redo'):
            U_ = [q for q in mykeys if T.n.get(q, 0) % 2 == (what == 'redo')]
            if U_:
                q = U_[-1]; n = T.n[q] + 1; r = say('%s|%s~%d' % (what.upper(), q, n), None)
                if r: T.n[q] = max(T.n[q], n)
        g.pump(R.choice([0, 0, 0.2, 1]))
    if nAct % 20 == 0:
        for _ in range(6):
            g.pump(4); T.read(g.got); A_ = sorted(key_of(v) for v in T.zoo().values()); B_ = sorted(key_of(x[1:]) for x in mine())
            if A_ == B_: break
        nCmp += 1
        if A_ != B_: bad = ([x for x in A_ if x not in B_][:8], [x for x in B_ if x not in A_][:8])
        if nCmp % 5 == 1 or bad: print('   %3d actions, %d objets, %s' % (nAct, len(B_), 'pareils' if not bad else 'DIFFERENTS'), flush=True)
        if val(1, SYNCS) != n0: bad = bad or 'le zoo a ete renvoye'
if bad:
    for x in HIST[-45:]: print('     ', x)
    print('      dernieres reponses', [x[:110] for x in g.got[-25:]])
waits.sort(); print('   %d actions, %d comparaisons ; invite : %d faites, %d refusees, reponse en %.1f s (mediane), %.1f s (pire)' % (nAct, nCmp, nOk, nNo, waits[len(waits) // 2] if waits else 0, waits[-1] if waits else 0))
check('au hasard a deux joueurs : les deux zoos restent pareils, sans rechargement', not bad and val(1, SYNCS) == n0, bad)
