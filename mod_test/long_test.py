"""Two PCs, a long game: the two players build at the same time, without a pause, for as long as asked: plants, paths, ground, undo and
redo, hour and speed. Every few minutes both stop and the two zoos are compared: parts, paths, ground, animals, money. The zoo must never
have been sent again, and the games hold.      python long_test.py [minutes, 180 by default] [seed] [minutes between two comparisons, 8]
With a fourth argument, it stops at the first difference (to look for its cause in the logs).
With the word life in the fourth place, the zoo lives too. About once a minute an animal is born, dies or is sold, somebody is hired or a building is placed: what made
the zoo be sent again in real games. With far too, the two players are far from each other (slownet.py) and more happens; with paths, mostly paths and ground. A reload does not stop the test: each one is told with its reason, and how many that makes per hour."""
import os, random, sys, time
from tlib import *
from path2_test import MSG, line, diff
from hand_test import grid, differ, syncs
MIN = float(sys.argv[1]) if len(sys.argv) > 1 else 180
rnd = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
EVERY, STOP = float(sys.argv[3]) if len(sys.argv) > 3 else 8, len(sys.argv) > 4 and sys.argv[4] != 'life'
SPOTS = [(x, z) for x in (100, 140, 180, 220) for z in (-420, -380, -340, -300)]
ANIMALS = "(function() local n=0 for _ in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities() or {}) do n=n+1 end return n end)()"
STAT = "(function() local s=MPZ.Coop.tStats return s.nOk..' ok, '..s.nRefused..' refused, '..s.nError..' error, '..(s.nLost or 0)..' lost, '..math.floor(collectgarbage('count')/1024)..' MB of Lua' end)()"
PATHS = 'paths' in sys.argv   # mostly paths, over ground that is raised and dug all the time: where two games may judge a slope differently
def start(pc):
    """one change of one player, started without waiting for its end"""
    x, z = rnd.choice(SPOTS); x += rnd.uniform(-6, 6); z += rnd.uniform(-6, 6); k = rnd.random()
    if PATHS: k = 0.1 if k < 0.1 else 0.5 if k < 0.45 else 0.6 if k < 0.8 else 0.8 if k < 0.96 else 0.95
    if k < 0.3: s = "MPZ.tGroup={sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=%d,x=%.2f,y=2.25,z=%.2f} return dofile('%st_group.lua')" % (rnd.randint(1, 8), x, z, D)
    elif k < 0.4: s = "MPZ.tGroup={sOp='MOVE',x=%.2f,y=2.25,z=%.2f} return dofile('%st_group.lua')" % (x, z, D)
    elif k < 0.55: s = "MPZ.tPath={sMsg=[[%s]],x0=%.2f,z0=%.2f,x1=%.2f,z1=%.2f,nAct=1} return dofile('%st_path2.lua')" % (MSG, x - 9, z, x + 9, z + rnd.uniform(-5, 5), D)
    elif k < 0.75: s = "MPZ.tStroke={x=%.2f,y=2.2,z=%.2f,n=%d,nStep=0.8,nRadius=4,nStrength=%.2f} return dofile('%st_stroke.lua')" % (x, z, rnd.randint(5, 25), rnd.choice((0.3, -0.3)), D)
    elif k < 0.93: s = "if not api.undo.IsBusy() then api.undo.Undo() end return 1"
    else: s = "if not api.undo.IsBusy() and api.undo.CanRedo() then api.undo.Redo() end return 1"
    lua(pc, s, 1)
LIFE, FAR = 'life' in sys.argv, 'far' in sys.argv
if FAR:
    import atexit, orchestrate
    from slownet import slow
    atexit.register(slow()); orchestrate.Games({'mine': {'1': [], '2': []}}).session(addr='127.0.0.1:47811')
    print('   round trip of a message: %s' % val(2, 'tostring(MPZ.Link.sPeer)..":"..tostring(MPZ.Link.nPort)'), flush=True)
