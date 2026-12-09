#include <stddef.h>
#include <stdio.h>

/* C's left operand of a pointer sum held in a temporary ahead of the statement (pointer_operand_order.c)
   runs where C runs it: not at all in an operand C skips (a `?:` arm, the right side of `&&` and
   `||`, an `else if` condition, another `case`), every time in a loop's condition and step, and
   after the operands C evaluates before it in the same call or operator (`show2(step(), &p[step()])`,
   `first() + (long)(base() + idx())`), which are held ahead of it in C's order; one that nothing
   changes (a string literal, `offsetof`, an object's address) stays in place, and an operand held
   ahead of any other hoist keeps C's order (`sum2(g(), k++)`). Each case prints the calls it made,
   then what it reached */
static int a[16] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
static int *p = a;
static int k;
static int step(void) { printf("step "); p += 2; return 1; }
static int *base(void) { printf("base "); k = 3; return a; }
static int idx(void) { printf("idx "); return k; }
static int g(void) { printf("g "); k = 5; return 0; }
static int *f(void) { printf("f "); k = 7; return a; }
static int h(void) { printf("h "); k = 9; return 1; }
static int kset(void) { printf("kset "); k = 6; return 2; }
static long first(void) { printf("first "); return 10; }
static int show2(int x, int *y) { return x * 100 + *y; }
static int show_at(int *x, int *y) { return *x * 100 + *y; }
static int pair2(int x, int y) { return x * 100 + y; }
static int sum2(int x, int y) { return x * 100 + y; }
struct pair { int a; int b; };
#define AT(q, i) (&(q)[i])
static int *ret_cond(int c) { return c ? base() + idx() : 0; }
static int *ret_macro(void) { return AT(base(), idx()); }

static void contexts(void) {
    int *q = &a[15];
    int *r = q;
    int n;
    for (int c = 0; c < 2; c++) {
        k = 1; r = c ? &base()[idx()] : q; printf("| cond%d %d\n", c, *r);
        k = 1; r = q; if (c && (r = &base()[idx()])) n = 1; printf("| land%d %d\n", c, *r);
        k = 1; r = q; if (c || (r = base() + idx())) n = 1; printf("| lor%d %d\n", c, *r);
        k = 1; r = q; if (c) printf("then "); else if ((r = &base()[idx()]) != 0) printf("elif "); printf("| elif%d %d\n", c, *r);
        k = 1; r = q; switch (c) { case 0: r = &base()[idx()]; break; case 1: printf("one "); break; } printf("| case%d %d\n", c, *r);
        k = 1; r = ret_cond(c); printf("| ret%d %d\n", c, r ? *r : -1);
    }
    p = a; n = 0;
    while (n < 3 && *(r = &p[step()]) > 0) { n++; printf("[%d] ", *r); }
    printf("| while\n");
    p = a;
    for (n = 0, r = a; n < 3; n++, r = &p[step()]) printf("[%d] ", *r);
    printf("| for\n");
    p = a; n = 0;
    do { n++; } while (n < 3 && *(r = p + step()) > 0);
    printf("| do %d\n", *r);
    k = 1; r = (g(), &base()[idx()]); printf("| comma %d\n", *r);
    k = 1; { int *a1 = f(), *b1 = &base()[idx()]; printf("| decl %d %d\n", *a1, *b1); }
    k = 1; r = ret_macro(); printf("| macro %d\n", *r);
    { static int *sp = &a[2]; static int *sq = a + 3; printf("| static %d %d\n", *sp, *sq); }
}

static void siblings(void) {
    int *r;
    long v;
    p = a; printf("| arg-step %d\n", show2(step(), &p[step()]));
    k = 1; printf("| arg-base %d\n", show2(kset(), base() + k));
    k = 1; printf("| arg-idx %d\n", show2(kset(), &base()[idx()]));
    p = a; printf("| lib-args %d %d\n", step(), *(p + step()));
    k = 1; v = first() + (long)(base() + idx()) - (long)a; printf("| binary %ld\n", v);
    k = 1; int x; x = g(), r = &base()[idx()]; printf("| comma %d %d\n", x, *r);
    k = 1; r = &base()[idx()] + h(); printf("| sum-h %d\n", *r);
    p = a; v = (long)step() + (long)(p + step()) - (long)a; printf("| plus-step %ld\n", v);
    k = 1; printf("| offset %d\n", pair2((int)offsetof(struct pair, b), (int)(&base()[idx()] - a)));
    k = 1; printf("| addr-k %d\n", show_at(&k, &base()[idx()]));
    k = 1; printf("| step-k %d\n", sum2(g(), k++));
}

int main(void) {
    contexts();
    siblings();
    return 0;
}
