/* `long double` is `double` (docs/c-ir-spec.md:65): its static initializers fold as `double`s, in the
   FENV_ROUND mode, as the -mlong-double-64 native build gives; one declared before the pragma, one that needs no fold */
#include <stdio.h>
static long double before = 1.0L / 3.0L;
#pragma STDC FENV_ROUND FE_UPWARD
static long double x = 1.0L / 3.0L;
static long double m = 1.0 / 3.0 + 1.0L;
static double mixed = 2.0 / 3.0L;
static long double fromf = (long double)0.1f;
static double back = (double)(1.0L / 3.0L);
static long double fromi = 9007199254740993LL;
static long double one = 1;
static long double two5 = 2.5L;
static long double ln = 0.0L / 0.0L;
static long double inf = 1.0L / 0.0L;
static long double big = 1e308L * 10.0L;
static long double sa = 2.0L / 3.0L; static int sb = 7;
static long double arr[2] = { 1.0L / 3.0L, -2.0L / 3.0L };
static int toi = (int)(10.0L / 3.0L * 3.0L);
static double bits(long double v) { return (double)v; }
static void down(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
  static long double dn = 1e308L * 10.0L;
  static long double dneg = -2.0L / 3.0L;
  printf("%.17g %.17g\n", bits(dn), bits(dneg));
}
int main(void) {
  static long double blk = 1.0L / 3.0L;
  printf("%.17g %.17g %.17g %.17g %.17g %.17g\n", bits(before), bits(x), bits(m), mixed, bits(fromf), back);
  printf("%.17g %.17g %.17g %d %.17g %.17g\n", bits(fromi), bits(one), bits(two5), ln != ln, bits(inf), bits(big));
  printf("%.17g %d %.17g %.17g %d %.17g\n", bits(sa), sb, bits(arr[0]), bits(arr[1]), toi, bits(blk));
  down();
  return 0;
}
