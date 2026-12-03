#include <stdio.h>
#pragma clang section data=".mydata" bss=".mybss"
int g = 11;
int h;
#pragma clang section data="" bss=""
#pragma clang section text=".t" rodata=".r" relro=".rr"
const int k = 2;
int f(void) {
#pragma clang section data=".fd" ".fd2"
    return g + k;
}
struct S {
    int a;
#pragma clang section bss=".sb"
    int b;
};
#pragma clang section
#pragma clang section text="" rodata="" relro="" bss="" data=""
static int z = 3;
int main(void) {
    struct S s = { 1, 2 };
    int v = f() + h + s.a + s.b + z;
    printf("%d\n", v);
    return v;
}
