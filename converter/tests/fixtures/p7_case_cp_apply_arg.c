/* A label's `__builtin_constant_p` in a macro's body that an array bound expands through another
   macro's argument (`AP(M, 3)`): the label is Sema's fold, the bound keeps its own answer. */
#include <stdio.h>
#define M(x) (__builtin_constant_p(x) + 1)
#define AP(f, x) f(x)
struct S { char pad[AP(M, 3)]; char a[4]; };
int f(int v, int sel) {
    switch (sel) {
    case __builtin_offsetof(struct S, a[M(v)]) + 10: return 1;
    }
    return -1;
}
int main(void) { printf("%d %d %d\n", f(1, 13), f(1, 12), (int)sizeof(struct S)); return 0; }
