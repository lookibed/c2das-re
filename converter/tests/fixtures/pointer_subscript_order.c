#include <stdio.h>

/* C's `i[p]` is `p[i]`, and clang evaluates the two operands in the order the source writes them:
   `idx()[base()]` calls `idx()` first, `step()[p]` moves the global `p` before `p` is read. Each
   row has its control in the ordinary order `p[i]` */
static int a[8] = { 1, 2, 3, 4, 5, 6, 7, 8 };
static int m[2][4] = { { 1, 2, 3, 4 }, { 5, 6, 7, 8 } };
static int *p = a;
static int step(void) { p += 2; return 1; }
static int idx(void) { printf("idx "); return 1; }
static int *base(void) { printf("base "); return a; }
static int (*rows(void))[4] { printf("rows "); return m; }

int main(void) {
    int *r = &idx()[base()];
    printf("| rev-addr %d\n", *r);
    r = &base()[idx()];
    printf("| addr %d\n", *r);
    int v = idx()[base()];
    printf("| rev-read %d\n", v);
    v = base()[idx()];
    printf("| read %d\n", v);
    idx()[base()] = 9;
    printf("| rev-store %d\n", a[1]);
    base()[idx()] = 2;
    printf("| store %d\n", a[1]);
    idx()[base()] += 1;
    printf("| rev-compound %d\n", a[1]);
    base()[idx()] -= 1;
    printf("| compound %d\n", a[1]);
    v = ++idx()[base()];
    printf("| rev-step %d\n", v);
    v = --base()[idx()];
    printf("| step %d\n", v);
    int *q = idx()[rows()];
    printf("| rev-decay %d\n", *q);
    q = rows()[idx()];
    printf("| decay %d\n", *q);
    p = a;
    int *w = &step()[p];
    printf("rev-addr-step %d\n", *w);
    p = a;
    w = &p[step()];
    printf("addr-step %d\n", *w);
    p = a;
    v = step()[p];
    printf("rev-read-step %d\n", v);
    p = a;
    v = p[step()];
    printf("read-step %d\n", v);
    p = a;
    step()[p] = 40;
    printf("rev-store-step %d %d\n", a[1], a[3]);
    p = a;
    p[step()] = 20;
    printf("store-step %d %d\n", a[1], a[3]);
    p = a;
    step()[p] += 100;
    printf("rev-compound-step %d %d\n", a[1], a[3]);
    return 0;
}
