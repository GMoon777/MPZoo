"""One PC only, the other way round: this script is the host, the game of this PC is its guest. It loads the zoo a real host sent (kept by
solo_test.py record), then the host's animals are born, die and are bought without a load. For what needs a real game but not two.
  python guest_test.py   (the game of this PC on its main menu; logs/solo_zoo.bin and logs/solo_start.txt there)"""
import re, sys, time, os, struct, socket, threading
from tlib import *
src = open(os.path.join(HERE, 'multi_test.py'), encoding='utf8').read().split('# 1. lobby with three players')[0]
exec(src[src.index('import socket'):])
LOGS = os.path.join(HERE, 'logs'); ZOO = open(os.path.join(LOGS, 'solo_zoo.bin'), 'rb').read()
START = open(os.path.join(LOGS, 'solo_start.txt'), encoding='utf8').read().split('\n')
class Host:
    """a host without a game: says what a real one said, then what each test wants; answers nothing by itself"""
    def __init__(self):
        self.got, self.buf, self.c, self.lock, self.stop, self.err = [], b'', None, threading.Lock(), False, None
        self.l = socket.socket(); self.l.bind(('127.0.0.1', 47800)); self.l.listen(1); self.l.settimeout(60)
        self.t = threading.Thread(target=self.run, daemon=True); self.t.start()
    def frame(self, b):
        with self.lock: self.c.sendall(struct.pack('<I', len(b)) + b)
    def send(self, s): self.frame(s.encode('utf-8'))
    def run(self):
        try:
            self.c, _ = self.l.accept(); self.c.settimeout(0.1); ka = 0
            while not self.stop:
                if time.time() - ka > 3: ka = time.time(); self.send('KA')
                try:
                    d = self.c.recv(1 << 16)
                    if not d: raise ConnectionError('closed by the game')
                    self.buf += d
                except socket.timeout: pass
                while len(self.buf) >= 4:
                    (n,) = struct.unpack('<I', self.buf[:4])
                    if len(self.buf) < 4 + n: break
                    f, self.buf = self.buf[4:4 + n], self.buf[4 + n:]; s = f.decode('utf-8', 'replace')
                    if s.split('|')[0] not in ('KA', 'PONG', 'OK'): self.got.append(s)
                    if s.split('|')[0] in ('PARTS', 'CHUNKS', 'SET', 'UNDO'): self.send('OK|' + s.split('|')[0])
        except Exception as e: self.err = repr(e)
    def wait(self, prefix, sec=30, since=0):
        t = time.time()
        while time.time() - t < sec:
            for x in self.got[since:]:
                if x.startswith(prefix): return x
            if self.err: return None
            time.sleep(0.1)
        return None
    def zoo(self):
        self.send('FILE|BEGIN|%d' % len(ZOO))
        for i in range(0, len(ZOO), 60000): self.frame(bytes([MARK]) + ZOO[i:i + 60000])
        self.send('FILE|END|%d|%d' % (len(ZOO), len(ZOO)))
h = Host()
lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('join', '127.0.0.1', '')); r = h.wait('HELLO|', 30); check('le jeu rejoint l\'hote ecrit', r is not None and VERSION in r, (r, h.err))
if not r: sys.exit('no guest')
name = r.split('|')[4] if len(r.split('|')) > 4 else 'Invite'
def sub(s): return s.replace('Script', name)
i0 = next(i for i, x in enumerate(START) if x.startswith('RESYNC|BEGIN'))
for x in START[1:i0]:
    if x.split('|')[0] in ('LOBBY', 'HANDOFF', 'SPEED'): h.send(sub(x))
