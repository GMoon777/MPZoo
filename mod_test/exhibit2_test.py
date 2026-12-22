"""Two PCs: settings of an exhibit and names of the park's zones, changed by each player with the calls the game's screens make.
  python exhibit2_test.py   (a game running: host PC 1, guest PC 2, through the lobby; the test zoo has an exhibit)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
N0 = val(2, 'MPZ.Link.nSyncs')
W = "local W=api.world.GetWorldAPIs() local X,PZ=W.exhibits,W.parkzone local e for _,x in pairs(W.facilities:GetAllExhibitEntityIDs()) do e=x end local z for _,x in pairs(PZ:GetAllParkZones(PZ.ParkZoneGridType_Ecosystem)) do if PZ:GetParkZoneStableIDFromEntityID(x)==1 then z=x end end "
def fn(s): return "(function() %s return %s end)()" % (W, s)
def do(pc, s): r = lua(pc, W + s + ' return "ok"', 5)[0]; time.sleep(3); return r == 'ok' or print('   PC%d %s' % (pc, r))
def same(name, expr, ok):
    t = time.time(); a, b = both(expr)
    while not (a == b and ok(a)) and time.time() - t < 15: time.sleep(2); a, b = both(expr)
    return check(name, a == b and ok(a), (a[:90], b[:90]))
OPEN = fn("tostring(X:GetExhibitIsOpen(e))"); SPE = fn("(function() local r={} for _,v in pairs(X:GetExhibitInteriorSpecies(e) or {}) do r[#r+1]=tostring(v) end table.sort(r) return 'especes '..table.concat(r,',') end)()"); NAME = fn("tostring(PZ:GetParkZoneName(z))")
sp = val(1, fn("(function() local r,t={},X:GetExhibitType(e) for _,v in pairs(X:GetAnimalDatabaseEntries()) do if X:ExhibitTypeSupportsSpecies(t,v.sSpecies) then r[#r+1]=v.sSpecies end end table.sort(r) return table.concat(r,' ') end)()")).split()
do(1, "X:SetExhibitIsOpen(e,false)"); same('exhibit ferme par l\'hote', OPEN, lambda s: s == 'false'); do(2, "X:SetExhibitIsOpen(e,true)"); same('... rouvert par l\'invite', OPEN, lambda s: s == 'true')
do(2, "X:SetExhibitInteriorSpecies(e,'%s')" % sp[0]); same('espece choisie par l\'invite', SPE, lambda s: sp[0] in s); do(1, "X:SetExhibitInteriorSpecies(e,'%s')" % sp[2]); same('espece choisie par l\'hote', SPE, lambda s: sp[2] in s)
do(1, "PZ:SetParkZoneName_PlayerOverride(z,'Savane du Sud')"); same('zone renommee par l\'hote', NAME, lambda s: s == 'Savane du Sud'); do(2, "PZ:SetParkZoneName_PlayerOverride(z,'Étang')"); same('... puis par l\'invite', NAME, lambda s: s not in ('Savane du Sud', 'nil') and 'tang' in s)
check('aucun rechargement, aucune erreur, les jeux tiennent', alive(1) and alive(2) and val(2, 'MPZ.Link.nSyncs') == N0 and both('MPZ.Coop.tStats.nError') == ('0', '0'), both('MPZ.Coop.tStats.nError'))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
