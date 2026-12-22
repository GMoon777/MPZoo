"""Diseases on two PCs, in the real game: made, found out and cured in the host's zoo, followed in the guest's.
  python health2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
A = "local W=api.world.GetWorldAPIs() local A=W.animals local ids={} for _,h in ipairs(W.habitat:GetHabitats()) do for _,e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do ids[#ids+1]={tostring(A:EntityIDToAnimalGUID(e)),e} end end table.sort(ids,function(a,b) return a[1]<b[1] end) local e=ids[1][2] local id=next(A:GetDiseasesForSpecies(A:GetSpecies(e))) "
SHOW = "(function() local r={} for g in (MPZ.HealthSync.Frame()..';'):gmatch('([^;]*);') do if g~='' then r[#r+1]=g:sub(1,6)..g:match('=.*') end end return #r..' '..table.concat(r,' ') end)()"
def do(code): return lua(1, A + code + ' return "ok"', 4)[0]
def same(name, want=None, sec=45):
    t = time.time()
    while time.time() - t < sec:
        a, b = both(SHOW)
        if a == b and (want is None or want(a)): return check(name, True, a)
        time.sleep(2)
    return check(name, False, (a, b))
same('les memes malades au depart', sec=60)
if val(1, "(function() %s return A:IsAnimalInfected(e) end)()" % A) == 'true': do('A:ToggleInfection(e,id)'); time.sleep(1)
n0 = val(1, SHOW).split()[0]; same('gueri chez l\'hote : gueri chez l\'invite', lambda s: s.split()[0] == n0, 60)
do('A:SetAnimalInfected(e,id)'); same('malade chez l\'hote : malade chez l\'invite', lambda s: int(s.split()[0]) == int(n0) + 1)
do('A:SetAnimalDiseaseIdentified(e)'); same('maladie diagnostiquee des deux cotes', lambda s: '=1' in s)
do('A:ReportAnimalIllnessTreated(e)'); same('soignee chez l\'hote : gueri des deux cotes', lambda s: s.split()[0] == n0, 60)
check('les deux jeux tiennent', alive(1) and alive(2))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
