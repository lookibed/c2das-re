/* A block's typedef that takes a file-scope typedef's name: `typedef T T2, *T, T3;` reads its
   specifier `T` and the declarator `*T` by the outer `T`, so T2 and T3 are `int` and the block's
   `T` is `int *`; after it, `T` in a spelling is the block's, while a type the dump spells by
   the outer `T` (`T *` behind the block's `T`, a file-scope `TP`, an expression's `T [2]` or
   `T *` of an outer object) stays the outer one's. Converted
   output must match the native build of this file. */
#include <stdio.h>

typedef int T;
typedef T *TP;
T g = 4;

int main(void) {
    int v = 5;
    int *pv = &v;
    T t0 = 1;
    T arr[2] = { 7, 9 };
    {
        typedef T T2, *T, T3;
        T3 x = 3;
        T2 y = 2;
        T z = &v;
        T *w = &pv;
        TP q = &v;
        printf("%d %d %d\n", (int) sizeof(*&arr), (int) sizeof(arr), (int) sizeof(*&t0) + *(arr + 1));
        printf("%d %d %d %d %d %d\n", (int) sizeof(T2), (int) sizeof(T3), (int) sizeof(T), (int) sizeof(*w), x + y + *z + **w, *q);
    }
    T after = 6;
    printf("%d %d %d\n", (int) sizeof(T), t0 + after, g);
    return 0;
}
