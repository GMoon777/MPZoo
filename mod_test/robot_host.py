"""A scripted host that stays: this PC's game joins it, receives a zoo file, then plays as its guest. One PC is enough to try what a guest does
with a message, and what it sends.   python robot_host.py <zoo file (a sync.bin)> [minutes]
Lines written to robot_in.txt are sent to the game; what the game sends goes to robot_out.txt (files in logs/)."""
import socket, struct, sys, time, os
from fake_peer import Reader, MARK, HERE
from tlib import *
IN, OUT = (os.path.join(HERE, 'logs', n) for n in ('robot_in.txt', 'robot_out.txt'))
QUIET = ('KA', 'OK|', 'LOBBY|')
def main(zoo, minutes):
    open(IN, 'w').close(); out = open(OUT, 'w', encoding='utf8')
    t = time.time()
    while time.time() - t < 240 and val(1, "'up'", 3) != 'up': time.sleep(5)
    time.sleep(40)
    srv = socket.socket(); srv.bind(('127.0.0.1', 47810)); srv.listen(1); srv.settimeout(60)
    lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2)
    lua(1, "MPZ.N.js_push([[%s]]) return 1" % ' '.join("window.__mpzOut.push('%s');" % '\\u001f'.join(x) for x in (('join', '127.0.0.1:47810'), ('ready', '1'))), 3)
    s, _ = srv.accept(); s.settimeout(0.05); r = Reader(s); ka = 0; pos = 0
    def send(x): b = x.encode('utf8'); s.settimeout(20); s.sendall(struct.pack('<I', len(b)) + b); s.settimeout(0.05)
    def pump(sec):
        nonlocal ka, pos
        t = time.time()
        while time.time() - t < sec:
            for f in r.frames():
                if f.startswith('PLACE|'): send('OK|PLACE|%s|900001' % f.split('|')[1])
                if not f.startswith(QUIET): out.write(f + '\n'); out.flush()
                if f == 'IDS|ASK': send('IDS|SAME')
                if f.startswith('RESYNC|DONE'): send('IDS|SAME'); print('le jeu a charge le zoo', flush=True)
            if time.time() - ka > 4: ka = time.time(); send('KA')
            with open(IN, encoding='utf8') as h: h.seek(pos); new = h.read(); pos = h.tell()
            for x in new.splitlines(): send(x)
    pump(6); send('LOBBY|STATE|Robot|Zoo|lobby'); send('LOBBY|START'); send('LOBBY|STATE|Robot|Zoo|game')
    d = open(zoo, 'rb').read(); send('RESYNC|BEGIN|Sandbox'); send('FILE|BEGIN|%d' % len(d)); s.settimeout(30)
    for i in range(0, len(d), 32768): p = bytes([MARK]) + d[i:i + 32768]; s.sendall(struct.pack('<I', len(p)) + p)
    send('FILE|END|%d|%d' % (len(d), len(d))); pump(minutes * 60)
if __name__ == '__main__': main(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 30)
