import time, sys
sys.argv = ['x']
exec(open('multi_test.py', encoding='utf8').read().split('X = ')[0])
F = Fake('Robot3'); F.connect()
def waitsync(n):
    t = time.time()
    while time.time() - t < 240:
        F.pump(2)
        if ('syncs=%d' % n) in val(2, 'MPZ.Link.State()') and 'state=idle session=true' in val(1, 'MPZ.Link.State()'): return True
    return False
n = int(val(2, 'MPZ.Link.nSyncs')); check('arrivee : synchronisation de tous', waitsync(n + 1)); F.pump(5)
act(2, "sOp='PLACE',sName='FAC_Guest_Toilet',x=20,y=2.25,z=-380"); F.pump(6)
pl = F.last('PLACE|'); hid = int(pl.split('|')[1]); fid = F.ids[hid]
act(2, "sOp='MOVE',x=24,y=2.25,z=-384"); F.pump(6)
check('deplacement du PC 2 : relaye au troisieme joueur avec SON numero', (F.last('MOVE|') or '').startswith('MOVE|%d|24|' % fid), (F.last('MOVE|'), fid))
F.send('MOVE|%d|20|2.25|-380|0|0|1|0|1|0|1' % hid); F.pump(8)
lh = [l for l in open('dev/out.log', encoding='utf8', errors='replace') if 'reply OK|MOVE|%d' % hid in l]
check('deplacement du troisieme joueur : accepte par l\'hote', len(lh) > 0)
pid2 = val(2, 'MPZ.nLanPart')
import subprocess
log2 = subprocess.run(['ssh', '-o', 'BatchMode=yes', __import__('lanconf').USER + '@' + __import__('lanconf').PC2, 'findstr /c:"recv MOVE|%s|20|" "H:\\Planete zoo 2\\mod_test\\dev\\out.log"' % pid2], capture_output=True, text=True).stdout
check('deplacement du troisieme joueur : relaye au PC 2 avec SON numero', ('recv MOVE|%s|20|' % pid2) in log2, (pid2, log2[-120:]))
act(2, "sOp='DELETE'"); F.pump(8); same_parts('nettoyage')
F.close()
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
