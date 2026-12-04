/* under `#pragma STDC FENV_ROUND FE_UPWARD` a static initializer built by macros holds clang's
   fold of each of its own nodes in the pragma's mode; an infinite fold, a name or a macro that
   spells `FENV_ACCESS`, and a pragma produced by `_Pragma` */
#include <stdio.h>
#include <string.h>
#pragma STDC FENV_ROUND FE_UPWARD
#define LIST X(1) X(2) X(3)
#define X(n) 1.0 / (n + 2),
static double t[] = { LIST };
static int ti[] = { 1 << 40, (int)(1.0 / 3.0 * 3e9 / 1e9) };
#define SCALE(n) 0.1 * n
static double w = SCALE(3.0);
#define ID(x) x
#define ID3(x) ID(ID(x))
static double a1 = ID(1.0 / 3.0);
static double a2 = 1.0 / ID3(3.0);
static float f1 = ID(1.0 / 3.0);
#define MKF(n) static double mkf = 1.0 / n;
MKF(3.0)
#define TWO static double b1 = 1.0 / 3.0, b2 = 2.0 / 3.0;
TWO
struct In { double p; float q; };
struct Out { double h; struct In in[2]; int z; };
static struct Out o = { .z = 1 << 33, .in = { [1] = { .q = 1.0f / 3.0f, .p = 0.1 * 3 }, { 1.0 / 7.0 } }, .h = ID(2.0 / 3.0) };
static struct Out oe = { 1.0 / 3.0, 1.0 / 5.0, 1.0f / 7.0f, 1.0 / 9.0 };
static double *cl = (double[]){ ID(1.0 / 3.0), 0.5 };
static double big = 1.7976931348623157e308 + 1e291;
static float bigf = 3.4028234e38f + 1e31f;
static double nbig = -1.7976931348623157e308 - 1e291;
enum { X = 3, XFENV_ACCESS = 7 };
static double v = XFENV_ACCESS + 0.1;
#define YFENV_ACCESS 3.0
static double v2 = 1.0 / YFENV_ACCESS;
static const char *s = "FENV_ACCESS";
static double after = 1.0 / 3.0;
#define PAIRS P(0, 3.0) P(1, 7.0)
#define P(i, v) [1 - i] = 1.0 / v,
static double pairs[] = { PAIRS };
static double nanp = __builtin_nan("5") + 1.0;
static double fn(void) { static double s1 = ID(1.0 / 3.0); return s1; }
int main(void) {
  printf("%.17g %.17g %.17g %d %d %.17g\n", t[0], t[1], t[2], ti[0], ti[1], w);
  printf("%.17g %.17g %.9g %.17g %.17g %.17g\n", a1, a2, f1, mkf, b1, b2);
  printf("%.17g %.17g %.9g %.17g %.9g %d\n", o.h, o.in[0].p, o.in[0].q, o.in[1].p, o.in[1].q, o.z);
  printf("%.17g %.17g %.9g %.17g %.9g %d\n", oe.h, oe.in[0].p, oe.in[0].q, oe.in[1].p, oe.in[1].q, oe.z);
  printf("%.17g %.17g %g %g %g\n", cl[0], cl[1], big, bigf, nbig);
  printf("%.17g %.17g %s %.17g %.17g %.17g %.17g\n", v, v2, s, after, fn(), pairs[0], pairs[1]);
  unsigned long long bits;
  memcpy(&bits, &nanp, 8);
  printf("%llx\n", bits);
  return 0;
}
