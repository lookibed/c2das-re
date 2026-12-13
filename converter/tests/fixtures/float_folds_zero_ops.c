#include <stdio.h>
#include <string.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx\n", n, u); }
static void bf(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x\n", n, u); }
/* a program global on the name the emitter's zero variable would take */
float c2das_fp_zero_f = 5.0f;
/* a zero operand of a run-time float sum or difference: the zero result's sign is defined (+0 unless both
   operands are -0 in a sum); double, the compound forms and the controls beside it */
static void zf(const char *t, float f) {
    char n[32];
    volatile float v;
    float y;
#define BF(s, e) (snprintf(n, sizeof n, "%s_%s", t, s), bf(n, e))
    BF("add0", f + 0.0f); BF("radd0", 0.0f + f); BF("rsub0", 0.0f - f); BF("subnz", f - -0.0f); BF("iadd0", f + 0);
    v = f; v += 0.0f; BF("vadd0", v);
    v = f; v -= -0.0f; BF("vsubnz", v);
    y = f; y += 0.0f; BF("cadd0", y);
    y = f; y = y + 0.0f; BF("sadd0", y);
    y = f; y = 0.0f + y; BF("sradd0", y);
    BF("sub0", f - 0.0f); BF("addnz", f + -0.0f); BF("nzsub", -0.0f - f); BF("mul1", f * 1.0f); BF("mulm1", f * -1.0f);
    BF("divm1", f / -1.0f); BF("dadd0", f + 0.0); BF("glob", c2das_fp_zero_f + f);
#undef BF
}
static void zd(const char *t, double d) {
    char n[32];
#define B(s, e) (snprintf(n, sizeof n, "%s_%s", t, s), b(n, e))
    B("add0", d + 0.0); B("radd0", 0.0 + d); B("rsub0", 0.0 - d); B("subnz", d - -0.0); B("nzsub", -0.0 - d);
    B("mulm1", d * -1.0); B("divm1", d / -1.0);
#undef B
}
/* the same float sums in a block clang's fast instruction selector leaves to the full one */
static void zfb(float f, long double *pl, unsigned long long *pu, double *pd) {
    *pl = *pl * 2.0L; *pu = (unsigned long long)*pd; *pd = (double)*pu;
    bf("fb_add0", f + 0.0f); bf("fb_radd0", 0.0f + f); bf("fb_rsub0", 0.0f - f); bf("fb_subnz", f - -0.0f);
}
/* literal operands */
static void lits(void) {
    bf("l_nadd0", -0.0f + 0.0f); bf("l_radd0", 0.0f + -0.0f); bf("l_rsub0", 0.0f - 0.0f); bf("l_subnz", -0.0f - -0.0f);
    bf("l_padd0", 0.0f + 0.0f);
}
/* long double: no guard (clang negates `x * -1.0L` natively); zeros and NaNs */
static void zl(const char *t, long double x) {
    char n[32];
#define B(s, e) (snprintf(n, sizeof n, "%s_%s", t, s), b(n, (double)(e)))
    B("mulm1", x * -1.0L); B("add0", x + 0.0L); B("rsub0", 0.0L - x); B("subnz", x - -0.0L);
#undef B
}
int main(void) {
    volatile float fz = 0.0f; volatile double dz = 0.0; volatile long double lz = 0.0L;
    long double l = 1.0L; unsigned long long u = 3; double d = 2.0;
    zf("fp", fz); zf("fn", -fz); zd("dp", dz); zd("dn", -dz);
    zfb(-fz, &l, &u, &d);
    lits();
    zl("lp", lz); zl("ln", -lz); zl("lnan", lz / lz);
    return 0;
}