HERD = "local W=api.world.GetWorldAPIs() local A,L=W.animals,{} for _,h in ipairs(W.habitat:GetHabitats() or {}) do for _,e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do if A:IsAlive(e) and not A:IsAnimalBoxed(e) and not A:IsEscaped(e) then L[#L+1]={e,h} end end end local K,S={},{} for _,q in ipairs(L) do local s=A:GetSpecies(q[1]) if not K[s] then K[s]={} S[#S+1]=s end table.insert(K[s],q) end table.sort(S) local i=%d local p=S[1] and K[S[i%%#S+1]] p=p and p[i%%#p+1] "
for pc in (1, 2): lua(pc, 'MPZ.bSteps=true return 1', 2)   # (a path is told step by step in the log: a game that stops shows where)
def live():
    """one event of a zoo that lives"""
    k, i, pc = rnd.random(), rnd.randint(0, 99), rnd.choice((1, 2)); many = int(val(1, ANIMALS)) if val(1, ANIMALS).isdigit() else 0
    if k < 0.35 and many < 14:   # (made by a call the mod does not see, like a birth)
        what = 'born', 1, lua(1, HERD % i + "if not p then return 'none' end local v=W.transform:CalculateWorldPosition(A:GetAnimalVisual(p[1])) local r=W.facilities:CreateAnimalInHabitatAtTransform(p[2],%d,1,A:GetSpecies(p[1]),require('TransformQ').FromOrPos(require('Quaternion').Identity,v)) return A:GetSpecies(p[1])..' '..tostring(r and r.nEntityID)" % (i % 2), 4)[0]
    elif k < 0.45 and many > 4: what = 'dead', 1, lua(1, HERD % i + "if not p then return 'none' end A:KillAnimal(p[1]) return A:GetSpecies(p[1])", 4)[0]
    elif k < 0.65 and many > 4: what = 'sold', pc, lua(pc, HERD % i + "if not p then return 'none' end local s=A:GetSpecies(p[1]) A:InstantlySellAnimal(p[1]) return s", 4)[0]
    elif k < 0.7: what = 'worn', 1, lua(1, "local n=0 for i,p in ipairs(MPZ.FenceSync.Panels(true)) do if i%%9==%d then MPZ.FenceSync.SetProp(p.o,0.2) n=n+1 end end return n..' barriers'" % (i % 9), 4)[0]
    elif k < 0.74: what = 'price', pc, lua(pc, "local P=api.world.GetWorldAPIs().park P:SetParkEntranceAdultTicketPrice(%d) return 'ticket'" % (1000 + 100 * i), 4)[0]
    elif k < 0.8: what = 'named', pc, lua(pc, HERD % i + "if not p then return 'none' end A:SetName(p[1],'Ami %d') return 'Ami %d'" % (i, i), 4)[0]
    elif k < 0.88: what = 'hired', pc, lua(pc, "MPZ.sHireNear=next(MPZ.StaffSync.tByKey) MPZ.sHireType='%s' return dofile('%st_hire.lua')" % (rnd.choice(('Keeper', 'Janitor', 'Mechanic')), D), 4)[0]
    else: x, z = rnd.choice(range(20, 80, 8)), rnd.choice((-462, -454, -446)); what = 'built', pc, lua(pc, "MPZ.tLan={sOp='PLACE',sName='FAC_Guest_Toilet',x=%d,y=2.25,z=%d} return dofile('%st_lan1.lua')" % (x, z, D), 4)[0]
    print('     %.1f min  PC%d %s: %s' % ((time.time() - t0) / 60, what[1], what[0], what[2][:90]), flush=True)
def reloads():
    """the reloads the host's game wrote down since the test began, each with its reason"""
    return [x.strip()[15:] for x in open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read().split('\n')[nLog:] if ' RELOAD ' in x and 'for a player who arrives' not in x]
nLog = open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read().count('\n')
KNOWN = {'price': "api.world.GetWorldAPIs().park:GetParkEntranceAdultTicketPrice()", 'staff': "MPZ.StaffSync.Roster()",
         'names': "(function() local W=api.world.GetWorldAPIs() local r={} for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if W.animals:IsAlive(e) then r[#r+1]=MPZ.GuidOf(e):sub(1,8)..'='..tostring(W.animals:GetName(e)) end end table.sort(r) return table.concat(r,';') end)()"}
def quiet():
    t = time.time()
    while time.time() - t < 90:
        r = both("tostring(MPZ.Coop.bBusy or api.undo.IsBusy() or false)..tostring(api.undo.IsPreviewingChangeList())"); time.sleep(3)
        if r == both("tostring(MPZ.Coop.bBusy or api.undo.IsBusy() or false)..tostring(api.undo.IsPreviewingChangeList())") == ('falsefalse', 'falsefalse'): time.sleep(5); return
