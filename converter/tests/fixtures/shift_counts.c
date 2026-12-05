#include <stdio.h>
enum { A = 1 << 40, B = 1 << -1, C = -8 >> -1, D = 1 << 4294967295u, E = (1 || 1 / 0) + 1, F = 0 && 1 / 0, G = 256 >> 99 };
_Static_assert((1 << 40) == (-2147483647 - 1), "x");
int g(int k) { switch (k) { case 1 << 40: return 1; case 1 << -2: return 2; default: return 0; } }
int main(void) { printf("%d %d %d %d %d %d %d %d %d\n", A, B, C, D, E, F, G, g(-2147483647 - 1), g(1)); return 0; }
