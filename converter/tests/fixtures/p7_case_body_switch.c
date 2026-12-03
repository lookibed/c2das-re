/* A label's `__builtin_constant_p` in a macro's body the unit also expands in a case's body (an array bound of
   a record the body defines) is no label's text alone: the reparse would change that bound, and the label is
   refused. */
#include <stdio.h>
#define M(x) (__builtin_constant_p(x) + 1)
int f(int v, int sel) {
    switch (v) {
    case 1: {
        struct S { char pad[M(3)]; char a[4]; };
        switch (sel) {
        case __builtin_offsetof(struct S, a[M(v)]) + 10: return 1;
        }
        return -1;
    }
    }
    return 0;
}
int main(void) { printf("%d %d\n", f(1, 13), f(1, 12)); return 0; }
