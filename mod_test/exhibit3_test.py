"""Two PCs: the animals of the exhibits. A birth and a death happen in the host's game only (made here with the game's own debug
calls, which the mod does not send): the guest's zoo must catch up, without a load, with the same genes, colours, age and lifespan. An animal
the guest brings goes to the host the same way. A sale and a name by a player are sent as they are made.
  python exhibit3_test.py   (both games at the main menu, or already sharing a zoo whose exhibits have animals)"""
import time, sys
from tlib import *
from richzoo import start
if not start(): sys.exit('no shared zoo')
W = "local W=api.world.GetWorldAPIs() local X=W.exhibits local e,eb for _,x in pairs(W.facilities:GetAllExhibitEntityIDs()) do local m,c=nil,0 for k,v in pairs(X:GetSpeciesCountsInExhibit(x) or {}) do c=c+(tonumber(v) or 1) if not m or tostring(k)<m then m=tostring(k) end end if m then m=string.format('%03d',999-c)..m if not eb or m<eb then e,eb=x,m end end end "
def fn(s): return "(function() %s return %s end)()" % (W, s)
def do(pc, s, wait=3): r = lua(pc, W + s + ' return "ok"', 5)[0]; time.sleep(wait); return r == 'ok' or print('   PC%d %s' % (pc, r))
COUNT = fn("(function() local r,n={},0 for _,x in pairs(W.facilities:GetAllExhibitEntityIDs()) do for k,v in pairs(X:GetSpeciesCountsInExhibit(x) or {}) do r[#r+1]=tostring(k)..'='..tostring(v) n=n+(tonumber(v) or 1) end end table.sort(r) return n..' '..table.concat(r,',') end)()")
FIRST = "local a,u for _,d in pairs(X:GetAnimalsInExhibit(e) or {}) do local i=tostring(X:ExhibitAnimalEntityIDToUID(d.nEntityID)) if not u or i<u then a,u=d.nEntityID,i end end "
def n(s):
    try: return int(s.split()[0])
    except ValueError: return -1
def same(name, want, sec):
    t = time.time(); a, b = both(COUNT)
    while not (a == b and n(a) == want) and time.time() - t < sec: time.sleep(5); a, b = both(COUNT)
    return check(name, a == b and n(a) == want, '%s | %s apres %.0f s' % (a[:60], b[:60], time.time() - t))
a, b = both(COUNT); n0 = n(a); check('memes animaux d\'exhibit au depart', a == b and n0 >= 0, (a[:70], b[:70]))
sp = val(1, fn("(function() local r={} for k in pairs(X:GetSpeciesCountsInExhibit(e) or {}) do r[#r+1]=tostring(k) end table.sort(r) return tostring(r[1]) end)()"))
print('   espece', sp, 'depart', n0)
S0 = val(2, 'MPZ.Link.nSyncs')
LOOK = fn("(function() local r={} for g,a in pairs(MPZ.Exhibit.List()) do if a.sex<2 then MPZ.Twin.tEx[a.e]=a local d=X:GetExhibitAnimalData(a.e) r[#r+1]=g:sub(1,8)..' '..MPZ.Twin.Shown(a.e)..string.format(' %.4f %.0f %.0f',X:GetExhibitAnimalColourValue(a.e),d.AgeInSeconds/60,d.DeathAgeInYears*20) end end table.sort(r) return table.concat(r,';') end)()")
def alike(x, y):
    X, Y = [q.split(' ') for q in x.split(';')], [q.split(' ') for q in y.split(';')]
    return len(X) == len(Y) and all(len(p) == len(q) == 5 and p[:3] == q[:3] and abs(float(p[3]) - float(q[3])) <= 1 and abs(float(p[4]) - float(q[4])) <= 3 for p, q in zip(X, Y))
def looks(name, sec=120):
    t = time.time(); x, y = both(LOOK)
    while not alike(x, y) and time.time() - t < sec: time.sleep(4); x, y = both(LOOK)
    return check(name, alike(x, y), (x[:600], y[:600]))
# a birth: only the host's game has the new animal, the guest's makes it
print('   ajout', lua(1, W + "return tostring(X:AddAnimalToExhibit(e,'%s',true))" % sp, 6)[0]); time.sleep(8); h = n(val(1, COUNT)); check('naissance chez l\'hote', h == n0 + 1, h)
if h <= 0:
    # (seen on 22/12/2026: the game's debug call adds nothing in the released game. With no animal, nothing below can be tried,
    #  and a call without an animal crashed the host's game.)
    print('   aucun animal dans l\'exhibit : la suite ne peut pas etre essayee ainsi'); print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(1)
same('la naissance se retrouve chez l\'invite', n0 + 1, 240)
looks('... memes genes, couleur, age et duree de vie')
for pc in (1, 2):
    t = time.time()
    while 'state=idle session=true' not in val(pc, 'MPZ.Link.State()') and time.time() - t < 120: time.sleep(4)
# a death: the same
do(1, FIRST + "if a then X:KillAnimal(a) end", 8); h = n(val(1, COUNT)); print('   apres la mort : hote', h)
if h == n0: same('la mort se retrouve chez l\'invite', n0, 240)
else: print('   (le jeu garde l\'animal mort dans son compte : non verifie)')
for pc in (1, 2):
    t = time.time()
    while 'state=idle session=true' not in val(pc, 'MPZ.Link.State()') and time.time() - t < 120: time.sleep(4)
# the guest brings one from the hub (made in its exhibit, then told as after its placement)
h = n(val(1, COUNT)); lua(2, W + "MPZ.sBr=nil MPZ.eBr=X:AddAnimalToExhibit(e,'%s',false) return 1" % sp, 5); time.sleep(3); lua(2, "MPZ.Link.nHubSpent=-1000 MPZ.Link.nHubSpentCc=0 MPZ.Coop.N.send('HANDOFF|PLACING') return 1", 3); time.sleep(1)
r = lua(2, W + "return tostring(MPZ.Twin.Give({tostring(X:ExhibitAnimalEntityIDToUID(MPZ.eBr))},-1000,0))", 4)[0]; check('l\'invite ramene un animal de vivarium : il part seul, sans son zoo', r == 'true', r)
same('... l\'hote l\'a', h + 1, 90); looks('... memes genes, couleur, age et duree de vie des deux cotes')
time.sleep(10); S1 = val(2, 'MPZ.Link.nSyncs'); check('naissance, mort, animal ramene : aucun rechargement', S1 == S0, (S0, S1)); h = n(val(1, COUNT))
print('   animal choisi', both(fn("(function() " + FIRST + " return tostring(u) end)()")))
# a name and a sale by each player: sent as they are made, no zoo loaded
NAME = fn("(function() %s return tostring(a and X:GetExhibitAnimalName(a)) end)()" % FIRST)
do(1, FIRST + "if a then X:SetExhibitAnimalName(a,'Gaston') end"); x, y = both(NAME); check('animal nomme par l\'hote', x == y == 'Gaston', (x, y))
do(2, FIRST + "if a then X:SetExhibitAnimalName(a,'Lucie') end"); x, y = both(NAME); check('... puis par l\'invite', x == y == 'Lucie', (x, y))
do(2, FIRST + "if a then X:SellAnimalFromExhibit(a) end", 5); same('animal vendu par l\'invite', h - 1, 20)
do(1, FIRST + "if a then X:SellAnimalFromExhibit(a) end", 5); same('animal vendu par l\'hote', h - 2, 20)
check('ventes et noms sans rechargement', val(2, 'MPZ.Link.nSyncs') == S1, (S0, S1, val(2, 'MPZ.Link.nSyncs')))
check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
