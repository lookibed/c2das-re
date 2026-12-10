#include <stdio.h>
#include <stdlib.h>

/* A store whose target's address needs only a never-addressed local or parameter holds nothing,
   whatever the right side calls or reads; one whose target loads a pointer or an index from memory
   the call may change, or names an addressed local, holds the call first, as clang runs it. A
   function-like macro's `[c_macro]` def spells its parameter as a local of its own */
struct A { int b; };
struct P { int f; struct A a; int arr[4]; int n; };
struct Q { struct P *p; };
static struct P gpv, other;
static struct P *gp = &gpv;
static int gi, a[4];
static int g1(int v) { return v + 1; }
static int g3(struct P *p) { return p->n + 3; }
static int g4(int *x) { return *x + 4; }
static int g5(void) { return 5; }
static int h1(struct Q *q) { q->p = &other; return 11; }
static int h2(void) { gi = 3; return 12; }
static int h3(void) { gp = &other; return 13; }
static int h4(struct P *p) { p->n = 2; return 14; }
static int h5(struct P **pp) { *pp = &other; return 15; }
typedef struct { char *buffer; unsigned long size; } Buf;
static char *grow(char *p, unsigned long n) { return realloc(p, n); }
#define RESIZE(b, n) ((b)->buffer = grow((b)->buffer, n), (b)->size = (n))
struct L { Buf *buff; };
static Buf bb0;
struct SP { Buf buff; };

static void parser(void) {
    struct SP sp = { { 0, 0 } };
    RESIZE(&sp.buff, 4);
    printf("parser %lu %d\n", sp.buff.size, sp.buff.buffer != 0);
    free(sp.buff.buffer);
}

static void run(struct P *pp, struct L *ls) {
    struct P *p = &gpv;
    p->f = g1(p->f);
    pp->f = g1(pp->f);
    p->a.b = g3(p);
    struct P s = { 0 };
    int x = 1;
    s.f = g4(&x);
    (*p).n = g5();
    printf("local %d %d %d %d %d\n", gpv.f, pp->f, gpv.a.b, s.f, gpv.n);
    struct Q q = { &gpv };
    struct Q *qp = &q;
    qp->p->f = h1(qp);
    a[gi] = h2();
    gp = &gpv;
    gp->f = h3();
    p->n = 0;
    p->arr[p->n] = h4(p);
    struct P *ap = &gpv;
    struct P **app = &ap;
    ap->arr[1] = h5(app);
    printf("held %d %d %d %d %d %d %d\n", gpv.f, other.f, a[0], a[3], gpv.arr[0], gpv.arr[2], other.arr[1]);
    RESIZE(ls->buff, 8);
    Buf *b = ls->buff;
    RESIZE(b, 16);
    printf("macro %lu %d\n", bb0.size, bb0.buffer != 0);
    free(bb0.buffer);
}

int main(void) {
    parser();
    struct L ls = { &bb0 };
    run(&other, &ls);
    return 0;
}
