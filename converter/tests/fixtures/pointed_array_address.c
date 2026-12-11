#include <stdio.h>
#include <stdint.h>

/* An array a pointer points at, `*p` or `p[i]` of `int (*p)[4]`, is reached without a read: its
   element's address `&(*p)[0]`, `&p[0][0]`, `&p[1][2]` and its decay `int *q = *p`, `p[1]` passed
   to an `int *` parameter are arithmetic on `p`, so a null `p` gives the offset (clang -O0, both
   sanitizers silent at offset 0). A read of an element, an array object's own element and `sizeof`
   keep their spellings */
static int (*volatile gp)[4];

static __attribute__((noinline)) int *inner0(int (*p)[4]) {
    return &(*p)[0];
}

static __attribute__((noinline)) int *row0(int (*p)[4]) {
    return &p[0][0];
}

static __attribute__((noinline)) int *decay(int (*p)[4]) {
    int *q = *p;
    return q;
}

static __attribute__((noinline)) int *row_decay(int (*p)[4]) {
    return p[1];
}

static long gap(int *e, int *base) {
    return (long)((uintptr_t)e - (uintptr_t)base);
}

int main(void) {
    int m[3][4] = { { 1, 2, 3, 4 }, { 5, 6, 7, 8 }, { 9, 10, 11, 12 } };
    int (*p)[4] = gp;
    printf("%lld %lld %lld\n", (long long)(uintptr_t)inner0(p), (long long)(uintptr_t)row0(p), (long long)(uintptr_t)decay(p));
    p = m;
    int *e = &(*p)[2];
    int *x = &p[1][2];
    int *q = *p;
    printf("%d %d %d %d %d\n", *inner0(p), *row0(p), *decay(p), *row_decay(p), *e + *x + *q);
    printf("%ld %ld %ld %ld\n", gap(x, &m[0][0]), gap(p[2], &m[0][0]), gap(row_decay(p), &m[0][0]), gap(&m[2][3], &m[0][0]));
    printf("%d %d %d\n", (int)sizeof(*p), (*p)[3] + p[2][1], m[1][1]);
    return 0;
}
