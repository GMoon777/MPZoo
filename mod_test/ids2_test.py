"""After a synchronisation of a zoo that was changed meanwhile, the two games number the parts differently: what each player moves, recolours or
removes must still be the same part in the other game. Two PCs.   python ids2_test.py   (a game running through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
LIST = "(function() local W=api.world.GetWorldAPIs() local P,S,T=W.placement,W.scenery_puppets,W.transform local r={} for id=1,30000 do local n=P:GetPartResourceName(id) if n and (n=='fac_guest_tourpoint' or n:lower():find('donationbin') or n:find('TextEdit_Sign')) then local p=T:CalculateWorldPosition(S:PlacementIDToEntityID(id)) r[#r+1]=string.format('%s@%.1f,%.1f',n:sub(1,12),p:GetX(),p:GetZ()) end end table.sort(r) return #r..' '..table.concat(r,' ') end)()"
FIND = "(function() local W=api.world.GetWorldAPIs() local P,S,T=W.placement,W.scenery_puppets,W.transform for id=1,30000 do local n=P:GetPartResourceName(id) if n then local e=S:PlacementIDToEntityID(id) if e then local p=T:CalculateWorldPosition(e) if math.abs(p:GetX()-(%s))<0.2 and math.abs(p:GetZ()-(%s))<0.2 and (n=='fac_guest_tourpoint' or n:lower():find('donationbin') or n:find('TextEdit_Sign')) then return id end end end end return 'nil' end)()"
def same(name, sec=12):
    t = time.time()
    while True:
        a, b = both(LIST)
        if a == b or time.time() - t > sec: return check(name, a == b, a if a == b else (a, b))
        time.sleep(1)
def sync():
    n = int(val(2, 'MPZ.Link.nSyncs')); lua(1, 'return MPZ.Link.Resync()', 3); t = time.time()
    while time.time() - t < 150 and int(val(2, 'MPZ.Link.nSyncs') if val(2, 'MPZ.Link.nSyncs').isdigit() else -1) <= n: time.sleep(3)
    time.sleep(8)
same('depart')
for pc, nm, x in ((1, 'FAC_Guest_TourPoint', 20), (2, 'LEG_AO_TextEdit_Sign_01', 26), (1, 'FAC_Guest_DonationBin_01', 32), (2, 'FAC_Guest_TourPoint', 38)): act(pc, "sOp='PLACE',sName='%s',x=%d,y=2.25,z=-404" % (nm, x)); time.sleep(1)
same('quatre pieces posees'); same_parts('memes pieces'); sync(); same('apres la synchronisation'); same_parts('memes pieces apres la synchronisation')
ids = [(val(1, FIND % (x, -404)), val(2, FIND % (x, -404))) for x in (20, 26, 32, 38)]; print('   numbers', ids, 'mapped', both("tostring(MPZ.Coop.Mapped[1])")); check('les numeros different vraiment entre les deux jeux', any(a != b for a, b in ids), ids)
act(1, "sOp='MOVE',x=20,y=2.25,z=-410", 'MPZ.nLanPart=%s' % ids[0][0]); same('deplacee par l\'hote : la meme chez l\'invite')
act(2, "sOp='MOVE',x=26,y=2.25,z=-410", 'MPZ.nLanPart=%s' % ids[1][1]); same('deplacee par l\'invite : la meme chez l\'hote')
act(1, "sOp='DELETE'", 'MPZ.nLanPart=%s' % ids[2][0]); same('supprimee par l\'hote'); act(2, "sOp='DELETE'", 'MPZ.nLanPart=%s' % ids[3][1]); same('supprimee par l\'invite'); same_parts('memes pieces')
# an original part of the zoo, whose number may have changed as well
act(1, "sOp='PLACE',sName='FAC_Guest_TourPoint',x=32,y=2.25,z=-404"); time.sleep(1); p = val(1, 'MPZ.nLanPart'); same('nouvelle piece ensuite'); act(1, "sOp='MOVE',x=38,y=2.25,z=-404", 'MPZ.nLanPart=%s' % p); same('... deplacee')
check('aucune erreur, les deux jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both('MPZ.Coop.tStats.nError'))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
