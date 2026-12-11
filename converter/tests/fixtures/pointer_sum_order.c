#include <stdio.h>
#include <stdint.h>

/* A pointer sum a function returns, read by the caller as an integer, whatever spells the sum: C's
   `p + n`, `n + p`, `p - n`, `&p[i]`, `&*(p + i)`, under a cast, in a `?:`, among other statements.
   The operands of a pointer sum or difference that both have an effect run left first, as clang
   runs them: `&base()[idx()]`, `base() + idx()`, `idx() + base()`, three calls, `base() - g3()` */
static int a[6] = { 1, 2, 3, 4, 5, 6 };
static int *r_sum(int *p) { return p + 1; }
static int *r_sub(int *p) { return p - 1; }
static int *r_commuted(int *p) { return 2 + p; }
static int *r_index(int *p) { return &p[3]; }
static int *r_deref_sum(int *p) { return &*(p + 4); }
static char *r_cast(int *p) { return (char *)(p + 1); }
static void *r_void(int *p) { return &p[2]; }
static int *r_cond(int *p, int c) { return c ? &p[1] : p; }
static int *r_two(int *p, int k) { if (k) return &p[k]; return p + 5; }
static int order[8];
static int n;
static int *base(void) { order[n++] = 1; return a; }
static int idx(void) { order[n++] = 2; return 3; }
static int *g3(void) { order[n++] = 3; return a; }
static void show(const char *what, int v) {
    printf("%s %d:", what, v);
    for (int i = 0; i < n; i++) printf(" %d", order[i]);
    printf("\n");
    n = 0;
}
int main(void) {
    uintptr_t b = (uintptr_t)a;
    printf("%ld %ld %ld %ld %ld\n", (long)((uintptr_t)r_sum(a) - b), (long)((uintptr_t)r_sub(&a[1]) - b),
        (long)((uintptr_t)r_commuted(a) - b), (long)((uintptr_t)r_index(a) - b), (long)((uintptr_t)r_deref_sum(a) - b));
    printf("%ld %ld %ld %ld %ld\n", (long)((uintptr_t)r_cast(a) - b), (long)((uintptr_t)r_void(a) - b),
        (long)((uintptr_t)r_cond(a, 1) - b), (long)((uintptr_t)r_two(a, 2) - b), (long)((uintptr_t)r_two(a, 0) - b));
    printf("%d %d\n", *r_index(a), *r_two(a, 0));
    int *p = &base()[idx()];
    show("addr-index", *p);
    int *q = base() + idx();
    show("c-sum", *q);
    int *r = idx() + base();
    show("c-sum-rev", *r);
    int k = 1;
    int *s = &a[0];
    int *t = &s[k++];
    printf("post %d %d\n", *t, k);
    int *u = &g3()[base()[idx()] - 4];
    show("three", *u);
    long m = (long)(base() - g3());
    show("diff", (int)m);
    int v = idx() + (int)(*g3());
    show("int-add", v);
    int *w = &g3()[idx()] - 1;
    show("sub-of-index", *w);
    return 0;
}