page(1, ('ready', '1')); time.sleep(2); h.send(START[i0]); h.zoo(); t = time.time()
r = h.wait('RESYNC|DONE', 200) or h.wait('RESYNC|FAILED', 1); check('... recoit son zoo et le charge', r == 'RESYNC|DONE' or (r or '').startswith('RESYNC|DONE'), (r, h.err)); print('   charge en %.0f s' % (time.time() - t))
if not (r or '').startswith('RESYNC|DONE'): sys.exit('no session')
for x in ('SPEED|1|1', 'LOBBY|WAIT|done'): h.send(x)
time.sleep(8)
MODS = "tostring(MPZ.Twin ~= nil) .. tostring(MPZ.Exhibit ~= nil) .. tostring(MPZ.sCoopPeer) .. ' ' .. tostring(MPZ.bSession)"
print('  ', val(1, MODS), val(1, 'MPZ.Link.State()'))
W = "local W = api.world.GetWorldAPIs() local A, X = W.animals, W.exhibits "
def fn(s): return "(function() %s %s end)()" % (W, s)
LIST = fn("local r = {} for _, e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if A:IsAlive(e) then r[#r + 1] = MPZ.GuidOf(e) end end table.sort(r) return table.concat(r, ',')")
def desc(g): return val(1, fn("for _, e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if MPZ.GuidOf(e) == '%s' then return MPZ.Twin.Describe(e, '%s') end end" % (g, g)))
def see(g): return val(1, fn("for _, e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if MPZ.GuidOf(e) == '%s' then return table.concat({ tostring(MPZ.Twin.Shown(e)), string.format('%%.2f', tonumber(tostring(A:GetAge(e))) or 0), A:GetName(e), string.format('%%.4f %%.4f', A:GetAppearanceColourValue(e), A:GetAppearancePatternValue(e)), tostring(A:IsAlive(e)), string.format('%%.1f %%.1f', W.transform:CalculateWorldPosition(A:GetAnimalVisual(e)):GetX(), W.transform:CalculateWorldPosition(A:GetAnimalVisual(e)):GetZ()) }, ';') end end" % g))
a0 = val(1, LIST).split(','); print('  ', len(a0), 'animaux'); D = {g: desc(g) for g in a0}
def asked(k): return [x for x in h.got[k:] if x.startswith(('RESYNC|ASK', 'RESYNC|FAILED', 'HANDOFF|ASK'))]
# the longest frame while an animal is made: what a player would feel
lua(1, "MPZ.nWorst = 0 MPZ.bWatchF = true local t0 = api.time.GetTotalTimeUnscaled() MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function() while MPZ.bWatchF do local t = api.time.GetTotalTimeUnscaled() if t - t0 > MPZ.nWorst then MPZ.nWorst = t - t0 end t0 = t if api.task.YieldFrame() then return end end end) return 1", 3)
def worst(): r = val(1, 'string.format("%.0f", MPZ.nWorst * 1000)'); lua(1, 'MPZ.nWorst = 0 return 1', 2); return int(r)
time.sleep(5); w0 = worst(); k = len(h.got); time.sleep(5); w0 = max(w0, worst())
def say(guids, dead=()): h.send('DRIFTA|' + ','.join(guids) + '|' + ','.join(dead))
def born(g, src, name, x, sec=25):
    """the host's list holds a new animal: the guest asks what it is, makes it, asks for its genes"""
    k = len(h.got); say(CUR + [g]); r = h.wait('TWINQ|', 15, k)
    if not r or g not in r: return None
    f = D[src].split('~'); f[0] = g; f[3] = '0'; f[6] = '0.123456789'; f[7] = '0.987654321'; f[8] = name; p = f[5].split(','); f[5] = '%.3f,%s,%s' % (float(p[0]) + x, p[1], p[2])
    h.send('TWINA|' + '~'.join(f) + '|'); t = time.time()
    while time.time() - t < sec and g not in val(1, LIST): time.sleep(0.3)
    CUR.append(g); return g in val(1, LIST)
CUR = list(a0); NEW = []
for i, g0 in enumerate([g for g in a0 if D[g] not in ('nil', '')][:4]):
    g = 'bbbbbbbb-0000-0000-0000-00000000000%d' % i; k = len(h.got); ok = born(g, g0, 'Petit %d' % i, 1.0); sp = D[g0].split('~')[4]
    check('naissance chez l\'hote (%s) : faite chez l\'invite' % sp, ok, (h.got[k:][-3:], h.err))
    if not ok: continue
    G = ''.join(str((j * 7 + i) % 4) for j in range(72)); r = h.wait('GENEQ|', 25, k); check('... il demande ses genes', r is not None and g in r, r)
    h.send('GENEA|%s~%s~%.1f~0102030405060708090a0b0c' % (g, G, 90 + i)); t = time.time(); s = ''
    while time.time() - t < 40:
        s = see(g).split(';')
        if s[0][:24] == G[:24]: break
        time.sleep(0.5)
    check('... genes, nom et couleurs de l\'hote', s[0][:24] == G[:24] and s[0][36:60] == G[36:60] and s[2] == 'Petit %d' % i and s[3] == '0.1235 0.9877', s); check('... il vit', len(s) > 4 and s[4] == 'true', s); NEW.append(g)
print('   image la plus longue : %d ms avant, %d ms pendant les naissances' % (w0, worst())); print('  ', val(1, 'MPZ.Twin.State()'))
if NEW:
    g = NEW[0]; CUR.remove(g); say(CUR, [g]); time.sleep(4); check('mort chez l\'hote : il meurt chez l\'invite', g not in val(1, LIST), see(g))
    g = NEW[-1]; CUR = [x for x in CUR if x != g]; say(CUR); time.sleep(4); check('vendu chez l\'hote : il part chez l\'invite', g not in val(1, LIST), see(g))
