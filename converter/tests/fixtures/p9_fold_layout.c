/* `long double` is `double` (docs/c-ir-spec.md:65): a static initializer reading its layout through
   `sizeof` or `_Alignof` folds as the -mlong-double-64 native build gives */
#include <stdio.h>
#pragma STDC FENV_ROUND FE_UPWARD
static int n = sizeof(long double) << 40 >> 40;
static double d = sizeof(long double) == 16 ? 1.0 / 3.0 : 2.0 / 3.0;
static int a = _Alignof(long double) << 28;
static unsigned long z = sizeof(long double[3]) - 1;
int main(void) {
  static int blk = sizeof(long double) << 27;
  printf("%d %.17g %d %lu %d\n", n, d, a, z, blk);
  return 0;
}
