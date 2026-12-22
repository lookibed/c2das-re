/* __builtin_inf, __builtin_huge_val, __builtin_fabs and the classification builtins, each floating type */
#include <math.h>
#include <stdio.h>

#define ROW(x) printf("%d %d %d %d", __builtin_isinf(x), __builtin_isfinite(x), __builtin_isnan(x), __builtin_isnormal(x))

int main(void) {
    double d = __builtin_inf(); float f = __builtin_inff(); long double l = __builtin_infl();
    printf("inf %a %a %a\n", d, (double)f, (double)l);
    printf("inf sizes %d %d %d\n", (int)sizeof(__builtin_inf()), (int)sizeof(__builtin_inff()), (int)sizeof(__builtin_infl()));
    double hd = __builtin_huge_val(); float hf = __builtin_huge_valf(); long double hl = __builtin_huge_vall();
    printf("huge_val %a %a %a %a\n", hd, (double)hf, (double)hl, (double)HUGE_VALF);
    printf("huge_val sizes %d %d %d\n", (int)sizeof(__builtin_huge_val()), (int)sizeof(__builtin_huge_valf()), (int)sizeof(__builtin_huge_vall()));
    printf("neg %a %a\n", -__builtin_inf(), (double)-__builtin_inff());
    printf("cmp %d %d\n", __builtin_inf() > 1e308, __builtin_inff() == __builtin_huge_valf());

    volatile double vd[] = { -1.5, -0.0, 0.0, -1e-310, -__builtin_inf(), 3.0 };
    volatile float vf[] = { -1.5f, -0.0f, 0.0f, -1e-40f, -__builtin_inff(), 3.0f };
    volatile long double vl[] = { -1.5L, -0.0L, 0.0L, -1e-310L, -__builtin_infl(), 3.0L };
    for (int i = 0; i < 6; i++) {
        printf("fabs %a %a %a %a %a\n", __builtin_fabs(vd[i]), (double)__builtin_fabsf(vf[i]), (double)__builtin_fabsl(vl[i]), (double)fabsf(vf[i]), (double)fabsl(vl[i]));
        printf("class %d d ", i); ROW(vd[i]); printf(" f "); ROW(vf[i]); printf(" l "); ROW(vl[i]);
        printf(" sign %d %d %d %d %d\n", __builtin_signbit(vd[i]) != 0, __builtin_signbit(vf[i]) != 0, __builtin_signbit(vl[i]) != 0, __builtin_signbitf(vf[i]) != 0, __builtin_signbitl(vl[i]) != 0);
    }
    printf("fabs sizes %d %d %d\n", (int)sizeof(__builtin_fabs(1.0)), (int)sizeof(__builtin_fabsf(1.0f)), (int)sizeof(__builtin_fabsl(1.0L)));
    printf("fabs const %a %a %a %a\n", __builtin_fabs(-2.5), (double)__builtin_fabsf(-2.5f), (double)__builtin_fabsl(-2.5L), (double)__builtin_fabsf(-3));

    volatile double zd = 0.0; volatile float zf = 0.0f;
    double nd = zd / zd; float nf = zf / zf; long double nl = (long double)nd;
    printf("class nan d "); ROW(nd); printf(" f "); ROW(nf); printf(" l "); ROW(nl); printf("\n");
    printf("class const %d %d %d %d %d\n", __builtin_isinf(1.0 / 0), __builtin_isfinite(2.0f), __builtin_isnan(0.0 / 0), __builtin_isnormal(1e-310), __builtin_isinf(-__builtin_inf()));
    return 0;
}
