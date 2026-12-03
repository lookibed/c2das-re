#include <stdio.h>
/* wide, u and U character constants - top bit set, negative, past 0xFFFF - as case labels, enumerators, an array
   size, static initializers, bit-field widths and operands; case labels a narrowing cast or an overflow decides */
enum wide { W_TOP = L'\x80000001', W_NEG = L'\xffffffff', W_BIG = U'\x10000', W_U = u'\xffff', W_SMALL = L'\x7f' };
static int arr_size[(L'\x80000001' < 0) + U'\x2' + 1];
static int g_top = L'\x80000001';
static unsigned g_u = U'\xffffffff';
static int g_neg = -L'\x7fffffff';
static long long g_ll = (long long)U'\x80000000';
static int g_cond = L'\x80000000' < 0 ? 11 : 22;
static int g_cast = (short)u'\xffff';
struct bits { int f : U'\x3'; unsigned h : u'\x5'; };

static int wide(int v) {
    switch (v) {
    case L'\x80000001': return 1;
    case L'\xffffffff': return 2;
    case U'\x10000': return 3;
    case u'\xffff': return 4;
    case L'\x7f': return 5;
    case -L'\x7ffffffe': return 6;
    case (short)u'\xfffe': return 7;
    case (unsigned char)L'\x1ff': return 8;
    default: return 0;
    }
}
static int narrow(int v) {
    switch (v) {
    case (signed char)255: return 1;
    case 1 << 31: return 2;
    case (signed char)254 + W_SMALL: return 3;
    case 1 << (char)256: return 4;
    default: return 0;
    }
}
static int narrow2(int v) {
    switch (v) {
    case (int)0xfffffffffffffffeu: return 1;
    default: return 0;
    }
}
static int ulong(unsigned long v) {
    switch (v) {
    case 9223372036854775808u: return 1;
    case 0xffffffffffffffffu >> 60: return 2;
    case U'\xffffffff': return 3;
    default: return 0;
    }
}
static int llong(long v) {
    switch (v) {
    case (-9223372036854775807L - 1) / -1 + 5: return 1;
    default: return 0;
    }
}
int main(void) {
    struct bits b = { 3, 31 };
    printf("%d %d %d %d %d\n", (int)W_TOP, (int)W_NEG, (int)W_BIG, (int)W_U, (int)W_SMALL);
    printf("%d %d %u %d %lld %d %d\n", (int)sizeof(arr_size), g_top, g_u, g_neg, g_ll, g_cond, g_cast);
    printf("%d %d %d\n", b.f, b.h, (int)sizeof(struct bits));
    printf("%d %d %d %d %d %d %d %d %d\n", wide(-2147483647), wide(-1), wide(65536), wide(65535), wide(127), wide(-2147483646), wide(-2), wide(255), wide(9));
    printf("%d %d %d %d %d\n", narrow(-1), narrow(-2147483647 - 1), narrow(125), narrow(1), narrow(9));
    printf("%d %d\n", narrow2(-2), narrow2(2));
    printf("%d %d %d %d\n", ulong(9223372036854775808ul), ulong(15), ulong(4294967295ul), ulong(1));
    printf("%d %d\n", llong(-9223372036854775807L - 1 + 5), llong(0));
    return wide(-2147483647);
}
