/* Dumper A's condition folds in initializer list items (ARCHITECTURE_DUMPER_FOLDS.md, condition folds): a missing
   field, an array filler, designated items out of order, brace elision, nested and compound literal lists, a call
   beside the fold; designated items one macro spells out of order (q) and an item a designator path of more than
   one level names (np.s.b, dp[1].s.a) the dump pairs to no item and leaves to run time: the `dl` line, which differs
   upward (q[0] is direction-independent). X is 1 upward (folded), 0 to nearest. */
#include <stdio.h>
static int f(int v) { return v; }
struct S { int a, b; };
struct T { struct S s; int c; };
struct U { int m[2]; };
#define X (1.0 / 3 * 3 != 1)
#define Q(a) ((a) / 3 * 3 > 1)
#define BODY \
    struct S s = { X && f(1) }; \
    int a[3] = { [2] = X && f(1) }; \
    int b[2] = { [1] = X ? f(3) : 4, [0] = 2 }; \
    struct S c = (struct S){ X ? f(3) : 4 }; \
    struct T t = { { X ? f(5) : 6, 7 }, 8 }; \
    struct U u = { X ? f(1) : 2, X ? 3 : 4 }; \
    int e[4] = { X ? f(1) : 2 }; \
    struct S g = { .b = X ? f(1) : 2 }; \
    struct T h = { .s = { .b = X ? f(1) : 2 }, .c = X ? 5 : 6 }; \
    struct S k = { X ? 1 : 2 }; \
    int m[2] = { [1] = X ? 1 : 2 }; \
    int q[2] = { [1] = Q(1.0) ? f(1) : 2, [0] = Q(0.3) ? f(3) : 4 }; \
    struct T np = { .s.b = X ? f(1) : 2, .c = X ? 5 : 6 }; \
    struct T dp[2] = { [1].s.a = X ? f(1) : 2, [0] = { .c = X ? 5 : 6 } }; \
    printf("%s %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n", \
           mode, s.a, s.b, a[2], b[0], b[1], c.a, \
           c.b, t.s.a, t.c, u.m[0], u.m[1], e[0], e[3], g.a, g.b, h.s.a, h.s.b, h.c, k.a, k.b, m[0], m[1], q[0]); \
    printf("%s dl %d %d %d %d %d %d\n", mode, np.s.a, np.s.b, np.c, dp[1].s.a, dp[0].c, q[1]);
static void m_u(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const char *mode = "u";
    BODY
}
static void m_n(void) {
    const char *mode = "n";
    BODY
}
int main(void) {
    m_u();
    m_n();
    return 0;
}
