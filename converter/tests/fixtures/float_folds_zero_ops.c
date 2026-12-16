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
/* long double: no guard (the -mlong-double-64 build multiplies `x * -1.0L`, a NaN's sign kept); zeros and NaNs */
static void zl(const char *t, long double x) {
    char n[32];
#define B(s, e) (snprintf(n, sizeof n, "%s_%s", t, s), b(n, (double)(e)))
    B("mulm1", x * -1.0L); B("add0", x + 0.0L); B("rsub0", 0.0L - x); B("subnz", x - -0.0L);
#undef B
}
/* an integer operand past INT64_MAX, at its edges or a nonzero offsetof (an int_lit the C-IR may spell in hex)
   is no zero: the sum keeps its value; a double rounding to a float zero is one */
struct Z { struct { char c; } s; char d[4]; };
static void kf(const char *t, float f, double d) {
    char n[48];
    volatile float v;
#define BF(s, e) (snprintf(n, sizeof n, "%s_%s", t, s), bf(n, e))
#define B(s, e) (snprintf(n, sizeof n, "%s_%s", t, s), b(n, e))
#define K(s, k) BF(s "_add", f + k); BF(s "_radd", k + f); BF(s "_rsub", k - f); BF(s "_sub", f - k); \
    v = f; v += k; BF(s "_vadd", v); v = f; v -= k; BF(s "_vsub", v); B(s "_dadd", d + k); B(s "_drsub", k - d)
    K("umax", 18446744073709551615ull); K("umaxh", 0xFFFFFFFFFFFFFFFFull); K("i64p1", 9223372036854775808ull);
    K("i64max", 9223372036854775807ll); K("i64min", (-9223372036854775807ll - 1)); K("u32p1", 4294967296ll);
    K("zero", 0); K("zerou", 0u); K("bigh", 0x8000000000000001ull); K("bigd", 12345678901234567890ull);
    K("off0", __builtin_offsetof(struct Z, s.c)); K("off2", __builtin_offsetof(struct Z, d[1]));
    K("tiny", (float)1e-50);
#undef K
#undef B
#undef BF
}
int main(void) {
    volatile float fz = 0.0f; volatile double dz = 0.0; volatile long double lz = 0.0L;
    kf("kn", -fz, -dz); kf("kp", fz + 3.0f, dz + 3.0);
    long double l = 1.0L; unsigned long long u = 3; double d = 2.0;
    zf("fp", fz); zf("fn", -fz); zd("dp", dz); zd("dn", -dz);
    zfb(-fz, &l, &u, &d);
    lits();
    zl("lp", lz); zl("ln", -lz); zl("lnan", lz / lz);
    return 0;
}
