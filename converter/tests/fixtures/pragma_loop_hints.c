#include <stdio.h>
#define N 4
#define E enable
int sum(int n) {
    int s = 0;
#pragma clang loop unroll(enable) vectorize(disable)
    for (int i = 0; i < n; i++)
        s += i;
#pragma unroll
    for (int i = 0; i < n; i++)
        s += 2 * i;
#pragma unroll N
    for (int i = 0; i < n; i++)
        s -= i;
#pragma GCC unroll 8
    while (s > 100)
        s -= 7;
#pragma nounroll
    do
        s++;
    while (s < 3);
#pragma unroll_and_jam
#pragma clang loop vectorize(E) interleave_count(2) vectorize_width(scalable)
    for (int i = 0; i < n; i++)
        s ^= i;
#pragma nounroll_and_jam
#pragma clang loop distribute(enable) pipeline(disable) vectorize_predicate(assume_safety)
    for (int i = 0; i < n; i++)
        s += i & 1;
l:
#pragma unroll(2)
    for (int i = 0; i < n; i++)
        if (s)
#pragma clang loop unroll_count(3)
            for (int j = 0; j < i; j++)
                s += j;
    _Pragma("unroll 4") for (int i = 0; i < 2; i++) s++;
#pragma unroll 4 extra
    for (int i = 0; i < 2; i++)
        s++;
#pragma clang loop unroll(full),
    for (int i = 0; i < 2; i++)
        s++;
    return s;
}
int main(void) {
    int v = sum(10);
    printf("%d\n", v);
    return v & 127;
}
