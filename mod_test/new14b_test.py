"""What 0.5.14 corrects and only had benches: an animal of an exhibit brought from the hub straight to its exhibit (the zoo was sent), an
information board that is missing in one game (idem), a piece of track put down while another player builds (the track editor stopped).
  python new14b_test.py [hub] [board] [track]   (a game running: host PC 1, guest PC 2, through the lobby; MPZ_ONLY_PC=2: the calls alone, on one PC)"""
import os, sys, threading, time
from tlib import *
T0 = time.time(); DO = sys.argv[1:] or ['board', 'track', 'hub']; SOLO = bool(ONE)
hub = open(os.path.join(HERE, 'hub2_test.py'), encoding='utf8').read()
def part(s, a, b): i = s.index(a); return s[i:s.index(b, i)]
exec(part(hub, 'HUB = "', 'ANIMALS = ')); exec(part(hub, 'BUY0 = "', 'SEND = ')); exec(part(hub, 'def wait(', 'for pc in (1, 2):')); exec(part(hub, 'BUYJS = "', '# the buyer'))
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
def until(pc, expr, test, sec, step=2):
    t = time.time(); r = val(pc, expr, 6)
    while time.time() - t < sec and not test(r): time.sleep(step); r = val(pc, expr, 6)
    return r
def loads(): return both('MPZ.Link.nSyncs')
def equal(sec):
    t = time.time(); a, b = both(PARTS)
    while time.time() - t < sec and a != b: time.sleep(3); a, b = both(PARTS)
    return time.time() - t if a == b else None

if 'board' in DO:
    B = 'FAC_Guest_HabitatEducationBoard_02'; s0 = loads()
    E = "local W=api.world.GetWorldAPIs() local P,U=W.placement,W.scenery_puppets "
    SEE = "(function() " + E + "for id=1,30000 do local s=P:GetPartResourceName(id) if s and s:lower()=='" + B.lower() + "' then local e=U:PlacementIDToEntityID(id) local d=W.education:GetEducationSourceData(e) or {} return id..' '..tostring(d.sSpecies)..' '..(d.bContentTypeUnset and 'unset' or tostring(d.nContentTypeIndex)) end end return 'none' end)()"
    act(1, "sOp='PLACE',sName='%s',x=26,y=2.25,z=-430" % B); until(2, SEE, lambda r: r != 'none', 20)
    id1 = val(1, SEE).split()[0]
    r = lua(1, E + "local e=U:PlacementIDToEntityID(%s) W.education:SetEducationSourceSpecies(e,'Boar_Wild') return 'told'" % id1, 4)[0]
    a = val(1, SEE); b = until(2, SEE, lambda r: r.split()[1:] == a.split()[1:], 20)
    check('un panneau d\'information de l\'hote est chez l\'invite, avec son espece', 'Boar_Wild' in a and b.split()[1:] == a.split()[1:], (r, a, b))
    i = val(2, SEE).split()[0]
    q = lua(2, E + "local e=U:PlacementIDToEntityID(%s) local D,s=W.education for _,x in pairs(D:GetSpeciesForEducationSourceUI(e)) do if x.sSpecies~='Boar_Wild' then s=x.sSpecies end end if not s then return 'no other species' end D:SetEducationSourceSpecies(e,s) local n for _,x in pairs(D:GetContentTypesForEducationSourceUI(e,false)) do if x.bUnlocked then n=x.nIndex end end if n then D:SetEducationSourceContentTypeIndex(e,n) end return s..' '..(n and tostring(n) or 'unset')" % i, 4)[0]
    b = val(2, SEE); a = until(1, SEE, lambda r: r.split()[1:] == b.split()[1:], 20); check('... l\'invite choisit une autre espece et un sujet : pareil chez l\'hote', b.split()[1:] == q.split() and a.split()[1:] == q.split(), (q, a, b))
    lua(1, E + "local e=U:PlacementIDToEntityID(%s) local D=W.education D:SetEducationSourceSpecies(e,'Boar_Wild') for _,x in pairs(D:GetContentTypesForEducationSourceUI(e,false)) do if x.bUnlocked then D:SetEducationSourceContentTypeIndex(e,x.nIndex) break end end return 'told'" % id1, 4)
    a = val(1, SEE); b = until(2, SEE, lambda r: r.split()[1:] == a.split()[1:], 20); check('... l\'hote remet la premiere, avec un sujet : pareil chez l\'invite', 'Boar_Wild' in a and 'unset' not in a and a.split()[1:] == b.split()[1:], (a, b))
    if not SOLO:
        for who, other in ((2, 1), (1, 2)):   # taken away in one game, the other is not told: it comes back alone, and teaches the same
            i = val(who, SEE).split()[0]; lua(who, "MPZ.bCoopMute=true return 1", 3); act(who, "sOp='DELETE'", 'MPZ.nLanPart=%s' % i); time.sleep(2); lua(who, "MPZ.bCoopMute=nil return 1", 3); gone = val(who, SEE)
            dt = equal(150); a, b = val(1, SEE), until(2, SEE, lambda r: r.split()[1:] == val(1, SEE).split()[1:], 20)
            name = 'l\'invite' if who == 2 else 'l\'hote'
            if who == 2: check('un panneau manque chez %s : remis seul, avec son espece' % name, gone == 'none' and dt is not None and 'Boar_Wild' in b and a.split()[1:] == b.split()[1:], (gone, dt, a, b))
            else: check('un panneau manque chez %s : les deux zoos redeviennent pareils' % name, gone == 'none' and dt is not None and a.split()[1:] == b.split()[1:], (gone, dt, a, b))   # (the host's zoo is the right one)
            check('... sans recharger', loads() == s0, (s0, loads()))

