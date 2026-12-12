#include <stdio.h>
#include <string.h>
static void b(const char *n, double d) { unsigned long long u; memcpy(&u, &d, 8); printf("%s %016llx\n", n, u); }
int main(void) {
    b("pm_mul_neg1", (0.0/0.0) * -1.0); b("pm_neg1_mul", -1.0 * (0.0/0.0)); b("pm_div", (0.0/0.0) / -2.0); b("pm_rdiv", -2.0 / (0.0/0.0));
    b("pm_add", (0.0/0.0) + -1.0); b("pm_radd", -1.0 + (0.0/0.0)); b("pm_sub", (0.0/0.0) - 1.0); b("pm_rsub", 1.0 - (0.0/0.0));
    b("nm_mul", -(0.0/0.0) * 2.0); b("nm_rmul", 2.0 * -(0.0/0.0)); b("nm_div", -(0.0/0.0) / 2.0); b("nm_rdiv", 2.0 / -(0.0/0.0));
    b("nm_add", -(0.0/0.0) + 1.0); b("nm_radd", 1.0 + -(0.0/0.0)); b("nm_sub", -(0.0/0.0) - 1.0); b("nm_rsub", 1.0 - -(0.0/0.0));
    b("nn_mul", -(0.0/0.0) * (0.0/0.0)); b("pn_mul", (0.0/0.0) * -(0.0/0.0)); b("nn_add", -(0.0/0.0) + (0.0/0.0)); b("pn_sub", (0.0/0.0) - -(0.0/0.0));
    return 0;
}
