"""The planet hub during a game on two PCs: a visit without purchase reloads nobody; animals brought back by the host or by a
guest end up in both zoos. python hub2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
HUB = "local h=api.world.GetScript(api.world.GetActive()):GetHUD() h:OnOpenAnimalMarket() return 'hub'"
BACK = "local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD hud.bActivateForegroundWorld=true return 'back'"
W = "tostring(api.world.GetActive())..' '..MPZ.Lobby.sPhase..' '..MPZ.Link.State()"
ANIMALS = "(function() local W=api.world.GetWorldAPIs() local n=0 for _ in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do n=n+1 end return tostring(n) end)()"
INHAB = "(function() local W=api.world.GetWorldAPIs() local n=0 for _, h in ipairs(W.habitat:GetHabitats()) do n=n+#(W.habitat:GetAnimalsInHabitat(h) or {}) end return tostring(n) end)()"
# the buyer puts its new animal (one in no habitat) in the first habitat that takes it, as the game's placement does
PLACE_NEW = """local W=api.world.GetWorldAPIs() local A,H=W.animals,W.habitat local inHab={}
for _,h in ipairs(H:GetHabitats()) do for _,e in ipairs(H:GetAnimalsInHabitat(h) or {}) do inHab[e]=true end end
for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if not inHab[e] then
  for _,h in ipairs(H:GetHabitats()) do local ok,t=A:CanTransportToEntity(false,h) if ok then pcall(A.ClaimBoxing,A,e) return 'transport '..tostring(A:AttemptRequestToTransportAnimalToTarget(e,h,t)) end end
  return 'no habitat takes it' end end
