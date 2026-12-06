#include <stdio.h>
#include <limits.h>
enum { E3 = 3, E40 = 40 };
static int s1 = 1 << 40;
static int s2 = 1 << 32;
static int s3 = 1 << 31;
static int s4 = 1 << -1;
static int s5 = -1 << 1;
static unsigned u1 = 1u << 32;
static long long l1 = 1LL << 64;
static unsigned long long ul1 = 1ULL << 64;
static unsigned long long ul2 = 1ULL << 63;
static long long l2 = 1LL << 63;
static int r1 = 1 >> 40;
static int r2 = -1 >> 40;
static int r3 = (char)1 << 9;
static int r4 = (short)1 << 40;
static int o1 = INT_MAX + 1;
static int o2 = INT_MIN - 1;
static int o3 = INT_MAX * 2;
static int o4 = -INT_MIN;
static int o6 = INT_MIN % -1;
static long long o7 = LLONG_MAX + 1;
static int d1 = -7 / 2;
static int d2 = -7 % 2;
static int c1 = (int)3e10;
static unsigned char c2 = (unsigned char)300;
static int c3 = (int)-1.5;
static unsigned c4 = (unsigned)-1.0;
static char c5 = (char)200;
static signed char c6 = (signed char)200;
static int m1 = (1 << 40) | 1;
static unsigned long m2 = sizeof(int) << 33;
static int m3 = 1 << E40;
static int m4 = 1 ? 1 << 40 : 2;
static int m5 = E3 | 4;
static unsigned long m6 = sizeof(int) * 2;
const int g1 = 1 << 40;
struct S { int a; long long b; };
static struct S st = { 1 << 40, 1LL << 64 };
static int arr[] = { 1 << 33, 1 << 40, 2 };
static int *cl = (int[]){ 1 << 40, 5 };
enum { EN = 1 << 40 };
static char bnd[(1 << 40) == INT_MIN ? 2 : 3];
static int o5 = INT_MIN / -1;
/* each kept as spelled: das computes them as clang folds them */
static unsigned long long w1 = (0xFFFFFFFFFFFFFFFFULL / 3) >> 62;
static unsigned long long w2 = 0xFFFFFFFFFFFFFFFFULL % 10;
static int w3 = (0xFFFFFFFFFFFFFFFFULL > 1ULL) + (1ULL < 0xFFFFFFFFFFFFFFFFULL) + (0xFFFFFFFFFFFFFFFFULL <= 1ULL) + !5 + (~3 & 0xF) + (1 && 2) + (0 || 0);
static int w4 = (signed char)300 + (unsigned char)(-1 % 7) + (-5 >> 1) + (E3 ^ 1);
static unsigned long long w5 = (unsigned long long)1e19;
static unsigned long long w6 = 0xFFFFFFFFFFFFFFFFULL >> 60;
static int sw(int v) { switch (v) { case 1 << 40: return 7; default: return 8; } }
// run-time shifts: the hardware's masked count on both sides
static int ns[] = { 31, 32, 33, 40, 63, 64, -1 };
static void runtime_shifts(void) {
    for (int i = 0; i < 7; i++) {
        int n = ns[i];
        int one = 1, mone = -1;
        unsigned uone = 1u, uall = 0x80000000u;
        long long lone = 1LL, lmone = -1LL, ln = n;
        unsigned long long ulone = 1ULL, ulall = 0x8000000000000000ULL;
        char c = 1;
        short s = 1;
        printf("%d: %d %d %u %u %lld %lld %llu %llu %d %d %d %llu\n", n, one << n, mone >> n, uone << n, uall >> n, lone << n, lmone >> n, ulone << n, ulall >> n, c << n, s << n, one << ln, ulone << ln);
    }
}
int main(void) {
    static int b1 = 1 << 40;
    static long long b2 = 1LL << 70;
    printf("%d %d %d %d %d\n", s1, s2, s3, s4, s5);
    printf("%u %lld %llu %llu %lld\n", u1, l1, ul1, ul2, l2);
    printf("%d %d %d %d\n", r1, r2, r3, r4);
    printf("%d %d %d %d %d %lld\n", o1, o2, o3, o4, o6, o7);
    printf("%d %d\n", d1, d2);
    printf("%d %d %d %u %d %d\n", c1, c2, c3, c4, c5, c6);
    printf("%d %lu %d %d %d %lu\n", m1, m2, m3, m4, m5, m6);
    printf("%d %d %lld %d %d %d %d\n", g1, st.a, st.b, arr[0], arr[1], cl[0], cl[1]);
    printf("%d %d %d %d %d %lld\n", EN, (int)sizeof bnd, sw(INT_MIN), sw(256), b1, b2);
    printf("%d %llu %llu %d %d %llu %llu\n", o5, w1, w2, w3, w4, w5, w6);
    runtime_shifts();
    return 0;
}
