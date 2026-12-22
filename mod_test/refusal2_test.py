"""Two PCs, a session running: a guest with a wrong password must read why it is refused, every time. Then it comes back."""
import sys, time
from tlib import *
bad = 0
lua(1, "MPZ.sOldPw = MPZ.Link.sPassword MPZ.Link.sPassword = 'autre' return 1", 3)
for i in range(6):
    lua(2, "MPZ.Link.sLastError = nil MPZ.N.close() return 1", 3); t = time.time(); e = ''
    while time.time() - t < 30 and 'wrong password' not in e: time.sleep(1); e = val(2, "tostring(MPZ.Link.sLastError)")
    print('   essai %d : %s en %.0f s' % (i + 1, e, time.time() - t)); bad += 'wrong password' not in e
check('mot de passe refuse six fois : le motif arrive a chaque fois', bad == 0, bad)
check('... et l\'hote n\'a laisse entrer personne', val(1, "#MPZ.Link.Guests()") == '0', val(1, "#MPZ.Link.Guests()"))
lua(1, "MPZ.Link.sPassword = MPZ.sOldPw return 1", 3); lua(2, "MPZ.N.close() return 1", 3); t = time.time(); r = ''
while time.time() - t < 200 and not ('up=true' in r and 'session=true' in r and 'state=idle' in r and val(1, "#MPZ.Link.Guests()") == '1'): time.sleep(4); r = val(2, "MPZ.Link.State()")
time.sleep(8); check('bon mot de passe : de retour dans la partie', 'up=true' in r and 'session=true' in r, r); same_parts('pieces identiques')
check('les deux jeux tiennent', alive(1) and alive(2))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
