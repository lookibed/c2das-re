/* a `typeof` of an object whose type is a typedef-named anonymous record, in a block that names its own typedef by that name: a declaration's, a pointer's, an array's, an expression's and a `sizeof` operand's type are the record */
#include <stdio.h>
typedef struct { int a; int b; } S;
S v = { 1, 2 };
int main(void) {
    typedef int S;
    typeof(v) w = v;
    typeof(v) *p = &w;
    typeof(v) arr[2] = { v, v };
    S k = 5;
    w.b += k;
    printf("%d %d %d %d %d %d\n", w.a, w.b, p->b, arr[1].a, (int) sizeof(w), (int) sizeof(typeof(v)));
    return 0;
}
