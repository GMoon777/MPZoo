"""The comparison of the two zoos (driftsync.lua) is spread over several frames: a zoo that is replaced in the middle of it must not
be read any more. The comparison is slowed down (MPZ.nDriftStep) so that every change of zoo falls in it.
  python unload_test.py [rounds]   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, os
from tlib import *
src = open(os.path.join(HERE, 'arrivals_test.py'), encoding='utf8').read()
exec(src[src.index('src = open'):src.index('for pc in (1, 2):')])
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
    lua(pc, 'MPZ.nDriftStep=20 return 1', 3)
time.sleep(8)
for r in range(int(sys.argv[1]) if len(sys.argv) > 1 else 5):
    s0 = syncs(2); lua(1, 'return MPZ.Link.Resync()', 3); t = time.time()
    while time.time() - t < 100 and syncs(2) <= s0:
        if not alive(2) and not alive(2): break
        time.sleep(3)
    ok = check('tour %d : zoo remplace pendant la comparaison, le PC 2 tient' % (r + 1), syncs(2) > s0 and survives(2, 20), (s0, syncs(2)))
    if not (check('tour %d : l\'hote tient' % (r + 1), alive(1)) and ok): break
for pc in (1, 2): lua(pc, 'MPZ.nDriftStep=nil return 1', 3)
print('%d / %d reussis' % (sum(1 for x in RES if x[1]), len(RES)))
