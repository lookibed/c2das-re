#include <stdio.h>
/* GNU case ranges: an enumerator and a wide character end, an empty range, a char-typed switch, unsigned
   64-bit ranges, one across 2^63, ends an int switch converts */
enum { LO = 3 };
static int band(int v) {
    switch (v) {
    case 1 ... 2: return 10;
    case LO ... 5: return 20;
    case L'\x80000001' ... -2147483640: return 30;
    case 9 ... 7: return 40;
    case 'a' ... 'z': return 50;
    default: return 0;
    }
}
static int uband(unsigned char c) {
    switch (c) {
    case 200 ... 255: return 1;
    case -1 ... 3: return 2;
    default: return 0;
    }
}
static int lband(unsigned long long v) {
    switch (v) {
    case 18446744073709551600ull ... 18446744073709551615ull: return 1;
    case 9223372036854775800ull ... 9223372036854775810ull: return 2;
    default: return 0;
    }
}
static int wide(int v) {
    switch (v) {
    case 4294967306LL ... 4294967307LL: return 1;
    default: return 0;
    }
}
int main(void) {
    printf("%d %d %d %d %d %d %d %d %d\n", band(1), band(2), band(4), band(-2147483647), band(-2147483641), band(8), band(9), band('q'), band(6));
    printf("%d %d %d %d\n", uband(200), uband(255), uband(2), uband(100));
    printf("%d %d %d %d\n", lband(18446744073709551610ull), lband(5), lband(9223372036854775808ull), lband(9223372036854775799ull));
    printf("%d %d %d\n", wide(10), wide(11), wide(12));
    return band(5);
}
