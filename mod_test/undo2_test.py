"""Two PCs: undo and redo when the two players act at the same moment. Each game then has its last steps in another order, and Ctrl+Z took back
another change there than here. What is received waits (N.poll says nothing came) while both act, so that the two actions surely cross. After each
undo and redo: the same parts and the same ground in both games, and the zoo is never sent.      python undo2_test.py [x] [z]"""
import sys, threading, time
from tlib import *
from path2_test import line, diff
from hand_test import syncs
X, Z = (float(sys.argv[1]), float(sys.argv[2])) if len(sys.argv) > 2 else (140.0, -330.0)
NAME = 'Plant_Candelabra_Aloe_Medium_01'
COUNT = "(function() local P,n=api.world.GetWorldAPIs().placement,0 for id=1,30000 do if P:GetPartResourceName(id) then n=n+1 end end return n end)()"
REST = "tostring(MPZ.Coop.bBusy or api.undo.IsBusy() or #MPZ.Coop.tInject>0 or MPZ.sGroup=='running' or MPZ.sStroke=='running' or false)"
def two(f1, f2):
    t = [threading.Thread(target=f) for f in (f1, f2)]; [x.start() for x in t]; [x.join() for x in t]
def quiet(sec=40):
    t = time.time(); k = 0
    while time.time() - t < sec and k < 3: k = k + 1 if both(REST) == ('false', 'false') else 0; time.sleep(0.4)
def plants(pc, dz, n): lua(pc, "MPZ.tGroup={sOp='PLACE',sName='%s',n=%d,x=%s,y=2.25,z=%s} return dofile('%st_group.lua')" % (NAME, n, X, Z + dz, D), 3)
def stroke(pc, dz): lua(pc, "MPZ.tStroke={x=%s,y=2.2,z=%s,n=8,nStep=0.8,nRadius=4,nStrength=0.3} return dofile('%st_stroke.lua')" % (X, Z + dz, D), 3)
def ask(pc, k): lua(pc, 'if not api.undo.IsBusy() and api.undo.Can%s() then api.undo.%s() end return 1' % (k, k), 3)
POLL = {True: "local N=getmetatable(MPZ.Coop.N).__index if not MPZ.fnPoll0 then MPZ.fnPoll0=N.poll N.poll=function() return -1 end end return 1", False: "if MPZ.fnPoll0 then getmetatable(MPZ.Coop.N).__index.poll=MPZ.fnPoll0 MPZ.fnPoll0=nil end return 1"}
def hold(b): two(*[lambda pc=pc: lua(pc, POLL[b], 3) for pc in (1, 2)])
def crossed(f1, f2):
    """both act, neither hears of the other until both are done"""
    hold(True)
    try:
        two(f1, f2); t = time.time()
        while time.time() - t < 6 and both("tostring(MPZ.sGroup=='running' or MPZ.sStroke=='running' or api.undo.IsBusy())") != ('false', 'false'): time.sleep(0.2)
        time.sleep(0.3)
    finally: hold(False)
    quiet()
def same(name, want=None):
    for _ in range(5):
        p = both(PARTS); c = both(COUNT); g = [diff(line(1, X + 3, z0, X + 3, z0 + 40), line(2, X + 3, z0, X + 3, z0 + 40)) for z0 in (Z - 20,)]
        ok = p[0] == p[1] and '/' in p[0] and g[0][0] == 0 and (want is None or c[0] == str(want))
        if ok: break
        time.sleep(1.5)
    return check(name, ok, 'parts %s %s%s, ground %s' % (c[0], c[1], '' if want is None else ' (%s expected)' % want, g[0]))
