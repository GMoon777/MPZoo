"""Offline test: three players build, move, delete and undo at the same time, with nobody sent the zoo again. Whatever the crossing messages leave
different is put right in the background: afterwards the three zoos are the same, nobody has loaded and nobody was told to synchronise. The real
link.lua, coop.lua, driftsync.lua and heal.lua.    python quiet_test.py [first seed] [how many]"""
import os, sys
ARGS = [int(x) for x in sys.argv[1:]] + [None, None]; sys.argv = sys.argv[:1]
HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]   # (its place and its helpers)
exec(src)
CODE = [open(os.path.join(DEV, f + '.lua'), encoding='utf-8').read() for f in ('driftsync', 'heal')]
OLD = os.environ.get('OLD')
SUM = dict(fixes=0, undos=0, told=0)
def drill(G, frames, loads):
    for L in G.values():
        L.execute('MPZ.bAutoLoad = nil MPZ.Lobby.SAID = {}')
        for c in CODE: L.execute(c)
    l0 = loads(); frames(200)
    for L in G.values(): L.execute('PLAY = 0.05 UNDOS = true HOT = %s' % HOT)
    frames(2400)
    for L in G.values(): L.execute('PLAY = nil')
    frames(200); zoo = lambda k: G[k].eval('zoo()').split()
    d0 = [len(set(zoo(0)) ^ set(zoo(k))) for k in (1, 2)]
    for _ in range(14):
        frames(600)
        if zoo(0) == zoo(1) == zoo(2): break
    said = [str(s) for L in G.values() for s in L.globals().MPZ.Lobby.SAID.values() if 'ynchronis' in str(s)]
    log = [str(x) for L in G.values() for x in L.globals().MPZ['LOG'].values()]
    SUM['fixes'] += sum('put right piece' in x for x in log); SUM['undos'] += sum('taken away by its place' in x for x in log); SUM['told'] += len(said)
    n = 'seed %d%s: ' % (SEED9, ' (same few objects)' if HOT != 'nil' else '')
    check(n + 'the three zoos are the same (%s different when the building ended)' % d0, zoo(0) == zoo(1) == zoo(2), [sorted(set(zoo(0)) ^ set(zoo(k))) for k in (1, 2)])
    check(n + 'nobody loaded, nobody was told to synchronise', loads() == l0 and not said, (l0, loads(), said[:2]))
    check(n + 'no crash', not any(list(L.globals().CRASHES.values()) for L in G.values()))
for HOT in ('nil', '6'):
    for SEED9 in range(ARGS[0] or 1, (ARGS[0] or 1) + (ARGS[1] or 6)): run(SEED9, 5, 0, 0, 0)
print('rounds of repairs, undos by place, told:', SUM)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
