#include <stdio.h>
#include <string.h>
#include <math.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx %a\n", n, u, d); }
static void fb(const char *n, float f) { unsigned u; memcpy(&u, &f, 4); printf("%s %08x %a\n", n, u, (double)f); }
static void bp(const char *n, const double *p) { unsigned long long u; memcpy(&u, p, 8); printf("%s %016llx\n", n, u); }
static void ip(const char *n, long long v) { printf("%s %lld\n", n, v); }
static void ints(void) {
    const int a = 1 << 40;
    const int s = 1 << 31;
    const int ov = 2147483647 + 1;
    const unsigned char c = 300;
    const _Bool bo = 0.5;
    const float f = 16777217;
    const int i = 3.9;
    const int ni = -3.9;
    const long long x = 1e30;
    const unsigned u = -1.0;
    int ar[2] = { 1 << 31, 300 };
    ip("i_s", s); ip("i_ov", ov); ip("i_c", c); ip("i_bo", bo); fb("i_f", f); ip("i_i", i); ip("i_ni", ni);
    ip("i_x", x); ip("i_u", u); ip("i_ar0", ar[0]); ip("i_ar1", ar[1]);
    ip("i_a", a);
}
static void ints_up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const float f = 16777217;
    const float f2 = 16777217.0;
    const int i = 1.0 / 3.0 * 3.0 >= 1.0;
    fb("iu_f", f); fb("iu_f2", f2); ip("iu_i", i);
}
int main(void) { ints(); ints_up(); return 0; }
