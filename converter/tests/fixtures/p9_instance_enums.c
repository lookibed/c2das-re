/* enums two inclusions of one `.def` or one macro expansion define at one location, each its
   own instance: unnamed ones at file scope and in two functions, a named block one, one naming an
   array's bound, a record's member's and a typedef's, and unnamed ones one expansion defines twice
   at file scope, after a function, in a block, and in two functions */
#include <stdio.h>
#define PART 1
#define NAME A1
#define NAME2 A2
#define VAR va
#include "p9_instance_enums.def"
#undef NAME
#undef NAME2
#undef VAR
#define NAME B1
#define NAME2 B2
#define VAR vb
#include "p9_instance_enums.def"
#undef PART
#define TWO enum { C1 = 3 } x = C1; enum { C2 = 5 } y = C2;
TWO
#define ONE(n, v) enum { n = v } n##_v = n;
ONE(D1, 7) ONE(D2, 9)
#define E(n, v) enum { n = v }
#define FNS int f1(void) { E(X1, 4); return X1; } int f2(void) { E(X2, 5); return X2; }
FNS
int two_in_block(void) { TWO return x + y; }
int one_in_block(void) { ONE(G1, 11) ONE(G2, 13) return G1_v + G2_v; }
#define PART 2
int unnamed_f(void) {
#include "p9_instance_enums.def"
    return v; }
int unnamed_g(void) {
#include "p9_instance_enums.def"
    return v + 10; }
#undef PART
#define PART 3
int named_f(void) { int r = 0;
#define V 1
#include "p9_instance_enums.def"
#undef V
    return r; }
int named_g(void) { int r = 0;
#define V 2
#include "p9_instance_enums.def"
#undef V
    return r; }
#undef PART
#define PART 4
int bound_f(void) { int r = 0;
#define V 2
#include "p9_instance_enums.def"
#undef V
    return r; }
int bound_g(void) { int r = 0;
#define V 3
#include "p9_instance_enums.def"
#undef V
    return r; }
#undef PART
#define PART 5
struct S2 {
#define V 4
#include "p9_instance_enums.def"
#undef V
};
#undef PART
#define PART 6
int typedef_f(void) { int r = 0;
#define V 2
#include "p9_instance_enums.def"
#undef V
    return r; }
int typedef_g(void) { int r = 0;
#define V 7
#include "p9_instance_enums.def"
#undef V
    return r; }
#define LATE enum { L1 = 6 } lx = L1; enum { L2 = 7 } ly = L2;
LATE
int main(void) {
    struct S2 s;
    printf("%d %d %d %d %d\n", va, vb, A2 + B2, x + y, D1_v + D2_v);
    printf("%d %d %d %d\n", f1(), f2(), two_in_block(), one_in_block());
    printf("%d %d %d %d\n", unnamed_f(), unnamed_g(), named_f(), named_g());
    printf("%d %d %d %d %d %d\n", bound_f(), bound_g(), (int) sizeof(s.a), typedef_f(), typedef_g(), lx * 10 + ly);
    return 0;
}
