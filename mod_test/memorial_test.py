"""Two PCs: the memorial of a dead animal. An animal of a habitat dies in the host's game only (the game's own debug call, which
the mod does not send): the guest's game must know it as dead too. Then each player chooses it for a memorial: the other game
must accept the choice (it refuses an animal it does not know as dead).
  python memorial_test.py   (both games at the main menu, or already sharing a zoo with habitat animals)"""
import time, sys
from tlib import *
from richzoo import start
if not start(): sys.exit('no shared zoo')
W = "local W=api.world.GetWorldAPIs() local A=W.animals local H=W.animalsDataHelpers "
def fn(s): return "(function() %s return %s end)()" % (W, s)
DEAD = fn("(function() local r={} local ok,t=pcall(A.GetDeadAnimalGUIDsForUI,A,nil,true,{}) if ok and type(t)=='table' then for _,g in pairs(t) do r[#r+1]=tostring(g) end end table.sort(r) return #r..' '..table.concat(r,',') end)()")
LIVE = fn("(function() local d,n={},0 local ok,t=pcall(A.GetDeadAnimalGUIDsForUI,A,nil,true,{}) if ok and type(t)=='table' then for _,g in pairs(t) do d[tostring(g)]=true end end for _,x in pairs(H:GetAllAnimalEntities() or {}) do if not d[tostring(A:EntityIDToAnimalGUID(x))] then n=n+1 end end return tostring(n) end)()")   # (a game may keep a dead animal in its list for a while)
def stats(pc):
    try: return [int(x) for x in val(pc, STATS).split('/')]
    except ValueError: return [-1, -1, -1]
a, b = both(DEAD); check('memes animaux morts au depart', a == b, (a[:80], b[:80])); l0 = both(LIVE); check('memes animaux vivants au depart', l0[0] == l0[1] and l0[0].isdigit() and int(l0[0]) > 0, l0)
if not (l0[0].isdigit() and int(l0[0]) > 0): print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(1)
# the same animal in both games: the smallest identifier
g = lua(1, W + "local e,u for _,x in pairs(H:GetAllAnimalEntities() or {}) do local i=tostring(A:EntityIDToAnimalGUID(x)) if not u or i<u then e,u=x,i end end if not e then return 'none' end local ok,r=pcall(A.KillAnimal,A,e) return u", 6)[0]
print('   animal', g); time.sleep(10)
check('mort chez l\'hote', g in val(1, DEAD), val(1, DEAD)[:120])
t = time.time(); b = val(2, DEAD)
while g not in b and time.time() - t < 300: time.sleep(6); b = val(2, DEAD)
known = check('la mort se retrouve chez l\'invite', g in b, '%s apres %.0f s' % (b[:120], time.time() - t))
for pc in (1, 2):
    t = time.time()
    while 'state=idle session=true' not in val(pc, 'MPZ.Link.State()') and time.time() - t < 120: time.sleep(4)
a, b = both(LIVE); check('memes animaux vivants apres la mort', a == b, (a, b))
PICK = W + "local x local ok,t=pcall(A.GetDeadAnimalGUIDsForUI,A,nil,true,{}) if ok and type(t)=='table' then for _,v in pairs(t) do if tostring(v)=='%s' then x=v end end end if not x then return 'unknown here' end A:SetAnimalGUIDForNextMemorial(x) return 'ok'" % g
# the guest's game must not make the animal die again and again, nor ask for the host's zoo
time.sleep(75); k = val(2, 'tostring(MPZ.Drift and MPZ.Drift.nKilled)'); check('la mort n\'est appliquee qu\'une fois chez l\'invite', k == '1', k)
for me, other, who in ((1, 2, 'l\'hote'), (2, 1, 'l\'invite')):
    s0, m0 = stats(other), stats(me); r = lua(me, PICK, 5)[0]; time.sleep(4); s1, m1 = stats(other), stats(me)
    # (a refusal is counted by the game that asked, when the answer comes back)
    check('animal choisi pour un memorial par %s : accepte par l\'autre jeu' % who, r == 'ok' and s1[1:] == s0[1:] and m1[1:] == m0[1:], (r, s0, s1, m0, m1))
    s0 = stats(other); lua(me, W + "A:ClearNextMemorialAnimal() return 'ok'", 5); time.sleep(8); s1 = stats(other)
    check('... puis choix retire', s1[1] == s0[1] and s1[2] == s0[2], (s0, s1))
check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
