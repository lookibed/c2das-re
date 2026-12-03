/* A label's `__builtin_constant_p` in a macro's body that an array bound expands under another
   macro's name (`#define N M`): the label is Sema's fold, the bound keeps its own answer. */
#include <stdio.h>
#define M(x) (__builtin_constant_p(x) + 1)
#define N M
struct S { char pad[N(3)]; char a[4]; };
int f(int v, int sel) {
    switch (sel) {
    case __builtin_offsetof(struct S, a[M(v)]) + 10: return 1;
    }
    return -1;
}
int main(void) { printf("%d %d %d\n", f(1, 13), f(1, 12), (int)sizeof(struct S)); return 0; }
