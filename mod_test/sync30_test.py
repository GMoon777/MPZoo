"""Two PCs: the zoo is sent again and again (30 times by default), the way a difference between the zoos makes it happen, while
the host keeps building. Looks for the crash seen once just after a guest loaded the zoo.
  python sync30_test.py [times]   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
N = int(sys.argv[1]) if len(sys.argv) > 1 else 30
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
def syncs(): 
    try: return int(val(2, 'MPZ.Link.nSyncs'))
    except ValueError: return -1
t0 = time.time(); done = 0; slow = 0; times = []
lua(1, "pcall(function() api.world.GetScript(api.world.GetActive()):GetHUD():ChangeSimulationSpeedSettings(3) end) return 1", 3)
for i in range(1, N + 1):
    n0 = syncs(); t = time.time()
    lua(1, "MPZ.Link.bWantSync=true return 1", 3)
    # the host goes on playing while the guest loads: a part placed, then removed (odd rounds), or nothing (even rounds)
    if i % 2: time.sleep(4); act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=%d,y=2.25,z=-380" % (20 + i))
    ok = False
    while time.time() - t < 240:
        s = val(2, 'MPZ.Link.State()')
        if syncs() > n0 and 'session=true' in s and 'state=idle' in s: ok = True; break
        if not alive(1) and not alive(2): break
        time.sleep(3)
    dt = time.time() - t; a1, a2 = alive(1), alive(2)
    print('   %2d/%d  %s en %3.0f s  PC1 %s  PC2 %s  %s' % (i, N, 'synchronise' if ok else 'PAS SYNCHRONISE', dt, 'ok' if a1 else 'MORT', 'ok' if a2 else 'MORT', val(2, 'MPZ.Link.State()')[:60]), flush=True)
    if not (a1 and a2): check('les deux jeux tiennent (synchronisation %d)' % i, False, 'PC1 %s PC2 %s' % (a1, a2)); break
    if not ok: slow += 1
    else: done += 1; times.append(dt)
    if i % 2: act(1, "sOp='DELETE'")
    time.sleep(12 if i % 3 else 2)   # sometimes the next one comes right behind
    if slow >= 3: break
check('%d synchronisations d\'affilee' % N, done == N, '%d faites, %d ratees, %.0f s en moyenne' % (done, slow, sum(times) / max(1, len(times))))
check('les deux jeux tiennent a la fin', alive(1) and alive(2))
if alive(1) and alive(2):
    time.sleep(15); same_parts('pieces identiques a la fin')
    a, b = both("(function() local W=api.world.GetWorldAPIs() local n=0 for _ in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do n=n+1 end return tostring(n) end)()"); check('memes animaux', a == b, (a, b))
    check('aucune erreur', both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS))
summary(t0)
