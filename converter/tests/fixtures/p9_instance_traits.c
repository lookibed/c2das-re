/* `sizeof`, `_Alignof`, `__alignof__`, `__builtin_types_compatible_p`, `__builtin_classify_type`
   and `__builtin_offsetof` that one macro expansion spells twice from one token, and that a `.def`
   included under two types spells, each valued as its own instance */
#include <stdio.h>
struct P { char a; double b; int c; };
#define FN(x) (x(void) * 100 + x(void(void)))
#define TWO(x) (x(char) * 100 + x(double))
#define MIX(a, b) (a(void) * 100 + b(void) * 10 + a(int (void)))
#define GNU(a, b) (a(char) * 100 + b(double) * 10 + a(short))
#define COMPAT(x, t) (x(t, int) * 10 + x(t, long))
#define CLASS(x) (x(1) * 10 + x(1.0))
#define OFF(x) (x(struct P, b) * 100 + x(struct P, c))
long long f(void) {
    long long r = 0;
#define T int
    struct S { char c; T f; };
#include "p9_instance_traits.def"
#undef T
    {
#define T double
        struct S { char c; T f; };
#include "p9_instance_traits.def"
#undef T
    }
    return r;
}
int main(void) {
    printf("%d %d %d\n", (int) FN(_Alignof), (int) TWO(__alignof__), (int) TWO(_Alignof));
    printf("%d %d\n", (int) TWO(sizeof), (int) FN(sizeof));
    printf("%d %d %d\n", (int) MIX(_Alignof, sizeof), (int) MIX(sizeof, __alignof__), (int) GNU(__alignof__, sizeof));
    printf("%d %d %d %d\n", COMPAT(__builtin_types_compatible_p, int), COMPAT(__builtin_types_compatible_p, long), CLASS(__builtin_classify_type), (int) OFF(__builtin_offsetof));
    printf("%lld\n", f());
    return 0;
}
