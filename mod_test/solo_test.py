"""One PC only: the game hosts, this script is the other player. What the host tells is given back to it as a guest would, and what the game makes of
it is compared with what its own tool made. For what needs a real game but not two.
  python solo_test.py [section ...]   (the game of this PC on its main menu, nobody else in the lobby)
  sections: those of ALL below, and soak (only when asked: two players at random for SOAK_MIN minutes, 10 when not said; SOAK_SEED)"""
import re, sys, time, os
from tlib import *
src = open(os.path.join(HERE, 'multi_test.py'), encoding='utf8').read().split('# 1. lobby with three players')[0]
exec(src[src.index('import socket'):])
ALL = ['start', 'blueprint', 'delete', 'copy', 'fence', 'overlap', 'twin', 'give', 'exgive', 'mixed', 'mend', 'own', 'cash', 'ride', 'old']; DO = [x for x in sys.argv[1:] if x in ALL + ['soak']] or ([] if 'record' in sys.argv else ALL)
class Guest(Fake):
    def on(self, f):
        super().on(f); a = f.split('|')
        if a[0] == 'PARTS': return self.send('OK|PARTS|' + ','.join('%s:%d' % (x, 9100000 + int(x)) for x in re.findall('PLACE\x1d(\\d+)', f)))   # (with a number of its own for each, as a guest)
        if a[0] == 'SEEN': return self.send('OK|' + f.split('\x1f')[0])
        if a[0] in ('UNDO', 'REDO', 'CHUNKS', 'BARRIER', 'PATH', 'LPRINT', 'HPRINT', 'IDS'): self.send('OK|' + a[0])
    def wait(self, prefix, sec=30, since=0):
        t = time.time()
        while time.time() - t < sec:
            self.pump(0.2)
            for x in self.got[since:]:
                if x.startswith(prefix): return x
        return None
g = Guest('Script'); key = [0]
os.makedirs(os.path.join(HERE, 'logs'), exist_ok=True)
g.keep = open(os.path.join(HERE, 'logs', 'solo_zoo.bin'), 'wb') if 'record' in sys.argv else None   # (record: the zoo and what a host says at the start, for guest_test.py)
def tell(s): key[0] += 1; n = len(g.got); g.send('%s\x1fabc:%d' % (s, key[0])); return n, 'abc:%d' % key[0]
def told(s): return s.split('\x1f')[0]
def name(s): return s.split('\x1f')[1] if '\x1f' in s else None
SNAP = """MPZ.Solo = MPZ.Solo or {} local W = api.world.GetWorldAPIs()
MPZ.Solo.snap = function() local r = {} for id = 1, 40000 do local s = W.placement:GetPartResourceName(id) if s then local ok, p = pcall(function() local e = W.scenery_puppets:PlacementIDToEntityID(id) return e and W.transform:CalculateWorldPosition(e) end)
  r[id] = { s, ok and p and p:GetX() or 0, ok and p and p:GetY() or 0, ok and p and p:GetZ() or 0 } end end return r end
MPZ.Solo.new = function(a, b) local r, n = {}, 0 for id, x in pairs(b) do if not a[id] then r[id] = x n = n + 1 end end return r, n end
MPZ.Solo.far = function(a, b) local n, w = 0, 0 for _, x in pairs(a) do local best = 99 for _, y in pairs(b) do if x[1] == y[1] then local d = math.max(math.abs(x[2] - y[2]), math.abs(x[3] - y[3]), math.abs(x[4] - y[4])) if d < best then best = d end end end
  if best > 0.1 then n = n + 1 end if best > w then w = best end end return n .. ' ' .. string.format('%.2f', w) end return 1"""
SYNCS = "MPZ.Link.nSyncs"
def fps(sec=3):
    a = val(1, "MPZ.nTicks..' '..api.time.GetTotalTimeUnscaled()", 2).split(); g.pump(sec); b = val(1, "MPZ.nTicks..' '..api.time.GetTotalTimeUnscaled()", 2).split()
    return (int(b[0]) - int(a[0])) / max(0.1, float(b[1]) - float(a[1]))
def settle(sec=4): g.pump(sec)
def undo(): lua(1, "api.undo.Undo() return 1", 3); settle(5)
def errors(): return val(1, "MPZ.Coop.tStats.nError .. '/' .. tostring(MPZ.Link.bHostSyncing)")

lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('host', test_save(), '')); time.sleep(2); g.connect(); g.pump(2)
page(1, ('start',)); t = time.time(); dt, r = wait(1, "MPZ.Link.State()", 'state=idle session=true', 240, g)
check('la partie demarre, le joueur ecrit a recu le zoo', dt is not None and g.files > 1000000, r)
if dt is None: sys.exit('no session')
if g.keep: g.keep.close(); open(os.path.join(HERE, 'logs', 'solo_start.txt'), 'w', encoding='utf8').write('\n'.join(g.got))
settle(8); lua(1, SNAP, 3); n0 = val(1, SYNCS); e0 = errors()
if 'start' in DO:
    log = open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read()
    bad = [l for l in log.splitlines() if re.search(r'attempt to|stack traceback|record error|not hooked|LUA ERROR', l)]
    check('aucune erreur du mod au demarrage', not bad, bad[:3]); check('version annoncee', VERSION in val(1, 'MPZ.sVersion'), val(1, 'MPZ.sVersion'))

