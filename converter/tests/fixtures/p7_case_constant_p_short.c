/* a label's `__builtin_constant_p` as the left operand of `&&` and `||` whose value decides the operator alone: the right operand is never the label's value */
#include <stdio.h>
static int pick(int x, int v) {
    switch (x) {
    case __builtin_constant_p(v) && 1: return 10;
    case (__builtin_constant_p(5) || 0) + 1: return 20;
    default: return 30;
    }
}
static int pick2(int x, int v) {
    switch (x) {
    case 2 * (__builtin_constant_p(v) && 7): return 40;
    case 4 + (__builtin_constant_p(3) || __builtin_constant_p(v)): return 50;
    default: return 60;
    }
}
int main(void) { int v = 3; printf("%d %d %d %d %d %d\n", pick(0, v), pick(1, v), pick(2, v), pick2(0, v), pick2(5, v), pick2(4, v)); return 0; }
