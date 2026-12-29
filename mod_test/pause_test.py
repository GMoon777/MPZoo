"""The game waits for the players who load the zoo, and nobody holds the others up. Two PCs and a scripted third player
that loads slowly, then crashes, then freezes. python pause_test.py   (both games on their main menu)"""
import time, sys
exec(open('multi_test.py', encoding='utf8').read().split('X = ')[0])
PAUSED = "(function() local h=api.world.GetScript(api.world.GetActive()):GetHUD() return tostring(h.bPaused) .. ' ' .. tostring(h.nTimeScaleIndex) end)()"
WAIT = "tostring(MPZ.Lobby.sWait)"
def pumpw(F, sec):
    t = time.time()
    while time.time() - t < sec:
        try: F.pump(1)
        except (ConnectionError, OSError): time.sleep(1)
# lobby: host, PC 2, and a slow third player
lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('host', __import__('tlib').test_save(), '')); time.sleep(2)
lua(2, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(2, ('name', 'JoueurPC2'), ('join', IP1), ('ready', '1'))
F = Fake('Lent'); F.hold = True; F.connect(); F.pump(8)
page(1, ('start',))
dt, r = wait(2, "MPZ.Link.State()", 'session=true', 240, F); check('lancement : le PC 2 a charge le zoo', dt is not None, r)
pumpw(F, 8)
check('le joueur lent n\'a pas fini : l\'hote est en pause', val(1, PAUSED).startswith('true'), val(1, PAUSED))
check('le PC 2, pret, est en pause aussi', val(2, PAUSED).startswith('true'), val(2, PAUSED))
check('l\'hote voit qui charge', 'Lent charge le zoo (1/2' in val(1, WAIT), val(1, WAIT))
check('le PC 2 voit qui charge', 'Lent charge le zoo (1/2' in val(2, WAIT), val(2, WAIT))
base = val(1, PARTS)
act(2, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); pumpw(F, 6)
check('pendant l\'attente : la construction du PC 2 est acceptee', val(1, PARTS) != base and val(1, PARTS) == val(2, PARTS), val(1, PARTS) + ' / ' + val(2, PARTS))
check('pendant l\'attente : le joueur lent ne recoit encore rien, il charge', F.last('PLACE|') is None, F.last('PLACE|'))
act(2, "sOp='DELETE'"); pumpw(F, 6)
F.send('RESYNC|DONE'); F.send('IDS|SAME'); pumpw(F, 6)
ops = [f.split('|')[0] for f in F.got if f.startswith(('PLACE|', 'DELETE|'))]
check('des qu\'il a fini : il recoit la construction puis le retrait, dans l\'ordre', 'FAC_Guest_Toilet' in (F.last('PLACE|') or '') and ops == ['PLACE', 'DELETE'], ops)
check('le joueur lent a fini : la partie reprend chez l\'hote', val(1, PAUSED).startswith('false'), val(1, PAUSED))
check('... et chez le PC 2', val(2, PAUSED).startswith('false'), val(2, PAUSED))
check('... message de reprise', val(1, WAIT) == 'nil' and val(2, WAIT) == 'nil' and 'reprend' in val(2, "MPZ.Lobby.tChat[#MPZ.Lobby.tChat].text"))
# a crash during the loading: the connection goes, the game goes on without waiting
def resync():
    n = int(val(2, 'MPZ.Link.nSyncs')); lua(1, "return MPZ.Link.Resync()", 3)
    dt, r = wait(1, "MPZ.Link.State()", 'state=waiting', 90, F); return n
n = resync(); pumpw(F, 3)
check('renvoi du zoo : pause', val(1, PAUSED).startswith('true'), val(1, PAUSED))
F.s.close(); t0 = time.time()
dt, r = wait(1, PAUSED, 'false', 120); check('le joueur lent plante : la partie reprend sans lui', dt is not None, ('%.0f s' % (time.time() - t0), r))
check('... le PC 2 a bien recharge le zoo', ('syncs=%d' % (n + 1)) in val(2, 'MPZ.Link.State()'), val(2, 'MPZ.Link.State()'))
# a frozen game: connected but silent; the host lets it go after nWaitMax seconds
lua(1, "MPZ.Link.nWaitMax = 30 return 1", 2)
F = Fake('Fige'); F.hold = True; F.connect()
dt, r = wait(1, "MPZ.Link.State()", 'state=waiting', 120, F); pumpw(F, 3)   # its arrival sends the zoo to everyone
check('nouvel arrivant fige : pause pendant le chargement', val(1, PAUSED).startswith('true'), val(1, PAUSED))
t0 = time.time()
dt, r = wait(1, PAUSED, 'false', 150); check('... laisse de cote apres 30 s, la partie reprend', dt is not None and time.time() - t0 < 120, ('%.0f s' % (time.time() - t0), r))
check('... le PC 2 n\'est pas bloque', val(2, PAUSED).startswith('false'), val(2, PAUSED))
lua(1, "MPZ.Link.nWaitMax = 180 return 1", 2)
# the host stops waiting itself
F = Fake('Lent2'); F.hold = True; F.connect()
dt, r = wait(1, "MPZ.Link.State()", 'state=waiting', 120, F); pumpw(F, 3)
dt, r = wait(1, WAIT, 'Lent2 charge le zoo (1/2', 120, F); check('« Ne plus attendre » : le PC 2 est pret, seul Lent2 charge', dt is not None, r)
page(1, ('stopwait',)); time.sleep(2); check('« Ne plus attendre » : le premier clic previent seulement', val(1, PAUSED).startswith('true') and 'confirmer' in val(1, "MPZ.Lobby.tChat[#MPZ.Lobby.tChat].text"))
page(1, ('stopwait',)); t0 = time.time()
dt, r = wait(1, PAUSED, 'false', 30); check('« Ne plus attendre » : la partie reprend aussitot', dt is not None, r)
pumpw(F, 3)
check('« Ne plus attendre » : le PC 2 n\'a pas ete ecarte', 'session=true' in val(2, 'MPZ.Link.State()') and 'up=true' in val(2, 'MPZ.Link.State()'), val(2, 'MPZ.Link.State()'))
same_parts('fin : pieces identiques')
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