def blueprint(path, x0, z0, fx, fz):
    full = '/run/Blueprints/Habitats/%s.blueprint' % path; m = None
    for dx, dz in ((0, 0), (0, -80), (-80, 0), (-80, -80), (0, 80), (80, 0)):   # (the place may be taken in the zoo that was saved)
        x, z = x0 + dx, z0 + dz
        lua(1, "MPZ.Solo.a = MPZ.Solo.snap() MPZ.sBp = '' return 1", 4); k = len(g.got)
        lua(1, "MPZ.tBp={sPath='%s',x=%s,z=%s,fx=%s,fz=%s} return dofile('%st_bp2.lua')" % (full, x, z, fx, fz, D), 4)
        t = time.time(); r = ''
        while time.time() - t < 60 and not r.startswith(('PLACED', 'REFUSED', 'ERROR')): g.pump(1); r = val(1, "tostring(MPZ.sBp)")
        if 'bObstructed' not in r: break
    m = g.wait('BLUEPRINT|', 5, k) if r.startswith('PLACED') else None
    if not m: check('plan %s pose par l\'outil' % path, False, r); return
    settle(4); n = int(val(1, "(function() MPZ.Solo.own, MPZ.Solo.n = MPZ.Solo.new(MPZ.Solo.a, MPZ.Solo.snap()) return MPZ.Solo.n end)()", 6) or 0)
    a = told(m).split('|'); check('plan %s, tourne %s %s : pose, et son mouvement est dit' % (path, fx, fz), n > 0 and len(a) == 14 and len(a[13].split(',')) == 10, (n, a[2:]))
    # the answer of a game that numbered the parts the other way round
    ids = val(1, "(function() local r = {} for id, x in pairs(MPZ.Solo.own) do r[#r + 1] = string.format('%d~%s~%.2f~%.2f~%.2f', id, x[1], x[2], x[3], x[4]) end return #r <= 250 and table.concat(r, ',') or '' end)()", 6)
    if ids:
        P = [p.split('~') for p in ids.split(',')]; mine = {700000 - int(p[0]): int(p[0]) for p in P}; k = len(g.got)
        g.send('OK|BLUEPRINT|' + ','.join('~'.join([str(700000 - int(p[0]))] + p[1:]) for p in P) + '|0;'); q = g.wait('IDMAP|', 15, k)
        pairs = [tuple(map(int, x.split(':'))) for x in told(q).split('|')[1].split(',')] if q else []
        at = {int(p[0]): p[1:] for p in P}   # (parts of a kind at the same place can be taken one for the other)
        bad = [(u, v) for u, v in pairs if mine.get(u) != v and at[mine[u]] != at[v]]
        check('... chaque piece associee a celle du meme endroit', len(pairs) == len(P) and not bad, (len(pairs), len(P), bad[:3]))
    undo(); left = val(1, "(function() local _, n = MPZ.Solo.new(MPZ.Solo.a, MPZ.Solo.snap()) return n end)()", 6); check('... annule', left == '0', left)
    k, _ = tell('|'.join(a)); r = g.wait('OK|BLUEPRINT', 60, k) or g.wait('REFUSED|BLUEPRINT', 1, k); settle(2)
    c = val(1, "(function() local t, n = MPZ.Solo.new(MPZ.Solo.a, MPZ.Solo.snap()) return n .. ' ' .. MPZ.Solo.far(MPZ.Solo.own, t) end)()", 8).split()
    check('... le meme plan recu d\'un autre joueur : les memes pieces aux memes places', r and r.startswith('OK|') and c[:2] == [str(n), '0'], (str(r)[:80], c))
    if r and r.startswith('OK|'): check('... la reponse dit la place des pieces', told(r).split('|')[2].split(',')[0].count('~') >= 1 and '~' in told(r), told(r)[:120])
    kOk = key[0]
    if r and r.startswith('OK|') and fx == 1:   # (at the same place again: refused, tried twice, and the zoo is shared)
        nR = lambda: open(os.path.join(D, 'out.log'), errors='replace').read().count('refuses a blueprint, tried once more')
        n0 = nR(); k, _ = tell('|'.join(a)); r2 = g.wait('REFUSED|BLUEPRINT', 60, k); settle(2); check('... encore, au meme endroit : refuse avec sa raison, apres deux essais', r2 and 'bObstructed' in r2 and nR() == n0 + 1 and alive(1), (r2, nR() - n0));
    g.send('UNDO|abc:%d~1' % kOk); settle(6); left = val(1, "(function() local _, n = MPZ.Solo.new(MPZ.Solo.a, MPZ.Solo.snap()) return n end)()", 6); check('... annule par cet autre joueur', left == '0', left)
if 'blueprint' in DO:
    for path, x, z in (('HAB_Cust_Afri_Hoofstock', -420, -250),):
        for fx, fz in ((0.6, 0.8), (1, 0), (0, -1)): blueprint(path, x, z, fx, fz)

if 'delete' in DO:
    k = len(g.got); act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); m = g.wait('PLACE|', 20, k); settle(2); a = val(1, 'MPZ.nLanPart'); has = "tostring((api.world.GetWorldAPIs().placement:GetPartResourceName(%s)))" % a
    nm = val(1, has); k = len(g.got); act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % a); d = g.wait('DELETE|', 20, k); settle(2); check('une piece demolie par l\'hote', m and d and val(1, has) == 'nil', (m, d))
    k, mine = tell('DELETE|%s~%s' % (a, nm)); r = g.wait('OK|DELETE', 15, k) or g.wait('REFUSED|DELETE', 1, k); check('... demolie au meme moment par l\'autre joueur : rien de refuse', r and told(r).startswith('OK|DELETE|already gone'), r)
    k = len(g.got); g.send('UNDO|%s~1' % mine); r = g.wait('OK|UNDO', 15, k) or g.wait('REFUSED|UNDO', 1, k); settle(3); check('... son Ctrl+Z la fait revenir ici aussi', r and val(1, has).lower() == nm.lower(), (r, val(1, has)))
    u = [x for x in g.got[k:] if x.startswith('UNDO|')]; check('... et l\'hote dit que sa demolition est annulee', name(d) and any(name(d) + '~1' in x for x in u), (name(d), u))
    act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % a); settle(3)

if 'copy' in DO:
    P = []
    for z in (-380, -404): act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=%d" % z); settle(2); P.append(val(1, 'MPZ.nLanPart'))
    lua(1, "MPZ.Solo.a = MPZ.Solo.snap() return 1", 4)
    for dx, dz in ((0, -48), (0, 48), (-25, 0), (25, 0), (-50, -50), (-50, 50)):   # (the place may be taken, or water)
        k = len(g.got)
        lua(1, "MPZ.sPartTest=nil MPZ.tPartTest={ids={%s},sMany='clone',bComposite=true,fn=function(o,i,W) local p=o:GetPosition() o:SetTransform(require('TransformQ').FromOrPos(o:GetQuaternion(),require('Vector3'):new(p:GetX()+%d,p:GetY(),p:GetZ()+%d)),{}) end} return dofile('%st_part.lua')" % (','.join(P), dx, dz, D), 4)
        t = time.time(); r = ''
        while time.time() - t < 25 and r in ('', 'nil', 'running'): g.pump(1); r = val(1, 'tostring(MPZ.sPartTest)')
        if 'refused' not in r: break
    m = g.wait('PARTS|', 10, k) if r == 'done' else None; settle(1); n = val(1, "(function() local _, n = MPZ.Solo.new(MPZ.Solo.a, MPZ.Solo.snap()) return n end)()", 6)
    check('deux batiments copies ensemble : le jeu tient, les deux copies sont dites avec leur nom', m and told(m).lower().count('fac_guest_toilet') == 2 and alive(1), (val(1, 'MPZ.sPartTest'), n, str(m)[:160]))
    undo()
    for p in P: act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % p); settle(2)

if 'fence' in DO:
    r = val(1, """(function() local W = api.world.GetWorldAPIs() local hb, H, n, nBad, s = W.habitatboundary, W.habitat, 0, 0, ''
      local function count(t) local r = {} for _, k in ipairs({ 'tPanels', 'tControlPosts', 'tAttachableProps', 'tRoofPillars', 'tRoofs' }) do local c = 0 for _ in pairs(type(t) == 'table' and t[k] or {}) do c = c + 1 end r[#r + 1] = c end return table.concat(r, '/') end
      for _, h in ipairs(H:GetHabitats() or {}) do local ok, t = pcall(function() return hb:GetBoundaryObjectsForHabitat(H:GetHabitatIDFromEntityID(h)) end)
        for o in pairs(ok and t and t.tPanels or {}) do n = n + 1 local a, _, b = MPZ.Coop.FenceSel(o) if b == nil then b = _ end a, b = count(a), count(b) if a ~= b then nBad = nBad + 1 s = a .. ' instead of ' .. b end break end end
      return n .. ' ' .. nBad .. ' ' .. s end)()""", 8)
    c = r.split(); check('clotures : la meme selection que la fonction du jeu, pour chaque habitat', len(c) >= 2 and c[0].isdigit() and int(c[0]) > 0 and c[1] == '0', r)

