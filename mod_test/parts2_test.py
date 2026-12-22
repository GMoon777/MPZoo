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
act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-404"); time.sleep(2); b1 = val(1, 'MPZ.nLanPart'); b2 = theirs(1, b1)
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
# several at once, with the functions the selection tool and the brush use; one undo takes all of them
SPOTS = "(function() local W=api.world.GetWorldAPIs() local P,S,T=W.placement,W.scenery_puppets,W.transform local r={} for id=1,30000 do if P:GetPartResourceName(id)=='fac_guest_tourpoint' then local p=T:CalculateWorldPosition(S:PlacementIDToEntityID(id)) r[#r+1]=string.format('%.0f,%.0f',p:GetX(),p:GetZ()) end end table.sort(r) return #r..' '..table.concat(r,' ') end)()"
def spots(name, want, sec=20):
    t = time.time()
    while True:
        a, b = both(SPOTS)
        if a == b and want(a) or time.time() - t > sec: return check(name, a == b and want(a), (a, b))
        time.sleep(1)
def undo(pc): lua(pc, 'api.undo.Undo() return 1', 3); time.sleep(3)
V = "require('Vector3'):new"; TO = "local p=o:GetPosition() o:SetTransform(require('TransformQ').FromOrPos(o:GetQuaternion(),%s(%%s,2.25,%%s)),{})" % V
for pc in (1, 2):
    z = -404 - 6 * (pc - 1)
    edit(pc, [], TO % ('14+6*i', z), "sMany='brush',sName='FAC_Guest_TourPoint',"); spots('pinceau du PC %d : trois objets d\'un coup' % pc, lambda s: s.startswith('3 '))
    ids = val(pc, "(function() local P=api.world.GetWorldAPIs().placement local r={} for id=1,30000 do if P:GetPartResourceName(id)=='fac_guest_tourpoint' then r[#r+1]=id end end return table.concat(r,' ') end)()").split()
    edit(pc, ids, TO % ('p:GetX()', z - 3), "sMany='move',"); spots('selection deplacee par le PC %d' % pc, lambda s: s.startswith('3 ') and s.count(',%d' % (z - 3)) == 3)
    edit(pc, ids, TO % ('p:GetX()+30', z - 3), "sMany='clone',"); spots('selection copiee par le PC %d' % pc, lambda s: s.startswith('6 '))
    undo(pc); spots('annuler retire toute la copie', lambda s: s.startswith('3 ')); undo(pc); spots('annuler remet la selection en place', lambda s: s.startswith('3 ') and s.count(',%d' % z) == 3); undo(pc); spots('annuler retire tout', lambda s: s.startswith('0'))
r = val(2, "MPZ.Coop.Local('PLACE|1|nil|20|2|-404|0|0|1|0|1|0|1')"); time.sleep(3); check('piece inconnue demandee par un message : refusee, le jeu tient', alive(2), r)
same_parts('pieces identiques apres les lots'); check('aucun partage du zoo demande', both("tostring(MPZ.Link.tShareAt ~= nil)") == ('false', 'false'), both("tostring(MPZ.Link.tShareAt ~= nil)"))
# a sign with a text: none in the test zoo, so one is found in the game's own list of parts and placed
TAGS = "(function() local D=api.database local function all(ps) D.BindComplete(ps) D.Step(ps) local t=D.GetAllResults(ps,false,0) D.Reset(ps) return t end local r={} for _,x in pairs(all(D.GetPreparedStatementInstance('ModularScenery','GetAllTagsTest'))) do local s=tostring(type(x)=='table' and (x[1] or x[0]) or x) if s:find('ign') or s:find('ext') or s:find('etter') then r[#r+1]=s end end return table.concat(r,' ') end)()"
NAMES = "(function() local D=api.database local ps=D.GetPreparedStatementInstance('ModularScenery','GetPartNamesForTag') D.BindParameter(ps,1,'%s') D.BindComplete(ps) D.Step(ps) local t=D.GetAllResults(ps,false,0) D.Reset(ps) local r={} for _,x in pairs(t) do r[#r+1]=tostring(type(x)=='table' and (x[1] or x[0]) or x) end return table.concat(r,' ',1,math.min(#r,40)) end)()"
tags_ = val(1, TAGS, 5).split(); print('   tags', tags_[:30]); s, tried = [], 0
for t in sorted(tags_, key=lambda t: ('Text' not in t, 'Sign' not in t)):
    for nm in val(1, NAMES % t, 5).split()[:40]:
        if tried > 14 or s or not re.search('(?i)sign|text|board|banner', nm): continue
        tried += 1; act(1, "sOp='PLACE',sName='%s',x=20,y=2.25,z=-404" % nm); time.sleep(1); q = val(1, 'MPZ.nLanPart')
        if val(1, "tostring(api.world.GetWorldAPIs().placement:GetPartResourceName(%s) ~= nil and api.world.GetWorldAPIs().scenery:IsSignPart(%s))" % (q, q)) == 'true': s = [q, nm]
        else: act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % q)
