#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
static int cnt;
static int f(void) { cnt++; return 1; }
int g = 0;
struct S { double x; };
static void t(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const double u1 = 1.0 / 3.0 + 0 * sizeof(f());
    const double u2 = 1 ? 1.0 / 3.0 : f();
    const double u2b = 0 ? f() : 1.0 / 3.0;
    const double u3 = (0 && f()) + 1.0 / 3.0;
    const double u4 = (1 || f()) * (1.0 / 3.0);
    const double u5 = (0, 1.0 / 3.0);
    const double u6 = (g, 1.0 / 3.0);
    const double u8 = 1 ? 1.0 / 3.0 : (cnt++, 0.0);
    const double u9 = 1.0 / 3.0 + 0 * _Alignof(double);
    const double u10 = (1 && f()) * (1.0 / 3.0);
    const double u11 = (0 ? cnt++ : 1) * (1.0 / 3.0);
    const double u12 = 1.0 / 3.0 + 0 * sizeof(cnt++);
    double a1[2] = {1.0 / 3.0, 2.0 / 3.0 + 0 * sizeof(f())};
    struct S s2 = {1 ? 1.0 / 3.0 : f()};
    struct S s3 = {(0, 1.0 / 3.0)};
    double a4[1] = {(g, 1.0 / 3.0)};
    pb("ue_1", u1); pb("ue_1p", *(&u1)); pb("ue_2", u2); pb("ue_2b", u2b); pb("ue_3", u3); pb("ue_4", u4);
    pb("ue_5", u5); pb("ue_6", u6); pb("ue_8", u8); pb("ue_9", u9); pb("ue_10", u10); pb("ue_11", u11);
    pb("ue_12", u12);
    pb("ag_a0", a1[0]); pb("ag_a1", a1[1]); pb("ag_s2", s2.x); pb("ag_s3", s3.x); pb("ag_a4", a4[0]);
    printf("ue_cnt %d\n", cnt);
}
int main(void) { t(); return 0; }
