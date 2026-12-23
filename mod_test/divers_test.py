"""Settings made in the game's screens, on two PCs: names of buildings, marketing, sandbox options, uniforms, opening hours, a slider, the
conservation rating. Each is made with the call the screen makes, by one player, and read in the other game.
  python divers_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, re
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
N0 = val(2, 'MPZ.Link.nSyncs')
W = "local W=api.world.GetWorldAPIs() "
def do(pc, code): r = lua(pc, W + code + ' return "done"', 5)[0]; time.sleep(3); return r if r == 'done' else print('   PC%d %s' % (pc, r), flush=True)
def fn(body): return "(function() %s %s end)()" % (W, body)
print('   modules', both("tostring(MPZ.GameSync ~= nil)..' '..tostring(MPZ.SetSync ~= nil)"))
# names
E = "local t={} for _,l in ipairs({'GetAllShopEntityIDs','GetAllHabitatsEntityIDs','GetAllToiletEntityIDs'}) do for _,e in pairs(W.facilities[l](W.facilities) or {}) do local k=MPZ.SetSync.Key(e) if k then t[#t+1]={k,e} end end end table.sort(t,function(a,b) return a[1]<b[1] end) "
NAME = fn(E + "local r={} for i=1,math.min(#t,3) do r[i]=tostring(api.ui2.GetEntityName(t[i][2])) end return #t..' '..table.concat(r,' / ')"); n0 = val(1, NAME); print('   names', n0)
do(1, E + "api.ui2.SetEntityName(t[1][2],'Chez Léo')"); x, y = both(NAME); check('batiment renomme par l\'hote', x == y and x != n0 and 'Chez' in x, (x, y))
do(2, E + "api.ui2.SetEntityName(t[2][2],'Enclos du Nord')"); x, y = both(NAME); check('renomme par l\'invite', x == y and 'Enclos du Nord' in x, (x, y))
# marketing
MK = "MPZ.GameSync.Market()"; m0 = both(MK)
M = "local mk=api.world.GetScript(api.world.GetActive()).tEnvironment:RequireInterface('Interfaces.IMarketingManager') local id for k in pairs(mk:GetCurrentCampaigns()) do id=k end "
A = "local a={} for _,h in ipairs(W.habitat:GetHabitats()) do for _,e in ipairs(W.habitat:GetAnimalsInHabitat(h) or {}) do a[#a+1]={tostring(W.animals:EntityIDToAnimalGUID(e)),e} end end table.sort(a,function(x,y) return x[1]<y[1] end) "
SLOTS = fn(M + "mk.tMaxConcurrentCampaigns={nTier1Slots=2,nTier2Slots=2,nTier3Slots=2} local s='' for k in pairs(mk.tMarketingData) do s=s..' '..k end return s")   # places for the test, whatever the zoo's accreditation
print('   campaigns', both(SLOTS))
do(2, M + A + "mk:StartMarketingCampaign('Tier1AnimalMarketing',a[1][2],1,1)"); x, y = both(MK); check('campagne lancee par l\'invite', x == y and x.startswith('1 '), (m0, x, y))
do(1, M + "mk:ChangeTierForMarketingCampaign(id,2) mk:SetAutoRenewState(id,false)"); x, y = both(MK); check('campagne changee par l\'hote', x == y and ':2:false' in x, (x, y))
do(2, M + "mk:CancelMarketingCampaign(id)"); x, y = both(MK); check('campagne arretee par l\'invite', x == y == m0[0], (x, y))
# sandbox options: the values the screen reads, one changed, applied as the screen does
SM = "local sm=api.world.GetScript(api.world.GetActive()).tEnvironment:RequireInterface('Interfaces.IScenarioManager') local D=require('Helpers.ParkSettingsData') local v={} D.ForEachSetting(function(n) local s=D.GetSettingDataFromID(n) if D.IsSandboxSetting(s) then v[s.sVariableName]=sm:GetScenarioSetting(n) end end) v.nMoneyAmount=W.money:GetCash()/100000 v.nCCAmount=W.money:GetConservationCredits() "
OPT = fn(SM + "local r={} for k,x in pairs(v) do if type(x)=='boolean' then r[#r+1]=k..'='..tostring(x) end end table.sort(r) return #r..' '..table.concat(r,' ')")
x, y = both(OPT); o0 = x; print('   options', x[:300]); check('options : les memes au depart', x == y, '' if x == y else (x, y))
keys = [k.split('=') for k in x.split()[1:]]; pick = next((k for k, v in keys if re.search('Litter|Umbrella|Balloon|Weather|Breakdown|Vandal|Protest', k)), keys[0][0] if keys else None)
if pick:
    cur = dict(keys)[pick] == 'true'; print('   option changed:', pick)
    for pc, v in ((1, not cur), (2, cur)):
        do(pc, SM + "v.%s=%s require('Windows.SandboxOptionsMenu').ApplyOptionValues(sm,W.money,v,sm:GetActiveSandboxPreset())" % (pick, 'true' if v else 'false')); time.sleep(2)
        x, y = both(OPT); check('option changee par le PC %d' % pc, x == y and '%s=%s' % (pick, 'true' if v else 'false') in x, '' if x == y else (x[:200], y[:200]))
# opening hours, a slider, uniforms
HOURS = fn("local p=W.park local a,b=p:GetOpeningClosingProps() return string.format('%.3f %.3f %s',tonumber(a) or -1,tonumber(b) or -1,tostring(p:GetParkEntranceAdultTicketPrice()))"); h0 = val(1, HOURS); print('   hours', both(HOURS))
do(2, "W.park:SetOpeningProp(0.375)"); x, y = both(HOURS); check('horaires changes par l\'invite', x == y and x.startswith('0.375'), (h0, x, y))
sent = int(val(1, 'MPZ.SetSync.nSent')); lua(1, W + "MPZ.tTasks[#MPZ.tTasks+1]=api.task.Spawn(function() for i=1,150 do W.park:SetParkEntranceAdultTicketPrice(400+i) if api.task.YieldFrame() then return end end end) return 1", 3); time.sleep(8)
x, y = both(HOURS); s = int(val(1, 'MPZ.SetSync.nSent')) - sent; check('curseur glisse pendant 150 images : peu de messages, meme valeur', x == y and x.endswith(' 550') and s < 40, (s, x, y))
do(1, "W.park:SetParkEntranceAdultTicketPrice(500)"); x, y = both(HOURS); check('... et la fonction marche encore ensuite', x == y and x.endswith(' 500'), (x, y))
UNI = fn("local r={} for n=0,5 do for k,u in pairs(W.staff:GetFlexiColourForStaffType(n) or {}) do local c=u if type(u)=='table' then c=u.vColour or (type(u[1])=='table' and u[1].vColour) or u[1] end if type(c)=='vector3' then r[#r+1]=n..':'..tostring(k)..string.format('=%.1f,%.1f,%.1f',c:GetX(),c:GetY(),c:GetZ()) end end end table.sort(r) return #r..' '..table.concat(r,' ')")
u = val(1, UNI); print('   uniforms', u[:200]); tg = u.split()[1].split('=')[0].split(':') if len(u.split()) > 1 else None
if tg:
    k = tg[1] if tg[1].isdigit() else "'%s'" % tg[1]
    do(2, "W.staff:SetFlexiColourForStaffType(%s,%s,require('Vector3'):new(0.9,0.2,0.1))" % (tg[0], k)); x, y = both(UNI); check('uniforme recolore par l\'invite', x == y and x != u and '=0.9,0.2,0.1' in x, (x[:120], y[:120]))
else: check('uniformes lisibles', False, u)
PN = fn("return tostring(W.park:GetParkName())"); pn0 = val(1, PN)
do(2, "W.park:SetParkName('Zoo des Deux Rives')"); x, y = both(PN); check('zoo renomme par l\'invite', x == y == 'Zoo des Deux Rives', (x, y))
do(1, "W.park:SetParkName(%r)" % pn0); x, y = both(PN); check('nom d\'origine remis par l\'hote', x == y == pn0, (x, y))
CONS = fn("return string.format('%.2f',W.park:GetConservationRating())"); time.sleep(6); x, y = both(CONS); check('note de conservation : celle de l\'hote', abs(float(x) - float(y)) < 0.02, (x, y))
check('aucune erreur, aucune nouvelle synchronisation', val(2, 'MPZ.Link.nSyncs') == N0 and val(1, 'MPZ.Coop.tStats.nError') == val(2, 'MPZ.Coop.tStats.nError') == '0', (N0, val(2, 'MPZ.Link.nSyncs'), both('MPZ.Coop.tStats.nError')))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
