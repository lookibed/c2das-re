/* A named record a `typeof` or a `sizeof` defines in a block, sharing its tag with a file-scope record: it hides the
   file's from its statement to the end of its block or `for`, and a tag only blocks define this way names each block's
   own. */
#include <stdio.h>
struct T { int a; };
static int typeof_form(void) {
    __typeof__(struct T { char c; int d; }) v = { 1, 2 };
    return v.c + v.d;
}
static int sizeof_form(void) {
    struct T before = { 5 };
    int r = 0;
    {
        int n = (int) sizeof(struct T { char c[7]; });
        struct T w = { { 1, 2, 3 } };
        r = n + w.c[2];
    }
    for (__typeof__(struct T { short s; long l; }) i = { 1, 2 }; i.s < 3; i.s++) {
        struct T in = { 1, 1 };
        r += i.s + (int) in.l;
    }
    struct T after = { 40 };
    return r + after.a + before.a;
}
static int block_only_a(void) {
    int n = (int) sizeof(struct U { char c[7]; });
    struct U w = { { 1, 2, 3 } };
    return n + w.c[1];
}
static int block_only_b(void) {
    __typeof__(struct U { int a; long b; }) v = { 1, 2 };
    struct U w = { 3, 4 };
    return (int) (v.a + v.b + w.a + w.b + sizeof w);
}
int main(void) {
    struct T g = { 9 };
    printf("%d %d %d %d %d\n", g.a, typeof_form(), sizeof_form(), block_only_a(), block_only_b());
    return 0;
}
