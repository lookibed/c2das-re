/* a const enum local whose reads clang folds in each FENV_ROUND direction; FENV_ACCESS ON folds none */
#include <stdio.h>
enum E { E0, E1, E2 };
#define T3 (1.0 / 3.0 * 3.0)
#define FAMILY(t) \
    const enum E e = (enum E)T3; \
    const enum E ec = T3 < 1.0 ? E2 : E1; \
    printf("%s e %d ec %d\n", t, (int)e, (int)ec)
static void nearest(void) { FAMILY("near"); }
static void up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    FAMILY("up");
}
static void down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    FAMILY("down");
}
static void zero(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    FAMILY("zero");
}
#pragma STDC FENV_ACCESS ON
static void acc_down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    FAMILY("acc_down");
}
#pragma STDC FENV_ACCESS OFF
int main(void) { nearest(); up(); down(); zero(); acc_down(); return 0; }
