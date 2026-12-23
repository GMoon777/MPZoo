"""Two PCs: plants placed by each player. Asked by the reports of issue 1 (23/12/2026): the host's game crashed or froze a few
seconds after the guest placed an aloe ('Plant_Candelabra_Aloe_Large_01' twice out of two, '..._Medium_01' after several).
  python plant_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
N = "(function() local P,n=api.world.GetWorldAPIs().placement,0 for id=1,30000 do if P:GetPartResourceName(id) then n=n+1 end end return n end)()"
def cnt(pc):
    try: return int(val(pc, N, 6))
    except ValueError: return -1
def act(pc, what): lua(pc, "MPZ.tLan={%s} return dofile('%st_lan1.lua')" % (what, D), 4); time.sleep(4)
def place(pc, name, x, z, hold=20):
    """one plant placed by that player: both games must have it and still answer `hold` seconds later"""
    other = 3 - pc; a0, b0 = cnt(pc), cnt(other)
    act(pc, "sOp='PLACE',sName='%s',x=%s,y=2.25,z=%s" % (name, x, z)); time.sleep(3); a1, b1 = cnt(pc), cnt(other)
    ok = a1 == a0 + 1 and b1 == b0 + 1; t = time.time()
    while ok and time.time() - t < hold:
        time.sleep(5)
        if not (alive(1) and alive(2)): ok = False
    return check('%s pose par PC%d : chez les deux, les jeux tiennent %d s' % (name.replace('Plant_Candelabra_', ''), pc, hold), ok and alive(1) and alive(2), 'PC%d %d->%d, PC%d %d->%d, en vie %s/%s' % (pc, a0, a1, other, b0, b1, alive(1), alive(2)))
x = 60
for pc, name, hold in ((2, 'Plant_Candelabra_Aloe_Large_01', 60), (2, 'Plant_Candelabra_Aloe_Medium_01', 15), (2, 'Plant_Candelabra_Aloe_Medium_01', 15), (2, 'Plant_Candelabra_Aloe_Medium_01', 15),
                       (2, 'Plant_Candelabra_Aloe_Medium_01', 15), (2, 'Plant_Candelabra_Aloe_Medium_01', 60), (2, 'Tree_Palm_Banana_02', 30),
                       (1, 'Plant_Candelabra_Aloe_Large_01', 60), (1, 'Plant_Candelabra_Aloe_Medium_01', 30)):
    if not place(pc, name, x, -380): break
    x += 3
if alive(1) and alive(2):
    # the last plant, moved by the one who placed it
    act(1, "sOp='MOVE',x=%s,y=2.25,z=-372" % x); time.sleep(30); check('plante deplacee par l\'hote : les jeux tiennent', alive(1) and alive(2), both(STATS))
    a, b = both(PARTS); check('memes pieces a la fin', a == b, (a, b))
check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS) if alive(1) and alive(2) else (alive(1), alive(2)))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
