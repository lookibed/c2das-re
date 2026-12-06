/* a NaN static initializer under a cast of a type named by `__typeof__` holds clang's bits in a
   unit without a rounding pragma */
#include <stdio.h>
#include <string.h>
static double n = (__typeof__(0.0 / 1))(0.0 / 0.0);
static double m = (__typeof__(1.0))(0.0 / 0.0) * -1.0;
static float f = (__typeof__(1.0f))(0.0f / 0.0f);
int main(void) {
  unsigned long long b; unsigned u;
  memcpy(&b, &n, 8); printf("%llx ", b);
  memcpy(&b, &m, 8); printf("%llx ", b);
  memcpy(&u, &f, 4); printf("%x\n", u);
  return 0;
}
