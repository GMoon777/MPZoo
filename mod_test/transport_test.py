"""Animals on the move while the zoo is sent, on two PCs: an animal is boxed and carried to its habitat, and the host's zoo goes to the
guest at different moments of the journey. Also: a guest's animal boxed while the host steers it.
  python transport_test.py [rounds]   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, os
from tlib import *
src = open(os.path.join(HERE, 'arrivals_test.py'), encoding='utf8').read()
exec(src[src.index('src = open'):src.index('for pc in (1, 2):')])
# the first animal of a land habitat is boxed and carried back to a habitat that takes it
CARRY = """local W=api.world.GetWorldAPIs() local A,H=W.animals,W.habitat local k=0
for _,h in ipairs(H:GetHabitats()) do if not H:IsAquarium(h) then for _,e in ipairs(H:GetAnimalsInHabitat(h) or {}) do
  for _,h2 in ipairs(H:GetHabitats()) do local ok,t=A:CanTransportToEntity(false,h2)
    if ok then return 'transport '..tostring(A:EntityIDToAnimalGUID(e))..' '..tostring(A:AttemptRequestToTransportAnimalToTarget(e,h2,t)) end end end end end
return 'nothing to carry'"""
WHERE = "(function() local W=api.world.GetWorldAPIs() local r={} for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do r[#r+1]=tostring(W.animals:IsInHabitat(e)) end table.sort(r) return table.concat(r,',') end)()"
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
for r in range(int(sys.argv[1]) if len(sys.argv) > 1 else 4):
    print('   tour %d :' % (r + 1), lua(1, CARRY, 4)[0], flush=True)
    time.sleep(2 + 9 * r)
    print('   host', val(1, WHERE), INHAB and val(1, INHAB), '/ guest', val(2, WHERE), val(2, INHAB), flush=True)
    s0 = syncs(2); lua(1, 'return MPZ.Link.Resync()', 3); t = time.time()
    while time.time() - t < 150 and syncs(2) <= s0: time.sleep(3)
    check('tour %d : le PC 2 a charge le zoo' % (r + 1), syncs(2) > s0, (s0, syncs(2)))
    check('tour %d : le PC 2 tient 90 s' % (r + 1), survives(2, 90)); check('tour %d : l\'hote tient' % (r + 1), alive(1))
    print('   host', val(1, WHERE), val(1, INHAB), '/ guest', val(2, WHERE), val(2, INHAB), flush=True)
    if not (alive(1) and alive(2)): break
print('%d / %d reussis' % (sum(1 for x in RES if x[1]), len(RES)))
