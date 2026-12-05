#include <stdio.h>
/* loop-hint counts spelled as integer literals of every radix and suffix, and vectorize_width's
   two-operand form (clang 22.1.8 accepts each: probes d1b/c20-c27, c41, c49, c53-c55, c61) */
int main(void) {
    int s = 0;
#pragma unroll 0x4
    for (int i = 0; i < 10; i++) s += i;
#pragma unroll 4u
    for (int i = 0; i < 7; i++) s += 2 * i;
#pragma unroll 04
    for (int i = 0; i < 5; i++) s += 3;
#pragma unroll 0b100
    for (int i = 0; i < 3; i++) s -= 1;
#pragma unroll 4ull
    for (int i = 0; i < 4; i++) s += i * i;
#pragma GCC unroll 0x4
    for (int i = 0; i < 6; i++) s ^= i;
#pragma unroll (0X8)
    for (int i = 0; i < 9; i++) s += 1;
#pragma clang loop unroll_count(0x10)
    for (int i = 0; i < 2; i++) s += 5;
#pragma clang loop vectorize_width(4, scalable)
    for (int i = 0; i < 8; i++) s += i;
#pragma clang loop vectorize_width(0x4 , fixed ) interleave_count(2)
    for (int i = 0; i < 8; i++) s -= i / 2;
#pragma clang loop vectorize_width(1, fixed)
    for (int i = 0; i < 3; i++) s += 7;
#pragma clang loop vectorize_width(scalable, fixed)
    for (int i = 0; i < 3; i++) s += 11;
    printf("%d\n", s);
    return s & 127;
}
