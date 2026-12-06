/* twins one macro expansion spells (type traits, sizeof, _Alignof, offsetof, __builtin_constant_p) in
   initializer lists holding designations pair by their places in the object: array, member, nested,
   GNU range and old GNU member designators, items after a designation, elided and nested braces,
   unions, anonymous members, overriding items, nested ranges and ranges over rows, string items, a
   compound literal, a .def included twice; static and automatic */
#include <stdio.h>
#include <stddef.h>
struct R { char a; int b; short c; double d; };
enum { E0, E1, E2, E3 };
static int ga[] = { 5, 6 };
#define TT(T) __builtin_types_compatible_p(T, int)
#define TWO 2
/* array designators: enum, macro, expression; mixed positional; traits/sizeof/alignof/offsetof/constant_p */
#define L1 [E2] = TT(char) + 10, [0] = TT(int) + 20, TT(short) + 30, [TWO + 1] = TT(int) + 40
#define L2 [3] = sizeof(char), [1] = sizeof(double), sizeof(short), [0] = _Alignof(int)
#define L3 [2] = offsetof(struct R, a), [0] = offsetof(struct R, d), offsetof(struct R, b), [3] = offsetof(struct R, c)
#define L4 [1] = __builtin_constant_p(ga[0]), [0] = __builtin_constant_p(3), [3] = __builtin_constant_p(ga[1]), [2] = __builtin_constant_p(7)
static int s1[] = { L1 }; static int s2[] = { L2 }; static int s3[] = { L3 }; static int s4[] = { L4 };
/* field designators, nested paths, unions, struct in array in struct */
struct In { int x[3]; int y; };
union U { int first; long second; };
struct Out { int k; struct In in[2]; union U u; int z; };
#define L5 .z = sizeof(char), .in[1].x[2] = sizeof(short), .in[0].y = sizeof(int), sizeof(double), .k = sizeof(long long), .u.second = sizeof(int[3])
static struct Out s5 = { L5 };
/* GNU old field form */
struct P { int x, y; };
#define L6 y: offsetof(struct R, d), x: offsetof(struct R, b)
static struct P s6 = { L6 };
/* nested braces, string items */
struct N { char name[4]; struct P p; int w; };
#define L7 [1] = { "ab", { .y = TT(int), .x = TT(char) }, TT(long) }, [0] = { .w = TT(int), .name = "cd", .p = { TT(short), TT(int) } }
static struct N s7[] = { L7 };
/* brace elision after a designation */
#define L8 [1] = TT(int) + 1, TT(char) + 2, TT(int) + 3, [0].y = TT(int) + 4, TT(char) + 5
static struct P s8[3] = { L8 };
static void show(const char *tag, const int *a, int n) { printf("%s", tag); for (int i = 0; i < n; i++) printf(" %d", a[i]); printf("\n"); }
static void out5(const char *tag, struct Out *o) { printf("%s %d %d %d %d %d %d %d %d %d %ld %d\n", tag, o->k, o->in[0].x[0], o->in[0].y, o->in[1].x[0], o->in[1].x[1], o->in[1].x[2], o->in[1].y, o->in[0].x[1], o->in[0].x[2], o->u.second, o->z); }
static void out7(const char *tag, struct N *n) { for (int i = 0; i < 2; i++) printf("%s %s %d %d %d\n", tag, n[i].name, n[i].p.x, n[i].p.y, n[i].w); }
static void out8(const char *tag, struct P *p) { printf("%s %d %d %d %d %d %d\n", tag, p[0].x, p[0].y, p[1].x, p[1].y, p[2].x, p[2].y); }
static void forms(void) {
    int a1[] = { L1 }; int a2[] = { L2 }; int a3[] = { L3 }; int a4[] = { L4 };
    struct Out a5 = { L5 }; struct P a6 = { L6 }; struct N a7[] = { L7 }; struct P a8[3] = { L8 };
    show("s1", s1, 4); show("a1", a1, 4); show("s2", s2, 4); show("a2", a2, 4);
    show("s3", s3, 4); show("a3", a3, 4); show("s4", s4, 4); show("a4", a4, 4);
    out5("s5", &s5); out5("a5", &a5);
    printf("s6 %d %d a6 %d %d\n", s6.x, s6.y, a6.x, a6.y);
    out7("s7", s7); out7("a7", a7); out8("s8", s8); out8("a8", a8);
    int *c = (int[]){ L1 }; show("c1", c, 4);
    struct P *cp = (struct P[3]){ L8 }; out8("c8", cp);
}
#undef L1
#undef L2
#undef L3
#undef L4
#undef L5
#undef L6
#undef L7
#undef L8
#undef TT
#undef TWO
#define TT(T) __builtin_types_compatible_p(T, int)
#define L1 [4] = TT(char) + 10, [1 ... 3] = TT(int) + 20, [0] = TT(short) + 30, TT(int) + 40
static int r1[6] = { L1 };
#define L2 [2][1] = TT(char) + 1, [0 ... 1][0] = TT(int) + 2, [0][1] = TT(long) + 3
static int r2[3][2] = { L2 };
#define RANGE(a, b) [a ... b]
#define L3 RANGE(2, 3) = TT(int) + 5, [0] = TT(char) + 6
static int r3[4] = { L3 };
#define L4 [1] = TT(int) + 7, [1] = TT(char) + 8, [0] = TT(int) + 9
static int r4[2] = { L4 };
struct A { int k; union { int i; long l; }; int z; };
#define L5 .z = TT(int), .k = TT(char), .l = TT(int) + 2
static struct A r5 = { L5 };
union V { int first; long second; };
#define L6 [1] = { .second = TT(int) }, [0] = { TT(char) + 3 }
static union V r6[2] = { L6 };
static void ranges(void) {
    int a1[6] = { L1 }; int a2[3][2] = { L2 }; int a3[4] = { L3 }; int a4[2] = { L4 }; struct A a5 = { L5 }; union V a6[2] = { L6 };
    for (int i = 0; i < 6; i++) printf("%d/%d ", r1[i], a1[i]);
    for (int i = 0; i < 6; i++) printf("%d/%d ", r2[i / 2][i % 2], a2[i / 2][i % 2]);
    for (int i = 0; i < 4; i++) printf("%d/%d ", r3[i], a3[i]);
    printf("%d/%d %d/%d ", r4[0], a4[0], r4[1], a4[1]);
    printf("%d %ld %d / %d %ld %d ", r5.k, r5.l, r5.z, a5.k, a5.l, a5.z);
    printf("%d %ld %d %ld\n", r6[0].first, r6[1].second, a6[0].first, a6[1].second);
}
#undef L1
#undef L2
#undef L3
#undef L4
#undef L5
#undef L6
#undef RANGE
#undef TT
#define ITEM(i, T) [i] = __builtin_types_compatible_p(T, int) * 10 + (int)sizeof(T),
static int d1[] = {
#include "p9_designated_twins.def"
};
#undef ITEM
#define ITEM(i, T) [i] = __builtin_constant_p((T)1) + (int)_Alignof(T) * 100,
static int d2[] = {
#include "p9_designated_twins.def"
};
static void def(void) {
#undef ITEM
#define ITEM(i, T) [i] = __builtin_types_compatible_p(T, short) * 10 + (int)sizeof(T),
    int a1[] = {
#include "p9_designated_twins.def"
    };
    struct P { int x, y; };
#define LC (struct P[]){ [1] = { .y = __builtin_types_compatible_p(int, int) }, [0].y = __builtin_types_compatible_p(char, int) + 9 }
    struct P *cp = LC;
    printf("%d %d %d %d %d %d %d %d %d %d %d %d %d\n", d1[0], d1[1], d1[2], d2[0], d2[1], d2[2], a1[0], a1[1], a1[2], cp[0].x, cp[0].y, cp[1].x, cp[1].y);
}
#undef ITEM
#undef LC
#define TT(T) __builtin_types_compatible_p(T, int)
#define RANGE(a, b) [a ... b]
#define AT(a, b, c) [a][b ... c]
/* ranges over rows: bounds a macro spells apart, the range in the second designator; nested ranges
   of braced lists overridden in part; a range of a braced list overridden in part */
