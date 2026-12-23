"""Settings of a habitat on two PCs, in the real game: food grade, contraceptives of a species, thermostat, pinned species.
Each is made with the call the habitat's window makes, by one player, and read in the other game.
  python habitat2_test.py   (a game running: host PC 1, guest PC 2, through the lobby, a zoo with animals in a habitat)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
N0 = val(2, 'MPZ.Link.nSyncs')
# the habitat of the animal with the smallest GUID: the same one in both games
W = ("local W=api.world.GetWorldAPIs() local A,Hb=W.animals,W.habitat local best,h,sp for _,x in ipairs(Hb:GetHabitats()) do "
     "for _,e in ipairs(Hb:GetAnimalsInHabitat(x) or {}) do local g=tostring(A:EntityIDToAnimalGUID(e)) if not best or g<best then best,h,sp=g,x,A:GetSpecies(e) end end end ")
def fn(body): return "(function() %s if not h then return 'no habitat' end %s end)()" % (W, body)
def do(pc, code): r = lua(pc, W + code + ' return "done"', 5)[0]; time.sleep(3); return r if r == 'done' else print('   PC%d %s' % (pc, r), flush=True)
def g(call): return "(function() local t={pcall(function() return %s end)} local r={} for i=2,#t do r[#r+1]=tostring(t[i]) end return (t[1] and '' or 'ERR ')..table.concat(r,',') end)()" % call
FOOD = fn("return tostring(sp)..' grade='.." + g("Hb:GetFoodGrade(h,sp)"))
PILL = fn("return " + g("Hb:GetSpeciesContraceptiveSetting(h,sp)"))
THER = fn("return " + g("Hb:GetThermostatData(h)"))
print('   habitat', both(fn("return tostring(best):sub(1,8)..' '..tostring(sp)..' animals='..#(Hb:GetAnimalsInHabitat(h) or {})")))
print('   functions with Pin/Carcass:', val(1, "(function() local W=api.world.GetWorldAPIs() local r={} local function scan(t) for k in pairs(t or {}) do if type(k)=='string' and (k:find('Pin') or k:find('Carcass')) then r[#r+1]=k end end end scan(W.habitat) local mt=getmetatable(W.habitat) if mt and type(mt.__index)=='table' then scan(mt.__index) end table.sort(r) return table.concat(r,' ') end)()")[:400])
def changed(name, pc, expr, code, want=None):
    """one player makes the change; it must show in the player's own game, then be the same in the other one"""
    before = val(pc, expr); do(pc, code); t = time.time()
    while time.time() - t < 20:
        x, y = both(expr)
        if x == y and x != before: break
        time.sleep(2)
    mine = (x, y)[pc - 1]
    if mine == before: print('   sans objet ici : %s (%s ne change pas chez celui qui le fait)' % (name, before)); return None
    return check(name, x == y and (want is None or want in x), (before, x, y))
x, y = both(FOOD); check('nourriture : la meme au depart', x == y and 'ERR' not in x, (x, y))
try: g0 = int(float(x.split('grade=')[1]))
except Exception: g0 = 1
g1 = 2 if g0 != 2 else 1
changed('qualite de nourriture changee par l\'hote', 1, FOOD, "Hb:SetFoodGrade(h,sp,%d)" % g1, 'grade=%d' % g1)
changed('qualite de nourriture remise par l\'invite', 2, FOOD, "Hb:SetFoodGrade(h,sp,%d)" % g0, 'grade=%d' % g0)
x, y = both(PILL); check('contraceptifs : les memes au depart', x == y and 'ERR' not in x, (x, y)); p0 = x == 'true'
changed('contraceptifs de l\'espece changes par l\'invite', 2, PILL, "Hb:SetSpeciesContraceptiveSetting(h,sp,%s)" % ('false' if p0 else 'true'))
changed('contraceptifs remis par l\'hote', 1, PILL, "Hb:SetSpeciesContraceptiveSetting(h,sp,%s)" % ('true' if p0 else 'false'))
x, y = both(THER); print('   thermostat', x, '/', y); check('thermostat : le meme au depart', x == y and 'ERR' not in x, (x, y))
on = x.split(',')[2] == 'true' if x.count(',') >= 3 else False
changed('thermostat %s par l\'hote' % ('eteint' if on else 'allume'), 1, THER, "Hb:SetThermostatEnabled(h,%s)" % ('false' if on else 'true'))
changed('temperature du thermostat reglee par l\'invite', 2, THER, "Hb:SetThermostatTemperature(h,17)")
changed('thermostat remis par l\'invite', 2, THER, "Hb:SetThermostatEnabled(h,%s)" % ('true' if on else 'false'))
# pinned species: no reading known, so the message itself is followed (sent by one, applied without error by the other)
for pc, b in ((2, 'true'), (1, 'false')):
    o = 3 - pc; s0, r0, e0 = int(val(pc, 'MPZ.SetSync.nSent')), int(val(o, 'MPZ.SetSync.nRecv')), val(o, 'MPZ.Coop.tStats.nError')
    do(pc, "Hb:SetHabitatSpeciesPinnedStatus(h,sp,%s)" % b); time.sleep(3)
    s1, r1, e1 = int(val(pc, 'MPZ.SetSync.nSent')), int(val(o, 'MPZ.SetSync.nRecv')), val(o, 'MPZ.Coop.tStats.nError')
    check('espece epinglee=%s par le PC %d : envoyee, appliquee sans erreur chez l\'autre' % (b, pc), s1 == s0 + 1 and r1 == r0 + 1 and e1 == e0, (s0, s1, r0, r1, e0, e1))
check('aucune erreur, aucune nouvelle synchronisation, les jeux tiennent', val(2, 'MPZ.Link.nSyncs') == N0 and val(1, 'MPZ.Coop.tStats.nError') == '0' and val(2, 'MPZ.Coop.tStats.nError') == '0' and alive(1) and alive(2),
      (val(2, 'MPZ.Link.nSyncs'), N0, val(1, 'MPZ.Coop.tStats.nError'), val(2, 'MPZ.Coop.tStats.nError')))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
