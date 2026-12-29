"""A player leaves for the planet hub while another player builds, again and again (the real link.lua and coop.lua, the game closed). The game waits for its
own tools to close, shows the hub, and keeps the zoo in the background. A preview made or finished there stays open in the zoo for ever: from then on this
game refused everything the others built (three times in one evening, 27/12/2026). At the end the three zoos must be the same and nothing may be refused.
Also: a guest whose game says for an hour that it still places animals gets the host's zoo when its player asks.   python hub_going_test.py [seeds]"""
import os, sys
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
import random_test as R
src = open(os.path.join(HERE, 'simulated', 'random_test.py'), encoding='utf8').read()
body = src[src.index('def run('):src.index("if __name__ == '__main__'")]
a, b = body.index("        cfg = 'PLAY"), body.index("        setall('PLAY = nil')")
body = (body[:a] + "        T = scene(G, frames)\n" + body[b:]).replace('return dict(', 'return dict(t=T, ').replace('def run(seed, secs, undos, hot, crash, share=0, flaky=0)', 'def run(seed, scene)')
exec(body, R.__dict__)
# the hub as the game shows it: its HUD waits for the tools to close (the saves' own function), then the other world becomes the active one
R.MOCK += r'''
AWAY, GHOST, NPREV = false, false, 0
local SA = { WaitForEditorsToClose = function() api.undo = api.undo closeAll() for _ = 1, 3 do coroutine.yield() end end }
package.preload["Windows.SaveAgent"] = function() return SA end
function closeAll() require("Editors.Shared.BaseEditMode").SetNewMode("Select") end
local U = api.undo
do
  local p, c, x, i = U.PreviewChangeList, U.CommitPreview, U.CancelPreview, U.IsPreviewingChangeList
  U.PreviewChangeList = function(...) if GHOST then return nil, nil end if AWAY then NAWAY = (NAWAY or 0) + 1 end return p(...) end
  U.CommitPreview = function(pt) if AWAY then GHOST = true NAWAY = (NAWAY or 0) + 1 end return c(pt) end
  U.CancelPreview = function(pt) if AWAY then GHOST = true NAWAY = (NAWAY or 0) + 1 end return x(pt) end
  U.IsPreviewingChangeList = function() return GHOST or i() end
end
api.world.GetActive = function() return AWAY and "StartScreenGlobe" or "sandbox" end
api.world.IsLoaded = function() return true end
local coHud, f0 = nil, frame
function goHub(n) coHud = coroutine.create(function() PLAY0, PLAY = PLAY, nil local t = nFrame SA:WaitForEditorsToClose() NWAIT = math.max(NWAIT or 0, nFrame - t) AWAY = true for _ = 1, n do coroutine.yield() end AWAY = false PLAY = PLAY0 end) end
function frame(dt) if coHud then local ok, e = coroutine.resume(coHud) if not ok then error(e) end if coroutine.status(coHud) == "dead" then coHud = nil end end return f0(dt) end
'''
ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)))
def scene(who, undos):
    def f(G, frames):
        for g in G.values(): g.execute('PLAY, UNDOS = 0.4, %s' % undos)
        for i in range(14):
            frames(40 + 13 * i % 37)
            G[who].execute('if not LOADING then goHub(%d) end' % (60 + 31 * i % 170))
            frames(420)
        g = G[who].globals()
        f.away, f.ghost, f.wait = g.NAWAY, g.GHOST, g.NWAIT
        f.blocked = [s for L in G.values() for s in L.globals().MPZ.LOG.values() if 'BLOCKED' in str(s) or 'never ended' in str(s)]
        f.why = [str(x)[:170] for L in G.values() for x in L.globals().MPZ.LOG.values() if any(w in str(x) for w in ('gets the zoo again', 'asks for the zoo', 'UNCOVERED', 'uncovered', 'NOT COVERED', 'not the host', 'refused', 'REFUSED'))][-8:]
        f.trips = sum('back in the zoo' in str(s) for s in G[who].globals().MPZ.LOG.values())
    return f