def cells(g, x0, x1, z0, step=3.0):
    """where the paths differ, and what each game has there (rows of cells along x)"""
    nx = int((x1 - x0) / step + 0.001) + 1
    s = lambda c: '-' if c is None else '%.2f %s' % (c[0], c[1][-12:])
    return ['(%.0f %.0f) %s | %s' % (x0 + i % nx * step, z0 + i // nx * step, s(a), s(b)) for i, (a, b) in enumerate(zip(*g)) if differ([a], [b])]
def compare(n):
    quiet(); bad = []
    for _ in range(12 if LIFE else 4):   # (what is on its way arrives; a new animal can stay in its crate for a while)
        bad = []
        p = both(PARTS); a = both(ANIMALS); m = both("math.floor(api.world.GetWorldAPIs().money:GetCash())")
        if p[0] != p[1]: bad.append('parts %s %s' % p)
        if a[0] != a[1]: bad.append('animals %s %s' % a)
        for k, x in KNOWN.items() if LIFE else ():
            q = both(x)
            if q[0] != q[1]: bad.append(k + ': ' + ' | '.join(sorted(set(q[0].split(';')) ^ set(q[1].split(';')))[:6]))
        k, w = 0, []
        for x in (100, 140, 180, 220):
            g = [grid(pc, (x - 18, -430, x + 18, -290), 3.0) for pc in (1, 2)]; k += max(0, differ(*g))
            if differ(*g) > 0: w += cells(g, x - 18, x + 18, -430)
        if k: bad.append('%d cells of path: %s' % (k, ', '.join(w[:12])))
        for x in (90, 120, 150, 200, 230):
            c, h = diff(*(line(pc, x, -435, x, -285) for pc in (1, 2)))
            if c: bad.append('%d points of ground at x=%d, up to %.2f m' % (c, x, h))
        if not bad: break
        time.sleep(8)
    check('after %d min and %d changes: the same zoo' % ((time.time() - t0) / 60, n), not bad, '; '.join(bad) if bad else 'parts %s, animals %s, money %s' % (p[0], a[0], m))
    print('     PC1 %s\n     PC2 %s' % both(STAT), flush=True)
    return not bad
t0 = time.time(); s0 = syncs(); n = 0; tCmp = t0; nBad = 0; tLive = t0 + 30; nSaid = 0
while time.time() - t0 < MIN * 60:
    for pc in rnd.sample((1, 2), rnd.choice((1, 2, 2))): start(pc); n += 1
    if rnd.random() < 0.02: lua(1, "pcall(function() api.world.GetScript(api.world.GetActive()):GetHUD():ChangeSimulationSpeedSettings(%d) end) return 1" % rnd.randint(1, 3), 1)
    if LIFE and time.time() > tLive: live(); tLive = time.time() + rnd.uniform(30, 90) / (2 if FAR else 1)
    if LIFE and len(reloads()) > nSaid: print('     ' + '\n     '.join(reloads()[nSaid:]), flush=True); nSaid = len(reloads())
    time.sleep(rnd.uniform(0.2, 4))
    if time.time() - tCmp > EVERY * 60:
        if not (alive(1) and alive(2)): break
        nBad += not compare(n); tCmp = time.time()
        if syncs() != s0: print('     the zoo was sent: %s -> %s' % (s0, syncs()), flush=True)
        if nBad >= (1 if STOP else 3): break
check('both games hold', alive(1) and alive(2))
for pc in (1, 2):   # (a change another game refused: undone in the game that made it, or the zoo sent)
    if alive(pc): print('     PC%d: %s change(s) taken back alone' % (pc, val(pc, 'MPZ.Coop.TakenBack()')), flush=True)
if alive(1) and alive(2): compare(n); check('the zoo was never sent again', syncs() == s0, '%s -> %s' % (s0, syncs()))
if LIFE: h = (time.time() - t0) / 3600; print('   %d reload(s) in %.0f min: %.1f per hour' % (len(reloads()), h * 60, len(reloads()) / h)); print('\n'.join('     ' + x for x in reloads()))
summary(t0); sys.exit(0 if all(r[1] for r in RES) else 1)
