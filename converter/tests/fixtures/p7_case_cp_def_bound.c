/* One file's text, a `__builtin_constant_p` under a builtin, is both a record's array bound and a
   case label under two meanings of `X`: the label is Sema's fold, the bound keeps its own answer. */
#include <stdio.h>
#define X 3
struct S { char pad[
#include "p7_case_cp_def_bound.def"
]; };
#undef X
#define X v
int f(int v, int sel) {
    switch (sel) {
    case (int)sizeof(struct S) * 10 +
#include "p7_case_cp_def_bound.def"
    : return 1;
    }
    return -1;
}
int main(void) { printf("%d %d %d\n", f(1, 32), f(1, 22), (int)sizeof(struct S)); return 0; }
