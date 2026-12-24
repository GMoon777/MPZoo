"""A game blueprint placed as the game's tool does, from each PC: parts, ground, water and habitats must end the same in both games,
without the zoo being sent again. Then undo and redo from the PC that placed it.   python bp2_test.py [pc] [blueprint] [x] [z]"""
import sys, time
from tlib import *
D = 'H:/Planete zoo 2/mod_test/dev/'
def state(pc, x, z):
    lua(pc, "MPZ.tBp=MPZ.tBp or {} MPZ.tBp.x=%s MPZ.tBp.z=%s return 1" % (x, z), 3)
    return lua(pc, "return dofile('%sq_bp2.lua')" % D, 6)[0]
def syncs(pc): return val(pc, "MPZ.Link.State()").split('syncs=')[-1].split(' ')[0]
def both(x, z, what, tries=8):
    for _ in range(tries):
        time.sleep(6)   # (the watch of the two zoos works its summary out every 5 s)
        a, b = state(1, x, z), state(2, x, z)
        if a == b: break
    ok = a == b
    print('%s %s' % ('PASS' if ok else 'FAIL', what))
    if not ok:
        pa, pb = a.split(' ground=') , b.split(' ground=')
        print('     PC1 %s\n     PC2 %s' % (pa[0], pb[0]))
        if len(pa) == 2 and len(pb) == 2 and pa[1] != pb[1]:
            ga, gb = pa[1].split(), pb[1].split()
            d = [(i, ga[i], gb[i]) for i in range(min(len(ga), len(gb))) if ga[i] != gb[i]]
            print('     ground differs at %d of %d points, e.g. %s' % (len(d), len(ga), d[:6]))
    return ok
def run(pc, path, x, z):
    n = [0, 0]
    def chk(ok):
        n[1] += 1; n[0] += bool(ok)
    s0 = (syncs(1), syncs(2))
    before = state(pc, x, z)
    chk(both(x, z, 'before: the same in both games', 2))
    # (the place may be taken: the zoo's save can hold what an earlier test left there. Seen on 23/12/2026: bObstructed)
    x0, z0, r = float(x), float(z), ''
    for dx, dz in ((0, 0), (0, -80), (-80, 0), (-80, -80), (0, 80), (80, 0)):
        x, z = '%g' % (x0 + dx), '%g' % (z0 + dz)
        s0 = (syncs(1), syncs(2)); before = state(pc, x, z)
        lua(pc, "MPZ.tBp={sPath='%s',x=%s,z=%s,fx=0.6,fz=0.8} return dofile('%st_bp2.lua')" % (path, x, z, D), 4)
        for _ in range(60):
            time.sleep(2); r = val(pc, "tostring(MPZ.sBp)")
            if r.startswith(('PLACED', 'REFUSED', 'ERROR')): break
        print('     PC%d at %s %s: %s' % (pc, x, z, r))
        if 'bObstructed' not in r: break
    ok = r.startswith('PLACED'); print('%s placed by PC%d as the tool does' % ('PASS' if ok else 'FAIL', pc)); chk(ok)
    if not ok: return n
    after = state(pc, x, z)
    ok = after != before; print('%s it changed the zoo of PC%d' % ('PASS' if ok else 'FAIL', pc)); chk(ok)
    chk(both(x, z, 'placed: parts, habitats, water and ground the same in both games'))
    lua(pc, "api.undo.Undo() return 1", 3)
    chk(both(x, z, 'undo from PC%d: the same in both games' % pc))
    t = time.time(); u = state(pc, x, z).split(' ground=')[0]
    while u != before.split(' ground=')[0] and time.time() - t < 20: time.sleep(3); u = state(pc, x, z).split(' ground=')[0]
    ok = u == before.split(' ground=')[0]; print('%s undo: parts, habitats and water as before' % ('PASS' if ok else 'FAIL')); chk(ok)
    if not ok: print('     before %s\n     after  %s' % (before.split(' ground=')[0], u))
    lua(pc, "api.undo.Redo() return 1", 3)
    chk(both(x, z, 'redo from PC%d: the same in both games' % pc))
    s1 = (syncs(1), syncs(2))
    ok = s0 == s1; print('%s the zoo was not sent again (%s -> %s)' % ('PASS' if ok else 'FAIL', s0, s1)); chk(ok)
    lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)   # nothing is left in the zoo
    return n
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    path = '/run/Blueprints/Habitats/%s.blueprint' % (a[1] if len(a) > 1 else 'HAB_Afri_SemiAqua_M')   # (a name only: Git Bash rewrites an argument that starts with /)
    x, z = (a[2], a[3]) if len(a) > 3 else ('-200', '-300')
    n = run(pc, path, x, z)
    print('%d / %d reussis' % (n[0], n[1]))
