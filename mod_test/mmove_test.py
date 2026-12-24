"""A selection that holds path chunks, moved or copied with the game's tool for several objects: the chunks moved, turned,
copied, and moved together with plants. The other game finds its own chunks at the same places and moves them the same way;
the paths (and the plants) must come out the same in both games, with undo and redo in one step, without the zoo being sent
again.
    python mmove_test.py [pc that plays] [x] [z]"""
import sys, time
from tlib import *
from path2_test import path
from hand_test import grid, differ, same, syncs
# where the aloes of the test stand (a part's place is read from its entity; the numbers of the parts differ between the games)
POS = "(function() local W=api.world.GetWorldAPIs() local P,S,T=W.placement,W.scenery_puppets,W.transform local r={} for id=1,30000 do if P:GetPartResourceName(id)=='Plant_Candelabra_Aloe_Medium_01' then local e=S:PlacementIDToEntityID(id) if e then local p=T:CalculateWorldPosition(e) if math.abs(p:GetX()-(%s))<25 and math.abs(p:GetZ()-(%s))<25 then r[#r+1]=string.format('%%.1f,%%.1f,%%.1f',p:GetX(),p:GetY(),p:GetZ()) end end end end table.sort(r) return #r..': '..table.concat(r,' ') end)()"
def run(pc, var, script, table, sec=80):
    lua(pc, "%s return dofile('%s%s')" % (table, D, script), 5)
    r = ''
    for _ in range(sec // 2):
        time.sleep(2); r = val(pc, 'tostring(MPZ.%s)' % var)
        if r != 'running': break
    return r
def mm(pc, t): return run(pc, 'sMm', 't_mmove.lua', 'MPZ.tMm={%s}' % t)
def same_pos(name, sec=30):
    t = time.time(); a, b = both(POS)
    while a != b and time.time() - t < sec: time.sleep(3); a, b = both(POS)
    return check(name, a == b and a.startswith('3: '), 'PC1 %s  PC2 %s' % (a, b))
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (120.0, -330.0)
    BOX = (x - 20, z - 14, x + 20, z + 14)
    POS = POS % (x, z)
    s0 = syncs()
    r = path(pc, x - 15, z, x + 15, z, 1); print('     PC%d: %s' % (pc, r), flush=True)
    if not check('a path laid by PC%d' % pc, r.startswith('LAID'), r[:90]): sys.exit(1)
    time.sleep(6)
    same('the path is the same in both games', BOX)
    ok0 = int(val(pc, 'MPZ.Coop.tStats.nPathSame or 0') or 0)
    Y = 2.2
    OPS = (('two chunks moved', "tPts={{%s,%s,%s},{%s,%s,%s}},dx=2,dz=8" % (x - 10, Y, z, x - 6, Y, z), True),
           ('two chunks turned a quarter and moved', "tPts={{%s,%s,%s},{%s,%s,%s}},nYaw=90,dz=-9" % (x + 2, Y, z, x + 6, Y, z), False),
           ('a chunk copied', "tPts={{%s,%s,%s}},bClone=true,dx=3,dz=9" % (x + 11, Y, z), True))
    n = 0
    for name, t, undo in OPS:
        before = grid(pc, BOX)
        r = mm(pc, t); print('     PC%d: %s' % (pc, r), flush=True)
        if r == 'NO REPLY': check('the game of PC%d holds' % pc, False, 'no reply'); print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(1)
        if not check('%s by PC%d as the tool does' % (name, pc), r.startswith('DONE'), r[:110]): continue
        n += 1; time.sleep(5)
        k = differ(before, grid(pc, BOX))
        check('%s: the paths changed' % name, k > 0, '%d cell(s) changed' % k)
        same('%s: the same in both games' % name, BOX)
        if undo:
            lua(pc, "api.undo.Undo() return 1", 3); time.sleep(8)
            check('%s: after the undo, the paths as before' % name, differ(before, grid(pc, BOX)) == 0, '%d cell(s)' % differ(before, grid(pc, BOX)))
            same('%s: after the undo, the same in both games' % name, BOX)
            lua(pc, "api.undo.Redo() return 1", 3); time.sleep(8)
            same('%s: after the redo, the same in both games' % name, BOX)
    before = grid(pc, BOX)
    r = mm(pc, "tPts={{%s,%s,%s}},dx=0,dz=0" % (x + 11, Y, z)); print('     PC%d: %s' % (pc, r), flush=True)
    if check('a chunk dropped where it stood by PC%d' % pc, r.startswith('DONE'), r[:110]):
        n += 1; time.sleep(5)
        check('dropped where it stood: the paths did not change', differ(before, grid(pc, BOX)) == 0, '%d cell(s)' % differ(before, grid(pc, BOX)))
        same('dropped where it stood: the same in both games', BOX)
    # a chunk and three plants in one selection: one message for both, one step for undo
    r = run(pc, 'sGroup', 't_group.lua', "MPZ.tGroup={sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=3,x=%s,y=2.25,z=%s}" % (x - 16, z - 5), 40)
    time.sleep(8)
    if check('three plants placed by PC%d' % pc, r.startswith('done'), r[:80]) and same_pos('the plants are at the same places in both games'):
        before, pos0 = grid(pc, BOX), val(pc, POS)
        r = mm(pc, "tPts={{%s,%s,%s}},bGroup=true,dz=-7" % (x - 14, Y, z)); print('     PC%d: %s' % (pc, r), flush=True)
        if check('a chunk and the plants moved together by PC%d' % pc, r.startswith('DONE') and 'parts=3' in r, r[:110]):
            n += 1; time.sleep(6)
            check('together: the paths changed and the plants went with them', differ(before, grid(pc, BOX)) > 0 and val(pc, POS) != pos0, '%d cell(s); plants %s -> %s' % (differ(before, grid(pc, BOX)), pos0, val(pc, POS)))
            same('together: the paths are the same in both games', BOX); same_pos('together: the plants are at the same places in both games')
            lua(pc, "api.undo.Undo() return 1", 3); time.sleep(10)
            check('together: one undo takes back the paths and the plants', differ(before, grid(pc, BOX)) == 0 and val(pc, POS) == pos0 and both('tostring(api.undo.CanUndo())')[0] == both('tostring(api.undo.CanUndo())')[1], '%d cell(s), plants %s' % (differ(before, grid(pc, BOX)), val(pc, POS)))
            same('together: after the undo, the paths are the same in both games', BOX); same_pos('together: after the undo, the plants too')
            lua(pc, "api.undo.Redo() return 1", 3); time.sleep(10)
            same('together: after the redo, the paths are the same in both games', BOX); same_pos('together: after the redo, the plants too')
    time.sleep(4)
    same('at the end, the paths are the same in both games, seen closer', BOX, 0.5)
    ok1 = int(val(pc, 'MPZ.Coop.tStats.nPathSame or 0') or 0)
    check('the other game looked at its paths after each change and found them the same', n > 0 and ok1 - ok0 >= n, '%d times for %d changes' % (ok1 - ok0, n))
    check('the zoo was not sent again', s0 == syncs(), '%s -> %s' % (s0, syncs()))
    check('no error, nothing refused, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0') and both('MPZ.Coop.tStats.nRefused') == ('0', '0'), '%s / %s' % (both("MPZ.Coop.tStats.nError"), both("MPZ.Coop.tStats.nRefused")))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
