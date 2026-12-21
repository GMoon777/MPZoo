// MPZoo native library: log, network link, file transfer. Loaded by the game's own Lua through package.loadlib.
// It does not patch or hook any game code. Lua arguments are read straight from the Lua stack
// (Frontier Lua 5.3: TValue = 16-byte value + type tag, 24 bytes). Strings cannot be created from here, so text goes
// back to Lua as 64-bit integers (mpz_*_word) and is rebuilt there with string.pack.
//
// Folders: the library sits either in the game folder (release: data in <game>\MPZoo\) or in the development folder
// (data in <dll folder>\dev\). The data folder holds the Lua files, out.log and config.lua.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#pragma comment(lib, "ws2_32.lib")
#include <stdio.h>
#include <string.h>

#define TV 24
#define BUFSZ (4 << 20)
#define CHUNK 60000
#define FILE_MARK 0x01          // first byte of a frame that carries file bytes (never shown to Lua)

static char g_dir[MAX_PATH * 3];   // data folder, UTF-8, ends with a backslash
static char g_exe[MAX_PATH * 3];   // folder of the game executable, UTF-8, ends with a backslash
static CRITICAL_SECTION g_cs; static int g_init;
static SOCKET g_listen = INVALID_SOCKET, g_peer = INVALID_SOCKET;
static unsigned char* g_in; static int g_inLen;
static unsigned char* g_frame; static int g_frameLen;
static HANDLE g_tx = INVALID_HANDLE_VALUE, g_rx = INVALID_HANDLE_VALUE;
static long long g_txLeft, g_txSize, g_rxGot;

