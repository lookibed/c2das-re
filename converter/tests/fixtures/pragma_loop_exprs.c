#include <stdio.h>
enum { E4 = 4, EZ = 0 };
#define N 2 * 2
#define M E4
static int sum(int n) {
    int s = 0;
#pragma unroll (2 * 2)
    for (int i = 0; i < n; i++) s += i;
#pragma unroll E4
    for (int i = 0; i < n; i++) s += 2 * i;
#pragma unroll (sizeof(int))
    for (int i = 0; i < n; i++) s += 3;
#pragma unroll 'a'
    for (int i = 0; i < n; i++) s -= 1;
#pragma unroll (EZ)
    for (int i = 0; i < n; i++) s += 1;
#pragma unroll (N)
    for (int i = 0; i < n; i++) s ^= i;
#pragma GCC unroll E4 + 1
    for (int i = 0; i < n; i++) s += i & 1;
#pragma unroll_and_jam (E4)
    for (int i = 0; i < n; i++) s += 5;
    int i = 0;
#pragma clang loop unroll_count(M + 1) interleave_count(sizeof(long))
    while (i < n) { s += i; i++; }
#pragma clang loop vectorize_width(E4 * 2) pipeline_initiation_interval(1 + 1)
    do { s--; i--; } while (i > 0);
#pragma clang loop vectorize_width(2 + 2, scalable)
    for (int k = 0; k < n; k++) s += k;
#pragma clang loop unroll_count((4)) vectorize_width(E4, fixed)
    for (int k = 0; k < n; k++) s += 7;
#pragma clang loop unroll_count(1 ? 2 : 3)
    for (int k = 0; k < n; k++) s += 1;
    return s;
}
int main(void) {
    printf("%d\n", sum(10));
    return sum(3) & 0x7f;
}
