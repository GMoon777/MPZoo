"""Checks of the guest's clock (simsync.lua) without the game: fast and slow PCs, a pause, the zoo sent again. Run: python clock_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
def guest():
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute("""CLOCK, RATE = 0, 1
    local M = setmetatable({ GetCash = function() return 0 end, HasUnlimitedCash = function() return false end, GetConservationCredits = function() return 0 end }, { __index = function() return function() end end })
    local t = { Year = function() return 0 end, Month = function() return 0 end, Prop = function() return CLOCK / 1000 end }
    local W = { money = M, weather = M, park = { GetTimeOfMonth = function() return t end, GetMonthDurationInSeconds = function() return 1000 end } }
    api = { world = { GetWorldAPIs = function() return W end }, time = { AcquireTimeScaler = function() return 1 end, SetTimeScaler = function(_, k) RATE = k end } }
    MPZ = { Coop = { H = {} }, sCoopPeer = "x", tTasks = {} }""")
    L.execute(open(os.path.join(HERE, 'dev', 'simsync.lua'), encoding='utf8').read())
    return L, L.eval("function(c) MPZ.Coop.H.SIM({ 'SIM', tostring(c), '1', '0', '0', '0', '0' }) return RATE end")
def run(speed, sec, st=None, late=0, pause=()):
    """speed: seconds of game the guest really simulates in a second"""
    L, sim, host = st or (*guest(), 0); g = L.globals()
    if late: g.CLOCK = host - late
    errs = []
    for t in range(sec):
        p = t in pause
        if not p: host += 1
        rate = sim(host); errs.append(host - g.CLOCK)   # seen when the host's clock arrives
        if not p: g.CLOCK += rate * speed
    return (L, sim, host), errs
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + '   ' + str(info))
for sp in (1.0, 0.98, 0.65, 0.4, 1.02):
    _, e = run(sp, 240, late=3); check('PC qui simule %.2f s par seconde : a l\'heure en 1 min (1 min 30 sous 8 images/s)' % sp, max(map(abs, e[60 if sp > 0.5 else 90:])) < 0.4, 'ecart max %.2f s, a la fin %.2f s' % (max(map(abs, e[60 if sp > 0.5 else 90:])), e[-1]))
st, e = run(0.65, 200); k = st[0].eval('MPZ.SimSync.nSlow'); st, e = run(0.65, 300, st, pause=range(300)); k2 = st[0].eval('MPZ.SimSync.nSlow')
check('une longue pause n\'apprend rien', abs(k - k2) < 0.02, (round(k, 3), round(k2, 3)))
st, e = run(0.65, 60, st); check('... et la reprise se fait sans a-coup', max(map(abs, e)) < 0.4, round(max(map(abs, e)), 2))
st, e = run(0.65, 90, st, late=20); check('zoo renvoye, 20 s de retard : rattrape en 40 s', max(map(abs, e[40:])) < 0.5, round(max(map(abs, e[40:])), 2))
k = st[0].eval('MPZ.SimSync.nSlow'); st[0].execute(open(os.path.join(HERE, 'dev', 'simsync.lua'), encoding='utf8').read()); check('zoo recharge : la lenteur apprise est gardee', st[0].eval('MPZ.SimSync.nSlow') == k and k > 0.3, round(k, 2))
st, e = run(1.0, 120, st); check('le PC redevient rapide : pas d\'avance durable', max(map(abs, e[60:])) < 0.4, round(max(map(abs, e)), 2))
# clocks read late: the host holds the terrain brush, each of its clocks waits 3 s behind the edits before the guest reads it
def late(told, sec=30, age=3.0):
    L, sim = guest(); g = L.globals(); host = 0
    for t in range(40): host += 1; g.CLOCK += sim(host)
    rates = []
    for t in range(sec):
        host += 1
        if told: L.execute('MPZ.SimSync.bLate = true')   # (what coop.lua says of a clock that waited)
        r = sim(host - age); rates.append(r); gap = host - g.CLOCK; g.CLOCK += r   # (the gap, seen as in run(): before the second passes)
    for t in range(20): host += 1; r = sim(host); end = host - g.CLOCK; g.CLOCK += r
    return rates, gap, end
r0, gap0, _ = late(False)
check('horloges lues en retard, prises telles quelles : la simulation s\'arrete presque (le defaut vu a la main)', min(r0) < 0.6 and abs(gap0) > 2, 'vitesse mini %.2f, ecart %.1f s' % (min(r0), gap0))
r1, gap1, end1 = late(True)
check('horloges lues en retard, signalees : la vitesse ne bouge pas', min(r1) > 0.95 and max(r1) < 1.05, 'vitesse %.2f a %.2f' % (min(r1), max(r1)))
check('... l\'horloge reste a l\'heure pendant le coup de pinceau et apres', abs(gap1) < 0.3 and abs(end1) < 0.3, 'ecart %.2f s puis %.2f s' % (gap1, end1))
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