static HANDLE open_utf8(const char* p, int write) {
    wchar_t w[MAX_PATH * 2]; if (!MultiByteToWideChar(CP_UTF8, 0, p, -1, w, MAX_PATH * 2)) return INVALID_HANDLE_VALUE;
    return write ? CreateFileW(w, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL)
                 : CreateFileW(w, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
}
BOOL WINAPI DllMain(HINSTANCE h, DWORD r, LPVOID p) {
    if (r == DLL_PROCESS_ATTACH) {
        wchar_t w[MAX_PATH]; GetModuleFileNameW(h, w, MAX_PATH); wchar_t* s = wcsrchr(w, L'\\'); if (s) s[1] = 0;
        wchar_t d[MAX_PATH + 16]; wcscpy(d, w); wcscat(d, L"MPZoo\\");
        DWORD a = GetFileAttributesW(d);
        if (a == INVALID_FILE_ATTRIBUTES || !(a & FILE_ATTRIBUTE_DIRECTORY)) { wcscpy(d, w); wcscat(d, L"dev\\"); }
        WideCharToMultiByte(CP_UTF8, 0, d, -1, g_dir, sizeof g_dir, NULL, NULL);
        {   // the log of the previous runs is kept once it is over 4 MB (out.old.log), so that out.log never grows without end
            wchar_t lg[MAX_PATH + 32], lo[MAX_PATH + 32]; wcscpy(lg, d); wcscat(lg, L"out.log"); wcscpy(lo, d); wcscat(lo, L"out.old.log");
            WIN32_FILE_ATTRIBUTE_DATA fa;
            if (GetFileAttributesExW(lg, GetFileExInfoStandard, &fa) && (fa.nFileSizeHigh || fa.nFileSizeLow > 4u * 1024 * 1024))
                MoveFileExW(lg, lo, MOVEFILE_REPLACE_EXISTING);
        }
        wchar_t e[MAX_PATH]; GetModuleFileNameW(NULL, e, MAX_PATH); s = wcsrchr(e, L'\\'); if (s) s[1] = 0;
        WideCharToMultiByte(CP_UTF8, 0, e, -1, g_exe, sizeof g_exe, NULL, NULL);
        InitializeCriticalSection(&g_cs); WSADATA ws; g_init = WSAStartup(MAKEWORD(2, 2), &ws) == 0;
        g_in = (unsigned char*)VirtualAlloc(NULL, BUFSZ, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        g_frame = (unsigned char*)VirtualAlloc(NULL, BUFSZ + 16, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    }
    return TRUE;
}
static void path(char* out, const char* name) { sprintf(out, "%s%s", g_dir, name); }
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
static int arg_path(void* L, int i, char* out, size_t cap) {   // copies a Lua string argument, 0 if absent / too long
    size_t n = 0; const char* s = str(arg(L, i), &n); if (!s || n == 0 || n >= cap) return 0;
    memcpy(out, s, n); out[n] = 0; return 1;
}

// ---------------------------------------------------------------- log, folder, development console
// mpz_log(s): append s to out.log
__declspec(dllexport) int mpz_log(void* L) {
    __try {
        size_t n = 0; const char* s = str(arg(L, 1), &n);
        char p[MAX_PATH * 3]; path(p, "out.log"); HANDLE f = INVALID_HANDLE_VALUE;
        wchar_t w[MAX_PATH * 2]; MultiByteToWideChar(CP_UTF8, 0, p, -1, w, MAX_PATH * 2);
        f = CreateFileW(w, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        if (f == INVALID_HANDLE_VALUE) return 0;
        SYSTEMTIME t; GetLocalTime(&t); char h[32]; DWORD wr;
        int k = sprintf(h, "[%02d:%02d:%02d.%03d] ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
        WriteFile(f, h, k, &wr, NULL);
        if (s) WriteFile(f, s, (DWORD)n, &wr, NULL); else WriteFile(f, "<non-string>", 12, &wr, NULL);
        WriteFile(f, "\n", 1, &wr, NULL); CloseHandle(f);
    } __except (1) {}
    return 0;
}
// mpz_dir_len(kind) / mpz_dir_word(i, kind): a folder as text, 8 bytes per word. kind 0 = data folder, 1 = game folder
__declspec(dllexport) int mpz_dir_len(void* L) { __try { return ret_int(L, (long long)strlen(num(arg(L, 1), 0) == 1 ? g_exe : g_dir)); } __except (1) { return 0; } }
__declspec(dllexport) int mpz_dir_word(void* L) {
    __try { long long i = num(arg(L, 1), 0), v = 0; const char* d = num(arg(L, 2), 0) == 1 ? g_exe : g_dir; size_t n = strlen(d);
        if (i >= 0 && (size_t)(i * 8) < n) { size_t k = n - i * 8; if (k > 8) k = 8; memcpy(&v, d + i * 8, k); }
        return ret_int(L, v); } __except (1) { return 0; }
}
// mpz_mkdir(path) -> 1 if the folder exists afterwards
__declspec(dllexport) int mpz_mkdir(void* L) {
    __try { char p[MAX_PATH * 3]; wchar_t w[MAX_PATH * 2]; long long r = 0;
        if (arg_path(L, 1, p, sizeof p) && MultiByteToWideChar(CP_UTF8, 0, p, -1, w, MAX_PATH * 2)) {
            CreateDirectoryW(w, NULL); DWORD a = GetFileAttributesW(w); r = a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY); }
        return ret_int(L, r); } __except (1) { return 0; }
}
// mpz_poll(): last-write time of cmd.lua (0 if missing)
__declspec(dllexport) int mpz_poll(void* L) {
    char p[MAX_PATH * 3]; path(p, "cmd.lua"); WIN32_FILE_ATTRIBUTE_DATA d; long long v = 0;
    wchar_t w[MAX_PATH * 2]; MultiByteToWideChar(CP_UTF8, 0, p, -1, w, MAX_PATH * 2);
    if (GetFileAttributesExW(w, GetFileExInfoStandard, &d)) v = ((long long)d.ftLastWriteTime.dwHighDateTime << 32) | d.ftLastWriteTime.dwLowDateTime;
    __try { return ret_int(L, v); } __except (1) { return 0; }
}
// mpz_tid(): current thread id
__declspec(dllexport) int mpz_tid(void* L) { __try { return ret_int(L, GetCurrentThreadId()); } __except (1) { return 0; } }
// mpz_exists(path): 1 if the file exists, and its size through mpz_fsize(path) (-1 if missing)
static long long fsize_utf8(const char* p) {
    wchar_t w[MAX_PATH * 2]; WIN32_FILE_ATTRIBUTE_DATA d;
    if (!MultiByteToWideChar(CP_UTF8, 0, p, -1, w, MAX_PATH * 2) || !GetFileAttributesExW(w, GetFileExInfoStandard, &d)) return -1;
    return ((long long)d.nFileSizeHigh << 32) | d.nFileSizeLow;
}
__declspec(dllexport) int mpz_fsize(void* L) {
    __try { char p[MAX_PATH * 3]; long long r = -1; if (arg_path(L, 1, p, sizeof p)) r = fsize_utf8(p); return ret_int(L, r); } __except (1) { return 0; }
}

// Development console: only started when token.txt exists in the data folder (never shipped in a release).
// A client sends one frame (4-byte length, then "token\nlua code"); with the right token the code is written to cmd.lua
// (which the Lua tick runs) and every new byte of out.log is streamed back until the client closes.
static int g_conPort; static HANDLE g_conThread;
static int rd(SOCKET s, char* b, int n) { int g = 0; while (g < n) { int k = recv(s, b + g, n - g, 0); if (k <= 0) return 0; g += k; } return 1; }
static DWORD WINAPI con_thread(LPVOID x) {
    SOCKET ls = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    struct sockaddr_in a; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons((u_short)g_conPort); a.sin_addr.s_addr = htonl(INADDR_ANY);
    if (ls == INVALID_SOCKET || bind(ls, (struct sockaddr*)&a, sizeof a) || listen(ls, 2)) return 0;
    static char buf[1 << 20]; char tok[128], want[128], pOut[MAX_PATH * 3], pCmd[MAX_PATH * 3], pTmp[MAX_PATH * 3], pTok[MAX_PATH * 3];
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
                    long long pos = fsize_utf8(pOut); if (pos < 0) pos = 0;
                    FILE* f = fopen(pTmp, "wb");
                    if (f) { fwrite(nl + 1, 1, len - (nl + 1 - buf), f); fclose(f); MoveFileExA(pTmp, pCmd, MOVEFILE_REPLACE_EXISTING); }
                    u_long nb = 1; ioctlsocket(c, FIONBIO, &nb);
                    for (;;) {
                        char probe; int k = recv(c, &probe, 1, 0);
                        if (k == 0 || (k < 0 && WSAGetLastError() != WSAEWOULDBLOCK)) break;
                        long long sz = fsize_utf8(pOut);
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
    __try {
        int port = (int)num(arg(L, 1), 0); char pTok[MAX_PATH * 3]; path(pTok, "token.txt");
        if (!g_conThread && port > 0 && g_init && fsize_utf8(pTok) > 0) { g_conPort = port; g_conThread = CreateThread(NULL, 0, con_thread, NULL, 0, NULL); }
        return ret_int(L, g_conThread ? 1 : 0);
    } __except (1) { return 0; }
}

// ---------------------------------------------------------------- network link: one TCP peer, length-prefixed frames
static void nonblock(SOCKET s) { u_long m = 1; ioctlsocket(s, FIONBIO, &m); int one = 1; setsockopt(s, IPPROTO_TCP, TCP_NODELAY, (char*)&one, sizeof one); }
static void close_files(void) {
    if (g_tx != INVALID_HANDLE_VALUE) CloseHandle(g_tx); g_tx = INVALID_HANDLE_VALUE; g_txLeft = 0;
    if (g_rx != INVALID_HANDLE_VALUE) CloseHandle(g_rx); g_rx = INVALID_HANDLE_VALUE;
}
static void drop_peer(void) { if (g_peer != INVALID_SOCKET) closesocket(g_peer); g_peer = INVALID_SOCKET; g_inLen = 0; close_files(); }
// sends one whole frame (blocks a little when the socket buffer is full); 0 = link lost
static int send_frame(const char* head, int nHead, const char* body, int nBody) {
    unsigned int len = (unsigned int)(nHead + nBody); char hdr[4]; memcpy(hdr, &len, 4);
    const char* parts[3] = { hdr, head, body }; int sizes[3] = { 4, nHead, nBody }; int tries = 0;
    for (int p = 0; p < 3; p++) {
        int sent = 0;
        while (sent < sizes[p]) {
            int k = send(g_peer, parts[p] + sent, sizes[p] - sent, 0);
            if (k > 0) sent += k;
            else if (WSAGetLastError() == WSAEWOULDBLOCK && tries++ < 5000) Sleep(1);
            else { drop_peer(); return 0; }
        }
    }
    return 1;
}
// mpz_net_listen(port) -> 1 ok / 0 failed. Listens on all interfaces.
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
// mpz_net_connect(host, port) -> 1 ok / 0 failed. host is an IPv4 address or a name. Waits at most 2 s.
__declspec(dllexport) int mpz_net_connect(void* L) {
    long long r = 0;
    __try {
        char host[256]; int port = (int)num(arg(L, 2), 0);
        if (!arg_path(L, 1, host, sizeof host)) host[0] = 0;
        EnterCriticalSection(&g_cs);
        if (g_init && host[0] && port > 0) {
            drop_peer();
            struct addrinfo hints, *res = NULL; memset(&hints, 0, sizeof hints); hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM;
            char sp[16]; sprintf(sp, "%d", port);
            if (getaddrinfo(host, sp, &hints, &res) == 0 && res) {
                SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
                if (s != INVALID_SOCKET) {
                    u_long m = 1; ioctlsocket(s, FIONBIO, &m);
                    connect(s, res->ai_addr, (int)res->ai_addrlen);
                    fd_set w; FD_ZERO(&w); FD_SET(s, &w); struct timeval tv = { 2, 0 };   // the game waits meanwhile: kept short (link.lua spaces the attempts out)
                    int err = 0, el = sizeof err;
                    if (select(0, NULL, &w, NULL, &tv) == 1 && getsockopt(s, SOL_SOCKET, SO_ERROR, (char*)&err, &el) == 0 && err == 0) { nonblock(s); g_peer = s; r = 1; }
                    else closesocket(s);
                }
                freeaddrinfo(res);
            }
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
        if (s && g_peer != INVALID_SOCKET && n < BUFSZ - 8 && !(n > 0 && (unsigned char)s[0] == FILE_MARK)) { if (send_frame(s, (int)n, NULL, 0)) r = (long long)n; }
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// pushes a part of the file being sent; ends with the text frame "FILE|END|<size>"
static void pump_file(void) {
    static char buf[CHUNK]; char mark = FILE_MARK;
    for (int i = 0; i < 6 && g_tx != INVALID_HANDLE_VALUE && g_peer != INVALID_SOCKET; i++) {
        DWORD got = 0;
        if (g_txLeft > 0 && ReadFile(g_tx, buf, CHUNK, &got, NULL) && got > 0) {
            if (!send_frame(&mark, 1, buf, (int)got)) return;
            g_txLeft -= got;
        } else {
            char end[64]; int k = sprintf(end, "FILE|END|%lld|%lld", g_txSize, g_txSize - g_txLeft);
            CloseHandle(g_tx); g_tx = INVALID_HANDLE_VALUE;
            send_frame(end, k, NULL, 0);
        }
    }
}
// mpz_net_poll() -> length of the next received text frame (readable with mpz_net_word), -1 if none, -2 if no peer.
// File frames are written to the file opened by mpz_file_recv and never shown to Lua.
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
            pump_file();
            for (int round = 0; round < 64 && g_peer != INVALID_SOCKET && r == -1; round++) {
                if (g_inLen < BUFSZ) {
                    int k = recv(g_peer, (char*)g_in + g_inLen, BUFSZ - g_inLen, 0);
                    if (k > 0) g_inLen += k;
                    else if (k == 0 || WSAGetLastError() != WSAEWOULDBLOCK) { drop_peer(); r = -2; break; }
                }
                if (g_inLen < 4) break;
                unsigned int len; memcpy(&len, g_in, 4);
                if (len >= BUFSZ - 4) { drop_peer(); r = -2; break; }
                if ((unsigned int)g_inLen < 4 + len) break;
                if (len > 0 && g_in[4] == FILE_MARK) {
                    DWORD wr = 0;
                    if (g_rx != INVALID_HANDLE_VALUE) { WriteFile(g_rx, g_in + 5, len - 1, &wr, NULL); g_rxGot += wr; }
                } else {
                    memset(g_frame, 0, ((len + 15) & ~7u) < BUFSZ ? ((len + 15) & ~7u) : BUFSZ); memcpy(g_frame, g_in + 4, len); g_frameLen = (int)len;
                    r = len;
                }
                memmove(g_in, g_in + 4 + len, g_inLen - 4 - len); g_inLen -= 4 + len;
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

// ---------------------------------------------------------------- file transfer over the link (save games)
// mpz_file_send(path) -> size, or -1. Sends "FILE|BEGIN|<size>", then the bytes a part at a time from mpz_net_poll,
// then "FILE|END|<size>|<sent>".
__declspec(dllexport) int mpz_file_send(void* L) {
    long long r = -1;
    __try {
        char p[MAX_PATH * 3];
        EnterCriticalSection(&g_cs);
        if (arg_path(L, 1, p, sizeof p) && g_peer != INVALID_SOCKET && g_tx == INVALID_HANDLE_VALUE) {
            HANDLE f = open_utf8(p, 0); LARGE_INTEGER sz;
            if (f != INVALID_HANDLE_VALUE && GetFileSizeEx(f, &sz)) {
                char b[64]; int k = sprintf(b, "FILE|BEGIN|%lld", sz.QuadPart);
                if (send_frame(b, k, NULL, 0)) { g_tx = f; g_txLeft = g_txSize = sz.QuadPart; r = sz.QuadPart; } else CloseHandle(f);
            } else if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
        }
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_file_recv(path) -> 1 if the file could be created: the file frames that follow go into it
__declspec(dllexport) int mpz_file_recv(void* L) {
    long long r = 0;
    __try {
        char p[MAX_PATH * 3];
        EnterCriticalSection(&g_cs);
        if (g_rx != INVALID_HANDLE_VALUE) { CloseHandle(g_rx); g_rx = INVALID_HANDLE_VALUE; }
        if (arg_path(L, 1, p, sizeof p)) { g_rx = open_utf8(p, 1); g_rxGot = 0; r = g_rx != INVALID_HANDLE_VALUE; }
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_file_done() -> bytes written; closes the received file
__declspec(dllexport) int mpz_file_done(void* L) {
    __try {
        EnterCriticalSection(&g_cs);
        if (g_rx != INVALID_HANDLE_VALUE) { CloseHandle(g_rx); g_rx = INVALID_HANDLE_VALUE; }
        long long r = g_rxGot;
        LeaveCriticalSection(&g_cs);
        return ret_int(L, r);
    } __except (1) { return 0; }
}
// mpz_file_progress() -> bytes still to send (0 when idle), or bytes received so far when receiving
__declspec(dllexport) int mpz_file_progress(void* L) {
    __try { return ret_int(L, g_tx != INVALID_HANDLE_VALUE ? g_txLeft : g_rxGot); } __except (1) { return 0; }
}
// mpz_file_copy(from, to) -> 1 ok. Plain local copy (used to put a received save in the game's save folder).
__declspec(dllexport) int mpz_file_copy(void* L) {
    long long r = 0;
    __try {
        char a[MAX_PATH * 3], b[MAX_PATH * 3]; wchar_t wa[MAX_PATH * 2], wb[MAX_PATH * 2];
        if (arg_path(L, 1, a, sizeof a) && arg_path(L, 2, b, sizeof b) && MultiByteToWideChar(CP_UTF8, 0, a, -1, wa, MAX_PATH * 2) && MultiByteToWideChar(CP_UTF8, 0, b, -1, wb, MAX_PATH * 2))
            r = CopyFileW(wa, wb, FALSE) ? 1 : 0;
        return ret_int(L, r);
    } __except (1) { return 0; }
}

// ---------------------------------------------------------------- small texts for the menu
#pragma comment(lib, "user32.lib")
static char g_txt[1024];
// mpz_text(kind) -> length of the text now held. kind 2: the clipboard's text (start of its first line, printable ASCII only,
// 255 characters at most; read only when the player opens the multiplayer menu, to offer the host's address without typing),
// kind 3: this PC's IPv4 addresses, comma separated. Read with mpz_text_word(i), 8 bytes per word.
__declspec(dllexport) int mpz_text(void* L) {
    __try {
        long long k = num(arg(L, 1), 0); g_txt[0] = 0;
        if (k == 2) {
            if (OpenClipboard(NULL)) {
                HANDLE h = GetClipboardData(CF_UNICODETEXT);
                if (h) { const wchar_t* w = (const wchar_t*)GlobalLock(h);
                    if (w) { int n = 0; while (*w == L' ' || *w == L'\t') w++;
                        for (; *w >= 0x20 && *w < 0x7f && n < 255; w++) g_txt[n++] = (char)*w;
                        g_txt[n] = 0; GlobalUnlock(h); } }
                CloseClipboard();
            }
        } else if (k == 3) {
            char hn[256];
            if (g_init && gethostname(hn, sizeof hn) == 0) {
                struct addrinfo hints, *res = NULL, *p; memset(&hints, 0, sizeof hints); hints.ai_family = AF_INET; hints.ai_socktype = SOCK_STREAM;
                if (getaddrinfo(hn, NULL, &hints, &res) == 0) {
                    for (p = res; p; p = p->ai_next) {
                        unsigned char* b = (unsigned char*)&((struct sockaddr_in*)p->ai_addr)->sin_addr; char a[32];
                        sprintf(a, "%u.%u.%u.%u", b[0], b[1], b[2], b[3]);
                        if (strlen(g_txt) + strlen(a) + 2 < sizeof g_txt) { if (g_txt[0]) strcat(g_txt, ","); strcat(g_txt, a); }
                    }
                    freeaddrinfo(res);
                }
            }
        }
        return ret_int(L, (long long)strlen(g_txt));
    } __except (1) { return 0; }
}
__declspec(dllexport) int mpz_text_word(void* L) {
    __try { long long i = num(arg(L, 1), 0), v = 0; size_t n = strlen(g_txt);
        if (i >= 0 && (size_t)(i * 8) < n) { size_t k = n - i * 8; if (k > 8) k = 8; memcpy(&v, g_txt + i * 8, k); }
        return ret_int(L, v); } __except (1) { return 0; }
}
// mpz_file_write(name, text) -> 1 written. A small text file of the data folder (a bare file name, no folder).
__declspec(dllexport) int mpz_file_write(void* L) {
    __try {
        char name[128], p[MAX_PATH * 3]; long long r = 0; size_t n = 0; const char* t = str(arg(L, 2), &n);
        if (arg_path(L, 1, name, sizeof name) && t && n < 65536 && !strpbrk(name, "\\/:")) {
            path(p, name); HANDLE h = open_utf8(p, 1);
            if (h != INVALID_HANDLE_VALUE) { DWORD w = 0; r = WriteFile(h, t, (DWORD)n, &w, NULL) && w == n; CloseHandle(h); }
        }
        return ret_int(L, r);
    } __except (1) { return 0; }
}
