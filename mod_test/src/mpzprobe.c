// Test probe for the PZ2 co-op mod study: proves a content pack's Lua can load a native DLL.
// It only appends lines to a log file next to the DLL. It does not touch game code.
#include <windows.h>
#include <stdio.h>
static char g_log[MAX_PATH];
static void logf_(const char* fmt, ...) {
    FILE* f = fopen(g_log, "a"); if (!f) return;
    SYSTEMTIME t; GetLocalTime(&t);
    fprintf(f, "%02d:%02d:%02d.%03d pid=%lu tid=%lu ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds, GetCurrentProcessId(), GetCurrentThreadId());
    va_list a; va_start(a, fmt); vfprintf(f, fmt, a); va_end(a); fputc('\n', f); fclose(f);
}
BOOL WINAPI DllMain(HINSTANCE h, DWORD r, LPVOID p) {
    if (r == DLL_PROCESS_ATTACH) {
        GetModuleFileNameA(h, g_log, MAX_PATH);
        char* s = strrchr(g_log, '\\'); if (s) strcpy(s + 1, "probe.log");
        logf_("DLL loaded");
    }
    return TRUE;
}
#define MARK(n) __declspec(dllexport) int mark_##n(void* L) { logf_("mark %d L=%p", n, L); return 0; }
MARK(0) MARK(1) MARK(2) MARK(3) MARK(4) MARK(5) MARK(6) MARK(7) MARK(8) MARK(9)
MARK(10) MARK(11) MARK(12) MARK(13) MARK(14) MARK(15) MARK(16) MARK(17) MARK(18) MARK(19)
MARK(20) MARK(21) MARK(22) MARK(23) MARK(24) MARK(25) MARK(26) MARK(27) MARK(28) MARK(29)

// ---- stage 2: inspect the lua_State layout (read-only) and try returning integers ----
static void hexdump(const char* tag, const unsigned char* p, int n) {
    char line[4096]; int o = 0;
    __try { for (int i = 0; i < n && o < 4000; i++) o += sprintf(line + o, "%02x%s", p[i], (i % 8 == 7) ? " " : ""); }
    __except (1) { o += sprintf(line + o, "<fault>"); }
    logf_("%s @%p: %s", tag, p, line);
}
__declspec(dllexport) int mpz_peek(void* L) {
    unsigned char* l = (unsigned char*)L;
    hexdump("L", l, 0xC0);
    __try {
        unsigned char* top = *(unsigned char**)(l + 0x10);
        unsigned char* ci = *(unsigned char**)(l + 0x20);
        hexdump("ci", ci, 0x50);
        unsigned char* func = *(unsigned char**)(ci);
        logf_("top=%p func=%p nslots=%lld", top, func, (long long)(top - func) / 16);
        hexdump("stack(func..)", func, 16 * 8);
        for (int i = 1; i < 8; i++) {
            unsigned char* tv = func + 16 * i; if (tv >= top) break;
            int tt = *(int*)(tv + 8);
            if ((tt & 0x0F) == 4) { unsigned char* ts = *(unsigned char**)tv; hexdump("  TString", ts, 0x30); }
        }
    } __except (1) { logf_("fault in peek"); }
    return 0;
}
// returns 3 integers by writing TValues at L->top (assumes stock 5.3 layout: TValue 16 bytes, LUA_TNUMINT = 0x13)
__declspec(dllexport) int mpz_ret3(void* L) {
    unsigned char* l = (unsigned char*)L;
    __try {
        unsigned char** ptop = (unsigned char**)(l + 0x10);
        long long vals[3] = { 0x1122334455667788LL, 42, -7 };
        for (int i = 0; i < 3; i++) { *(long long*)(*ptop) = vals[i]; *(int*)(*ptop + 8) = 0x13; *ptop += 16; }
        return 3;
    } __except (1) { logf_("fault in ret3"); return 0; }
}
