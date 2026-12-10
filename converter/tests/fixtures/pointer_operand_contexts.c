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
struct duo { int a; int b; };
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
    k = 1; printf("| offset %d\n", pair2((int)offsetof(struct duo, b), (int)(&base()[idx()] - a)));
    k = 1; printf("| addr-k %d\n", show_at(&k, &base()[idx()]));
    k = 1; printf("| step-k %d\n", sum2(g(), k++));
}

static int f1(int x) { return 100 + x; }
static int f2(int x) { return 200 + x; }
static int (*fp)(int) = f1;
static int setfp(void) { printf("setfp "); fp = f2; return 1; }
struct holder { int (*fp)(int); };
static struct holder hs;
static int seths(void) { printf("seths "); hs.fp = f2; return 1; }
static int (*tab[2])(int) = { f1, f1 };
static int settab(void) { printf("settab "); tab[0] = f2; return 1; }
static int seta(void) { printf("seta "); a[0] = 50; return 1; }
static int setk(void) { printf("setk "); k = 2; return 1; }
static int bump(void) { printf("bump "); k++; return 0; }
struct buf { char *b; int n; };
static char chars[8];
static struct buf bb = { chars, 0 };
static struct buf *pb = &bb;
static void reset(void) { for (int j = 0; j < 16; j++) a[j] = j + 1; p = a; }

/* the earlier operand of a subscript, of a dereferenced sum and of a call through a pointer (its
   base, C's left operand, its callee) is held ahead of what the later one hoists, as clang reads it
   first; an array object and a local whose address is never taken keep their spelling, and a pointer field
   beside a step of an integer field (`pb->b[pb->n++]`) keeps it under the sidecar's `strict_aliasing: true` */
static void operand_sites(void) {
    reset(); printf("| index %d\n", p[(step(), 0)]);
    reset(); printf("| deref-sum %d\n", *(p + (step(), 0)));
    reset(); printf("| paren-index %d\n", (p + 0)[(step(), 1)]);
    reset(); k = 1; printf("| deref-rev %d\n", *(k + (setk(), p)));
    reset(); p[(step(), 0)] = 70; printf("| store %d %d\n", a[0], a[2]);
    reset(); p[(step(), 0)] += 1; printf("| compound %d %d\n", a[0], a[2]);
    fp = f1; printf("| callee %d\n", fp((setfp(), 0)));
    fp = f1; printf("| deref-callee %d\n", (*fp)((setfp(), 0)));
    hs.fp = f1; printf("| member-callee %d\n", hs.fp((seths(), 0)));
    tab[0] = f1; printf("| table-callee %d\n", tab[(k = 1, 0)]((settab(), 0)));
    reset(); printf("| array %d\n", a[(seta(), 0)]);
    reset(); { int *lp = a; printf("| local %d\n", lp[(step(), 0)]); }
    reset(); k = 1; printf("| plain %d %d\n", p[k], fp(k));
    reset(); k = 0; printf("| effect %d\n", p[bump()]);
    pb->b[pb->n++] = 'x'; pb->b[(pb->b += 2, 0)] = 'y'; printf("| typed %s %d\n", chars, pb->n);
}

int main(void) {
    contexts();
    siblings();
    operand_sites();
    return 0;
}
