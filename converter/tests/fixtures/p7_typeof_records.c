/* A record a `typeof`, a `sizeof`, a cast or a parameter list defines, at file scope and in a block, one definition for
   two variables and one nested in another: clang's dump writes no declaration of one in a block, and each is a das struct
   all the same. */
#include <stdio.h>
__typeof__(struct { int a; int b; }) g = { 5, 6 };
__typeof__(struct { int a; }) x, y;
static int pick(struct { int a; } *p) { return p ? 1 : 2; }
int main(void) {
    __typeof__(struct { int a; int b; }) v = { 3, 4 };
    struct { int h; } plain = { 8 };
    __typeof__(struct { int c; }) *pw = 0;
    void (*cb)(__typeof__(struct { int d; }) *) = 0;
    __typeof__(struct { short e; }) m, n;
    __typeof__(union { int i; unsigned char c[4]; }) u;
    __typeof__(struct { struct { char k; } in; int w; }) nest = { { 'k' }, 9 };
    int s = (int) sizeof(__typeof__(struct { int a; char b; }));
    int s2 = (int) sizeof(struct { int a; char b; char c[5]; });
    void *p = &v;
    int q = ((__typeof__(struct { int z; }) *) p)->z + ((struct { int z; } *) p)->z;
    x.a = 1; y.a = 2; m.e = 3; n.e = 4; u.i = 0x01020304;
    printf("%d %d %d %d %d\n", v.a + v.b, g.a + g.b, x.a + y.a, pw == 0, cb == 0);
    printf("%d %d %d %d %d %d %d\n", m.e + n.e, (int) sizeof u, u.i, nest.in.k, nest.w, s, s2);
    printf("%d %d %d\n", q, plain.h, pick(0));
    return 0;
}
