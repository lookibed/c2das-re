/* a cast or compound literal of a type named by `__typeof__` or `typeof` in a static initializer
   takes clang's folds under a rounding pragma: the type's own expressions (`__typeof__(e)`'s `e`,
   an array bound) are no operand of it, and their folds are never taken */
#include <stdio.h>
#include <string.h>
#pragma STDC FENV_ROUND FE_UPWARD
static void pd_(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %a\n", n, v); (void)b; }
static void pf_(const char *n, float v) { printf("%s %a\n", n, (double)v); }
#define PD(x) pd_(#x, x)
#define PF(x) pf_(#x, x)
#define P(x) printf("%s %lld\n", #x, (long long)(x))
static double g1 = (__typeof__(1.0 / 3))(1.0 / 3);
static double g2 = (__typeof__(double))(1.0 / 3);
static double g3 = (__typeof__(__typeof__(1.0 / 3)))(2.0 / 3);
static int g4 = (__typeof__(1 << 40))(1.0 / 3 * 3e9);
static double g5 = sizeof(__typeof__(int[1 << 2])) / 3.0;
static double g6 = (__typeof__(1.0 / 3)){ 1.0 / 7 };
static float g7 = (__typeof__((float)1))(1.0 / 3);
static double g8 = (typeof(1.0 / 3))(1.0 / 3) + (typeof(1.0f))(1.0 / 9);
#define TW(v) (__typeof__(v))((v) / 3),
static double g9[] = { TW(1.0) TW(2.0) TW(4.0) };
static struct { double a; float b; } g10 = { (__typeof__(1.0 / 3))(1.0 / 3), (__typeof__(1.0f / 3))(1.0 / 3) };
static int g12 = __builtin_types_compatible_p(__typeof__(1.0 / 3), double) + (int)(1.0 / 3 * 3);
static double g13 = (__typeof__(int[2 + 1]) *)0 == 0 ? 1.0 / 3 : 0.0;
int main(void) {
  static double b1 = (__typeof__(1.0 / 3))(1.0 / 3);
  PD(g1); PD(g2); PD(g3); P(g4); PD(g5); PD(g6); PF(g7); PD(g8); PD(g9[0]); PD(g9[1]); PD(g9[2]); PD(g10.a); PF(g10.b); P(g12); PD(g13); PD(b1);
  return 0;
}
