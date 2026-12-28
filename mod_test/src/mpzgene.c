// The genes and the age of a living animal, which the game's own functions show and do not let anybody set. Part of mpzoo.dll (included by mpzoo.c).
// Written by GMoon777 (https://github.com/dkdknight/MPZoo/pull/6), taken into MPZoo's library.
// An animal of another player's zoo is made here by the game itself, then gets that animal's own genes and age (dev/twin.lua). Nothing of the
// game's program is touched, only the values of that one animal, after everything known about it was found around them.
//
// The values are looked for in the game's memory (its private read-write blocks), by a thread of low priority, and
// what is found is only believed when everything known about that animal stands around it (real game, 26/12/2026, 16 animals of 5 species):
//   the record     float pattern, float colour, 4 bytes, then the 72 genes (one byte each, 0 to 3 for A to D: size, longevity, a dozen without
//                  a name, fertility, immunity, another dozen), and at +204 from the first gene the age in seconds, as a float
//   the animal     the 72 genes, at +122 the number of its entity, at +174 its age in seconds, as a float, which goes on while it lives
// An animal of an exhibit has the record only, the same (real game, 28/12/2026, 3 animals): its colour is all the game shows of its looks, and what
// it has left to live, in seconds, stands right after its age.
// The game keeps old copies of both, and all living animals move to another place when one is made or removed. mpz_gene_put reads each place again, and
// writes only if a record and the animal that is as old as the game says right now are still there.
#include <emmintrin.h>

#define JOBS 5
#define HITS 8
#define GENES 72
#define AGE 204
#define ENT 122
#define LIVE 174
#define GBLOCK (1 << 20)
#define EDGE 256
typedef struct { int ex, off; unsigned key, id, pat, col; unsigned pats[HITS]; float left[HITS]; unsigned char g[GENES]; int nA, nB; unsigned char *a[HITS], *b[HITS]; unsigned char ga[HITS][GENES], gb[HITS][GENES]; float age[HITS], live[HITS]; } job;
static job g_job[JOBS]; static int g_jobs;
static volatile LONG g_geneState;          // 0 nothing asked, 1 looking, 2 done
static double g_geneMb; static DWORD g_geneMs;
static unsigned char g_geneBuf[GBLOCK + 2 * EDGE + 16];   // (part of the library's image: never searched itself)
static char g_geneTxt[JOBS * 700 + 64];

static int peek(const void* at, void* to, size_t n) { SIZE_T r = 0; return ReadProcessMemory(GetCurrentProcess(), at, to, n, &r) && r == n; }   // (a block may be gone by now)
static int poke(void* at, const void* from, size_t n) { SIZE_T r = 0; return WriteProcessMemory(GetCurrentProcess(), at, from, n, &r) && r == n; }
// the four groups with a name: what the game's own function shows
static int geneSame(const unsigned char* x, const unsigned char* g) { return !memcmp(x, g, 24) && !memcmp(x + 36, g + 36, 24); }
static int upTo3(const unsigned char* x) { int i; for (i = 0; i < GENES; i++) if (x[i] > 3) return 0; return 1; }

