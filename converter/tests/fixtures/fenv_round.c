#include <stdio.h>
#include <float.h>
/* #pragma STDC FENV_ROUND: literals rounded in the mode everywhere, constants folded in it where clang's code generation writes them */
#define ID(x) x
#define SCALE(n) 4.0 * n / 3.0
#define MK(n) (1.0 + n) / 3.0
#define LIST X(1) X(2) X(3)
enum { XFENV_ACCESS = 7, FENV_ROUNDX = 5 };
#define FE_DOWNWARD_X 2.5
static double near_div = 1.0 / 3.0, near_big = 1e999, near_nbig = -1e999;
static float near_fbig = 1e39f;
#pragma STDC FENV_ROUND FE_UPWARD
static double up_div = 1.0 / 3.0, up_neg = -1.0 / 3.0, up_negp = -(1.0 / 3.0), up_mul = (1.0 + 0x1p-52) * (1.0 + 0x1p-52);
static float up_f = 1.0f / 3.0f, up_fi = (float)16777217, up_fc = (float)(1.0 / 3.0);
static double up_i = (double)9007199254740993LL, up_sub0 = 0x1p-1074 * 0.5, up_ovfn = -DBL_MAX * 2.0, up_ld = (double)(1.0L / 3.0L), up_inf = DBL_MAX * 2.0, up_big = 1e999, up_edge = 0x1.fffffffffffffp1023 + 0x1.fffffffffffffp1023 * 1e-17;
static int up_cmp = 1.0 / 3.0 > 0.33333333333333331, up_not = !(1.0 / 3.0 - 0.33333333333333331), up_ci = (1.0 / 3.0 - 0.33333333333333331) ? 1 : 2;
static double up_cd = (1.0 / 3.0 - 0.33333333333333331) ? 1.5 : 2.5;
#define X(n) n / 3.0,
static double up_t[] = { LIST };
#undef X
#define X(v) v,
static double up_u[] = {
#include "fenv_round.def"
};
#undef X
static double up_m[] = { ID(1.0 / 3.0), SCALE(2), MK(3), SCALE(1) + SCALE(5) + MK(7), ID(ID(1.0) / ID(3.0)) };
static double up_names[] = { XFENV_ACCESS + 0.1, FENV_ROUNDX / 3.0, FE_DOWNWARD_X / 3.0 };
static const double K = 1.0 / 3.0;
static double up_k = K * 3.0;
struct S { char c[(int)(1.0 / 3.0 * 3.0) + 1]; };
#pragma STDC FENV_ROUND FE_DOWNWARD
static double dn_big = 1e999, dn_nedge = -0x1.fffffffffffffp1023 - 0x1.fffffffffffffp1023 * 1e-17, dn_lit = 0.1, dn_sub = 1.0 - 0x1p-60, dn_ovf = DBL_MAX + DBL_MAX, dn_zero = 1.0 - 1.0;
static float dn_flit = 0.1f, dn_fovf = FLT_MAX * 2.0f;
static int dn_t = (int)(0.1 * 3.0 * 10.0), dn_arr[(int)(0.1 * 3.0 * 10.0)];
enum { DN_E = (int)(0.1 * 3.0 * 10.0) };
static int dn_case(int x) { switch (x) { case (int)(0.1 * 3.0 * 10.0): return 1; default: return 0; } }
#pragma STDC FENV_ROUND FE_TOWARDZERO
static double tz_ovf = DBL_MAX * 2.0, tz_neg = -1.0 / 3.0;
static float tz_f = (float)(1.0 / 3.0);
#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO
static double aw_half = 0x1p-1074 * 0.5, aw_i = (double)9007199254740993LL;
#pragma STDC FENV_ROUND FE_DYNAMIC
static double dyn_div = 1.0 / 3.0;
#pragma STDC FENV_ROUND FE_TONEAREST
static double nan_s = 0.0 / 0.0, nan_n = -(0.0 / 0.0), inf_s = 1.0 / 0.0, nzero = 0.0 * -1.0;
static unsigned long long big_u = (unsigned long long)1.8446744073709550e19;
static unsigned char sat = 300.7;
static double scoped(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    static double s1 = 1.0 / 3.0;
    double lit = 0.1, run = 1.0 / 3.0;
    const double k = 1.0 / 3.0, k2 = k * 3.0;
    double arr[2] = { 1.0 / 3.0, 2.0 / 3.0 };
    volatile double one = 1.0;
    double mixed[2] = { 1.0 / 3.0, one / 3.0 };
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        static float s2 = 0.1f;
        printf("%a %a\n", s1, (double)s2);
    }
    static double s3 = 1.0 / 3.0;
    printf("%a %a %a %a %a %a %a %a\n", lit, run, k, k2, arr[0], arr[1], mixed[0], mixed[1]);
    return s3;
}
int main(void) {
    double a = 0.0 / 0.0;
    printf("%a %a %a %a %a %a %a %a\n", near_div, up_div, up_neg, up_negp, up_mul, (double)up_f, (double)up_fi, (double)up_fc);
    printf("%a %a %a %a %d %d %d %a %a %a\n", up_i, up_sub0, up_ovfn, up_ld, up_cmp, up_not, up_ci, up_cd, up_k, up_inf);
    printf("%a %a %a %a %a %a %a\n", near_big, near_nbig, (double)near_fbig, up_big, up_edge, dn_big, dn_nedge);
    for (int i = 0; i < 3; i++) printf("%a %a ", up_t[i], up_u[i]);
    for (int i = 0; i < 5; i++) printf("%a ", up_m[i]);
    printf("%a %a %a %d\n", up_names[0], up_names[1], up_names[2], (int)sizeof(struct S));
    printf("%a %a %a %a %a %a\n", dn_lit, dn_sub, dn_ovf, dn_zero, (double)dn_flit, (double)dn_fovf);
    printf("%d %d %d %d %d\n", dn_t, (int)(sizeof dn_arr / sizeof(int)), DN_E, dn_case(2), dn_case(3));
    printf("%a %a %a %a %a %a\n", tz_ovf, tz_neg, (double)tz_f, aw_half, aw_i, dyn_div);
    printf("%a %a %a %a %a %llu %d\n", nan_s, nan_n, inf_s, nzero, a, big_u, sat);
    printf("%a\n", scoped());
    return 0;
}
