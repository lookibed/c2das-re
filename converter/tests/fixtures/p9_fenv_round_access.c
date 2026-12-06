/* under `#pragma STDC FENV_ACCESS ON` libclang's evaluator folds no floating expression, but clang
   folds a static initializer in the pragma's rounding mode all the same */
#pragma STDC FENV_ROUND FE_UPWARD
#pragma STDC FP_CONTRACT ON
#pragma STDC FENV_ACCESS ON
#include <stdio.h>

static double third = 1.0 / 3.0;
static double contracted = 0.1 * 10.0 - 1.0;

#pragma STDC FP_CONTRACT OFF
static double plain = 0.1 * 10.0 - 1.0;

int main(void) {
    double r = 0.1 * 10.0 - 1.0;
    printf("%.17g %.17g %.17g %.17g\n", third, contracted, plain, r);
    return 0;
}