static void geneLook(const unsigned char* p, unsigned char* real) {   // p: a value of 4 bytes that stands in a job, with EDGE bytes readable on both sides
    unsigned v = *(const unsigned*)p; int j;
    for (j = 0; j < g_jobs; j++) {
        job* J = &g_job[j];
        if (J->ex) {   // (only the record; q: its first gene)
            int d = J->col ? 8 : -J->off; const unsigned char* q = p + d;
            if (J->key && v == J->key && J->nA < HITS && *(const unsigned*)(q - 8) == J->col && geneSame(q, J->g) && upTo3(q)) {
                float age = *(const float*)(q + AGE), left = *(const float*)(q + AGE + 4);
                if (age >= 0 && age < 1e7f && left > -1e7f && left < 1e8f) { memcpy(J->ga[J->nA], q, GENES); J->age[J->nA] = age; J->left[J->nA] = left; J->pats[J->nA] = *(const unsigned*)(q - 12); J->a[J->nA++] = real + d; }
            }
            continue;
        }
        if (v == J->pat && *(const unsigned*)(p + 4) == J->col && geneSame(p + 12, J->g) && upTo3(p + 12) && J->nA < HITS) {
            float age = *(const float*)(p + 12 + AGE);
            if (age >= 0 && age < 1e7f) { memcpy(J->ga[J->nA], p + 12, GENES); J->age[J->nA] = age; J->a[J->nA++] = real + 12; }
        }
        if (v == J->id && geneSame(p - ENT, J->g) && J->nB < HITS) { memcpy(J->gb[J->nB], p - ENT, GENES); J->live[J->nB] = *(const float*)(p - ENT + LIVE); J->b[J->nB++] = real - ENT; }
    }
}
static DWORD WINAPI geneScan(LPVOID unused) {
    MEMORY_BASIC_INFORMATION mi; unsigned char *at = NULL; DWORD t0 = GetTickCount(); int j, nk = 0; __m128i key[2 * JOBS]; double bytes = 0;
    unsigned char* w = (unsigned char*)(((size_t)g_geneBuf + 15) & ~(size_t)15);
    for (j = 0; j < g_jobs; j++) if (!g_job[j].ex || g_job[j].key) { key[nk++] = _mm_set1_epi32((int)(g_job[j].ex ? g_job[j].key : g_job[j].pat)); key[nk++] = _mm_set1_epi32((int)(g_job[j].ex ? g_job[j].key : g_job[j].id)); }
    while (VirtualQuery(at, &mi, sizeof mi)) {
        unsigned char *b = (unsigned char*)mi.BaseAddress, *e = b + mi.RegionSize, *p;
        if (mi.State == MEM_COMMIT && mi.Type == MEM_PRIVATE && (mi.Protect & 0xFF) == PAGE_READWRITE && !(mi.Protect & (PAGE_GUARD | PAGE_NOCACHE | PAGE_WRITECOMBINE)))
            for (p = b; p < e; p += GBLOCK) {
                size_t n = (size_t)(e - p) < GBLOCK ? (size_t)(e - p) : GBLOCK, before = p > b ? EDGE : 0, after = (size_t)(e - p) - n < EDGE ? (size_t)(e - p) - n : EDGE, i;
                memset(w, 0, EDGE);
                if (!peek(p - before, w + EDGE - before, before + n + after)) continue;
                memset(w + EDGE + n + after, 0, EDGE - after);
                bytes += (double)n;
                for (i = 0; i + 16 <= n; i += 16) {
                    __m128i x = _mm_load_si128((const __m128i*)(w + EDGE + i)), y = _mm_setzero_si128(); int k, m;
                    for (k = 0; k < nk; k++) y = _mm_or_si128(y, _mm_cmpeq_epi32(x, key[k]));
                    m = _mm_movemask_epi8(y);
                    if (m) for (k = 0; k < 4; k++) if (m >> (4 * k) & 1) geneLook(w + EDGE + i + 4 * k, p + i + 4 * k);
                }
            }
        if (e <= at) break;
        at = e;
    }
    memset(g_geneBuf, 0, sizeof g_geneBuf);
    g_geneMb = bytes / 1048576; g_geneMs = GetTickCount() - t0;
    InterlockedExchange(&g_geneState, 2);
    return 0;
}
static int hexval(int c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; }
static int genes(const char* s, unsigned char* g) { int i; for (i = 0; i < GENES; i++) { if (s[i] < '0' || s[i] > '3') return 0; g[i] = (unsigned char)(s[i] - '0'); } return 1; }

