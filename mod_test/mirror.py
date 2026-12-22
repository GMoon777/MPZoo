"""Fake second player. 'test': scripted place/move/delete. 'mirror': replays every action of the real
player 15 m further along X, keeping a table from the player's part ids to the mirrored part ids."""
import socket, struct, sys, time

OFFSET = 15.0

def send(sock, s):
    b = s.encode("utf-8"); sock.sendall(struct.pack("<I", len(b)) + b)

def recv(sock):
    def rd(n):
        d = b""
        while len(d) < n:
            c = sock.recv(n - len(d))
            if not c: raise ConnectionError("closed")
            d += c
        return d
    (n,) = struct.unpack("<I", rd(4))
    return rd(n).decode("utf-8", "replace")

def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)

mode = sys.argv[1] if len(sys.argv) > 1 else "mirror"
with socket.create_connection(("127.0.0.1", 47800), timeout=None) as s:
    if mode == "test":
        ident = "0|0|1|0|1|0|1"
        def call(c):
            t = time.perf_counter(); send(s, c); r = recv(s)
            log(c, "->", r, "(%.0f ms)" % ((time.perf_counter() - t) * 1000)); return r
        r = call("PLACE|t1|FAC_Guest_Toilet|50|2.17|-440|" + ident)
        pid = r.split("|")[3]
        time.sleep(2)
        call("MOVE|%s|50|2.17|-455|1|0|0|0|1|0|1" % pid)
        time.sleep(2)
        call("DELETE|" + pid)
    elif mode == "record":
        # writes the host's animal stream to dev/anim_rec.txt for N seconds
        dur = float(sys.argv[2]) if len(sys.argv) > 2 else 30.0
        t0 = time.perf_counter(); n = 0
        with open("dev/anim_rec.txt", "w", encoding="utf-8") as f:
            while time.perf_counter() - t0 < dur:
                msg = recv(s)
                if msg.startswith("ANIM|"):
                    f.write("%.3f|%s\n" % (time.perf_counter() - t0, msg)); n += 1
        log("recorded", n, "frames")
    elif mode == "replay":
        # plays dev/anim_rec.txt back as a client would receive it; optional filter = guid prefix
        flt = sys.argv[2] if len(sys.argv) > 2 else ""
        rows = [l.rstrip("\n").split("|") for l in open("dev/anim_rec.txt", encoding="utf-8")]
        t0 = time.perf_counter()
        for t, _, _, body, *_ in rows:
            while time.perf_counter() - t0 < float(t): time.sleep(0.002)
            if flt: body = ";".join(p for p in body.split(";") if p.startswith(flt))
            send(s, "APOS|" + body)
            while True:
                r = recv(s)
                if r.startswith("OK|APOS") or r.startswith("ERROR"): break
            log("%6.2f" % float(t), r)
    else:
        ids = {}
        log("mirror connected")
        while True:
            m = recv(s); a = m.split("|"); log("<", m)
            if a[0] in ("UNDO", "REDO"):
                send(s, a[0])
            elif a[0] == "BARRIER":
                import re
                sh = lambda t: re.sub(r"(vBasePosStart|vBasePosEnd|vPos)=v(-?[0-9.e+-]+),", lambda k: "%s=v%r," % (k.group(1), float(k.group(2)) + 25.0), t)
                a[1], a[2] = sh(a[1]), sh(a[2])
                send(s, "|".join(a))
            elif a[0] == "TERRAIN":
                import re
                a[4] = re.sub(r"v(-?[0-9.e+-]+),", lambda k: "v%r," % (float(k.group(1)) + 30.0), a[4], count=1)
                send(s, "|".join(a))
            elif a[0] == "PATH":
                for i in (1, 2):
                    x, y, z = a[i].split(","); a[i] = "%r,%s,%s" % (float(x) + 20.0, y, z)
                if a[6]:
                    a[6] = ";".join("%r,%s,%s" % (float(c.split(",")[0]) + 20.0, c.split(",")[1], c.split(",")[2]) for c in a[6].split(";"))
                send(s, "|".join(a))
            elif a[0] == "BLUEPRINT":
                a[2] = repr(float(a[2]) + 60.0); send(s, "|".join(a))
            elif a[0] == "PLACE":
                a[3] = repr(float(a[3]) + OFFSET); send(s, "|".join(a))
            elif a[0] == "MOVE" and a[1] in ids:
                a[1] = ids[a[1]]; a[2] = repr(float(a[2]) + OFFSET); send(s, "|".join(a))
            elif a[0] == "DELETE":
                t = [ids.pop(i) for i in a[1].split(",") if i in ids]
                if t: send(s, "DELETE|" + ",".join(t))
            elif a[0] == "OK" and a[1] == "PLACE":
                ids[a[2]] = a[3]
