/* A tag's scope begins just after its tag in the specifier that defines it (C99 6.2.1p7): within one statement, the
   type operand of a `sizeof` or an `_Alignof` before the definition names the file-scope record, one after it the
   statement's, in an expression statement, a controlling expression, a `for`'s clauses and a declaration's
   declarators; an enumeration constant's scope begins after its enumerator. A later statement's typedef or member
   spelling the tag alone names the statement's record. */
#include <stdio.h>

struct T { char c; };
union U { char c; };
typedef struct T TT;
enum { A = 1 };

int main(void) {
    struct T o = { 'x' };
    int a, b, c, d, e, f = 0, g, h, k;
    { a = (int) sizeof(__typeof__(struct T)) + (int) sizeof(__typeof__(struct T { int a[3]; })); }
    { b = (int) sizeof(union U) + (int) sizeof(union U { int a[5]; }) * 10 + (int) sizeof(union U) * 1000; }
    { c = ((struct T *) &o)->c + (int) sizeof(struct T { int a[3]; }); }
    { d = (struct T){ 5 }.c + ((struct T { int a[3]; }){ { 1, 2, 3 } }).a[2]; }
    { e = (int) _Alignof(struct T) + (int) _Alignof(struct T { double x; }) * 10; }
    { g = (int) sizeof(struct T) * 100 + (int) sizeof(struct T { int a[3]; }) + (int) sizeof(struct T) * 1000; }
    { h = (int) sizeof(TT) + (int) sizeof(struct T[sizeof(struct T { int a; })]) * 10 + (int) sizeof(struct T) * 100; }
    if ((int) sizeof(struct T) + (int) sizeof(struct T { int a[3]; }) == 13) f += 1;
    while ((int) sizeof(struct T) + (int) sizeof(struct T { int a[4]; }) == 17 && f < 3) f += 2;
    switch ((int) sizeof(struct T) + (int) sizeof(struct T { int a[5]; })) { case 21: f += 10; break; default: break; }
    for (int i = (int) sizeof(struct T) + (int) sizeof(struct T { int a[6]; }); i < 27; i++) f += 100;
    for (int i = 0; i < (int) sizeof(struct T) + (int) sizeof(struct T { int a[2]; }) - 7; i += 2) f += 1000;
    for (int i = 0; i < 9; i += (int) sizeof(struct T) + (int) sizeof(struct T { int a[1]; })) f += 10000;
    { k = A + (int) sizeof(enum { A = 5, B = A }) * 10 + A * 100 + B * 1000; }
    printf("%d %d %d %d %d %d %d %d %d %d\n", a, b, c, d, e, f, g, h, k, A);
    struct T *p = &o, q = { 'z' }, *r = (struct T *) 0;
    printf("%d %d %d\n", p->c, q.c, r == 0);
    {
        unsigned long s = sizeof(struct T), t = sizeof(struct T { int a[3]; }), u = sizeof(struct T);
        printf("%lu %lu %lu\n", s, t, u);
    }
    {
        struct T *pp = &o, qq = (struct T){ 'w' };
        unsigned long v = sizeof(struct T) + sizeof((struct T { int a[2]; }){ { 1, 2 } }), w = sizeof(struct T);
        printf("%d %d %lu %lu\n", pp->c, qq.c, v, w);
    }
    {
        /* a later statement's typedef and member spell the tag alone: the statement's record */
        int n = (int) sizeof(struct T { int a[3]; });
        typedef struct T X;
        struct V { struct T t; } m;
        X x = { { 1, 2, 3 } };
        m.t = x;
        printf("%d %d %d %d\n", n, (int) sizeof(X), (int) sizeof m, m.t.a[2]);
    }
    return 0;
}
