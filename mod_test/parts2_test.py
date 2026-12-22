"""The settings of placed parts on two PCs, in the real game: colours of one part, of several at once, of a new part and of a copy, text and
font of a sign, a light, undo; changed by each player.   python parts2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, re
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
N0 = val(2, 'MPZ.Link.nSyncs')
FLEX = "(function() local W=api.world.GetWorldAPIs() local set=W.scenery:CreateBuildingPartSet() set:Add(%s) local r={} for k,t in pairs(W.scenery_flexicolour:GetFlexiColourForPartSet(set)) do for _,u in pairs(t) do if not u.bIsPattern and u.vColour then r[#r+1]=string.format('%%s=%%.2f,%%.2f,%%.2f',tostring(k),u.vColour:GetX(),u.vColour:GetY(),u.vColour:GetZ()) break end end end table.sort(r) return table.concat(r,' ') end)()"
def near(a, b):
    x, y = (re.findall(r'(\S+)=([\d.]+),([\d.]+),([\d.]+)', s) for s in (a, b))
    return len(x) == len(y) > 0 and all(p[0] == q[0] and all(abs(float(i) - float(j)) < 0.04 for i, j in zip(p[1:], q[1:])) for p, q in zip(x, y))
def edit(pc, ids, body, extra=''):
    r = lua(pc, "MPZ.tPartTest={ids={%s},%s fn=function(o,i,W) %s end} return dofile('%st_part.lua')" % (','.join(map(str, ids)), extra, body, D), 4)[0]
    t = time.time()
    while time.time() - t < 20:
        r = val(pc, 'MPZ.sPartTest')
        if r != 'running': break
        time.sleep(1)
    time.sleep(3)
    if r != 'done': print('   PC%d edit: %s' % (pc, r), flush=True)
    return r == 'done'
def one(kind): return val(1, "(function() local W=api.world.GetWorldAPIs() for id=1,20000 do if W.placement:GetPartResourceName(id) and W.scenery:%s(id) then return id..' '..W.placement:GetPartResourceName(id) end end return 'none' end)()" % kind, 6)
def theirs(pc, id): return val(pc, "tostring(MPZ.Coop.IdsOf(1)[%s] or %s)" % (id, id))   # the other game's number of a part built in the session
print('   module', both("MPZ.PartSet and 'ok' or 'missing'"))
act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); time.sleep(2); a1 = val(1, 'MPZ.nLanPart'); a2 = theirs(1, a1)
act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=32,y=2.25,z=-380"); time.sleep(2); b1 = val(1, 'MPZ.nLanPart'); b2 = theirs(1, b1)
f0 = val(1, FLEX % a1); tags = [x.split('=')[0] for x in f0.split()]; print('   colours', f0[:200], 'ids', a1, a2, b1, b2)
check('la piece d\'essai a des couleurs, les memes des deux cotes', len(tags) > 0 and near(f0, val(2, FLEX % a2)), (f0[:80], val(2, FLEX % a2)[:80]))
if tags:
    TAG = "'%s'" % tags[0]; V = "require('Vector3'):new"
    ok = edit(1, [a1], "o:SetColour(%s,%s(0.8,0.1,0.1))" % (TAG, V)); x, y = val(1, FLEX % a1), val(2, FLEX % a2)
    check('couleur changee par l\'hote', ok and x != f0 and near(x, y), (x[:90], y[:90]))
    ok = edit(2, [a2, b2], "o:SetColour(%s,%s(0.1,0.7,0.2))" % (TAG, V), 'bComposite=true,'); xs = [(val(1, FLEX % p), val(2, FLEX % q)) for p, q in ((a1, a2), (b1, b2))]
    check('deux pieces recolorees ensemble par l\'invite', ok and all(near(p, q) and p != x for p, q in xs), xs)
    ok = edit(1, [a1], "local p=o:GetPosition() o:SetTransform(require('TransformQ').FromOrPos(o:GetQuaternion(),%s(p:GetX()+20,p:GetY(),p:GetZ())),{})" % V, 'bClone=true,'); c1 = val(1, 'MPZ.nLanPart'); c2 = theirs(1, c1)
    check('copie : garde la couleur chez l\'autre', ok and c1 != a1 and near(val(1, FLEX % c1), val(2, FLEX % c2)) and near(val(1, FLEX % c1), val(1, FLEX % a1)), (val(1, FLEX % c1)[:80], val(2, FLEX % c2)[:80]))
    ok = edit(2, [a2], "o:ResetCustomisation(%s)" % TAG); check('couleur d\'origine remise par l\'invite', ok and near(val(1, FLEX % a1), f0) and near(val(2, FLEX % a2), f0), (val(1, FLEX % a1)[:80], f0[:80]))
    if ok and c1 != a1: act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % c1); time.sleep(2)
for p in (a1, b1): act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % p); time.sleep(2)
same_parts('pieces identiques')
s = one('IsSignPart').split(); print('   sign', s)
if len(s) == 2:
    READ = "(function() local G=api.world.GetWorldAPIs().scenery_signage return tostring(G:GetTextOnSign(%s))..' / '..tostring(G:GetFontOnSign(%s)) end)()" % (s[0], s[0]); t0 = val(1, READ)
    ok = edit(1, [s[0]], "W.scenery_signage:SetTextOnSign(o,'Lions | bienvenue')"); x, y = both(READ); check('texte d\'un panneau change par l\'hote', ok and x == y and 'Lions | bienvenue' in x, (t0, x, y))
    ok = edit(2, [s[0]], "W.scenery_signage:SetTextOnSign(o,'Tigres')"); x, y = both(READ); check('texte change par l\'invite', ok and x == y and 'Tigres' in x, (x, y))
s = one('IsLightPart').split(); print('   light', s)
if len(s) == 2:
    READ = "tostring(api.world.GetWorldAPIs().scenery_lights:GetLightState(%s))" % s[0]; t0 = val(1, READ)
    for pc, v in ((1, 2), (2, 1)):
        ok = edit(pc, [s[0]], "W.scenery_lights:SetLightState(o,%d)" % v); x, y = both(READ); check('lumiere reglee par le PC %d' % pc, ok and x == y and x == str(v), (t0, x, y))
check('aucune nouvelle synchronisation, les deux jeux tiennent', alive(1) and alive(2) and val(2, 'MPZ.Link.nSyncs') == N0, (N0, val(2, 'MPZ.Link.nSyncs')))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
