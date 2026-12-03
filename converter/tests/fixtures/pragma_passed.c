#include <stdio.h>
#pragma whatever foo
#pragma GCC system_header
#pragma GCC visibility push(default)
#pragma GCC optimize("O2")
#pragma omp parallel
#pragma region r
#pragma mark m
#define bar _Pragma("whatever 1")
#define foo _Pragma("STDC FENV_ROUND bar")
#pragma pack(foo)
struct S { char c; int i; };
#define baz _Pragma("whatever 1")
#pragma pack(baz)
struct T { char c; int i; };
int twice(int x) { return 2 * x; }
#pragma weak twice
#pragma GCC visibility pop
int main(void) {
    printf("%d %d %d\n", (int)sizeof(struct S), (int)sizeof(struct T), twice(3));
    return (int)sizeof(struct S) + (int)sizeof(struct T);
}