// mpz_gene_find("entity,pattern,colour,72 genes;...") -> 1 looking, 0 not now or not understood. Numbers in hexadecimal, 8 digits (the floats by their
// bits); genes as digits 0 to 3 (those without a name are not compared). At most JOBS animals at a time. Pattern ffffffff: an animal of an exhibit.
__declspec(dllexport) int mpz_gene_find(void* L) {
    size_t n = 0, i; const char* s = str(arg(L, 1), &n); int m = 0, k; HANDLE h;
    const size_t one = 27 + GENES + 1;
    if (InterlockedCompareExchange(&g_geneState, 0, 0) == 1 || !s || !n || n % one || n / one > JOBS) return ret_int(L, 0);
    memset(g_job, 0, sizeof g_job);
    for (i = 0; i < n; i += one, m++) {
        unsigned v[3] = { 0, 0, 0 };
        for (k = 0; k < 27; k++) { int x = hexval(s[i + k]); if (k % 9 == 8) { if (s[i + k] != ',') return ret_int(L, 0); } else if (x < 0) return ret_int(L, 0); else v[k / 9] = v[k / 9] << 4 | (unsigned)x; }
        if (!v[0] || !genes(s + i + 27, g_job[m].g) || s[i + one - 1] != ';') return ret_int(L, 0);
        g_job[m].id = v[0]; g_job[m].pat = v[1]; g_job[m].col = v[2]; g_job[m].ex = v[1] == 0xFFFFFFFF;
        // (a colour of 0 is everywhere: four of its genes that are not all 0 are looked for then. None: this one is not looked for, the others are)
        g_job[m].key = v[2];
        for (k = 0; k < 60 && !g_job[m].key; k += 4) if (k < 24 || k >= 36) { memcpy(&g_job[m].key, g_job[m].g + k, 4); g_job[m].off = k; }
    }
    g_jobs = m; InterlockedExchange(&g_geneState, 1);
    h = CreateThread(NULL, 0, geneScan, NULL, 0, NULL);
    if (!h) { InterlockedExchange(&g_geneState, 0); return ret_int(L, 0); }
    SetThreadPriority(h, THREAD_PRIORITY_BELOW_NORMAL); CloseHandle(h);
    return ret_int(L, 1);
}
// mpz_gene_state() -> 0, 1 looking, 2 done
__declspec(dllexport) int mpz_gene_state(void* L) { return ret_int(L, InterlockedCompareExchange(&g_geneState, 0, 0)); }
// mpz_gene_text() -> length of "entity,records,animals,72 genes of the record,age,72 genes of the animal;...megabytes,milliseconds", read with
// mpz_gene_word(i), 8 bytes at a time. For an animal of an exhibit, as many animals as records, and 12 bytes instead of the 72 last genes: its
// pattern, the age it will reach in seconds, its colour (three floats as they stand in memory). Of several records (the game keeps old copies) the one with the greatest age speaks,
// and so for the animals.
__declspec(dllexport) int mpz_gene_text(void* L) {
    char* o = g_geneTxt; int j, i; g_geneTxt[0] = 0;
    if (InterlockedCompareExchange(&g_geneState, 0, 0) == 2) {
        for (j = 0; j < g_jobs; j++) {
            job* J = &g_job[j]; int a = 0, b = 0;
            for (i = 1; i < J->nA; i++) if (J->age[i] > J->age[a]) a = i;
            for (i = 1; i < J->nB; i++) if (J->live[i] > J->live[b]) b = i;
            o += sprintf(o, "%08x,%d,%d,", J->id, J->nA, J->ex ? J->nA : J->nB);
            if (J->nA) for (i = 0; i < GENES; i++) *o++ = (char)('0' + J->ga[a][i]);
            o += sprintf(o, ",%.1f,", J->nA ? J->age[a] : -1.0f);
            if (J->nB) for (i = 0; i < GENES; i++) { unsigned char c = J->gb[b][i]; o += sprintf(o, "%02x", c); }
            if (J->ex && J->nA) { float all = J->age[a] + J->left[a]; unsigned char c[12]; memcpy(c, &J->pats[a], 4); memcpy(c + 4, &all, 4); memcpy(c + 8, &J->col, 4); for (i = 0; i < 12; i++) o += sprintf(o, "%02x", c[i]); }
            *o++ = ';';
        }
        sprintf(o, "%.0f,%lu", g_geneMb, (unsigned long)g_geneMs);
    }
    return ret_int(L, (long long)strlen(g_geneTxt));
}
__declspec(dllexport) int mpz_gene_word(void* L) {
    long long i = num(arg(L, 1), 0), v = 0; size_t n = strlen(g_geneTxt);
    if (i >= 0 && (size_t)(i * 8) < n) { size_t k = n - (size_t)i * 8; if (k > 8) k = 8; memcpy(&v, g_geneTxt + i * 8, k); }
    return ret_int(L, v);
}
// mpz_gene_put(i, genes, age, tail, age now, look): what the last search found for its animal number i (from 0) gets these 72 genes and this age in seconds (below 0: left as it
// is); tail: the last 12 values of the living animal, 24 hexadecimal digits, or ""; age now: what
// the game says it is, in seconds; look: pattern and colour shown now, 16 hexadecimal digits, for the record, which keeps the first ones, or "". -> 100 * records + animals written, 0 when it is not the same animal any more.
__declspec(dllexport) int mpz_gene_put(void* L) {
    size_t n = 0, nt = 0, nk = 0; const char *s = str(arg(L, 2), &n), *t = str(arg(L, 4), &nt), *k = str(arg(L, 6), &nk); unsigned look2[2] = { 0, 0 }; long long j = num(arg(L, 1), -1), age = num(arg(L, 3), -1), cur = num(arg(L, 5), -1); int inA[HITS], inB[HITS]; unsigned char g[GENES], tail[12], x[AGE + 32]; int i, a = 0, b = 0;
    job* J;
    if (InterlockedCompareExchange(&g_geneState, 0, 0) != 2 || j < 0 || j >= g_jobs || !s || n != GENES || !genes(s, g)) return ret_int(L, 0);
    J = &g_job[j];
    if (t && nt == 24) for (i = 0; i < 12; i++) { int p = hexval(t[2 * i]), q = hexval(t[2 * i + 1]); if (p < 0 || q < 0) return ret_int(L, 0); tail[i] = (unsigned char)(p << 4 | q); }
    if (k && nk == 16) for (i = 0; i < 16; i++) { int p = hexval(k[i]); if (p < 0) return ret_int(L, 0); look2[i / 8] = look2[i / 8] << 4 | (unsigned)p; }
    if (J->ex) {   // tail: the 12 bytes mpz_gene_text gives for it. The record as old as the game says must still be there; its old copies are left alone
        float all = 0, f = (float)age, left, pat = 0, colour = 0; unsigned col = 0;
        if (nt != 24 || age < 0) return ret_int(L, 0);
        memcpy(&pat, tail, 4); memcpy(&all, tail + 4, 4); memcpy(&col, tail + 8, 4); memcpy(&colour, tail + 8, 4); left = all - f;
        if (!(all > 0 && all < 1e8f) || !(pat > -1e6f && pat < 1e6f) || !(colour > -1e6f && colour < 1e6f)) return ret_int(L, 0);   // (it comes from another player)
        if (left < 1) left = 1;
        for (i = 0; i < J->nA; i++) {
            float o = -1;
            if (!peek(J->a[i] - 12, x, 12 + AGE + 8) || *(unsigned*)(x + 4) != J->col || !geneSame(x + 12, J->g)) continue;
            memcpy(&o, x + 12 + AGE, 4);
            if (!(o > (float)cur - 5 && o < (float)cur + 5)) continue;
            if (poke(J->a[i], g, GENES)) { poke(J->a[i] + AGE, &f, 4); poke(J->a[i] + AGE + 4, &left, 4); poke(J->a[i] - 12, tail, 4); poke(J->a[i] - 8, &col, 4); a++; }
        }
        return ret_int(L, 101 * a);
    }
    if (!J->nA || !J->nB) return ret_int(L, 0);
    for (i = 0; i < J->nA; i++) {
        inA[i] = peek(J->a[i] - 12, x, 12 + AGE + 4) && *(unsigned*)x == J->pat && *(unsigned*)(x + 4) == J->col && geneSame(x + 12, J->g);
        a += inA[i];
    }
    for (i = 0; i < J->nB; i++) {
        float f = -1; inB[i] = peek(J->b[i], x, LIVE + 4) && *(unsigned*)(x + ENT) == J->id && geneSame(x, J->g);
        memcpy(&f, x + LIVE, 4);
        if (inB[i] && !(f > (float)cur - 5 && f < (float)cur + 5)) inB[i] = 0;
        b += inB[i];
    }
    if (!a || !b) return ret_int(L, 0);   // (both or none: with one of them changed the other would never be found again)
    a = b = 0;
    for (i = 0; i < J->nA; i++) if (inA[i] && poke(J->a[i], g, GENES)) { float f = (float)age; if (age >= 0) poke(J->a[i] + AGE, &f, 4); if (k && nk == 16) poke(J->a[i] - 12, look2, 8); a++; }
    for (i = 0; i < J->nB; i++) if (inB[i] && poke(J->b[i], g, GENES - 12)) {
        float f = (float)age;
        if (t && nt == 24) poke(J->b[i] + GENES - 12, tail, 12);
        if (age >= 0) poke(J->b[i] + LIVE, &f, 4);
        b++;
    }
    return ret_int(L, 100 * a + b);
}
