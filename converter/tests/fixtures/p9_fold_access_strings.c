/* strings spelling `FENV_ACCESS` (after `#pragma`, through a macro named `X_Pragma`, at a string's
   start or behind other text) are no pragma: each static folds in the pragma's mode */
#include <stdio.h>
#pragma STDC FENV_ROUND FE_UPWARD
#pragma STDC FENV_ACCESS ON
#define X_Pragma(s) s
static double third = 1.0 / 3.0;
static double c1 = "#pragma STDC FENV_ACCESS"[13] / 3.0;
static double c2 = X_Pragma("STDC FENV_ACCESS")[5] / 3.0;
static double c3 = "STDC FENV_ACCESS"[5] / 3.0;
static double c4 = "x #pragma STDC FENV_ACCESS"[15] / 3.0;
static double c5 = "#pragma STDC FENV_ACCESSX"[13] / 3.0;
static double c6 = "pragma STDC FENV_ACCESS"[12] / 3.0;
static double c7 = "#pragma XSTDC FENV_ACCESS"[14] / 3.0;
int main(void) {
  printf("%.17g %.17g %.17g %.17g %.17g %.17g %.17g %.17g\n", third, c1, c2, c3, c4, c5, c6, c7);
  return 0;
}
