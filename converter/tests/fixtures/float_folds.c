#include <stdio.h>
#include <string.h>
#include <math.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx %a\n", n, u, d); }
static void fb(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x %a\n", n, u, (double)f); }
struct S { double a, b; };
double g_one = 1.0;
static double ret_nan(void) { return 0.0 / 0.0; }
static double ret_up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    return 1.0 / 3.0;
}
static void plain(void) {
    double l = 0.0 / 0.0;
    const double c = 0.0 / 0.0;
    volatile double v = 0.0 / 0.0;
    const volatile double cv = 0.0 / 0.0;
    double arr[2] = { 0.0 / 0.0, 1.0 };
    struct S s = { 0.0 / 0.0, 1.0 };
    struct S *cl = &(struct S){ 0.0 / 0.0, 1.0 };
    double mixed = 0.0 / (g_one - 1.0);
    b("p_local", l); b("p_const", c); b("p_vol", v); b("p_cvol", cv); b("p_arr", arr[0]); b("p_rec", s.a);
    b("p_clit", cl->a); b("p_arg", 0.0 / 0.0); b("p_ret", ret_nan()); b("p_tern", g_one > 0 ? 0.0 / 0.0 : 1.0);
    b("p_mixed", mixed); b("p_isub", (1.0 / 0.0) - (1.0 / 0.0)); b("p_zmul", 0.0 * (1.0 / 0.0));
    b("p_mul", (0.0 / 0.0) * -1.0); b("p_neg", -(0.0 / 0.0));
    fb("p_float", 0.0f / 0.0f); b("p_ldouble", (double)(0.0L / 0.0L)); b("p_sqrt", sqrt(-1.0));
    int i = 0.0 / 0.0 != 0.0 / 0.0;
    printf("p_cmp %d\n", i);
}
static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    double l = 1.0 / 3.0;
    const double c = 1.0 / 3.0;
    volatile double v = 1.0 / 3.0;
    const volatile double cv = 1.0 / 3.0;
    double arr[2] = { 1.0 / 3.0, 1.0 };
    double marr[2] = { 1.0 / 3.0, g_one };
    struct S s = { 1.0 / 3.0, 1.0 };
    struct S *cl = &(struct S){ 1.0 / 3.0, 1.0 };
    float f = 1.0f / 3.0f;
    const float cf = 1.0f / 3.0f;
    long double ld = 1.0L / 3.0L;
    const long double cld = 1.0L / 3.0L;
    double ix = (double)9007199254740993LL;
    const double cix = (double)9007199254740993LL;
    const double ck2 = c * 3.0;
    double ln = 0.0 / 0.0;
    const double cn = 0.0 / 0.0;
    b("u_local", l); b("u_const", c); b("u_vol", v); b("u_cvol", cv); b("u_arr", arr[0]); b("u_marr", marr[0]);
    b("u_rec", s.a); b("u_clit", cl->a); b("u_arg", 1.0 / 3.0); b("u_ret", ret_up());
    b("u_tern", g_one > 0 ? 1.0 / 3.0 : 1.0); b("u_mixed", g_one / 3.0);
    fb("u_float", f); fb("u_cfloat", cf); b("u_ldouble", (double)ld); b("u_cldouble", (double)cld);
    b("u_inexact", ix); b("u_cinexact", cix); b("u_ck2", ck2); b("u_nan", ln); b("u_cnan", cn);
}
static void dn(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    double l = 1.0 / 10.0;
    const double c = 1.0 / 10.0;
    double arr[1] = { 1.0 / 10.0 };
    b("d_local", l); b("d_const", c); b("d_arr", arr[0]);
}
static void tz(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    double l = 1.0 / 10.0;
    const double c = 1.0 / 10.0;
    const double cneg = -1.0 / 10.0;
    double arr[1] = { 1.0 / 10.0 };
    b("z_local", l); b("z_const", c); b("z_cneg", cneg); b("z_arr", arr[0]);
}
static void ne(void) {
#pragma STDC FENV_ROUND FE_TONEAREST
    double l = 0.0 / 0.0;
    const double c = 0.0 / 0.0;
    b("n_local", l); b("n_const", c);
}
static void access_up(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_UPWARD
    double l = 1.0 / 3.0;
    const double c = 1.0 / 3.0;
    double arr[1] = { 1.0 / 3.0 };
    const double cn = 0.0 / 0.0;
    double ln = 0.0 / 0.0;
    b("a_local", l); b("a_const", c); b("a_arr", arr[0]); b("a_cnan", cn); b("a_nan", ln);
}
static void access_plain(void) {
#pragma STDC FENV_ACCESS ON
    double l = 0.0 / 0.0;
    const double c = 0.0 / 0.0;
    double arr[1] = { 0.0 / 0.0 };
    b("ap_local", l); b("ap_const", c); b("ap_arr", arr[0]); b("ap_arg", 0.0 / 0.0);
}
int main(void) { plain(); up(); dn(); tz(); ne(); access_up(); access_plain(); return 0; }
