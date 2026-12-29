"""Two PCs: a new objective of a career makes each game forget its steps for undo, at its own moment (0.5.15). The two calls the game's story makes are
made here in one game, then in the other: an undo in between must leave both games the same, and the zoo is never sent.      python undo15_test.py"""
import sys, threading, time
from tlib import *
from hand_test import syncs
X, Z = 140.0, -330.0
NAME = 'Plant_Candelabra_Aloe_Medium_01'
COUNT = "(function() local P,n=api.world.GetWorldAPIs().placement,0 for id=1,30000 do if P:GetPartResourceName(id) then n=n+1 end end return n end)()"
REST = "tostring(MPZ.Coop.bBusy or api.undo.IsBusy() or #MPZ.Coop.tInject>0 or MPZ.sGroup=='running' or false)"
def two(f1, f2):
    t = [threading.Thread(target=f) for f in (f1, f2)]; [x.start() for x in t]; [x.join() for x in t]
def quiet(sec=40):
    t = time.time(); k = 0
    while time.time() - t < sec and k < 3: k = k + 1 if both(REST) == ('false', 'false') else 0; time.sleep(0.4)
def plants(pc, dz, n): lua(pc, "MPZ.tGroup={sOp='PLACE',sName='%s',n=%d,x=%s,y=2.25,z=%s} return dofile('%st_group.lua')" % (NAME, n, X, Z + dz, D), 3); time.sleep(1); quiet()
def key(pc, k): lua(pc, 'if not api.undo.IsBusy() and api.undo.Can%s() then api.undo.%s() end return 1' % (k, k), 3)
def ask(pc, k): key(pc, k); time.sleep(1); quiet()
STORY = "api.undo.Checkpoint({}) api.undo.ClearHistory({}) return tostring(api.undo.CanUndo())"
def story(pc): r = lua(pc, STORY, 3)[0]; time.sleep(0.5); quiet(); return r
POLL = {True: "local N=getmetatable(MPZ.Coop.N).__index if not MPZ.fnPoll0 then MPZ.fnPoll0=N.poll N.poll=function() return -1 end end return 1", False: "if MPZ.fnPoll0 then getmetatable(MPZ.Coop.N).__index.poll=MPZ.fnPoll0 MPZ.fnPoll0=nil end return 1"}
def hold(b): two(*[lambda pc=pc: lua(pc, POLL[b], 3) for pc in (1, 2)])
def crossed(f1, f2):
    hold(True)
    try: two(f1, f2); time.sleep(1.5)
    finally: hold(False)
    time.sleep(1); quiet()
def same(name, want):
    for _ in range(5):
        p = both(PARTS); c = both(COUNT); ok = p[0] == p[1] and '/' in p[0] and c[0] == c[1] == str(want)
        if ok: break
        time.sleep(1.5)
    return check(name, ok, 'parts %s %s (%d expected)' % (c[0], c[1], want))
t0 = time.time(); quiet(); s0 = syncs(); r0 = both('MPZ.Coop.tStats.nRefused'); e0 = both('MPZ.Coop.tStats.nError'); n = int(val(1, COUNT)); same('before', n)
for pc in (1, 2):
    o = 3 - pc; print('--- the objective comes first on PC%d' % pc)
    plants(1, 0, 3); plants(2, 4, 5); n += 8; same('both plant', n)
    check('PC%d forgets its steps' % pc, story(pc) == 'false')
    ask(o, 'Undo'); same('... Ctrl+Z by PC%d, whose game still has them: nothing goes' % o, n)
    time.sleep(8.5)   # (a second press within 8 s means "the last step, whoever made it")
    ask(o, 'Undo'); time.sleep(1); ask(o, 'Undo'); same('... pressed twice: nothing either', n)
    plants(o, 8, 2); same('... PC%d builds again' % o, n + 2); ask(o, 'Undo'); same('... that is undone', n); ask(o, 'Redo'); same('... and done again', n + 2); n += 2
    story(o); time.sleep(8.5); ask(pc, 'Undo'); same('the objective comes on PC%d too: what is older stays' % o, n)
    plants(pc, 12, 2); ask(pc, 'Undo'); same('... and what is newer is undone', n)
    plants(o, 16, 3); n += 3; crossed(lambda: story(pc), lambda: key(o, 'Undo')); same('the objective on PC%d and a Ctrl+Z by PC%d at the same moment: the plants are there' % (pc, o), n)
    story(1); story(2)
check('the zoo was never sent', syncs() == s0, '%s -> %s' % (s0, syncs())); r = both('MPZ.Coop.tStats.nRefused'); check('nothing refused, no error', r == r0 and both('MPZ.Coop.tStats.nError') == e0, '%s -> %s' % (r0, r))
check('both games hold', alive(1) and alive(2)); sys.exit(0 if summary(t0) else 1)
