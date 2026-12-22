/* A condition or a logical operand clang's -O0 code generation folds in the FENV_ROUND direction: the whole
   condition of `if` and `switch`, the condition of a `?:` value, the left operand of `&&` / `||`, the right one in a
   branch where it folds to its identity; every other condition computes at run time, to nearest. One function per
   mode runs every case of float_folds_conditions.def; X is 0 to nearest, nonzero upward, downward and toward zero.
   `as1` is assert's expansion, a call counted where assert would abort. */
#include <stdio.h>
static int calls;
static int f(int v) { calls++; return v; }
static int gone = 1;
static int g;
static int ga, gb;
static char garr[2], garr2[2];
static int f2(int v) { return v + 1; }
/* a const aggregate the evaluator reads: gcarr's initializer folds at nearest */
typedef const double cdarr2[2];
static const double gcarr[2] = { 1.0 / 3, 2 };
/* a volatile item the evaluator never reads, the av rows */
typedef volatile double vdbl;
typedef volatile struct { double d; int i; } vstruct;
/* the ap rows: a function an automatic aggregate's address escapes to, a static pointer to gcarr */
static void use(const double *p) { (void)p; }
static const double *const pgc = gcarr;
#define X (1.0 / 3 * 3 - 1)
#define COND (1 && X)
#define B int r = 0, n = 0, k = 0; calls = 0;
#define P(c) printf("%s %s r=%d n=%d k=%d calls=%d\n", mode, c, r, n, k, calls)
static void m_u(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const char *mode = "u";
#include "float_folds_conditions.def"
}
static void m_d(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    const char *mode = "d";
#include "float_folds_conditions.def"
}
static void m_z(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    const char *mode = "z";
#include "float_folds_conditions.def"
}
static void m_n(void) {
    const char *mode = "n";
#include "float_folds_conditions.def"
}
static void m_y(void) {
#pragma STDC FENV_ROUND FE_DYNAMIC
    const char *mode = "y";
#include "float_folds_conditions.def"
}
static void m_t(void) {
#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO
    const char *mode = "t";
#include "float_folds_conditions.def"
}
static void m_au(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_UPWARD
    const char *mode = "au";
#include "float_folds_conditions.def"
}
static void m_ad(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_DOWNWARD
    const char *mode = "ad";
#include "float_folds_conditions.def"
}
static void m_an(void) {
#pragma STDC FENV_ACCESS ON
    const char *mode = "an";
#include "float_folds_conditions.def"
}
/* the pragma's scope: a block's ends at its `}`, a file-scope one holds to the next */
static void sc1(void) {
    int a = 0, b = 0;
    {
#pragma STDC FENV_ROUND FE_UPWARD
        if (1 && X) a = 5; else a = 6;
    }
    if (1 && X) b = 5; else b = 6;
    printf("sc1 a=%d b=%d\n", a, b);
}

static void sc2(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    int a = 0, b = 0, c = 0;
    if (1 && X) a = 5; else a = 6;
    {
#pragma STDC FENV_ROUND FE_TONEAREST
        if (1 && X) b = 5; else b = 6;
    }
    c = (1 && X) ? 7 : 8;
    printf("sc2 a=%d b=%d c=%d\n", a, b, c);
}

static void sc3(void) {
    int a = 0, b = 0;
    for (int i = 0; i < 1; i++) {
#pragma STDC FENV_ROUND FE_DOWNWARD
        a = (1 && X) ? 7 : 8;
    }
    b = (1 && X) ? 7 : 8;
    printf("sc3 a=%d b=%d\n", a, b);
}

#pragma STDC FENV_ROUND FE_UPWARD
static void sc4(void) {
    int a = (1 && X) ? 7 : 8;
    calls = 0;
    int b = 1 && X && f(1);
    printf("sc4 a=%d b=%d calls=%d\n", a, b, calls);
}
#pragma STDC FENV_ROUND FE_TONEAREST
static void sc5(void) {
    int a = (1 && X) ? 7 : 8;
    printf("sc5 a=%d\n", a);
}

static void sc6(void) {
#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO
    int a = (1 && X) ? 7 : 8;
    printf("sc6 a=%d\n", a);
}

/* a tie: 1 + 2^-53 is 1 to nearest-even, 1 + 2^-52 ties away from zero */
static void sc7(void) {
#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO
    int a = (1 && ((1.0 + 0x1p-53) - 1.0)) ? 7 : 8;
    printf("sc7 a=%d\n", a);
}
static void sc8(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    int a = (1 && ((1.0 + 0x1p-53) - 1.0)) ? 7 : 8;
    printf("sc8 a=%d\n", a);
}

/* an aggregate's items fold in the direction in force at its initializer, its read in the condition's */
static void pb1(void) {
    int r = 0;
    const double carr[2] = { 1.0 / 3, 2 };
    {
#pragma STDC FENV_ROUND FE_UPWARD
        if (1 && (carr[0] * 3 != 1)) r = 1; else r = 2;
    }
    printf("pb1 r=%d\n", r);
}
static void pb2(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    int r = 0;
    const double carr[2] = { 1.0 / 3, 2 };
    {
#pragma STDC FENV_ROUND FE_DOWNWARD
        if (1 && (carr[0] * 3 != 1)) r = 1; else r = 2;
    }
    printf("pb2 r=%d\n", r);
}

int main(void) {
    m_u();
    m_d();
    m_z();
    m_n();
    m_y();
    m_t();
    m_au();
    m_ad();
    m_an();
    sc7();
    sc8();
    sc1();
    sc2();
    sc3();
    sc4();
    sc5();
    sc6();
    pb1();
    pb2();
    return 0;
}
