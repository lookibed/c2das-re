/* expressions whose first token's expressions name two definitions of one tag, where clang's
   semantic form of an initializer list holds nodes libclang's walk of the source form does not:
   lists the source's braces leave out, an item's conversion to its own type, a filler, designated
   items, a scalar item's conversion, which both forms hold, in a `.def` included in two blocks of one function and in a block whose record hides a
   file-scope one an index-first subscript (`so.x[si]`) of the outer record names */
#include <stdio.h>
struct T { int x; int z; } so = { 1, 5 };
int main(void) {
    int total = 0;
    int scalars = 0;
#define BASE 3
#include "p9_instance_list_sites.def"
#undef BASE
#define BASE 40
#include "p9_instance_list_sites.def"
    printf("%d %d\n", total, scalars);
    {
        struct T { int y; } si[2] = { { 2 }, { 3 } };
        struct T one = so.x[si];
        struct T arr[2] = { so.x[si] };
        struct T two[1] = { [0] = so.x[si] };
        printf("%d %d %d %d %d %d\n", one.y, arr[0].y, arr[1].y, two[0].y, so.x[si].y, 0[si].y);
    }
    return so.z - 5;
}
