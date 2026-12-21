"""The planet hub (animal market, research...) during a game, on two PCs: the host goes there and comes back, then the guest.
The game must go on, both zoos the same afterwards. python hub_test.py   (a game running: host PC 1, guest PC 2)"""
import time, sys
from tlib import *
HUB = "local h=api.world.GetScript(api.world.GetActive()):GetHUD() h:OnOpenAnimalMarket() return 'hub'"
BACK = "local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD hud.bActivateForegroundWorld=true return 'back'"
W = "tostring(api.world.GetActive())..' '..MPZ.Lobby.sPhase..' '..MPZ.Link.State()"
def wait(pc, expr, want, sec):
    t = time.time(); r = ''
    while time.time() - t < sec:
        r = val(pc, expr)
        if want in r: return time.time() - t, r
        time.sleep(3)
    return None, r
for pc in (1, 2):
    s = val(pc, 'MPZ.Link.State()')
    if 'session=true' not in s: sys.exit('PC%d: no running session (%s)' % (pc, s))
for who, other in ((1, 2), (2, 1)):
    name = 'hote' if who == 1 else 'invite'
    n0 = int(val(2, 'MPZ.Link.nSyncs'))
    lua(who, HUB, 3)
    dt, r = wait(who, W, 'startscreenglobe', 60); check('%s : dans le hub' % name, dt is not None, r)
    time.sleep(8)
    check('%s dans le hub : la partie continue (salon toujours en jeu, lien ouvert)' % name, ' game link' in val(1, W) and ' game link' in val(2, W) and 'up=true' in val(1, W), val(1, W)[-90:] + ' / ' + val(2, W)[-90:])
    check(('hote dans le hub : l\'invite est prevenu' if who == 1 else 'invite dans le hub : il est prevenu que ses achats restent chez lui'), 'hub' in val(2, "MPZ.Lobby.tChat[#MPZ.Lobby.tChat].text"))
    lua(who, BACK, 3)
    dt, r = wait(who, W, 'sandbox game', 90); check('%s : de retour dans le zoo' % name, dt is not None, r)
    dt, r = wait(2, "MPZ.Link.nSyncs .. ' ' .. MPZ.Link.State()", '%d link' % (n0 + 1), 180); check('%s revenu : zoo de l\'hote renvoye a l\'invite' % name, dt is not None, ('%.0f s' % dt) if dt else r)
    dt, r = wait(1, "MPZ.Link.State()", 'session=true', 60); time.sleep(5)
    same_parts('%s revenu : pieces identiques' % name)
    act(other, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); time.sleep(4); same_parts('%s revenu : une pose est encore partagee' % name)
    act(other, "sOp='DELETE'"); time.sleep(4); same_parts('%s revenu : suppression partagee' % name)
# the host quits to the main menu from its pause menu (its zoo stays loaded behind the menu): the game ends for both
lua(1, "local h=api.world.GetScript(api.world.GetActive()):GetHUD() h.saveAgent:OnPauseMenu_ReturnToStartScreen(h, true, false) return 1", 3)
dt, r = wait(2, "tostring(MPZ.Lobby.sError)", 'ferm', 90); check('hote au menu (menu pause) : invite prevenu', dt is not None, r)
dt, r = wait(2, "tostring(api.world.GetActive()) .. ' ' .. MPZ.Lobby.sPhase", 'startscreenglobe none', 90); check('invite ramene au menu', dt is not None, r)
time.sleep(10); check('aucun plantage', 'up' in val(1, "'up'") and 'up' in val(2, "'up'"))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
