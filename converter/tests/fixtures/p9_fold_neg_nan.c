/* a NaN fold keeps its negative sign */
#include <stdio.h>
#include <string.h>
#pragma STDC FENV_ROUND FE_UPWARD
static double z = __builtin_copysign(__builtin_nan(""), -1.0);
int main(void) {
  unsigned long long b;
  memcpy(&b, &z, 8); printf("%llx\n", b);
  return 0;
}
