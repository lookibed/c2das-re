/* `#pragma STDC FENV_ACCESS ON` a macro gives through `_Pragma(#x)`, in a block and at file scope, under
   FE_UPWARD: the statics after it fold in the pragma's mode */
#include <stdio.h>
#define DO_PRAGMA(x) _Pragma(#x)
#define ACCESS DO_PRAGMA(STDC FENV_ACCESS ON)
#pragma STDC FENV_ROUND FE_UPWARD
int f(void) {
  ACCESS
  static double s = 1.0 / 3.0;
  return s > 0.33333333333333331;
}
ACCESS
static double third = 2.0 / 3.0;
int main(void) { printf("%d %.17g\n", f(), third); return 0; }
