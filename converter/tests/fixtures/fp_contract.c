/* a*b - c and its neighbours: the native -O0 build never contracts them into one rounding; with
   a = 1 + 2^-27, b = 1 - 2^-27 (float 1 +- 2^-13) and t = 1/3 the exact product is a tie that
   rounds to 1, so each line prints 0 unfused and +-2^-54 (float +-2^-26 or 2^-25) fused */
#include <stdio.h>
volatile double va = 1.0 + 0x1p-27, vb = 1.0 - 0x1p-27, vc = 1.0, vn = -1.0;
volatile float vfa = 1.0f + 0x1p-13f, vfb = 1.0f - 0x1p-13f, vfc = 1.0f, vfn = -1.0f;
static void run_time(void) {
    double a = va, b = vb, c = vc, n = vn;
    float fa = vfa, fb = vfb, fc = vfc, fn = vfn;
    double x = n;
    float fx = fn;
    x += a * b;
    fx += fa * fb;
    printf("v_sub %a\n", a * b - c);
    printf("v_add %a\n", a * b + n);
    printf("v_rsub %a\n", c - a * b);
    printf("v_acc %a\n", x);
    printf("vf_sub %a\n", (double)(fa * fb - fc));
    printf("vf_add %a\n", (double)(fa * fb + fn));
    printf("vf_rsub %a\n", (double)(fc - fa * fb));
    printf("vf_acc %a\n", (double)fx);
}
static void const_element(void) {
    const double carr[2] = { 1.0 / 3, 2 };
    const float fcarr[2] = { 1.0f / 3, 2 };
    double x = -1;
    float fx = -1;
    x += carr[0] * 3;
    fx += fcarr[0] * 3;
    printf("k_sub %a\n", carr[0] * 3 - 1);
    printf("k_add %a\n", carr[0] * 3 + -1.0);
    printf("k_rsub %a\n", 1 - carr[0] * 3);
    printf("k_acc %a\n", x);
    printf("k_cond %d\n", (1 && (carr[0] * 3 - 1)) ? 1 : 2);
    printf("kf_sub %a\n", (double)(fcarr[0] * 3 - 1));
    printf("kf_add %a\n", (double)(fcarr[0] * 3 + -1.0f));
    printf("kf_rsub %a\n", (double)(1 - fcarr[0] * 3));
    printf("kf_acc %a\n", (double)fx);
}
int main(void) {
    run_time();
    const_element();
    return 0;
}
