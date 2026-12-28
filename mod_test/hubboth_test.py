"""Two players bring animals from the hub at the same time, on two PCs: the second one's stay in the hub and it is told so; once the first
one's are shared, it sends them again; both players' animals are in both zoos.
  python hubboth_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, os
from tlib import *
src = open(os.path.join(HERE, 'arrivals_test.py'), encoding='utf8').read()
exec(src[src.index('src = open'):src.index('for pc in (1, 2):')])
h2 = open(os.path.join(HERE, 'hub2_test.py'), encoding='utf8').read()
exec(h2[h2.index('PLACE_ARR = '):h2.index('def buy_and_place')])
SENDONE = "local P=api.planetHub pcall(P.MarketUISetAnimalToBeSentToZoo, 'animal_%d') return tostring(MPZ.bArrivals)"
GO = "local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD hud.bActivateForegroundWorld=true return 1"
CHAT = "(function() for i=#MPZ.Lobby.tChat,math.max(1,#MPZ.Lobby.tChat-6),-1 do local s=MPZ.Lobby.tChat[i].text if s:find('hub') then return s end end return 'none' end)()"
# every animal of the zoo, wherever it is: one that got out or waits in a box is in no habitat for a while
ALL = "(function() local n=0 for _ in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities()) do n=n+1 end return tostring(n) end)()"
CRATE = "(function() local W=api.world.GetWorldAPIs() local n=0 for _,e in pairs(W.animalsDataHelpers:GetAllAnimalEntities()) do if W.animals:IsAnimalBoxed(e) then n=n+1 end end return tostring(n) end)()"
def arrived(n, sec):   # as soon as both zoos have them and nothing is being exchanged (nobody loads the zoo any more: waiting for a load took the whole time given)
    t = time.time()
    while time.time() - t < sec and not (both(ALL) == (str(n), str(n)) and rest(30)): time.sleep(4)
    return both(ALL)
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
lua(1, "local m=api.world.GetWorldAPIs().money m:SetUnlimitedCash(false) m:SetCash(50000000) m:SetConservationCredits(1000000) return 1", 3); time.sleep(4)
n0 = int(val(1, ALL)); s0 = syncs(2)
for pc in (1, 2): lua(pc, HUB, 3)
for pc in (1, 2): dt, r = wait(pc, W, 'startscreenglobe', 60); check('PC %d au hub' % pc, dt is not None, r)
time.sleep(8)
for pc in (1, 2): lua(pc, BUY0, 3)
time.sleep(3)
for pc in (1, 2): lua(pc, BUY, 5)
time.sleep(6)
a = lua(1, SENDONE % 2, 4)[0]; time.sleep(3); b = lua(2, SENDONE % 3, 4)[0]
check('l\'hote envoie un animal ; celui de l\'invite reste au hub', a == 'true' and b != 'true', (a, b)); check('l\'invite est prevenu', val(2, CHAT) != 'none', val(2, CHAT))
for pc in (1, 2): lua(pc, GO, 3)
for pc in (1, 2): dt, r = wait(pc, W, 'sandbox game', 120); check('PC %d de retour' % pc, dt is not None, r)
time.sleep(10); print('   placement :', lua(1, PLACE_ARR, 4)[0], flush=True)
x, y = arrived(n0 + 1, 300); crate = val(1, CRATE)
# in a used zoo the host's keepers can leave it in its crate for longer: the guest waits for it, and must not load the zoo
check('l\'animal de l\'hote est chez les deux, ou encore dans sa caisse chez l\'hote', x == y == str(n0 + 1) or (x == str(n0 + 1) and crate != '0'), (n0, x, y, 'en caisse : ' + crate))
check('la voie est libre pour l\'invite', val(2, 'tostring(MPZ.Link.ArrivalsTaken())') == 'nil', val(2, 'tostring(MPZ.Link.ArrivalsTaken())'))
s1 = syncs(1); lua(2, HUB, 3); wait(2, W, 'startscreenglobe', 60); time.sleep(8); lua(2, BUY0, 3); time.sleep(3); lua(2, BUY, 5); time.sleep(6)
b = lua(2, SENDONE % 3, 4)[0]; check('l\'invite envoie le sien maintenant', b == 'true', b); time.sleep(2)
check('l\'hote est retenu a son tour', val(1, 'tostring(MPZ.Link.ArrivalsTaken())') != 'nil', val(1, 'tostring(MPZ.Link.ArrivalsTaken())'))
lua(2, GO, 3); wait(2, W, 'sandbox game', 120); time.sleep(10); print('   placement :', lua(2, PLACE_ARR, 4)[0], flush=True)
x, y = arrived(n0 + 2, 420); check('les animaux des deux joueurs sont dans les deux zoos', x == y == str(n0 + 2), (n0, x, y))
same_parts('pieces identiques'); check('les deux jeux tiennent', alive(1) and alive(2))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
