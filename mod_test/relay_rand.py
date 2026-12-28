"""Two games on one PC, one after the other. First the game is the host: it builds, digs, lays paths and undoes at random for RELAY_MIN minutes
(5 when not said; RELAY_SEED) with a second player played by the script, and all it says is written down, with what its zoo is at the end.
Then the game is the guest of a script that says the same things again at the same pace: its zoo must be the same.
Run by  solo_test.py record relay  then  guest_test.py relay,  in their names. Not to be started alone."""
import json, random
from path2_test import MSG, line, diff
from hand_test import grid, differ
R_FILE = os.path.join(HERE, 'logs', 'relay.json')
ALL_PARTS = "(function() local W, r = api.world.GetWorldAPIs(), {} for id = 1, 40000 do local s = W.placement:GetPartResourceName(id) if s then local ok, p = pcall(function() return W.transform:CalculateWorldPosition(W.scenery_puppets:PlacementIDToEntityID(id)) end) if ok and p and p:GetX() > 70 and p:GetX() < 250 and p:GetZ() > -445 and p:GetZ() < -270 then r[#r + 1] = string.format('%s %.1f %.1f %.1f', s:lower(), p:GetX(), p:GetY(), p:GetZ()) end end end table.sort(r) return table.concat(r, ';') end)()"
def state():
    s = {'parts': str(val(1, ALL_PARTS, 10)).split(';'), 'grid': {}, 'line': {}}
    for x in (100, 140, 180, 220): s['grid'][str(x)] = grid(1, (x - 18, -430, x + 18, -290), 3.0)
    for x in (90, 120, 150, 200, 230): s['line'][str(x)] = line(1, x, -435, x, -285)
    return s
def compare(a, b):
    bad = []; pa, pb = list(a['parts']), list(b['parts'])
    for x in list(pa):
        if x in pb: pa.remove(x); pb.remove(x)
    near = lambda x, l: next((y for y in l if y.split(' ')[0] == x.split(' ')[0] and all(abs(float(u) - float(v)) < 0.16 for u, v in zip(x.split(' ')[1:], y.split(' ')[1:]))), None)
    for x in list(pa):
        y = near(x, pb)
        if y: pa.remove(x); pb.remove(y)
    if pa or pb: bad.append('objets : hote %s | invite %s' % (pa[:6], pb[:6]))
    for x in a['grid']:
        g = (a['grid'][x], b['grid'][x]); k = differ(*g)
        if k: bad.append('%d cases de chemin vers x=%s : %s' % (k, x, [(i, u, v) for i, (u, v) in enumerate(zip(*g)) if differ([u], [v])][:4]))
    for x in a['line']:
        k, m = diff(a['line'][x], b['line'][x])
        if k: bad.append('%d points de sol a x=%s, jusqu\'a %.2f m' % (k, x, m))
    return bad
def calm():
    t = time.time(); n = 0
    while time.time() - t < 60 and n < 3: g.pump(1.5); n = n + 1 if val(1, "tostring(MPZ.Coop.bBusy or api.undo.IsBusy() or false)..tostring(api.undo.IsPreviewingChangeList())") == 'falsefalse' else 0
