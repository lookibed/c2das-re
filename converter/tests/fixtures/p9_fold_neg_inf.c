/* under FE_DOWNWARD a float static rounds to negative infinity */
#include <stdio.h>
#pragma STDC FENV_ROUND FE_DOWNWARD
static float nf = -3.4028235e38;
static double nd = -1.7976931348623157e308 * 1.0000000000000002;
int main(void) {
  printf("%g %g\n", (double)nf, nd);
  return 0;
}