if 'overlap' in DO:
    # a path kept in hand while another player's path comes across it, then laid: the ground and the path must be what the others make of the two messages
    from path2_test import MSG
    from hand_test import grid, differ
    BOX = (80, -312, 122, -290); A, B = (87.47, -297.91, 105.47, -300.97), (96.26, -301.32, 114.26, -306.15)
    Y = "(function() local W, V = api.world.GetWorldAPIs(), require('Vector3') local _, d = W.voxelterrain:RayCastAll(V:new(%s, 500, %s), V:new(0, -1, 0), 1000) return 500 - tonumber(tostring(d)) end)()"
    pm = MSG.split('|'); pm[1] = '%s,%s,%s' % (A[0], val(1, Y % A[:2]), A[1]); pm[2] = '%s,%s,%s' % (A[2], val(1, Y % A[2:]), A[3]); first = '|'.join(pm)
    def both_paths(hold):
        k = len(g.got)
        if hold: lua(1, "MPZ.tPath={sMsg=[[%s]],x0=%s,z0=%s,x1=%s,z1=%s,nAct=1,nHold=%d} return dofile('%st_path2.lua')" % ((MSG,) + B + (hold, D)), 2)
        _, ka = tell(first); ra = g.wait('OK|PATH', 20, k) or g.wait('REFUSED|PATH', 1, k)
        m = g.wait('PATH|', 40, k); settle(5); return ka, ra, m, val(1, 'tostring(MPZ.sPath)'), grid(1, BOX)
    for off, w in ((('true', 'comme avant : '), ('nil', '')) if 'temoin' in sys.argv else (('nil', ''),)):   # (temoin: without the correction first)
        lua(1, "MPZ.bNoRefresh = %s return 1" % off, 2); before = grid(1, BOX)
        ka, ra, m, r, g1 = both_paths(400)
        check(w + 'un chemin tenu en main pendant que celui d\'un autre joueur arrive', ra and ra.startswith('OK') and m, (ra, str(m)[:80], r))
        if m:
            lua(1, "api.undo.Undo() return 1", 3); settle(4); g.send('UNDO|%s~1' % ka); settle(6); n = differ(before, grid(1, BOX)); check('... les deux annules : le sol d\'avant', n == 0, n)
            k, kb = tell(first); r1 = g.wait('OK|PATH', 20, k); settle(4); k, kc = tell(told(m)); r2 = g.wait('OK|PATH', 20, k); settle(6); g2 = grid(1, BOX)
            n = differ(g1, g2); check('... et l\'autre joueur, qui recoit l\'un puis l\'autre, a le meme sol et le meme chemin', r1 and r2 and n == 0, (n, r1, r2, [i for i, (x, y) in enumerate(zip(g1, g2)) if x != y][:12]))
            g.send('UNDO|%s~1,%s~1' % (kc, kb)); settle(6)
if 'twin' in DO:
    # an animal of this zoo described as a guest asks for it, then made from that text as a guest does (here beside the first one), with its genes and its age
    print('  ', val(1, 'MPZ.Twin.State()'))
    a = val(1, "(function() local r = {} for _, h in ipairs(api.world.GetWorldAPIs().habitat:GetHabitats() or {}) do for _, e in ipairs(api.world.GetWorldAPIs().habitat:GetAnimalsInHabitat(h) or {}) do r[#r + 1] = MPZ.GuidOf(e) end end return table.concat(r, ',') end)()").split(',')
    k = len(g.got); g.send('TWINQ|' + ','.join(a[:5])); r = g.wait('TWINA|', 15, k) or ''; D1 = [x for x in told(r).split('|')[1].split(';') if x] if r else []
    print('  ', r[:700]); check('les animaux du zoo sont decrits', len(D1) >= 1, (len(a), len(D1)))
    q = [x.split('~')[0] for x in D1]; k = len(g.got); f1 = fps(); g.send('GENEQ|' + ','.join(q)); r = g.wait('GENEA|', 40, k); f2 = fps(); G = {x.split('~')[0]: x.split('~') for x in told(r).split('|')[1].split(';')} if r else {}
    print('  ', 'images/s avant %.0f, pendant la recherche %.0f' % (f1, f2), val(1, 'MPZ.Twin.State()')); check('... et leurs genes trouves', len(G) >= 1, (r or '')[:300])
    check('... ceux de chacun', len(G) == len(D1), (len(G), len(D1)))
    for i, s0 in enumerate(x for x in D1 if x.split('~')[0] in G):
        g0 = s0.split('~')[0]; f0 = 'aaaaaaaa-0000-0000-0000-00000000000%d' % (i + 1); print('  ', s0.split('~')[4])
        lua(1, "MPZ.sTw=nil MPZ.Coop.AtTools(function() local e, s = MPZ.Twin.Make([[%s]]) MPZ.eTw = e MPZ.sTw = tostring(e) .. ' ' .. tostring(s) end) return 1" % s0.replace(g0, f0), 3)
        t = time.time(); r = ''
        while time.time() - t < 30 and r in ('', 'nil'): g.pump(1); r = val(1, 'tostring(MPZ.sTw)')
        ok = r.split(' ')[0].isdigit(); check('un jumeau est fabrique dans le jeu', ok, r)
        if ok:
            see = "(function() local A = api.world.GetWorldAPIs().animals local e = %s return table.concat({ tostring(MPZ.Twin.Shown(e)), string.format('%%.2f', (tonumber(tostring(A:GetAge(e))) or 0)), tostring(A:GetName(e)), tostring(A:GetSpecies(e)), tostring(A:GetGender(e)), string.format('%%.4f %%.4f', A:GetAppearanceColourValue(e), A:GetAppearancePatternValue(e)), MPZ.GuidOf(e) }, ';') end)()"
            orig = "(function() for _, e in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities() or {}) do if MPZ.GuidOf(e) == '%s' then return e end end end)()" % g0
            eo = val(1, 'tostring(%s)' % orig); before = val(1, see % 'MPZ.eTw'); print('   original', val(1, see % eo)); print('   jumeau  ', before)
            lua(1, "MPZ.Twin.Job({ g = '%s', sKind = 'write', sGenes = '%s', nAge = %s, t0 = api.time.GetTotalTimeUnscaled(), sTail = '%s' }) return 1" % (f0, G[g0][1], G[g0][2], G[g0][3]), 3)
            t = time.time()
            while time.time() - t < 45 and val(1, "tostring(MPZ.Twin.tDone['%s'])" % f0) != 'true': g.pump(1)
            x, y = val(1, see % eo).split(';'), val(1, see % 'MPZ.eTw').split(';'); print('   ensuite ', ';'.join(y), val(1, 'MPZ.Twin.State()'))
            check('... genes, nom, espece, sexe et couleurs de l\'original', x[0] == y[0] and x[2:6] == y[2:6], (x, y)); check('... et son age', abs(float(x[1]) - float(y[1])) < 0.1, (x[1], y[1])); check('... il porte le nom de l\'autre jeu', y[6] == f0, y[6])
            settle(6); check('... il vit : six secondes plus tard rien n\'a change', val(1, see % 'MPZ.eTw').split(';')[0] == x[0] and alive(1))
            lua(1, "local A = api.world.GetWorldAPIs().animals ;(MPZ.AnimalSync.tPrev['animals:RemoveAnimal'] or A.RemoveAnimal)(A, MPZ.eTw) return 1", 3); settle(2)
