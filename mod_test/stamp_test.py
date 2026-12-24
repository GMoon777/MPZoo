"""Terrain stamps placed as the game's stamp tools place them: a shape, then a relief. The ground must come out the same in both
games, with undo and redo, without the zoo being sent again.
    python stamp_test.py [pc that plays] [x] [z]"""
import sys, time
from tlib import *
from path2_test import line, diff, same
from water_test import ground, run
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (330.0, -330.0)
    s0 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    for i, (kind, sid) in enumerate((('shape', 'cube'), ('height', 'BS_Rounded_Medium_Stamp'))):
        zz = z - i * 60
        L = (x - 20, zz, x + 20, zz)
        flat = line(pc, *L)
        r = run(pc, 'sStamp', 't_stamp.lua', "MPZ.tStamp={sKind='%s',sId='%s',x=%s,y=%s,z=%s}" % (kind, sid, x, ground(pc, x, zz), zz)); print('     PC%d: %s' % (pc, r), flush=True)
        if not check('%s stamp placed by PC%d as the tool does' % (kind, pc), r == 'DONE', r[:100]): continue
        time.sleep(6)
        n, m = diff(flat, line(pc, *L)); check('%s stamp: it shaped the ground' % kind, n > 3, '%d points moved, up to %.2f m' % (n, m))
        same('%s stamp: the ground is the same in both games' % kind, *L)
        lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)
        n, m = diff(flat, line(pc, *L)); check('%s stamp: after the undo, the ground as before' % kind, n == 0, '%d points, up to %.2f m' % (n, m))
        same('%s stamp: after the undo, the same in both games' % kind, *L)
        lua(pc, "api.undo.Redo() return 1", 3); time.sleep(8)
        same('%s stamp: after the redo, the same in both games' % kind, *L)
    s1 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    check('the zoo was not sent again', s0 == s1, '%s -> %s' % (s0, s1))
    check('no error, nothing refused, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0') and both('MPZ.Coop.tStats.nRefused') == ('0', '0'), '%s / %s' % (both("MPZ.Coop.tStats.nError"), both("MPZ.Coop.tStats.nRefused")))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
