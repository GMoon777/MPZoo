"""Three players who buy and send animals at the same moment (dev/link.lua with the real dev/driftsync.lua), the game closed: nobody waits for a turn,
nothing is lost, every bill is paid once, no zoo is loaded; when a whole zoo has to change hands all the same, it waits until the others are done.
The small game is that of arrive_test.py; it says nothing about how the real game makes an animal.   python together_test.py"""
import os, sys
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
arrive = open(os.path.join(HERE, 'simulated', 'arrive_test.py'), encoding='utf8').read()
arrive = arrive[:arrive.index("\ngame(0); G[0].execute('PARK")]
def put(a, b):
    global arrive
    assert arrive.count(a) == 1, a
    arrive = arrive.replace(a, b)
put(' MPZ.bNoGuestLook = true MPZ.bLoadForAnimals = true', '')
put("exec(src)", r'''
src = src.replace('LOAD("staffsync") LOAD("zonesync")', 'LOAD("staffsync") LOAD("zonesync") LOAD("driftsync") MPZ.Drift.nMaxPart = 60').replace('MPZ.ZoneSync.Uninstall()', 'MPZ.Drift.Uninstall() MPZ.ZoneSync.Uninstall()')
src = src.replace("'zonesync'", "'zonesync', 'driftsync'")
src = src.replace('HOME = {}\n', """HOME, NMADE, NOGO = {}, 0, false
do local A = W.animals A.IsEscaped = function() return false end A.GetAnimalVisual = function(_, e) return e end A.GetGender = function() return 1 end A.GetAgeStatus = function() return 2 end
  A.GetSpecies = function() return "Meerkat" end A.GetAppearanceColourValue = function() return 0.25 end A.GetAppearancePatternValue = function() return 0.5 end A.GetName = function() return "Zuri" end
  A.GetDeadAnimalGUIDsForUI = function() return {} end A.RemoveAnimal = function(_, e) PARK.animals[e] = nil REMOVED = (REMOVED or "") .. e .. ";" end
  for _, s in ipairs({ "SetName", "SetAppearanceColourValue", "SetAppearancePatternValue", "SetEnableEscapes" }) do A[s] = nop end
  local pos = W.transform.CalculateWorldPosition W.transform.CalculateWorldPosition = function(m, e) if type(e) == "string" then return V:new(50, 0, 50) end return pos(m, e) end end
""")
src = src.replace('W.facilities = { ', """W.facilities = { CreateAnimalInHabitatAtTransform = function(_, h) if NOGO then return nil end NMADE = NMADE + 1 local e = "p" .. nOff .. "n" .. NMADE .. "t" .. math.floor(NOW) PARK.animals[e] = "home" return { nEntityID = e } end, """)
exec(src)''')
exec(arrive)
def count(k): return len([1 for v in G[k].globals().PARK.animals.values() if v])
def counts(): return [count(k) for k in sorted(G)]
def money(): return host('api.world.GetWorldAPIs().money.c'), host('api.world.GetWorldAPIs().money.cc')
def spend(k, c, cc): G[k].execute('local m = api.world.GetWorldAPIs().money m.c = m.c - %d m.cc = m.cc - %d' % (c, cc))
def same(n):   # everybody has n animals, and each of them is one of the host's
    h = set(x for x, v in G[0].globals().PARK.animals.items() if v)
    return counts() == [n] * len(G) and all(set(G[k].eval('(MPZ.tTwin or {})')[x] or x for x, v in G[k].globals().PARK.animals.items() if v) == h for k in G if k)
def handed(): return [s for _, _, s in WIRE if s.startswith('HANDOFF|ASK')]
def newgame():
    G.clear(); UP.clear(); FROZEN.clear(); WIRE.clear(); LOSE.clear()
    game(0); G[0].execute('PARK = { animals = { hare1 = "home", hare2 = "home" }, parts = { [1] = 10 }, staff = {}, zones = {} } MPZ.Link.Start("host")')
    frames(100); join(1); frames(400); join(2); frames(1200)
    for k in (1, 2): G[k].execute('local m = api.world.GetWorldAPIs().money m.c, m.cc = 1000, 50')
