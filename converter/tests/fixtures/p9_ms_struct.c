/* `ms_struct` records under clang's layout: bit-fields of different declared types adjacent,
   zero-width bit-fields, `ms_struct` with `packed`, an ms_struct record holding a normal one and
   the reverse, `#pragma ms_struct on` and `off`, and the attribute after the closing brace */
#include <stdio.h>
#include <stddef.h>
struct __attribute__((ms_struct)) M1 { char a : 3; short b : 5; int c : 7; long long d : 9; char e; };
struct __attribute__((ms_struct)) M2 { int a : 3; int : 0; char b : 2; char : 0; int c; };
struct __attribute__((ms_struct, packed)) M3 { char a : 1; int b : 3; char c; };
struct __attribute__((ms_struct)) M4 { char x; struct N { char a : 1; int b : 3; } n; char y; };
struct T8 { char a : 1; int b : 3; char c; } __attribute__((ms_struct));
struct O { char x; struct __attribute__((ms_struct)) I { char a : 1; int b : 3; char c; } in; char y : 2; int z : 4; };
#pragma ms_struct on
struct P1 { char a : 1; int b : 3; char c; };
#pragma ms_struct off
struct P2 { char a : 1; int b : 3; char c; };
int main(void) {
    struct M1 m1 = { 0 }; m1.a = 3; m1.b = -7; m1.c = 50; m1.d = -200; m1.e = 9;
    struct M2 m2 = { 0 }; m2.a = -2; m2.b = 1; m2.c = 77;
    struct M3 m3 = { 0 }; m3.a = 1; m3.b = 3; m3.c = 5;
    struct M4 m4 = { 0 }; m4.x = 1; m4.n.a = 1; m4.n.b = -3; m4.y = 2;
    struct O o = { 0 }; o.x = 4; o.in.a = 1; o.in.b = 2; o.in.c = 6; o.y = 1; o.z = -5;
    struct P1 p1 = { 0 }; p1.a = 1; p1.b = -1; p1.c = 7;
    struct P2 p2 = { 0 }; p2.a = 1; p2.b = -1; p2.c = 7;
    printf("%d %d %d %d %d %d %d\n", (int)sizeof(m1), m1.a, m1.b, m1.c, (int)m1.d, m1.e, (int)offsetof(struct M1, e));
    printf("%d %d %d %d %d\n", (int)sizeof(m2), m2.a, m2.b, m2.c, (int)offsetof(struct M2, c));
    printf("%d %d %d %d %d\n", (int)sizeof(m3), m3.a, m3.b, m3.c, (int)offsetof(struct M3, c));
    printf("%d %d %d %d %d %d\n", (int)sizeof(m4), (int)sizeof(struct N), m4.x, m4.n.a, m4.n.b, m4.y);
    printf("%d %d %d %d %d %d %d %d\n", (int)sizeof(o), (int)offsetof(struct O, in), (int)sizeof(struct I), o.in.a, o.in.b, o.in.c, o.y, o.z);
    printf("%d %d %d %d %d %d %d %d\n", (int)sizeof(p1), (int)offsetof(struct P1, c), p1.a, p1.b, p1.c, (int)sizeof(p2), (int)offsetof(struct P2, c), p2.b);
    printf("%d %d\n", (int)sizeof(struct T8), (int)offsetof(struct T8, c));
    return 0;
}