#define M1 RANGE(0, 1)[1] = TT(int) + 1, [2][0] = TT(char) + 2
#define M2 AT(2, 0, 1) = TT(int) + 1, [0][1] = TT(char) + 2
#define M3 [0 ... 2] = { [1 ... 2] = TT(char) + 1, [0] = TT(int) + 4 }, [0][1] = TT(int) + 2, [0][2] = TT(short) + 5, [1][1] = TT(int) + 6, [2] = { TT(long) + 7 }
struct Q { int x, y; };
#define M4 [0 ... 2] = { TT(int) + 1, TT(char) + 2 }, [1].y = TT(int) + 3
static int m1[3][2] = { M1 }; static int m2[3][2] = { M2 }; static int m3[3][3] = { M3 }; static struct Q m4[3] = { M4 };
static void rows(void) {
    int b1[3][2] = { M1 }; int b2[3][2] = { M2 }; int b3[3][3] = { M3 }; struct Q b4[3] = { M4 };
    for (int i = 0; i < 6; i++) printf("%d/%d %d/%d ", m1[i / 2][i % 2], b1[i / 2][i % 2], m2[i / 2][i % 2], b2[i / 2][i % 2]);
    for (int i = 0; i < 9; i++) printf("%d/%d ", m3[i / 3][i % 3], b3[i / 3][i % 3]);
    for (int i = 0; i < 3; i++) printf("%d %d/%d %d ", m4[i].x, m4[i].y, b4[i].x, b4[i].y);
    printf("\n");
}
#undef TT
#undef RANGE
#undef AT
#undef M1
#undef M2
#undef M3
#undef M4
int main(void) {
    forms();
    ranges();
    def();
    rows();
    return 0;
}
