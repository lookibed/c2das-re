/* A named record a `sizeof` or a `typeof` defines in a selection or iteration statement ends with that statement
   (C99 6.8.4p3, 6.8.5p5): defined in the controlling expression of an `if`, a `switch`, a `while`, a `do` or a `for`,
   or in a substatement that is no compound statement, it hides the file-scope record of its tag there and no
   further. */
#include <stdio.h>
struct T { char c; };
struct U { char c; };
struct V { char c; };
static int if_form(void) {
    int n = 0;
    if (sizeof(struct T { int a; double d; }) > 8) n = 1;
    struct T after = { 7 };
    return n * 100 + (int) sizeof(struct T) * 10 + after.c;
}
static int if_else_form(int k) {
    int n = 0;
    if (k)
        n = (int) sizeof(struct T { int a[5]; });
    else
        n = (int) sizeof(struct T { int a[3]; }) + (int) sizeof(struct T);
    if (k > 1)
        if ((int) sizeof(struct U { double d[2]; }) != 16) n += 1000;
        else n += (int) sizeof(struct U);
    if (k == 1) n += (int) sizeof(struct V { int a[7]; }) * 10000;
    else n += (int) sizeof(struct V) * 10000;
    struct T after = { 3 };
    struct U u = { 4 };
    return n * 100 + after.c + u.c + (int) sizeof(struct T) + (int) sizeof(struct U);
}
static int switch_form(int k) {
    int n = 0;
    switch (k + (int) sizeof(struct T { long l[3]; })) {
    case 25:
        n = (int) sizeof(struct T);
        break;
    default:
        n = -1;
    }
    struct T after = { 5 };
    return n * 10 + after.c + (int) sizeof(struct T);
}
static int while_form(void) {
    int k = 3, n = 0;
    while (sizeof(struct T { int a; double d; }) > 8 && k-- > 0) n += (int) sizeof(struct T);
    struct T after = { 2 };
    return n * 10 + after.c + (int) sizeof(struct T);
}
static int do_form(void) {
    int k = 2, n = 0;
    do n += (int) sizeof(struct T { short s[3]; }); while (k-- > 0 && sizeof(struct U { int a[4]; }) == 16);
    struct T after = { 6 };
    struct U u = { 1 };
    return n * 10 + after.c + u.c + (int) sizeof(struct T) + (int) sizeof(struct U);
}
static int for_form(void) {
    int n = 0;
    for (int i = (int) sizeof(struct T { int a[2]; }); i < (int) sizeof(struct U { int a[3]; }); i += (int) sizeof(struct V { int a[1]; }))
        n += i + (int) sizeof(struct T) + (int) sizeof(struct U) + (int) sizeof(struct V) + (int) sizeof(struct W { char c[9]; });
    struct T t = { 1 };
    struct U u = { 2 };
    struct V v = { 3 };
    return n * 10 + t.c + u.c + v.c + (int) sizeof(struct T) + (int) sizeof(struct U) + (int) sizeof(struct V);
}
static int nested_form(int k) {
    int n = 0;
    while (k-- > 0) {
        if (sizeof(struct T { int a[6]; }) == 24)
            n += (int) sizeof(struct T);
        n += (int) sizeof(struct T);
    }
    return n;
}
int main(void) {
    printf("%d %d %d %d\n", if_form(), if_else_form(0), if_else_form(1), if_else_form(2));
    printf("%d %d %d %d %d\n", switch_form(1), while_form(), do_form(), for_form(), nested_form(2));
    return 0;
}
