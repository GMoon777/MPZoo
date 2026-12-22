"""Fences after a synchronisation, on two PCs: their entity ids are not the same in the two games, they are named by where they stand. A panel of a
habitat is taken away by each player, then put back by undoing.   python fence2_test.py   (a game running through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
LIST = """(function() local W=api.world.GetWorldAPIs() local hb,H=W.habitatboundary,W.habitat local r={} for _,h in ipairs(H:GetHabitats()) do local n=0 local t=hb:GetBoundaryObjectsForHabitat(H:GetHabitatIDFromEntityID(h)) for _,x in pairs(t or {}) do if type(x)=='table' then for o in pairs(x) do if type(o)~='number' and type(o)~='string' then local ok,d=pcall(function() return o:GetAllData() end) if ok and d and d.vBasePosStart then n=n+1 end end end end end r[#r+1]=n end table.sort(r) return #r..' '..table.concat(r,',') end)()"""
# the panel of a habitat that comes first by its place: the same choice in both games
PANEL = """(function() local W=api.world.GetWorldAPIs() local hb,H=W.habitatboundary,W.habitat local r={} for _,h in ipairs(H:GetHabitats()) do if not H:IsAquarium(h) then local t=hb:GetBoundaryObjectsForHabitat(H:GetHabitatIDFromEntityID(h)) for _,x in pairs(t or {}) do if type(x)=='table' then for o in pairs(x) do if type(o)~='number' and type(o)~='string' then local ok,d=pcall(function() return o:GetAllData() end) if ok and d and d.vBasePosStart then local a,b=d.vBasePosStart,d.vBasePosEnd r[#r+1]=string.format('%.9g,%.9g,%.9g>%.9g,%.9g,%.9g',a:GetX(),a:GetY(),a:GetZ(),b:GetX(),b:GetY(),b:GetZ()) end end end end end end end table.sort(r) return #r>0 and table.concat(r,' ') or 'none' end)()"""
def same(name, want=None, sec=25):
    t = time.time()
    while True:
        a, b = both(LIST)
        if a == b and (want is None or want(a)) or time.time() - t > sec: return check(name, a == b and (want is None or want(a)), (a, b))
        time.sleep(1.5)
same('memes clotures au depart'); n0 = val(1, LIST); cand = val(1, PANEL).split(); print('   panels', len(cand)); share0 = both("tostring(MPZ.Link.tShareAt ~= nil)")
p = None
for c in cand[::3] + cand[1::3] + cand[2::3]:   # the game refuses some (a lake, a gate...)
    lua(1, "MPZ.Coop.LocalBarrier('BARRIER||||sQ%s') return 1" % c, 4); time.sleep(1.5)
    if val(1, LIST) != n0: p = c; break
print('   panel', p); check('un panneau peut etre retire', p is not None)
same('panneau d\'un enclos retire par le PC 1', lambda s: s != n0); lua(1, "api.undo.Undo() return 1", 4); time.sleep(3); same('... et remis en annulant', lambda s: s == n0)
lua(2, "MPZ.Coop.LocalBarrier('BARRIER||||sQ%s') return 1" % p, 4); time.sleep(3); same('le meme retire par le PC 2', lambda s: s != n0); lua(2, "api.undo.Undo() return 1", 4); time.sleep(3); same('... et remis en annulant', lambda s: s == n0)
check('rien n\'a demande le partage du zoo', both("tostring(MPZ.Link.tShareAt ~= nil)") == share0 == ('false', 'false'), both("tostring(MPZ.Link.tShareAt ~= nil)")); same_parts('memes pieces'); check('les deux jeux tiennent', alive(1) and alive(2))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
