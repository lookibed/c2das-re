#include <stdio.h>
#include <string.h>
/* __builtin_copysign{,f,l} and the quiet comparison family on float, double and long double:
   run-time operands through arguments and volatiles, constant operands; zeros, infinities, NaNs */
static void d(const char *n, double x) { unsigned long long u; memcpy(&u, &x, 8); printf("%s %016llx\n", n, u); }
static void f(const char *n, float x) { unsigned u; memcpy(&u, &x, 4); printf("%s %08x\n", n, u); }
static double cs_d(double a, double b) { return __builtin_copysign(a, b); }
static float cs_f(float a, float b) { return __builtin_copysignf(a, b); }
static long double cs_l(long double a, long double b) { return __builtin_copysignl(a, b); }
static void cmp_d(const char *n, double a, double b) {
    printf("%s %d %d %d %d %d %d\n", n, __builtin_isgreater(a, b), __builtin_isgreaterequal(a, b), __builtin_isless(a, b),
           __builtin_islessequal(a, b), __builtin_islessgreater(a, b), __builtin_isunordered(a, b));
}
static void cmp_f(const char *n, float a, float b) {
    printf("%s %d %d %d %d %d %d\n", n, __builtin_isgreater(a, b), __builtin_isgreaterequal(a, b), __builtin_isless(a, b),
           __builtin_islessequal(a, b), __builtin_islessgreater(a, b), __builtin_isunordered(a, b));
}
static void cmp_l(const char *n, long double a, long double b) {
    printf("%s %d %d %d %d %d %d\n", n, __builtin_isgreater(a, b), __builtin_isgreaterequal(a, b), __builtin_isless(a, b),
           __builtin_islessequal(a, b), __builtin_islessgreater(a, b), __builtin_isunordered(a, b));
}
int main(void) {
    volatile double vz = 0.0;
    volatile float fz = 0.0f;
    double nan = vz / vz, inf = 1.0 / vz;
    float fnan = fz / fz, finf = 1.0f / fz;
    long double lnan = nan, linf = inf;
    /* copysign, double: magnitude of the first, sign of the second; a NaN keeps its payload */
    d("d_pos_neg", cs_d(2.5, -1.0));
    d("d_neg_pos", cs_d(-2.5, 3.0));
    d("d_zero_negzero", cs_d(0.0, -0.0));
    d("d_negzero_zero", cs_d(-0.0, 0.0));
    d("d_inf_neg", cs_d(inf, -1.0));
    d("d_neginf_pos", cs_d(-inf, 1.0));
    d("d_one_nan", cs_d(1.0, nan));
    d("d_one_negnan", cs_d(1.0, -nan));
    d("d_nan_neg_copysign", cs_d(nan, -1.0));
    d("d_nan_pos_copysign", cs_d(nan, 1.0));
    d("d_negnan_pos_copysign", cs_d(-nan, 1.0));
    /* float */
    f("f_pos_neg", cs_f(2.5f, -1.0f));
    f("f_neg_pos", cs_f(-2.5f, 3.0f));
    f("f_zero_negzero", cs_f(0.0f, -0.0f));
    f("f_negzero_zero", cs_f(-0.0f, 0.0f));
    f("f_inf_neg", cs_f(finf, -1.0f));
    f("f_one_nan", cs_f(1.0f, fnan));
    f("f_nan_neg_copysign", cs_f(fnan, -1.0f));
    f("f_nan_pos_copysign", cs_f(fnan, 1.0f));
    /* long double, the -mlong-double-64 double */
    d("l_pos_neg", (double)cs_l(2.5L, -1.0L));
    d("l_zero_negzero", (double)cs_l(0.0L, -0.0L));
    d("l_inf_neg", (double)cs_l(linf, -1.0L));
    d("l_nan_neg_copysign", (double)cs_l(lnan, -1.0L));
    d("l_nan_pos_copysign", (double)cs_l(lnan, 1.0L));
    /* constant operands */
    d("c_d_neg", __builtin_copysign(3.0, -0.0));
    d("c_d_zero", __builtin_copysign(0.0, -1.0));
    f("c_f_pos", __builtin_copysignf(-2.5f, 1.0f));
    f("c_f_zero", __builtin_copysignf(-0.0f, 2.0f));
    d("c_l_neg", (double)__builtin_copysignl(7.0L, -2.0L));
    d("c_d_nan_neg_copysign", __builtin_copysign(0.0 / 0.0, -1.0));
    f("c_f_nan_pos_copysign", __builtin_copysignf(-(0.0f / 0.0f), 1.0f));
    /* volatile operands in place */
    volatile double va = -4.0, vb = 0.0;
    volatile float fa = 4.0f, fb = -0.0f;
    d("v_d", __builtin_copysign(va, vb));
    f("v_f", __builtin_copysignf(fa, fb));
    /* the comparisons: greater, greaterequal, less, lessequal, lessgreater, unordered */
    cmp_d("cmp_d_lt", 1.0, 2.0);
    cmp_d("cmp_d_gt", 2.0, 1.0);
    cmp_d("cmp_d_eq", 1.0, 1.0);
    cmp_d("cmp_d_zeros", -0.0, 0.0);
    cmp_d("cmp_d_infs", inf, -inf);
    cmp_d("cmp_d_nan_l", nan, 1.0);
    cmp_d("cmp_d_nan_r", 1.0, nan);
    cmp_d("cmp_d_nan_nan", nan, nan);
    cmp_d("cmp_d_nan_inf", -nan, inf);
    cmp_f("cmp_f_lt", 1.0f, 2.0f);
    cmp_f("cmp_f_eq", -1.5f, -1.5f);
    cmp_f("cmp_f_zeros", 0.0f, -0.0f);
    cmp_f("cmp_f_nan_l", fnan, 1.0f);
    cmp_f("cmp_f_nan_r", finf, fnan);
    cmp_l("cmp_l_gt", 3.0L, -3.0L);
    cmp_l("cmp_l_zeros", -0.0L, 0.0L);
    cmp_l("cmp_l_nan", lnan, linf);
    /* mixed operands: the usual arithmetic conversions */
    printf("mix_fd %d %d %d\n", __builtin_isless(fa, va), __builtin_isunordered(fnan, 1.0), __builtin_islessgreater(1.5f, 1.5));
    printf("mix_id %d %d %d\n", __builtin_isgreater(3, va), __builtin_isunordered(1, nan), __builtin_islessequal(-4, va));
    /* constant operands */
    printf("c_cmp %d %d %d %d %d %d\n", __builtin_isgreater(2.0, 1.0), __builtin_isgreaterequal(1.0f, 2.0f), __builtin_isless(-0.0, 0.0),
           __builtin_islessequal(1.0L, 1.0L), __builtin_islessgreater(1.0, 2.0), __builtin_isunordered(0.0 / 0.0, 1.0));
    printf("c_cmp_nan %d %d %d %d %d\n", __builtin_isgreater(0.0 / 0.0, 1.0), __builtin_isgreaterequal(0.0 / 0.0, 0.0 / 0.0),
           __builtin_isless(1.0, 0.0 / 0.0), __builtin_islessequal(0.0f / 0.0f, 1.0f), __builtin_islessgreater(0.0 / 0.0, 1.0));
    /* volatile operands in place */
    printf("v_cmp %d %d %d\n", __builtin_isless(va, vb), __builtin_isunordered(va, vb), __builtin_islessgreater(fb, fz));
    return 0;
}
