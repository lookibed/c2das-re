/* A label's `__builtin_constant_p` spelled through an object-like macro naming the builtin, in a
   label macro and in the label itself, the argument a parameter and a constant. */
#include <stdio.h>
#define CP __builtin_constant_p
#define LBL(x) __builtin_popcount(CP(x) + 6)
int f(int v) {
    switch (v) {
    case LBL(v) + 130: return 1;
    case LBL(3) + 140: return 2;
    case __builtin_popcount(CP(v) + 6) + 150: return 3;
    }
    return 0;
}
int main(void) { printf("%d %d %d %d %d\n", f(132), f(143), f(152), f(133), f(1)); return 0; }
