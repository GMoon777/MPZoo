"""A fake second player for the lobby: talks MPZoo's link protocol to the game running on this PC.
  python fake_peer.py guest [seconds]        joins the lobby opened in the game (127.0.0.1:47800), chats, gets ready
  python fake_peer.py host <port> [zoo file] opens a lobby the game can join (127.0.0.1:<port>); once the game's player is
                                             ready it starts the game and, with a zoo file (a sync.bin), sends it
Everything received is printed (file parts are only counted)."""
import socket, struct, sys, time, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
VERSION = re.search(r'"([^"]+)"', open(os.path.join(HERE, "dev", "version.lua")).read()).group(1)
MARK = 1

def send(s, text):
    b = text.encode("utf-8"); s.sendall(struct.pack("<I", len(b)) + b); print(time.strftime("%H:%M:%S"), ">>", text[:120], flush=True)
class Reader:
    def __init__(self, s): self.s, self.buf, self.parts = s, b"", 0
    def frames(self):
        try:
            d = self.s.recv(1 << 16)
            if not d: raise ConnectionError("closed by the game")
            self.buf += d
        except socket.timeout: pass
        out = []
        while len(self.buf) >= 4:
            (n,) = struct.unpack("<I", self.buf[:4])
            if len(self.buf) < 4 + n: break
            f, self.buf = self.buf[4:4 + n], self.buf[4 + n:]
            if f[:1] == bytes([MARK]): self.parts += 1
            else: out.append(f.decode("utf-8", "replace"))
        return out

def guest(seconds):
    s = socket.create_connection(("127.0.0.1", 47800), timeout=10); s.settimeout(0.3)
    r = Reader(s); t0 = time.time(); ka = 0; step = 0
    send(s, "HELLO|%s||0" % VERSION); send(s, "LOBBY|NAME|RoboGirafe"); send(s, "LOBBY|READY|0")
    while time.time() - t0 < seconds:
        for f in r.frames():
            if f != "KA": print(time.strftime("%H:%M:%S"), "<<", f[:160], flush=True)
            if f.startswith("FILE|END"): print("file parts received:", r.parts, flush=True); send(s, "RESYNC|DONE")
        t = time.time() - t0
        if t - ka > 5: ka = t; s.sendall(struct.pack("<I", 2) + b"KA")
        if step == 0 and t > 4: step = 1; send(s, "CHAT|RoboGirafe|Bonjour, je suis là !")
        if step == 1 and t > 10: step = 2; send(s, "LOBBY|READY|1"); send(s, "CHAT|RoboGirafe|Prêt quand tu veux | test <b>balises</b>")
    send(s, "BYE|left"); s.close()

def host(port, zoo):
    srv = socket.socket(); srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); srv.bind(("127.0.0.1", port)); srv.listen(1)
    print("lobby open on 127.0.0.1:%d" % port, flush=True)
    s, _ = srv.accept(); s.settimeout(0.3); r = Reader(s); ka = time.time(); ready = None; started = False; t0 = time.time()
    while time.time() - t0 < 400:
        for f in r.frames():
            if f != "KA": print(time.strftime("%H:%M:%S"), "<<", f[:160], flush=True)
            if f.startswith("LOBBY|NAME"): send(s, "LOBBY|STATE|RoboHôte|Zoo du robot|lobby"); send(s, "CHAT|RoboHôte|Bienvenue dans mon salon")
            if f == "LOBBY|READY|1" and ready is None: ready = time.time()
            if f == "LOBBY|READY|0": ready = None
            if f.startswith("RESYNC|DONE") or f.startswith("RESYNC|FAILED"): print("guest answered:", f, flush=True)
            if f.startswith("BYE"): return
        if time.time() - ka > 5: ka = time.time(); s.sendall(struct.pack("<I", 2) + b"KA")
        if ready and not started and time.time() - ready > 3:
            started = True; send(s, "LOBBY|START"); send(s, "LOBBY|STATE|RoboHôte|Zoo du robot|game")
            if zoo:
                data = open(zoo, "rb").read()
                send(s, "RESYNC|BEGIN"); send(s, "FILE|BEGIN|%d" % len(data))
                for i in range(0, len(data), 32768):
                    part = bytes([MARK]) + data[i:i + 32768]; s.sendall(struct.pack("<I", len(part)) + part)
                send(s, "FILE|END|%d|%d" % (len(data), len(data)))
    send(s, "LOBBY|CLOSED|test over"); s.close()

if __name__ == "__main__":
    if sys.argv[1] == "guest": guest(float(sys.argv[2]) if len(sys.argv) > 2 else 120)
    else: host(int(sys.argv[2]), sys.argv[3] if len(sys.argv) > 3 else None)
