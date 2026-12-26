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
HAND = """local ok,err=pcall(function() local M=require('Editors.Scenery.ModeChangeRequestScenery') local mcr=M:new() mcr:Init()
 mcr:StartPlacingNewOnTerrainProp('%s', nil, false) mcr:PerformModeChange() end) return tostring(ok)..' '..tostring(err)"""
PREV = "tostring(api.undo.IsPreviewingChangeList())..' susp='..tostring(MPZ.Coop.tStats.nSusp or 0)"
def hand(pc, name='Plant_Candelabra_Aloe_Medium_01'):
    """the game's own tool, with a plant in hand, as when the player picks it in the catalogue"""
    r = lua(pc, HAND % name, 6)[0]; time.sleep(6); print('   PC%d prend une plante en main : %s | apercu %s' % (pc, r, val(pc, PREV)), flush=True)
def group(pc, what, sec=40):
    lua(pc, "MPZ.tGroup={%s} return dofile('%st_group.lua')" % (what, D), 5); t = time.time(); r = 'running'
    while time.time() - t < sec:
        time.sleep(2); r = val(pc, 'tostring(MPZ.sGroup)')
        if r != 'running' or not alive(pc): break
    return r
def UNDO():
    """as the game does it: never while the undo system is busy, never with nothing to undo (a call made 3 s after a load, with
    nothing to undo, stopped the guest's game on 23/12: the game's own screens cannot make that call)"""
    for i in range(10):
        r = lua(2, "if api.undo.IsBusy() then return 'busy' end if not api.undo.CanUndo() then return 'nothing to undo' end local ok,e=pcall(api.undo.Undo) return tostring(ok)", 6)[0]
        if r != 'busy': return r
        time.sleep(2)
    return r
if 'hand4' in sys.argv:
    # the guest has a plant in hand when its zoo is loaded again (a zoo sent again reloads the guest's world); then the host places,
    # the guest places, the guest undoes. Seen on 23/12: the guest's game stopped 3 s after such a reload (in a session of tests
    # where scripted edits were still waiting behind the open tool, so this is the clean version of it).
    hand(2); n0 = val(2, 'MPZ.Link.nSyncs'); print('   nouvel envoi du zoo demande par l\'invite :', lua(2, "MPZ.Link.Resync() return 'asked'", 4)[0]); t = time.time()
    while time.time() - t < 180:
        time.sleep(5); a, b = both('MPZ.Link.State()')
        if val(2, 'MPZ.Link.nSyncs') != n0 and 'state=idle session=true' in a and 'state=idle session=true' in b: break
    check('zoo recharge pendant que l\'invite a une plante en main', val(2, 'MPZ.Link.nSyncs') != n0 and alive(1) and alive(2), '%.0f s, apercu invite %s' % (time.time() - t, val(2, PREV) if alive(2) else 'jeu arrete'))
    time.sleep(10); check('les jeux tiennent 10 s apres le rechargement', alive(1) and alive(2))
    if alive(2):
        place(1, 'Plant_Candelabra_Aloe_Medium_01', 60, -396, 10); place(2, 'Plant_Candelabra_Aloe_Large_01', 63, -396, 10)
        a0, b0 = cnt(1), cnt(2); r = UNDO(); time.sleep(8)
        check('annuler par l\'invite apres le rechargement : retire chez les deux, les jeux tiennent', alive(1) and alive(2) and cnt(1) == a0 - 1 and cnt(2) == b0 - 1, '%s PC1 %d->%d PC2 %d->%d' % (r, a0, cnt(1), b0, cnt(2)))
        hand(2); n0 = val(2, 'MPZ.Link.nSyncs'); lua(2, "MPZ.Link.Resync() return 'asked'", 4); t = time.time()
        while time.time() - t < 180:
            time.sleep(5); a, b = both('MPZ.Link.State()')
            if val(2, 'MPZ.Link.nSyncs') != n0 and 'state=idle session=true' in a and 'state=idle session=true' in b: break
        time.sleep(10); ok = place(2, 'Plant_Candelabra_Aloe_Medium_01', 66, -396, 10); r = UNDO(); time.sleep(10)
        check('second rechargement plante en main, pose puis annuler : les jeux tiennent', ok and alive(1) and alive(2) and cnt(1) == cnt(2), '%s %d/%d' % (r, cnt(1), cnt(2)))