if 'give' in DO:
    # a guest brings animals from the hub: made here with their genes, paid once; then one that cannot be taken
    CASHV = "string.format('%d %d', math.floor(api.world.GetWorldAPIs().money:GetCash()), math.floor(api.world.GetWorldAPIs().money:GetConservationCredits()))"
    LIVE = "(function() local r = {} for _, e in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities() or {}) do r[#r + 1] = MPZ.GuidOf(e) end table.sort(r) return table.concat(r, ',') end)()"
    a = val(1, LIVE).split(','); k = len(g.got); g.send('TWINQ|' + ','.join(a[:5])); r = g.wait('TWINA|', 15, k); DS = [x for x in told(r).split('|')[1].split(';') if x]
    GN = ''.join(str(j * 5 % 4) for j in range(72)); T12 = '0102030405060708090a0b0c'
    def give(num, tag, genes=GN):
        n = [x.replace(x.split('~')[0], '%s-%d' % (tag, i), 1) for i, x in enumerate(DS)]; k = len(g.got)
        g.send('NEWA|%d|1|1|-1000|-3|%s|%s' % (num, ';'.join(n), ';'.join('%s-%d~%s~7200~%s' % (tag, i, genes, T12) for i in range(len(n))))); return k
    c0 = val(1, CASHV); k = give(1, 'brought'); r = g.wait('NEWX|1', 15, k); check('un joueur dont ce n\'est pas le tour : refuse', r is not None and val(1, LIVE).split(',') == a, r)
    g.send('HANDOFF|PLACING'); settle(1); t = time.time(); k = give(2, 'brought'); b = g.wait('NEWB|2', 30, k); r = g.wait('NEWC|2', 60, k) if b else None; dt = time.time() - t
    check('%d animaux ramenes par un invite : faits ici avec leurs genes' % len(DS), r is not None, (b, [x for x in g.got[k:] if x.startswith('NEW')])); print('   en %.0f s' % dt, val(1, 'MPZ.Twin.State()'))
    if r:
        new = [x.split('~')[1] for x in told(b).split('|')[2].split(';')]; l = val(1, LIVE).split(',')
        check('... ils sont la, et payes une fois', all(x in l for x in new) and len(l) == len(a) + len(DS), (len(a), len(l))); c1 = val(1, CASHV); print('   argent', c0, '->', c1)
        q = val(1, "(function() local r = {} for _, e in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities() or {}) do if MPZ.GuidOf(e) == '%s' then return MPZ.Twin.Shown(e) .. ' ' .. string.format('%%.2f', api.world.GetWorldAPIs().animals:GetAge(e)) end end end)()" % new[0]); check('... genes et age de l\'original', q[:24] == GN[:24] and q[36:60] == GN[36:60] and abs(float(q.split()[1]) - 2.0) < 0.1, q)
        k = len(g.got); give(2, 'brought'); r = g.wait('NEWC|2', 10, k); check('... dit deux fois : fait une seule fois', r is not None and len(val(1, LIVE).split(',')) == len(l), r)
        g.send('HANDOFF|PLACING'); settle(1); k = give(3, 'again', GN[:-1] + '9'); r = g.wait('NEWX|3', 15, k); check('... des genes absurdes : rien n\'est fait', r is not None and len(val(1, LIVE).split(',')) == len(l), r)
        k = give(4, 'left'); b = g.wait('NEWB|4', 20, k); g.send('NEWX|4'); r = g.wait('NEW', 15, len(g.got) - 1); settle(4); n = len(val(1, LIVE).split(',')); end = [x for x in g.got[k:] if x.startswith(('NEWX|4', 'NEWC|4'))]
        check('... l\'invite renonce en route : tout est repris, ou tout est fait', len(end) >= 1 and n == (len(l) if end[0].startswith('NEWX') else len(l) + len(DS)), (end, n, len(l)))
    g.send('HANDOFF|PLACED')
if 'soak' in DO:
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
                h = KIDS.get(o) or (o - 9100000 if o >= 9100000 else next(a for a, b in g.ids.items() if b == o)); s = Z[o][0]
                if what == 'move':
                    r = say('PARTS|' + '\x1d'.join(['MOVE', str(h), str(x), '2.25', str(z), '0', '0', '1', '0', '1', '0', '1']), None)
                    if r: T.add(r[0], [('M', o, x, z)]); mykeys.append(r[0])
                else:
                    r = say('DELETE|%d~%s' % (h, s), None)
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
if 'mixed' in DO:
    # a shoal that lives in an exhibit and in a habitat, carried there and back by another player (the messages the game's own tool sends)
    WX = "local W=api.world.GetWorldAPIs() local X,A=W.exhibits,W.animals "
    def fx(b): return "(function() %s %s end)()" % (WX, b)
    SP = 'Anemonefish_Clown'; g.pump(2); place = val(1, fx("return MPZ.SetSync.Key(W.facilities:GetAllExhibitEntityIDs()[1])"))
    H = val(1, fx("for _, h in ipairs(W.habitat:GetHabitats() or {}) do local ok, t = A:CanTransportToEntity(false, h) if ok and #(W.habitat:GetAnimalsInHabitat(h) or {}) > 0 then return MPZ.SetSync.Key(h) .. '~n' .. tostring(t) end end"))
    lua(1, WX + "local x = MPZ.SetSync.Find('%s') local sId, sNew for _, t in ipairs(W.scenery:GetPartSwapperUIData(x)) do if t.nUISortOrder == 1 then sId = t.sPartIndentifierName sNew = t.tOptions[2].sPrefabName end end local m = W.ModeHelperComponent:GetCurrentMode(require('Editors.Shared.BaseEditMode').GetModeHelperEntity()) m:RequestSceneryPartEdit(W.scenery_puppets:EntityIDToPlacementID(x), function(o) W.scenery:SetPartSwapperSelectedPrefab(o, sId, sNew) end) return 1" % place, 5); g.pump(6)
    lua(1, WX + "X:SetExhibitInteriorSpecies(MPZ.SetSync.Find('%s'), '%s') return 1" % (place, SP), 5); g.pump(4); lua(1, WX + "return tostring(X:AddColonyAnimalToExhibit(MPZ.SetSync.Find('%s'), '%s'))" % (place, SP), 5); g.pump(4)
    LE = fx("local r = {} for q in pairs(MPZ.Exhibit.List()) do r[#r + 1] = q end table.sort(r) return table.concat(r, ',')")
    LA = fx("local r = {} for _, e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do r[#r + 1] = MPZ.GuidOf(e) end return table.concat(r, ',')")
    LH = fx("local r = {} for _, h in ipairs(W.habitat:GetHabitats() or {}) do for _, e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do r[#r + 1] = MPZ.GuidOf(e) end end return table.concat(r, ',')")
    u = str(val(1, LE)).split(',')[-1]; check('un poisson dans le vivarium en eau', len(u) == 36, (place, H, u))
    if len(u) == 36:
        k, _ = tell('ANIMAL|exhibits|AttemptToSendToTradeCentre|%s|' % u); g.wait('OK|ANIMAL', 15, k); k, _ = tell('ANIMAL|animals|AttemptRequestToTransportAnimalToTarget|%s|k%s' % (u, H)); r = g.wait('OK|ANIMAL', 30, k); t = time.time()
        while time.time() - t < 90 and u not in str(val(1, LH)): g.pump(3)
        check('porte dans un enclos par un autre joueur : il y est, une seule fois', r is not None and u in str(val(1, LH)) and str(val(1, LA)).count(u) == 1 and u not in str(val(1, LE)), (r, val(1, LE), val(1, LH)))
        for m in ('SET|exhibits|SetExhibitInteriorSpecies|%s|s%s' % (place, SP), 'ANIMAL|animals|AttemptToSendToTradeCentre|%s|' % u, 'SET|exhibits|TeleportExhibitAnimal|%s|s%s' % (place, u)): tell(m); g.pump(0.5)
        g.pump(6); check('... et rapporte dans le vivarium : il y est, plus dans l\'enclos', u in str(val(1, LE)) and u not in str(val(1, LA)), (val(1, LE), val(1, LA)))
