"""Money with a limited budget, on two PCs in a session: the host's cash is the reference, spending on either side.
python money_test.py   (a session must be running: host on PC 1, guest on PC 2)"""
import time, sys
from tlib import *
D = "H:/Planete zoo 2/mod_test/dev/"
FIND = "local function f(p) for mine,peer in pairs(MPZ.Coop.tPeerId) do if peer==p then return mine end end end "
CASH = "(function() local m=api.world.GetWorldAPIs().money return string.format('%.0f/%s', m:GetCash(), tostring(m:HasUnlimitedCash())) end)()"
def act(pc, what, pre=''):
    lua(pc, "%s MPZ.tLan={%s} return dofile('%st_lan1.lua')" % (pre, what, D), 4); time.sleep(3)
def cash(pc): return val(pc, CASH)
def close(a, b):
    """same unlimited flag, and the same cash give or take what the zoo spends between the two readings"""
    try:
        (x, u), (y, v) = a.split('/'), b.split('/')
        return u == v and abs(float(x) - float(y)) <= max(5000, abs(float(x)) * 0.02)
    except ValueError: return False
def same(name, tries=5):
    a, b = cash(1), cash(2)
    while not close(a, b) and tries > 1: time.sleep(2); tries -= 1; a, b = cash(1), cash(2)
    check(name, close(a, b), '%s / %s' % (a, b)); return a
for pc in (1, 2):
    s = val(pc, 'MPZ.Link.State()')
    if 'session=true' not in s: sys.exit('PC%d: no running session (%s): start a game from the lobby first' % (pc, s))
c0 = cash(1); print('host before:', c0, ' guest:', cash(2))
lua(1, "api.world.GetWorldAPIs().money:SetUnlimitedCash(false) api.world.GetWorldAPIs().money:SetCash(250000) return 1", 3); time.sleep(3)
a = same('argent limite : budget de l\'hote recopie chez l\'invite'); check('argent limite : illimite coupe des deux cotes', a.endswith('/false'), a)
n1 = int(cash(1).split('/')[0])
act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); p1 = val(1, 'MPZ.nLanPart'); time.sleep(2)
a = same('depense de l\'hote : meme argent des deux cotes'); print('   cost on host:', n1 - int(a.split('/')[0]), 'part', p1)
act(1, "sOp='DELETE'", "MPZ.nLanPart=%s" % p1); p1 = None; time.sleep(2)   # the same free spot for the guest
n2 = int(cash(1).split('/')[0])
act(2, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); p2 = val(2, 'MPZ.nLanPart'); time.sleep(3)
a = same('depense de l\'invite : payee par l\'hote, meme argent des deux cotes'); n3 = int(a.split('/')[0])
check('depense de l\'invite : l\'argent a bien baisse', n3 < n2, '%d -> %d' % (n2, n3))
check('depense de l\'invite : la piece a bien ete posee', p2 not in ('', 'nil', 'NO REPLY'), p2)
check('depense de l\'invite : son prix paye par l\'hote', n2 - n3 > 100000, n2 - n3)
same_parts('pieces identiques apres la pose de l\'invite')
lua(1, "api.world.GetWorldAPIs().money:SetCash(100) return 1", 3); time.sleep(3)
same('argent presque a zero : recopie')
act(2, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-404"); time.sleep(4)
a = same('sans argent : pose de l\'invite, meme argent ensuite')
same_parts('sans argent : pieces identiques (pose refusee ou acceptee des deux cotes)')
for pc, p in ((1, p1), (2, p2)):
    if p and p not in ('nil', 'None'): act(pc, "sOp='DELETE'", "MPZ.nLanPart=%s" % p)
lua(1, "local m=api.world.GetWorldAPIs().money m:SetCash(%s) m:SetUnlimitedCash(%s) return 1" % (c0.split('/')[0], c0.split('/')[1]), 3); time.sleep(3)
same('remis comme avant'); same_parts('pieces identiques a la fin')
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