# ---- an exhibit
EXS = fn("local r = {} for _, x in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do r[#r + 1] = tostring(MPZ.SetSync.Key(x)) .. '~' .. tostring(X:GetExhibitInteriorSpecies(x)) .. '~' .. tostring(#(X:GetAnimalsInExhibit(x) or {})) end return table.concat(r, ';')")
e = val(1, EXS); print('   vivariums :', e)
if '~' in e:
    sKey, sp, _ = e.split(';')[0].split('~')
    PICK = "for _, x in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do local r = {} for _, v in pairs(X:GetAnimalDatabaseEntries() or {}) do if not X:IsColonySpecies(v.sSpecies) and X:ExhibitTypeSupportsSpecies(X:GetExhibitType(x), v.sSpecies) then r[#r + 1] = v.sSpecies end end table.sort(r) "
    sp = val(1, fn(PICK + "return r[1] end")); lua(1, W + PICK + "X:SetExhibitInteriorSpecies(x, r[1]) end return 1", 4); time.sleep(6)
    # places for them, as the button of the game's own screen makes them
    print('   bouton :', lua(1, W + "for _, x in pairs(W.facilities:GetAllExhibitEntityIDs()) do local m = W.ModeHelperComponent:GetCurrentMode(require('Editors.Shared.BaseEditMode').GetModeHelperEntity()) m:RequestUndoOperation(function(clh) return require('Components.UI.ExhibitInfoPopUp')._AddRequiredRestingPoints(clh, x, '%s', W, 4) end) end return 'demande'" % sp, 5)[0]); time.sleep(6)
    print('   places :', val(1, fn("for _, x in pairs(W.facilities:GetAllExhibitEntityIDs()) do return X:GetVacantRestingPointCount(x, '%s') .. ' ' .. tostring(X:GetExhibitTerrainType(x)) .. ' ' .. tostring(X:ExhibitTerrainTypeSupportsSpecies(X:GetExhibitTerrainType(x), '%s')) end" % (sp, sp))))
    print('   espece :', sp)
    EXN = fn("local r = {} for g, a in pairs(MPZ.Exhibit.List()) do r[#r + 1] = g .. ':' .. a.sp .. a.sex .. tostring(X:GetExhibitAnimalName(a.e)) .. tostring(a.con) end table.sort(r) return table.concat(r, ';')")
    x0 = val(1, EXN); k = len(h.got); u = ['ccccccc%d' % i for i in range(2)]
    h.send('EXA|%s||' % ';'.join('%s~%s~%s~%d~%d~Rainette %d' % (u[i], sKey, sp, i, i, i) for i in range(2))); time.sleep(5); x1 = val(1, EXN)
    check('deux naissances en vivarium chez l\'hote : faites chez l\'invite, nom, sexe et contraception', x1 == 'ccccccc0:%s0Rainette 0false;ccccccc1:%s1Rainette 1true' % (sp, sp), (x0, x1))
    lua(1, "MPZ.Exhibit.Summary(tostring) for g in pairs(MPZ.Exhibit.tSince) do MPZ.Exhibit.tSince[g] = -100 end return 1", 3)
    h.send('EXA|%s~%s~%s~1~1~Rainette 1||%s' % (u[1], sKey, sp, u[0])); time.sleep(5); x2 = val(1, EXN); check('l\'un meurt chez l\'hote : il part chez l\'invite, l\'autre reste', x2 == 'ccccccc1:%s1Rainette 1true' % sp, x2)
    lua(1, "for g in pairs(MPZ.Exhibit.tSince) do MPZ.Exhibit.tSince[g] = -100 end return 1", 3); h.send('EXA|||'); time.sleep(5); check('... l\'autre est vendu', val(1, EXN) == '', val(1, EXN)); print('  ', val(1, 'MPZ.Exhibit.State()'))
# ---- animals this player brought from the hub (those of the zoo stand for them)
g = a0[0]; k = len(h.got); print('  ', lua(1, "MPZ.Link.nHubSpent = -1234 return MPZ.Twin.Give({ '%s' }, -1234, -5)" % g, 3)[0]); r = h.wait('NEWA|', 40, k); a = (r or '').split('|')
check('un achat de l\'invite est dit a l\'hote, avec son prix et ses genes', len(a) == 9 - 1 and a[2:6] == ['1', '1', '-1234', '-5'] and a[6].startswith(g) and a[7].startswith(g) and len(a[7].split('~')[1]) == 72, r)
if r:
    N1 = 'dddddddd-0000-0000-0000-000000000001'; h.send('NEWB|%s|%s~%s' % (a[1], g, N1)); time.sleep(2); l = val(1, LIST); check('... il porte le nom de l\'hote', N1 in l and g not in l, l)
    check('... l\'invite attend la fin', val(1, 'MPZ.Drift.Sharing()') == 'true'); h.send('NEWC|' + a[1]); r = h.wait('HANDOFF|PLACED', 10, k); time.sleep(1); check('... l\'hote a fini : la place est rendue, rien n\'est partage', r is not None and val(1, "tostring(MPZ.Drift.Sharing()) .. tostring(MPZ.Link.nHubSpent)") == 'falsenil', r)
time.sleep(8); check('le jeu n\'a jamais redemande le zoo', not asked(0), asked(0)); check('aucune erreur, le jeu tient', alive(1) and h.err is None and val(1, 'MPZ.Coop.tStats.nError') == '0', (h.err, val(1, 'MPZ.Coop.tStats.nError')))
log = open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read(); bad = [l for l in log.splitlines() if re.search(r'attempt to|stack traceback|record error|not hooked|LUA ERROR', l) and 'open tool put down before the load' not in l]; check('aucune erreur dans le journal', not bad, bad[:3])
h.stop = True; n = sum(1 for r in RES if r[1]); print('%d / %d reussis' % (n, len(RES))); sys.exit(0 if n == len(RES) else 1)