if 'exgive' in DO:
    # a guest brings animals of an exhibit from the hub: made here with their genes, their colour, their age and how long they live; paid once
    import struct
    WX = "local W=api.world.GetWorldAPIs() local X=W.exhibits "
    def fx(b): return "(function() %s %s end)()" % (WX, b)
    def raw(*v): return struct.pack('<%df' % len(v), *v).hex()
    sp = val(1, fx("for _, x in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do local r = {} for _, v in pairs(X:GetAnimalDatabaseEntries() or {}) do if not X:IsColonySpecies(v.sSpecies) and X:ExhibitTypeSupportsSpecies(X:GetExhibitType(x), v.sSpecies) then r[#r + 1] = v.sSpecies end end table.sort(r) X:SetExhibitInteriorSpecies(x, r[1]) return r[1] .. ' ' .. tostring(MPZ.SetSync.Key(x)) end")); g.pump(6)
    sp, place = sp.split(' ', 1) if ' ' in str(sp) else ('?', '?'); print('   vivarium', place, sp)
    lua(1, WX + "for _, x in pairs(W.facilities:GetAllExhibitEntityIDs()) do local m = W.ModeHelperComponent:GetCurrentMode(require('Editors.Shared.BaseEditMode').GetModeHelperEntity()) m:RequestUndoOperation(function(clh) return require('Components.UI.ExhibitInfoPopUp')._AddRequiredRestingPoints(clh, x, '%s', W, 4) end) end return 1" % sp, 5); g.pump(6)
    lua(1, WX + "for _, x in pairs(W.facilities:GetAllExhibitEntityIDs()) do return tostring(X:AddAnimalToExhibit(x,'%s',true)) end" % sp, 5); g.pump(3)
    LX = fx("local r = {} for q, a in pairs(MPZ.Exhibit.List()) do r[#r + 1] = q end table.sort(r) return table.concat(r, ',')")
    SEE = "local a = MPZ.Exhibit.List()['%s'] if not a then return 'nil' end local d = X:GetExhibitAnimalData(a.e) return MPZ.Twin.Shown(a.e) .. string.format(' %%.4f %%.1f %%.1f %%s %%s', X:GetExhibitAnimalColourValue(a.e), d.AgeInSeconds, d.DeathAgeInYears * 3600, d.GenderString, tostring(X:GetExhibitAnimalName(a.e)))"
    def see(q): return val(1, fx(SEE % q)).split(' ')
    l0 = [x for x in (val(1, LX) or '').split(',') if x]; check('un animal du vivarium de l\'hote', len(l0) == 1, l0)
    lua(1, "MPZ.Twin.tEx = MPZ.Exhibit.List() local r = {} for q, a in pairs(MPZ.Twin.tEx) do r[a.e] = a end MPZ.Twin.tEx = r return 1", 3); k = len(g.got); g.send('GENEQ|' + l0[0]); r = g.wait('GENEA|', 60, k); r = told(r) if r else ''; a = r.split('|')[-1].split('~') if '~' in r else []; v = see(l0[0])
    check('ses genes, sa couleur et sa duree de vie sont lus pour un invite', len(a) == 4 and a[1][:24] == v[0][:24] and a[1][36:60] == v[0][36:60] and abs(struct.unpack('<3f', bytes.fromhex(a[3]))[2] - float(v[1])) < 1e-3 and abs(struct.unpack('<3f', bytes.fromhex(a[3]))[1] - float(v[3])) < 60, (a, v)); print('   ', a, v)
    GN = ''.join(str(j * 5 % 4) for j in range(72)); T12 = raw(0.25, 40000.0, 0.875); MONEY = "string.format('%d %d', math.floor(api.world.GetWorldAPIs().money:GetCash()), math.floor(api.world.GetWorldAPIs().money:GetConservationCredits()))"
    def givex(num, n, tail=T12): g.send('NEWA|%d|1|1|-1000|-3|%s|%s' % (num, ';'.join('ex%d-%d~%s~%s~%d~0~Nom %d' % (num, i, place, sp, i % 2, i) for i in range(n)), ';'.join('ex%d-%d~%s~7200~%s' % (num, i, GN, tail) for i in range(n))))
    c0 = val(1, MONEY); g.send('HANDOFF|PLACING'); settle(1); k = len(g.got); t = time.time(); givex(21, 2); b = g.wait('NEWB|21', 30, k); r = g.wait('NEWC|21', 90, k) if b else None
    check('deux animaux de vivarium ramenes par un invite : faits ici', r is not None, [x for x in g.got[k:] if x.startswith('NEW')]); print('   en %.0f s' % (time.time() - t), val(1, 'MPZ.Twin.State()'), c0, '->', val(1, MONEY))
    if r:
        new = [x.split('~')[1] for x in told(b).split('|')[2].split(';')]; v = [see(q) for q in new]; print('   ', v)
        check('... genes, couleur, age et duree de vie de l\'original', all(x[0][:24] == GN[:24] and x[0][36:60] == GN[36:60] and x[1] == '0.8750' and abs(float(x[2]) - 7200) < 60 and abs(float(x[3]) - 40000) < 120 for x in v) and v[0][4] == 'Male' and v[1][4] == 'Female', v)
        settle(8); w = [see(q) for q in new]; check('... ils vivent : huit secondes plus tard rien n\'a change, sauf l\'age', all(x[:2] == y[:2] and float(y[2]) > float(x[2]) for x, y in zip(v, w)) and alive(1), (v, w))
        g.send('HANDOFF|PLACING'); settle(1); k = len(g.got); l = val(1, LX); givex(22, 5); r = g.wait('NEWX|22', 60, k); settle(4); check('... plus de place pour tous : rien ne reste', r is not None and val(1, LX) == l, (l, val(1, LX)))
    g.send('HANDOFF|PLACED')