elif 'hand6' in sys.argv:
    # The guest has a plant in hand, the host places an object (the guest's game takes the preview away from its tool for that,
    # then gives it one back: no longer the one the tool knows), then the guest's zoo is loaded again. The tool, told to close,
    # cancelled the preview it knew; the other stayed, the load waited 15 s and went on, and the guest's game stopped at the
    # first action it was asked (three times out of three: 23/12 15:29 and 15:59, 24/12 21:33).
    for n in (1, 2):
        hand(2); place(1, 'Plant_Candelabra_Aloe_Medium_01', 60 + 3 * n, -388, 5)
        susp = val(2, 'tostring(MPZ.Coop.tStats.nSusp or 0)')
        n0 = val(2, 'MPZ.Link.nSyncs'); print('   nouvel envoi du zoo demande par l\'invite (apercu %s) :' % val(2, PREV), lua(2, "MPZ.Link.Resync() return 'asked'", 4)[0], flush=True); t = time.time()
        while time.time() - t < 180:
            time.sleep(5); a, b = both('MPZ.Link.State()')
            if not alive(2) or (val(2, 'MPZ.Link.nSyncs') != n0 and 'state=idle session=true' in a and 'state=idle session=true' in b): break
        check('rechargement %d : l\'outil de l\'invite avait perdu puis retrouve son apercu' % n, susp not in ('0', 'nil'), 'apercu repris %s fois' % susp)
        check('rechargement %d : zoo recharge, plante en main apres une action de l\'hote' % n, alive(2) and val(2, 'MPZ.Link.nSyncs') != n0 and alive(1), '%.0f s' % (time.time() - t))
        if not alive(2): break
        check('rechargement %d : plus aucun apercu ouvert dans le jeu de l\'invite' % n, val(2, 'tostring(api.undo.IsPreviewingChangeList())') == 'false', val(2, PREV))
        ok = place(1, 'Plant_Candelabra_Aloe_Medium_01', 60 + 3 * n, -384, 8) and place(2, 'Plant_Candelabra_Aloe_Large_01', 60 + 3 * n, -380, 8)
        if not ok or not alive(2): break
        a0, b0 = cnt(1), cnt(2); r = UNDO(); time.sleep(8)
        check('rechargement %d : annuler par l\'invite, retire chez les deux, les jeux tiennent' % n, alive(1) and alive(2) and cnt(1) == a0 - 1 and cnt(2) == b0 - 1, '%s PC1 %d->%d PC2 %d->%d' % (r, a0, cnt(1), b0, cnt(2)))
elif 'hand8' in sys.argv:
    # The guest's zoo loaded again six times in the same game with a plant in hand, every other time after an action of the host.
    # About seven loads out of ten stopped the guest's game (23-25/12/2026): the objects of the old zoo were destroyed after it was gone.
    for n in range(1, 7):
        hand(2)
        if n % 2 == 0: place(1, 'Plant_Candelabra_Aloe_Medium_01', 57 + 3 * n, -388, 4)
        n0 = val(2, 'MPZ.Link.nSyncs'); lua(2, "MPZ.Link.Resync() return 'asked'", 4); t = time.time()
        while time.time() - t < 120:
            time.sleep(3); a, b = both('MPZ.Link.State()')
            if val(2, 'MPZ.Link.nSyncs') != n0 and 'state=idle session=true' in a and 'state=idle session=true' in b: break
            if time.time() - t > 45 and not alive(2): break
        dt = time.time() - t; time.sleep(8)
        if not check('rechargement %d sur 6, plante en main : les jeux tiennent' % n, alive(2) and alive(1) and val(2, 'MPZ.Link.nSyncs') != n0, '%.0f s, apercu %s' % (dt, val(2, PREV) if alive(2) else 'jeu arrete')): break
        if not place(2, 'Plant_Candelabra_Aloe_Large_01', 57 + 3 * n, -384, 4): break
elif 'hand3' in sys.argv or 'hand7' in sys.argv:
    # issue 1, read again: every crash or freeze of the host came after the guest (re)joined while the host was already building.
    # The host has a plant in hand, THEN the zoo is sent again (the session restarts in the host's game), then the guest places.
    hand(1)
    if 'hand7' in sys.argv:
        # hand7: before the zoo is sent again, the guest places an object. The host's game takes the preview away from its tool
        # for that and gives it one back, which the tool does not know by the same name: after the session restarted in the
        # host's game, nothing knew that preview any more, and every action of the guest waited behind it for ever.
        place(2, 'Plant_Candelabra_Aloe_Medium_01', 57, -386, 5)
        susp = val(1, 'tostring(MPZ.Coop.tStats.nSusp or 0)')
        check('l\'outil de l\'hote avait perdu puis retrouve son apercu avant le nouvel envoi', susp not in ('0', 'nil'), 'apercu repris %s fois' % susp)
    n0 = val(2, 'MPZ.Link.nSyncs'); print('   nouvel envoi du zoo demande par l\'invite :', lua(2, "MPZ.Link.Resync() return 'asked'", 4)[0]); t = time.time()
    while time.time() - t < 180:
        time.sleep(5); a, b = both('MPZ.Link.State()')
        if val(2, 'MPZ.Link.nSyncs') != n0 and 'state=idle session=true' in a and 'state=idle session=true' in b: break
    check('zoo renvoye pendant que l\'hote a une plante en main', val(2, 'MPZ.Link.nSyncs') != n0 and alive(1) and alive(2), '%.0f s, apercu hote %s' % (time.time() - t, val(1, PREV)))
    x = 60
    for name in ('Plant_Candelabra_Aloe_Large_01', 'Plant_Candelabra_Aloe_Medium_01', 'Plant_Candelabra_Aloe_Medium_01'):
        if not place(2, name, x, -390, 20): break
        x += 3
    print('   apercu hote a la fin :', val(1, PREV) if alive(1) else 'jeu arrete')
    check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS) if alive(1) and alive(2) else (alive(1), alive(2)))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(0)
