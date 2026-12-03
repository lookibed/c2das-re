/* A builtin's name the program binds (a parameter, a local, a global) is that declaration: a call
   through it is an indirect call, never the builtin's fold, also where one macro argument spells both a call of the builtin
   and a call through a parameter of its name, and where a local of its name in a statement expression under the builtin's
   argument is called there: that call is no nested `__builtin_constant_p`, and the outer one is clang's 0. */
#include <stdio.h>
static int seven(int x) { return x + 6; }
static int through_parameter(int (*__builtin_constant_p)(int)) { return __builtin_constant_p(1); }
static int classify_parameter(int (*__builtin_classify_type)(int)) { return __builtin_classify_type(2); }
static int through_local(void) {
    int (*__builtin_constant_p)(int) = seven;
    return __builtin_constant_p(3);
}
static int local_in_argument(int v) {
    return __builtin_constant_p(v + (int) sizeof(({ int (*__builtin_constant_p)(int) = seven; __builtin_constant_p(v); })));
}
#define BOTH(f, a, b) static int a(void) { return f(1); } static int b(int (*f)(int)) { return f(2); }
BOTH(__builtin_constant_p, constant_p_folded, constant_p_through)
BOTH(__builtin_classify_type, classify_folded, classify_through)
int main(void) {
    printf("%d %d %d %d\n", through_parameter(seven), classify_parameter(seven), through_local(), __builtin_constant_p(4));
    printf("%d %d %d %d\n", constant_p_folded(), constant_p_through(seven), classify_folded(), classify_through(seven));
    printf("%d\n", local_in_argument(1));
    return 0;
}
