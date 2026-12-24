"""How far behind the other game is while a player holds the terrain brush for a long stroke, and what its simulation does
meanwhile. The guest follows the host's clock: read late, behind a row of edits still to apply, that clock made the guest's
simulation nearly stop, then run at four times the speed (seen by hand, 24/12/2026). The first stroke is made with the clock
read in order, as before (measured, not judged); the second as the mod reads it now.
    python lag_test.py [pc that plays] [x] [z] [edits]"""
import sys, time
from tlib import *
from path2_test import same
from water_test import ground
def stroke(pc, x, z, n):
    other = 3 - pc
    t0n = int(val(other, 'MPZ.Coop.tStats.nTer or 0') or 0)
    if other == 2: lua(2, "MPZ.SimSync.nMaxErr=0 return 1", 3)
    lua(pc, "MPZ.tStroke={x=%s,y=%s,z=%s,n=%d,nStep=0.4,nRadius=7,nStrength=0.3} return dofile('%st_stroke.lua')" % (x, ground(pc, x, z), z, n, D), 4)
    t0 = time.time(); tA = tB = None; rates = []; errs = []; r = ''
    while time.time() - t0 < 240 and (tA is None or tB is None):
        if tA is None:
            r = val(pc, 'tostring(MPZ.sStroke)')
            if r != 'running': tA = time.time() - t0
        if other == 2:
            s = val(2, "string.format('%.2f %.2f', MPZ.SimSync.nRate, MPZ.SimSync.nErr)").split()
            if len(s) == 2:
                try: rates.append(float(s[0])); errs.append(abs(float(s[1])))
                except ValueError: pass
        d = val(other, 'MPZ.Coop.tStats.nTer or 0')
        if tB is None and d.isdigit() and int(d) - t0n >= n: tB = time.time() - t0
        time.sleep(0.3)
    # (the clock is watched a little longer: the catching up came after the last edit)
    t1 = time.time()
    while other == 2 and time.time() - t1 < 12:
        s = val(2, "string.format('%.2f %.2f', MPZ.SimSync.nRate, MPZ.SimSync.nErr)").split()
        if len(s) == 2:
            try: rates.append(float(s[0])); errs.append(abs(float(s[1])))
            except ValueError: pass
        time.sleep(0.5)
    return r, tA, tB, rates, errs
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (250.0, -330.0)
    n = int(a[3]) if len(a) > 3 else 80
    other = 3 - pc
    s0 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    for i, mode in enumerate(('as before', 'now') if other == 2 else ('now',)):
        zz = z - i * 40
        if other == 2: lua(2, "MPZ.bSimInOrder=%s return 1" % ('true' if mode == 'as before' else 'nil'), 3)
        time.sleep(6)
        r, tA, tB, rates, errs = stroke(pc, x, zz, n)
        print('     clock read %s: PC%d made %s in %s s; PC%d had applied them after %s s' % (mode, pc, r, tA and round(tA, 1), other, tB and round(tB, 1)), flush=True)
        if rates: print('     simulation of the guest: speed between %.2f and %.2f, clock up to %.2f s from the host\'s' % (min(rates), max(rates), max(errs)), flush=True)
        check('%s: stroke of %d edits made by PC%d' % (mode, n, pc), r.startswith('DONE'), r[:80])
        check('%s: all of them applied by PC%d' % (mode, other), tB is not None, 'after %s s' % (tB and round(tB, 1)))
        if tA and tB: check('%s: the other game is at most 5 s behind at the end of the stroke' % mode, tB - tA < 5 or mode == 'as before', '%.1f s behind' % (tB - tA))
        if rates and mode == 'now':
            check('now: the simulation of the guest never ran below 0.6 or above 1.6 times the speed', min(rates) >= 0.6 and max(rates) <= 1.6, '%.2f to %.2f' % (min(rates), max(rates)))
            check('now: the clock of the guest stayed within 1.5 s of the host\'s', max(errs) < 1.5, 'up to %.2f s' % max(errs))
        same('%s: the ground is the same in both games' % mode, x - 5, zz, x + n * 0.4 + 5, zz)
    lua(2, "MPZ.bSimInOrder=nil return 1", 3)
    s1 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    check('the zoo was not sent again', s0 == s1, '%s -> %s' % (s0, s1))
    check('no error, nothing refused, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0') and both('MPZ.Coop.tStats.nRefused') == ('0', '0'), '%s / %s' % (both("MPZ.Coop.tStats.nError"), both("MPZ.Coop.tStats.nRefused")))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
