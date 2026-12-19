/* long double is the C-IR's double: the predefined long double macros are the -mlong-double-64
   build's, so a static assertion, a constant choice, an enumerator, a static initializer, an
   expression and an `#if` that hold them against the type's layout or read their values agree with
   the native build */
#include <stdio.h>

_Static_assert(sizeof(long double) == __SIZEOF_LONG_DOUBLE__, "ld size");

static const int same_static = sizeof(long double) == __SIZEOF_LONG_DOUBLE__;
static int st_eps = (1.0L + __LDBL_EPSILON__) > 1.0L;
static double st_max = (double)__LDBL_MAX__;
static double st_min = (double)__LDBL_MIN__;

int main(void) {
    int same = sizeof(long double) == __SIZEOF_LONG_DOUBLE__;
    int arm = __builtin_choose_expr(sizeof(long double) == __SIZEOF_LONG_DOUBLE__, 1, 2);
    enum { E = sizeof(long double) * 8 == __LDBL_MANT_DIG__ + 16 ? 80 : 64 };
    const long double le = 1.0L + __LDBL_EPSILON__;
    printf("same %d static %d arm %d E %d\n", same, same_static, arm, E);
    printf("mant %d size %d maxexp %d minexp %d dig %d decdig %d\n", __LDBL_MANT_DIG__, __SIZEOF_LONG_DOUBLE__, __LDBL_MAX_EXP__, __LDBL_MIN_EXP__, __LDBL_DIG__, __LDBL_DECIMAL_DIG__);
    printf("eps %g max %g min %g denorm %g\n", (double)__LDBL_EPSILON__, (double)__LDBL_MAX__, (double)__LDBL_MIN__, (double)__LDBL_DENORM_MIN__);
    printf("st_eps %d st_max %g st_min %g le>1 %d\n", st_eps, st_max, st_min, le > 1.0L);
#if __SIZEOF_LONG_DOUBLE__ == 16 && __LDBL_MANT_DIG__ == 64
    printf("pp x87\n");
#else
    printf("pp double\n");
#endif
    return 0;
}
