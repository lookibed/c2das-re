/* A case label is a constant context: a `__builtin_constant_p` there whose argument converts a floating value to
   an integer type - a NaN, an infinity, a value outside the type, one in (-2, -1] for an unsigned type - answers
   as clang's evaluator does, where the condition folds refuse such a conversion (ARCHITECTURE_DUMPER.md,
   `__builtin_constant_p`). Row cNN prints the answer of label NN of `sw`; rows sN and tN print the label `sw3`
   and `sw2` dispatch value N to, -1 for none. */
#include <stdio.h>
int v;
static int sw(int x) {
    switch (x) {
    case __builtin_constant_p((int)((0.0 / 0.0) + __builtin_constant_p(v))) + 0: return 1;
    case __builtin_constant_p((int)(__builtin_nan("") + __builtin_constant_p(v))) + 10: return 2;
    case __builtin_constant_p((int)(1e999 + __builtin_constant_p(v))) + 20: return 3;
    case __builtin_constant_p((int)(-1e999 + __builtin_constant_p(v))) + 30: return 4;
    case __builtin_constant_p((unsigned)(-1.5 + __builtin_constant_p(v))) + 40: return 5;
    case __builtin_constant_p((unsigned)(-1.0 + __builtin_constant_p(v))) + 50: return 6;
    case __builtin_constant_p((unsigned)(-0.5 + __builtin_constant_p(v))) + 60: return 7;
    case __builtin_constant_p((unsigned)(4294967296.0 + __builtin_constant_p(v))) + 70: return 8;
    case __builtin_constant_p((unsigned)(4294967295.5 + __builtin_constant_p(v))) + 80: return 9;
    case __builtin_constant_p((int)(2147483648.0 + __builtin_constant_p(v))) + 90: return 10;
    case __builtin_constant_p((int)(2147483647.5 + __builtin_constant_p(v))) + 100: return 11;
    case __builtin_constant_p((int)(-2147483649.0 + __builtin_constant_p(v))) + 110: return 12;
    case __builtin_constant_p((int)(-2147483648.5 + __builtin_constant_p(v))) + 120: return 13;
    case __builtin_constant_p((unsigned long)(1e19 + __builtin_constant_p(v))) + 130: return 14;
    case __builtin_constant_p((unsigned long)(0x1p64 + __builtin_constant_p(v))) + 140: return 15;
    case __builtin_constant_p((unsigned long)((0x1p64 - 2048.0) + __builtin_constant_p(v))) + 150: return 16;
    case __builtin_constant_p((unsigned long)(-0.5 + __builtin_constant_p(v))) + 160: return 17;
    case __builtin_constant_p((unsigned long)(-1.0 + __builtin_constant_p(v))) + 170: return 18;
    case __builtin_constant_p((long long)(-0x1p63 + __builtin_constant_p(v))) + 180: return 19;
    case __builtin_constant_p((long long)((-0x1p63 - 2048.0) + __builtin_constant_p(v))) + 190: return 20;
    case __builtin_constant_p((long long)(0x1p63 + __builtin_constant_p(v))) + 200: return 21;
    case __builtin_constant_p((unsigned char)(256.0 + __builtin_constant_p(v))) + 210: return 22;
    case __builtin_constant_p((unsigned char)(255.5 + __builtin_constant_p(v))) + 220: return 23;
    case __builtin_constant_p((unsigned char)(-1.5 + __builtin_constant_p(v))) + 230: return 24;
    case __builtin_constant_p((unsigned char)(-0.5 + __builtin_constant_p(v))) + 240: return 25;
    case __builtin_constant_p((signed char)(127.99 + __builtin_constant_p(v))) + 250: return 26;
    case __builtin_constant_p((signed char)(128.0 + __builtin_constant_p(v))) + 260: return 27;
    case __builtin_constant_p((signed char)(-129.0 + __builtin_constant_p(v))) + 270: return 28;
    case __builtin_constant_p((signed char)(-128.99 + __builtin_constant_p(v))) + 280: return 29;
    case __builtin_constant_p((_Bool)((0.0 / 0.0) + __builtin_constant_p(v))) + 290: return 30;
    case __builtin_constant_p((unsigned short)(65536.0 + __builtin_constant_p(v))) + 300: return 31;
    case __builtin_constant_p((unsigned short)(-1.0 + __builtin_constant_p(v))) + 310: return 32;
    case __builtin_constant_p((float)(1e39 + __builtin_constant_p(v))) + 320: return 33;
    case __builtin_constant_p((int)((float)3e9 + __builtin_constant_p(v))) + 330: return 34;
    }
    return 0;
}
static int sw3(int x) {
    switch (x) {
    case __builtin_constant_p((unsigned long)(1e19 + __builtin_constant_p(v))) + 10: return 1;
    case __builtin_constant_p((unsigned)(-1.5 + __builtin_constant_p(v))) + 20: return 2;
    case __builtin_constant_p((int)(0.0 / 0.0 + __builtin_constant_p(v))) + 30: return 3;
    case __builtin_constant_p((long long)(-0x1p63 + __builtin_constant_p(v))) + 40: return 4;
    case __builtin_constant_p((unsigned long)(-0.5 + __builtin_constant_p(v))) + 50: return 5;
    case (int)(__builtin_constant_p(v) ? 1.0 : 60.5): return 6;
    case __builtin_constant_p((unsigned char)(256.0 + __builtin_constant_p(v))) + 70: return 7;
    case __builtin_constant_p((int)(2147483647.5 + __builtin_constant_p(v))) + 80: return 8;
    }
    return 0;
}
static int sw2(int x) {
    switch (x) {
    case (int)(__builtin_constant_p(v) ? 1.0 : 0.0 / 0.0) + 10: return 1;
    case (unsigned)(__builtin_constant_p(v) ? 1.0 : -1.5) + 20u: return 2;
    case (unsigned long)(__builtin_constant_p(v) ? 1.0 : 1e19) == 10000000000000000000ul ? 30 : 31: return 3;
    case (long long)(__builtin_constant_p(v) ? 1.0 : -0x1p63) < 0 ? 40 : 41: return 4;
    case (int)(unsigned long)(__builtin_constant_p(v) ? 1.0 : -0.5) + 50: return 5;
    case (unsigned char)(__builtin_constant_p(v) ? 1.0 : 256.0) + 60: return 6;
    case (int)(__builtin_constant_p(v) ? 1.0 : 2147483648.0) == 0 ? 70 : 71: return 7;
    case (_Bool)(__builtin_constant_p(v) ? 0.0 : 0.0 / 0.0) + 80: return 8;
    }
    return 0;
}
/* the value in [lo, hi) `f` dispatches to `want`, -1 for none */
static int hit(int (*f)(int), int lo, int hi, int want) {
    for (int i = lo; i < hi; i++) {
        if (f(i) == want) {
            return i;
        }
    }
    return -1;
}
int main(void) {
    for (int k = 0; k < 34; k++) {
        int at = hit(sw, 10 * k, 10 * k + 10, k + 1);
        printf("n c%02d %d\n", k + 1, at < 0 ? -1 : at - 10 * k);
    }
    for (int k = 1; k <= 8; k++) {
        printf("n s%d %d\n", k, hit(sw3, -5, 90, k));
    }
    for (int k = 1; k <= 8; k++) {
        printf("n t%d %d\n", k, hit(sw2, -5, 90, k));
    }
    return 0;
}
