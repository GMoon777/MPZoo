// Network bridge for the PZ2 co-op mod study: one TCP peer, length-prefixed frames.
// Loaded by the game's own Lua via package.loadlib; it does not patch or hook any game code.
// Strings cannot be created from here (no lua_* API), so a received frame is read from Lua
// as 64-bit integers (mpz_net_word) and rebuilt there with string.pack.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <string.h>
#pragma comment(lib, "ws2_32.lib")
#define TV 24
#define BUFSZ (1 << 20)
static CRITICAL_SECTION g_cs; static int g_init;
static SOCKET g_listen = INVALID_SOCKET, g_peer = INVALID_SOCKET;
static unsigned char g_in[BUFSZ]; static int g_inLen;
static unsigned char g_frame[BUFSZ + 8]; static int g_frameLen;
BOOL WINAPI DllMain(HINSTANCE h, DWORD r, LPVOID p) {
    if (r == DLL_PROCESS_ATTACH) { InitializeCriticalSection(&g_cs); WSADATA w; g_init = WSAStartup(MAKEWORD(2, 2), &w) == 0; }
    return TRUE;
}
static unsigned char* arg(void* L, int i) {
    unsigned char* l = (unsigned char*)L; unsigned char* top = *(unsigned char**)(l + 0x10);
    unsigned char* ci = *(unsigned char**)(l + 0x20); unsigned char* func = *(unsigned char**)ci;
    unsigned char* tv = func + TV * i; return tv < top ? tv : NULL;
}
static const char* str(unsigned char* tv, size_t* len) {
    if (!tv) return NULL; int tt = *(int*)(tv + 16) & 0x3F; unsigned char* ts = *(unsigned char**)tv;
    if (tt == 0x04) { *len = ts[11]; return (const char*)ts + 24; }
    if (tt == 0x14) { *len = *(size_t*)(ts + 16); return (const char*)ts + 24; }
    return NULL;
}
static long long num(unsigned char* tv, long long def) {
    if (!tv) return def; int tt = *(int*)(tv + 16) & 0x3F;
    if (tt == 0x13) return *(long long*)tv;
    if (tt == 0x03) return (long long)*(float*)tv;
    return def;
}
static int ret_int(void* L, long long v) {
    unsigned char** ptop = (unsigned char**)((unsigned char*)L + 0x10);
    *(long long*)(*ptop) = v; *(long long*)(*ptop + 8) = 0; *(int*)(*ptop + 16) = 0x13; *ptop += TV; return 1;
}
static void nonblock(SOCKET s) { u_long m = 1; ioctlsocket(s, FIONBIO, &m); int one = 1; setsockopt(s, IPPROTO_TCP, TCP_NODELAY, (char*)&one, sizeof one); }
static void drop_peer(void) { if (g_peer != INVALID_SOCKET) closesocket(g_peer); g_peer = INVALID_SOCKET; g_inLen = 0; }
// mpz_net_listen(port) -> 1 ok / 0 failed. Listens on all interfaces (LAN play).
__declspec(dllexport) int mpz_net_listen(void* L) {
    long long r = 0;
    __try {
        int port = (int)num(arg(L, 1), 0);
        EnterCriticalSection(&g_cs);
        if (g_init && g_listen == INVALID_SOCKET && port > 0) {
            SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
            struct sockaddr_in a; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons((u_short)port);
            a.sin_addr.s_addr = htonl(INADDR_ANY);
            if (s != INVALID_SOCKET && bind(s, (struct sockaddr*)&a, sizeof a) == 0 && listen(s, 1) == 0) { nonblock(s); g_listen = s; r = 1; }
            else if (s != INVALID_SOCKET) closesocket(s);
        } else if (g_listen != INVALID_SOCKET) r = 1;
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_net_connect(ip, port) -> 1 ok / 0 failed (blocking connect, then non-blocking)
__declspec(dllexport) int mpz_net_connect(void* L) {
    long long r = 0;
    __try {
        size_t n = 0; const char* ip = str(arg(L, 1), &n); int port = (int)num(arg(L, 2), 0);
        char host[64]; if (ip && n < sizeof host) { memcpy(host, ip, n); host[n] = 0; } else host[0] = 0;
        EnterCriticalSection(&g_cs);
        if (g_init && host[0] && port > 0) {
            drop_peer();
            SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
            struct sockaddr_in a; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons((u_short)port);
            if (s != INVALID_SOCKET && inet_pton(AF_INET, host, &a.sin_addr) == 1 && connect(s, (struct sockaddr*)&a, sizeof a) == 0) { nonblock(s); g_peer = s; r = 1; }
            else if (s != INVALID_SOCKET) closesocket(s);
        }
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_net_send(s) -> bytes queued, or -1 when there is no peer
__declspec(dllexport) int mpz_net_send(void* L) {
    long long r = -1;
    __try {
        size_t n = 0; const char* s = str(arg(L, 1), &n);
        EnterCriticalSection(&g_cs);
        if (s && g_peer != INVALID_SOCKET && n < BUFSZ) {
            unsigned int len = (unsigned int)n; int ok = 1, sent = 0, tries = 0;
            char hdr[4]; memcpy(hdr, &len, 4);
            const char* parts[2] = { hdr, s }; int sizes[2] = { 4, (int)n };
            for (int p = 0; p < 2 && ok; p++) {
                sent = 0;
                while (sent < sizes[p]) {
                    int k = send(g_peer, parts[p] + sent, sizes[p] - sent, 0);
                    if (k > 0) sent += k;
                    else if (WSAGetLastError() == WSAEWOULDBLOCK && tries++ < 2000) Sleep(1);
                    else { ok = 0; break; }
                }
            }
            if (ok) r = (long long)n; else drop_peer();
        }
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_net_poll() -> length of the next received frame (now readable with mpz_net_word), -1 if none, -2 if no peer
__declspec(dllexport) int mpz_net_poll(void* L) {
    long long r = -1;
    __try {
        EnterCriticalSection(&g_cs);
        if (g_listen != INVALID_SOCKET && g_peer == INVALID_SOCKET) {
            SOCKET s = accept(g_listen, NULL, NULL);
            if (s != INVALID_SOCKET) { nonblock(s); g_peer = s; g_inLen = 0; }
        }
        if (g_peer == INVALID_SOCKET) r = -2;
        else {
            if (g_inLen < BUFSZ) {
                int k = recv(g_peer, (char*)g_in + g_inLen, BUFSZ - g_inLen, 0);
                if (k > 0) g_inLen += k;
                else if (k == 0 || WSAGetLastError() != WSAEWOULDBLOCK) { drop_peer(); r = -2; }
            }
            if (g_peer != INVALID_SOCKET && g_inLen >= 4) {
                unsigned int len; memcpy(&len, g_in, 4);
                if (len >= BUFSZ - 4) { drop_peer(); r = -2; }
                else if ((unsigned int)g_inLen >= 4 + len) {
                    memset(g_frame, 0, sizeof g_frame); memcpy(g_frame, g_in + 4, len); g_frameLen = (int)len;
                    memmove(g_in, g_in + 4 + len, g_inLen - 4 - len); g_inLen -= 4 + len;
                    r = len;
                }
            }
        }
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_net_word(i) -> 8 bytes of the current frame at offset i*8, as an integer
__declspec(dllexport) int mpz_net_word(void* L) {
    __try {
        long long i = num(arg(L, 1), 0), v = 0;
        if (i >= 0 && i * 8 < BUFSZ) memcpy(&v, g_frame + i * 8, 8);
        return ret_int(L, v);
    } __except (1) { return 0; }
}
// mpz_net_close()
__declspec(dllexport) int mpz_net_close(void* L) {
    EnterCriticalSection(&g_cs); drop_peer();
    if (g_listen != INVALID_SOCKET) closesocket(g_listen); g_listen = INVALID_SOCKET;
    LeaveCriticalSection(&g_cs); return 0;
}
