/* A record a statement expression's block defines inside a `typeof`, which libclang meets in a declaration statement
   and clang's dump does not write: anchored where it is first used, as an automatic, a `static` local, a nested record,
   a union, a pointer, an array, a `sizeof`'s or a cast's `typeof`, and a named record whose tag a file-scope record
   shares, which the variable names past the statement expression's block while the file's record is in scope again; a statement
   expression's record outside a `typeof` is declared once. */
#include <stdio.h>
struct T { char c; };
static int other(void) {
    __typeof__(({ struct { int a; } t = { 1 }; t; })) w = { 6 };
    __typeof__(({ union { int a; char c; } u = { 1 }; u; })) *pu = 0;
    __typeof__(({ struct { int a[2]; } r = { { 1, 2 } }; r; })) arr[2] = { { { 7, 8 } }, { { 9, 10 } } };
    return w.a * 1000 + (pu == 0) * 100 + arr[1].a[0];
}
static int shared_tag(void) {
    __typeof__(({ struct T { int a; double d; } t = { 1, 2.5 }; t; })) w = { 3, 4.5 };
    struct T after = { 7 };
    return w.a * 1000 + (int) sizeof w * 10 + after.c;
}
static int plain(void) {
    int v = 0, u = 0;
    ({ struct { int a; } r = { 4 }; v = r.a; });
    ({ struct T { int a; double d; } q = { 5, 1.5 }; struct T z = q; u = z.a; });
    struct T after = { 3 };
    return v * 100 + u * 10 + after.c;
}
int main(void) {
    __typeof__(({ struct { int a; } t = { 1 }; t; })) w = { 2 };
    static __typeof__(({ struct { int a; } r = { 1 }; r; })) s;
    s.a += 5;
    __typeof__(({ struct { struct { short x; long y; } in; int z; } q = { { 1, 2 }, 3 }; q; })) n = { { 4, 5 }, 6 };
    int size = (int) sizeof(__typeof__(({ struct { char c[11]; } k = { "abc" }; k; })));
    long v = 9;
    long *pv = (__typeof__(({ struct { long *p; } h = { 0 }; h.p; }))) &v;
    printf("%d %d %d %ld %d %d %ld\n", w.a, s.a, n.in.x, n.in.y, n.z, size, *pv);
    printf("%d %d %d\n", other(), shared_tag(), plain());
    return 0;
}
