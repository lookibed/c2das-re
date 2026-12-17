/* const integer locals whose reads clang folds in each FENV_ROUND direction, beside their double twins; FENV_ACCESS ON folds none */
#include <stdio.h>
#define T3 (1.0 / 3.0 * 3.0)
#define FAMILY(t) \
    const unsigned u = 4294967040.0 + (T3 > 1.0 ? 255.0 : 0.0); \
    const unsigned long long ul = 9223372036854775808.0 + (T3 > 1.0 ? 4096.0 : 0.0); \
    const int i = (int)T3; \
    const int ic = T3 < 1.0 ? -1 : 2; \
    const long long ll = (long long)(T3 * 1e15); \
    const unsigned char uc = (unsigned char)(T3 * 200.0); \
    const _Bool b = T3 - 1.0; \
    const double d = T3; \
    const double dc = T3 < 1.0 ? -1.0 : 2.0; \
    int a[2] = { (int)T3, T3 < 1.0 ? -1 : 2 }; \
    printf("%s u %u ul %llu i %d ic %d ll %lld uc %d b %d d %a dc %a a %d %d\n", t, u, ul, i, ic, ll, uc, (int)b, d, dc, a[0], a[1])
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
static void acc_up(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    FAMILY("acc_up");
}
static void acc_down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    FAMILY("acc_down");
}
#pragma STDC FENV_ACCESS OFF
int main(void) { nearest(); up(); down(); zero(); acc_up(); acc_down(); return 0; }