if 'mend' in DO:
    # the parts told one by one: what a guest that lacks them would get, built here a second time higher up, must look like the original
    f0 = fps(); k = len(g.got); t = time.time(); g.send('MENDQ|'); r = g.wait('MENDL|', 20, k); dt = time.time() - t; b = told(r or '|||').split('|'); names = b[2].split(';'); LIST = [x.split(',') for x in b[3].split(';') if x]
    n = int(val(1, "(function() local n = 0 for id = 1, 30000 do if api.world.GetWorldAPIs().placement:GetPartResourceName(id) then n = n + 1 end end return n end)()"))
    check('l\'hote dit tous ses objets', len(LIST) > 1000 and len(LIST) <= n, (len(LIST), n)); print('   %d objets sur %d, %d Ko, en %.1f s ; images/s avant %.0f' % (len(LIST), n, len(r or '') // 1024, dt, f0))
    seen = {}
    for x in LIST: seen.setdefault(names[int(x[1]) - 1], x)
    pick = [x for s, x in seen.items() if not s.startswith('FAC')][:60]; k = len(g.got); g.send('MENDW|%s|' % ','.join(x[0] for x in pick)); g.pump(6)
    items = [i for m in g.got[k:] if m.startswith('PARTS|') for i in told(m)[6:].split('\x1e')]; no = [m for m in g.got[k:] if m.startswith('MENDX')]
    check('... et decrit ceux qu\'on lui demande, un de chaque sorte', len(items) >= len(pick) * 0.7 and len(items) > 5, (len(items), len(pick), no)); print('   %d sortes, %d decrites' % (len(pick), len(items)), no[:1])
    if g.keep: open(os.path.join(HERE, 'logs', 'solo_parts.txt'), 'w', encoding='utf8', newline='\n').write(b[2] + '\n' + b[3] + '\n' + '\x1e'.join(items))
    DESC = "(function() local ok, s, w = pcall(MPZ.Mend.Describe, %s, false, { tMemo = {}, [%s] = true }) return tostring(ok and s or w or s) end)()"
    same = made = 0; odd = []
    for i in range(0, len(items), 10):
        sent = []
        for j, it in enumerate(items[i:i + 10]):
            q = it.split('\x1d'); q[1] = str(950000 + i + j); q[4] = '%.6f' % (float(q[4]) + 60)
            if q[-1].startswith('T') and 'G' in q[-1]: q = q[:-1]
            sent.append((it, q))
        for part in ([sent] if len(sent) > 1 else []) + [[x] for x in sent]:
            k, _ = tell('PARTS|' + '\x1e'.join('\x1d'.join(q) for _, q in part)); a = g.wait('OK|PARTS', 15, k) or g.wait('REFUSED|PARTS', 0.5, k) or g.wait('ERROR|PARTS', 0.5, k)
            if a and told(a).startswith('OK|PARTS|'):
                ids = dict(x.split(':') for x in told(a).split('|')[2].split(','))
                for it, q in part:
                    made += 1; d = val(1, DESC % ((ids[q[1]],) * 2)).split('\x1d'); w = it.split('\x1d')
                    near = lambda u, v: abs(float(u) - float(v)) < 0.002
                    ok = len(d) > 12 and d[2] == w[2] and near(d[3], w[3]) and near(d[5], w[5]) and all(near(d[n], w[n]) for n in range(6, 13)) and (d[14] if len(d) > 14 else '') == (w[14] if len(w) > 14 else '')
                    same += ok
                    if not ok: odd.append((w[2:15], d[2:15]))
                if len(part) > 1: break
            elif len(part) == 1: odd.append((part[0][0].split('\x1d')[2], a))
    check('... refaits ici d\'apres ces mots : meme objet, meme sens, meme taille, memes couleurs', made > 5 and same >= made * 0.95, odd[:3]); print('   %d refaits, %d pareils' % (made, same), [str(x)[:200] for x in odd[:4]])
    print('  ', val(1, 'MPZ.Mend.State()'))
if 'own' in DO:
    # Ctrl+Z of the host when the other player built something since: its own comes off, the other's stays (ownundo.lua)
    ALOE = 'Plant_Candelabra_Aloe_Medium_01'; HAS = "tostring((api.world.GetWorldAPIs().placement:GetPartResourceName(%s)))"; POS = "(function() local W = api.world.GetWorldAPIs() local p = W.transform:CalculateWorldPosition(W.scenery_puppets:PlacementIDToEntityID(%s)) return string.format('%%.1f %%.1f', p:GetX(), p:GetZ()) end)()"
    def ctrl(w): k = len(g.got); lua(1, 'api.undo.%s() return 1' % w, 3); settle(4); return [told(x) for x in g.got[k:] if x.startswith(('UNDO|', 'REDO|', 'DELETE|', 'PARTS|', 'RESYNC'))]
    def theirs(n): k, _ = tell('PARTS|' + '\x1d'.join(['PLACE', str(970000 + n), ALOE, str(24 + 2 * n), '2.25', '-410', '0', '0', '1', '0', '1', '0', '1'])); r = g.wait('OK|PARTS', 15, k) or g.wait('REFUSED|PARTS', 1, k); settle(1); return told(r).split(':')[-1] if r and ':' in r else '0'
    CASH = 'api.world.GetWorldAPIs().money:GetCash()'; REDO = 'tostring(api.undo.CanRedo())'; SCALE = "(function() local d = api.world.GetWorldAPIs().scenery:GetPartScaleData(%s) return string.format('%%.2f', d and d.nScale or 0) end)()"; m0 = val(1, CASH)
    act(1, "sOp='PLACE',sName='%s',x=20,y=2.25,z=-410" % ALOE); settle(2); a = val(1, 'MPZ.nLanPart'); m1 = val(1, CASH); b = theirs(0); m2 = val(1, CASH)
    r = ctrl('Undo'); print('   argent : avant %s, pose %s, pose de l\'autre %s, repris %s ; Refaire possible %s' % (m0, m1, m2, val(1, CASH), val(1, REDO))); check('le bouton Refaire n\'est pas grise', val(1, REDO) == 'true') ; check('un autre joueur a pose un objet depuis : Ctrl+Z retire le mien', val(1, HAS % a) == 'nil' and val(1, HAS % b) == ALOE and any(x.startswith('DELETE|') for x in r), (a, b, r, val(1, HAS % a), val(1, HAS % b)))
    r = ctrl('Redo'); check('... Ctrl+Y le remet', val(1, HAS % a) == ALOE and val(1, HAS % b) == ALOE and any(x.startswith('UNDO|') for x in r), r); r = ctrl('Redo'); check('... Ctrl+Y encore : rien', val(1, HAS % a) == ALOE and not r, r)
    p0 = val(1, POS % a); act(1, "sOp='MOVE',x=20,y=2.25,z=-416", 'MPZ.nLanPart=%s' % a); settle(2); p1 = val(1, POS % a); c = theirs(1); r = ctrl('Undo'); check('un deplacement est repris de meme', p1 != p0 and val(1, POS % a) == p0 and val(1, HAS % c) == ALOE, (p0, p1, val(1, POS % a), r))
    s0 = val(1, SCALE % a); x, z = p0.split(); act(1, "sOp='MOVE',x=%s,y=2.25,z=%s,nScale=1.3" % (x, z), 'MPZ.nLanPart=%s' % a); settle(2); s1 = val(1, SCALE % a); theirs(3); r = ctrl('Undo'); check('une taille changee revient', s1 != s0 and val(1, SCALE % a) == s0, (s0, s1, val(1, SCALE % a), r))
    FLEX = "(function() local W=api.world.GetWorldAPIs() local set=W.scenery:CreateBuildingPartSet() set:Add(%s) local r={} for k,t in pairs(W.scenery_flexicolour:GetFlexiColourForPartSet(set)) do for _,u in pairs(t) do if not u.bIsPattern and u.vColour then r[#r+1]=string.format('%%s=%%.2f,%%.2f,%%.2f',tostring(k),u.vColour:GetX(),u.vColour:GetY(),u.vColour:GetZ()) break end end end table.sort(r) return table.concat(r,' ') end)()"
    act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); settle(2); q = val(1, 'MPZ.nLanPart'); f0 = val(1, FLEX % q); tag = f0.split('=')[0]
    lua(1, "MPZ.tPartTest={ids={%s},fn=function(o,i,W) o:SetColour('%s',require('Vector3'):new(0.8,0.1,0.1)) end} return dofile('%st_part.lua')" % (q, tag, D), 4); settle(4); f1 = val(1, FLEX % q); theirs(4); r = ctrl('Undo'); check('une couleur est reprise de meme', f1 != f0 and val(1, FLEX % q) == f0 and any(x.startswith('PARTS|MOVE') for x in r), (f0[:120], f1[:120], val(1, FLEX % q)[:120], [x[:80] for x in r]))
    act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % a); settle(2); d = theirs(2); n = val(1, "(function() local n = 0 for id = 1, 30000 do if api.world.GetWorldAPIs().placement:GetPartResourceName(id) == '%s' then n = n + 1 end end return n end)()" % ALOE); r = ctrl('Undo')
    n2 = val(1, "(function() local n = 0 for id = 1, 30000 do if api.world.GetWorldAPIs().placement:GetPartResourceName(id) == '%s' then n = n + 1 end end return n end)()" % ALOE); new = [x.split('\x1d')[1] for x in r if x.startswith('PARTS|PLACE')]; check('... une demolition aussi : l\'objet est refait a sa place', int(n2) == int(n) + 1 and new and val(1, POS % new[0]) == p0 and val(1, HAS % d) == ALOE, (n, n2, r))
    r = ctrl('Undo'); time.sleep(1.5); N = "(function() local n = 0 for id = 1, 30000 do if api.world.GetWorldAPIs().placement:GetPartResourceName(id) == '%s' then n = n + 1 end end return n end)()" % ALOE; h = val(1, 'tostring(MPZ.OwnUndo.nWarned)')
    while h == 'nil' and r: r = ctrl('Undo'); time.sleep(1); h = val(1, 'tostring(MPZ.OwnUndo.nWarned)')
    n1 = val(1, N); r2 = ctrl('Undo'); check('plus rien a moi : prevenu, puis appuyer encore n\'enleve que la derniere action de l\'autre', h != 'nil' and int(val(1, N)) == int(n1) - 1 and val(1, HAS % d) == 'nil' and val(1, HAS % c) == ALOE, (h, n1, val(1, N), r, r2)); print('  ', val(1, 'MPZ.OwnUndo.State()'), r, r2); check('le zoo n\'est pas renvoye, aucune erreur', val(1, SYNCS) == n0 and errors() == e0, (val(1, SYNCS), errors()))
