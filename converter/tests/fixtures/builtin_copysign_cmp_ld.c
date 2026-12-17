#include <stdio.h>
#include <string.h>
/* constant calls of __builtin_copysignl and the quiet comparisons over long double (-mlong-double-64):
   clang's fold in the direction in force */
static void d(const char *n, double x) { unsigned long long u; memcpy(&u, &x, 8); printf("%s %016llx\n", n, u); }
#define CMP6(n, a, b) printf("%s %d %d %d %d %d %d\n", n, __builtin_isgreater(a, b), __builtin_isgreaterequal(a, b), __builtin_isless(a, b), \
                            __builtin_islessequal(a, b), __builtin_islessgreater(a, b), __builtin_isunordered(a, b))
static void upward(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    d("fr_up_csl", (double)__builtin_copysignl(1.0L / 3.0L, -1.0L));
    CMP6("fr_up_cmp6l", 1.0L / 3.0L, 0.33333333333333331L);
}
static void downward(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    d("fr_down_csl", (double)__builtin_copysignl(-2.0L / 3.0L, 1.0L));
    CMP6("fr_down_cmp6l", 2.0L / 3.0L, 0.66666666666666663L);
}
static void towardzero(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    d("fr_zero_csl", (double)__builtin_copysignl(2.0L / 3.0L, -0.0L));
    CMP6("fr_zero_cmp6l", 2.0L / 3.0L, 0.66666666666666663L);
}
static void tonearest(void) {
#pragma STDC FENV_ROUND FE_TONEAREST
    d("fr_near_csl", (double)__builtin_copysignl(2.0L / 3.0L, -1.0L));
    CMP6("fr_near_cmp6l", 2.0L / 3.0L, 0.66666666666666663L);
}
int main(void) {
    d("c_l_neg", (double)__builtin_copysignl(7.0L, -2.0L));
    d("csl_sign_from_negnan", (double)__builtin_copysignl(2.0L, -(0.0L / 0.0L)));
    d("k_lnan_neg", (double)__builtin_copysignl(0.0L / 0.0L, -1.0L));
    CMP6("c_cmp6l", 1.0L, 1.0L);
    CMP6("cmp6l_negnan", -(0.0L / 0.0L), 1.0L);
    upward();
    downward();
    towardzero();
    tonearest();
    return 0;
}
