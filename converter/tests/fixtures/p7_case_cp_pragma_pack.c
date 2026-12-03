/* A label's `__builtin_constant_p` under an `offsetof` into a record a `#pragma pack` whose argument is a macro
   lays out: the label is Sema's fold over that layout. The record is marshal-only (the sidecar). */
#include <stdio.h>
#define PK 1
#define M(x) (__builtin_constant_p(x) + 1)
#pragma pack(push, PK)
struct S { char c; int a[4]; };
#pragma pack(pop)
int f(int v, int sel) {
    switch (sel) {
    case __builtin_offsetof(struct S, a[M(v)]) + 10: return 1;
    }
    return -1;
}
int main(void) { printf("%d %d %d\n", f(1, 15), f(1, 18), (int)sizeof(struct S)); return 0; }
