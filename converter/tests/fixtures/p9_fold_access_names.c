/* `#pragma STDC FENV_ACCESS ON` beside names, macros and strings that spell `FENV_ACCESS`: only
   the pragma's own token is the pragma; a pragma `_Pragma` gives, through a macro, across a line
   continuation */
#include <stdio.h>
#pragma STDC FENV_ROUND FE_UPWARD
#pragma STDC \
  FENV_ACCESS ON
#define ACCESS_ON _Pragma("STDC FENV_ACCESS ON")
ACCESS_ON
enum { X = 3, XFENV_ACCESS = 7 };
static double v = XFENV_ACCESS + 0.1;
#define YFENV_ACCESS 3.0
static double v2 = 1.0 / YFENV_ACCESS;
static const char *s = "#pragma STDC FENV_ACCESS";
/* FENV_ACCESS in a comment */
static double third = 1.0 / 3.0;
static double inf = 1.7976931348623157e308 + 1e291;
static double nan2 = 0.0 / 0.0;
int main(void) {
  printf("%.17g %.17g %s %.17g %g %g\n", v, v2, s, third, inf, nan2);
  return 0;
}
