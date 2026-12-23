"""Nine players: the host on PC 1, a real guest on PC 2 and seven scripted ones that answer as a game does. For some minutes the scripted players build
and remove by turns; the host's frame rate and the time an action takes to reach PC 2 are measured.
  python nine_test.py [minutes]   (both games on their main menu)"""
import time, sys, re, os, struct, threading
from tlib import *
src = open(os.path.join(HERE, 'multi_test.py'), encoding='utf8').read().split('# 1. lobby with three players')[0]
exec(src[src.index('import socket'):])
MIN = float(sys.argv[1]) if len(sys.argv) > 1 else 5
FPS = "MPZ.nTicks..' '..api.time.GetTotalTimeUnscaled()"
def fps(pc, sec=6):
    a = val(pc, FPS).split(); time.sleep(sec); b = val(pc, FPS).split()
    try: return (int(b[0]) - int(a[0])) / (float(b[1]) - float(a[1]))
    except (ValueError, IndexError, ZeroDivisionError): return 0
class Player(threading.Thread):
    """one scripted guest with its own thread, so that it answers at once"""
    def __init__(self, i): super().__init__(daemon=True); self.f = Fake('Robot%d' % i); self.go = True; self.err = None; self.todo = []
    def run(self):
        try:
            while self.go:
                while self.todo: self.f.send(self.todo.pop(0))
                self.f.pump(0.1)
        except Exception as e: self.err = repr(e)
lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('host', test_save(), '')); time.sleep(2)
lua(2, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(2, ('name', 'JoueurPC2'), ('join', IP1), ('ready', '1')); time.sleep(5)
P = [Player(i) for i in range(1, 8)]
for p in P: p.f.connect(); p.start(); time.sleep(0.5)
time.sleep(4); n = val(1, '#MPZ.Link.Guests()'); check('huit invites dans le salon', n == '8', n)
page(1, ('start',)); dt, r = wait(2, "MPZ.Link.nSyncs .. ' ' .. MPZ.Link.State()", '1 link', 240); check('le zoo est arrive au PC 2', dt is not None, r)
dt, r = wait(1, "MPZ.Link.State()", 'state=idle session=true', 120); check('l\'hote a fini d\'envoyer le zoo aux huit', dt is not None, r); check('les sept autres l\'ont recu', all(p.f.files > 1000000 for p in P), [p.f.files for p in P])
time.sleep(15); base = val(1, PARTS); f1, f2 = fps(1), fps(2); print('   images/s au debut : hote %.0f, PC 2 %.0f' % (f1, f2), flush=True)
t0, lag, n, worst = time.time(), [], 0, f1
while time.time() - t0 < MIN * 60:
    p = P[n % 7]; n += 1; f = p.f
    before = val(2, "tostring(MPZ.Coop.tStats.nRecv)"); k = f.next_id + 50 + n; f.host_id = None
    t = time.time(); p.todo.append('PLACE|%d|FAC_Guest_Toilet|20|2.25|-392|1|0|0|0|1|0|1' % k)
    while f.host_id is None and time.time() - t < 20: time.sleep(0.05)
    a = time.time() - t
    while time.time() - t < 30 and val(2, PARTS) == base: time.sleep(0.3)
    lag.append((a, time.time() - t))
    if f.host_id is None: print('   no answer to', f.name); break
    p.todo.append('DELETE|%s~fac_guest_toilet' % f.host_id); time.sleep(4)
    if n % 4 == 0: x = fps(1); worst = min(worst, x); print('   %3d s : hote %.0f images/s, reponse %.2f s' % (time.time() - t0, x, a), flush=True)
check('l\'hote repond a chaque action en moins de 2 s', lag and max(a for a, _ in lag) < 2, 'max %.2f s, moyenne %.2f s sur %d' % (max(a for a, _ in lag), sum(a for a, _ in lag) / len(lag), len(lag)))
check('l\'hote garde au moins 70 % de ses images', worst > 0.7 * f1, '%.0f -> %.0f' % (f1, worst))
time.sleep(5); same_parts('pieces identiques a la fin'); check('aucun joueur perdu', val(1, '#MPZ.Link.Guests()') == '8' and not [p.err for p in P if p.err], [p.err for p in P if p.err])
check('les deux jeux tiennent', alive(1) and alive(2))
for p in P: p.go = False
time.sleep(0.5)
for p in P:
    try: p.f.close()
    except OSError: pass
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