if 'record' in sys.argv:
    seed = int(os.environ.get('RELAY_SEED') or time.time()) % 100000; rnd = random.Random(seed); print('   graine', seed, flush=True)
    SPOTS = [(x, z) for x in (100, 140, 180, 220) for z in (-420, -380, -340, -300)]; PLAY = []; T0 = time.time(); KIDS = {}; MINE = []; nAct = 0
    old_on, old_send = g.on, g.send
    def on(f):
        a = f.split('|')
        if a[0] not in ('KA', 'SIM', 'ANIM', 'APOS', 'RATING', 'DRIFT', 'OK', 'PONG', 'LOBBY', 'RESYNC', 'FILE', 'HANDOFF', 'CHAT', 'GUESTS', 'SKY', 'LOANS', 'NAMES'): PLAY.append([time.time() - T0, f])
        if a[0] == 'PLACE': g.got.append(f); g.send('OK|PLACE|%s|%d' % (a[1], 9100000 + int(a[1])))   # (one kind of number for all)
        else: old_on(f)
    g.on = on
    def ground(x, z): return "MPZ.tStroke={x=%.2f,y=2.2,z=%.2f,n=%d,nStep=0.8,nRadius=4,nStrength=%.2f} return dofile('%st_stroke.lua')" % (x, z, rnd.randint(5, 25), rnd.choice((0.3, -0.3)), D)
    COUNT = {}
    while time.time() - T0 < 60 * float(os.environ.get('RELAY_MIN') or 5):
        nAct += 1; x, z = rnd.choice(SPOTS); x += rnd.uniform(-6, 6); z += rnd.uniform(-6, 6); k = rnd.random()
        if rnd.random() < 0.7:
            if k < 0.28: w, s = 'objets', "MPZ.tGroup={sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=%d,x=%.2f,y=2.25,z=%.2f} return dofile('%st_group.lua')" % (rnd.randint(1, 8), x, z, D)
            elif k < 0.38: w, s = 'deplacer', "MPZ.tGroup={sOp='MOVE',x=%.2f,y=2.25,z=%.2f} return dofile('%st_group.lua')" % (x, z, D)
            elif k < 0.55: w, s = 'chemin', "MPZ.tPath={sMsg=[[%s]],x0=%.2f,z0=%.2f,x1=%.2f,z1=%.2f,nAct=1} return dofile('%st_path2.lua')" % (MSG, x - 9, z, x + 9, z + rnd.uniform(-5, 5), D)
            elif k < 0.75: w, s = 'sol', ground(x, z)
            elif k < 0.93: w, s = 'annuler', "if not api.undo.IsBusy() then api.undo.Undo() end return 1"
            else: w, s = 'refaire', "if not api.undo.IsBusy() and api.undo.CanRedo() then api.undo.Redo() end return 1"
            lua(1, s, 1)
        else:   # the other player: written down as it leaves, as its own game makes it then
            live = [i for i in MINE if i[1] % 2 == 0]
            if k < 0.65 or not live:
                w, s = 'invite pose', 'PARTS|' + '\x1d'.join(['PLACE', str(500000 + nAct), 'Plant_Candelabra_Aloe_Medium_01', '%.2f' % x, '2.25', '%.2f' % z, '0', '0', '1', '0', '1', '0', '1'])
                PLAY.append([time.time() - T0, s + '\x1fabc:%d' % (key[0] + 1)]); n, q = tell(s); r = g.wait('OK|PARTS', 20, n) or ''
                if ':' in r: MINE.append([q, 0]); KIDS[500000 + nAct] = 1
                else: PLAY.append([time.time() - T0, 'UNDO|%s~1' % q])
            else: w, i = 'invite annule', live[-1]; i[1] += 1; s = 'UNDO|%s~%d' % tuple(i); PLAY.append([time.time() - T0, s]); tell(s)
        COUNT[w] = COUNT.get(w, 0) + 1; g.pump(rnd.uniform(0.1, 3))
        if val(1, SYNCS) != n0: break
    calm(); g.pump(6); calm(); S = state(); json.dump({'play': PLAY, 'state': S}, open(R_FILE, 'w', encoding='utf8'))
    print('   %d actions %s, %d messages' % (nAct, COUNT, len(PLAY))); check('l\'hote : une partie au hasard ecrite, sans rechargement', val(1, SYNCS) == n0 and len(PLAY) > 20, val(1, SYNCS))
else:
    J = json.load(open(R_FILE, encoding='utf8')); NUM = {}; late = lost = 0; t0 = time.time(); seen = [0]; NO = []
    def answers():
        for s in g.got[seen[0]:]:
            if s.startswith(('OK|PARTS|', 'OK|CHUNKS', 'OK|BLUEPRINT')):
                for a, b in re.findall(r'(\d+):(\d+)', told(s)): NUM[a] = b
            elif s.startswith('OK|PLACE|'): a = told(s).split('|'); NUM[a[2]] = a[3]
            elif s.startswith(('REFUSED', 'ERROR')): NO.append(s[:150])
        seen[0] = len(g.got)
    def mine(m):
        n = m.group(0)[2:].lstrip('0') if m.group(0).startswith('91') else m.group(0)
        return NUM.get(n) or '?' + n
    for t, f in J['play']:
        d = t - (time.time() - t0) - 0.0
        if d > 0: g.pump(min(d, 4)); t0 -= max(0, d - 4)
        w = time.time(); answers(); s = f if f.startswith('PARTS|PLACE\x1d5') else re.sub(r'(?<![\d.])(91\d{5}|50\d{4})\b(?!\.)', mine, f)
        while re.search(r'\?\d', s) and time.time() - w < 15: g.pump(0.1); answers(); s = re.sub(r'(?<![\d.])(91\d{5}|50\d{4})\b(?!\.)', mine, f)
        if re.search(r'\?\d', s): lost += 1; print('      numero inconnu ici :', repr(s[:160]))
        g.send(s)
    calm(); g.pump(6); calm(); answers(); bad = compare(J['state'], state())
    for _ in range(3):
        if not bad: break
        g.pump(6); bad = compare(J['state'], state())
    print('   %d messages rejoues, %d numeros inconnus, refus : %s' % (len(J['play']), lost, NO[:8]))
    check('la meme partie chez l\'invite : objets, chemins et sol pareils', not bad, ' ; '.join(bad)[:1500])
    check('... rien de refuse', not NO, NO[:5])
