// Dev bridge for the PZ2 co-op mod study. Loaded by the game's own Lua via package.loadlib.
// Reads Lua arguments straight from the Lua stack (Frontier Lua 5.3: TValue = 16-byte value + type tag, 24 bytes).
// It does not patch or hook any game code.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#pragma comment(lib, "ws2_32.lib")
#include <stdio.h>
#include <string.h>
static char g_dir[MAX_PATH];
static void path(char* out, const char* name) { sprintf(out, "%sdev\\%s", g_dir, name); }
BOOL WINAPI DllMain(HINSTANCE h, DWORD r, LPVOID p) {
    if (r == DLL_PROCESS_ATTACH) { GetModuleFileNameA(h, g_dir, MAX_PATH); char* s = strrchr(g_dir, '\\'); if (s) s[1] = 0; }
    return TRUE;
}
#define TV 24
static unsigned char* arg(void* L, int i) {   // 1-based, NULL if absent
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
static int ret_int(void* L, long long v) {
    unsigned char** ptop = (unsigned char**)((unsigned char*)L + 0x10);
    *(long long*)(*ptop) = v; *(long long*)(*ptop + 8) = 0; *(int*)(*ptop + 16) = 0x13; *ptop += TV; return 1;
}
// mpz_log(s): append s to dev\out.log
__declspec(dllexport) int mpz_log(void* L) {
    __try {
        size_t n = 0; const char* s = str(arg(L, 1), &n);
        char p[MAX_PATH]; path(p, "out.log"); FILE* f = fopen(p, "ab"); if (!f) return 0;
        SYSTEMTIME t; GetLocalTime(&t); fprintf(f, "[%02d:%02d:%02d.%03d] ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
        if (s) fwrite(s, 1, n, f); else fputs("<non-string>", f);
        fputc('\n', f); fclose(f);
    } __except (1) {}
    return 0;
}
// mpz_poll(): returns last-write time of dev\cmd.lua (0 if missing)
__declspec(dllexport) int mpz_poll(void* L) {
    char p[MAX_PATH]; path(p, "cmd.lua"); WIN32_FILE_ATTRIBUTE_DATA d; long long v = 0;
    if (GetFileAttributesExA(p, GetFileExInfoStandard, &d)) v = ((long long)d.ftLastWriteTime.dwHighDateTime << 32) | d.ftLastWriteTime.dwLowDateTime;
    __try { return ret_int(L, v); } __except (1) { return 0; }
}
// mpz_tid(): current thread id (to see which threads run Lua)
__declspec(dllexport) int mpz_tid(void* L) { __try { return ret_int(L, GetCurrentThreadId()); } __except (1) { return 0; } }

// ---- Network console (development only) ----
// mpz_console(port): starts a thread that listens on all interfaces. A client sends one frame
// (4-byte length, then "token\nlua code"); if the token equals the first line of dev\token.txt the code is
// written to dev\cmd.lua (which the game's Lua tick runs), and every new byte of dev\out.log is streamed
// back until the client closes. One client at a time.
static int g_conPort; static HANDLE g_conThread;
static int rd(SOCKET s, char* b, int n) { int g = 0; while (g < n) { int k = recv(s, b + g, n - g, 0); if (k <= 0) return 0; g += k; } return 1; }
static long long fsize(const char* p) { WIN32_FILE_ATTRIBUTE_DATA d; if (!GetFileAttributesExA(p, GetFileExInfoStandard, &d)) return 0; return ((long long)d.nFileSizeHigh << 32) | d.nFileSizeLow; }
static DWORD WINAPI con_thread(LPVOID x) {
    WSADATA w; if (WSAStartup(MAKEWORD(2, 2), &w)) return 0;
    SOCKET ls = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    struct sockaddr_in a; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons((u_short)g_conPort); a.sin_addr.s_addr = htonl(INADDR_ANY);
    if (ls == INVALID_SOCKET || bind(ls, (struct sockaddr*)&a, sizeof a) || listen(ls, 2)) return 0;
    static char buf[1 << 20]; char tok[128], want[128], pOut[MAX_PATH], pCmd[MAX_PATH], pTmp[MAX_PATH], pTok[MAX_PATH];
    path(pOut, "out.log"); path(pCmd, "cmd.lua"); path(pTmp, "cmd.net.tmp"); path(pTok, "token.txt");
    for (;;) {
        SOCKET c = accept(ls, NULL, NULL); if (c == INVALID_SOCKET) { Sleep(100); continue; }
        unsigned int len = 0;
        if (rd(c, (char*)&len, 4) && len > 0 && len < sizeof buf - 1 && rd(c, buf, (int)len)) {
            buf[len] = 0; char* nl = strchr(buf, '\n'); want[0] = 0;
            FILE* ft = fopen(pTok, "rb"); if (ft) { if (!fgets(want, sizeof want, ft)) want[0] = 0; fclose(ft); }
            want[strcspn(want, "\r\n")] = 0;
            if (nl && want[0] && (size_t)(nl - buf) < sizeof tok) {
                memcpy(tok, buf, nl - buf); tok[nl - buf] = 0; tok[strcspn(tok, "\r\n")] = 0;
                if (strcmp(tok, want) == 0) {
                    long long pos = fsize(pOut);
                    FILE* f = fopen(pTmp, "wb");
                    if (f) { fwrite(nl + 1, 1, len - (nl + 1 - buf), f); fclose(f); MoveFileExA(pTmp, pCmd, MOVEFILE_REPLACE_EXISTING); }
                    u_long nb = 1; ioctlsocket(c, FIONBIO, &nb);
                    for (;;) {
                        char probe; int k = recv(c, &probe, 1, 0);
                        if (k == 0 || (k < 0 && WSAGetLastError() != WSAEWOULDBLOCK)) break;
                        long long sz = fsize(pOut);
                        if (sz > pos) {
                            FILE* fo = fopen(pOut, "rb"); int ok = 1;
                            if (fo) { _fseeki64(fo, pos, SEEK_SET); size_t n;
                                while (ok && (n = fread(buf, 1, 65536, fo)) > 0) { size_t s2 = 0; pos += n;
                                    while (s2 < n) { int q = send(c, buf + s2, (int)(n - s2), 0); if (q > 0) s2 += q; else if (WSAGetLastError() == WSAEWOULDBLOCK) Sleep(2); else { ok = 0; break; } } }
                                fclose(fo); }
                            if (!ok) break;
                        }
                        Sleep(50);
                    }
                }
            }
        }
        closesocket(c);
    }
}
__declspec(dllexport) int mpz_console(void* L) {
    long long r = 0;
    __try {
        unsigned char* tv = arg(L, 1); int port = 0;
        if (tv) { int tt = *(int*)(tv + 16) & 0x3F; if (tt == 0x13) port = (int)*(long long*)tv; else if (tt == 0x03) port = (int)*(float*)tv; }
        if (!g_conThread && port > 0) { g_conPort = port; g_conThread = CreateThread(NULL, 0, con_thread, NULL, 0, NULL); }
        r = g_conThread ? 1 : 0;
        return ret_int(L, r);
    } __except (1) { return 0; }
}
