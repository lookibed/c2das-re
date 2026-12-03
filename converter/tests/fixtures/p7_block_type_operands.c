/* An enum a `typeof`, a `sizeof`, a cast, a parameter list or a statement expression's block in a `typeof` defines in a
   block, and a record or an enum a block typedef's `typeof` defines, which clang's dump declares nowhere: each is
   anchored where it is first used, and a statement expression's enum outside a `typeof` is declared once; the same
   forms at file scope, where the dump declares them. */
#include <stdio.h>
typedef __typeof__(struct { int a; short b; }) FileRec;
typedef __typeof__(union { int i; char c[6]; }) FileUnion;
typedef __typeof__(enum { FA = 5, FB }) FileEnum;
__typeof__(enum { GA = 11, GB }) file_e = GB;
static int enums(void) {
    __typeof__(enum { RA = 3, RB }) e = RB;
    int size = (int) sizeof(enum { SA = 20, SB });
    int cast = (enum { CA = 30, CB }) 31 == CB;
    int (*fp)(enum { PA = 40, PB } p) = 0;
    __typeof__(({ enum { XA = 50, XB } x = XB; x; })) xv = 51;
    return (int) e * 1000000 + RA * 100000 + size * 1000 + (SB + CA) + cast * 10 + (fp == 0) + (int) xv;
}
static int typedefs(void) {
    typedef __typeof__(struct { int a; }) T;
    typedef __typeof__(union { int i; char c[5]; }) U;
    typedef __typeof__(enum { TA = 7, TB }) E;
    T t = { 4 };
    U u;
    u.i = 0;
    u.c[0] = 9;
    E e = TB;
    return t.a * 10000 + (int) sizeof(U) * 1000 + u.c[0] * 100 + (int) e * 10 + TA;
}
static int stmt_block(void) {
    int v = 0;
    ({ enum { BA = 60, BB } b = BB; v = (int) b; });
    return v;
}
int main(void) {
    FileRec r = { 1, 2 };
    FileUnion fu;
    fu.i = 3;
    FileEnum fe = FB;
    printf("%d %d %d\n", enums(), typedefs(), stmt_block());
    printf("%d %d %d %d %d %d %d\n", r.a, r.b, fu.i, (int) sizeof(FileUnion), (int) fe, FA, (int) file_e + GA);
    return 0;
}
