/* A label's `__builtin_constant_p` called through a parenthesized callee under a builtin. */
#include <stdio.h>
int f(int v) {
    switch (v) {
    case __builtin_popcount((__builtin_constant_p)(v) + 6) + 130: return 1;
    case __builtin_popcount((__builtin_constant_p)(3) + 6) + 140: return 2;
    }
    return 0;
}
int main(void) { printf("%d %d %d\n", f(132), f(143), f(1)); return 0; }
