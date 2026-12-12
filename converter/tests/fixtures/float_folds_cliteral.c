#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
struct S { double x; };
struct T { double a[2]; };
static double byval(struct S s) { return s.x; }
static double byptr(const struct S *s) { return s->x; }
static void t(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    struct S s = (struct S){1.0 / 3.0};
    const struct S cs = (const struct S){1.0 / 3.0};
    struct S as;
    as = (struct S){1.0 / 3.0};
    const struct S *ps = &(struct S){1.0 / 3.0};
    double v = (double){1.0 / 3.0};
    const double cv = (const double){1.0 / 3.0};
    const double *pa = (const double[]){1.0 / 3.0, 2.0 / 3.0};
    struct T tt = (struct T){{1.0 / 3.0, 2.0 / 3.0}};
    double m = (struct S){1.0 / 3.0}.x;
    struct S w = {(struct S){1.0 / 3.0}.x};
    pb("cl_struct", s.x); pb("cl_cstruct", cs.x); pb("cl_assign", as.x); pb("cl_addr", ps->x);
    pb("cl_arg", byval((struct S){1.0 / 3.0})); pb("cl_argp", byptr(&(struct S){1.0 / 3.0}));
    pb("cl_scalar", v); pb("cl_cscalar", cv); pb("cl_arr0", pa[0]); pb("cl_arr1", pa[1]);
    pb("cl_t0", tt.a[0]); pb("cl_t1", tt.a[1]); pb("cl_member", m); pb("cl_inner", w.x);
}
int main(void) { t(); return 0; }