if 'cash' in DO:
    # in a zoo where money counts and a demolition gives back three quarters of the price (most careers): the game's Ctrl+Z gives back the whole price, one of this player's own that another player built over gives back what a demolition does
    MON = 'string.format("%.2f", api.world.GetWorldAPIs().money:GetCash())'; F = 'FAC_Guest_Toilet'
    val(1, "(function() local m = api.world.GetWorldAPIs().money m:SetUnlimitedCash(false) m:SetRefundMultiplier(0.75) MPZ.SoloC = nil return 1 end)()")
    def undo(own): k = len(g.got); lua(1, 'MPZ.bNoOwnUndo = %s api.undo.Undo() MPZ.bNoOwnUndo = nil return 1' % ('nil' if own else 'true'), 3); settle(4)
    def other(n): k, _ = tell('PARTS|' + '\x1d'.join(['PLACE', str(980000 + n), 'Plant_Candelabra_Aloe_Medium_01', str(24 + 2 * n), '2.25', '-430', '0', '0', '1', '0', '1', '0', '1'])); g.wait('OK|PARTS', 15, k); settle(1)
    def cash(): return float(val(1, MON))
    def run(name, fn):
        a0 = cash(); time.sleep(4); a1 = cash(); fn(); a2 = cash(); undo(False); a3 = cash(); fn(); a4 = cash(); other(run.n); run.n += 1; b1 = cash(); undo(True); b2 = cash(); print('   %s : derive en 4 s %.2f ; action %.2f, annulee par le jeu %.2f ; action %.2f, reprise a part %.2f' % (name, a1 - a0, a2 - a1, a3 - a2, a4 - a3, b2 - b1)); return a3 - a2, b2 - b1
    run.n = 0
    d1 = run('pose', lambda: (act(1, "sOp='PLACE',sName='%s',x=20,y=2.25,z=-350" % F), settle(2)))
    act(1, "sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',x=20,y=2.25,z=-440"); settle(2); q = val(1, 'MPZ.nLanPart')
    d2 = run('demolition', lambda: (act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % q), settle(2)))
    check('Ctrl+Z a part d\'un batiment rend l\'argent d\'une demolition', d1[0] > 1e5 and d1[1] > 0.7 * d1[0], (d1, d2))
    lua(1, 'MPZ.bNoOwnUndo = nil return 1', 2); val(1, "(function() local m = api.world.GetWorldAPIs().money m:SetUnlimitedCash(true) return 1 end)()")
