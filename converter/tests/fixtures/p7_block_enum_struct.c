/* Tags share one name space: a block's `enum E` hides a file-scope `struct E`, and a block's
   `struct F` a file-scope `enum F`; each is its own das type. */
#include <stdio.h>
struct E { int a; double b; };
enum F { FA = 4, FZ = 8 };
static void enum_inside(void) {
    struct E s = { 3, 1.5 };
    {
        enum E { A = 4, Z = 8 } e = Z;
        printf("%d %d %d\n", e, A, (int) sizeof(enum E));
    }
    printf("%d %d\n", s.a, (int) sizeof(struct E));
}
static void struct_inside(void) {
    enum F e = FZ;
    {
        struct F { int a; double b; } s = { 3, 1.5 };
        printf("%d %d\n", s.a, (int) sizeof(struct F));
    }
    printf("%d %d %d\n", e, FA, (int) sizeof(enum F));
}
int main(void) {
    enum_inside();
    struct_inside();
    return 0;
}