return 'no new animal'"""
CASH = "(function() local m=api.world.GetWorldAPIs().money return string.format('%.0f/%.0f', m:GetCash(), m:GetConservationCredits()) end)()"
# buys the first animal of the market that money can pay, and sends it to the zoo (the hub's own functions)
BUY0 = "pcall(api.planetHub.MarketUIRequestData) return 'requested'"
BUY = """local P=api.planetHub local n=0 for i=0,10 do if pcall(P.MarketUIBuyAnimal, 'animal_'..i) then n=n+1 end end return 'buy asked '..n"""
SEND = """local P=api.planetHub for i=0,10 do pcall(P.MarketUISetAnimalToBeSentToZoo, 'animal_'..i) end
local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD hud.bActivateForegroundWorld=true
return 'sent, arrivals='..tostring(MPZ.bArrivals)"""
def wait(pc, expr, want, sec):
    t = time.time(); r = ''
    while time.time() - t < sec:
        r = val(pc, expr)
        if want in r: return time.time() - t, r
        time.sleep(3)
    return None, r
REST = "tostring(MPZ.Link.tArrivalWait == nil and not (MPZ.Twin and MPZ.Twin.tGive) and not MPZ.Link.bHandoffPending and MPZ.Link.sHandoff == nil and not MPZ.Link.tShareAt)"
def rest(sec):   # both players in the zoo, nothing being exchanged or loaded, three times in a row; then only may a test build (one that built while the host loaded stopped its game, 28/12/2026)
    t, n = time.time(), 0
    while time.time() - t < sec:
        ok = all('sandbox game' in s and 'state=idle session=true' in s for s in both(W)) and both(REST) == ('true', 'true')
        n = n + 1 if ok else 0
        if n >= 3: return True
        time.sleep(3)
    return False
def syncs(pc): return int(val(pc, 'MPZ.Link.nSyncs'))
# How many animals stand in a habitat changes by itself (they go in and out of it), and not at the same moment in the two games: a bought animal
# is followed by its name, and the two games are compared by the names of all their animals.
# Read only while a session runs, in the same frame: the name of an animal asked while the game loads another zoo stops the game (29/12/2026).
PLAYS = "if not (MPZ.bSession and MPZ.Link.sState=='idle' and api.world.GetActive()) then return 'loading' end"
LIST = "(function() " + PLAYS + " local r={} for _,e in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities() or {}) do r[#r+1]=MPZ.GuidShared(MPZ.GuidOf(e)) end table.sort(r) return 'n '..table.concat(r,' ') end)()"
def names(pc): r = val(pc, LIST); return set(r.split()[1:]) if r.startswith('n ') else set()
def arrived(pc, old, sec):   # (the host gives an animal of a guest a name of its own, so what is new there is looked for, not the buyer's name)
    t = time.time(); r = ''
    while time.time() - t < sec:
        new = names(pc) - old
        if new: r = val(pc, homed(new))
        if r == 'HOME': return time.time() - t, sorted(new)
        time.sleep(3)
    return None, r or 'aucun nouvel animal'
def homed(t): return "(function() " + PLAYS + " local W=api.world.GetWorldAPIs() for _,h in ipairs(W.habitat:GetHabitats()) do for _,e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do if ('%s'):find(MPZ.GuidShared(MPZ.GuidOf(e)),1,true) then return 'HOME' end end end return 'no' end)()" % ' '.join(sorted(t))
def alike(sec):   # (a birth or a death takes a few seconds to reach the other game)
    t = time.time(); a, b = names(1), names(2)
    while time.time() - t < sec and (a != b or not a): time.sleep(4); a, b = names(1), names(2)
    return a and a == b, 'PC1 %d, PC2 %d, only PC1 %s, only PC2 %s' % (len(a), len(b), sorted(a - b), sorted(b - a))
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
lua(1, "local m=api.world.GetWorldAPIs().money m:SetUnlimitedCash(false) m:SetCash(5000000) m:SetConservationCredits(100000) return 1", 3); time.sleep(4)
# a place where nothing of an earlier test stands
AT = None
for x, z in ((20, -380), (20, -372), (60, -380), (60, -460), (100, -460), (140, -330)):
    p0 = val(1, PARTS); act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=%d,y=2.25,z=%d" % (x, z)); p1 = val(1, PARTS)
    if p1 != p0: act(1, "sOp='DELETE'"); time.sleep(3); AT = 'x=%d,y=2.25,z=%d' % (x, z); break
check('une place libre pour les essais', AT is not None, AT)
# 1. visits without purchase: nobody reloads, the actions of meanwhile arrive
for who, other in ((1, 2), (2, 1)):
    name = 'hote' if who == 1 else 'invite'
    s0 = syncs(2); base = val(1, PARTS)
    lua(who, HUB, 3); dt, r = wait(who, W, 'startscreenglobe', 60); check('%s au hub' % name, dt is not None, r)
    act(other, "sOp='PLACE',sName='FAC_Guest_Toilet'," + AT); time.sleep(5)
    lua(who, BACK, 3); dt, r = wait(who, W, 'sandbox game', 90); check('%s : de retour' % name, dt is not None, r)
    time.sleep(12)
    check('%s revenu sans achat : personne n\'a recharge' % name, syncs(2) == s0, (s0, syncs(2)))
    same_parts('%s revenu : la pose faite pendant son absence est chez lui' % name)
    check('%s revenu : la piece existe bien' % name, val(1, PARTS) != base, val(1, PARTS))
    act(other, "sOp='DELETE'"); time.sleep(5); same_parts('%s revenu : suppression partagee' % name)
BUYJS = "MPZ.N.js_push([==[ (function(){ var it = document.querySelectorAll('.MarketAnimalListItem_root'); for (var i = 0; i < it.length; i++) if (/Adopt/.test(it[i].textContent || '')) { engine.trigger('AnimalMarket_SendToZoo', 'animal_' + i); window.__mpzOut.push('log\u001fSENT animal_' + i); return; } window.__mpzOut.push('log\u001fSENT none'); })() ]==]) return 1"
# the buyer's placement mode: the new animal goes to the first habitat that takes it
PLACE_ARR = """local W=api.world.GetWorldAPIs() local m=W.ModeHelperComponent:GetCurrentMode(require('Editors.Shared.BaseEditMode').GetModeHelperEntity())
if type(m)~='table' or type(m.tSelectedAnimals)~='table' then return 'no placement mode' end
local t={} for i,h in ipairs(W.habitat:GetHabitats()) do t[i]={h=h,n=#(W.habitat:GetAnimalsInHabitat(h) or {})*100+i} end
table.sort(t,function(a,b) return a.n<b.n end)   -- (the emptiest first: a lion put with the sharks stays in its crate for minutes)
for _,x in ipairs(t) do local h=x.h local ok,r=pcall(m.DestinationSelected,m,h,nil) if ok and r then return 'placed in '..tostring(h) end end
return 'no habitat took it'"""
def buy_and_place(pc, who, bLoad=False):
    s0 = (syncs(1), syncs(2)); old = names(1) | names(2)
    lua(pc, HUB, 3); wait(pc, W, 'startscreenglobe', 60); time.sleep(6)
    lua(pc, BUY0, 3); time.sleep(3); lua(pc, BUY, 5); time.sleep(6); lua(pc, BUYJS, 3)
    dt, r = wait(pc, W, 'sandbox game', 120); check('achat %s : de retour dans le zoo avec l\'animal' % who, dt is not None, r)
    time.sleep(10); r = lua(pc, PLACE_ARR, 4)[0]; t = time.time(); new = set()
    while not new and time.time() - t < 60: time.sleep(2); new = names(pc) - old   # (it is an animal of the zoo once it is placed)
    print('   placement %s:' % who, r, 'nouveaux :', sorted(new))
    dt, r = wait(pc, homed(new), 'HOME', 240) if new else (None, 'aucun nouvel animal'); check('achat %s : l\'animal est dans un enclos chez l\'acheteur' % who, dt is not None, r)
    other = 2 if pc == 1 else 1
    dt, r = arrived(other, old, 300); check('achat %s : l\'animal arrive dans l\'enclos chez l\'autre joueur' % who, dt is not None, r)
    check('achat %s : l\'echange se termine' % who, rest(300), both(W))
    s1 = (syncs(1), syncs(2))
    if bLoad: check('achat %s : le zoo est passe d\'un joueur a l\'autre' % who, s1 != s0, (s0, s1))
    else: check('achat %s : aucun zoo recharge' % who, s1 == s0, (s0, s1))
    ok, r = alike(60); check('achat %s : les memes animaux des deux cotes' % who, ok, r)
    c1_, c2_ = val(1, CASH), val(2, CASH); check('achat %s : meme argent (a quelques depenses pres)' % who, abs(int(c1_.split('/')[0]) - int(c2_.split('/')[0])) < 20000, (c1_, c2_))
# 2. the host brings an animal back, 3. the guest does
buy_and_place(1, 'de l\'hote')
buy_and_place(2, 'de l\'invite')
# 4. an animal that cannot go by itself: the guest's zoo becomes the shared one, as before
lua(2, 'MPZ.bNoTwin = true return 1', 3)
buy_and_place(2, 'de l\'invite, animal par animal impossible', True)
lua(2, 'MPZ.bNoTwin = nil return 1', 3)
check('tout est calme', rest(120), both(W))
same_parts('apres tout cela : pieces identiques')
act(1, "sOp='PLACE',sName='FAC_Guest_Toilet'," + AT); time.sleep(5); same_parts('ensuite : une pose de l\'hote est partagee')
act(1, "sOp='DELETE'"); time.sleep(5); same_parts('ensuite : suppression')
lua(1, "local m=api.world.GetWorldAPIs().money m:SetCash(4496034) m:SetUnlimitedCash(true) return 1", 3)
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
