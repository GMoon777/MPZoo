"""Escape in a shared zoo, then "Exit to desktop" during the session, on two PCs: by the guest, then by the host. Each game must end by itself,
without a crash or a black screen, and the other player is told.
    python desktop_test.py   (a game running: host PC 1, guest PC 2, through the lobby; both games are closed afterwards)"""
import re, subprocess, sys, time
from tlib import *
import lanconf
PC2 = lanconf.USER + '@' + lanconf.PC2
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
def running(pc):
    """the game still runs there. None: that PC does not answer, which proves nothing"""
    l = sh((['ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', PC2] if pc == 2 else []) + (['tasklist /fo csv /nh'] if pc == 2 else ['tasklist', '/fo', 'csv', '/nh']), 30)
    return ('"planetzoo2.exe"' in l.lower(), '"crash_reporter.exe"' in l.lower()) if '"' in l else None
def ends(pc, sec=120):
    t = time.time(); r = None
    while time.time() - t < sec:
        r = running(pc)
        if r and not r[0]: break
        time.sleep(3)
    return bool(r and not r[0] and not r[1]), 'en %.0f s, %s' % (time.time() - t, r)
def log(pc):
    if pc == 1: return open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read()
    return sh(['ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', PC2, 'type "H:\\Planete zoo 2\\mod_test\\dev\\out.log"'], 60)
# Escape as the game's own handler gets it; the popup of the clock stands for what the game would close with the same press
H = "local h=api.world.GetScript(api.world.GetActive()).escapeHandler "
PRESS = H + "h:_HandleCancelOrSettings(true,true,true,false) return tostring(MPZ.Lobby.bPanel)..' '..tostring(h.tMainHUD.bShowTimeAndWeatherPopup)"
for pc in (1, 2):
    lua(pc, H + "MPZ.Lobby.bPanel=true h.tMainHUD.bShowTimeAndWeatherPopup=true return 1", 3); time.sleep(1)
    r = lua(pc, PRESS, 3)[0]; check('PC %d, Echap : le panneau se ferme, rien d\'autre' % pc, r == 'false true', r); time.sleep(2)
    r = lua(pc, PRESS, 3)[0]; check('PC %d, Echap encore : le jeu fait ce qu\'il faisait' % pc, r == 'false false', r)
CHAT = "(function() local t={} for i=math.max(1,#MPZ.Lobby.tChat-3),#MPZ.Lobby.tChat do t[#t+1]=MPZ.Lobby.tChat[i].text end return table.concat(t,' / ') end)()"
QUIT = "api.game.Quit(true) return 1"   # what the button of the game calls once it is confirmed
for pc, who in ((2, 'l\'invite'), (1, 'l\'hote')):
    lua(pc, QUIT, 3); ok, d = ends(pc); check('%s quitte vers le bureau : son jeu se ferme seul' % who, ok, d)
    s = log(pc); i, j = s.rfind('LINK the game closes (exit to desktop)'), s.rfind('LINK everything is stopped')
    check('... la partie et la liaison arretees avant', 0 <= i < j and 'LINK stop before the exit' not in s, (i, j))
    if pc == 2:
        time.sleep(3); a = val(1, CHAT); check('l\'hote est prevenu qu\'il est parti', re.search(r'a quitt|left the game', a), a)
        n = val(1, '#MPZ.Link.Guests()'); check('... et n\'attend personne', n == '0' and 'hold=true' not in val(1, 'MPZ.Link.State()'), (n, val(1, 'MPZ.Link.State()')))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