waits = []
for seed in range(1, 1 + int((sys.argv + ['20'])[1])):
    for who in (1, 0):
        s = scene(who, 'false'); r = R.run(seed, s); nm = 'seed %d, %s goes: ' % (seed, 'a guest' if who else 'the host')
        check(nm + '%d trips, nothing is made or finished while the zoo is in the background' % s.trips, s.trips >= 12 and not s.away and not s.ghost, (s.trips, s.away, s.ghost))
        check('... no preview left open, nothing refused for it', not s.blocked, s.blocked[:2])
        waits.append(s.wait or 0)
        check('... the hub opens within four seconds (%s frames)' % s.wait, s.wait and s.wait < 80, s.wait)
        check('... all three end with the same zoo, nobody loads it again', not any(r['diff']) and not r['crashes'] and r['state'] == ['idletrue'] * 3 and list(r['loads']) == [0, 0], (r['diff'], r['state'], r['crashes'][:2], r['loads'], s.why))
check('the way to the hub did wait for a change being made', max(waits) > 6, waits)
# the same with undo and redo: a guest may be given the zoo again here (heal.lua, which spares that, is not in this test), and what was still on its way
# must not be made a second time in the new zoo, nor be missing from it
for seed in range(1, 1 + int((sys.argv + ['20'])[1])):
    for who in (1, 0):
        r = R.run(seed, scene(who, 'true'))
        check('seed %d, %s goes, with undo: all three end with the same zoo' % (seed, 'a guest' if who else 'the host'), not any(r['diff']) and not r['crashes'] and r['state'] == ['idletrue'] * 3, (r['diff'], r['state'], r['crashes'][:2]))
def placing(click):
    def f(G, frames):
        l0 = [G[1].eval('LOADS'), 0]
        for i in range(30):
            if i % 5 == 0: G[1].execute('MPZ.Link.Send("HANDOFF|PLACING")') if G[1].eval('MPZ.Link.Send ~= nil') else G[1].execute('MPZ.Coop.N.send("HANDOFF|PLACING")')
            if i == 2 and click: G[1].execute('MPZ.Coop.N.send("RESYNC|ASK|the player clicked")')
            frames(20 * 10)
            if G[1].eval('LOADS') > l0[0] and not l0[1]: l0[1] = (i + 1) * 10 - 20
        f.at = l0[1]; f.log = [str(s) for s in G[0].globals().MPZ.LOG.values() if 'to place' in str(s) or 'asks for the zoo' in str(s)]
    return f
s = placing(True); r = R.run(5, s); check('a guest that says it still places animals: its player clicks, the zoo is there after a minute (%s s)' % s.at, 60 <= s.at <= 110, (s.at, s.log))
s = placing(False); r = R.run(5, s); check('... nobody clicked: no zoo is sent', not s.at, (s.at, s.log))
# the session ends while the player is in the hub: the money receiver belongs to the zoo's world; asked elsewhere the real game stops (29/12/2026, 4 of 4)
R.MOCK += "NREG, NUNREG, BADUN, NPAID = 0, 0, 0, 0 api.messaging = { MsgType_CashSpentMessage = 7, RegisterReceiver = function(n, f) if n == 7 then NREG = NREG + 1 RCV = f end end, UnregisterReceiver = function() NUNREG = NUNREG + 1 if AWAY then BADUN = BADUN + 1 end end }\n"
def stopped(away):
    def f(G, frames):
        frames(60); G[1].execute('AWAY = %s' % away); f.reg = G[1].eval('NREG')
        G[1].execute('local p = MPZ.Coop.HD.paid MPZ.Coop.HD.paid = function(...) NPAID = NPAID + 1 return p(...) end MPZ.Coop.Uninstall() if RCV then RCV({ { nDelta = -5 } }) end')
        g = G[1].globals(); f.un, f.bad, f.paid = g.NUNREG, g.BADUN, g.NPAID
        raise StopIteration
    return f
for away in ('true', 'false'):
    s = stopped(away)
    try: R.run(1, s)
    except StopIteration: pass
    check('the session ends %s: the money receiver is %s, and does nothing after' % (('in the hub', 'left alone') if away == 'true' else ('in the zoo', 'taken away')), s.reg == 1 and s.bad == 0 and s.un == (away == 'false') and s.paid == 0, (s.reg, s.un, s.bad, s.paid))
print('%d / %d' % (ok, n)); sys.exit(ok != n)
