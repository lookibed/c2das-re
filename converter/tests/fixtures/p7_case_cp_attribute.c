/* A label's `__builtin_constant_p` in a macro's body that a field's `aligned` attribute expands: the label is
   Sema's fold, the attribute keeps its own answer. The record is marshal-only (the sidecar). */
#include <stdio.h>
#define M(x) (__builtin_constant_p(x) + 1)
struct S { char c; char a[4] __attribute__((aligned(M(3) * 2))); };
int f(int v, int sel) {
    switch (sel) {
    case __builtin_offsetof(struct S, a[M(v)]) + 10: return 1;
    default: return -1;
    }
}
int main(void) {
    for (int i = 0; i < 40; i++) { int r = f(1, i); if (r >= 0) printf("%d -> %d\n", i, r); }
    printf("%d\n", (int)sizeof(struct S));
    return 0;
}
