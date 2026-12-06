/* a pragma in a header holds in the file that includes it; a `.def` included as two
   initializers, or as a block's static in two functions and two blocks, under two modes, folds
   in each inclusion's mode; one included as an automatic variable and as a global holds the
   global's fold */
#include <stdio.h>
static double a =
#include "third.def"
;
static double h2(void) {
#include "auto.def"
    return w;
}
#include "mode.h"
#include "auto.def"
static double b =
#include "third.def"
;
static double third = 1.0 / 3.0;
static double sized = sizeof(int) / 3.0;
enum { N1 = 1 };
static double en = N1 / 3.0;

static double f(void) {
#include "decl.def"
    return v;
}

#pragma STDC FENV_ROUND FE_TONEAREST
static double g(void) {
#include "decl.def"
    return v;
}

int main(void) {
    double x, y;
    {
#include "decl.def"
        x = v;
    }
    {
#pragma STDC FENV_ROUND FE_UPWARD
#include "decl.def"
        y = v;
    }
    printf("%.17g %.17g %.17g %.17g %.17g\n", a, b, third, sized, en);
    printf("%.17g %.17g %.17g %.17g %.17g %.17g\n", f(), g(), x, y, h2(), w);
    return 0;
}
