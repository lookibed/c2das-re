/* A case label whose `__builtin_constant_p` sits under a builtin or an `offsetof` the dumper does
   not compute: Sema folds it, answering the call 0 (1 when its argument folds) wherever its text
   is spelled, in the label, a header's macro body or a macro naming the builtin alone. */
#include <stdio.h>
#include <stddef.h>
#include "p7_case_constant_p_sema.h"
struct S { int a[4]; int b; };
int builtin(int v) {
    switch (v) {
    case __builtin_popcount(__builtin_constant_p(v) + 6) + 10: return 1;
    case __builtin_popcount(__builtin_constant_p(3) + 6) + 20: return 2;
    case __builtin_popcount(CPN(v) + 6) + 30: return 3;
    case __builtin_popcount(CPM(v) + 6) + 40: return 4;
    case __builtin_popcount(CPM(5) + 6) + 50: return 5;
    case INSIDE(v): return 6;
    case INSIDE(7) + 1: return 10;
    case SPLIT(v): return 11;
    case __builtin_popcount(__builtin_constant_p(v) + __builtin_constant_p(")") * 2) + 130: return 13;
    case __builtin_popcount(__builtin_constant_p( // )
             v) + 6) + 120: return 12;
    case __builtin_popcount(__builtin_constant_p(
             v /* ) */ ) + 6) + 60: return 7;
    case __builtin_popcount(__builtin_constant_p(v) + 1) + 70 ... __builtin_popcount(__builtin_constant_p(1) + 1) + 71: return 8;
    case __builtin_popcount(CPM(v) + 6) + __builtin_popcount(CPM(3) + 6) * 10 + 200: return 9;
    default: return 0;
    }
}
int member(int v) {
    switch (v) {
    case __builtin_offsetof(struct S, a[__builtin_constant_p(v) + 1]) + 10: return 1;
    case offsetof(struct S, a[__builtin_constant_p(")") + 2]) + 80: return 2;
    default: return 0;
    }
}
int main(void) {
    for (int i = 0; i < 300; i++) {
        if (builtin(i) || member(i)) {
            printf("%d:%d,%d ", i, builtin(i), member(i));
        }
    }
    printf("\n");
    return 0;
}
