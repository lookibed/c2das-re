#include <stdio.h>

/* `&*E` is `E` (C11 6.5.3.2p3): neither operator is evaluated, so `&*p` of a null `p` is null, `&*f()`
   calls once, `&*p++` steps once, `&**pp` reads `*pp` only; through a cast, of a function pointer and
   of an array (its first element's address) alike */
struct r {
    int x;
    int y;
};

typedef int (*fn)(int);

static int calls;
static int cell = 7;

static int inc(int v) {
    return v + 1;
}

static __attribute__((noinline)) int *pass(int *p) {
    return &*p;
}

static int *get(void) {
    calls++;
    return &cell;
}

static __attribute__((noinline)) int *call_once(void) {
    return &*get();
}

static __attribute__((noinline)) struct r *through_cast(void *q) {
    return &*(struct r *) q;
}

static __attribute__((noinline)) fn fun(fn f) {
    return &*f;
}

static __attribute__((noinline)) int *inner(int **pp) {
    return &**pp;
}

int main(void) {
    int a[3] = { 1, 2, 3 };
    struct r rv = { 4, 5 };
    int *first = &*a;
    int *s = a;
    int *t = &*s++;
    int *np = 0;
    printf("%d %d %d\n", pass(0) == 0, *pass(&a[1]), *call_once());
    printf("%d\n", calls);
    printf("%d %d\n", through_cast(0) == 0, through_cast(&rv)->y);
    printf("%d %d\n", fun(inc)(4), fun(0) == 0);
    printf("%d %d %d %d\n", *first, first == a, *t, *s);
    printf("%d %d\n", inner(&np) == 0, *inner(&s));
    return 0;
}
