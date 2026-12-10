#include <stdio.h>

/* One operand of a pointer sum or difference has an effect and the other reads what it writes: C's
   left operand runs first, as clang runs it, whichever of the two has the effect and whichever is
   the pointer: `step()` moves the global `p`, `base()` and `top()` set the global `k`. A local whose
   address is never taken and a constant are left in place: nothing the other operand does
   changes them */
static int a[8] = { 1, 2, 3, 4, 5, 6, 7, 8 };
static int *p = a;
static int k;
static int step(void) { p += 2; return 1; }
static int *base(void) { k = 3; return a; }
static int *top(void) { k = 3; return &a[7]; }
static int *ret_index(void) { return &p[step()]; }
static int *ret_sum(void) { return p + step(); }
static int *ret_sub(void) { return p - step(); }

int main(void) {
    int *lp = a;
    int n = 1;
    p = a;
    int *q = &p[step()];
    printf("addr-index %d\n", *q);
    p = a;
    printf("ret-addr-index %d\n", *ret_index());
    p = a;
    int *v = &p[step()] - 1;
    printf("addr-index-sub %d\n", *v);
    p = &a[4];
    int *w = &p[-step()];
    printf("addr-index-neg %d\n", *w);
    k = 1;
    int *x = &base()[k];
    printf("addr-base %d\n", *x);
    k = 1;
    int *y = &top()[-k];
    printf("addr-top-neg %d\n", *y);
    p = a;
    int *s = p + step();
    printf("sum %d\n", *s);
    p = a;
    printf("ret-sum %d\n", *ret_sum());
    k = 1;
    int *t = base() + k;
    printf("sum-base %d\n", *t);
    k = 1;
    int *u = k + base();
    printf("sum-rev %d\n", *u);
    p = &a[4];
    int *d = p - step();
    printf("sub %d\n", *d);
    p = &a[4];
    printf("ret-sub %d\n", *ret_sub());
    k = 1;
    int *e = top() - k;
    printf("sub-top %d\n", *e);
    k = 1;
    printf("diff %d\n", (int)(top() - (a + k)));
    p = a;
    printf("diff-p %d\n", (int)(p - (a + step())));
    p = a;
    int *f = lp + step();
    printf("local-left %d\n", *f);
    int *g = 1 + base();
    printf("const-left-rev %d\n", *g);
    int *h = base() + n;
    printf("local-right %d\n", *h);
    return 0;
}
