#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
static void pf(const char *n, float v) { unsigned b; memcpy(&b, &v, 4); printf("%s %08x\n", n, b); }
static double id(double v) { return v; }
static void t(int p) {
    const double z = 0.0;
    double zz = z / z;
    double zn = -(z / z);
    const double inf = 1e308 * 10.0;
    double ii = inf - inf;
    double zi = z * inf;
    const double nan_c = 0.0 / 0.0;
    double m = nan_c * -1.0;
    const float zf = 0.0f;
    float zff = zf / zf;
    const int zi0 = 0;
    double di = zi0 / 0.0;
    const double one = 1.0;
    double inv = (one - one) / (one - one);
    volatile const double vz = 0.0;
    double vv = vz / vz;
    volatile double vzero = 0.0;
    double pz = vzero * 0.0;
    double pp = pz / pz;
    const double zc = z;
    double zcz = zc / zc;
    pb("sg_zz", zz); pb("sg_zn", zn); pb("sg_ii", ii); pb("sg_zi", zi); pb("sg_zarg", z / z); pb("sg_zret", id(z / z));
    pb("cr_m", m); pf("cr_zff", zff); pb("cr_di", di); pb("cr_inv", inv); pb("cr_vol", vv); pb("cr_nonconst", pp);
    pb("cr_chain", zcz); pb("cr_cond", p ? z / z : 1.0);
}
int main(void) { t(0); return 0; }
