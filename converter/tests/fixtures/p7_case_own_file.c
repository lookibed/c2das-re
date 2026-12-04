/* A label's `__builtin_constant_p` in a header macro's body the unit also expands in an array bound, its offsets
   in the header inside the label's offsets in this file: the label is Sema's fold, the bound keeps its own answer. */
#include <stdio.h>
#include "p7_case_own_file.h"
struct S { char pad[CPB(3)]; char a[4]; };
int f(int v, int sel) {
    switch (sel) {
    case __builtin_offsetof(struct S, a[CPB(v)]) + 10: return 1;
    }
    return -1;
}
int main(void) { printf("%d %d\n", f(1, 13), f(1, 12)); return 0; }
