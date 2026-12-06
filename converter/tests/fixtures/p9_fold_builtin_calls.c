/* a floating builtin call in a static initializer is clang's fold of it, without a rounding pragma too: it
   has no run-time counterpart (the audit's a5: `-__builtin_nan("5") * 1.0`) */
#include <stdio.h>
#include <string.h>
static double nn = -(0.0 / 0.0) * 1.0;
static double np = -__builtin_nan("5") * 1.0;
static double z = 0.0 / 0.0 * 1.0;
int main(void) {
  unsigned long long b;
  memcpy(&b, &nn, 8); printf("%llx ", b);
  memcpy(&b, &np, 8); printf("%llx ", b);
  memcpy(&b, &z, 8); printf("%llx\n", b);
  return 0;
}
