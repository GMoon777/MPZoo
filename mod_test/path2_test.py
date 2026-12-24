"""Paths laid over ground that is not flat, as the game's path tool lays them: the ground under the path must come out the same
in both games (the path tool flattens the ground, fills it up or digs a tunnel, as the player chose).
    python path2_test.py [pc that lays] [x] [z]"""
import sys, time
from tlib import *
D = 'H:/Planete zoo 2/mod_test/dev/'
MSG = open('dev/t_path_msg.txt', encoding='utf8').read().strip()
def line(pc, x0, z0, x1, z1):
    r = lua(pc, "MPZ.tLine={x0=%s,z0=%s,x1=%s,z1=%s,n=40} return dofile('%sq_line.lua')" % (x0, z0, x1, z1, D), 6)[0]
    try: return [float(v) for v in r.split()]
    except ValueError: return r
def diff(a, b, tol=0.15):
    if not isinstance(a, list) or not isinstance(b, list) or len(a) != len(b): return -1, 0
    d = [abs(x - y) for x, y in zip(a, b)]
    return sum(1 for v in d if v > tol), max(d)
def same(name, x0, z0, x1, z1, sec=25):
    t = time.time(); n, m = diff(line(1, x0, z0, x1, z1), line(2, x0, z0, x1, z1))
    while n != 0 and time.time() - t < sec: time.sleep(3); n, m = diff(line(1, x0, z0, x1, z1), line(2, x0, z0, x1, z1))
    return check(name, n == 0, '%d of 123 points differ, up to %.2f m' % (n, m))
def hill(pc, x, z, strength, strokes=4):
    for i in range(strokes):
        y = lua(pc, "MPZ.tLine={x0=%s,z0=%s,x1=%s,z1=%s,n=1} return dofile('%sq_line.lua')" % (x, z, x + 1, z, D), 6)[0].split()[1]
        lua(pc, "MPZ.tTer={x=%s,y=%s,z=%s,nRadius=9,nStrength=%s} return dofile('%st_ter.lua')" % (x, y, z, strength, D), 4)
        for _ in range(10):
            time.sleep(1)
            if val(pc, 'tostring(MPZ.sTerState)') != 'running': break
    time.sleep(3)
def path(pc, x0, z0, x1, z1, act):
    lua(pc, "MPZ.tPath={sMsg=[[%s]],x0=%s,z0=%s,x1=%s,z1=%s,nAct=%s} return dofile('%st_path2.lua')" % (MSG, x0, z0, x1, z1, act, D), 4)
    r = ''
    for _ in range(40):
        time.sleep(2); r = val(pc, 'tostring(MPZ.sPath)')
        if r.startswith(('LAID', 'REFUSED', 'ERROR')): break
    return r
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (250.0, -250.0)
    s0 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    for i, (name, act, strength) in enumerate((('flattened', 1, 0.6), ('tunnel', 2, 0.6), ('filled', 4, -0.6))):
        zz = z - i * 45
        L = (x - 22, zz, x + 22, zz)
        flat = line(pc, *L)
        hill(pc, x, zz, strength)
        h = line(pc, *L); n, m = diff(flat, h)
        check('%s: PC%d shaped the ground (%s)' % (name, pc, 'a hill' if strength > 0 else 'a pit'), n > 5, '%d points moved, up to %.2f m' % (n, m))
        same('%s: the shaped ground is the same in both games' % name, *L)
        r = path(pc, x - 20, zz, x + 20, zz, act); print('     PC%d: %s' % (pc, r), flush=True)
        if not check('%s: path laid by PC%d as the tool does' % (name, pc), r.startswith('LAID'), r[:90]): continue
        time.sleep(6)
        p = line(pc, *L); n, m = diff(h, p)
        print('     the path moved the ground of PC%d at %d points, up to %.2f m' % (pc, n, m), flush=True)
        same('%s: the ground under the path is the same in both games' % name, *L)
        lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)
        same('%s: after the undo, the same in both games' % name, *L)
        n, m = diff(h, line(pc, *L)); check('%s: after the undo, the ground as before the path' % name, n == 0, '%d points, up to %.2f m' % (n, m))
        lua(pc, "api.undo.Redo() return 1", 3); time.sleep(8)
        same('%s: after the redo, the same in both games' % name, *L)
    s1 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    check('the zoo was not sent again', s0 == s1, '%s -> %s' % (s0, s1))
    check('no error, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both("MPZ.Coop.tStats.nRefused"))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
