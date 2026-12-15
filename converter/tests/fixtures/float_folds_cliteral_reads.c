#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
struct S { double x; double y; };
union U { double d; long l; };
struct A { double a[2]; };
int g = 0;
static void t(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const double a = (double){1.0 / 3.0};
    const double b = (struct S){1.0 / 3.0}.x;
    const double b2 = (struct S){.y = 1.0 / 3.0}.y;
    const double b3 = (struct S){.y = 1.0 / 3.0}.x;
    double arr[1] = {(double){1.0 / 3.0}};
    double arr2[1] = {(const double){1.0 / 3.0}};
    const double c = (0, 1.0 / 3.0);
    const double cg = (g, 1.0 / 3.0);
    struct S w = {(struct S){1.0 / 3.0, 2.0 / 3.0}.y};
    const double cc = (const double){1.0 / 3.0};
    const double u = (union U){.d = 1.0 / 3.0}.d;
    const double e = (struct A){{1.0 / 3.0, 2.0 / 3.0}}.a[1];
    const double n = (0, (double){1.0 / 3.0});
    double m = (struct S){1.0 / 3.0}.x;
    pb("q_a", a); pb("q_b", b); pb("q_b2", b2); pb("q_b3", b3); pb("q_arr", arr[0]); pb("q_arr2", arr2[0]);
    pb("q_c", c); pb("q_cp", *(&c)); pb("q_cg", cg); pb("q_w", w.x); pb("q_cc", cc); pb("q_ccp", *(&cc));
    pb("q_u", u); pb("q_e", e); pb("q_ep", *(&e)); pb("q_n", n); pb("q_m", m);
}
int main(void) { t(); return 0; }
