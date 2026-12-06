/* `#pragma STDC FENV_ROUND` sets the mode clang folds a static-storage initializer in, from the
   pragma to the end of the file or of the block; the -O0 build computes everything else at run
   time in the default mode */
#include <stdio.h>

static double before = 1.0 / 3.0;

#pragma STDC FENV_ROUND FE_UPWARD
#define THIRD (1.0 / 3.0)
#define DIV(a, b) ((a) / (b))
#define ONE (1.0 / 3.0 * 3.0)
double g0 = 1.0;
struct P { double *p; double v; float f; };
static double up = 1.0 / 3.0;
static double m = THIRD, m2 = THIRD * 2, m3 = DIV(1.0, 3.0);
static struct P sp = { &g0, 1.0 / 3.0, 2.0f / 3.0f };
static double arr[4] = { 1.0 / 3.0, [3] = 2.0 / 3.0 };
static double *cp = (double[]){ 1.0 / 3.0 };
const double cg = 2.0 / 3.0;
static double sel = 1.0 / 3.0 > 0.3 ? 1.0 / 3.0 : 0.0, neg = -(1.0 / 3.0), sum = 1.0 / 3.0 + 0.0;
static long long big = (long long)(1e16 + 1.0);
static int scaled = (int)(0.1f * 3 * 100000000);
static double sized = sizeof(int) / 3.0;
static double one = ONE;
static unsigned long long ubig = (unsigned long long)(1e19 + 1.0);
/* the default mode's values: each keeps its expression */
static int lt = 1.0 / 2.0 < 0.75;
static double half = -(1.0 / 2.0), sz = sizeof(int) * 0.5;
static float fc = (float)0.5;
static int ic = (int)(0.5 * 4);

#pragma STDC FENV_ROUND FE_DOWNWARD
static double lit = 0.1, dn = 2.0 / 3.0, near1 = 1.0 - 1e-17;
static float flit = 0.1f, narrowed = (float)0.1, wide = (float)16777217, fdiv = 2.0f / 3.0f;
static int trunc9 = (int)((1.0 - 1e-17) * 10);
enum { E9 = (int)((1.0 - 1e-17) * 10) };
static char bound9[(int)((1.0 - 1e-17) * 10)];

static int label(int x) {
    switch (x) {
    case (int)((1.0 - 1e-17) * 10): return 1;
    default: return 0;
    }
}

#pragma STDC FENV_ROUND FE_TOWARDZERO
static double tz = -1.0 / 3.0, tz2 = 2.0 / 3.0;

#pragma STDC FENV_ROUND FE_DYNAMIC
static double dy = 2.0 / 3.0;

#pragma STDC FENV_ROUND FE_TONEAREST
static double ne = 2.0 / 3.0;

static double div3(double x) { return x / 3.0; }

int main(void) {
    {
#pragma STDC FENV_ROUND FE_UPWARD
        static double in = 2.0 / 3.0;
        static const double sc = 1.0 / 3.0 * 3.0;
        double automatic = 1.0 / 3.0;
        float conv = (float)0.1;
        printf("%.17g %.17g %.17g %.17g %.9g\n", in, sc, automatic, div3(1.0), conv);
    }
    static double out = 2.0 / 3.0;
    printf("%.17g %.17g %.17g %.17g %.17g %.17g\n", before, up, m, m2, m3, out);
    printf("%.17g %.9g %d %.17g %.17g %.17g %.17g\n", sp.v, sp.f, sp.p == &g0, arr[0], arr[3], *cp, cg);
    printf("%.17g %.17g %.17g %lld %d %.17g %.17g\n", sel, neg, sum, big, scaled, sized, one);
    printf("%d %.17g %.17g %.9g %d %llu\n", lt, half, sz, fc, ic, ubig);
    printf("%.17g %.17g %.17g %.9g %.9g %.9g %.9g\n", lit, dn, near1, flit, narrowed, wide, fdiv);
    printf("%d %d %d %d %d\n", trunc9, (int)E9, (int)sizeof bound9, label(9), label(10));
    printf("%.17g %.17g %.17g %.17g\n", tz, tz2, dy, ne);
    return 0;
}
