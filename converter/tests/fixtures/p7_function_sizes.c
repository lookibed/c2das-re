/* GNU sizes a function type and `void` 1 and aligns them as clang does: the values are clang's. */
#include <stdio.h>
int f(void) { return 1; }
int main(void) {
    int (*fp)(void) = f;
    void *v = 0;
    printf("sizeof %d %d %d %d %d\n", (int)sizeof(f), (int)sizeof(void(void)), (int)sizeof *fp, (int)sizeof(void), (int)sizeof *v);
    printf("alignof %d %d %d %d\n", (int)_Alignof(void(void)), (int)_Alignof(void), (int)__alignof__(f), (int)__alignof__(void));
    return fp() - 1;
}
