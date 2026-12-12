#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
static void t(int p) {
    const double z = 0.0;
    double pz = p * 0.0;
    double pp = pz / pz;
    const double *ptz = &z;
    double dz = *ptz / *ptz;
    pb("bn_nonconst", pp);
    pb("bn_ptr", dz);
}
int main(void) { t(0); return 0; }
