"""Checks of the guest's clock (simsync.lua) without the game: fast and slow PCs, a pause, the zoo sent again, and the speeds it sets: only those the
game itself knows, whose sound states it has (half, 1x, 2x, 5x).   Run: python clock_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
KNOWN = (0.5, 1, 2, 5)
def guest(idx=1):
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute("""CLOCK, RATE = 0, 1
    local M = setmetatable({ GetCash = function() return 0 end, HasUnlimitedCash = function() return false end, GetConservationCredits = function() return 0 end }, { __index = function() return function() end end })
    local t = { Year = function() return 0 end, Month = function() return 0 end, Prop = function() return CLOCK / 1000 end }
    local W = { money = M, weather = M, park = { GetTimeOfMonth = function() return t end, GetMonthDurationInSeconds = function() return 1000 end } }
    api = { world = { GetWorldAPIs = function() return W end }, time = { AcquireTimeScaler = function() return 1 end, SetTimeScaler = function(_, k) RATE = k end } }
    MPZ = { Coop = { H = {} }, sCoopPeer = "x", tTasks = {}, Speed = { hud = { nTimeScaleIndex = %d } } }""" % idx)
    L.execute(open(os.path.join(HERE, 'dev', 'simsync.lua'), encoding='utf8').read())
    return L, L.eval("function(c) MPZ.Coop.H.SIM({ 'SIM', tostring(c), '1', '0', '0', '0', '0' }) return RATE end")
def run(speed, sec, idx=1, late=0, pause=(), st=None, hiccup=0):
    """speed: seconds of game the guest really simulates in a second, at 1x"""
    L, sim, host = st or (*guest(idx), 0); g = L.globals(); base = (1, 2, 5)[idx - 1]
    if late: g.CLOCK = host - late
    errs, rates = [], []
    for t in range(sec):
        p = t in pause
        if not p: host += base
        rate = sim(host); errs.append(host - g.CLOCK); rates.append(rate * base)
        if not p: g.CLOCK += rate * base * speed - (hiccup if t % 60 == 30 else 0)
    return (L, sim, host), errs, rates
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + '   ' + str(info))
known = lambda rates: all(min(abs(r - k) for k in KNOWN) < 1e-6 for r in rates)
for sp in (1.0, 0.98, 0.65, 0.4, 1.02, 1.1):
    _, e, r = run(sp, 600, late=3); m = max(map(abs, e[60:])); one = sum(abs(x - 1) < 1e-6 for x in r[60:]) / len(r[60:])
    check('a PC that simulates %.2f s in a second: its clock stays near the host\'s, only at speeds the game knows' % sp, m < (4.5 if sp > 0.5 else 13) and known(r), 'furthest %.2f s, at the ordinary speed %.0f%% of the time' % (m, 100 * one))
    if 0.97 < sp < 1.03: check('... and nearly always at the ordinary one', one > 0.95, one)
_, e, r = run(1.0, 600); check('a PC that keeps up: its speed is never touched', set(r) == {1}, set(r))
_, e, r = run(1.0, 600, hiccup=0.5); check('... nor by a short stop now and then, until it has lost three seconds', sum(x != 1 for x in r) <= 6 and max(e) < 4.5, (sum(x != 1 for x in r), max(e)))
st, e, r = run(1.0, 60); st, e, r = run(1.0, 90, st=st, late=60); near = next(i for i, x in enumerate(e) if abs(x) < 3)
check('the zoo was loaded, the clock is a minute behind: caught up within 25 s, and it stays', near <= 25 and max(map(abs, e[30:])) < 3 and known(r), near)
st, e, r = run(1.0, 60, late=-20); check('twenty seconds ahead: it waits at half speed', max(map(abs, e[45:])) < 3 and min(r) == 0.5 and known(r), e[-1])
st, e, r = run(1.0, 300, pause=range(100, 200)); check('a pause changes nothing', set(r) == {1}, set(r))
for idx, late in ((2, 12), (2, -12), (3, 12), (3, -12)):
    st, e, r = run(1.0, 120, idx=idx, late=late); check('the players chose %dx, the clock is %d s off: still only speeds the game knows' % ((1, 2, 5)[idx - 1], late), known(r) and (abs(e[-1]) < 3 or idx == 3 and late > 0), (e[-1], sorted(set(r))))
# clocks read late: the host holds the terrain brush, each of its clocks waits 3 s behind the edits before the guest reads it
L, sim = guest(); g = L.globals(); host, rates = 0, []
for t in range(40): host += 1; g.CLOCK += sim(host)
for t in range(30): host += 1; L.execute('MPZ.SimSync.bLate = true'); r = sim(host - 6); rates.append(r); g.CLOCK += r
check('clocks read late, and told so: the speed does not move', set(rates) == {1}, set(rates))
L.execute('SAY = MPZ.SimSync.Say() MPZ.SimSync.Stop()'); check('the log is told how fast it runs; the session stops: ordinary speed', 'game speed set to 1.00' in L.eval('SAY') and g.RATE == 1, L.eval('SAY'))
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
