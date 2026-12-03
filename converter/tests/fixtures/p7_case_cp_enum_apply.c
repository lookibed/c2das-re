/* A label's `__builtin_constant_p` in a macro's body that an enumerator expands through another
   macro's argument: the label is Sema's fold, the enumerator keeps its own answer. */
#include <stdio.h>
#define M(x) (__builtin_constant_p(x) + 1)
#define AP(f, x) f(x)
enum { Z = AP(M, 3) };
int f(int v, int sel) {
    switch (sel) {
    case __builtin_popcount(M(v) + 2) + Z * 10: return 1;
    }
    return -1;
}
int main(void) { printf("%d %d\n", f(1, 22), f(1, 12)); return 0; }
