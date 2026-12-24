"""The ground and the water made with the terrain tool, as the game's tool makes them: a brush stroke of many small edits and
its undo, a hollow filled with water, a brush in that water, the colours of the lake, the ground painted, the lake emptied.
All of it must come out the same in both games, without the zoo being sent again.
    python water_test.py [pc that plays] [x] [z]"""
import sys, time
from tlib import *
from path2_test import line, diff, same
D = 'H:/Planete zoo 2/mod_test/dev/'
def ground(pc, x, z): return lua(pc, "MPZ.tLine={x0=%s,z0=%s,x1=%s,z1=%s,n=1} return dofile('%sq_line.lua')" % (x, z, x + 1, z, D), 6)[0].split()[1]
def run(pc, var, script, table, sec=90):
    lua(pc, "%s return dofile('%s%s')" % (table, D, script), 4)
    r = ''
    for _ in range(sec // 2):
        time.sleep(2); r = val(pc, 'tostring(MPZ.%s)' % var)
        if r != 'running': break
    return r
def stroke(pc, x, z, n, strength, extra=''):
    return run(pc, 'sStroke', 't_stroke.lua', "MPZ.tStroke={x=%s,y=%s,z=%s,n=%d,nStep=1.5,nRadius=7,nStrength=%s%s}" % (x, ground(pc, x, z), z, n, strength, extra))
def water(pc, what, x, z, preset=''):
    return run(pc, 'sWater', 't_water.lua', "MPZ.tWater={sDo='%s',x=%s,y=%s,z=%s%s}" % (what, x, ground(pc, x, z), z, preset and ",sPreset='%s'" % preset))
def lakes(name, sec=30, want=None):
    t = time.time(); a, b = both("dofile('%sq_lakes.lua')" % D)
    while (a != b or (want is not None and not a.startswith('%d lake' % want))) and time.time() - t < sec: time.sleep(3); a, b = both("dofile('%sq_lakes.lua')" % D)
    check(name, a == b and (want is None or a.startswith('%d lake' % want)), 'PC1 %s  /  PC2 %s' % (a[:150], b[:150]))
    return a
def count(s):
    try: return int(s.split()[0])
    except (ValueError, IndexError): return -1
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (330.0, -420.0)
    L = (x - 14, z, x + 26, z)
    s0 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    n0 = count(lakes('at the start: the same lakes in both games'))
    flat = line(pc, *L)
    # 1. one stroke of 8 small edits that digs, one step for undo
    r = stroke(pc, x, z, 8, -0.7); print('     PC%d: %s' % (pc, r), flush=True)
    check('a stroke of 8 small edits dug by PC%d' % pc, r == 'DONE 8', r[:90])
    time.sleep(5)
    pit = line(pc, *L); n, m = diff(flat, pit)
    check('the stroke shaped the ground', n > 5, '%d points moved, up to %.2f m' % (n, m))
    same('stroke: the ground is the same in both games', *L)
    lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)
    n, m = diff(flat, line(pc, *L)); check('one undo takes the whole stroke away in the game of PC%d' % pc, n == 0, '%d points, up to %.2f m' % (n, m))
    same('one undo takes the whole stroke away in the other game too', *L)
    lua(pc, "api.undo.Redo() return 1", 3); time.sleep(8)
    same('after the redo, the same in both games', *L)
    for i in range(2):
        r = stroke(pc, x + 3, z, 6, -0.7)
    time.sleep(5)
    same('the hollow dug deeper is the same in both games', *L)
    # 2. water in the hollow
    r = water(pc, 'add', x + 5, z); print('     PC%d: %s' % (pc, r), flush=True)
    if check('water put in the hollow by PC%d as the tool does' % pc, r.startswith('DONE'), r[:90]):
        lakes('the lake is the same in both games', want=n0 + 1)
        same('water: the ground is the same in both games', *L)
        # 3. a brush in the water, with the lake the tool ties to its edit
        r = stroke(pc, x + 5, z, 4, -0.5, ',bLake=true,bTracker=true'); print('     PC%d: %s' % (pc, r), flush=True)
        check('a brush stroke in the water by PC%d' % pc, r == 'DONE 4', r[:90])
        time.sleep(5)
        same('brush in the water: the ground is the same in both games', *L)
        lakes('brush in the water: the lake is the same in both games', want=n0 + 1)
        # 4. its colours
        r = water(pc, 'mod', x + 5, z, 'muddy'); print('     PC%d: %s' % (pc, r), flush=True)
        check('colours of the lake changed by PC%d' % pc, r.startswith('DONE'), r[:90])
        s = lakes('colours: the lake is the same in both games', want=n0 + 1)
        # 5. undo and redo of the colours, then the lake emptied
        lua(pc, "api.undo.Undo() return 1", 3); time.sleep(6)
        lakes('after the undo of the colours, the same in both games', want=n0 + 1)
        r = water(pc, 'del', x + 5, z); print('     PC%d: %s' % (pc, r), flush=True)
        check('lake emptied by PC%d' % pc, r.startswith('DONE'), r[:90])
        lakes('emptied: the same lakes in both games', want=n0)
        lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)
        lakes('after the undo, the lake is back in both games', want=n0 + 1)
        lua(pc, "api.undo.Redo() return 1", 3); time.sleep(8)
        lakes('after the redo, emptied in both games', want=n0)
    # 6. paint alone, then a brush that shapes and paints in one edit
    ok0 = val(3 - pc, 'MPZ.Coop.tStats.nTer or 0')
    r = run(pc, 'sStroke', 't_stroke.lua', "MPZ.tStroke={x=%s,y=%s,z=%s,n=3,nStep=2,nRadius=6,nPaint=2}" % (x, ground(pc, x, z - 30), z - 30)); print('     PC%d: %s' % (pc, r), flush=True)
    check('ground painted by PC%d' % pc, r == 'DONE 3', r[:90])
    r = run(pc, 'sStroke', 't_stroke.lua', "MPZ.tStroke={x=%s,y=%s,z=%s,n=3,nStep=2,nRadius=6,nStrength=0.4,nPaint=3}" % (x, ground(pc, x, z - 30), z - 30)); print('     PC%d: %s' % (pc, r), flush=True)
    check('ground shaped and painted in one edit by PC%d' % pc, r == 'DONE 3', r[:90])
    time.sleep(6)
    ok1 = val(3 - pc, 'MPZ.Coop.tStats.nTer or 0')
    try: nApplied = int(ok1) - int(ok0)
    except ValueError: nApplied = -1
    check('the other game made the 6 painted edits', nApplied == 6, '%s -> %s' % (ok0, ok1))
    same('painted: the ground is the same in both games', x - 14, z - 30, x + 26, z - 30)
    s1 = (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
    check('the zoo was not sent again', s0 == s1, '%s -> %s' % (s0, s1))
    check('no error, nothing refused, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0') and both('MPZ.Coop.tStats.nRefused') == ('0', '0'), '%s / %s' % (both("MPZ.Coop.tStats.nError"), both("MPZ.Coop.tStats.nRefused")))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
