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
#define SECTION_KIND data
#define SECTION_EQ =
#define SECTION_PAIR bss=".mb"
#define SECTION_HEAD rodata=
#define SECTION_NONE
#define SECTION_ID(x) x
#pragma clang section SECTION_KIND=".md"
#pragma clang section data SECTION_EQ ".md2"
#pragma clang section SECTION_PAIR
#pragma clang section SECTION_HEAD ".mr"
#pragma clang section SECTION_NONE text=".mt"
#pragma clang section SECTION_ID(relro)=".mrr" data=".md3"
int m = 5;
#pragma clang section text="" rodata="" relro="" bss="" data=""
static int z = 3;
int main(void) {
    struct S s = { 1, 2 };
    int v = f() + h + s.a + s.b + z + m;
    printf("%d\n", v);
    return v;
}
