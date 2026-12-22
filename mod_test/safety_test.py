"""The safety net on two PCs: a change no message describes (here a change list with nothing the mod knows in it) ends with the zoo of the
player who made it being shared, once that player is done; ordinary building never does.
  python safety_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
def syncs(pc): r = val(pc, 'MPZ.Link.nSyncs'); return int(r) if r.isdigit() else -1
UNKNOWN = "MPZ.tTasks[#MPZ.tTasks+1]=api.task.Spawn(function() local U=api.undo while U.IsPreviewingChangeList() do api.task.YieldFrame() end local h=api.world.GetWorldAPIs().editors:CreateUndoOperationsHierarchy() local cl=h:GetFullUndoChangeList() local w,p=U.PreviewChangeList(cl) while w==nil or p==nil do api.task.YieldFrame() w,p=U.PreviewChangeList(cl) end while not U.IsOperationComplete(w) do api.task.YieldFrame() end local b,n=U.CanCommitPreview(p),0 while b==nil and n<300 do n=n+1 api.task.YieldFrame() b=U.CanCommitPreview(p) end MPZ.sUnk=tostring(b) if b then U.CommitPreview(p) else U.CancelPreview(p) end end) return 1"
SHARE = "tostring(MPZ.Link.tShareAt ~= nil)"
act(1, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); act(2, "sOp='PLACE',sName='FAC_Guest_TourPoint',x=20,y=2.25,z=-404"); p2 = val(2, 'MPZ.nLanPart')
check('construction ordinaire : aucun partage prevu', both(SHARE) == ('false', 'false'), both(SHARE)); act(1, "sOp='DELETE'"); check('suppression ordinaire non plus', both(SHARE) == ('false', 'false'), both(SHARE))
s0 = syncs(2); lua(1, UNKNOWN, 3); time.sleep(4); print('   commit', val(1, 'MPZ.sUnk')); check('changement inconnu de l\'hote : partage prevu', val(1, SHARE) == 'true', val(1, SHARE))
time.sleep(8); check('... pas tout de suite : il construit peut-etre encore', syncs(2) == s0, syncs(2)); t = time.time()
while time.time() - t < 150 and syncs(2) <= s0: time.sleep(3)
time.sleep(12); check('le zoo de l\'hote est arrive chez l\'invite', syncs(2) > s0, (s0, syncs(2))); same_parts('pieces identiques')
s1 = syncs(1); lua(2, UNKNOWN, 3); time.sleep(4); check('changement inconnu de l\'invite : partage prevu, les autres attendent', val(2, SHARE) == 'true' and val(1, 'tostring(MPZ.Link.ArrivalsTaken())') != 'nil', (val(2, SHARE), val(1, 'tostring(MPZ.Link.ArrivalsTaken())')))
t = time.time()
while time.time() - t < 240 and syncs(1) <= s1: time.sleep(4)
time.sleep(40); check('le zoo de l\'invite est devenu le zoo commun', syncs(1) > s1, (s1, syncs(1))); same_parts('pieces identiques ensuite')
check('la voie est libre a nouveau', val(1, 'tostring(MPZ.Link.ArrivalsTaken())') == 'nil' and val(2, 'tostring(MPZ.Link.ArrivalsTaken())') == 'nil'); check('les deux jeux tiennent', alive(1) and alive(2))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
