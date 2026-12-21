"""Fake second player: sends build commands to the running game over TCP and prints the replies."""
import socket, struct, sys, time

def send(sock, s):
    b = s.encode("utf-8")
    sock.sendall(struct.pack("<I", len(b)) + b)

def recv(sock):
    def rd(n):
        d = b""
        while len(d) < n:
            c = sock.recv(n - len(d))
            if not c:
                raise ConnectionError("closed")
            d += c
        return d
    (n,) = struct.unpack("<I", rd(4))
    return rd(n).decode("utf-8", "replace")

with socket.create_connection(("127.0.0.1", 47800), timeout=15) as s:
    for cmd in sys.argv[1:]:
        t = time.perf_counter()
        send(s, cmd)
        print(cmd, "->", recv(s), "(%.0f ms)" % ((time.perf_counter() - t) * 1000))
