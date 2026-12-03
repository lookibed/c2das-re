/* a `typeof` of an object whose own declared type is a `typeof` under a declarator (`typeof (n) b[3]`),
   in the type operand of `sizeof`, `_Alignof`, `__alignof__` and `va_arg`, through a typedef, and in a
   declaration, a cast, a compound literal, a member, a parameter and `__builtin_types_compatible_p`: clang's
   desugared spelling of `typeof (b)` is `typeof (n)[3]`, while libclang's operand is `b` */
#include <stdio.h>
#include <stdarg.h>
static int sum4(int k, ...) {
    va_list ap;
    va_start(ap, k);
    int n = 0;
    __typeof__(n) b[3];
    __typeof__(va_arg(ap, __typeof__(b) *)) pb = 0;
    long v = va_arg(ap, __typeof__(b[0]));
    va_end(ap);
    return (int)v + (pb == 0);
}
struct M { int n; };
int t(int n) {
    __typeof__(n) b[3] = { 1, 2, 3 };
    __typeof__(n) c[2][2] = { { 1, 2 }, { 3, 4 } };
    __typeof__(b) d1 = { 4, 5, 6 };                          /* declaration */
    __typeof__(b) *pd = (__typeof__(b) *)&d1;                 /* cast */
    int lit = ((__typeof__(b)){ 7, 8, 9 })[2];               /* compound literal */
    typedef __typeof__(b) TB;                                 /* typedef */
    TB e = { 10, 11, 12 };
    struct { __typeof__(b) m; __typeof__(c[0]) m2; } s = { { 1 }, { 2 } }; /* member */
    int al = (int)_Alignof(__typeof__(b));
    int al2 = (int)__alignof__(__typeof__(c[1]));
    int sz = (int)sizeof(__typeof__(c)) + (int)sizeof(__typeof__(c[0]) *) + (int)sizeof(__typeof__(b)[2]);
    int same = __builtin_types_compatible_p(__typeof__(b), int[3]) * 10 + __builtin_types_compatible_p(__typeof__(b), int[9]);
    printf("%d %d %d %d %d %d %d %d %d %d %d\n", d1[2], (*pd)[1], lit, (int)sizeof(TB), e[2], (int)sizeof(s), al, al2, sz, same, sum4(0, (void *)0, 5L));
    return 0;
}
int g(int n) {
    __typeof__(n) b[2][2] = { [1][1] = 8 };
    return (int)sizeof(__typeof__(b[0])) * 100 + (int)sizeof(b[0]) + b[1][1];
}
int k(int n) {
    __typeof__(n) b[3];
    __typeof__(b[0]) e = 5;
    return (int)sizeof(__typeof__(b)) * 100 + (int)sizeof(e) * 10 + e;
}
int gn = 3;
__typeof__(gn) gb[3] = { 1, 2, 3 };
struct H { __typeof__(gb) m; __typeof__(gb[0]) k; };
static int par(__typeof__(gb) *x, __typeof__(gb[0]) y) { return (*x)[2] * 10 + y + (int)sizeof(*x); }
static int va(int k, ...) {
    va_list ap;
    va_start(ap, k);
    __typeof__(gb) *p = va_arg(ap, __typeof__(gb) *);
    va_end(ap);
    return (*p)[1];
}
int main(void) {
    t(1);
    printf("%d %d\n", g(1), k(1));
    struct H h = { { 4, 5, 6 }, 7 };
    printf("%d %d %d %d\n", par(&gb, 9), va(0, &h.m), h.k, (int)sizeof(__typeof__(h.m)) + (int)_Alignof(__typeof__(gb)) * 100);
    return 0;
}
