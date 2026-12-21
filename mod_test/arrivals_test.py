"""Many animals brought from the hub at once, on two PCs: the host buys the whole market page, comes back with the animals waiting for
their habitat, and its zoo is sent to the guest at that very moment (a guest joining then gets the same zoo).
  python arrivals_test.py [rounds]   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys, os
from tlib import *
src = open(os.path.join(HERE, 'hub2_test.py'), encoding='utf8').read()
exec(src[src.index('HUB = '):src.index('def syncs')])
def syncs(pc):
    r = val(pc, 'MPZ.Link.nSyncs'); return int(r) if r.isdigit() else -1
WAITING = """(function() local W=api.world.GetWorldAPIs() local m=W.ModeHelperComponent:GetCurrentMode(require('Editors.Shared.BaseEditMode').GetModeHelperEntity())
if type(m)~='table' or type(m.tSelectedAnimals)~='table' then return 'none' end local n=0 for _ in pairs(m.tSelectedAnimals) do n=n+1 end return tostring(n) end)()"""
SENDALL = "local P=api.planetHub local n=0 for i=0,10 do if pcall(P.MarketUISetAnimalToBeSentToZoo, 'animal_'..i) then n=n+1 end end local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD hud.bActivateForegroundWorld=true return n"
def survives(pc, sec):
    t = time.time()
    while time.time() - t < sec:
        if val(pc, "'up'", 3) != 'up' and val(pc, "'up'", 5) != 'up': return False
        time.sleep(3)
    return True
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
lua(1, "local m=api.world.GetWorldAPIs().money m:SetUnlimitedCash(false) m:SetCash(50000000) m:SetConservationCredits(1000000) return 1", 3); time.sleep(3)
for r in range(int(sys.argv[1]) if len(sys.argv) > 1 else 1):
    lua(1, HUB, 3); wait(1, W, 'startscreenglobe', 60); time.sleep(8)
    lua(1, BUY0, 3); time.sleep(3); lua(1, BUY, 5); time.sleep(6)
    print('   sent', lua(1, SENDALL, 5)[0], flush=True); wait(1, W, 'sandbox game', 120); time.sleep(6)
    s0 = syncs(2); w = val(1, WAITING)
    print('   round %d: waiting for a habitat: %s, animals host %s guest %s' % (r + 1, w, val(1, ANIMALS), val(2, ANIMALS)), flush=True)
    lua(1, 'MPZ.Link.tArrivalWait=nil return MPZ.Link.Resync()', 3)
    t = time.time()
    while time.time() - t < 150 and syncs(2) <= s0: time.sleep(3)
    check('tour %d : le PC 2 a charge le zoo' % (r + 1), syncs(2) > s0, (s0, syncs(2)))
    check('tour %d : le PC 2 tient 60 s apres le chargement' % (r + 1), survives(2, 60))
    check('tour %d : l\'hote tient aussi' % (r + 1), alive(1))
    print('   animals host %s guest %s, in habitats %s / %s' % (val(1, ANIMALS), val(2, ANIMALS), val(1, INHAB), val(2, INHAB)), flush=True)
    if not alive(2): break
print('%d / %d reussis' % (sum(1 for x in RES if x[1]), len(RES)))