print('   sign', s)
if len(s) == 2:
    q2 = theirs(1, s[0]); R0 = "(function() local G=api.world.GetWorldAPIs().scenery_signage return tostring(G:GetTextOnSign(%s))..' / '..tostring(G:GetFontOnSign(%s)) end)()"
    def both(_): return val(1, R0 % (s[0], s[0])), val(2, R0 % (q2, q2))
    READ = R0; t0 = both(0)
    ok = edit(1, [s[0]], "W.scenery_signage:SetTextOnSign(o,'Lions | bienvenue')"); x, y = both(READ); check('texte d\'un panneau change par l\'hote', ok and x == y and 'Lions | bienvenue' in x, (t0, x, y))
    ok = edit(2, [q2], "W.scenery_signage:SetTextOnSign(o,'Tigres')"); x, y = both(READ); check('texte change par l\'invite', ok and x == y and 'Tigres' in x, (x, y))
    act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % s[0]); from tlib import both; same_parts('panneau retire')
s = one('IsLightPart').split(); print('   light', s)
if len(s) == 2:
    q = theirs(1, s[0]); L0 = "tostring(api.world.GetWorldAPIs().scenery_lights:GetLightState(%s))"; ids = {1: s[0], 2: q}; print('   the same light is', ids)
    for pc, v in ((1, 2), (2, 1)):
        ok = edit(pc, [ids[pc]], "W.scenery_lights:SetLightState(o,%d)" % v); x, y = val(1, L0 % s[0]), val(2, L0 % q); check('lumiere reglee par le PC %d' % pc, ok and x == y == str(v), (x, y))
    other = val(2, "(function() local W=api.world.GetWorldAPIs() for id=1,3000 do if W.placement:GetPartResourceName(id) and not W.scenery:IsLightPart(id) and W.scenery_puppets:PlacementIDToEntityID(id) then return id end end end)()")
    m = lua(1, "local p=MPZ.PartSet.Text({tSets={{sKey='x',v={'scenery_lights','SetLightState',1,{2}}}}},tostring) return p", 3)[0]
    lua(2, "local W=api.world.GetWorldAPIs() local p=W.transform:CalculateWorldPosition(W.scenery_puppets:PlacementIDToEntityID(%s)) MPZ.Coop.Local('MOVE|%s|'..p:GetX()..'|'..p:GetY()..'|'..p:GetZ()..'|0|0|1|0|1|0|1||t1:i1;t4:i1;s14:scenery_lightsi2;s13:SetLightStatei3;i1;i4;t1:i1;i2;') return 1" % (other, other), 3); time.sleep(4)
    check('ordre de lumiere sur une autre piece : ignore, le jeu tient', alive(2)); lua(2, 'api.undo.Undo() return 1', 3); time.sleep(3)
check('aucune nouvelle synchronisation, les deux jeux tiennent', alive(1) and alive(2) and val(2, 'MPZ.Link.nSyncs') == N0, (N0, val(2, 'MPZ.Link.nSyncs')))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