if 'hand5' in sys.argv:
    # issue 4 (report of 23/12/2026, 0.5.2): the guest had an object in hand, the host placed one rock then a group 14 ms later:
    # the guest's game took its tool's preview away a second time and never went on (nothing received any more, the link
    # judged silent every 45 s). One object and a group, asked in the same frame by the host, several times.
    hand(2); x5 = 90
    for i in range(1, 6):
        a0, b0 = cnt(1), cnt(2)
        lua(1, "MPZ.tLan={sOp='PLACE',sName='Plant_Candelabra_Aloe_Large_01',x=%d,y=2.25,z=-380} dofile('%st_lan1.lua') MPZ.tGroup={sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=12,x=%d,y=2.25,z=-400} return dofile('%st_group.lua')" % (x5, D, x5, D), 5)
        t = time.time(); a1, b1 = cnt(1), cnt(2)
        while time.time() - t < 40 and not (a1 == a0 + 13 and b1 == a1): time.sleep(3); a1, b1 = cnt(1), cnt(2)
        if not check('un objet puis un groupe dans la meme image (%d) : chez les deux' % i, a1 == a0 + 13 and b1 == b0 + 13, 'PC1 %d->%d, PC2 %d->%d, apercu invite %s' % (a0, a1, b0, b1, val(2, PREV))): break
        x5 += 8
    check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS) if alive(1) and alive(2) else (alive(1), alive(2)))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(0)
if 'group' in sys.argv:
    # issue 1, the guest's crash: the host moved 38 objects at once, twice, then the guest's game stopped (it had a plant in hand)
    hand(2); a0, b0 = cnt(1), cnt(2)
    r = group(1, "sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=38,x=60,y=2.25,z=-400"); time.sleep(8); a1, b1 = cnt(1), cnt(2)
    check('38 plantes posees d\'un coup par l\'hote : chez les deux', r == 'done 38' and a1 == a0 + 38 and b1 == b0 + 38, (r, a0, a1, b0, b1))
    for i in range(1, 4):
        r = group(1, "sOp='MOVE',x=60,y=2.25,z=-400,dz=%d" % (i * 3)); time.sleep(20)
        check('38 plantes deplacees d\'un coup (%d) : les jeux tiennent 20 s' % i, r == 'done 38' and alive(1) and alive(2), (r, alive(1), alive(2)))
        if not (alive(1) and alive(2)): break
    if alive(1) and alive(2):
        a, b = both(PARTS); check('memes pieces a la fin', a == b, (a, b)); print('   apercu de l\'invite', val(2, PREV))
    check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS) if alive(1) and alive(2) else (alive(1), alive(2)))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(0)
x = 60
if 'hand' in sys.argv or 'hand2' in sys.argv:
    # issue 1: the game that receives has a plant in hand (its tool keeps a preview open) while the other player places
    # (one direction for each run: the tool stays open in the game that holds the plant)
    for me, other in (((2, 1),) if 'hand2' in sys.argv else ((1, 2),)):
        hand(me); s0 = val(me, PREV)
        for name in ('Plant_Candelabra_Aloe_Large_01', 'Plant_Candelabra_Aloe_Medium_01', 'Plant_Candelabra_Aloe_Medium_01', 'Tree_Palm_Banana_02'):
            if not place(other, name, x, -390, 15): break
            x += 3
        print('   PC%d apercu avant/apres : %s / %s' % (me, s0, val(me, PREV) if alive(me) else 'jeu arrete'), flush=True)
        if not (alive(1) and alive(2)): break
        lua(me, "pcall(function() local w=api.world.GetScript(api.world.GetActive()) local h=w:GetHUD() end) return 1", 3)
    check('une plante en main chez celui qui recoit : les jeux tiennent', alive(1) and alive(2), (alive(1), alive(2)))
    print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(0 if alive(1) and alive(2) else 1)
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