newgame(); check('three players in the same zoo', same(2) and state() == [IDLE] * 3, (zoos(), state())); n0 = loads() + [host('LOADS')]
# all three in the hub at once
hub(1); hub(2); hub(0); frames(30); WIRE.clear()
check('nobody is said to have the turn', all(G[k].eval('MPZ.Link.ArrivalsTaken()') is None for k in G))
for k, a in ((1, 'a1'), (2, 'b1'), (0, 'c1')): send(k, a)
check('all three may send at once', [G[k].globals().SENTHUB for k in (0, 1, 2)] == ['c1;', 'a1;', 'b1;'] and not any(said(k, 'NOT SENT') for k in G), [G[k].globals().SENTHUB for k in (0, 1, 2)])
spend(1, 100, 5); spend(2, 200, 7); spend(0, 300, 0)
arrive_ = {1: ('cat1', 'cat2'), 2: ('dog1',), 0: ('elk1',)}
for k, t in arrive_.items(): arrive(k, *t); back(k)
frames(300); check('animals still in their crates: nothing told, nothing lost', count(1) == 4 and count(2) == 3, zoos())
for k, t in arrive_.items(): home(k, *t)
frames(3000)
check('all of them are in all three zoos', same(6) and state() == [IDLE] * 3, (zoos(), state()))
check('... without a load', loads() + [host('LOADS')] == n0 and not handed(), (loads(), host('LOADS')))
check('... each bill paid once, to the shared balance', money() == (1000 - 600, 50 - 12), money())
# one after the other, overlapping: 2 comes back while 1 still has a crate, 1 goes again meanwhile
hub(1); send(1, 'a'); arrive(1, 'fox1'); back(1); frames(200); hub(2); send(2, 'b'); arrive(2, 'gnu1'); back(2); frames(100); home(2, 'gnu1'); frames(1500)
check('one player\'s crate does not hold up another\'s animals', count(0) == 7, zoos())
home(1, 'fox1'); frames(2500); check('... and its own follow', same(8) and loads() + [host('LOADS')] == n0, (zoos(), loads()))
hub(1); send(1, 'a'); send(1, 'b'); arrive(1, 'ram1', 'ram2'); back(1); frames(200); home(1, 'ram1'); frames(600)
check('of two animals sent together, the first is at the host before the second is out of its crate', count(0) == 9 and zoo(1).count('*') == 1, zoos())
home(1, 'ram2'); frames(2500); check('... then the second, none of them twice', same(10) and loads() + [host('LOADS')] == n0, zoos())
# a guest's connection lost and made again while both bring some
hub(1); hub(2); send(1, 'a'); send(2, 'b'); arrive(1, 'owl1'); arrive(2, 'yak1'); back(1); back(2); frames(100); home(2, 'yak1')
G[2].execute('EV[1] = -1'); G[0].execute('EV[#EV + 1] = -2'); UP.discard(2); frames(100)
home(1, 'owl1'); frames(1500); check('a lost guest does not hold up the other one', 'owl1' in zoo(1) and count(0) == 11, zoos())
check('... nor stops the game', state()[:2] == [IDLE] * 2, state())
# what the host's game can't make for a while: kept, through a load too, and made later
newgame(); G[0].execute('NOGO = true')
for k, a in ((1, 'cat1'), (2, 'dog1')): hub(k); send(k, 'x'); arrive(k, a); back(k)
frames(100); home(1, 'cat1'); home(2, 'dog1'); frames(2500); check('the host\'s game refuses them: both guests keep theirs, and are told', 'cat1' in zoo(1) and 'dog1' in zoo(2) and said(1, 'keeps trying') and said(2, 'keeps trying') and not handed(), zoos())
hub(0); send(0, 'x'); arrive(0, 'elk1'); back(0); frames(100); home(0, 'elk1'); frames(1500); check('... the host\'s new one reaches them meanwhile', counts() == [3, 4, 4], zoos())
n = G[1].globals().LOADS; G[1].execute('MPZ.Link.Resync()'); frames(900); check('... one of them loads the zoo again', G[1].globals().LOADS == n + 1 and state() == [IDLE] * 3, (loads(), state()))
G[0].execute('NOGO = false'); frames(3000); check('... once the host\'s game can: everybody has all of them, the ones from before the load too', same(5) and state() == [IDLE] * 3, (zoos(), state()))
# a whole zoo that has to change hands (something no message describes): once the others are done, and no animal goes with it
newgame(); hub(2); send(2, 'b'); G[1].execute('MPZ.Link.bHandoffPending = true'); WIRE.clear(); n = host('LOADS')
frames(1500); check('a whole zoo waits while another guest is in the hub', len(handed()) >= 2 and host('LOADS') == n, (len(handed()), host('LOADS'), zoos()))
arrive(2, 'dog1'); back(2); frames(600); check('... and while its animals are in their crates', host('LOADS') == n and 'dog1' in zoo(2), zoos())
home(2, 'dog1'); frames(6000); check('... then it is settled by itself, and nobody\'s animals are gone', same(3) and state() == [IDLE] * 3, (zoos(), state()))
newgame(); G[1].execute('MPZ.Link.bHandoffPending = true'); G[2].execute('MPZ.Link.bHandoffPending = true'); WIRE.clear(); n = host('LOADS'); frames(6000)
check('two whole zoos at the same moment: neither waits for ever', state() == [IDLE] * 3 and same(2) and all(not G[k].eval('MPZ.Link.sHandoff') and not G[k].eval('MPZ.Link.bHandoffPending') for k in (1, 2)), (zoos(), state(), host('LOADS') - n))
print('%d / %d' % (sum(RES), len(RES))); sys.exit(not all(RES))
