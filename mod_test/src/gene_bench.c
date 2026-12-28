// The search and the writing of genes (mpzgene.c), tried on records of its own memory, without the game: built and run by gene_test.py.
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
typedef struct { const char* s; long long n; } val;
static val g_v[8]; static long long g_r;
static void* arg(void* L, int i) { return &g_v[i]; }
static const char* str(void* t, size_t* n) { val* v = (val*)t; *n = v->s ? strlen(v->s) : 0; return v->s; }
static long long num(void* t, long long def) { return ((val*)t)->n; }
static int ret_int(void* L, long long v) { g_r = v; return 1; }
#include "mpzgene.c"
static int g_ok, g_n;
static void check(const char* s, int b) { g_n++; g_ok += b; printf("%s %s\n", b ? "PASS" : "FAIL", s); fflush(stdout); }
static unsigned bits(float f) { unsigned u; memcpy(&u, &f, 4); return u; }
static unsigned char* rec(float pat, float col, const char* g, float age, float left) {   // an animal of an exhibit
    unsigned char* p = (unsigned char*)calloc(1, 512); int i; float one = 1;
    memcpy(p + 32, &pat, 4); memcpy(p + 36, &col, 4); memcpy(p + 40, &one, 4);
    for (i = 0; i < GENES; i++) p[44 + i] = (unsigned char)(g[i] - '0');
    memcpy(p + 44 + AGE, &age, 4); memcpy(p + 48 + AGE, &left, 4); return p;
}
static float at(unsigned char* p, int n) { float f; memcpy(&f, p + n, 4); return f; }
static char g_q[600];
static void ask(int id, float col, const char* g) { sprintf(g_q + strlen(g_q), "%08x,ffffffff,%08x,%s;", id, bits(col), g); }
static long long find(void) { long long r; g_v[1].s = g_q; mpz_gene_find(0); r = g_r; if (r == 1) while (mpz_gene_state(0), g_r == 1) Sleep(5); g_q[0] = 0; return r; }
static long long put(int j, const char* g, int age, int cur, float pat, float all, float col) {
    static char t[32]; unsigned char c[12]; int i; memcpy(c, &pat, 4); memcpy(c + 4, &all, 4); memcpy(c + 8, &col, 4); for (i = 0; i < 12; i++) sprintf(t + 2 * i, "%02x", c[i]);
    g_v[1].n = j; g_v[2].s = g; g_v[3].n = age; g_v[4].s = t; g_v[5].n = cur; g_v[6].s = ""; mpz_gene_put(0); return g_r;
}
int main(void) {
    char g[4][GENES + 1]; int i, k; unsigned char *a, *b, *c, *old; float inf = (float)(1e300 * 1e300), nan = inf - inf;
    for (k = 0; k < 4; k++) { for (i = 0; i < GENES; i++) g[k][i] = (char)('0' + (i * 7 + i / 5 + k * (i + 3)) % 4); g[k][GENES] = 0; }
    for (i = 0; i < 24; i++) g[1][i] = '0';                  // (the first genes all 0, with a colour of 0)
    for (i = 0; i < GENES; i++) g[2][i] = '0';               // (every gene 0, with a colour of 0: nothing to look for)
    a = rec(0.25f, 0.5f, g[0], 100, 900); old = rec(0.25f, 0.5f, g[0], 40, 960); b = rec(0.75f, 0, g[1], 200, 800); c = rec(0.1f, 0, g[2], 300, 700);
    ask(7, 0.5f, g[0]); ask(8, 0, g[1]); ask(9, 0, g[2]);
    check("three animals of the exhibits asked at once, one with nothing to look for: the search is made", find() == 1);
    mpz_gene_text(0); printf("   %.40s ... %.0f MB, %lu ms\n", g_geneTxt, g_geneMb, (unsigned long)g_geneMs);
    check("... the first is found, by its colour", g_job[0].nA >= 2);
    check("... the second, with a colour of 0 and its first genes 0, by others of its genes", g_job[1].nA >= 1 && g_job[1].a[0] == b + 44);
    check("... the third is not found, and nothing else is taken for it", g_job[2].nA == 0);
    check("a pattern or a colour that is no number, or huge: not written", !put(0, g[3], 500, 100, nan, 2000, 0.3f) && !put(0, g[3], 500, 100, inf, 2000, 0.3f) && !put(0, g[3], 500, 100, 0.2f, 2000, nan) && !put(0, g[3], 500, 100, 0.2f, 2000, 1e20f)
        && !put(0, g[3], 500, 100, 0.2f, nan, 0.3f) && at(a, 36) == 0.5f && at(a, 44 + AGE) == 100);
    check("genes, age, what is left to live, pattern and colour are written", put(0, g[3], 500, 100, 0.2f, 2000, 0.3f) == 101 && a[44] == g[3][0] - '0' && a[44 + 71] == g[3][71] - '0' && at(a, 44 + AGE) == 500 && at(a, 48 + AGE) == 1500 && at(a, 32) == 0.2f && at(a, 36) == 0.3f);
    check("... its old copy is left alone", at(old, 44 + AGE) == 40 && at(old, 36) == 0.5f);
    check("... an animal at the end of its life keeps a second to live, never less than none", put(1, g[3], 900, 200, 0.2f, 600, 0.3f) == 101 && at(b, 48 + AGE) == 1);
    ask(9, 0, g[2]); check("only one with nothing to look for: the search ends, nothing is found", find() == 1 && g_job[0].nA == 0);
    printf("%d / %d reussis\n", g_ok, g_n); (void)c;
    return g_ok == g_n ? 0 : 1;
}