if 'ride' in DO:
    # a track that came out otherwise in the other game: it is told whole, and only what differs is changed (trackmsg.lua, M.Fix)
    PR = "(function() local e = MPZ.SetSync.RideAt('%s') return MPZ.TrackMsg.Print(api.track.GetTrackHolder(e)) end)()"; ENDS = "(function() local t = api.track.GetFreeEnds(api.track.GetTrackHolder(MPZ.SetSync.RideAt('%s'))) local n = 0 for _ in pairs(type(t) == 'table' and t or {}) do n = n + 1 end return n end)()"
    k = len(g.got)
    for x, z in ((-420, -250), (-420, -400), (330, -250), (250, -420)):
        lua(1, "MPZ.tRide={sType='Steam_Train',x=%d,z=%d,bLoop=true} return dofile('%st_ride.lua')" % (x, z, D), 4); t = time.time()
        while time.time() - t < 90 and (val(1, 'MPZ.sRide') or 'running') == 'running': g.pump(1)
        if val(1, 'MPZ.sRide').startswith('DONE'): break
    check('un manege en boucle est pose', val(1, 'MPZ.sRide').startswith('DONE'), val(1, 'MPZ.sRide')); p = g.wait('RPRINT|', 30, k); settle(3); p = [x for x in g.got[k:] if x.startswith('RPRINT|')]; p = told(p[-1]) if p else ''; RK = p.split('|')[1] if p else ''; print('  ', p)
    k = len(g.got); g.send('REFUSED|RPRINT|the track is not the same here|' + RK); f = g.wait('RFIX|', 20, k); f = told(f) if f else ''; b = f.split('|'); check('l\'autre joueur a une autre voie : l\'hote la dit en entier', len(b) == 6 and b[3] == p.split('|')[2] and not [x for x in g.got[k:] if x.startswith('RESYNC')], (f[:200], p)); pieces = b[2].split(';') if len(b) == 6 else []; print('   %d morceaux, %d octets' % (len(pieces), len(f)))
    g.send('OK|RFIX'); free = [i for i, x in enumerate(pieces) if x[0] != 'T']; p0 = val(1, PR % RK); short = lambda x: x.rsplit('!', 2)[0] + '!!'
    def fix(name, op, n):
        k, _ = tell('TRACK|%s|%s' % (RK, op)); r = g.wait('OK|TRACK', 30, k) or g.wait('REFUSED|TRACK', 1, k); settle(3); p1 = val(1, PR % RK); e1 = val(1, ENDS % RK)
        k, _ = tell(f); q = g.wait('OK|RFIX', 40, k) or g.wait('REFUSED|RFIX', 1, k) or g.wait('ERROR|RFIX', 1, k); settle(3); w = val(1, 'MPZ.TrackMsg.sFixed'), val(1, ENDS % RK)
        check(name, r and r.startswith('OK') and p1 != p0 and q and q.startswith('OK') and val(1, PR % RK) == p0 and w == (n, E0), (r, q, p0, p1, val(1, PR % RK), w, e1, E0))
    if len(free) > 4:
        E0 = val(1, ENDS % RK); m = free[len(free) // 2]
        print('  ', val(1, "(function() local K, r = api.track, {} local w = K.CreateSelectionOfWholeTrack(K.GetTrackHolder(MPZ.SetSync.RideAt('%s'))) local o = MPZ.TrackMsg.One(w, 3) local at, id = {}, function(s, i) return MPZ.TrackMsg.Sign(MPZ.TrackMsg.Piece(s, i, true)) end for i = 1, w:GetLength() do at[id(w, i)] = i end for _, s in ipairs({ o, K.ReverseSelection(o) }) do for _, t in ipairs({ { 0, 2 }, { -2, 2 }, { 2, 2 }, { -2, 0 }, { 0, -2 } }) do local ok, x = pcall(K.NewSelection, s, t[1], t[2]) local q = {} if ok and x then for i = 1, x:GetLength() do q[#q + 1] = tostring(at[id(x, i)]) end end r[#r + 1] = t[1] .. ',' .. t[2] .. '=' .. table.concat(q, '-') end end return table.concat(r, ' ') end)()" % RK))
        fix('un morceau manque : refait a sa place, lui seul', 'D~0~' + short(pieces[m]), '0/1'); fix('... trois morceaux de suite', 'D~0~' + ';'.join(short(pieces[i]) for i in free[1:4]), '0/3')
        # this player has the track editor open on it, the next piece in hand, when the repair arrives
        ed = lambda x: lua(1, "MPZ.tEd={s='%s'} return dofile('%st_editor.lua')" % (x, D), 5)[0]
        k, _ = tell('TRACK|%s|D~0~%s' % (RK, short(pieces[m]))); g.wait('OK|TRACK', 30, k); settle(2); ed('open'); t = time.time(); ed0 = ''
        while time.time() - t < 12 and not ed0.startswith('open preview=true'): settle(1); ed0 = ed('state')
        lua(1, "MPZ.nAskPrev = 0 MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function() local B = { require('Editors.Shared.BaseUIMode'), require('Editors.Shared.BaseEditMode') } for _ = 1, 900 do for _, b in ipairs(B) do pcall(function() local d = rawget(api.world.GetWorldAPIs().ModeHelperComponent:GetCurrentMode(b.GetModeHelperEntity()), 'tActiveData') if d and rawget(d, 'changelist') then d.bEditValuesDirty = true MPZ.nAskPrev = MPZ.nAskPrev + 1 end end) end if api.task.YieldFrame() then return end end end) return 1", 4)
        t = time.time(); k, _ = tell(f); q = g.wait('OK|RFIX', 25, k) or g.wait('REFUSED|RFIX', 1, k); t = time.time() - t; settle(2); e1 = ed('state')
        check('... son editeur de voie ouvert, une piece en main : ferme sans attendre, la voie est reparee', ed0.startswith('open preview=true') and q and q.startswith('OK') and t < 8 and e1.startswith('closed') and val(1, PR % RK) == p0, ('%.1f s' % t, ed0[:60], q, e1[:60], val(1, PR % RK), p0))
        c = pieces[m].rsplit('!', 1); tag = c[1].split('=')[0] or 'Primary'; k, _ = tell('RIDECOL|%s|S|%s|0.9,0.1,0.1|%s' % (RK, tag, short(pieces[m]))); g.wait('OK|RIDECOL', 15, k); settle(2); k, _ = tell(f); q = g.wait('OK|RFIX', 40, k) or g.wait('REFUSED|RFIX', 1, k); settle(2); check('... une couleur', q and q.startswith('OK') and val(1, PR % RK) == p0, (q, tag))
    k = len(g.got); lua(1, 'MPZ.bNoOwnUndo = true api.undo.Undo() return 1', 3); r = g.wait('RPRINT|', 30, k); check('annuler un manege repare : les voies sont comparees de nouveau', r is not None, [x[:80] for x in g.got[k:]]); lua(1, 'MPZ.bNoOwnUndo = nil return 1', 2)
    check('le jeu tient, le zoo n\'est pas renvoye', val(1, SYNCS) == n0, (n0, val(1, SYNCS)))
if 'old' in DO:
    # the host takes back something it built before this guest loaded the zoo: the guest has nothing to undo, its parts are compared
    if g.keep: g.keep.close(); g.keep = None   # (the zoo sent again below is not the one to keep)
    k = len(g.got); act(1, "sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',x=20,y=2.25,z=-404"); m = g.wait('PLACE|', 20, k); settle(2); a = val(1, 'MPZ.nLanPart'); k = len(g.got)
    lua(1, "MPZ.Link.Resync() return 1", 3); r = g.wait('FILE|END', 60, k); settle(8); n0 = val(1, SYNCS); check('le zoo est envoye de nouveau', m and r, (m, r)); wait(1, "MPZ.Link.State()", 'state=idle session=true', 60, g)
    k = len(g.got); lua(1, "api.undo.Undo() return 1", 3); u = g.wait('UNDO|', 15, k); u and g.send('REFUSED|UNDO|' + told(u)[5:]); r = g.wait('MENDN', 10, k); settle(22)
    check('... Ctrl+Z de l\'hote sur ce qui a ete fait avant : l\'invite compare ses objets', u and r and val(1, 'tostring((api.world.GetWorldAPIs().placement:GetPartResourceName(%s)))' % a) == 'nil', (u, r)); check('... sans que le zoo reparte', not [x for x in g.got[k:] if x.startswith('RESYNC')] and val(1, SYNCS) == n0, [x[:80] for x in g.got[k:]])
for f in filter(None, os.environ.get('SOLO_EXTRA', '').split(';')): exec(compile(open(f, encoding='utf8').read(), f, 'exec'))   # (one more thing to look at in the same game)
settle(3); check('le zoo n\'a jamais ete renvoye, aucune erreur', val(1, SYNCS) == n0 and errors() == e0, (n0, val(1, SYNCS), e0, errors()))
check('le jeu tient', alive(1)); g.close()
n = sum(1 for r in RES if r[1]); print('%d / %d reussis' % (n, len(RES))); sys.exit(0 if n == len(RES) else 1)
