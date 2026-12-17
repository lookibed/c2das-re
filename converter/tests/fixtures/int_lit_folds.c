/* folded values of unsigned types written as int_lit nodes by both dumpers: a saturated static,
   wide shifts in statics and const locals, a const _Bool local, and under FE_UPWARD statics and
   const locals of unsigned int, unsigned long and unsigned long long at their extremes (row 269) */
#include <stdio.h>
static unsigned long long s = 1e30;
static unsigned int s2 = 1e10;
static unsigned w2 = 1u << 33;
static unsigned w0 = 0u << 40;
static int cnt;
void tick(void) { cnt++; }
int shift_loop(void) {
    const unsigned z = 0u << 40;
    do { tick(); } while (z);
    return cnt;
}
unsigned shift_local(void) {
    const unsigned z2 = 1u << 33;
    return z2;
}
int bool_local(void) {
    const double z = 0.0;
    const _Bool b = z * 1.0;
    return b;
}
int bool_upward(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const _Bool b = 0.0 * 3.0;
    const _Bool c = 0.5 * 3.0;
    return b * 2 + c;
}
#pragma STDC FENV_ROUND FE_UPWARD
static unsigned int m = 4294967295.0 * 1.0;
static unsigned long g = 9223372036854775808.0 * 1.0;
static unsigned long long x = 18446744073709549568.0 * 1.0;
static unsigned int n = 1.0 * 1.0;
unsigned int locals(void) {
    const unsigned int lm = 4294967295.0 * 1.0;
    const unsigned long lg = 9223372036854775808.0 * 1.0;
    printf("lm %u lg %lu\n", lm, lg);
    return lm;
}
int main(void) {
    printf("s %llu s2 %u w2 %u w0 %u loop %d local %u\n", s, s2, w2, w0, shift_loop(), shift_local());
    printf("bool_local %d bool_upward %d\n", bool_local(), bool_upward());
    printf("m %u g %lu x %llu n %u\n", m, g, x, n);
    locals();
    return 0;
}
