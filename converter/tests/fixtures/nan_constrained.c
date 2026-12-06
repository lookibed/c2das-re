/* under constrained floating point clang computes an invalid constant operation at run time: the
   x86-64 run time's NaN is negative */
#include <stdio.h>
#include <string.h>
static unsigned long long bd(double x) { unsigned long long u; memcpy(&u, &x, 8); return u; }
static double f_access(void) {
#pragma STDC FENV_ACCESS ON
    double a = (0.0 / 0.0) * -1.0;
    return a;
}
static double f_access_div(void) {
#pragma STDC FENV_ACCESS ON
    return 0.0 / 0.0;
}
static double f_round(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    return 0.0 / 0.0;
}
int main(void) {
    printf("%016llx %016llx %016llx\n", bd(f_access()), bd(f_access_div()), bd(f_round()));
    return 0;
}
