/* a floating product by a constant -1 keeps a NaN operand's sign, as the product does, for every
   spelling of the -1, and a constant invalid operation in a function body is clang's positive NaN */
#include <stdio.h>
#include <string.h>
#define MINUS_ONE (-1.0)
enum { E_NEG = -1 };
static unsigned long long bd(double x) { unsigned long long u; memcpy(&u, &x, 8); return u; }
static unsigned bf(float x) { unsigned u; memcpy(&u, &x, 4); return u; }
static double id(double x) { return x; }
static double ret_nan(void) { return (0.0 / 0.0) * -1.0; }
static volatile unsigned long long bits[] = {0xfff8000000000000ull, 0x7ff8000000000001ull, 0x7ff4000000000000ull, 0xfff4000000000005ull, 0x8000000000000000ull, 0ull, 0x7ff0000000000000ull, 0xfff0000000000000ull, 1ull, 0x3ff0000000000000ull};
static volatile double vd = 1.0;
static struct { int n; double v; } rec;
int main(void) {
    for (int i = 0; i < 10; i++) {
        unsigned long long u = bits[i];
        double x;
        memcpy(&x, &u, 8);
        float y = (float)x;
        const double m = -1.0;
        const int k = -1;
        double r[14] = {x * -1.0, -1.0 * x, x * -1.0f, x * -1, x * (double)-1, x * MINUS_ONE, E_NEG * x, x * (0.0 - 1.0), (x) * (-1.0), x / -1.0, x * m, k * x, x * (signed char)255, x * (int)-1.5};
        float s[4] = {y * -1.0f, -1.0f * y, y * -1, y * (float)-1.0};
        double c = x;
        c *= -1.0;
        vd = x;
        vd *= -1.0;
        rec.v = x;
        rec.v *= -1.0;
        printf("%016llx:", u);
        for (int j = 0; j < 14; j++) {
            printf(" %016llx", bd(r[j]));
        }
        printf(" | %08x %08x %08x %08x | %016llx %016llx %016llx\n", bf(s[0]), bf(s[1]), bf(s[2]), bf(s[3]), bd(c), bd(vd), bd(rec.v));
    }
    double a1 = (0.0 / 0.0) * -1.0;
    double a2 = -(0.0 / 0.0);
    double a3 = 0.0 / 0.0 + 1.0;
    float a4 = (float)(0.0 / 0.0);
    double a5 = (1.0 / 0.0) * 0.0 * -1.0;
    double a6 = id((0.0 / 0.0) * -1.0);
    double a7 = ret_nan();
    double a8 = 0.0 / 0.0;
    float a9 = (0.0f / 0.0f) * -1.0f;
    double a10 = 1.0 / 0.0 - 1.0 / 0.0;
    double a11 = 0.0 * (1.0 / 0.0);
    double a12 = -1.0 * (0.0 / 0.0);
    printf("%016llx %016llx %016llx %08x %016llx %016llx %016llx\n", bd(a1), bd(a2), bd(a3), bf(a4), bd(a5), bd(a6), bd(a7));
    printf("%016llx %08x %016llx %016llx %016llx\n", bd(a8), bf(a9), bd(a10), bd(a11), bd(a12));
    return 0;
}
