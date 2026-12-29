"""Checks of dev/toursync.lua without the game: a host and two guests with a small imitation of the game's tours, whose entity numbers
differ, linked as the mod links them (a guest talks to the host only). Run: python tours_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
MOCK = r'''
local nOff, sPeer = ...
NOW, OUT, LOGS = nOff, {}, {}
MPZ = { log = function(s) LOGS[#LOGS + 1] = s end, sCoopPeer = sPeer, Coop = { H = {}, tInject = {}, N = { send = function(s) OUT[#OUT + 1] = s return #s end } },
  SetSync = { Key = function(e) return "hab" .. (e - nOff) end, Find = function(s) local n = tonumber(s:match("^hab(%d+)$")) return n and n + nOff end } }
local function vec(x, y, z) return { GetX = function() return x end, GetY = function() return y end, GetZ = function() return z end } end
package.preload["Vector3"] = function() return { new = function(_, x, y, z) return vec(x, y, z) end } end
CRASH, MODE, DYING = nil, nil, {}
local bGuard = true
package.preload["Editors.Shared.BaseEditMode"] = function() return { GetModeHelperEntity = function() return 1 end, SetNewMode = function(m) assert(m == "Select") CLOSING = 2 end } end
TOURS, STOPS, NAMES = {}, {}, {}
local nNext = nOff + 500
function newStop(n) STOPS[nOff + n] = { x = n, kind = 0 } end
function s(n) return nOff + n end
function newTour(sName) nNext = nNext + 1 TOURS[nNext] = { fee = 0, stops = {}, col = vec(0, 0, 0) } NAMES[nNext] = sName return nNext end
-- a tour being destroyed is still listed for a while; any call on one that is destroyed or gone crashes the real game
local function T(e) if not TOURS[e] or DYING[e] then CRASH = "tour " .. tostring(e) .. " is gone" .. debug.traceback() error("crash") end return TOURS[e] end
local function S(e) return assert(STOPS[e], "no stop " .. tostring(e)) end
V = { GetAllTours = function() local r = {} for e in pairs(TOURS) do r[#r + 1] = e end table.sort(r) return r end, GetAllStops = function() local r = {} for e in pairs(STOPS) do r[#r + 1] = e end return r end,
  GetStops = function(_, e) local r = {} for i, x in ipairs(T(e).stops) do r[i] = x end return r end,
  SetStops = function(_, e, t) for _, x in ipairs(t) do S(x) assert(V:GetTour(x) == nil or V:GetTour(x) == e, "stop of another tour") end T(e).stops = { table.unpack(t) } end,
  AddStop = function(_, e, x) S(x) table.insert(T(e).stops, x) end, RemoveStop = function(_, e, i) table.remove(T(e).stops, i) end,
  GetTour = function(_, x) for e, t in pairs(TOURS) do if not DYING[e] then for _, y in ipairs(t.stops) do if y == x then return e end end if t.pick == x or t.drop == x then return e end end end end,
  GetPickupPoint = function(_, e) return T(e).pick end, SetPickupPoint = function(_, e, x) T(e) assert(x == nil or V:GetTour(x) == nil, "that stop has a role already") T(e).pick = x end, GetDropoffPoint = function(_, e) return T(e).drop end, SetDropoffPoint = function(_, e, x) T(e) assert(x == nil or V:GetTour(x) == nil, "that stop has a role already") T(e).drop = x end,
  GetTourFee = function(_, e) return T(e).fee end, SetTourFee = function(_, e, n) T(e).fee = n end,
  GetActivityType = function(_, x) return S(x).kind end, SetActivityType = function(_, x, n) S(x).kind = n end, GetActivity = function(_, x) return S(x).hab end, SetActivity = function(_, x, h) S(x).hab = h end,
  GetTourFlexiColours = function(_, e) return { [1] = { { vColour = T(e).col } } } end, SetTourFlexiColour = function(_, e, n, v) assert(n == 1) v = v or vec(0, 0, 0) T(e).col = ROUND and vec(v:GetX() - 0.008, v:GetY() - 0.008, v:GetZ() - 0.008) or v end }
colour = function(e, x, y, z) V:SetTourFlexiColour(e, 1, vec(x, y, z)) end
local W = { tours = V, ModeHelperComponent = { GetCurrentMode = function() return MODE end }, transform = { CalculateWorldPosition = function(_, e) return vec(S(e).x, 0, 1) end } }
api = { world = { GetWorldAPIs = function() return W end }, time = { GetTotalTimeUnscaled = function() return NOW end }, ui2 = { GetEntityName = function(e) T(e) return NAMES[e] or "" end, SetEntityName = function(e, n) T(e) NAMES[e] = n end },
  entity = { CreateRequestCompletionToken = function() return { n = 0 } end, InstantiatePrefab = function(n, _, t) assert(n == "VIPTour_Tour") if STUCK then return nil end return newTour("new") end, HaveRequestsCompleted = function(t) t.n = t.n + 1 if t.n == 2 and DURING then local f = DURING DURING = nil f() end return t.n > 2 and not STUCK end,
    DestroyEntity = function(e) T(e) if MODE and MODE.nTourEntityID == e then CRASH = "destroyed while its screen is open" end DYING[e] = 3 end },
  task = { Spawn = function(f) TASK = coroutine.create(f) return TASK end, YieldFrame = function() coroutine.yield() return false end } }
for i = 1, 9 do newStop(i) end
function recv(m) local a = {} for p in (m .. "|"):gmatch("(.-)|") do a[#a + 1] = p end
  local co, r, ok = coroutine.create(function() return MPZ.Coop.H.TOUR(a) end)
  local n = 0
  repeat frame() n = n + 1 ok, r = coroutine.resume(co) until coroutine.status(co) == "dead" or n > 5000
  if not ok then error(r) end return r end
local co0 = coroutine.yield
function frame() if CLOSING then CLOSING = CLOSING - 1 if CLOSING <= 0 then MODE, CLOSING = nil, nil end end end
function tick() NOW = NOW + 1.1 frame() for e, n in pairs(DYING) do DYING[e] = n - 1 if n <= 1 then DYING[e] = nil TOURS[e] = nil end end
  local t = MPZ.Coop.tInject MPZ.Coop.tInject = {} for _, m in ipairs(t) do recv(m.s or m) end
  local ok, e = coroutine.resume(TASK) if not ok then error(e) end end
function take() local r = table.concat(OUT, "\n") OUT = {} return r end
function named(n) for e in pairs(TOURS) do if NAMES[e] == n and not DYING[e] then return e end end end
'''
src = open(os.path.join(HERE, 'dev', 'toursync.lua'), encoding='utf8').read()
def game(off, peer=None, before=''):
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.eval('function(s, ...) load(s)(...) end')(MOCK, off, peer); L.execute(before)
    L.eval('function(s) return assert(load(s))() end')(src); return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
ZOO = 'local a, b = newTour("Tour A"), newTour("Tour B") V:SetPickupPoint(a, s(1)) V:AddStop(a, s(2)) V:SetTourFee(b, 5)'
# the same zoo, but its tours are not in the same order in every game
H, A, B = game(1000, None, ZOO), game(5000, 'host', ZOO), game(9000, 'host', 'local b, a = newTour("Tour B"), newTour("Tour A") V:SetPickupPoint(a, s(1)) V:AddStop(a, s(2)) V:SetTourFee(b, 5)')
R = []
SENT = []
def tell(g, m):
    r = g.globals().recv(m); R.append(r); return r
def pump(rounds=8, guests=None):
    """host to the guests, each guest to the host; both ways at once; an answer goes back to its sender"""
    traffic, guests = 0, guests or [A, B]
    for _ in range(rounds):
        for g in [H] + guests: g.globals().tick()
        h = H.globals().take().split('\n'); a = [(g, m) for g in guests for m in g.globals().take().split('\n')]
        for m in h:
            if m: traffic += 1; SENT.append(m); [tell(g, m) for g in guests]
        for g, m in a:
            if m:
                traffic += 1; SENT.append(m); r = tell(H, m)
                if r.startswith('TOUR|'): tell(g, r)
    return traffic
def lists(): return [g.eval('MPZ.TourSync.List()') for g in (H, A, B)]
def same(): x = lists(); return x[0] == x[1] == x[2]
pump(); check('zoo charge : chaque invite demande la liste de l\'hote, et rien ne change', same() and lists()[0].startswith('2 ') and not [m for m in SENT if '|SET|' in m or '|DEL|' in m], (lists(), SENT))
A.execute('local e = newTour("Lions") V:SetTourFee(e, 12.5)'); pump(1); A.execute('local e = named("Lions") V:SetPickupPoint(e, s(3)) V:AddStop(e, s(4)) V:AddStop(e, s(5)) V:SetDropoffPoint(e, s(6)) V:SetActivityType(s(4), 2) V:SetActivity(s(4), s(77)) colour(e, 0.2, 0.4, 0.6)'); pump()
x = lists(); check('visite creee par un invite : la meme chez les trois', same() and x[0].startswith('3 ') and 'Lions|12.5|3.00,0.00,1.00|6.00,0.00,1.00|4.00,0.00,1.00^2^hab77;5.00,0.00,1.00^0^-|1=0.200,0.400,0.600' in x[2], x)
check('puis plus aucun message', pump() == 0)
H.execute('local e = named("Lions") V:RemoveStop(e, 1) V:AddStop(e, s(7)) V:SetTourFee(e, 3) V:SetDropoffPoint(e, nil) NAMES[e] = "Lions|2"'); pump()
x = lists(); check('modifiee par l\'hote : arret retire, ajoute, fin enlevee, renommee', same() and 'Lions/2|3|3.00,0.00,1.00|-|5.00,0.00,1.00^0^-;7.00,0.00,1.00^0^-' in x[1], x)
B.execute('V:SetTourFee(named("Tour B"), 8)'); pump(); A.execute('ROUND = true colour(named("Lions/2"), 0.5, 0.102, 0.102)'); H.execute('ROUND = true'); pump(); n1 = pump(); check('couleur arrondie par le jeu : pas de derive, plus de message', n1 == 0 and all('0.4' in x or '0.5' in x for x in lists()), (n1, lists())); H.execute('ROUND = nil'); A.execute('ROUND = nil colour(named("Lions/2"), 0.2, 0.4, 0.6)'); pump()
check('visite du zoo charge, changee par le deuxieme invite : c\'est la bonne partout', same() and 'Tour B|8' in lists()[1] and 'Tour A|0' in lists()[1], lists())
A.execute('V:SetTourFee(named("Tour A"), 1)'); B.execute('V:SetTourFee(named("Tour A"), 2)'); H.execute('NAMES[named("Tour A")] = "Tour Z"'); pump()
check('trois joueurs changent la meme visite au meme instant : tous finissent pareil', same() and pump() == 0, lists())
A.execute('V:RemoveStop(named("Lions/2"), 1) V:AddStop(named("Tour B"), s(5))'); pump(); check('un arret passe d\'une visite a une autre', same() and lists()[0].count('5.00,0.00,1.00') == 1, lists())
A.execute('newStop(20) V:AddStop(named("Tour B"), s(20))'); pump(3); check('arret pas encore arrive : la visite attend, sans erreur', not same())
H.execute('newStop(20)'); B.execute('newStop(20)'); pump(); check('... et se complete quand il arrive', same() and '20.00,0.00,1.00' in lists()[2], lists())
A.execute('local e = newTour("Une")'); B.execute('local e = newTour("Deux")'); pump(); check('deux visites creees en meme temps par deux invites', same() and lists()[0].startswith('5 '), lists())
B.execute('api.entity.DestroyEntity(named("Une"))'); pump(); check('supprimee par un autre que son auteur', same() and 'Une' not in lists()[0], lists())
H.execute('api.entity.DestroyEntity(named("Deux"))'); A.execute('V:SetTourFee(named("Deux"), 9)'); pump(); check('supprimee par l\'un pendant que l\'autre la change : meme resultat partout', same() and pump() == 0, lists())
# --- what the first review found
A.execute('local e = newTour("Fragile") V:SetTourFee(e, 4)'); pump()
H.execute('api.entity.DestroyEntity(named("Fragile"))'); r = tell(H, 'TOUR|SET|' + [m for m in SENT if 'Fragile' in m][-1].split('|', 3)[2] + '|Fragile|9|-|-|||x1'); pump()
check('message pour une visite que je viens de supprimer : jamais touchee, supprimee partout', same() and 'Fragile' not in lists()[0], (r, lists()))
A.execute('V:SetTourFee(newTour("Ouverte"), 4)'); pump(); B.execute('MODE = { nTourEntityID = named("Ouverte") }'); A.execute('api.entity.DestroyEntity(named("Ouverte"))'); pump()
check('visite supprimee ailleurs alors que son ecran est ouvert : l\'ecran se ferme d\'abord', same() and B.eval('MODE') is None and 'Ouverte' not in lists()[2], lists())
n0 = len(SENT); H.execute('newTour("Lente")'); pump(); H.execute('api.entity.DestroyEntity(named("Lente"))'); pump()
check('une visite en cours de destruction n\'est pas renvoyee comme neuve', same() and len({m.split('|')[2] for m in SENT[n0:]}) == 1, SENT[n0:])
A.execute('V:SetTourFee(named("Tour B"), 21)'); A.globals().tick(); first = A.globals().take(); A.execute('V:SetTourFee(named("Tour B"), 22)'); A.globals().tick(); second = A.globals().take()
tell(H, first.strip()); echo1 = H.globals().take().strip(); [tell(g, echo1) for g in (A, B)]; mid = 'Tour B|22' in lists()[1]
tell(H, second.strip()); echo2 = H.globals().take().strip(); [tell(g, echo2) for g in (A, B)]; pump()
check('deux reglages coup sur coup : la reponse au premier n\'efface pas le second', mid and same() and 'Tour B|22' in lists()[0], lists())
A.execute('V:SetTourFee(named("Tour B"), 23)'); A.globals().tick(); m = A.globals().take().strip(); A.execute('V:SetTourFee(named("Tour B"), 24)'); tell(H, m); tell(A, H.globals().take().strip()); pump()
check('... meme quand le second n\'est pas encore parti', same() and 'Tour B|24' in lists()[0], lists())
A.execute('local a, b = named("Tour Z") or named("Tour A"), named("Tour B") V:SetPickupPoint(a, nil) V:SetPickupPoint(b, s(1))'); pump(); check('le depart d\'une visite devient celui d\'une autre', same() and pump() == 0 and lists()[0].count('1.00,0.00,1.00|') == 1, lists())
A.execute('local b = named("Tour B") V:SetPickupPoint(b, nil) V:AddStop(b, s(1))'); pump(); check('un depart devient un arret', same() and '1.00,0.00,1.00^' in lists()[2], lists())
A.execute('NAMES[named("Tour B")] = string.rep("é", 60)'); pump(); check('nom tres long avec accents : coupe entre deux lettres, partout pareil', same() and pump() == 0 and 'é' * 40 in lists()[1], lists())
# a player joins: the zoo file it loads is older than the host's zoo by a moment
snapshot = 'for e in pairs(TOURS) do TOURS[e] = nil end local a, b, c = newTour("Meme"), newTour("Meme"), newTour("Vieille") V:SetPickupPoint(a, s(1)) V:SetPickupPoint(b, s(2)) V:SetTourFee(c, 3)'
H2 = game(1000, None, snapshot); C = game(7000, 'host', 'local c, b, a = newTour("Vieille"), newTour("Meme"), newTour("Meme") V:SetPickupPoint(a, s(1)) V:SetPickupPoint(b, s(2)) V:SetTourFee(c, 3)')
H, A, B = H2, C, C
H.execute('local e = newTour("Pendant") V:SetPickupPoint(e, s(3)) api.entity.DestroyEntity(named("Vieille")) for e, t in pairs(TOURS) do if t.pick == s(2) then NAMES[e] = "Renommee" end end')
r = C.globals().recv('TOUR|SET|h9|Ancien message|1|-|-||'); C.execute('newTour("Toute neuve")'); pump(8, [C]); x = lists()
check('arrivee pendant que l\'hote change ses visites : memes visites, sans doublon ni melange', x[0] == x[1] and x[0].startswith('4 ') and 'Renommee|0|2.00' in x[1] and 'Meme|0|1.00' in x[1] and 'Toute neuve' in x[0] and 'Vieille' not in x[1] and 'Ancien' not in x[1], x)
C.execute('for e, t in pairs(TOURS) do if NAMES[e] == "Renommee" then V:SetTourFee(e, 6) end end'); pump(8, [C]); check('... et chaque reglage va a la bonne', lists()[0] == lists()[1] and 'Renommee|6|2.00' in lists()[0], lists())
C.execute('STUCK = true'); H.execute('newTour("Bloquee")'); pump(3, [C]); C.execute('STUCK = nil'); check('creation que le jeu ne finit pas : erreur dite, le reste continue', any('did not create' in r for r in R), R[-3:]); 
R[:] = [r for r in R if 'did not create' not in r]
C.execute('DURING = function() MPZ.TourSync.Uninstall() end'); H.execute('newTour("Fin")'); H.globals().tick(); n1 = C.eval('#V:GetAllTours()'); tell(C, H.globals().take().strip().split('\n')[0]); check('zoo remplace pendant une creation : la visite n\'est plus touchee', C.eval('CRASH') is None)
H, A = game(1000, None, ZOO), game(5000, 'host', ZOO); B = A; pump(4, [A])
for g in (H2, C, H, A): check('jamais un appel sur une visite detruite', g.eval('CRASH') is None, g.eval('CRASH'))
check('aucune erreur, message inconnu refuse', not [r for r in R if r.startswith('ERROR')] and H.globals().recv('TOUR|SET|../x|a').startswith('REFUSED') and H.globals().recv('TOUR|SET|h1|a').startswith('REFUSED'), [r for r in R if r.startswith('ERROR')])
A.execute('MPZ.TourSync.Uninstall() V:SetTourFee(named("Tour A"), 77)'); A.globals().tick(); check('session finie : plus rien n\'est lu ni envoye', A.globals().take() == '' and A.eval('coroutine.status(TASK)') == 'dead')
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
