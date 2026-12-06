/* a static NaN fold holds clang's bits: `0.0 / 0.0` folds to the positive quiet NaN, which the
   hardware's division gives negative */
#include <stdio.h>
#include <string.h>
static double d2 = 0.0 / 0.0;
static float f2 = 0.0f / 0.0f;
static double d3 = -(0.0 / 0.0);
static double inf = 1e308 * 10.0;
static float inff = -1e38f * 10.0f;
static struct { double d; float f; } s = { 0.0 / 0.0, 0.0f / 0.0f };
static double lit = 1e999;
/* clang's fold of `NaN * -1.0` keeps the NaN operand's sign */
static double times = (0.0 / 0.0) * -1.0;
static double chosen = __builtin_choose_expr(1, 0.0 / 0.0, 1.0) * -1.0;
int main(void) {
  unsigned long long b; unsigned u;
  memcpy(&b, &d2, 8); printf("%llx ", b);
  memcpy(&u, &f2, 4); printf("%x ", u);
  memcpy(&b, &d3, 8); printf("%llx ", b);
  memcpy(&b, &s.d, 8); printf("%llx ", b);
  memcpy(&u, &s.f, 4); printf("%x ", u);
  memcpy(&b, &times, 8); printf("%llx ", b);
  memcpy(&b, &chosen, 8); printf("%llx ", b);
  printf("%g %g %g\n", inf, inff, lit);
  return 0;
}
