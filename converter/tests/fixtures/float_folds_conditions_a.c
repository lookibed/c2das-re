/* The guards of Dumper A's condition folds (ARCHITECTURE_DUMPER_FOLDS.md, condition folds): a label in the arm a
   whole `if` fold drops, an operation C leaves undefined that clang's evaluator gives a value (signed overflow of
   `+ - *` and unary `-` in int and long long, `/` and `%` of the minimum by -1, a shift by a negative count or
   one past the width, a signed `<<` of a negative value or past the sign bit, a NaN or a floating value converted
   outside its integer type (the unsigned and 64-bit bounds exact); a division by zero the evaluator gives no value) and an evaluated side effect
   keep the condition at run time, their defined twins fold; in a FENV_ROUND direction, nearest elsewhere. X is 0
   to nearest, nonzero upward, downward and toward zero. */
#include <stdio.h>
static int calls;
static int f(int v) { calls++; return v; }
static int g, ga;
static const int gc = 1;
#define X (1.0 / 3 * 3 - 1)
#define B int r = 0, n = 0, k = 0; calls = 0; g = 0;
#define P(c) printf("%s %s r=%d n=%d k=%d calls=%d g=%d\n", mode, c, r, n, k, calls, g)
static void m_u(void) {
#pragma STDC FENV_ROUND FE_UPWARD
    const char *mode = "u";
#include "float_folds_conditions_a.def"
}
static void m_d(void) {
#pragma STDC FENV_ROUND FE_DOWNWARD
    const char *mode = "d";
#include "float_folds_conditions_a.def"
}
static void m_z(void) {
#pragma STDC FENV_ROUND FE_TOWARDZERO
    const char *mode = "z";
#include "float_folds_conditions_a.def"
}
static void m_n(void) {
    const char *mode = "n";
#include "float_folds_conditions_a.def"
}
static void m_y(void) {
#pragma STDC FENV_ROUND FE_DYNAMIC
    const char *mode = "y";
#include "float_folds_conditions_a.def"
}
static void m_au(void) {
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ROUND FE_UPWARD
    const char *mode = "au";
#include "float_folds_conditions_a.def"
}
int main(void) {
    m_u();
    m_d();
    m_z();
    m_n();
    m_y();
    m_au();
    return 0;
}
