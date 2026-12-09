#include <stdio.h>

/* `&p[i]` of a pointer is `p + i`: no element is read, so `&v5[0]` of a null `v5` stays null
   (gcc-torture pr15296), `&*(p + i)` is the sum itself, and an index steps by elements, a negative
   one included, whatever the pointee: a record, a function pointer, a row pointer, an `int a[]`
   parameter. An array's element and the address one past its end keep their spelling */
struct s {
    int **m0;
};

struct r {
    int x;
    int y;
};

typedef int (*fn)(int);

static int inc(int v) {
    return v + 1;
}

static int dbl(int v) {
    return v * 2;
}

static __attribute__((noinline)) int **first(struct s *b) {
    int **v5 = b->m0;
    return &v5[0];
}

static __attribute__((noinline)) int **sum_first(struct s *b) {
    int **w5 = b->m0;
    return &*(w5 + 0);
}

static int sum_param(int a[], int n) {
    int *e = &a[n];
    int s = 0;
    for (int *q = &a[0]; q != e; q++) {
        s += *q;
    }
    return s;
}

int main(void) {
    struct s s = { 0 };
    int a[4] = { 1, 2, 3, 4 };
    int *p = a;
    int *q = &p[3];
    int k = 2;
    struct r rs[3] = { { 1, 2 }, { 3, 4 }, { 5, 6 } };
    struct r *rp = rs;
    fn ft[2] = { inc, dbl };
    fn *fp = ft;
    int m[2][3] = { { 1, 2, 3 }, { 4, 5, 6 } };
    int *rows[2] = { m[0], m[1] };
    int **pp = rows;
    int *end = &a[4];
    printf("%d %d %d %d\n", first(&s) == 0, *&p[k], (int) (&p[3] - &p[1]), *&q[-2]);
    printf("%d %d %d %d %d\n", (&rp[1])->y, (*&fp[1])(5), *&pp[1][2], sum_param(a, 4), (int) (end - &a[0]));
    printf("%d\n", sum_first(&s) == 0);
    return 0;
}
