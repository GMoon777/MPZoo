"""A building placed on a slope as the scenery tool places it, with the player's "flatten terrain" option on, then off. The
ground must come out the same in both games, with undo and redo, without the zoo being sent again.
    python fac_test.py [pc that plays] [x] [z]"""
import sys, time
from tlib import *
from path2_test import line, diff, same, hill
from water_test import ground, run
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (330.0, -250.0)
    s0 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    for i, (what, act) in enumerate((('flatten on', 3), ('flatten off', 0))):
        zz = z - i * 40
        # (a lake a player made in the test zoo may be there: the game refuses the building near water. Somewhere else then.)
        for dx in (0, -60, -120, 60):
            X = x + dx
            L = (X - 20, zz, X + 20, zz)
            hill(pc, X + 6, zz, 0.6)
            same('%s: the slope is the same in both games' % what, *L)
            slope = line(pc, *L)
            r = run(pc, 'sFac', 't_fac.lua', "MPZ.tFac={sName='fac_staff_keepershut_large',x=%s,y=%s,z=%s,nAct=%d}" % (X, ground(pc, X, zz), zz, act)); print('     PC%d at %d: %s' % (pc, X, r), flush=True)
            if 'bObstructedByWater' not in r: break
        if not check('%s: building placed by PC%d as the tool does' % (what, pc), r.startswith('DONE'), r[:100]): continue
        time.sleep(8)
        n, m = diff(slope, line(pc, *L)); print('     the building moved the ground of PC%d at %d points, up to %.2f m' % (pc, n, m))
        if act: check('%s: the building shaped the ground' % what, n > 3, '%d points moved, up to %.2f m' % (n, m))
        same('%s: the ground under the building is the same in both games' % what, *L)
        lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)
        n, m = diff(slope, line(pc, *L)); check('%s: after the undo, the slope as before' % what, n == 0, '%d points, up to %.2f m' % (n, m))
        same('%s: after the undo, the same in both games' % what, *L)
        lua(pc, "api.undo.Redo() return 1", 3); time.sleep(8)
        same('%s: after the redo, the same in both games' % what, *L)
    s1 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    check('the zoo was not sent again', s0 == s1, '%s -> %s' % (s0, s1))
    check('no error, nothing refused, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0') and both('MPZ.Coop.tStats.nRefused') == ('0', '0'), '%s / %s' % (both("MPZ.Coop.tStats.nError"), both("MPZ.Coop.tStats.nRefused")))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
