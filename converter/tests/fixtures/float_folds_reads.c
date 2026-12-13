#include <stdio.h>
#include <string.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx\n", n, u); }
static void bp(const char *n, const double *p) { b(n, *p); }
struct S { double a, b; };
double g = 1.0;
int cnt;
static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const double c = 1.0 / 3.0;
    const double cb = c * 3.0;
    const double ce = (cnt++, 1.0 / 3.0);
    const double carr[2] = { 1.0 / 3.0, 2.0 / 3.0 };
    double arr[2] = { 1.0 / 3.0, 2.0 / 3.0 };
    const struct S cs = { 1.0 / 3.0, 2.0 / 3.0 };
    struct S s = { 1.0 / 3.0, 2.0 / 3.0 };
    double sarr[1] = { (cnt++, 1.0 / 3.0) };
    const double *pa = carr;
    const int ci = 3;
    const int ii = (int)(c * 3.0e16) % 7;
    b("r_c", c); bp("r_c_ptr", &c); b("r_cb", cb); bp("r_cb_ptr", &cb); b("r_ce", ce); printf("r_cnt %d\n", cnt);
    b("r_carr0", carr[0]); b("r_carr_p", pa[0]); bp("r_carr1_p", &carr[1]); b("r_arr0", arr[0]); bp("r_arr_p", &arr[0]);
    b("r_cs", cs.a); bp("r_cs_p", &cs.a); b("r_s", s.a); bp("r_s_p", &s.a); b("r_sarr", sarr[0]);
    printf("r_ii %d\n", ii);
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        b("r_c_down_block", c); b("r_c_down_expr", c * 3.0);
    }
    b("r_carr_idx", carr[ci - 3]);
    double copy;
    memcpy(&copy, &c, 8);
    b("r_c_memcpy", copy); b("r_c_deref", *&c);
    const double *pc = &c;
    printf("r_eq %d\n", *pc == c);
    switch (cnt) {
    case 2: printf("r_switch two\n"); break;
    default: printf("r_switch other %d\n", cnt); break;
    }
}
static void later(void) {
    const double c = 1.0 / 3.0;
    {
#pragma STDC FENV_ROUND FE_UPWARD
        const double k = 1.0 / 10.0 * 3.0;
        b("l_c_in_up", c); b("l_k", k);
    }
    const double n = 0.0 / 0.0;
    b("l_n", n);
}
static void access(void) {
#pragma STDC FENV_ACCESS ON
    const double n = 0.0 / 0.0;
    const double t = 1.0 / 3.0;
    b("a_n", n); bp("a_n_ptr", &n); b("a_t", t);
}
int main(void) { up(); later(); access(); return 0; }
