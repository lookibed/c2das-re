/* A builtin's name the program binds (a parameter, a local, a global) is that declaration: a call
   through it is an indirect call, never the builtin's fold. */
#include <stdio.h>
static int seven(int x) { return x + 6; }
static int through_parameter(int (*__builtin_constant_p)(int)) { return __builtin_constant_p(1); }
static int classify_parameter(int (*__builtin_classify_type)(int)) { return __builtin_classify_type(2); }
static int through_local(void) {
    int (*__builtin_constant_p)(int) = seven;
    return __builtin_constant_p(3);
}
int main(void) {
    printf("%d %d %d %d\n", through_parameter(seven), classify_parameter(seven), through_local(), __builtin_constant_p(4));
    return 0;
}
