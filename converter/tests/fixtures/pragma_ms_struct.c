#include <stdio.h>
#include <stddef.h>
#define ON on
#pragma ms_struct ON
struct A { char a : 4; int b : 4; char c; };
struct B { int a : 3; int b : 5; int c : 24; char d; };
struct C { char a : 3; int : 0; char b; };
struct D { char a; int : 0; char b; };
struct E { int : 18; int : 0; _Bool m : 1; long long n; char o; };
struct F { short a : 4; char : 6; char b : 1; long long c : 40; struct A inner; };
union U { int a : 7; char b; };
#pragma pack(2)
struct P { char a : 2; long long b : 40; char c; };
#pragma pack()
struct L;
#pragma ms_struct=on
#pragma ms_struct bogus
#pragma ms_struct on x
#pragma ms_struct
#pragma ms_struct reset
struct L { char a : 4; int b : 4; };
struct G { char a : 4; int b : 4; };
#pragma ms_struct on
#pragma ms_struct off
struct H { char a : 4; int b : 4; };
#pragma options align=packed
#pragma options align=natural
struct J { char a; int b; };
#pragma options align=reset
#pragma options align=power
#pragma options align=native
#pragma options align=reset
#pragma options align=reset
#pragma options align=reset
#pragma options align=bogus
#pragma options align=packed x
#pragma options align
#pragma options x
#pragma options=x
#pragma options
#pragma options align=
struct K { char a; int b; };
int sum(void) {
#pragma ms_struct on
    struct M { char a : 4; int b : 4; } m = { 5, 6 };
    int r = m.a + m.b;
#pragma ms_struct off
    struct N { char a : 4; int b : 4; } n = { 1, 2 };
    return r * 100 + (int)sizeof m * 10 + (int)sizeof n + n.a;
}
int main(void) {
    struct A a = { 3, -2, 'x' };
    struct B b = { 1, 2, 3, 4 };
    struct E e = { 1, 5, 6 };
    struct F f = { 7, 1, 1000000, { 1, 2, 3 } };
    struct P p = { 1, 123456789, 9 };
    printf("%d %d %d %d %d %d %d %d\n", (int)sizeof(struct A), (int)offsetof(struct A, c), (int)sizeof(struct B), (int)sizeof(struct C),
           (int)offsetof(struct C, b), (int)sizeof(struct D), (int)sizeof(struct E), (int)offsetof(struct E, n));
    printf("%d %d %d %d %d %d %d %d\n", (int)sizeof(struct F), (int)offsetof(struct F, inner), (int)sizeof(union U), (int)sizeof(struct P),
           (int)offsetof(struct P, c), (int)sizeof(struct L), (int)sizeof(struct G), (int)sizeof(struct H));
    printf("%d %d %d\n", (int)offsetof(struct J, b), (int)offsetof(struct K, b), (int)sizeof(struct J));
    printf("%d %d %c %d %d %d %d %d %d %lld %d %d\n", a.a, a.b, a.c, b.a + b.b + b.c + b.d, e.m + (int)e.n + e.o, f.a, f.b, (int)f.c, f.inner.b, (long long)p.b, p.c, sum());
    return (int)sizeof(struct A) + (int)sizeof(struct E);
}
