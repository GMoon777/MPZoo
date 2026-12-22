"""Two PCs: which animals got out, and which were caught, is the host's in both games - one by one, not only how many.
  python escape3_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, re
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
W = "local W=api.world.GetWorldAPIs() local A=W.animals local function find(g) for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities(W.animalsDataHelpers.AnimalListType_Habitat)) do if tostring(A:EntityIDToAnimalGUID(e))==g then return e end end end "
RAW = "local function raw(f,e) return ((MPZ.AnimalSync and MPZ.AnimalSync.tPrev['animals:'..f]) or A[f])(A,e) end "
LIST = "(function() %s local r={} for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities(W.animalsDataHelpers.AnimalListType_Habitat)) do r[#r+1]=tostring(A:EntityIDToAnimalGUID(e))..'='..(A:IsEscaped(e) and 'E' or '-')..(A:IsAnimalBoxed(e) and 'B' or '-')..(A:IsInHabitat(e) and 'H' or '-') end table.sort(r) return table.concat(r,' ') end)()" % W
def st(pc): return dict(x.split('=') for x in val(pc, LIST, 3).split() if '=' in x)
def until(name, ok, sec):
    t = time.time(); a, b = st(1), st(2)
    while not ok(a, b) and time.time() - t < sec: time.sleep(3); a, b = st(1), st(2)
    return check(name, ok(a, b), '%.0f s  %s / %s' % (time.time() - t, a.get(g, '?'), b.get(g, '?')))
def fences(n): lua(1, W + "for _,p in ipairs(MPZ.FenceSync.Panels(true)) do MPZ.FenceSync.SetProp(p.o,%g) end return 1" % n, 5)
g = ''
a, b = st(1), st(2); caught = [x for x in a if a[x].startswith('EB')]
if caught: check('un animal deja capture au chargement attend aussi chez l\'invite', all(b.get(x, '').startswith('EB') for x in caught), [(x[:8], a[x], b.get(x)) for x in caught])
lua(1, W + "A:SetEnableEscapes(true) return 1", 4); fences(0)
free = lambda s: [x for x in s if s[x][:2] == 'E-']
t = time.time()
while time.time() - t < 600 and not free(st(1)): time.sleep(4)
g = (free(st(1)) or [''])[0]
if not check('un animal s\'echappe chez l\'hote', g, '%s en %.0f s' % (g[:8], time.time() - t)): sys.exit(1)
until('il est aussi dehors chez l\'invite', lambda a, b: a.get(g, '')[:2] == 'E-' and b.get(g, '')[:2] == 'E-', 170)
# the guest's keepers catch their copy while the host's runs on
print('   mise en caisse chez l\'invite seul :', lua(2, W + RAW + "local e=find('%s') local c=A:ClaimBoxing(e) raw('BoxAnimal',e) return tostring(c)" % g, 4)[0])
until('la copie de l\'invite est bien mise en caisse', lambda a, b: b.get(g, '')[1:2] == 'B', 30)
until('capture par l\'invite seul : defaite', lambda a, b: a.get(g, '')[1:2] == '-' and b.get(g, '')[1:2] == '-', 200)
# the host's keepers catch theirs (when theirs is still out: they may have brought it home meanwhile)
if st(1).get(g, '')[:2] == 'E-':
    print('   mise en caisse chez l\'hote :', lua(1, W + RAW + "local e=find('%s') local c=A:ClaimBoxing(e) raw('BoxAnimal',e) return tostring(c)" % g, 4)[0])
    until('capture chez l\'hote : en caisse chez l\'invite aussi', lambda a, b: a.get(g, '')[1:2] == 'B' and b.get(g, '')[1:2] == 'B', 60)
else: print('   deja rentre chez l\'hote : capture non essayee')
# back home, barriers whole again, in the host's game only
fences(1); time.sleep(12)
print('   retour demande chez l\'hote :', lua(1, W + RAW + "local e=find('%s') raw('RequestTransportToAssignedHabitat',e) return 'ok'" % g, 4)[0])
until('revenu dans son enclos dans les deux jeux', lambda a, b: a.get(g) == '--H' and b.get(g) == '--H', 420)
a, b = st(1), st(2)
for pc, x in ((1, a), (2, b)): print('   PC%d' % pc, {k[:4]: v for k, v in x.items()})
# the others: what each one is (out, caught, home) must be the same within two minutes
t = time.time()
while time.time() - t < 150 and {k: v[:2] for k, v in a.items()} != {k: v[:2] for k, v in b.items()}: time.sleep(5); a, b = st(1), st(2)
check('tous les animaux dans le meme etat dans les deux jeux', a and {k: v[:2] for k, v in a.items()} == {k: v[:2] for k, v in b.items()}, ({k[:4]: v for k, v in a.items()}, {k[:4]: v for k, v in b.items()}))
same_parts('pieces identiques'); check('les deux jeux tiennent', alive(1) and alive(2)); print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
