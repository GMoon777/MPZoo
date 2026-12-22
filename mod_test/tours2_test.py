"""Guided tours and calls to the staff on two PCs, in the real game: stops placed by one player, a tour made and changed by each, deleted by
the other; the vet called for an animal and the mechanic for a building, then called off.
  python tours2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, os, re
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
N0 = val(2, 'MPZ.Link.nSyncs')
LIST = "MPZ.TourSync.List()"
STOPS = "(function() local r={} for _,e in pairs(api.world.GetWorldAPIs().tours:GetAllStops()) do local p=api.world.GetWorldAPIs().transform:CalculateWorldPosition(e) r[#r+1]=string.format('%.0f,%.0f',p:GetX(),p:GetZ()) end table.sort(r) return #r..' '..table.concat(r,' ') end)()"
PRE = "local V=api.world.GetWorldAPIs().tours local T=api.world.GetWorldAPIs().transform local function at(x,z) for _,e in pairs(V:GetAllStops()) do local p=T:CalculateWorldPosition(e) if math.abs(p:GetX()-x)<1 and math.abs(p:GetZ()-z)<1 then return e end end end local function named(n) for _,e in pairs(V:GetAllTours()) do if api.ui2.GetEntityName(e)==n then return e end end end "
def do(pc, code): r = lua(pc, PRE + code + ' return "done"', 5)[0]; print('   PC%d %s' % (pc, r), flush=True); return r
def close(a, b):
    """the same, but for the rounding of the colours"""
    n = re.compile(r'(?<==)([\d.]+),([\d.]+),([\d.]+)')
    return n.sub('', a) == n.sub('', b) and all(abs(float(p) - float(q)) < 0.03 for x, y in zip(n.findall(a), n.findall(b)) for p, q in zip(x, y))
def same(name, want=None, sec=20):
    t = time.time()
    while time.time() - t < sec:
        a, b = both(LIST)
        if close(a, b) and a[:1].isdigit() and (want is None or want(a)): return check(name, True, a[:200])
        time.sleep(1.5)
    return check(name, False, 'PC1 %s  PC2 %s' % (a, b))
print('   module', both("MPZ.TourSync.State and 1 or tostring(MPZ.TourSync.bReady)"), both(LIST))
same('au depart : memes visites')
P = {}
for i, (pc, x) in enumerate([(1, 20), (1, 26), (2, 32), (2, 38)]):
    act(pc, "sOp='PLACE',sName='FAC_Guest_TourPoint',x=%d,y=2.25,z=-380" % x); time.sleep(3); P[x] = (pc, val(pc, 'MPZ.nLanPart'))
a, b = both(STOPS); check('quatre arrets poses, vus par les deux jeux', a == b and a.startswith('4 '), (a, b))
# the guest makes a tour as the game's screen does
lua(2, "MPZ.tTasks[#MPZ.tTasks+1]=api.task.Spawn(function() local tok=api.entity.CreateRequestCompletionToken() local e=api.entity.InstantiatePrefab('VIPTour_Tour',nil,tok) while not api.entity.HaveRequestsCompleted(tok) do api.task.YieldFrame() end api.ui2.SetEntityName(e,'Visite PC2') end) return 1", 4)
same('visite creee par l\'invite', lambda s: 'Visite PC2' in s)
do(2, "local e=named('Visite PC2') V:SetPickupPoint(e,at(20,-380)) V:AddStop(e,at(26,-380)) V:AddStop(e,at(32,-380)) V:SetDropoffPoint(e,at(38,-380)) V:SetTourFee(e,1200)")
same('depart, arrets, arrivee et prix, par l\'invite', lambda s: '|1200|' in s and s.count('^') >= 4)
do(1, "local e=named('Visite PC2') V:SwapStops(e,1,2) V:SetTourFee(e,900) api.ui2.SetEntityName(e,'Visite PC1')")
same('ordre, prix et nom changes par l\'hote', lambda s: 'Visite PC1|900|' in s and s.index('32.') < s.index('26.'))
do(2, "local e=named('Visite PC1') local k=nil for t in pairs(V:GetTourFlexiColours(e)) do k=k or t end if k then V:SetTourFlexiColour(e,k,require('Vector3'):new(0.8,0.1,0.1)) end")
same('couleur changee par l\'invite', lambda s: re.search(r'=0\.[78]\d+,0\.(09|10)\d*,0\.(09|10)', s))
do(1, "V:SetActivityType(at(26,-380),V.Break) local h=api.world.GetWorldAPIs().habitat:GetAllCompleteHabitats()[1] if h then V:SetActivity(at(32,-380),h) end")
same('activite d\'un arret changee par l\'hote')
do(1, "api.entity.DestroyEntity(named('Visite PC1'))"); same('visite supprimee par l\'hote', lambda s: 'Visite PC1' not in s)
for x, (pc, p) in P.items(): act(pc, "sOp='DELETE'", 'MPZ.nLanPart=%s' % p); time.sleep(2)
time.sleep(3); a, b = both(STOPS); check('arrets supprimes des deux cotes', a == b and a.startswith('0'), (a, b)); same_parts('pieces identiques')
# calls to the staff
J = "local W=api.world.GetWorldAPIs() local S=W.staff "
BOAR = "(function() for _,h in ipairs(W.habitat:GetHabitats()) do if not W.habitat:IsAquarium(h) then local g={} for _,e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do g[#g+1]={tostring(W.animals:EntityIDToAnimalGUID(e)),e} end table.sort(g,function(a,b) return a[1]<b[1] end) if g[1] then return g[1][2] end end end end)()"
PLANT = "(function() local r={} for _,f in ipairs({'GetAllPowerProducerEntityIDs','GetAllWaterTreatmentEntityIDs'}) do for _,e in pairs(W.park[f](W.park) or {}) do local k=MPZ.SetSync.Key(e) if k then r[#r+1]={k,e} end end end table.sort(r,function(a,b) return a[1]<b[1] end) return r[1] and r[1][2] end)()"
def has(pc, who, job): return lua(pc, J + "local x=%s if not x then return 'none' end return tostring((S:DoesJobTypeExistOnSubject(x,S.JobType_%s)))" % (who, job), 4)[0]
for caller, who, job, what in ((1, BOAR, 'AnimalTranquilisation', 'veterinaire'), (2, PLANT, 'FacilityRepair', 'mecanicien')):
    if has(1, who, job) == 'none': print('   no subject for', what); continue
    lua(caller, J + "local x=%s S:RequestJob(x,S.JobType_%s,true,true) return 1" % (who, job), 4); time.sleep(2)
    a, b = has(1, who, job), has(2, who, job); check('%s appele par le PC %d : appel des deux cotes' % (what, caller), a == b == 'true', (a, b))
    lua(3 - caller, J + "local x=%s if S:DoesJobTypeExistOnSubject(x,S.JobType_%s) then S:WithdrawalJob(x,S.JobType_%s) end return 1" % (who, job, job), 4); time.sleep(2)
    a, b = has(1, who, job), has(2, who, job); check('%s : annule par l\'autre joueur' % what, a == b == 'false', (a, b))
check('aucune nouvelle synchronisation, les deux jeux tiennent', alive(1) and alive(2) and val(2, 'MPZ.Link.nSyncs') == N0, (N0, val(2, 'MPZ.Link.nSyncs')))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
