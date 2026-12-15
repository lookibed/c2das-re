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
int main(void) {
    up(); down(); zero(); nearest();
    return 0;
}
