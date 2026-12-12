#include <stdio.h>
#include <string.h>
#include <math.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx %a\n", n, u, d); }
static void fb(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x %a\n", n, u, (double)f); }
static void bp(const char *n, const double *p) { unsigned long long u; memcpy(&u, p, 8); printf("%s %016llx\n", n, u); }
static void ip(const char *n, long long v) { printf("%s %lld\n", n, v); }
double g = 1.0;
static void f_if(void) {
    double before = 0.0 / 0.0;
    if (g > 0) {
#pragma STDC FENV_ROUND FE_UPWARD
        b("s_if_inner", 1.0 / 3.0);
    }
    b("s_before", before); b("s_after_arg", 0.0 / 0.0);
}
static void f_plain_next(void) { b("s_next_fn", 0.0 / 0.0); }
static void f_const_ptr(void) {
    const double c = 0.0 / 0.0;
    const double *p = &c;
    b("s_cnan", c); b("s_cnan_ptr", *p);
}
int main(void) { f_if(); f_plain_next(); f_const_ptr(); return 0; }
