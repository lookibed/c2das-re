#include <stdio.h>
#include <string.h>
static void pb(const char *n, double v) { unsigned long long b; memcpy(&b, &v, 8); printf("%s %016llx\n", n, b); }
static double s_quiet = 0.0 / 0.0;
static double s_neg = -(0.0 / 0.0);
static double s_payload = __builtin_nan("0x5");
int main(void) {
    const double z = 0.0;
    double l_quiet = z / z;
    double l_neg = -(z / z);
    pb("ns_s_quiet", s_quiet);
    pb("ns_s_neg", s_neg);
    pb("ns_s_payload", s_payload);
    pb("ns_l_quiet", l_quiet);
    pb("ns_l_neg", l_neg);
    return 0;
}
