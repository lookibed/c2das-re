/* every #pragma STDC form clang takes, where it takes it: the switches with each value, FENV_ROUND with each
   mode and through a macro, at file scope and at a compound statement's start; the malformed ones anywhere */
#pragma STDC FP_CONTRACT ON
#pragma STDC FP_CONTRACT OFF
#pragma STDC FP_CONTRACT DEFAULT
#pragma STDC FENV_ACCESS ON
#pragma STDC FENV_ACCESS OFF
#pragma STDC FENV_ACCESS DEFAULT
#pragma STDC CX_LIMITED_RANGE ON
#pragma STDC CX_LIMITED_RANGE OFF
#pragma STDC CX_LIMITED_RANGE DEFAULT
#pragma STDC FENV_ROUND FE_TONEAREST
#pragma STDC FENV_ROUND FE_UPWARD
#pragma STDC FENV_ROUND FE_DOWNWARD
#pragma STDC FENV_ROUND FE_TOWARDZERO
#pragma STDC FENV_ROUND FE_TONEARESTFROMZERO
#pragma STDC FENV_ROUND FE_DYNAMIC
#define MODE FE_TONEAREST
#pragma STDC FENV_ROUND MODE
_Pragma("STDC FP_CONTRACT ON")
#pragma STDC FP_CONTRACT MAYBE
#pragma STDC FENV_ROUND FE_SIDEWAYS
#pragma STDC FENV_ROUND FE_UPWARD junk
#pragma STDC FENV_ACCESS
#pragma STDC UNKNOWN_THING ON
#pragma STDC
double scale(double a, double b, double c) {
#pragma STDC FP_CONTRACT OFF
#pragma STDC FENV_ROUND FE_UPWARD
    double r = a * b + c;
    {
#pragma STDC FENV_ACCESS ON
        r = r / 3.0;
    }
    if (r > 0.0) {
        _Pragma("STDC CX_LIMITED_RANGE ON")
        r = -r;
    }
#pragma STDC FP_CONTRACT MAYBE
#pragma STDC FENV_ROUND FE_SIDEWAYS
    return r;
}
struct pair {
    int a;
#pragma STDC FENV_ACCESS
    int b;
};
int pick(int a,
#pragma STDC UNKNOWN_THING ON
         int b) {
    return a + b;
}
int main(void) {
    struct pair p = { 1, 2 };
    return pick(p.a, p.b) - 3 + (int)scale(0.0, 1.0, 0.0);
}
#pragma STDC FENV_ACCESS OFF
