"""What 0.5.14 brings, on two PCs in one round: blueprints of the player's own (a building by the host, a habitat with its pond by the guest), a shoal
of fish, and a zoo of the guest's that reaches the host while it is in the planet hub (issue 8).
  python new14_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import os, sys, time
from tlib import *
T0 = time.time()
solo = open(os.path.join(HERE, 'solo_test.py'), encoding='utf8').read(); hub = open(os.path.join(HERE, 'hub2_test.py'), encoding='utf8').read()
def part(s, a, b): i = s.index(a); return s[i:s.index(b, i)]
exec(part(solo, 'SNAP = """', 'SYNCS = ')); exec(part(solo, 'OWNSAVE = """', 'def ownbp'))
exec(part(hub, 'HUB = "', 'ANIMALS = ')); exec(part(hub, 'def wait(', 'for pc in (1, 2):'))
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
    lua(pc, SNAP, 4)
def until(pc, expr, test, sec):
    t = time.time(); r = val(pc, expr, 6)
    while time.time() - t < sec and not test(r): time.sleep(2); r = val(pc, expr, 6)
    return r
def errs(): return both("MPZ.Coop.tStats.nError")
NEW = "(function() MPZ.Solo.own, MPZ.Solo.n = MPZ.Solo.new(MPZ.Solo.a, MPZ.Solo.snap()) return MPZ.Solo.n end)()"
def place(pc, path, x, z, fx, fz):
    lua(pc, "MPZ.Solo.hab = {} for _, e in pairs(api.world.GetWorldAPIs().facilities:GetAllHabitatsEntityIDs() or {}) do MPZ.Solo.hab[e] = true end MPZ.Solo.a = MPZ.Solo.snap() MPZ.sBp = '' return 1", 5)
    lua(pc, "MPZ.tBp={sPath='%s',x=%s,z=%s,fx=%s,fz=%s} return dofile('%st_bp2.lua')" % (path, x, z, fx, fz, D), 4)
    r = until(pc, 'tostring(MPZ.sBp)', lambda r: r.startswith(('PLACED', 'REFUSED', 'ERROR')), 60); time.sleep(3)
    return r, val(pc, NEW, 6)
def own(pc, path, x, z):
    who, other, s0 = 'hote' if pc == 1 else 'invite', 3 - pc, syncs(2)
    p0 = both(PARTS); r, n = place(pc, '/run/Blueprints/%s.blueprint' % path, x, z, 0.6, 0.8); lua(pc, OWNSAVE, 4); time.sleep(2)
    s = val(pc, 'MPZ.sMine'); lua(pc, 'api.undo.Undo() return 1', 3)
    until(other, PARTS, lambda q: q == p0[0], 40); a = both(PARTS)
    if not check('%s : %s posee, enregistree, annulee partout' % (who, path), r.startswith('PLACED') and s == 'true' and a == p0, (r, s, n, p0, a)): return
    r, n2 = place(pc, '/run/MPZoo/mine.bin', x, z - 20, 1, 0); mine = val(pc, PARTS)
    there = until(other, PARTS, lambda q: q == mine, 60)
    check('%s : son plan personnel est chez l\'autre joueur' % who, r.startswith('PLACED') and n2 == n and there == mine != p0[0], (r, n, n2, mine, there))
    LOOK = "(function() MPZ.tBp={x=%s,z=%s} return dofile('%sq_bp2.lua') end)()" % (x, z - 20, D)
    A, B = [val(k, LOOK, 6).split(' ground=') for k in (pc, other)]
    bad = [(p, q) for p, q in zip(A[-1].split(), B[-1].split()) if p != q and abs(float(p) - float(q)) > 0.35]
    check('... le meme sol et la meme eau', A[0].split('lakes=')[-1] == B[0].split('lakes=')[-1] and len(bad) <= 2, (A[0], B[0], bad[:4]))
    time.sleep(12); check('... et aucun zoo recharge', syncs(2) == s0 and both(REST) == ('true', 'true'), (s0, syncs(2), both(REST)))
    lua(pc, 'api.undo.Undo() return 1', 3); q = until(other, PARTS, lambda q: q == p0[0], 40); check('... annule chez les deux', both(PARTS) == p0, (p0, both(PARTS)))
own(1, 'HabitatProps/SHL_Building_Large_01', -200, -280)
own(2, 'Habitats/HAB_Afri_SemiAqua_M', -200, -280)

# a shoal of fish
FISH = """(function() local W=api.world.GetWorldAPIs() local r={} for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if W.animals:IsSpeciesABoid(W.animals:GetSpecies(e)) then
 r[#r+1]=MPZ.GuidOf(e)..' '..W.animals:GetGender(e)..' '..tostring(MPZ.Twin.Shown(e)) end end table.sort(r) return #r..':'..table.concat(r,';') end)()"""
s0 = syncs(2); f0 = both(FISH)
r = lua(1, "local W=api.world.GetWorldAPIs() local h=W.facilities:GetAllHabitatsEntityIDsByType().Aquatic[1] return tostring(h)..tostring(pcall(function() return W.facilities:CreateAnimalInHabitat(h,2,1,'Rudd_Common') end))", 5)[0]
time.sleep(3)
for _ in range(10):   # (out of its crate, as the button of its window does)
    u = lua(1, "local W=api.world.GetWorldAPIs() local A=W.animals for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities()) do if A:IsSpeciesABoid(A:GetSpecies(e)) and A:IsAnimalBoxed(e) then if A:IsAnimalUnboxableByPlayer(e) then A:UnboxAnimal(e) return 'opened' end return 'not yet' end end return 'out'", 4)[0]
    if u == 'out': break
    time.sleep(3)
mine = until(1, FISH, lambda q: q != f0[0], 30); there = until(2, FISH, lambda q: q == mine, 150)
check('un banc de poissons de l\'hote est chez l\'invite, avec ses genes', mine == there != f0[0], (r, mine[:160], there[:160], val(1, "(function() local W=api.world.GetWorldAPIs() for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities()) do if W.animals:IsSpeciesABoid(W.animals:GetSpecies(e)) then return 'caisse '..tostring(W.animals:IsAnimalBoxed(e)) end end end)()")))
check('... sans recharger', syncs(2) == s0, (s0, syncs(2)))

# issue 8: the guest's zoo comes to the host, and the player who gets the answer is in the hub
for away in (2, 1):
    name = 'invite' if away == 2 else 'hote'; s0 = both('MPZ.Link.nSyncs')
    lua(2, "MPZ.Link.ShareZoo('essai',0) return 1", 3)
    if away == 2: until(2, 'tostring(MPZ.Link.sHandoff)', lambda q: q in ('sending', 'sent'), 30)
    lua(away, HUB, 3); dt, r = wait(away, W, 'startscreenglobe', 60); check('%s au hub pendant que le zoo de l\'invite part' % name, dt is not None, r)
    time.sleep(35); lua(away, BACK, 3); dt, r = wait(away, W, 'sandbox game', 120); check('... de retour', dt is not None, r)
    check('... la session reprend chez les deux', rest(240), both(W)); check('... aucun jeu ne s\'est arrete', alive(1) and alive(2)); same_parts('... les memes pieces')
    act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); time.sleep(5); same_parts('... une construction passe encore'); act(1, "sOp='DELETE'"); time.sleep(4)
check('aucune erreur', errs() == ('0', '0'), errs())
sys.exit(0 if summary(T0) else 1)
