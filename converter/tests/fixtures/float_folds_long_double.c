#include <stdio.h>
#include <string.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx %a\n", n, u, d); }
struct S { double a, b; };
/* a function's long double constants fold as the double they are, in the pragma's direction */
static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const long double c3 = 1.0L / 3.0L;
    const long double c12 = 0.1L + 0.2L;
    const long double cbig = 1e308L * 10.0L / 10.0L;
    const long double cmix = 1.0L / 3.0;
    const double cdl = (double)(1.0L / 3.0L);
    const int csize = (int)sizeof(long double) + (int)(1.0L / 3.0L * 3.0L);
    long double arr[2] = { 1.0L / 3.0L, 1.0L };
    struct S s = { 2.0L / 3.0L, 1.0 / 3.0 };
    static const long double sc3 = 1.0L / 3.0L;
    b("u_c3", (double)c3); b("u_c12", (double)c12); b("u_cbig", (double)cbig); b("u_cmix", (double)cmix);
    b("u_cdl", cdl); b("u_csize", csize); b("u_arr", (double)arr[0]); b("u_rec", s.a); b("u_rec_b", s.b);
    b("u_sc3", (double)sc3); b("u_addr", (double)*&c3);
}
static void down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    const long double c3 = 2.0L / 3.0L;
    const long double c12 = 0.1L + 0.2L;
    b("d_c3", (double)c3); b("d_c12", (double)c12);
}
static void zero(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    const long double c3 = 2.0L / 3.0L;
    const long double c12 = 0.1L + 0.2L;
    b("z_c3", (double)c3); b("z_c12", (double)c12);
}
static void nearest(void) {
    const long double c3 = 1.0L / 3.0L;
    const long double c12 = 0.1L + 0.2L;
    const long double cbig = 1e308L * 10.0L / 10.0L;
    const long double cdig = 0.1000000000000000055511151231257827L * 3.0L;
    b("n_c3", (double)c3); b("n_c12", (double)c12); b("n_cbig", (double)cbig); b("n_cdig", (double)cdig);
}
/* a comparison over a long double node: whether it folds is not the double fold's to decide */
static void compare(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const _Bool bl = (0.1L + 0.2L) > 0.3;
    const _Bool bll = (0.1L + 0.2L) > 0.3L;
    const int il = (0.1L + 0.2L) > 0.3;
    const int eq = (0.1L + 0.2L) == 0.3;
    const _Bool nl = !(0.1L + 0.2L - 0.3L);
    printf("cmp_bl %d\ncmp_bll %d\ncmp_il %d\ncmp_eq %d\ncmp_nl %d\n", (int)bl, (int)bll, il, eq, (int)nl);
}
/* 2^53 + 1 is inexact as a double: computed at run time under FENV_ACCESS ON, folded off it */
#define EXACT(t) const long double ex = 9007199254740992.0L + 1.0L; const double exd = 9007199254740992.0 + 1.0; \
    const long long ll = (long long)(9007199254740992.0L + 1.0L); const long long lld = (long long)(9007199254740992.0 + 1.0); \
    const long double ok = 1.5L + 2.25L; \
    b(t "_ex", (double)ex); b(t "_exd", exd); b(t "_ok", (double)ok); printf(t "_ll %lld %lld\n", ll, lld)
static void off_up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    EXACT("ou");
}
static void off_down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    EXACT("od");
}
#pragma STDC FENV_ACCESS ON
static void acc_near(void) { EXACT("an"); }
static void acc_up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    EXACT("au");
}
static void acc_down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    EXACT("ad");
}
static void acc_zero(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    EXACT("az");
}
#pragma STDC FENV_ACCESS OFF
int main(void) {
    up(); down(); zero(); nearest(); compare();
    off_up(); off_down(); acc_near(); acc_up(); acc_down(); acc_zero();
    return 0;
}
