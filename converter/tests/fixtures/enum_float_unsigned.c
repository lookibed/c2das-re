/* a floating value converted into an enum whose underlying type is unsigned (no negative enumerator):
   C converts to that unsigned type, so 3e9 stays 3000000000 in every conversion site */
#include <stdio.h>
enum U { UA = 3, UB = 4000000000u };
enum S { SN = -1, SA = 3 };
enum W { WA = 1 };
static volatile double d = 3e9;
static volatile float f = 3e9f;
static volatile long long ll = 3000000000LL;
static volatile unsigned long long ull = 3000000000ULL;
static volatile _Bool bo = 1;
static volatile double dn = -5.0;
static enum U ret_u(double x) { return x; }
static unsigned arg_u(enum U e) { return (unsigned)e; }
int main(void) {
    enum U a = (enum U)d;
    enum U b = d;
    static enum U st; st = (enum U)d;
    enum U c = (enum U)f;
    enum U g = (enum U)ll;
    enum U h = (enum U)ull;
    enum U i = (enum U)bo;
    enum W wd = (enum W)d;
    enum S s = (enum S)dn;
    enum U r = ret_u(d);
    unsigned ar = arg_u((enum U)d);
    enum U t = bo ? (enum U)d : UA;
    enum U ca = UA; ca += d;
    enum U cm = UA; cm *= 1e9;
    double back = (double)UB;
    double back2 = a;
    printf("%u %u %u %u %u %u %u %u %d %u %u %u %u %u %.1f %.1f\n", (unsigned)a, (unsigned)b, (unsigned)st, (unsigned)c, (unsigned)g, (unsigned)h, (unsigned)i, (unsigned)wd, (int)s, (unsigned)r, ar, (unsigned)t, (unsigned)ca, (unsigned)cm, back, back2);
    return 0;
}
