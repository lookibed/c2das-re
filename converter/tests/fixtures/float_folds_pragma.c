#include <stdio.h>
#include <string.h>
#include <math.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx %a\n", n, u, d); }
static void fb(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x %a\n", n, u, (double)f); }
static void bp(const char *n, const double *p) { unsigned long long u; memcpy(&u, p, 8); printf("%s %016llx\n", n, u); }
static void ip(const char *n, long long v) { printf("%s %lld\n", n, v); }
static void fexc(void) {
#pragma clang fp exceptions(strict)
    double l = 0.0 / 0.0;
    const double c = 1.0 / 3.0;
    b("x_exc_local", l); b("x_exc_c", c);
}
static void fexc_fc(void) {
#pragma float_control(except, on)
    double l = 0.0 / 0.0;
    b("x_fc_except", l);
}
static void fcontract(void) {
#pragma clang fp contract(off)
    double l = 0.0 / 0.0;
    b("x_contract", l);
}
static void fdyn(void) {
#pragma STDC FENV_ROUND FE_DYNAMIC
    double l = 0.0 / 0.0;
    const double c = 1.0 / 3.0;
    b("x_dyn_local", l); b("x_dyn_c", c);
}
static void fnear(void) {
#pragma STDC FENV_ROUND FE_TONEAREST
    double l = 0.0 / 0.0;
    b("x_near", l);
}
static void fnest(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    {
#pragma STDC FENV_ROUND FE_TONEAREST
        double l = 0.0 / 0.0;
        const double c = 1.0 / 3.0;
        b("x_inner_local", l); b("x_inner_c", c);
    }
    double l2 = 0.0 / 0.0;
    const double c2 = 1.0 / 3.0;
    b("x_after_local", l2); b("x_after_c", c2);
}
static void fnest2(void) {
    {
#pragma STDC FENV_ACCESS ON
        double l = 0.0 / 0.0;
        b("x_acc_inner", l);
    }
    double l2 = 0.0 / 0.0;
    b("x_acc_after", l2);
}
static void fexpr_stmt(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    b("x_up_arg", 0.0 / 0.0);
}
int main(void) { fexc(); fexc_fc(); fcontract(); fdyn(); fnear(); fnest(); fnest2(); fexpr_stmt(); return 0; }