# what an earlier test did in this zoo cannot be undone any more: only the steps of this one are
CLEAR = "api.undo.ClearHistory({}) local U=MPZ.Coop.Own.US() U.tOwn=nil U.tSteps,U.tUndone,U.tOpen={},{},nil return tostring(api.undo.CanUndo())"
t0 = time.time(); s0 = syncs(); quiet(); print('steps left:', lua(1, CLEAR, 3)[0], lua(2, CLEAR, 3)[0]); time.sleep(1); n0 = int(val(1, COUNT)); r0 = both('MPZ.Coop.tStats.nRefused')
same('before', n0)
two(*[lambda pc=pc: lua(pc, 'MPZ.bNoOwnUndo = true return 1', 3) for pc in (1, 2)])   # (the last step of the game, whoever made it: what the names of the steps are for)
for pc in (1, 2):
    o = 3 - pc
    crossed(lambda: plants(1, 0, 3), lambda: plants(2, 4, 5)); same('plants of both players that crossed', n0 + 8)
    ask(pc, 'Undo'); time.sleep(0.5); quiet(); same('... one undo by PC%d' % pc)
    for _ in range(2): ask(pc, 'Redo'); time.sleep(0.5); quiet()
    same('... done again: all of them are back', n0 + 8)
    for _ in range(2): ask(o, 'Undo'); time.sleep(0.5); quiet()
    same('... undone by the other player: as before', n0)
    crossed(lambda: plants(pc, 0, 4), lambda: stroke(o, 0)); same('plants and a stroke of the ground that crossed', n0 + 4)
    ask(o, 'Undo'); time.sleep(0.5); quiet(); same('... one undo by PC%d' % o)
    for _ in range(2): ask(o, 'Redo'); time.sleep(0.5); quiet()
    same('... done again', n0 + 4)
    crossed(lambda: ask(1, 'Undo'), lambda: ask(2, 'Undo')); same('both undo at the same moment')
    crossed(lambda: ask(pc, 'Undo'), lambda: plants(o, 8, 2)); same('an undo that crosses new plants')
    plants(pc, 12, 1); time.sleep(1); quiet(); ask(pc, 'Undo'); time.sleep(0.5); quiet()
    crossed(lambda: ask(pc, 'Redo'), lambda: plants(o, 16, 2)); same('a redo that crosses new plants')
    for _ in range(12):
        if val(1, COUNT) == str(n0) and diff(line(1, X + 3, Z - 20, X + 3, Z + 20), line(2, X + 3, Z - 20, X + 3, Z + 20))[0] == 0: break
        ask(1, 'Undo'); time.sleep(0.4); quiet()
    same('everything undone', n0)
two(*[lambda pc=pc: lua(pc, 'MPZ.bNoOwnUndo = nil return 1', 3) for pc in (1, 2)])
# Ctrl+Z takes back what this player did, whatever the other one built since (ownundo.lua)
for pc in (1, 2):
    o = 3 - pc
    def one(who, k): ask(who, k); time.sleep(1); quiet()
    plants(pc, 0, 3); time.sleep(1); quiet(); plants(o, 4, 5); time.sleep(1); quiet(); same('PC%d plants, then PC%d' % (pc, o), n0 + 8)
    one(pc, 'Undo'); same('... Ctrl+Z by PC%d takes its own away' % pc, n0 + 5); one(pc, 'Redo'); same('... Ctrl+Y brings them back', n0 + 8); one(pc, 'Undo'); same('... and away', n0 + 5)
    one(pc, 'Undo'); same('... nothing of its own is left: the other loses nothing', n0 + 5); one(o, 'Undo'); same('... PC%d takes back its own' % o, n0)
crossed(lambda: plants(1, 0, 3), lambda: plants(2, 4, 5)); crossed(lambda: ask(1, 'Undo'), lambda: ask(2, 'Undo')); same('both plant, then both undo, at the same moment', n0)
check('the zoo was never sent', syncs() == s0, '%s -> %s' % (s0, syncs())); r = both('MPZ.Coop.tStats.nRefused'); check('nothing refused', r == r0, '%s -> %s' % (r0, r))
check('both games hold', alive(1) and alive(2)); sys.exit(0 if summary(t0) else 1)
