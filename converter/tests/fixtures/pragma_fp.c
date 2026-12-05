/* #pragma clang fp and #pragma float_control: every option and form clang accepts, at file scope and at
   a compound statement's start, their scopes, the float_control stack, macro-expanded operands, _Pragma,
   malformed forms clang ignores after its warning; eval_method changes the values printed */
#include <stdio.h>

#define ON fast
#define CON contract(fast)
#define P precise
#define OFF off
#define EVAL_DOUBLE _Pragma("clang fp eval_method(double)")

#pragma float_control(pop)
#pragma float_control(push)
#pragma float_control(push)
#pragma float_control(pop)
#pragma float_control(pop)
#pragma float_control(pop)

float id(float x) { return x; }

float ops(float a, float b, float c, int k) {
#pragma clang fp eval_method(double)
    float x = c;
    x += a * b * c;
    printf("%a %a %d %d\n", a * b * c, -(a * b) * c, a * b != 0.0f, a * b && 1);
    printf("%a %a %a %a\n", (k ? a * b : a) * c, id(a * b) * c, x, a * b * 1000000000);
    printf("%d %a\n", a * b < 1e-40f, (double)(a * b) * c);
    return a * b * c;
}

float plain(float a, float b, float c) { return a * b * c; }

float extf(float a, float b, float c) {
#pragma clang fp eval_method(extended)
    return a * b / c;
}

float blocks(float a, float b, float c) {
    float in, out;
    {
#pragma clang fp eval_method(double)
        in = a * b * c;
        {
            float deeper = a * b * c;
            printf("%a\n", deeper);
        }
    }
    out = a * b * c;
    printf("%a %a\n", in, out);
    return in;
}

double c_fast(double a, double b, double c) {
#pragma clang fp contract(fast)
    return a * b + c;
}

double c_on(double a, double b, double c) {
#pragma clang fp contract(on) reassociate(off) reciprocal(on) exceptions(maytrap)
    return a * b + c;
}

double c_off(double a, double b, double c) {
#pragma clang fp contract(off) reassociate(off) exceptions(strict)
    return a * b + c;
}

double imprecise(double a, double b, double c) {
#pragma float_control(precise, off)
    return a * b + c;
}

double assoc(double a, double b, double c) {
#pragma clang fp reassociate(on) reciprocal(on)
    return (a + b) - b + c / 3.0;
}

double by_macro(double a, double b, double c) {
#pragma clang fp contract(ON)
#pragma clang fp CON
#pragma float_control(P, OFF)
    return a * b + c;
}

#pragma float_control(except, on, push)
double strict_div(double a, double b) { return a / b; }
#pragma float_control(pop)
#pragma float_control(precise, off, push)
double fast_div(double a, double b) { return a / b; }
#pragma float_control(pop)
#pragma float_control(precise, on)
double toggled(double a, double b) {
#pragma float_control(except, on)
#pragma float_control(except, off)
#pragma float_control(precise, off)
#pragma float_control(precise)
#pragma float_control(except)
#pragma clang fp exceptions(ignore)
#pragma float_control(precise, off)
    return a / b;
}

float rounded(float a, float b, float c) {
#pragma STDC FENV_ROUND FE_UPWARD
#pragma clang fp eval_method(double) contract(off)
#pragma STDC FP_CONTRACT ON
    return a * b * c;
}

float ignored(float a, float b, float c) {
#pragma clang fp eval_method(double) ,
#pragma float_control(except, on) x
#pragma float_control(precise, off)
    return a * b * c;
}

float by_operator(float a, float b, float c) {
    EVAL_DOUBLE
    return a * b * c;
}

#pragma float_control(push)
#pragma clang fp eval_method(double)
float pushed(float a, float b, float c) { return a * b * c; }
static float g = 1e-30f * 1e-30f * 1e30f;
float h = 1e30f * 1e30f / 1e30f;
#pragma float_control(pop)
float popped(float a, float b, float c) { return a * b * c; }
float s = 1e-30f * 1e-30f * 1e30f;

double extd(double a, double b, double c) {
#pragma clang fp eval_method(extended)
    return a * b / c;
}
#pragma float_control(push)
#pragma clang fp eval_method(extended)
static double ext_static = 1e300 * 1e300 / 1e300;
#pragma float_control(pop)

int main(void) {
    volatile float a = 1e-30f, b = 1e-30f, c = 1e30f, big = 1e30f;
    volatile double x = 0.1, y = 10.0, z = -1.0, huge = 1e16;
    static float in_block = 1e-30f * 1e-30f * 1e30f;
    float r = ops(a, b, c, 1);
    printf("%a %a %a %a %a\n", r, plain(a, b, c), extf(big, big, big), extd(1e300, 1e300, 1e300), ext_static);
    blocks(a, b, c);
    printf("%a %a %a %a %a %a\n", pushed(a, b, c), popped(a, b, c), g, h, s, in_block);
    printf("%a %a %a %a\n", c_fast(x, y, z), c_on(x, y, z), c_off(x, y, z), imprecise(x, y, z));
    printf("%a %a\n", assoc(1.0, huge, 1.0), by_macro(x, y, z));
    printf("%a %a %a\n", strict_div(1.0, 3.0), fast_div(1.0, 3.0), toggled(1.0, 3.0));
    printf("%a %a %a\n", rounded(a, b, c), ignored(a, b, c), by_operator(a, b, c));
    return r != 0.0f;
}
