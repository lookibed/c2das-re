#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
double g = 1.0;
static int fn(void) { return 2; }
struct P { const char *s; double v; };
struct Q { double *p; double v; };
struct R { const double *p; double v; };
struct F { int (*f)(void); double v; };
struct A { char s[4]; double v; };
struct N { double x[2]; struct { double y; } in; };
struct D { double a, b, c; };
static void t(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const double des[4] = { [2] = 1.0 / 3.0 };
    double des2[4] = { [3] = 2.0 / 3.0, [1] = 1.0 / 3.0 };
    const double big[1000] = { 1.0 / 3.0, [999] = 2.0 / 3.0 };
    struct P sp = { "a", 1.0 / 3.0 };
    struct Q q = { &g, 1.0 / 3.0 };
    const struct R r = { &g, 1.0 / 3.0 };
    struct F fp = { fn, 1.0 / 3.0 };
    struct A sa = { "hi", 1.0 / 3.0 };
    struct N n = { .in.y = 1.0 / 3.0, .x[1] = 2.0 / 3.0 };
    struct D dd = { .c = 1.0 / 3.0, .a = 2.0 / 3.0 };
    double local = 0.0;
    struct Q ql = { &local, 1.0 / 3.0 };
    struct P sn = { 0, 1.0 / 3.0 };
    pb("g_des2", des[2]); pb("g_des0", des[0]); pb("d2_1", des2[1]); pb("d2_3", des2[3]); pb("d2_0", des2[0]);
    pb("g_big0", big[0]); pb("g_big999", big[999]); pb("g_big5", big[5]);
    pb("g_sp", sp.v); printf("g_sps %s\n", sp.s); pb("g_q", q.v); pb("g_qp", *q.p); pb("p_rv", r.v); pb("p_rp", *r.p);
    pb("f_v", fp.v); printf("f_f %d\n", fp.f()); pb("sa_v", sa.v); printf("sa_s %s\n", sa.s);
    pb("n_y", n.in.y); pb("n_x1", n.x[1]); pb("n_x0", n.x[0]); pb("dd_c", dd.c); pb("dd_a", dd.a); pb("dd_b", dd.b);
    pb("ql_v", ql.v); pb("sn_v", sn.v); printf("sn_s %d\n", sn.s == 0);
}
int main(void) { t(); return 0; }
