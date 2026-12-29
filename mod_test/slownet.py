"""An Internet connection between the two PCs of the tests: every byte arrives late, by a time that varies, and the line is slow. The guest joins
127.0.0.1:47811 on its own PC; an SSH tunnel brings that here, and this script passes it on to the host's game with the delay.
    from slownet import slow;  stop = slow(0.06, 0.04)      # one way: 60 ms, up to 40 ms more, and a stop of 0.4 s now and then"""
import random, socket, subprocess, threading, time, queue
import lanconf
PORT = 47811
def slow(delay=0.06, jitter=0.04, rate=1.5e6, game=47800):
    """delay and jitter in seconds, rate in bytes per second each way. Gives back what stops it all"""
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); srv.bind(('127.0.0.1', PORT)); srv.listen(8)
    def pipe(a, b):
        q = queue.Queue(maxsize=400)   # (full: the sender waits, as on a real line)
        def read():
            last = 0
            while True:
                try: d = a.recv(16384)
                except OSError: d = b''
                late = delay + random.random() * jitter + (0.4 if random.random() < 0.002 else 0)
                last = max(last + len(d) / rate, time.time() + late)   # (in order, whatever the delay of each)
                q.put((last, d))
                if not d: return
        def write():
            while True:
                t, d = q.get(); w = t - time.time()
                if w > 0: time.sleep(w)
                try:
                    if not d: b.shutdown(socket.SHUT_WR); return
                    b.sendall(d)
                except OSError:
                    for s in (a, b):
                        try: s.close()
                        except OSError: pass
                    return
        for f in (read, write): threading.Thread(target=f, daemon=True).start()
    def serve():
        while True:
            try: c, _ = srv.accept()
            except OSError: return
            try: h = socket.create_connection(('127.0.0.1', game), 5)
            except OSError: c.close(); continue
            for s in (c, h): s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); s.settimeout(None)
            pipe(c, h); pipe(h, c)
    threading.Thread(target=serve, daemon=True).start()
    tun = subprocess.Popen(['ssh', '-N', '-o', 'BatchMode=yes', '-o', 'ExitOnForwardFailure=yes', '-R', '127.0.0.1:%d:127.0.0.1:%d' % (PORT, PORT), lanconf.USER + '@' + lanconf.PC2], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
    time.sleep(4)
    if tun.poll() is not None: srv.close(); raise RuntimeError('the tunnel to PC 2 did not open')
    def stop(): srv.close(); tun.kill()
    return stop
if __name__ == '__main__':   # measures it: an echo here in the place of the game, called from PC 2
    e = socket.socket(); e.bind(('127.0.0.1', 47812)); e.listen(1)
    def echo():
        c, _ = e.accept()
        while True:
            d = c.recv(4096)
            if not d: return
            c.sendall(d)
    threading.Thread(target=echo, daemon=True).start(); stop = slow(game=47812)
    ps = "$c=New-Object Net.Sockets.TcpClient('127.0.0.1',%d);$s=$c.GetStream();$b=New-Object byte[] 8;1..20|%%{$w=[Diagnostics.Stopwatch]::StartNew();$s.Write($b,0,8);$n=$s.Read($b,0,8);[int]$w.ElapsedMilliseconds}" % PORT
    print('round trips in ms:', subprocess.run(['ssh', '-o', 'BatchMode=yes', lanconf.USER + '@' + lanconf.PC2, 'powershell -NoProfile -Command "%s"' % ps], capture_output=True, text=True, errors='replace', timeout=60).stdout.split()); stop()
