#include <stdio.h>
#include <string.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx\n", n, u); }
static void bf(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x\n", n, u); }
/* a folded NaN or signed zero read where clang computes the next operation at run time: a constrained function's
   direct read of a const local, a plain function's local the value reaches through other locals; the run-time
   operation keeps a NaN operand's bits, a zero sum's sign is defined */
static void acc(void) {
#pragma STDC FENV_ACCESS ON
    const double c = 0.0 / 0.0;
    b("c8", c * -1.0); b("ca_rmul", -1.0 * c); b("ca_div", c / -1.0); b("ca_zsub", 0.0 - c); b("ca_nzsub", -0.0 - c);
    b("ca_add", c + 0.0); b("ca_mul1", c * 1.0); b("ca_mul2", c * 2.0); b("ca_neg", -c);
    const double n = -(0.0 / 0.0);
    b("ca_n_mul", n * -1.0); b("ca_n_zsub", 0.0 - n);
    const float f = 0.0f / 0.0f;
    bf("ca_f_mul", f * -1.0f); bf("ca_f_zsub", 0.0f - f);
    const double z = 0.0 * -1.0;
    b("ca_z_add", z + 0.0); b("ca_z_sub", z - (-0.0)); b("ca_z_rsub", z - 0.0);
    const double p = -0.0 * -1.0;
    b("ca_p_zsub", 0.0 - p); b("ca_p_nzsub", -0.0 - p);
}
static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const double n = 0.0 / 0.0;
    b("u8", n * -1.0); b("cu_rmul", -1.0 * n); b("cu_div", n / -1.0); b("cu_zsub", 0.0 - n);
    const double z = 0.0 * -1.0;
    b("cu_z_add", z + 0.0); b("cu_z_sub", z - (-0.0));
}
static void plain(void) {
    double n = 0.0 / 0.0; double m = -n;
    b("p3", m * -1.0); b("pl_rmul", -1.0 * m); b("pl_div", m / -1.0); b("pl_zsub", 0.0 - m); b("pl_nzsub", -0.0 - m);
    b("pl_n_mul", n * -1.0); b("pl_n_zsub", 0.0 - n); b("pl_n_mul2", n * 2.0); b("pl_m_add", m + 1.0);
    const double c = 0.0 / 0.0; double k = c;
    b("pl_k_mul", k * -1.0); b("pl_k_zsub", 0.0 - k);
    float f = 0.0f / 0.0f; float g = -f;
    bf("pl_f_mul", g * -1.0f); bf("pl_f_zsub", 0.0f - g);
    double z = 0.0 * -1.0; double y = z;
    b("pl_z_add", y + 0.0); b("pl_z_sub", y - (-0.0)); b("pl_z", y);
    double q = -0.0 * -1.0;
    b("pl_q_zsub", 0.0 - q); b("pl_q_nzsub", -0.0 - q);
}
/* run-time operands through arguments: every operation the emitter guards, its compound forms, and controls */
static void ops(const char *t, double x, float f, int i) {
    char n[32];
#define B(s, v) (snprintf(n, sizeof n, "%s_%s", t, s), b(n, v))
#define BF(s, v) (snprintf(n, sizeof n, "%s_%s", t, s), bf(n, v))
    B("mul", x * -1.0); B("rmul", -1.0 * x); B("div", x / -1.0); B("nzsub", -0.0 - x); B("zsub", 0.0 - x);
    B("imul", x * -1); B("fmul", x * -1.0f); B("paren", x * (-1.0));
    double y = x; y *= -1.0; B("cmul", y);
    y = x; y /= -1.0; B("cdiv", y);
    y = x; y = y * -1.0; B("smul", y);
    y = x; y = -0.0 - y; B("snzsub", y);
    volatile double vy = x; vy *= -1.0; B("vmul", vy);
    vy = x; vy /= -1.0; B("vdiv", vy);
    B("mul2", x * 2.0); B("add0", x + 0.0); B("mul1", x * 1.0); B("divm2", x / -2.0); B("subm1", x - -1.0);
    BF("f_mul", f * -1.0f); BF("f_rmul", -1.0f * f); BF("f_div", f / -1.0f); BF("f_zsub", 0.0f - f); BF("f_nzsub", -0.0f - f);
    float g = f; g *= -1.0f; BF("f_cmul", g);
    g = f; g /= -1.0f; BF("f_cdiv", g);
    g = f; g *= -1.0; BF("f_wmul", g);
    volatile float vg = f; vg *= -1.0f; BF("f_vmul", vg);
    BF("f_mul2", f * 2.0f);
    printf("%s_int %d %d\n", t, i * -1, -1 * i);
#undef B
#undef BF
}
int main(void) {
    volatile double vz = 0.0; volatile float fz = 0.0f;
    double nn = vz / vz; float fn = fz / fz;
    acc(); up(); plain();
    ops("an", nn, fn, 7); ops("ap", -nn, -fn, -7); ops("az", vz, fz, 0); ops("anz", -vz, -fz, 1);
    return 0;
}
