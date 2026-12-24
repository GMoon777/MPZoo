"""Two lakes joined into one, and a lake cut in two where it is pinched, with the marks of the game's terrain tool. The other
game names the lakes by where they are filled and asks its own game the same; the lakes and the ground must come out the
same in both games, with undo and redo, without the zoo being sent again.
    python lake_test.py [pc that plays] [x] [z] [gap between the two hollows]"""
import sys, time
from tlib import *
from path2_test import line, same
from water_test import run, water, lakes, count, ground
def lakeop(pc, what, x, z, extra=''):
    return run(pc, 'sLo', 't_lakeop.lua', "MPZ.tLo={sDo='%s',x=%s,y=%s,z=%s,nR=1%s}" % (what, x, level(pc, x, z), z, extra), 60)
def level(pc, x, z):
    """the height of the water of the lake filled within 3 m of this place (the ground there when there is none)"""
    r = lua(pc, "local gt=api.world.GetWorldAPIs().gameterrain for _,id in pairs(gt:GetAllLakes()) do local f=gt:GetLakeFillPoint(id) if math.abs(f:GetX()-(%s))<3 and math.abs(f:GetZ()-(%s))<3 then return string.format('%%.2f',f:GetY()) end end return 'none'" % (x, z), 5)[0]
    return r if r != 'none' else ground(pc, x, z)
def syncs(): return (val(1, 'MPZ.Link.nSyncs'), val(2, 'MPZ.Link.nSyncs'))
def done():
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
    sys.exit(0 if all(r[1] for r in RES) else 1)
if __name__ == '__main__':
    a = sys.argv[1:]
    pc = int(a[0]) if a else 1
    x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (330.0, -330.0)
    GAP = float(a[3]) if len(a) > 3 else 6.0
    LN = (x, z - 10, x, z + GAP + 10)
    s0 = syncs()
    n0 = count(lakes('at the start: the same lakes in both games'))
    # two narrow hollows side by side, water in each: the game offers to join two lakes whose banks are within 4 m
    for k, zz in enumerate((z, z + GAP)):
        for i in range(4):
            r = run(pc, 'sStroke', 't_stroke.lua', "MPZ.tStroke={x=%s,y=%s,z=%s,n=6,nStep=1.5,nRadius=4,nStrength=-0.7}" % (x - 4, ground(pc, x, zz), zz), 60)
        check('hollow %d dug by PC%d' % (k + 1, pc), r == 'DONE 6', r[:90])
    time.sleep(5)
    for k, zz in enumerate((z, z + GAP)):
        r = water(pc, 'add', x, zz); print('     PC%d: %s' % (pc, r), flush=True)
        if not check('water put in hollow %d' % (k + 1), r.startswith('DONE'), r[:90]): done()
        time.sleep(4)
    lakes('two lakes, the same in both games', want=n0 + 2)
    same('the ground is the same in both games', *LN)
    ok0 = int(val(pc, 'MPZ.Coop.tStats.nLakeSame or 0') or 0)
    n = 0
    # 1. joined, as the click on the mark between two lakes does
    r = lakeop(pc, 'join', x, z, ',x2=%s,z2=%s' % (x, z + GAP / 2)); print('     PC%d: %s' % (pc, r), flush=True)
    if not check('the two lakes joined by PC%d as the tool does' % pc, r.startswith('DONE'), r[:120]): done()
    n += 1; time.sleep(8)
    lakes('joined: one lake, the same in both games', want=n0 + 1)
    same('joined: the ground is the same in both games', *LN)
    lua(pc, "api.undo.Undo() return 1", 3); time.sleep(10)
    lakes('joined: after the undo, two lakes again in both games', want=n0 + 2)
    same('joined: after the undo, the ground is the same in both games', *LN)
    lua(pc, "api.undo.Redo() return 1", 3); time.sleep(10)
    lakes('joined: after the redo, one lake in both games', want=n0 + 1)
    same('joined: after the redo, the ground is the same in both games', *LN)
    # 2. the channel narrowed with the brush that shrinks a lake, until the game offers to cut the lake there
    lv, info = level(pc, x, z + GAP), ''
    for k in range(3):
        r = run(pc, 'sStroke', 't_stroke.lua', "MPZ.tStroke={x=%s,y=%s,z=%s,xl=%s,zl=%s,nLakeR=1,n=5,nStep=1.0,nRadius=3,nStrength=0.6,bLake=true,bTracker=true,bKeep=true,sBrush='shrink'}" % (x - 2, lv, z + GAP / 2, x, z), 60)
        time.sleep(3)
        info = lua(pc, "local t=MPZ.oTrk if not t then return 'no tracker' end local ok,i=pcall(function() return t:GetValidatedInfo() end) return (ok and type(i)=='table') and 'pinched' or 'not yet'", 5)[0]
        print('     PC%d: shrink stroke %d %s, %s' % (pc, k + 1, r[:60], info), flush=True)
        if info == 'pinched' or not r.startswith('DONE'): break
    check('the channel narrowed by PC%d with the brush that shrinks a lake' % pc, r == 'DONE 5', r[:90])
    time.sleep(6)
    lakes('narrowed: the same lakes in both games')
    same('narrowed: the ground is the same in both games', *LN)
    # 3. cut, as the click on the mark of the pinch point does
    if check('the game offers to cut the lake where it got pinched', info == 'pinched', info):
        r = lakeop(pc, 'split', x, z); print('     PC%d: %s' % (pc, r), flush=True)
        if check('the lake cut by PC%d as the tool does' % pc, r.startswith('DONE'), r[:120]):
            n += 1; time.sleep(8)
            cut = lakes('cut: the same lakes in both games')
            same('cut: the ground is the same in both games', *LN)
            lua(pc, "api.undo.Undo() return 1", 3); time.sleep(10)
            lakes('cut: after the undo, one lake in both games', want=n0 + 1)
            same('cut: after the undo, the ground is the same in both games', *LN)
            lua(pc, "api.undo.Redo() return 1", 3); time.sleep(10)
            again = lakes('cut: after the redo, the same lakes in both games')
            check('cut: the redo gives the lakes of the cut', again == cut, '%s / %s' % (again[:60], cut[:60]))
            same('cut: after the redo, the ground is the same in both games', *LN)
    else: lua(pc, "if MPZ.oTrk then pcall(function() MPZ.oTrk:ReleaseContents() end) MPZ.oTrk=nil end return 1", 3)
    time.sleep(4)
    ok1 = int(val(pc, 'MPZ.Coop.tStats.nLakeSame or 0') or 0)
    check('the other game looked at its lakes after each change and found them the same', n > 0 and ok1 - ok0 >= n, '%d times for %d changes' % (ok1 - ok0, n))
    check('the zoo was not sent again', s0 == syncs(), '%s -> %s' % (s0, syncs()))
    check('no error, nothing refused, the games hold', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0') and both('MPZ.Coop.tStats.nRefused') == ('0', '0'), '%s / %s' % (both("MPZ.Coop.tStats.nError .. ' err ' .. MPZ.Coop.tStats.nRefused .. ' ref'")))
    done()
