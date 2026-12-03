/* A range label whose low end an included file spells and whose high end the main file spells has no one
   file's text: its `__builtin_constant_p` in a macro's body the unit also expands in an array bound is refused,
   never read as the label's own text. */
#include <stdio.h>
#define M(x) (__builtin_constant_p(x) + 1)
struct S { char pad[M(3)]; char a[4]; };
int f(int v, int sel) {
    switch (sel) {
    case
#include "p7_case_ends_files.inc"
    ... __builtin_offsetof(struct S, a[M(v)]) + 10: return 1;
    }
    return -1;
}
int main(void) { printf("%d %d %d\n", f(1, 13), f(1, 14), f(1, 1)); return 0; }
