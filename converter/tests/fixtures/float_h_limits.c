/* every <float.h> limit of C11 5.2.4.2.2 and C23's _NORM_MAX ones, as values and in constant contexts */
#include <float.h>
#include <stdio.h>

#define I(m) printf("%s %d\n", #m, (int)(m))
#define F(m) printf("%s %a\n", #m, (double)(m))

static long double eps = LDBL_EPSILON;
static double limits[] = { LDBL_MIN, LDBL_TRUE_MIN, LDBL_MAX, FLT_TRUE_MIN, DBL_NORM_MAX };
static char bound[LDBL_MANT_DIG];
_Static_assert(LDBL_DIG == DBL_DIG && LDBL_HAS_SUBNORM && DECIMAL_DIG == 17, "long double is double");

int main(void) {
    I(FLT_RADIX); I(FLT_EVAL_METHOD); I(DECIMAL_DIG);
    I(FLT_MANT_DIG); I(DBL_MANT_DIG); I(LDBL_MANT_DIG);
    I(FLT_DIG); I(DBL_DIG); I(LDBL_DIG);
    I(FLT_MIN_EXP); I(DBL_MIN_EXP); I(LDBL_MIN_EXP);
    I(FLT_MIN_10_EXP); I(DBL_MIN_10_EXP); I(LDBL_MIN_10_EXP);
    I(FLT_MAX_EXP); I(DBL_MAX_EXP); I(LDBL_MAX_EXP);
    I(FLT_MAX_10_EXP); I(DBL_MAX_10_EXP); I(LDBL_MAX_10_EXP);
    F(FLT_MAX); F(DBL_MAX); F(LDBL_MAX);
    F(FLT_EPSILON); F(DBL_EPSILON); F(LDBL_EPSILON);
    F(FLT_MIN); F(DBL_MIN); F(LDBL_MIN);
    F(FLT_TRUE_MIN); F(DBL_TRUE_MIN); F(LDBL_TRUE_MIN);
    I(FLT_DECIMAL_DIG); I(DBL_DECIMAL_DIG); I(LDBL_DECIMAL_DIG);
    I(FLT_HAS_SUBNORM); I(DBL_HAS_SUBNORM); I(LDBL_HAS_SUBNORM);
    F(FLT_NORM_MAX); F(DBL_NORM_MAX); F(LDBL_NORM_MAX);
    I(sizeof(FLT_MAX)); I(sizeof(DBL_MAX)); I(sizeof(LDBL_MAX)); I(sizeof(LDBL_EPSILON)); I(sizeof(LDBL_TRUE_MIN));
    printf("eps %a\n", (double)eps);
    printf("limits %a %a %a %a %a\n", limits[0], limits[1], limits[2], limits[3], limits[4]);
    printf("bound %d\n", (int)sizeof bound);
    return 0;
}