if 'track' in DO:
    for x, z in ((-420, -250), (-420, -400), (330, -250), (250, -420)):
        lua(1, "MPZ.tRide={sType='Steam_Train',x=%d,z=%d} return dofile('%st_ride.lua')" % (x, z, D), 4); r = until(1, 'tostring(MPZ.sRide)', lambda r: r != 'running', 90)
        if r.startswith('DONE'): break
    if check('un manege de l\'hote', r.startswith('DONE'), r):
        until(2, "(function() local n=0 for _ in pairs(api.world.GetWorldAPIs().rides:GetAllRides() or {}) do n=n+1 end return n end)()", lambda q: q != '0', 60); time.sleep(5); s0 = loads()
        ed = lambda x: lua(1, "MPZ.tEd={s='%s'} return dofile('%st_editor.lua')" % (x, D), 5)[0]
        ed('open'); st = ''
        for _ in range(10):
            st = ed('state')
            if st.startswith('open preview=true'): break
            time.sleep(1)
        n0 = int(st.split('pieces=')[1].split()[0]) if 'pieces=' in st else 0; print('   ', st[:90]); stop = []
        def other():   # the other player builds without a pause: the same places, each time new parts
            i = 0
            while not stop: lua(2, "MPZ.tGroup={sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=6,x=%d,y=2.25,z=%d} return dofile('%st_group.lua')" % (20 + i % 5 * 3, -450 + i // 5 * 3, D), 2); i += 1; time.sleep(0.1)
        th = threading.Thread(target=other if 'calm' not in DO else (lambda: None)); th.start(); got = []
        # the piece in hand is put down at once, as a click does, whatever goes on
        CLICK = """local W=api.world.GetWorldAPIs() local m for _,B in ipairs({require("Editors.Shared.BaseUIMode"),require("Editors.Shared.BaseEditMode")}) do local ok,x=pcall(function() local x=W.ModeHelperComponent:GetCurrentMode(B.GetModeHelperEntity()) return type(x)=="table" and rawget(x,"tActiveData") and x end) if ok and x then m=x break end end
local d=m and rawget(m,"tActiveData") if not d then return "no editor" end MPZ.sClick="running" local n=0
rawset(d,"HandleRadialMenuEvents",function(self,...) n=n+1
 if rawget(self,"newSelection") and rawget(self,"changelist") then rawset(self,"HandleRadialMenuEvents",nil) local w={} pcall(function() if api.undo.CanCommitPreview(self.previewToken)==false then for k in pairs(api.undo.GetCommitFailReasons(self.previewToken) or {}) do w[#w+1]=tostring(k) end end end)
  local ok,r=pcall(function() return self:CommitPreview() end) MPZ.sClick=(ok and "SAID " or "STOPPED ")..tostring(r)..(r and "" or " "..table.concat(w,","))
 elseif n>600 then rawset(self,"HandleRadialMenuEvents",nil) MPZ.sClick="NOTHING IN HAND" end
 return self:HandleRadialMenuEvents(...) end) return "asked" """
        try:
            for _ in range(8): lua(1, CLICK, 3); got.append(until(1, 'tostring(MPZ.sClick)', lambda r: r != 'running', 20, 0.3)); time.sleep(0.7)
        finally: stop.append(1); th.join()
        time.sleep(3); st = ed('state'); n1 = int(st.split('pieces=')[1].split()[0]) if 'pieces=' in st else 0
        check('huit pieces posees pendant que l\'autre joueur construit : l\'editeur repond toujours', st.startswith('open') and not [g for g in got if not g.startswith('SAID')], (got, st[:80]))
        check('... des pieces sont bien posees', n1 > n0 and [g for g in got if g == 'SAID true'], (n0, n1, got)); ed('close'); time.sleep(4)
        PR = "(function() local r={} for _,e in pairs(api.world.GetWorldAPIs().rides:GetAllRides() or {}) do r[#r+1]=MPZ.TrackMsg.Print(api.track.GetTrackHolder(e)) end table.sort(r) return table.concat(r,' ') end)()"
        p = val(1, PR); q = until(2, PR, lambda x: x == p, 60); check('... la meme voie et les memes objets chez les deux', p == q and equal(60) is not None, (p, q, both(PARTS))); check('... sans recharger', loads() == s0, (s0, loads()))

if 'hub' in DO:
    X = "if not (MPZ.bSession and MPZ.Link.sState=='idle') then return 'loading' end local W=api.world.GetWorldAPIs() local X=W.exhibits "
    EX = "(function() " + X + "local r={} for g,a in pairs(MPZ.Exhibit.List()) do r[#r+1]=g..':'..a.sp end table.sort(r) return #r..' '..table.concat(r,' ') end)()"
    ONLY = "local P=api.planetHub P.MarketUISetFilterValue(P.MarketFilterType_ExhibitOnly,1) P.MarketUIApplyFilters() return tostring(pcall(P.MarketUIRequestData))"
    # the game's own placement tool, in its own loop: the exhibit is chosen as a click on it does
    PUT = """local W=api.world.GetWorldAPIs() local m=W.ModeHelperComponent:GetCurrentMode(require('Editors.Shared.BaseEditMode').GetModeHelperEntity())
if type(m)~='table' or type(m.tSelectedAnimals)~='table' then return 'no placement mode' end
local x for _,e in pairs(W.facilities:GetAllExhibitEntityIDs() or {}) do x=e end if not x then return 'no exhibit' end
local hit=m.GetCurrentlyHitDestination MPZ.sPut='running'
rawset(m,'GetCurrentlyHitDestination',function(self,...) rawset(self,'GetCurrentlyHitDestination',nil) local ok,r=pcall(self.DestinationSelected,self,x,nil) MPZ.sPut=tostring(ok)..' '..tostring(r) pcall(self.ShowConfirmed,self,r) return hit(self,...) end)
return 'asked '..tostring(#m.tSelectedAnimals)"""
    for who, name in ((2, 'l\'invite'), (1, 'l\'hote')):
        s0 = loads(); a0 = val(who, EX)
        lua(who, HUB, 3); wait(who, W, 'startscreenglobe', 60); time.sleep(6); r = lua(who, ONLY, 4)[0]; time.sleep(4); lua(who, BUY, 5); time.sleep(6); lua(who, BUYJS, 3)
        dt, q = wait(who, W, 'sandbox game', 120); check('%s achete un animal de vivarium et revient' % name, dt is not None, (r, q)); time.sleep(8)
        r = lua(who, PUT, 4)[0]; put = until(who, 'tostring(MPZ.sPut)', lambda q: q != 'running', 40) if r.startswith('asked') else r
        a = until(who, EX, lambda q: q != a0 and q[0].isdigit(), 40); b = until(3 - who, EX, lambda q: q == val(who, EX), 120, 4); a = val(who, EX)
        check('%s le met tout droit dans son vivarium : il y est chez les deux' % name, a != a0 and a == b, (r, put, a0, a, b))
        check('... l\'echange se termine', SOLO or rest(200), both(W)); time.sleep(10); check('... aucun zoo recharge', loads() == s0, (s0, loads()))
check('aucune erreur, les deux jeux tiennent', both('MPZ.Coop.tStats.nError') == ('0', '0') and alive(1) and alive(2), both('MPZ.Coop.tStats.nError'))
sys.exit(0 if summary(T0) else 1)
